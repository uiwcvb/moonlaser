///|
/// Subtract a list of opaque occluding closed polygons from a single line segment.
/// Returns the remaining visible sub-segments.
fn clip_segment_against_occluders(
  seg : Segment,
  occluders : Array[Array[Point]],
  eps : Double,
) -> Array[Segment] {
  if occluders.is_empty() {
    return [seg]
  }
  let seg_box = match bbox_of_points([seg.a, seg.b]) {
    Some(b) => b
    None => return []
  }
  let ts : Array[Double] = [0.0, 1.0]
  let active : Array[Array[Point]] = []
  for poly in occluders {
    match bbox_of_points(poly) {
      Some(pbox) => {
        if !bbox_overlaps(seg_box, pbox, eps) {
          continue
        }
        active.push(poly)
        let n = poly.length()
        for i = 0; i < n; i = i + 1 {
          match
            segment_intersection_t(
              seg.a,
              seg.b,
              poly[i],
              poly[(i + 1) % n],
              1.0e-7,
            ) {
            Some(t) => ts.push(t)
            None => ()
          }
        }
      }
      None => ()
    }
  }
  if active.is_empty() {
    return [seg]
  }

  ts.sort()
  let uniq : Array[Double] = []
  for t in ts {
    if uniq.is_empty() || t - uniq[uniq.length() - 1] > 1.0e-6 {
      uniq.push(t)
    }
  }

  let kept : Array[(Double, Double)] = []
  let dx = seg.b.x - seg.a.x
  let dy = seg.b.y - seg.a.y
  for i = 0; i < uniq.length() - 1; i = i + 1 {
    let t0 = uniq[i]
    let t1 = uniq[i + 1]
    if t1 - t0 <= 1.0e-6 {
      continue
    }
    let tm = (t0 + t1) * 0.5
    let mid = pt(seg.a.x + dx * tm, seg.a.y + dy * tm)
    let mut occluded = false
    for poly in active {
      if point_strictly_in_ring(mid, poly, 1.0e-6) {
        occluded = true
        break
      }
    }
    if !occluded {
      if !kept.is_empty() && abs_d(kept[kept.length() - 1].1 - t0) <= 1.0e-6 {
        let last = kept[kept.length() - 1]
        kept[kept.length() - 1] = (last.0, t1)
      } else {
        kept.push((t0, t1))
      }
    }
  }

  let out : Array[Segment] = Array(capacity=kept.length())
  for iv in kept {
    let p0 = pt(seg.a.x + dx * iv.0, seg.a.y + dy * iv.0)
    let p1 = pt(seg.a.x + dx * iv.1, seg.a.y + dy * iv.1)
    if dist(p0, p1) > eps {
      out.push({ a: p0, b: p1, })
    }
  }
  out
}

///|
/// Hidden-line removal (occlusion) in painter's order:
/// Each closed polygon in `doc.polylines[j]` (with j > i) occludes any segments
/// from earlier polylines `doc.polylines[i]` that lie strictly inside it.
pub fn remove_hidden_lines(doc : Document, eps~ : Double = 1.0e-3) -> Document {
  let n = doc.polylines.length()
  let out : Array[Polyline] = []
  for i = 0; i < n; i = i + 1 {
    let pl = doc.polylines[i]
    let occluders : Array[Array[Point]] = []
    for j = i + 1; j < n; j = j + 1 {
      let upper = doc.polylines[j]
      if upper.closed && upper.points.length() >= 3 {
        occluders.push(upper.points)
      }
    }
    if occluders.is_empty() {
      out.push(pl)
      continue
    }
    let segs = polyline_to_segments(pl)
    let visible_segs : Array[(Segment, String, PathRole)] = []
    for s in segs {
      for vis in clip_segment_against_occluders(s, occluders, eps) {
        visible_segs.push((vis, pl.layer, pl.role))
      }
    }
    for chained in chain_segments(visible_segs, eps * 2.0) {
      out.push(chained)
    }
  }
  { width: doc.width, height: doc.height, polylines: out, }
}
