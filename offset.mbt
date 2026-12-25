///|
/// Classify closed polylines into OuterContour (even containment depth) and InnerHole (odd depth).
pub fn classify_roles(polylines : Array[Polyline]) -> Array[Polyline] {
  let n = polylines.length()
  let out : Array[Polyline] = Array(capacity=n)
  for i = 0; i < n; i = i + 1 {
    let pl = polylines[i]
    if !pl.closed || pl.points.length() < 3 {
      out.push({ ..pl, role: OpenStroke, })
      continue
    }
    let probe = match ring_interior_probe(pl.points) {
      Some(p) => p
      None => pl.points[0]
    }
    let area_i = abs_area(pl.points)
    let mut depth = 0
    for j = 0; j < n; j = j + 1 {
      if i == j {
        continue
      }
      let other = polylines[j]
      if !other.closed || other.points.length() < 3 {
        continue
      }
      if abs_area(other.points) > area_i + 1.0e-5 &&
        point_in_ring(probe, other.points) {
        depth += 1
      }
    }
    let role = if depth % 2 == 1 { InnerHole } else { OuterContour }
    out.push({ ..pl, role, })
  }
  out
}

///|
/// Remove local self-intersection bow-tie loops in an offset polygon ring by splicing at
/// non-adjacent edge crossings and keeping the primary outer/dominant loop orientation.
pub fn trim_ring_self_intersections(
  ring : Array[Point],
  eps~ : Double = 1.0e-5,
) -> Array[Point] {
  let mut pts = clean_ring(ring, eps)
  if pts.length() < 4 {
    return pts
  }
  let target_sign = signed_area(pts) >= 0.0
  let mut iter = 0
  while iter < 32 {
    iter += 1
    let m = pts.length()
    if m < 4 {
      break
    }
    let mut found = false
    let mut hit_i = 0
    let mut hit_j = 0
    let mut hit_pt = pt(0.0, 0.0)
    for i = 0; i < m; i = i + 1 {
      let a0 = pts[i]
      let a1 = pts[(i + 1) % m]
      for j = i + 2; j < m; j = j + 1 {
        if i == 0 && j == m - 1 {
          continue
        }
        let b0 = pts[j]
        let b1 = pts[(j + 1) % m]
        match segment_intersection_t(a0, a1, b0, b1, eps) {
          Some(t) =>
            if t > 1.0e-5 && t < 1.0 - 1.0e-5 {
              found = true
              hit_i = i
              hit_j = j
              hit_pt = pt(a0.x + (a1.x - a0.x) * t, a0.y + (a1.y - a0.y) * t)
              break
            }
          None => ()
        }
      }
      if found {
        break
      }
    }
    if !found {
      break
    }
    // Splitting at intersection produces two candidate rings:
    // Loop A: [0..hit_i, hit_pt, (hit_j+1)..m-1]
    // Loop B: [hit_pt, (hit_i+1)..hit_j]
    let loop_a : Array[Point] = []
    for k = 0; k <= hit_i; k = k + 1 {
      loop_a.push(pts[k])
    }
    loop_a.push(hit_pt)
    for k = hit_j + 1; k < m; k = k + 1 {
      loop_a.push(pts[k])
    }
    let loop_b : Array[Point] = [hit_pt]
    for k = hit_i + 1; k <= hit_j; k = k + 1 {
      loop_b.push(pts[k])
    }
    let ca = clean_ring(loop_a, eps)
    let cb = clean_ring(loop_b, eps)
    let area_a = signed_area(ca)
    let area_b = signed_area(cb)
    let valid_a = ca.length() >= 3 && (area_a >= 0.0) == target_sign
    let valid_b = cb.length() >= 3 && (area_b >= 0.0) == target_sign
    if valid_a && valid_b {
      pts = if abs_d(area_a) >= abs_d(area_b) { ca } else { cb }
    } else if valid_a {
      pts = ca
    } else if valid_b {
      pts = cb
    } else {
      pts = if abs_d(area_a) >= abs_d(area_b) { ca } else { cb }
      break
    }
  }
  clean_ring(pts, eps)
}

///|
/// Offset a closed polygon ring by `delta`.
/// Positive `delta` expands the ring area (outward); negative `delta` contracts it (inward).
pub fn kerf_offset_ring(
  ring : Array[Point],
  delta : Double,
  miter_limit~ : Double = 4.0,
) -> Array[Point] {
  let clean = clean_ring(ring, 1.0e-6)
  let n = clean.length()
  if n < 3 || abs_d(delta) <= 1.0e-9 {
    return clean
  }
  // Ensure positive signed area so outward normal is always (dy, -dx) / len
  let orig_pos = signed_area(clean) >= 0.0
  let pts = if orig_pos { clean } else { reverse_points(clean) }
  let m = pts.length()
  let normals : Array[(Double, Double)] = Array(capacity=m)
  for i = 0; i < m; i = i + 1 {
    let a = pts[i]
    let b = pts[(i + 1) % m]
    let dx = b.x - a.x
    let dy = b.y - a.y
    let len = @math.hypot(dx, dy)
    if len <= 1.0e-9 {
      normals.push((0.0, 0.0))
    } else {
      normals.push((dy / len, -dx / len))
    }
  }

  let res : Array[Point] = []
  let max_miter = miter_limit * abs_d(delta)
  for i = 0; i < m; i = i + 1 {
    let prev_i = (i + m - 1) % m
    let n1 = normals[prev_i]
    let n2 = normals[i]
    let v = pts[i]
    let nx_sum = n1.0 + n2.0
    let ny_sum = n1.1 + n2.1
    let sum_len2 = nx_sum * nx_sum + ny_sum * ny_sum
    if sum_len2 <= 1.0e-10 {
      res.push(pt(v.x + n1.0 * delta, v.y + n1.1 * delta))
      res.push(pt(v.x + n2.0 * delta, v.y + n2.1 * delta))
      continue
    }
    // Miter vector: v + delta * (n1 + n2) / (1 + dot(n1, n2))
    let denom = 1.0 + (n1.0 * n2.0 + n1.1 * n2.1)
    if denom <= 1.0e-6 {
      res.push(pt(v.x + n1.0 * delta, v.y + n1.1 * delta))
      res.push(pt(v.x + n2.0 * delta, v.y + n2.1 * delta))
      continue
    }
    let mx = delta * nx_sum / denom
    let my = delta * ny_sum / denom
    let mlen = @math.hypot(mx, my)
    if mlen > max_miter {
      // Bevel join fallback when corner is too sharp
      res.push(pt(v.x + n1.0 * delta, v.y + n1.1 * delta))
      res.push(pt(v.x + n2.0 * delta, v.y + n2.1 * delta))
    } else {
      res.push(pt(v.x + mx, v.y + my))
    }
  }

  let out = trim_ring_self_intersections(res, eps=1.0e-5)
  if orig_pos {
    out
  } else {
    reverse_points(out)
  }
}

///|
/// Apply laser kerf compensation to a Document:
/// - OuterContour expands outward by +kerf_width/2
/// - InnerHole shrinks inward by -kerf_width/2
/// - OpenStroke stays untouched
pub fn apply_kerf_to_doc(doc : Document, kerf_width : Double) -> Document {
  if abs_d(kerf_width) <= 1.0e-9 {
    return { ..doc, polylines: classify_roles(doc.polylines), }
  }
  let classified = classify_roles(doc.polylines)
  let half = kerf_width * 0.5
  let out : Array[Polyline] = Array(capacity=classified.length())
  for pl in classified {
    match pl.role {
      OuterContour => {
        let offset_pts = kerf_offset_ring(pl.points, half)
        if offset_pts.length() >= 3 {
          out.push({ ..pl, points: offset_pts, })
        }
      }
      InnerHole => {
        let offset_pts = kerf_offset_ring(pl.points, -half)
        if offset_pts.length() >= 3 {
          out.push({ ..pl, points: offset_pts, })
        }
      }
      OpenStroke | TabBridge => out.push(pl)
    }
  }
  { ..doc, polylines: out, }
}

///|
/// Slice a closed or open polyline into segments with uncut micro-bridge tabs
/// spaced every `tab_spacing` mm, each leaving an uncut gap of `tab_width` mm.
pub fn insert_tabs(
  pl : Polyline,
  tab_width : Double,
  tab_spacing : Double,
) -> Array[Polyline] {
  if tab_width <= 0.0 || tab_spacing <= tab_width || pl.points.length() < 2 {
    return [pl]
  }
  let segs = polyline_to_segments(pl)
  if segs.is_empty() {
    return [pl]
  }
  let mut total_len = 0.0
  for s in segs {
    total_len += dist(s.a, s.b)
  }
  if total_len <= tab_spacing {
    return [pl]
  }

  // Compute cut-only intervals [start_s, end_s] along perimeter [0, total_len]
  let keep_intervals : Array[(Double, Double)] = []
  let mut cursor = 0.0
  let mut first_tab_center = tab_spacing * 0.5
  while first_tab_center + tab_width * 0.5 < total_len {
    let gap_start = max_d(0.0, first_tab_center - tab_width * 0.5)
    let gap_end = min_d(total_len, first_tab_center + tab_width * 0.5)
    if gap_start > cursor + 1.0e-5 {
      keep_intervals.push((cursor, gap_start))
    }
    cursor = gap_end
    first_tab_center += tab_spacing
  }
  if cursor < total_len - 1.0e-5 {
    keep_intervals.push((cursor, total_len))
  }
  if keep_intervals.is_empty() {
    return [pl]
  }

  // Sample points at arc-length distance s along segs
  let seg_starts : Array[Double] = Array(capacity=segs.length())
  let mut acc = 0.0
  for s in segs {
    seg_starts.push(acc)
    acc += dist(s.a, s.b)
  }

  fn point_at_arc(s_pos : Double) -> Point {
    for i = 0; i < segs.length(); i = i + 1 {
      let len = dist(segs[i].a, segs[i].b)
      let start_s = seg_starts[i]
      if s_pos <= start_s + len + 1.0e-7 || i == segs.length() - 1 {
        let t = if len <= 1.0e-9 {
          0.0
        } else {
          min_d(1.0, max_d(0.0, (s_pos - start_s) / len))
        }
        return pt(
          segs[i].a.x + (segs[i].b.x - segs[i].a.x) * t,
          segs[i].a.y + (segs[i].b.y - segs[i].a.y) * t,
        )
      }
    }
    segs[segs.length() - 1].b
  }

  let out : Array[Polyline] = []
  for iv in keep_intervals {
    let pts : Array[Point] = [point_at_arc(iv.0)]
    for i = 0; i < segs.length(); i = i + 1 {
      let v_s = seg_starts[i] + dist(segs[i].a, segs[i].b)
      if v_s > iv.0 + 1.0e-5 && v_s < iv.1 - 1.0e-5 {
        pts.push(segs[i].b)
      }
    }
    pts.push(point_at_arc(iv.1))
    if pts.length() >= 2 {
      out.push({ points: pts, closed: false, layer: pl.layer, role: pl.role, })
    }
  }
  out
}

///|
/// Insert holding tabs into OuterContour polylines across a document.
pub fn apply_tabs_to_doc(
  doc : Document,
  tab_width : Double,
  tab_spacing : Double,
) -> Document {
  if tab_width <= 0.0 || tab_spacing <= tab_width {
    return doc
  }
  let out : Array[Polyline] = []
  for pl in doc.polylines {
    if pl.closed && pl.role == OuterContour {
      for piece in insert_tabs(pl, tab_width, tab_spacing) {
        out.push(piece)
      }
    } else {
      out.push(pl)
    }
  }
  { ..doc, polylines: out, }
}
