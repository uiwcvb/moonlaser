///|
/// Industrial laser/CNC process type for multi-layer ordering.
#derive(Eq, @debug.Debug)
pub(all) enum ProcessKind {
  Score
  Cut
}

///|
/// Per-layer machining specification (feed rate, laser power, passes, optional Z stepdown).
#derive(Eq, @debug.Debug)
pub(all) struct LayerProcess {
  kind : ProcessKind
  feed_rate : Double
  laser_power : Int32
  passes : Int32
  stepdown_mm : Double
}

///|
pub fn default_layer_process(kind : ProcessKind) -> LayerProcess {
  match kind {
    Score =>
      {
        kind: Score,
        feed_rate: 1500.0,
        laser_power: 250,
        passes: 1,
        stepdown_mm: 0.0,
      }
    Cut =>
      {
        kind: Cut,
        feed_rate: 600.0,
        laser_power: 800,
        passes: 1,
        stepdown_mm: 0.0,
      }
  }
}

///|
/// Trapezoidal-acceleration kinematic machining time estimation.
#derive(Eq, @debug.Debug)
pub(all) struct JobTimeEstimate {
  cut_distance_mm : Double
  travel_distance_mm : Double
  cut_time_s : Double
  travel_time_s : Double
  total_time_s : Double
  segment_count : Int32
}

///|
fn trap_move_time(
  dist_mm : Double,
  speed_mm_min : Double,
  accel_mm_s2 : Double,
) -> Double {
  if dist_mm <= 1.0e-9 {
    return 0.0
  }
  let v = if speed_mm_min > 1.0 { speed_mm_min / 60.0 } else { 10.0 }
  let a = if accel_mm_s2 > 1.0 { accel_mm_s2 } else { 500.0 }
  let ramp_dist = v * v / a
  if dist_mm >= ramp_dist {
    // Full trapezoid: accel + cruise + decel
    2.0 * (v / a) + (dist_mm - ramp_dist) / v
  } else {
    // Triangular velocity profile
    2.0 * (dist_mm / a).sqrt()
  }
}

///|
/// Estimate realistic laser/plotter job time in seconds using trapezoidal acceleration kinematics.
pub fn estimate_job_time(
  doc : Document,
  feed_rate~ : Double = 600.0,
  travel_rate~ : Double = 3000.0,
  accel_mm_s2~ : Double = 500.0,
  passes~ : Int32 = 1,
) -> JobTimeEstimate {
  let p_count = if passes < 1 { 1 } else { passes }
  let mut cut_dist = 0.0
  let mut travel_dist = 0.0
  let mut cut_t = 0.0
  let mut travel_t = 0.0
  let mut segs : Int32 = 0
  let mut cur = pt(0.0, 0.0)

  for _p = 0; _p < p_count; _p = _p + 1 {
    for pl in doc.polylines {
      if pl.points.length() < 2 {
        continue
      }
      let p0 = pl.points[0]
      let td = dist(cur, p0)
      travel_dist += td
      travel_t += trap_move_time(td, travel_rate, accel_mm_s2)
      cur = p0
      for i = 1; i < pl.points.length(); i = i + 1 {
        let nxt = pl.points[i]
        let sd = dist(cur, nxt)
        cut_dist += sd
        cut_t += trap_move_time(sd, feed_rate, accel_mm_s2)
        segs += 1
        cur = nxt
      }
      if pl.closed {
        let cd = dist(cur, p0)
        cut_dist += cd
        cut_t += trap_move_time(cd, feed_rate, accel_mm_s2)
        segs += 1
        cur = p0
      }
    }
  }
  let home_d = dist(cur, pt(0.0, 0.0))
  travel_dist += home_d
  travel_t += trap_move_time(home_d, travel_rate, accel_mm_s2)
  {
    cut_distance_mm: cut_dist,
    travel_distance_mm: travel_dist,
    cut_time_s: cut_t,
    travel_time_s: travel_t,
    total_time_s: cut_t + travel_t,
    segment_count: segs,
  }
}

///|
/// Compute a waste-side pierce lead-in polyline for each closed contour (`OuterContour` starts outside
/// the contour; `InnerHole` starts inside the hole) so laser piercing never mars finished edges.
/// Converts closed loops into explicit closed vertex lists starting with the lead-in segment.
pub fn apply_lead_in(
  doc : Document,
  lead_length_mm : Double,
  angle_deg~ : Double = 45.0,
) -> Document {
  if lead_length_mm <= 1.0e-5 {
    return doc
  }
  let classified = classify_roles(doc.polylines)
  let rad = angle_deg * @math.PI / 180.0
  let cos_a = @math.cos(rad)
  let sin_a = @math.sin(rad)
  let out : Array[Polyline] = Array(capacity=classified.length())

  for pl in classified {
    if !pl.closed ||
      pl.points.length() < 3 ||
      pl.role == TabBridge ||
      pl.role == OpenStroke {
      out.push(pl)
      continue
    }
    let clean = clean_ring(pl.points, 1.0e-6)
    let m = clean.length()
    if m < 3 {
      out.push(pl)
      continue
    }
    // Find longest edge so the pierce lead-in joins away from tight corners
    let mut best_i = 0
    let mut best_len = -1.0
    for i = 0; i < m; i = i + 1 {
      let d = dist(clean[i], clean[(i + 1) % m])
      if d > best_len {
        best_len = d
        best_i = i
      }
    }
    let a = clean[best_i]
    let b = clean[(best_i + 1) % m]
    let mid = pt((a.x + b.x) * 0.5, (a.y + b.y) * 0.5)
    let edx = b.x - a.x
    let edy = b.y - a.y
    let elen = @math.hypot(edx, edy)
    if elen <= 1.0e-7 {
      out.push(pl)
      continue
    }
    let tx = edx / elen
    let ty = edy / elen
    // Outward normal for CCW ring is (ty, -tx); check via point_in_ring to guarantee waste side!
    let cand1_dir_x = -tx * cos_a + ty * sin_a
    let cand1_dir_y = -ty * cos_a - tx * sin_a
    let cand2_dir_x = -tx * cos_a - ty * sin_a
    let cand2_dir_y = -ty * cos_a + tx * sin_a
    let p_c1 = pt(
      mid.x + cand1_dir_x * lead_length_mm,
      mid.y + cand1_dir_y * lead_length_mm,
    )
    let p_c2 = pt(
      mid.x + cand2_dir_x * lead_length_mm,
      mid.y + cand2_dir_y * lead_length_mm,
    )
    let c1_inside = point_in_ring(p_c1, clean)
    let lead_start = match pl.role {
      OuterContour => if !c1_inside { p_c1 } else { p_c2 }
      InnerHole => if c1_inside { p_c1 } else { p_c2 }
      _ => p_c1
    }

    // Emit explicit open path: lead_start -> mid -> rest of ring -> mid
    let pts : Array[Point] = Array(capacity=m + 3)
    pts.push(lead_start)
    pts.push(mid)
    for k = 1; k <= m; k = k + 1 {
      pts.push(clean[(best_i + k) % m])
    }
    pts.push(mid)
    out.push({ ..pl, points: pts, closed: false, })
  }
  { ..doc, polylines: out, }
}

///|
fn resolve_layer_process(
  layer : String,
  processes : Map[String, LayerProcess],
  base_cfg : GCodeConfig,
) -> LayerProcess {
  match processes.get(layer) {
    Some(p) => p
    None => {
      let l = layer.to_lower()
      if l.contains("score") || l.contains("engrave") || l.contains("mark") {
        default_layer_process(Score)
      } else {
        {
          kind: Cut,
          feed_rate: base_cfg.feed_rate,
          laser_power: base_cfg.laser_power,
          passes: base_cfg.passes,
          stepdown_mm: 0.0,
        }
      }
    }
  }
}

///|
/// Emit industrial multi-layer GRBL G-code:
/// 1. Executes all `Score`/engraving layers before `Cut` layers (so parts never shift before scoring).
/// 2. Preserves inside-first ordering within `Cut` paths.
/// 3. Supports per-layer feed rate, laser power, pass count, and optional Z stepdown (`G1 Z-...`).
pub fn to_multilayer_gcode(
  doc : Document,
  processes : Map[String, LayerProcess],
  cfg : GCodeConfig,
) -> String {
  let score_pls : Array[(Polyline, LayerProcess)] = []
  let cut_pls : Array[(Polyline, LayerProcess)] = []
  for pl in doc.polylines {
    if pl.points.length() < 2 {
      continue
    }
    let proc = resolve_layer_process(pl.layer, processes, cfg)
    match proc.kind {
      Score => score_pls.push((pl, proc))
      Cut => cut_pls.push((pl, proc))
    }
  }

  let sb = StringBuilder()
  sb.write_string("; Generated by moonlaser v0.1.0 (multilayer CAM)\n")
  sb.write_string(
    "; Physical canvas: \{fmt_num(doc.width)} x \{fmt_num(doc.height)} mm | \{doc.unit_note}\n",
  )
  sb.write_string("G21 ; Millimeters\n")
  sb.write_string("G90 ; Absolute coordinates\n")
  sb.write_string("M5 ; Laser off\n")

  let ordered : Array[(Polyline, LayerProcess)] = []
  for item in score_pls {
    ordered.push(item)
  }
  for item in cut_pls {
    ordered.push(item)
  }

  let mut has_z = false
  for item in ordered {
    if item.1.stepdown_mm > 1.0e-5 {
      has_z = true
      break
    }
  }

  for item in ordered {
    let (pl, proc) = item
    let passes = if proc.passes < 1 { 1 } else { proc.passes }
    let power = if proc.laser_power < 0 {
      0
    } else if proc.laser_power > 1000 {
      1000
    } else {
      proc.laser_power
    }
    let p0 = pl.points[0]
    let y0 = if cfg.flip_y { doc.height - p0.y } else { p0.y }
    sb.write_string("; Layer \{pl.layer}\n")
    for pass = 1; pass <= passes; pass = pass + 1 {
      sb.write_string(
        "G0 X\{fmt_num(p0.x)} Y\{fmt_num(y0)} F\{fmt_num(cfg.travel_rate)}\n",
      )
      if proc.stepdown_mm > 1.0e-5 {
        let z_depth = -proc.stepdown_mm * pass.to_double()
        sb.write_string("G1 Z\{fmt_num(z_depth)} F\{fmt_num(proc.feed_rate)}\n")
      }
      sb.write_string("M3 S\{power}\n")
      for i = 1; i < pl.points.length(); i = i + 1 {
        let p = pl.points[i]
        let py = if cfg.flip_y { doc.height - p.y } else { p.y }
        sb.write_string(
          "G1 X\{fmt_num(p.x)} Y\{fmt_num(py)} F\{fmt_num(proc.feed_rate)}\n",
        )
      }
      if pl.closed {
        sb.write_string(
          "G1 X\{fmt_num(p0.x)} Y\{fmt_num(y0)} F\{fmt_num(proc.feed_rate)}\n",
        )
      }
      sb.write_string("M5\n")
    }
  }
  if has_z {
    sb.write_string("G0 Z0\n")
  }
  sb.write_string("G0 X0 Y0\n")
  sb.write_string("M2\n")
  sb.to_string()
}
