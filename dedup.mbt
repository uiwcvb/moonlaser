///|
/// Statistics returned by shared-edge deduplication.
#derive(Eq, @debug.Debug)
pub(all) struct DedupStats {
  input_segments : Int32
  output_segments : Int32
  removed_segments : Int32
  input_length : Double
  output_length : Double
  saved_length : Double
}

///|
priv struct LineGroup {
  origin : Point
  ux : Double
  uy : Double
  c : Double
  layer : String
  role : PathRole
  intervals : Array[(Double, Double)]
}

///|
fn canonical_line_params(
  seg : Segment,
) -> (Double, Double, Double, Double, Double) {
  let dx = seg.b.x - seg.a.x
  let dy = seg.b.y - seg.a.y
  let len = @math.hypot(dx, dy)
  let mut ux = dx / len
  let mut uy = dy / len
  // Canonical direction: ux > 0, or ux ~= 0 and uy > 0
  if ux < -1.0e-9 || (abs_d(ux) <= 1.0e-9 && uy < 0.0) {
    ux = -ux
    uy = -uy
  }
  let nx = -uy
  let ny = ux
  let c = nx * seg.a.x + ny * seg.a.y
  let t0 = ux * seg.a.x + uy * seg.a.y
  let t1 = ux * seg.b.x + uy * seg.b.y
  let s0 = min_d(t0, t1)
  let s1 = max_d(t0, t1)
  (ux, uy, c, s0, s1)
}

///|
/// Merge overlapping/touching 1D intervals sorted by start coordinate.
fn merge_intervals(
  raw : Array[(Double, Double)],
  eps : Double,
) -> Array[(Double, Double)] {
  if raw.is_empty() {
    return []
  }
  let sorted = raw.copy()
  sorted.sort_by(fn(a, b) {
    if a.0 < b.0 {
      -1
    } else if a.0 > b.0 {
      1
    } else if a.1 < b.1 {
      -1
    } else if a.1 > b.1 {
      1
    } else {
      0
    }
  })
  let merged : Array[(Double, Double)] = [sorted[0]]
  for i = 1; i < sorted.length(); i = i + 1 {
    let cur = sorted[i]
    let last_idx = merged.length() - 1
    let last = merged[last_idx]
    if cur.0 <= last.1 + eps {
      merged[last_idx] = (last.0, max_d(last.1, cur.1))
    } else {
      merged.push(cur)
    }
  }
  merged
}

///|
/// Chain unordered segments whose endpoints meet within `eps` into continuous polylines.
pub fn chain_segments(
  items : Array[(Segment, String, PathRole)],
  eps : Double,
) -> Array[Polyline] {
  let n = items.length()
  let used : Array[Bool] = Array::make(n, false)
  let out : Array[Polyline] = []
  for i = 0; i < n; i = i + 1 {
    if used[i] {
      continue
    }
    used[i] = true
    let (seg0, layer, role) = items[i]
    let pts : Array[Point] = [seg0.a, seg0.b]
    // Extend forward
    let mut extended = true
    while extended {
      extended = false
      let tail = pts[pts.length() - 1]
      for j = 0; j < n; j = j + 1 {
        if used[j] {
          continue
        }
        let (sj, lj, _) = items[j]
        if lj != layer {
          continue
        }
        if point_near(tail, sj.a, eps) {
          used[j] = true
          pts.push(sj.b)
          extended = true
          break
        } else if point_near(tail, sj.b, eps) {
          used[j] = true
          pts.push(sj.a)
          extended = true
          break
        }
      }
    }
    // Extend backward
    let mut prepended = true
    while prepended {
      prepended = false
      let head = pts[0]
      for j = 0; j < n; j = j + 1 {
        if used[j] {
          continue
        }
        let (sj, lj, _) = items[j]
        if lj != layer {
          continue
        }
        if point_near(head, sj.b, eps) {
          used[j] = true
          pts.insert(0, sj.a)
          prepended = true
          break
        } else if point_near(head, sj.a, eps) {
          used[j] = true
          pts.insert(0, sj.b)
          prepended = true
          break
        }
      }
    }
    let is_closed = pts.length() >= 3 &&
      point_near(pts[0], pts[pts.length() - 1], eps)
    let final_pts = if is_closed { clean_ring(pts, eps) } else { pts }
    if (is_closed && final_pts.length() >= 3) ||
      (!is_closed && final_pts.length() >= 2) {
      out.push({ points: final_pts, closed: is_closed, layer, role, })
    }
  }
  out
}

///|
/// Deduplicate collinear overlapping/shared edges across all polylines in a document.
/// Prevents double-cutting and burning along shared boundaries of adjacent parts.
pub fn deduplicate_shared_edges(
  doc : Document,
  eps~ : Double = 1.0e-3,
) -> (Document, DedupStats) {
  let groups : Array[LineGroup] = []
  let mut input_segs = 0
  let mut input_len = 0.0

  for pl in doc.polylines {
    let segs = polyline_to_segments(pl)
    for seg in segs {
      let len = dist(seg.a, seg.b)
      if len <= eps {
        continue
      }
      input_segs += 1
      input_len += len
      let (ux, uy, c, s0, s1) = canonical_line_params(seg)
      let mut found_idx = -1
      for gi = 0; gi < groups.length(); gi = gi + 1 {
        let g = groups[gi]
        let same_dir = abs_d(g.ux - ux) <= 1.0e-4 && abs_d(g.uy - uy) <= 1.0e-4
        if same_dir && abs_d(g.c - c) <= eps {
          found_idx = gi
          break
        }
      }
      if found_idx >= 0 {
        groups[found_idx].intervals.push((s0, s1))
      } else {
        let nx = -uy
        let ny = ux
        groups.push({
          origin: pt(nx * c, ny * c),
          ux,
          uy,
          c,
          layer: pl.layer,
          role: pl.role,
          intervals: [(s0, s1)],
        })
      }
    }
  }

  let deduped_segs : Array[(Segment, String, PathRole)] = []
  let mut output_len = 0.0
  for g in groups {
    let merged = merge_intervals(g.intervals, eps)
    for iv in merged {
      let a = pt(g.origin.x + g.ux * iv.0, g.origin.y + g.uy * iv.0)
      let b = pt(g.origin.x + g.ux * iv.1, g.origin.y + g.uy * iv.1)
      let seg_len = dist(a, b)
      if seg_len > eps {
        output_len += seg_len
        deduped_segs.push(({ a, b, }, g.layer, g.role))
      }
    }
  }

  let output_segs = deduped_segs.length()
  let chained = chain_segments(deduped_segs, eps * 2.0)
  let stats : DedupStats = {
    input_segments: input_segs,
    output_segments: output_segs,
    removed_segments: input_segs - output_segs,
    input_length: input_len,
    output_length: output_len,
    saved_length: max_d(0.0, input_len - output_len),
  }
  ({ width: doc.width, height: doc.height, polylines: chained, }, stats)
}
