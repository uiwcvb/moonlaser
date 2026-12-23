///|
/// Full optimization metrics comparing raw input vs optimized toolpath in physical millimeters.
#derive(Eq, @debug.Debug)
pub(all) struct OptimizeReport {
  canvas_width_mm : Double
  canvas_height_mm : Double
  unit_note : String
  raw_paths : Int32
  optimized_paths : Int32
  raw_travel : Double
  optimized_travel : Double
  travel_saved : Double
  travel_reduction_pct : Double
  cut_length : Double
  dedup_removed_segments : Int32
  dedup_saved_length : Double
  pen_lifts_before : Int32
  pen_lifts_after : Int32
  inside_first_ok : Bool
}

///|
/// Configuration for the full optimization pipeline.
#derive(Eq, @debug.Debug)
pub(all) struct OptimizeConfig {
  dedup : Bool
  dedup_eps : Double
  kerf_width : Double
  tab_width : Double
  tab_spacing : Double
  occlude : Bool
  merge_tol : Double
  simplify_tol : Double
  inside_first : Bool
  start_point : Point
}

///|
pub fn default_optimize_config() -> OptimizeConfig {
  {
    dedup: true,
    dedup_eps: 0.01,
    kerf_width: 0.0,
    tab_width: 0.0,
    tab_spacing: 40.0,
    occlude: false,
    merge_tol: 0.05,
    simplify_tol: 0.0,
    inside_first: true,
    start_point: pt(0.0, 0.0),
  }
}

///|
fn polyline_end(pl : Polyline) -> Point {
  if pl.closed {
    pl.points[0]
  } else {
    pl.points[pl.points.length() - 1]
  }
}

///|
/// Compute total rapid travel distance (laser-off / pen-up moves) from `origin`.
pub fn total_travel_distance(
  polylines : Array[Polyline],
  origin : Point,
) -> Double {
  let mut head = origin
  let mut total = 0.0
  for pl in polylines {
    if pl.points.is_empty() {
      continue
    }
    total += dist(head, pl.points[0])
    head = polyline_end(pl)
  }
  total
}

///|
pub fn total_cut_length(polylines : Array[Polyline]) -> Double {
  let mut total = 0.0
  for pl in polylines {
    total += polyline_length(pl)
  }
  total
}

///|
/// Merge open polylines whose endpoints meet within `tol`, and close matching loops.
pub fn line_merge(
  polylines : Array[Polyline],
  tol~ : Double = 0.05,
) -> Array[Polyline] {
  let out : Array[Polyline] = []
  let open_pool : Array[Polyline] = []
  for pl in polylines {
    if pl.points.length() < 2 {
      continue
    }
    if pl.closed {
      out.push(pl)
    } else {
      open_pool.push({
        points: pl.points.copy(),
        closed: false,
        layer: pl.layer,
        role: pl.role,
      })
    }
  }
  let n = open_pool.length()
  let used : Array[Bool] = Array::make(n, false)
  for i = 0; i < n; i = i + 1 {
    if used[i] {
      continue
    }
    used[i] = true
    let cur_pts = open_pool[i].points.copy()
    let layer = open_pool[i].layer
    let role = open_pool[i].role
    let mut changed = true
    while changed {
      changed = false
      let head = cur_pts[0]
      let tail = cur_pts[cur_pts.length() - 1]
      for j = 0; j < n; j = j + 1 {
        if used[j] || open_pool[j].layer != layer {
          continue
        }
        let op = open_pool[j].points
        let o_head = op[0]
        let o_tail = op[op.length() - 1]
        if point_near(tail, o_head, tol) {
          used[j] = true
          for k = 1; k < op.length(); k = k + 1 {
            cur_pts.push(op[k])
          }
          changed = true
          break
        } else if point_near(tail, o_tail, tol) {
          used[j] = true
          for k = op.length() - 2; k >= 0; k = k - 1 {
            cur_pts.push(op[k])
          }
          changed = true
          break
        } else if point_near(head, o_tail, tol) {
          used[j] = true
          for k = op.length() - 2; k >= 0; k = k - 1 {
            cur_pts.insert(0, op[k])
          }
          changed = true
          break
        } else if point_near(head, o_head, tol) {
          used[j] = true
          for k = 1; k < op.length(); k = k + 1 {
            cur_pts.insert(0, op[k])
          }
          changed = true
          break
        }
      }
    }
    let is_closed = cur_pts.length() >= 3 &&
      point_near(cur_pts[0], cur_pts[cur_pts.length() - 1], tol)
    let cleaned = if is_closed { clean_ring(cur_pts, 1.0e-6) } else { cur_pts }
    if (is_closed && cleaned.length() >= 3) ||
      (!is_closed && cleaned.length() >= 2) {
      out.push({
        points: cleaned,
        closed: is_closed,
        layer,
        role: if is_closed {
          OuterContour
        } else {
          role
        },
      })
    }
  }
  out
}

///|
/// Rotate a closed ring so its start/end vertex is the vertex closest to `target`.
fn rotate_ring_closest_to(pl : Polyline, target : Point) -> Polyline {
  if !pl.closed || pl.points.length() < 3 {
    return pl
  }
  let m = pl.points.length()
  let mut best_idx = 0
  let mut best_d2 = dist2(target, pl.points[0])
  for i = 1; i < m; i = i + 1 {
    let d2 = dist2(target, pl.points[i])
    if d2 < best_d2 {
      best_d2 = d2
      best_idx = i
    }
  }
  if best_idx == 0 {
    return pl
  }
  let rotated : Array[Point] = Array(capacity=m)
  for k = 0; k < m; k = k + 1 {
    rotated.push(pl.points[(best_idx + k) % m])
  }
  { ..pl, points: rotated, }
}

///|
/// Build parent-child containment edges: `parents[i]` contains indices of polylines
/// that must be cut BEFORE `i` (i.e. holes inside `i`).
fn build_containment_prereqs(
  polylines : Array[Polyline],
) -> Array[Array[Int32]] {
  let n = polylines.length()
  let prereqs : Array[Array[Int32]] = Array::makei(n, fn(_) { [] })
  let areas : Array[Double] = Array::makei(n, fn(i) {
    if polylines[i].closed && polylines[i].points.length() >= 3 {
      abs_area(polylines[i].points)
    } else {
      0.0
    }
  })
  let probes : Array[Point?] = Array::makei(n, fn(i) {
    if polylines[i].closed && polylines[i].points.length() >= 3 {
      ring_interior_probe(polylines[i].points)
    } else {
      None
    }
  })
  for child = 0; child < n; child = child + 1 {
    let probe = match probes[child] {
      Some(p) => p
      None => continue
    }
    for parent = 0; parent < n; parent = parent + 1 {
      if child == parent {
        continue
      }
      if !polylines[parent].closed || polylines[parent].points.length() < 3 {
        continue
      }
      if areas[parent] > areas[child] + 1.0e-5 &&
        point_in_ring(probe, polylines[parent].points) {
        prereqs[parent].push(child)
      }
    }
  }
  prereqs
}

///|
/// Verify that every enclosed child contour appears strictly before its enclosing outer contour.
pub fn verify_inside_first(polylines : Array[Polyline]) -> Bool {
  let prereqs = build_containment_prereqs(polylines)
  for parent = 0; parent < polylines.length(); parent = parent + 1 {
    for child in prereqs[parent] {
      if child > parent {
        return false
      }
    }
  }
  true
}

///|
/// Sort polylines using dependency-aware Nearest-Neighbor (strict Inside-First when enabled)
/// with closed-loop entry-vertex rotation, open-stroke reversal, and dependency-safe 2-opt swap.
pub fn line_sort(
  polylines : Array[Polyline],
  start_point~ : Point = pt(0.0, 0.0),
  inside_first~ : Bool = true,
) -> Array[Polyline] {
  let n = polylines.length()
  if n <= 1 {
    if n == 1 && polylines[0].closed {
      return [rotate_ring_closest_to(polylines[0], start_point)]
    }
    return polylines.copy()
  }

  let prereqs = if inside_first {
    build_containment_prereqs(polylines)
  } else {
    Array::makei(n, fn(_) { [] })
  }

  let done : Array[Bool] = Array::make(n, false)
  let order_orig_idx : Array[Int32] = Array(capacity=n)
  let ordered : Array[Polyline] = Array(capacity=n)
  let mut head = start_point

  for _step = 0; _step < n; _step = _step + 1 {
    let mut best_idx = -1
    let mut best_dist = 1.0e30
    let mut best_rev = false
    for i = 0; i < n; i = i + 1 {
      if done[i] {
        continue
      }
      // Check all inside-first prerequisites are already cut
      let mut ready = true
      for child in prereqs[i] {
        if !done[child] {
          ready = false
          break
        }
      }
      if !ready {
        continue
      }
      let pl = polylines[i]
      if pl.closed {
        let rotated = rotate_ring_closest_to(pl, head)
        let d = dist(head, rotated.points[0])
        if d < best_dist {
          best_dist = d
          best_idx = i
          best_rev = false
        }
      } else {
        let d_fwd = dist(head, pl.points[0])
        let d_rev = dist(head, pl.points[pl.points.length() - 1])
        if d_fwd < best_dist {
          best_dist = d_fwd
          best_idx = i
          best_rev = false
        }
        if d_rev < best_dist {
          best_dist = d_rev
          best_idx = i
          best_rev = true
        }
      }
    }
    if best_idx < 0 {
      // Fallback if cyclic geometry prevented strict readiness
      for i = 0; i < n; i = i + 1 {
        if !done[i] {
          best_idx = i
          best_rev = false
          break
        }
      }
    }
    done[best_idx] = true
    let chosen = polylines[best_idx]
    let adjusted = if chosen.closed {
      rotate_ring_closest_to(chosen, head)
    } else if best_rev {
      { ..chosen, points: reverse_points(chosen.points), }
    } else {
      chosen
    }
    order_orig_idx.push(best_idx)
    ordered.push(adjusted)
    head = polyline_end(adjusted)
  }

  // Dependency-preserving pairwise adjacent & short-window 2-opt refinement
  if ordered.length() >= 3 {
    let mut improved = true
    let mut passes = 0
    while improved && passes < 8 {
      improved = false
      passes += 1
      for i = 0; i < ordered.length() - 1; i = i + 1 {
        let a_orig = order_orig_idx[i]
        let b_orig = order_orig_idx[i + 1]
        // Cannot swap if b_orig depends on a_orig
        let mut blocked = false
        for child in prereqs[b_orig] {
          if child == a_orig {
            blocked = true
            break
          }
        }
        if blocked {
          continue
        }
        let prev_end = if i == 0 {
          start_point
        } else {
          polyline_end(ordered[i - 1])
        }
        let has_next = i + 2 < ordered.length()
        let next_start = if has_next {
          ordered[i + 2].points[0]
        } else {
          pt(0.0, 0.0)
        }
        let cur_cost = dist(prev_end, ordered[i].points[0]) +
          dist(polyline_end(ordered[i]), ordered[i + 1].points[0]) +
          (if has_next {
            dist(polyline_end(ordered[i + 1]), next_start)
          } else {
            0.0
          })
        let swap_cost = dist(prev_end, ordered[i + 1].points[0]) +
          dist(polyline_end(ordered[i + 1]), ordered[i].points[0]) +
          (if has_next {
            dist(polyline_end(ordered[i]), next_start)
          } else {
            0.0
          })
        if swap_cost + 1.0e-5 < cur_cost {
          let tmp_pl = ordered[i]
          ordered[i] = ordered[i + 1]
          ordered[i + 1] = tmp_pl
          order_orig_idx[i] = b_orig
          order_orig_idx[i + 1] = a_orig
          improved = true
        }
      }
    }
  }
  ordered
}

///|
/// Run the full optimization pipeline on a Document and produce an OptimizeReport.
pub fn optimize_document(
  doc : Document,
  cfg : OptimizeConfig,
) -> (Document, OptimizeReport) {
  let raw_paths = doc.polylines.length()
  let raw_travel = total_travel_distance(doc.polylines, cfg.start_point)
  let mut cur = doc

  if cfg.occlude {
    cur = remove_hidden_lines(cur, eps=cfg.dedup_eps)
  }

  let mut dedup_removed = 0
  let mut dedup_saved = 0.0
  if cfg.dedup {
    let (deduped, stats) = deduplicate_shared_edges(cur, eps=cfg.dedup_eps)
    cur = deduped
    dedup_removed = stats.removed_segments
    dedup_saved = stats.saved_length
  }

  let merged = if cfg.merge_tol > 0.0 {
    line_merge(cur.polylines, tol=cfg.merge_tol)
  } else {
    cur.polylines
  }

  let simplified : Array[Polyline] = Array(capacity=merged.length())
  for pl in merged {
    let pts = if cfg.simplify_tol > 0.0 {
      simplify_points(pl.points, cfg.simplify_tol)
    } else {
      pl.points
    }
    if (pl.closed && pts.length() >= 3) || (!pl.closed && pts.length() >= 2) {
      simplified.push({ ..pl, points: pts, })
    }
  }
  cur = { ..cur, polylines: simplified, }

  if abs_d(cfg.kerf_width) > 1.0e-9 {
    cur = apply_kerf_to_doc(cur, cfg.kerf_width)
  } else {
    cur = { ..cur, polylines: classify_roles(cur.polylines), }
  }

  if cfg.tab_width > 0.0 {
    cur = apply_tabs_to_doc(cur, cfg.tab_width, cfg.tab_spacing)
  }

  let sorted = line_sort(
    cur.polylines,
    start_point=cfg.start_point,
    inside_first=cfg.inside_first,
  )
  let final_doc : Document = { ..cur, polylines: sorted, }
  let opt_travel = total_travel_distance(final_doc.polylines, cfg.start_point)
  let saved = max_d(0.0, raw_travel - opt_travel)
  let pct = if raw_travel > 1.0e-9 { saved / raw_travel * 100.0 } else { 0.0 }
  let report : OptimizeReport = {
    canvas_width_mm: final_doc.width,
    canvas_height_mm: final_doc.height,
    unit_note: final_doc.unit_note,
    raw_paths,
    optimized_paths: final_doc.polylines.length(),
    raw_travel,
    optimized_travel: opt_travel,
    travel_saved: saved,
    travel_reduction_pct: pct,
    cut_length: total_cut_length(final_doc.polylines),
    dedup_removed_segments: dedup_removed,
    dedup_saved_length: dedup_saved,
    pen_lifts_before: raw_paths,
    pen_lifts_after: final_doc.polylines.length(),
    inside_first_ok: verify_inside_first(final_doc.polylines),
  }
  (final_doc, report)
}
