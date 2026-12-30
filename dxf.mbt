///|
/// Convert a DXF unit scaling code (`$INSUNITS`) to physical millimeters per drawing unit.
fn insunits_to_mm(code : Int32) -> (Double, String) {
  match code {
    1 => (25.4, "in")
    4 => (1.0, "mm")
    5 => (10.0, "cm")
    6 => (1000.0, "m")
    _ => (1.0, "unit")
  }
}

///|
fn parse_dxf_int_safe(s : String) -> Int32 {
  @string.parse_int(s.trim()) catch {
    _ => 0
  }
}

///|
fn parse_dxf_double_safe(s : String) -> Double {
  @string.parse_double(s.trim()) catch {
    _ => 0.0
  }
}

///|
/// Subdivide a circular arc segment specified by two endpoints and DXF `bulge = tan(theta / 4)`
/// into polyline points (excluding the start point `p0`, including end point `p1`).
fn flatten_bulge_segment(
  p0 : Point,
  p1 : Point,
  bulge : Double,
  arc_segments : Int32,
) -> Array[Point] {
  if abs_d(bulge) <= 1.0e-7 || point_near(p0, p1, 1.0e-8) {
    return [p1]
  }
  let theta = 4.0 * @math.atan(bulge)
  let dx = p1.x - p0.x
  let dy = p1.y - p0.y
  let chord = @math.hypot(dx, dy)
  if chord <= 1.0e-9 {
    return [p1]
  }
  let sin_half = @math.sin(abs_d(theta) * 0.5)
  if sin_half <= 1.0e-9 {
    return [p1]
  }
  let radius = chord / (2.0 * sin_half)
  let sagitta = abs_d(bulge) * chord * 0.5
  let h = radius - sagitta
  let mx = (p0.x + p1.x) * 0.5
  let my = (p0.y + p1.y) * 0.5
  // Left normal of p0 -> p1 is (-dy, dx)/chord; center offset depends on sign of theta
  let nx = -dy / chord
  let ny = dx / chord
  let cos_half = @math.cos(theta * 0.5)
  let dist_sign = if bulge >= 0.0 { 1.0 } else { -1.0 }
  let center_offset = if cos_half >= 0.0 { h } else { -h }
  let cx = mx + nx * (dist_sign * center_offset)
  let cy = my + ny * (dist_sign * center_offset)
  let a0 = @math.atan2(p0.y - cy, p0.x - cx)
  let steps = max_d(
    4.0,
    (abs_d(theta) / (@math.PI * 2.0) * arc_segments.to_double()).ceil(),
  ).to_int()
  let out : Array[Point] = Array(capacity=steps)
  for k = 1; k <= steps; k = k + 1 {
    if k == steps {
      out.push(p1)
    } else {
      let ang = a0 + theta * (k.to_double() / steps.to_double())
      out.push(pt(cx + radius * @math.cos(ang), cy + radius * @math.sin(ang)))
    }
  }
  out
}

///|
fn expand_bulge_ring(
  verts : Array[(Point, Double)],
  closed : Bool,
  arc_segments : Int32,
) -> Array[Point] {
  let n = verts.length()
  if n == 0 {
    return []
  }
  let out : Array[Point] = [verts[0].0]
  for i = 0; i < n - 1; i = i + 1 {
    let seg_pts = flatten_bulge_segment(
      verts[i].0,
      verts[i + 1].0,
      verts[i].1,
      arc_segments,
    )
    for p in seg_pts {
      out.push(p)
    }
  }
  if closed && n >= 2 {
    let close_bulge = verts[n - 1].1
    if abs_d(close_bulge) > 1.0e-7 {
      let close_pts = flatten_bulge_segment(
        verts[n - 1].0,
        verts[0].0,
        close_bulge,
        arc_segments,
      )
      // Exclude final duplicate of verts[0] since closed rings implicitly wrap
      for k = 0; k < close_pts.length() - 1; k = k + 1 {
        out.push(close_pts[k])
      }
    }
  }
  out
}

///|
/// Parse an AutoCAD ASCII DXF (R12 / R2000+) string into a physical-millimeter Document.
/// Supports `$INSUNITS` (`1`=in, `4`=mm, `5`=cm, `6`=m), `LINE`, `LWPOLYLINE` (including bulge arcs),
/// `POLYLINE`+`VERTEX`+`SEQEND` (including bulge arcs), `CIRCLE`, and `ARC`.
/// DXF Y-up coordinates are normalized into top-left Y-down millimeter Document coordinates.
pub fn parse_dxf(
  content : String,
  circle_segments~ : Int32 = 32,
  default_unit_mm~ : Double = 1.0,
) -> Document {
  let lines : Array[String] = []
  let raw_lines = content.split("\n").collect()
  for line in raw_lines {
    let trimmed = line.to_owned().trim().to_owned()
    lines.push(trimmed)
  }

  let pairs : Array[(Int32, String)] = []
  let mut idx = 0
  while idx + 1 < lines.length() {
    let code = parse_dxf_int_safe(lines[idx])
    let val = lines[idx + 1]
    pairs.push((code, val))
    idx += 2
  }

  let mut unit_scale = default_unit_mm
  let mut unit_label = "mm"
  let mut in_header = false
  let mut in_entities = false
  let mut cur_header_var = ""

  let raw_polylines : Array[(Array[Point], Bool, String)] = []

  // Current entity builder state
  let mut cur_entity = ""
  let mut cur_layer = "0"
  let mut x1 = 0.0
  let mut y1 = 0.0
  let mut x2 = 0.0
  let mut y2 = 0.0
  let mut radius = 0.0
  let mut start_deg = 0.0
  let mut end_deg = 360.0
  let mut poly_flags = 0
  let mut poly_verts : Array[(Point, Double)] = []
  let mut has_pending_vx = false
  let mut vx = 0.0
  let mut vy = 0.0
  let mut vbulge = 0.0
  let mut in_classic_poly = false

  fn flush_pending_vertex() -> Unit {
    if has_pending_vx {
      poly_verts.push((pt(vx, vy), vbulge))
      has_pending_vx = false
      vbulge = 0.0
    }
  }

  fn finish_entity() -> Unit {
    flush_pending_vertex()
    let layer = if cur_layer.is_empty() { "default" } else { cur_layer }
    if cur_entity == "LINE" {
      raw_polylines.push(([pt(x1, y1), pt(x2, y2)], false, layer))
    } else if cur_entity == "LWPOLYLINE" {
      let closed = (poly_flags & 1) != 0
      let pts = expand_bulge_ring(poly_verts, closed, circle_segments)
      if pts.length() >= 2 {
        raw_polylines.push((pts, closed, layer))
      }
    } else if cur_entity == "CIRCLE" && radius > 0.0 {
      let segs = if circle_segments < 8 { 8 } else { circle_segments }
      let pts : Array[Point] = Array(capacity=segs)
      for k = 0; k < segs; k = k + 1 {
        let ang = 2.0 * @math.PI * (k.to_double() / segs.to_double())
        pts.push(pt(x1 + radius * @math.cos(ang), y1 + radius * @math.sin(ang)))
      }
      raw_polylines.push((pts, true, layer))
    } else if cur_entity == "ARC" && radius > 0.0 {
      let sa = start_deg
      let mut ea = end_deg
      while ea < sa {
        ea += 360.0
      }
      let span = ea - sa
      let segs = max_d(4.0, (span / 360.0 * circle_segments.to_double()).ceil()).to_int()
      let pts : Array[Point] = Array(capacity=segs + 1)
      for k = 0; k <= segs; k = k + 1 {
        let deg = sa + span * (k.to_double() / segs.to_double())
        let rad = deg * @math.PI / 180.0
        pts.push(pt(x1 + radius * @math.cos(rad), y1 + radius * @math.sin(rad)))
      }
      raw_polylines.push((pts, false, layer))
    }
    cur_entity = ""
    poly_verts = []
    poly_flags = 0
    x1 = 0.0
    y1 = 0.0
    x2 = 0.0
    y2 = 0.0
    radius = 0.0
    start_deg = 0.0
    end_deg = 360.0
  }

  let mut p_idx = 0
  while p_idx < pairs.length() {
    let (code, val) = pairs[p_idx]
    p_idx += 1

    if code == 0 && val == "SECTION" {
      if p_idx < pairs.length() && pairs[p_idx].0 == 2 {
        let sec = pairs[p_idx].1
        in_header = sec == "HEADER"
        in_entities = sec == "ENTITIES"
        p_idx += 1
      }
      continue
    }
    if code == 0 && (val == "ENDSEC" || val == "EOF") {
      if in_entities {
        if in_classic_poly {
          flush_pending_vertex()
          let closed = (poly_flags & 1) != 0
          let pts = expand_bulge_ring(poly_verts, closed, circle_segments)
          if pts.length() >= 2 {
            raw_polylines.push((pts, closed, cur_layer))
          }
          in_classic_poly = false
          poly_verts = []
        } else {
          finish_entity()
        }
      }
      in_header = false
      in_entities = false
      continue
    }

    if in_header {
      if code == 9 {
        cur_header_var = val
      } else if cur_header_var == "$INSUNITS" && code == 70 {
        let (sc, lbl) = insunits_to_mm(parse_dxf_int_safe(val))
        unit_scale = sc
        unit_label = lbl
      }
      continue
    }

    if !in_entities {
      continue
    }

    if code == 0 {
      if in_classic_poly {
        if val == "VERTEX" {
          flush_pending_vertex()
          has_pending_vx = true
          vx = 0.0
          vy = 0.0
          vbulge = 0.0
          continue
        } else if val == "SEQEND" {
          flush_pending_vertex()
          let closed = (poly_flags & 1) != 0
          let pts = expand_bulge_ring(poly_verts, closed, circle_segments)
          if pts.length() >= 2 {
            raw_polylines.push((pts, closed, cur_layer))
          }
          in_classic_poly = false
          poly_verts = []
          poly_flags = 0
          cur_entity = ""
          continue
        }
      }
      finish_entity()
      if val == "POLYLINE" {
        in_classic_poly = true
        cur_entity = "POLYLINE"
        cur_layer = "0"
        poly_flags = 0
        poly_verts = []
      } else if val == "LINE" ||
        val == "LWPOLYLINE" ||
        val == "CIRCLE" ||
        val == "ARC" {
        cur_entity = val
        cur_layer = "0"
        poly_flags = 0
        poly_verts = []
      }
      continue
    }

    if cur_entity.is_empty() {
      continue
    }

    match code {
      8 => if !in_classic_poly || !has_pending_vx { cur_layer = val }
      70 => if !has_pending_vx { poly_flags = parse_dxf_int_safe(val) }
      10 =>
        if cur_entity == "LWPOLYLINE" {
          flush_pending_vertex()
          has_pending_vx = true
          vx = parse_dxf_double_safe(val)
          vy = 0.0
          vbulge = 0.0
        } else if in_classic_poly && has_pending_vx {
          vx = parse_dxf_double_safe(val)
        } else {
          x1 = parse_dxf_double_safe(val)
        }
      20 =>
        if cur_entity == "LWPOLYLINE" || (in_classic_poly && has_pending_vx) {
          vy = parse_dxf_double_safe(val)
        } else {
          y1 = parse_dxf_double_safe(val)
        }
      11 => x2 = parse_dxf_double_safe(val)
      21 => y2 = parse_dxf_double_safe(val)
      40 => radius = parse_dxf_double_safe(val)
      42 => if has_pending_vx { vbulge = parse_dxf_double_safe(val) }
      50 => start_deg = parse_dxf_double_safe(val)
      51 => end_deg = parse_dxf_double_safe(val)
      other => ignore(other)
    }
  }

  // Scale into physical millimeters and flip Y-up (DXF) into SVG/Document Y-down coordinates
  let mut min_x = 0.0
  let mut min_y = 0.0
  let mut max_x = 0.0
  let mut max_y = 0.0
  let mut any_pt = false
  for entry in raw_polylines {
    for p in entry.0 {
      let px = p.x * unit_scale
      let py = p.y * unit_scale
      if !any_pt {
        min_x = px
        max_x = px
        min_y = py
        max_y = py
        any_pt = true
      } else {
        if px < min_x {
          min_x = px
        }
        if px > max_x {
          max_x = px
        }
        if py < min_y {
          min_y = py
        }
        if py > max_y {
          max_y = py
        }
      }
    }
  }

  let doc_w = if any_pt && max_x > min_x { max_x } else { 240.0 }
  let doc_h = if any_pt && max_y > min_y { max_y } else { 180.0 }
  let out_pls : Array[Polyline] = Array(capacity=raw_polylines.length())
  for entry in raw_polylines {
    let pts : Array[Point] = Array(capacity=entry.0.length())
    for p in entry.0 {
      pts.push(pt(p.x * unit_scale, doc_h - p.y * unit_scale))
    }
    let role = if entry.1 { OuterContour } else { OpenStroke }
    out_pls.push({ points: pts, closed: entry.1, layer: entry.2, role, })
  }

  {
    width: doc_w,
    height: doc_h,
    scale_x: unit_scale,
    scale_y: unit_scale,
    unit_note: "DXF $\{unit_label} (\{fmt_num(unit_scale)} mm/u)",
    polylines: out_pls,
  }
}

///|
/// Export a physical-millimeter Document as an AutoCAD R12/R2000 compatible ASCII DXF (`$INSUNITS = 4`, mm).
pub fn export_dxf(doc : Document) -> String {
  let sb = StringBuilder()
  sb.write_string("0\nSECTION\n2\nHEADER\n")
  sb.write_string("9\n$ACADVER\n1\nAC1009\n")
  sb.write_string("9\n$INSUNITS\n70\n4\n")
  sb.write_string("9\n$EXTMIN\n10\n0.0\n20\n0.0\n30\n0.0\n")
  sb.write_string(
    "9\n$EXTMAX\n10\n\{fmt_num(doc.width)}\n20\n\{fmt_num(doc.height)}\n30\n0.0\n",
  )
  sb.write_string("0\nENDSEC\n")
  sb.write_string("0\nSECTION\n2\nENTITIES\n")
  for pl in doc.polylines {
    if pl.points.length() < 2 {
      continue
    }
    let layer = if pl.layer.is_empty() { "0" } else { pl.layer }
    let flag = if pl.closed { 1 } else { 0 }
    sb.write_string("0\nPOLYLINE\n8\n\{layer}\n66\n1\n70\n\{flag}\n")
    for p in pl.points {
      let y_up = doc.height - p.y
      sb.write_string(
        "0\nVERTEX\n8\n\{layer}\n10\n\{fmt_num(p.x)}\n20\n\{fmt_num(y_up)}\n",
      )
    }
    sb.write_string("0\nSEQEND\n8\n\{layer}\n")
  }
  sb.write_string("0\nENDSEC\n0\nEOF\n")
  sb.to_string()
}
