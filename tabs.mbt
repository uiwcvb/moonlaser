///|
/// Configuration for holding tabs / micro-bridges along cut contours.
#derive(Eq, @debug.Debug)
pub(all) struct TabConfig {
  tab_count : Int32
  tab_spacing_mm : Double
  tab_width_mm : Double
  outer_only : Bool
}

///|
pub fn default_tab_config(
  tab_count~ : Int32 = 0,
  tab_spacing_mm~ : Double = 40.0,
  tab_width_mm~ : Double = 1.0,
  outer_only~ : Bool = true,
) -> TabConfig {
  { tab_count, tab_spacing_mm, tab_width_mm, outer_only, }
}

///|
/// Result of splitting a single polyline with holding tab micro-bridges.
#derive(Eq, @debug.Debug)
pub(all) struct TabbedPath {
  segments : Array[Polyline]
  tab_centers : Array[Point]
  tab_count : Int32
  total_gap_mm : Double
}

///|
priv struct ArcTable {
  segs : Array[Segment]
  starts : Array[Double]
  ends : Array[Double]
  total_len : Double
}

///|
fn build_arc_table(pl : Polyline) -> ArcTable {
  let segs = polyline_to_segments(pl)
  let starts : Array[Double] = Array(capacity=segs.length())
  let ends : Array[Double] = Array(capacity=segs.length())
  let mut acc = 0.0
  for s in segs {
    starts.push(acc)
    acc += dist(s.a, s.b)
    ends.push(acc)
  }
  { segs, starts, ends, total_len: acc, }
}

///|
fn sample_arc_point(tbl : ArcTable, s_pos : Double) -> Point {
  let n = tbl.segs.length()
  if n == 0 {
    return pt(0.0, 0.0)
  }
  let s = min_d(tbl.total_len, max_d(0.0, s_pos))
  for i = 0; i < n; i = i + 1 {
    if s <= tbl.ends[i] + 1.0e-7 || i == n - 1 {
      let seg = tbl.segs[i]
      let len = tbl.ends[i] - tbl.starts[i]
      let t = if len <= 1.0e-9 {
        0.0
      } else {
        min_d(1.0, max_d(0.0, (s - tbl.starts[i]) / len))
      }
      return pt(
        seg.a.x + (seg.b.x - seg.a.x) * t,
        seg.a.y + (seg.b.y - seg.a.y) * t,
      )
    }
  }
  tbl.segs[n - 1].b
}

///|
fn extract_arc_points(tbl : ArcTable, s0 : Double, s1 : Double) -> Array[Point] {
  let pts : Array[Point] = []
  if s1 <= s0 + 1.0e-6 {
    return pts
  }
  pts.push(sample_arc_point(tbl, s0))
  for i = 0; i < tbl.segs.length(); i = i + 1 {
    let v_s = tbl.ends[i]
    if v_s > s0 + 1.0e-5 && v_s < s1 - 1.0e-5 {
      let p = tbl.segs[i].b
      if pts.is_empty() || !point_near(pts[pts.length() - 1], p, 1.0e-6) {
        pts.push(p)
      }
    }
  }
  let end_p = sample_arc_point(tbl, s1)
  if pts.is_empty() || !point_near(pts[pts.length() - 1], end_p, 1.0e-6) {
    pts.push(end_p)
  }
  pts
}

///|
/// Insert holding tabs (uncut micro-bridges) along a polyline while preserving
/// the exact winding and continuous cut segment order (joining across the ring seam).
pub fn apply_holding_tabs(pl : Polyline, cfg : TabConfig) -> TabbedPath {
  if cfg.tab_width_mm <= 1.0e-6 || pl.points.length() < 2 {
    return { segments: [pl], tab_centers: [], tab_count: 0, total_gap_mm: 0.0, }
  }
  let tbl = build_arc_table(pl)
  let total = tbl.total_len
  if total <= cfg.tab_width_mm + 1.0e-3 {
    return { segments: [pl], tab_centers: [], tab_count: 0, total_gap_mm: 0.0, }
  }

  let mut count = if cfg.tab_count > 0 {
    cfg.tab_count
  } else if cfg.tab_spacing_mm > cfg.tab_width_mm {
    if total <= cfg.tab_spacing_mm {
      0
    } else {
      (total / cfg.tab_spacing_mm).to_int()
    }
  } else {
    0
  }
  if count <= 0 {
    return { segments: [pl], tab_centers: [], tab_count: 0, total_gap_mm: 0.0, }
  }
  // Ensure total bridge width leaves meaningful cut segments
  while count > 0 && count.to_double() * cfg.tab_width_mm >= total - 1.0e-2 {
    count -= 1
  }
  if count <= 0 {
    return { segments: [pl], tab_centers: [], tab_count: 0, total_gap_mm: 0.0, }
  }

  let step = total / count.to_double()
  let half_w = cfg.tab_width_mm * 0.5
  let gaps : Array[(Double, Double)] = Array(capacity=count)
  let centers : Array[Point] = Array(capacity=count)
  for k = 0; k < count; k = k + 1 {
    let center_s = (k.to_double() + 0.5) * step
    centers.push(sample_arc_point(tbl, center_s))
    gaps.push((max_d(0.0, center_s - half_w), min_d(total, center_s + half_w)))
  }

  let segs_out : Array[Polyline] = []
  if pl.closed {
    // Emit k-1 interior segments between consecutive gaps, then join [last_gap.end, total] + [0, first_gap.start]
    // or emit seam-joined segment first so winding & closure order stays intact.
    let first_start = gaps[0].0
    let last_end = gaps[count - 1].1
    let seam_pts = extract_arc_points(tbl, last_end, total)
    let head_pts = extract_arc_points(tbl, 0.0, first_start)
    for p in head_pts {
      if seam_pts.is_empty() ||
        !point_near(seam_pts[seam_pts.length() - 1], p, 1.0e-6) {
        seam_pts.push(p)
      }
    }
    if seam_pts.length() >= 2 {
      segs_out.push({
        points: seam_pts,
        closed: false,
        layer: pl.layer,
        role: pl.role,
      })
    }
    for k = 0; k < count - 1; k = k + 1 {
      let pts = extract_arc_points(tbl, gaps[k].1, gaps[k + 1].0)
      if pts.length() >= 2 {
        segs_out.push({
          points: pts,
          closed: false,
          layer: pl.layer,
          role: pl.role,
        })
      }
    }
  } else {
    let mut cursor = 0.0
    for g in gaps {
      if g.0 > cursor + 1.0e-5 {
        let pts = extract_arc_points(tbl, cursor, g.0)
        if pts.length() >= 2 {
          segs_out.push({
            points: pts,
            closed: false,
            layer: pl.layer,
            role: pl.role,
          })
        }
      }
      cursor = g.1
    }
    if cursor < total - 1.0e-5 {
      let pts = extract_arc_points(tbl, cursor, total)
      if pts.length() >= 2 {
        segs_out.push({
          points: pts,
          closed: false,
          layer: pl.layer,
          role: pl.role,
        })
      }
    }
  }

  let mut gap_sum = 0.0
  for g in gaps {
    gap_sum += g.1 - g.0
  }
  {
    segments: segs_out,
    tab_centers: centers,
    tab_count: count,
    total_gap_mm: gap_sum,
  }
}

///|
/// Apply holding tabs across an array of polylines (respecting `outer_only` when set).
pub fn apply_tabs_to_paths(
  polylines : Array[Polyline],
  cfg : TabConfig,
) -> (Array[Polyline], Int32) {
  if cfg.tab_width_mm <= 1.0e-6 {
    return (polylines.copy(), 0)
  }
  let out : Array[Polyline] = []
  let mut total_tabs = 0
  for pl in polylines {
    let eligible = pl.closed &&
      pl.points.length() >= 3 &&
      (!cfg.outer_only || pl.role == OuterContour)
    if eligible {
      let res = apply_holding_tabs(pl, cfg)
      total_tabs += res.tab_count
      for seg in res.segments {
        out.push(seg)
      }
    } else {
      out.push(pl)
    }
  }
  (out, total_tabs)
}
