///|
/// Summary of thermal-spacing metrics across an ordered toolpath sequence.
#derive(Eq, @debug.Debug)
pub(all) struct ThermalStats {
  path_count : Int32
  min_step_dist : Double
  avg_step_dist : Double
  violations : Int32
  min_cooling_dist_mm : Double
}

///|
/// Compute geometric centroid of a polyline's vertices.
pub fn polyline_centroid(pl : Polyline) -> Point {
  let n = pl.points.length()
  if n == 0 {
    return pt(0.0, 0.0)
  }
  let mut sx = 0.0
  let mut sy = 0.0
  for p in pl.points {
    sx += p.x
    sy += p.y
  }
  pt(sx / n.to_double(), sy / n.to_double())
}

///|
/// Evaluate minimum/average consecutive centroid jump distances and cooling violations.
pub fn evaluate_thermal_stats(
  polylines : Array[Polyline],
  min_cooling_dist_mm : Double,
) -> ThermalStats {
  let n = polylines.length()
  if n <= 1 {
    return {
      path_count: n,
      min_step_dist: 0.0,
      avg_step_dist: 0.0,
      violations: 0,
      min_cooling_dist_mm,
    }
  }
  let mut min_step = 1.0e30
  let mut sum_step = 0.0
  let mut violations : Int32 = 0
  let mut prev = polyline_centroid(polylines[0])
  for i = 1; i < n; i = i + 1 {
    let cur = polyline_centroid(polylines[i])
    let d = dist(prev, cur)
    if d < min_step {
      min_step = d
    }
    sum_step += d
    if min_cooling_dist_mm > 1.0e-6 && d + 1.0e-5 < min_cooling_dist_mm {
      violations += 1
    }
    prev = cur
  }
  let steps = (n - 1).to_double()
  {
    path_count: n,
    min_step_dist: min_step,
    avg_step_dist: sum_step / steps,
    violations,
    min_cooling_dist_mm,
  }
}

///|
/// Build inside-first dependency indices: `prereqs[parent]` holds indices that must execute before `parent`.
fn thermal_prereqs(polylines : Array[Polyline]) -> Array[Array[Int32]] {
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
fn rotate_closed_entry(pl : Polyline, target : Point) -> Polyline {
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
/// Reorder cut paths using a thermal-aware distance-constrained scheduler that enforces
/// at least `min_cooling_dist_mm` between consecutive cut centroids whenever distant
/// ready candidates remain, while preserving optional Inside-First ordering.
pub fn order_cuts_thermal(
  polylines : Array[Polyline],
  min_cooling_dist_mm : Double,
  inside_first~ : Bool = true,
  start_point~ : Point = pt(0.0, 0.0),
) -> (Array[Polyline], ThermalStats) {
  let n = polylines.length()
  if n <= 1 || min_cooling_dist_mm <= 1.0e-6 {
    let copy_pls = polylines.copy()
    return (copy_pls, evaluate_thermal_stats(copy_pls, min_cooling_dist_mm))
  }

  let centroids : Array[Point] = Array::makei(n, fn(i) {
    polyline_centroid(polylines[i])
  })
  let prereqs = if inside_first {
    thermal_prereqs(polylines)
  } else {
    Array::makei(n, fn(_) { [] })
  }

  let done : Array[Bool] = Array::make(n, false)
  let ordered : Array[Polyline] = Array(capacity=n)
  let mut last_c = start_point
  let mut head = start_point

  for step = 0; step < n; step = step + 1 {
    // Collect all ready (prereqs satisfied) unvisited indices
    let ready_list : Array[Int32] = []
    for i = 0; i < n; i = i + 1 {
      if done[i] {
        continue
      }
      let mut ok = true
      for child in prereqs[i] {
        if !done[child] {
          ok = false
          break
        }
      }
      if ok {
        ready_list.push(i)
      }
    }
    if ready_list.is_empty() {
      for i = 0; i < n; i = i + 1 {
        if !done[i] {
          ready_list.push(i)
          break
        }
      }
    }

    let mut chosen = ready_list[0]
    if step == 0 {
      // Pick ready candidate closest to origin/start_point (or highest local cluster density)
      let mut best_d = 1.0e30
      for idx in ready_list {
        let d = dist(start_point, centroids[idx])
        if d < best_d {
          best_d = d
          chosen = idx
        }
      }
    } else {
      // Filter ready candidates that satisfy min_cooling_dist_mm from last_c
      let far_cands : Array[Int32] = []
      for idx in ready_list {
        if dist(last_c, centroids[idx]) + 1.0e-5 >= min_cooling_dist_mm {
          far_cands.push(idx)
        }
      }
      if !far_cands.is_empty() {
        // Among valid far candidates, break cluster bottlenecks first:
        // prefer candidate with the most remaining nearby peers (< min_cooling_dist_mm)
        // so dense clusters don't get stranded at the end; tie-break by shortest travel.
        let mut best_score = -1
        let mut best_d = 1.0e30
        for idx in far_cands {
          let mut crowd = 0
          for j = 0; j < n; j = j + 1 {
            if !done[j] &&
              j != idx &&
              dist(centroids[idx], centroids[j]) < min_cooling_dist_mm {
              crowd += 1
            }
          }
          let d = dist(last_c, centroids[idx])
          if crowd > best_score || (crowd == best_score && d < best_d) {
            best_score = crowd
            best_d = d
            chosen = idx
          }
        }
      } else {
        // Fallback when no distant ready candidate exists: maximize distance from hot zone
        let mut max_d_val = -1.0
        for idx in ready_list {
          let d = dist(last_c, centroids[idx])
          if d > max_d_val {
            max_d_val = d
            chosen = idx
          }
        }
      }
    }

    done[chosen] = true
    let pl = rotate_closed_entry(polylines[chosen], head)
    ordered.push(pl)
    last_c = centroids[chosen]
    head = if pl.closed {
      pl.points[0]
    } else {
      pl.points[pl.points.length() - 1]
    }
  }

  let stats = evaluate_thermal_stats(ordered, min_cooling_dist_mm)
  (ordered, stats)
}
