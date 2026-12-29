///|
/// Sheet dimensions and placement constraints for 2D auto-nesting.
#derive(Eq, @debug.Debug)
pub(all) struct SheetSpec {
  width_mm : Double
  height_mm : Double
  spacing_mm : Double
  allow_rotations : Bool
}

///|
pub fn default_sheet_spec(
  width_mm~ : Double = 300.0,
  height_mm~ : Double = 200.0,
  spacing_mm~ : Double = 2.0,
  allow_rotations~ : Bool = true,
) -> SheetSpec {
  { width_mm, height_mm, spacing_mm, allow_rotations, }
}

///|
/// A single placed part instance inside a nested sheet.
#derive(Eq, @debug.Debug)
pub(all) struct NestedPart {
  part_index : Int32
  sheet_index : Int32
  rotation_deg : Int32
  offset_x : Double
  offset_y : Double
  placed_polylines : Array[Polyline]
}

///|
/// Result of 2D Bottom-Left-Fill (BLF) multi-sheet auto-nesting.
#derive(Eq, @debug.Debug)
pub(all) struct NestingResult {
  sheet : SheetSpec
  sheet_count : Int32
  placed_parts : Array[NestedPart]
  unplaced_indices : Array[Int32]
  utilization_pct : Double
  sheets : Array[Document]
}

///|
priv struct NormTemplate {
  rot_deg : Int32
  width : Double
  height : Double
  polylines : Array[Polyline]
}

///|
priv struct PlacedEntry {
  bbox : BBox
  polylines : Array[Polyline]
}

///|
fn rotate_point_90s(p : Point, rot_deg : Int32) -> Point {
  let r = (rot_deg % 360 + 360) % 360
  if r == 90 {
    pt(-p.y, p.x)
  } else if r == 180 {
    pt(-p.x, -p.y)
  } else if r == 270 {
    pt(p.y, -p.x)
  } else {
    p
  }
}

///|
fn part_bbox(part : Array[Polyline]) -> BBox? {
  let all_pts : Array[Point] = []
  for pl in part {
    for p in pl.points {
      all_pts.push(p)
    }
  }
  bbox_of_points(all_pts)
}

///|
fn translate_part(
  part : Array[Polyline],
  dx : Double,
  dy : Double,
) -> Array[Polyline] {
  let out : Array[Polyline] = Array(capacity=part.length())
  for pl in part {
    let pts : Array[Point] = Array(capacity=pl.points.length())
    for p in pl.points {
      pts.push(pt(p.x + dx, p.y + dy))
    }
    out.push({ ..pl, points: pts, })
  }
  out
}

///|
fn normalize_part_template(
  part : Array[Polyline],
  rot_deg : Int32,
) -> NormTemplate? {
  let rotated : Array[Polyline] = Array(capacity=part.length())
  let all_pts : Array[Point] = []
  for pl in part {
    let pts : Array[Point] = Array(capacity=pl.points.length())
    for p in pl.points {
      let rp = rotate_point_90s(p, rot_deg)
      pts.push(rp)
      all_pts.push(rp)
    }
    rotated.push({ ..pl, points: pts, })
  }
  match bbox_of_points(all_pts) {
    None => None
    Some(bb) => {
      let normalized = translate_part(rotated, -bb.min_x, -bb.min_y)
      Some({
        rot_deg,
        width: bb.max_x - bb.min_x,
        height: bb.max_y - bb.min_y,
        polylines: normalized,
      })
    }
  }
}

///|
fn part_material_area(part : Array[Polyline]) -> Double {
  let mut outer_area = 0.0
  for pl in part {
    if pl.closed && pl.points.length() >= 3 {
      let a = abs_area(pl.points)
      if a > outer_area {
        outer_area = a
      }
    }
  }
  if outer_area > 1.0e-6 {
    return outer_area
  }
  match part_bbox(part) {
    Some(bb) => (bb.max_x - bb.min_x) * (bb.max_y - bb.min_y)
    None => 0.0
  }
}

///|
/// Check whether two polylines have segment intersections, containment, or closer than `min_spacing`.
fn polylines_separated(
  a : Polyline,
  b : Polyline,
  min_spacing : Double,
) -> Bool {
  let segs_a = polyline_to_segments(a)
  let segs_b = polyline_to_segments(b)
  for sa in segs_a {
    for sb in segs_b {
      match segment_intersection_t(sa.a, sa.b, sb.a, sb.b, 1.0e-7) {
        Some(_) => return false
        None => ()
      }
    }
  }
  if a.closed && a.points.length() >= 3 {
    for p in b.points {
      if point_in_ring(p, a.points) {
        return false
      }
    }
    match ring_interior_probe(b.points) {
      Some(pb) => if point_in_ring(pb, a.points) { return false }
      None => ()
    }
  }
  if b.closed && b.points.length() >= 3 {
    for p in a.points {
      if point_in_ring(p, b.points) {
        return false
      }
    }
    match ring_interior_probe(a.points) {
      Some(pa) => if point_in_ring(pa, b.points) { return false }
      None => ()
    }
  }
  if min_spacing > 1.0e-6 {
    let thresh = min_spacing - 1.0e-4
    for p in a.points {
      for sb in segs_b {
        if point_to_segment_dist(p, sb.a, sb.b) < thresh {
          return false
        }
      }
    }
    for p in b.points {
      for sa in segs_a {
        if point_to_segment_dist(p, sa.a, sa.b) < thresh {
          return false
        }
      }
    }
  }
  true
}

///|
fn parts_separated(
  cand : Array[Polyline],
  cand_bbox : BBox,
  existing : PlacedEntry,
  spacing : Double,
) -> Bool {
  let pad = max_d(0.0, spacing) - 1.0e-4
  if !bbox_overlaps(cand_bbox, existing.bbox, pad) {
    return true
  }
  for pa in cand {
    let bb_a = match bbox_of_points(pa.points) {
      Some(b) => b
      None => continue
    }
    for pb in existing.polylines {
      let bb_b = match bbox_of_points(pb.points) {
        Some(b) => b
        None => continue
      }
      if bbox_overlaps(bb_a, bb_b, pad) && !polylines_separated(pa, pb, spacing) {
        return false
      }
    }
  }
  true
}

///|
fn sheet_can_place(
  cand : Array[Polyline],
  cand_bbox : BBox,
  placed : Array[PlacedEntry],
  sheet : SheetSpec,
) -> Bool {
  let eps = 1.0e-6
  if cand_bbox.min_x < -eps ||
    cand_bbox.min_y < -eps ||
    cand_bbox.max_x > sheet.width_mm + eps ||
    cand_bbox.max_y > sheet.height_mm + eps {
    return false
  }
  for entry in placed {
    if !parts_separated(cand, cand_bbox, entry, sheet.spacing_mm) {
      return false
    }
  }
  true
}

///|
fn unique_sorted_coords(raw : Array[Double]) -> Array[Double] {
  raw.sort()
  let out : Array[Double] = []
  for v in raw {
    if v < -1.0e-7 {
      continue
    }
    let clamped = if v < 0.0 { 0.0 } else { v }
    if out.is_empty() || abs_d(clamped - out[out.length() - 1]) > 1.0e-5 {
      out.push(clamped)
    }
  }
  out
}

///|
fn find_best_blf_on_sheet(
  templates : Array[NormTemplate],
  placed : Array[PlacedEntry],
  sheet : SheetSpec,
) -> (Int32, Double, Double, Array[Polyline], BBox)? {
  let sp = max_d(0.0, sheet.spacing_mm)
  let raw_xs : Array[Double] = [0.0]
  let raw_ys : Array[Double] = [0.0]
  for e in placed {
    raw_xs.push(e.bbox.max_x + sp)
    raw_xs.push(e.bbox.min_x)
    raw_ys.push(e.bbox.max_y + sp)
    raw_ys.push(e.bbox.min_y)
    for pl in e.polylines {
      for p in pl.points {
        raw_xs.push(p.x + sp)
        raw_xs.push(p.x)
        raw_ys.push(p.y + sp)
        raw_ys.push(p.y)
      }
    }
    for tmpl in templates {
      if e.bbox.min_x - tmpl.width - sp >= 0.0 {
        raw_xs.push(e.bbox.min_x - tmpl.width - sp)
      }
      if e.bbox.min_y - tmpl.height - sp >= 0.0 {
        raw_ys.push(e.bbox.min_y - tmpl.height - sp)
      }
    }
  }
  let xs = unique_sorted_coords(raw_xs)
  let ys = unique_sorted_coords(raw_ys)

  // Bottom-Left priority: iterate Y ascending, then X ascending
  for cy in ys {
    for cx in xs {
      for tmpl in templates {
        if cx + tmpl.width > sheet.width_mm + 1.0e-6 ||
          cy + tmpl.height > sheet.height_mm + 1.0e-6 {
          continue
        }
        let cand_pls = translate_part(tmpl.polylines, cx, cy)
        let cand_bb : BBox = {
          min_x: cx,
          min_y: cy,
          max_x: cx + tmpl.width,
          max_y: cy + tmpl.height,
        }
        if sheet_can_place(cand_pls, cand_bb, placed, sheet) {
          return Some((tmpl.rot_deg, cx, cy, cand_pls, cand_bb))
        }
      }
    }
  }
  None
}

///|
/// Group a Document's polylines into rigid multi-ring parts (outer contour + enclosed holes/strokes).
pub fn group_doc_into_parts(doc : Document) -> Array[Array[Polyline]] {
  let classified = classify_roles(doc.polylines)
  let n = classified.length()
  let areas : Array[Double] = Array::makei(n, fn(i) {
    if classified[i].closed && classified[i].points.length() >= 3 {
      abs_area(classified[i].points)
    } else {
      0.0
    }
  })
  // Identify top-level closed outer contours (not strictly inside any larger closed ring)
  let host_of : Array[Int32] = Array::make(n, -1)
  let is_top_outer : Array[Bool] = Array::make(n, false)
  for i = 0; i < n; i = i + 1 {
    let pl = classified[i]
    if !pl.closed || pl.points.length() < 3 {
      continue
    }
    let probe = match ring_interior_probe(pl.points) {
      Some(p) => p
      None => pl.points[0]
    }
    let mut enclosed = false
    for j = 0; j < n; j = j + 1 {
      if i == j {
        continue
      }
      let other = classified[j]
      if other.closed &&
        other.points.length() >= 3 &&
        areas[j] > areas[i] + 1.0e-5 &&
        point_in_ring(probe, other.points) {
        enclosed = true
        break
      }
    }
    if !enclosed {
      is_top_outer[i] = true
      host_of[i] = i
    }
  }

  // Assign every inner closed ring or open stroke to its smallest enclosing top-level outer contour
  for i = 0; i < n; i = i + 1 {
    if is_top_outer[i] {
      continue
    }
    let pl = classified[i]
    if pl.points.is_empty() {
      continue
    }
    let probe = if pl.closed && pl.points.length() >= 3 {
      match ring_interior_probe(pl.points) {
        Some(p) => p
        None => pl.points[0]
      }
    } else {
      pl.points[0]
    }
    let mut best_host = -1
    let mut best_area = 1.0e30
    for j = 0; j < n; j = j + 1 {
      if !is_top_outer[j] {
        continue
      }
      if areas[j] < best_area && point_in_ring(probe, classified[j].points) {
        best_area = areas[j]
        best_host = j
      }
    }
    host_of[i] = best_host
  }

  let parts : Array[Array[Polyline]] = []
  for j = 0; j < n; j = j + 1 {
    if !is_top_outer[j] {
      continue
    }
    let group : Array[Polyline] = [classified[j]]
    for i = 0; i < n; i = i + 1 {
      if i != j && host_of[i] == j {
        group.push(classified[i])
      }
    }
    parts.push(group)
  }
  for i = 0; i < n; i = i + 1 {
    if !is_top_outer[i] &&
      host_of[i] == -1 &&
      classified[i].points.length() >= 2 {
      parts.push([classified[i]])
    }
  }
  parts
}

///|
/// Place rigid multi-polyline parts onto fixed-size sheets using Bottom-Left-Fill (BLF)
/// across 0/90/180/270-degree orientations with spacing & polygon-level overlap checks.
pub fn nest_parts_blf(
  parts : Array[Array[Polyline]],
  sheet : SheetSpec,
) -> NestingResult {
  let rot_degs : Array[Int32] = if sheet.allow_rotations {
    [0, 90, 180, 270]
  } else {
    [0]
  }
  let n = parts.length()
  let templates_by_part : Array[Array[NormTemplate]] = Array(capacity=n)
  let order : Array[Int32] = Array(capacity=n)
  let sort_keys : Array[(Int32, Double)] = Array(capacity=n)

  for i = 0; i < n; i = i + 1 {
    let tmpls : Array[NormTemplate] = []
    for deg in rot_degs {
      match normalize_part_template(parts[i], deg) {
        Some(t) => tmpls.push(t)
        None => ()
      }
    }
    templates_by_part.push(tmpls)
    let area = match part_bbox(parts[i]) {
      Some(bb) => (bb.max_x - bb.min_x) * (bb.max_y - bb.min_y)
      None => 0.0
    }
    sort_keys.push((i, area))
  }

  // Sort parts by bounding-box area descending (tie-break by part index)
  sort_keys.sort_by(fn(a, b) {
    if a.1 > b.1 + 1.0e-6 {
      -1
    } else if b.1 > a.1 + 1.0e-6 {
      1
    } else {
      a.0.compare(b.0)
    }
  })
  for k in sort_keys {
    order.push(k.0)
  }

  let sheet_entries : Array[Array[PlacedEntry]] = []
  let placed_parts : Array[NestedPart] = []
  let unplaced_indices : Array[Int32] = []
  let mut used_area_sum = 0.0

  for part_idx in order {
    let tmpls = templates_by_part[part_idx]
    if tmpls.is_empty() {
      unplaced_indices.push(part_idx)
      continue
    }
    let mut placed_ok = false
    for s_idx = 0; s_idx < sheet_entries.length(); s_idx = s_idx + 1 {
      match find_best_blf_on_sheet(tmpls, sheet_entries[s_idx], sheet) {
        Some((rot_deg, ox, oy, pls, bb)) => {
          sheet_entries[s_idx].push({ bbox: bb, polylines: pls, })
          placed_parts.push({
            part_index: part_idx,
            sheet_index: s_idx,
            rotation_deg: rot_deg,
            offset_x: ox,
            offset_y: oy,
            placed_polylines: pls,
          })
          used_area_sum += part_material_area(pls)
          placed_ok = true
          break
        }
        None => ()
      }
    }
    if !placed_ok {
      // Spill to a new sheet if at least one orientation fits within [0, W] x [0, H]
      let empty_entries : Array[PlacedEntry] = []
      match find_best_blf_on_sheet(tmpls, empty_entries, sheet) {
        Some((rot_deg, ox, oy, pls, bb)) => {
          let new_idx = sheet_entries.length()
          sheet_entries.push([{ bbox: bb, polylines: pls, }])
          placed_parts.push({
            part_index: part_idx,
            sheet_index: new_idx,
            rotation_deg: rot_deg,
            offset_x: ox,
            offset_y: oy,
            placed_polylines: pls,
          })
          used_area_sum += part_material_area(pls)
        }
        None => unplaced_indices.push(part_idx)
      }
    }
  }

  let sheet_count = sheet_entries.length()
  let sheets : Array[Document] = Array(capacity=sheet_count)
  for s_idx = 0; s_idx < sheet_count; s_idx = s_idx + 1 {
    let pls : Array[Polyline] = []
    for entry in sheet_entries[s_idx] {
      for pl in entry.polylines {
        pls.push(pl)
      }
    }
    sheets.push({
      width: sheet.width_mm,
      height: sheet.height_mm,
      scale_x: 1.0,
      scale_y: 1.0,
      unit_note: "nested mm",
      polylines: pls,
    })
  }

  let total_sheet_area = sheet_count.to_double() *
    sheet.width_mm *
    sheet.height_mm
  let util = if total_sheet_area > 1.0e-9 {
    used_area_sum / total_sheet_area * 100.0
  } else {
    0.0
  }
  {
    sheet,
    sheet_count,
    placed_parts,
    unplaced_indices,
    utilization_pct: util,
    sheets,
  }
}

///|
/// Group a Document into parts and nest them onto sheets with Bottom-Left-Fill.
pub fn nest_document_blf(doc : Document, sheet : SheetSpec) -> NestingResult {
  let parts = group_doc_into_parts(doc)
  nest_parts_blf(parts, sheet)
}
