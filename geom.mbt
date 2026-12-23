///|
/// 2D point in millimeter or SVG user units.
#derive(Eq, @debug.Debug)
pub(all) struct Point {
  x : Double
  y : Double
}

///|
/// Axis-aligned 2D bounding box.
#derive(Eq, @debug.Debug)
pub(all) struct BBox {
  min_x : Double
  min_y : Double
  max_x : Double
  max_y : Double
}

///|
/// Directed 2D line segment.
#derive(Eq, @debug.Debug)
pub(all) struct Segment {
  a : Point
  b : Point
}

///|
/// Role of a polyline in laser/plotter machining.
#derive(Eq, @debug.Debug)
pub(all) enum PathRole {
  OuterContour
  InnerHole
  OpenStroke
  TabBridge
}

///|
/// Open or closed polyline with layer/role metadata.
#derive(Eq, @debug.Debug)
pub(all) struct Polyline {
  points : Array[Point]
  closed : Bool
  layer : String
  role : PathRole
}

///|
/// Polygon with one outer ring and zero or more inner holes.
#derive(Eq, @debug.Debug)
pub(all) struct Polygon {
  outer : Array[Point]
  holes : Array[Array[Point]]
  layer : String
}

///|
/// Parsed vector document with physical millimeter bounds, unit scaling metadata, and polylines.
#derive(Eq, @debug.Debug)
pub(all) struct Document {
  width : Double
  height : Double
  scale_x : Double
  scale_y : Double
  unit_note : String
  polylines : Array[Polyline]
}

///|
pub fn pt(x : Double, y : Double) -> Point {
  { x, y, }
}

///|
pub fn dist2(a : Point, b : Point) -> Double {
  let dx = a.x - b.x
  let dy = a.y - b.y
  dx * dx + dy * dy
}

///|
pub fn dist(a : Point, b : Point) -> Double {
  @math.hypot(a.x - b.x, a.y - b.y)
}

///|
pub fn point_near(a : Point, b : Point, eps : Double) -> Bool {
  dist2(a, b) <= eps * eps
}

///|
pub fn dot(ax : Double, ay : Double, bx : Double, by : Double) -> Double {
  ax * bx + ay * by
}

///|
pub fn cross(ax : Double, ay : Double, bx : Double, by : Double) -> Double {
  ax * by - ay * bx
}

///|
pub fn abs_d(v : Double) -> Double {
  if v < 0.0 {
    -v
  } else {
    v
  }
}

///|
pub fn min_d(a : Double, b : Double) -> Double {
  if a < b {
    a
  } else {
    b
  }
}

///|
pub fn max_d(a : Double, b : Double) -> Double {
  if a > b {
    a
  } else {
    b
  }
}

///|
/// Compute signed area of a closed ring (positive = CCW in Y-up, CW in SVG Y-down).
pub fn signed_area(pts : Array[Point]) -> Double {
  let n = pts.length()
  if n < 3 {
    return 0.0
  }
  let mut sum = 0.0
  for i = 0; i < n; i = i + 1 {
    let p = pts[i]
    let q = pts[(i + 1) % n]
    sum += p.x * q.y - q.x * p.y
  }
  sum * 0.5
}

///|
pub fn abs_area(pts : Array[Point]) -> Double {
  abs_d(signed_area(pts))
}

///|
/// Reverse a point array copy.
pub fn reverse_points(pts : Array[Point]) -> Array[Point] {
  let n = pts.length()
  let out : Array[Point] = Array(capacity=n)
  for i = n - 1; i >= 0; i = i - 1 {
    out.push(pts[i])
  }
  out
}

///|
/// Strip duplicate consecutive points and closing duplicate vertex on rings.
pub fn clean_ring(pts : Array[Point], eps : Double) -> Array[Point] {
  let out : Array[Point] = []
  for p in pts {
    if out.is_empty() || !point_near(out[out.length() - 1], p, eps) {
      out.push(p)
    }
  }
  if out.length() > 1 && point_near(out[0], out[out.length() - 1], eps) {
    let _ = out.pop()
  }
  out
}

///|
/// Ensure a closed ring has positive (CCW) or negative (CW) signed area.
pub fn ensure_winding(pts : Array[Point], want_positive : Bool) -> Array[Point] {
  let cleaned = clean_ring(pts, 1.0e-7)
  if cleaned.length() < 3 {
    return cleaned
  }
  let area = signed_area(cleaned)
  if (want_positive && area < 0.0) || (!want_positive && area > 0.0) {
    reverse_points(cleaned)
  } else {
    cleaned
  }
}

///|
/// Total Euclidean length of a polyline (including closing segment if closed).
pub fn polyline_length(pl : Polyline) -> Double {
  let n = pl.points.length()
  if n < 2 {
    return 0.0
  }
  let mut total = 0.0
  for i = 0; i < n - 1; i = i + 1 {
    total += dist(pl.points[i], pl.points[i + 1])
  }
  if pl.closed && n > 2 {
    total += dist(pl.points[n - 1], pl.points[0])
  }
  total
}

///|
/// Convert a polyline into directed line segments.
pub fn polyline_to_segments(pl : Polyline) -> Array[Segment] {
  let n = pl.points.length()
  if n < 2 {
    return []
  }
  let segs : Array[Segment] = Array(capacity=n)
  for i = 0; i < n - 1; i = i + 1 {
    if !point_near(pl.points[i], pl.points[i + 1], 1.0e-8) {
      segs.push({ a: pl.points[i], b: pl.points[i + 1], })
    }
  }
  if pl.closed && n > 2 && !point_near(pl.points[n - 1], pl.points[0], 1.0e-8) {
    segs.push({ a: pl.points[n - 1], b: pl.points[0], })
  }
  segs
}

///|
pub fn bbox_of_points(pts : Array[Point]) -> BBox? {
  if pts.is_empty() {
    return None
  }
  let mut min_x = pts[0].x
  let mut min_y = pts[0].y
  let mut max_x = pts[0].x
  let mut max_y = pts[0].y
  for i = 1; i < pts.length(); i = i + 1 {
    let p = pts[i]
    if p.x < min_x {
      min_x = p.x
    }
    if p.y < min_y {
      min_y = p.y
    }
    if p.x > max_x {
      max_x = p.x
    }
    if p.y > max_y {
      max_y = p.y
    }
  }
  Some({ min_x, min_y, max_x, max_y, })
}

///|
pub fn bbox_contains_point(b : BBox, p : Point, eps : Double) -> Bool {
  p.x >= b.min_x - eps &&
  p.x <= b.max_x + eps &&
  p.y >= b.min_y - eps &&
  p.y <= b.max_y + eps
}

///|
pub fn bbox_overlaps(a : BBox, b : BBox, eps : Double) -> Bool {
  a.min_x <= b.max_x + eps &&
  a.max_x >= b.min_x - eps &&
  a.min_y <= b.max_y + eps &&
  a.max_y >= b.min_y - eps
}

///|
/// Winding-number point-in-polygon test. Returns true if strictly inside or on boundary.
pub fn point_in_ring(p : Point, ring : Array[Point]) -> Bool {
  let n = ring.length()
  if n < 3 {
    return false
  }
  let mut winding = 0
  for i = 0; i < n; i = i + 1 {
    let a = ring[i]
    let b = ring[(i + 1) % n]
    if point_on_segment(p, a, b, 1.0e-7) {
      return true
    }
    if a.y <= p.y {
      if b.y > p.y && cross(b.x - a.x, b.y - a.y, p.x - a.x, p.y - a.y) > 0.0 {
        winding += 1
      }
    } else if b.y <= p.y &&
      cross(b.x - a.x, b.y - a.y, p.x - a.x, p.y - a.y) < 0.0 {
      winding -= 1
    }
  }
  winding != 0
}

///|
/// Strict interior test (excludes boundary within eps).
pub fn point_strictly_in_ring(
  p : Point,
  ring : Array[Point],
  eps : Double,
) -> Bool {
  let n = ring.length()
  if n < 3 {
    return false
  }
  for i = 0; i < n; i = i + 1 {
    if point_on_segment(p, ring[i], ring[(i + 1) % n], eps) {
      return false
    }
  }
  point_in_ring(p, ring)
}

///|
pub fn point_on_segment(p : Point, a : Point, b : Point, eps : Double) -> Bool {
  let dx = b.x - a.x
  let dy = b.y - a.y
  let len = @math.hypot(dx, dy)
  if len <= eps {
    return point_near(p, a, eps)
  }
  let perp = abs_d(cross(dx, dy, p.x - a.x, p.y - a.y)) / len
  if perp > eps {
    return false
  }
  let proj = dot(p.x - a.x, p.y - a.y, dx, dy) / len
  proj >= -eps && proj <= len + eps
}

///|
/// Compute intersection parameter(s) along segment A->B with segment C->D.
/// Returns Some(t) in [0, 1] when segments cross properly or touch at an endpoint.
pub fn segment_intersection_t(
  a : Point,
  b : Point,
  c : Point,
  d : Point,
  eps : Double,
) -> Double? {
  let r_x = b.x - a.x
  let r_y = b.y - a.y
  let s_x = d.x - c.x
  let s_y = d.y - c.y
  let denom = cross(r_x, r_y, s_x, s_y)
  if abs_d(denom) <= eps {
    return None
  }
  let qp_x = c.x - a.x
  let qp_y = c.y - a.y
  let t = cross(qp_x, qp_y, s_x, s_y) / denom
  let u = cross(qp_x, qp_y, r_x, r_y) / denom
  if t >= -eps && t <= 1.0 + eps && u >= -eps && u <= 1.0 + eps {
    let clamped_t = if t < 0.0 { 0.0 } else if t > 1.0 { 1.0 } else { t }
    Some(clamped_t)
  } else {
    None
  }
}

///|
/// Perpendicular distance from point p to segment a->b.
pub fn point_to_segment_dist(p : Point, a : Point, b : Point) -> Double {
  let dx = b.x - a.x
  let dy = b.y - a.y
  let len2 = dx * dx + dy * dy
  if len2 <= 1.0e-18 {
    return dist(p, a)
  }
  let mut t = dot(p.x - a.x, p.y - a.y, dx, dy) / len2
  if t < 0.0 {
    t = 0.0
  } else if t > 1.0 {
    t = 1.0
  }
  let proj = pt(a.x + t * dx, a.y + t * dy)
  dist(p, proj)
}

///|
/// Douglas-Peucker polyline simplification.
pub fn simplify_points(pts : Array[Point], tolerance : Double) -> Array[Point] {
  let n = pts.length()
  if n <= 2 || tolerance <= 0.0 {
    return pts.copy()
  }
  let keep : Array[Bool] = Array::make(n, false)
  keep[0] = true
  keep[n - 1] = true
  let stack : Array[(Int32, Int32)] = [(0, n - 1)]
  while !stack.is_empty() {
    match stack.pop() {
      None => break
      Some((start, end_idx)) => {
        if end_idx <= start + 1 {
          continue
        }
        let mut max_dist = 0.0
        let mut split_idx = start
        for i = start + 1; i < end_idx; i = i + 1 {
          let d = point_to_segment_dist(pts[i], pts[start], pts[end_idx])
          if d > max_dist {
            max_dist = d
            split_idx = i
          }
        }
        if max_dist > tolerance {
          keep[split_idx] = true
          stack.push((start, split_idx))
          stack.push((split_idx, end_idx))
        }
      }
    }
  }
  let out : Array[Point] = []
  for i = 0; i < n; i = i + 1 {
    if keep[i] {
      out.push(pts[i])
    }
  }
  out
}

///|
/// Compute a representative interior test point inside a ring (centroid fallback to edge midpoint offset).
pub fn ring_interior_probe(ring : Array[Point]) -> Point? {
  let n = ring.length()
  if n < 3 {
    return None
  }
  let mut cx = 0.0
  let mut cy = 0.0
  for p in ring {
    cx += p.x
    cy += p.y
  }
  let centroid = pt(cx / n.to_double(), cy / n.to_double())
  if point_strictly_in_ring(centroid, ring, 1.0e-6) {
    return Some(centroid)
  }
  // Fallback for concave rings: probe slightly inward from longest edge midpoint
  let area = signed_area(ring)
  let sign = if area >= 0.0 { 1.0 } else { -1.0 }
  for i = 0; i < n; i = i + 1 {
    let a = ring[i]
    let b = ring[(i + 1) % n]
    let dx = b.x - a.x
    let dy = b.y - a.y
    let len = @math.hypot(dx, dy)
    if len > 1.0e-4 {
      let nx = -dy / len * sign
      let ny = dx / len * sign
      let mid = pt((a.x + b.x) * 0.5, (a.y + b.y) * 0.5)
      let mut step = min_d(len * 0.05, 0.25)
      for _k = 0; _k < 5; _k = _k + 1 {
        let cand = pt(mid.x + nx * step, mid.y + ny * step)
        if point_strictly_in_ring(cand, ring, 1.0e-7) {
          return Some(cand)
        }
        step = step * 0.25
      }
    }
  }
  Some(ring[0])
}
