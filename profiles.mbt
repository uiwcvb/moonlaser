///|
/// Built-in laser cutter / pen plotter machine & material preset.
#derive(Eq, @debug.Debug)
pub(all) struct MachineProfile {
  name : String
  description : String
  machine_kind : String
  feed_rate : Double
  travel_rate : Double
  laser_power : Int32
  default_kerf_mm : Double
  stepdown_mm : Double
  accel_mm_s2 : Double
  passes : Int32
}

///|
/// Structured industrial CAM job report across geometry, timing, nesting, tabs, hatch, and thermal metrics.
#derive(Eq, @debug.Debug)
pub(all) struct JobReport {
  job_name : String
  machine_profile : String
  bbox_min_x : Double
  bbox_min_y : Double
  bbox_max_x : Double
  bbox_max_y : Double
  width_mm : Double
  height_mm : Double
  path_count : Int32
  cut_length_mm : Double
  travel_length_mm : Double
  estimated_time_s : Double
  nesting_sheets : Int32
  nesting_utilization_pct : Double
  tab_count : Int32
  hatch_segments : Int32
  thermal_min_step_mm : Double
  thermal_violations : Int32
}

///|
/// Return all built-in industrial laser & pen-plotter profiles.
pub fn list_machine_profiles() -> Array[MachineProfile] {
  [
    {
      name: "diode_10w",
      description: "10W optical diode laser (3mm basswood / birch plywood)",
      machine_kind: "laser_diode",
      feed_rate: 420.0,
      travel_rate: 3000.0,
      laser_power: 850,
      default_kerf_mm: 0.15,
      stepdown_mm: 0.0,
      accel_mm_s2: 400.0,
      passes: 1,
    },
    {
      name: "co2_60w",
      description: "60W CO2 laser cutter (3-5mm cast acrylic / plywood)",
      machine_kind: "laser_co2",
      feed_rate: 1200.0,
      travel_rate: 4500.0,
      laser_power: 780,
      default_kerf_mm: 0.20,
      stepdown_mm: 0.0,
      accel_mm_s2: 800.0,
      passes: 1,
    },
    {
      name: "axidraw_v3",
      description: "AxiDraw V3 precision pen plotter (0.4mm technical fineliner)",
      machine_kind: "pen_plotter",
      feed_rate: 2400.0,
      travel_rate: 4800.0,
      laser_power: 0,
      default_kerf_mm: 0.0,
      stepdown_mm: 0.0,
      accel_mm_s2: 1000.0,
      passes: 1,
    },
    {
      name: "fiber_20w",
      description: "20W pulsed fiber laser (0.3mm brass/stainless multi-pass)",
      machine_kind: "laser_fiber",
      feed_rate: 1800.0,
      travel_rate: 6000.0,
      laser_power: 950,
      default_kerf_mm: 0.05,
      stepdown_mm: 0.15,
      accel_mm_s2: 1200.0,
      passes: 3,
    },
  ]
}

///|
/// Look up a built-in machine profile by name (case-insensitive).
pub fn get_machine_profile(name : String) -> MachineProfile? {
  let key = name.trim().to_owned().to_lower()
  for p in list_machine_profiles() {
    if p.name == key {
      return Some(p)
    }
  }
  None
}

///|
/// Compute a JobReport summarizing document geometry, kinematic time, nesting, tabs, hatch, and thermal stats.
pub fn build_job_report(
  job_name : String,
  doc : Document,
  machine_profile~ : String = "custom",
  feed_rate~ : Double = 600.0,
  travel_rate~ : Double = 3000.0,
  accel_mm_s2~ : Double = 500.0,
  passes~ : Int32 = 1,
  nesting_sheets~ : Int32 = 1,
  nesting_utilization_pct~ : Double = 0.0,
  tab_count~ : Int32 = 0,
  hatch_segments~ : Int32 = 0,
  thermal_min_step_mm~ : Double = 0.0,
  thermal_violations~ : Int32 = 0,
) -> JobReport {
  let all_pts : Array[Point] = []
  for pl in doc.polylines {
    for p in pl.points {
      all_pts.push(p)
    }
  }
  let (min_x, min_y, max_x, max_y) = match bbox_of_points(all_pts) {
    Some(bb) => (bb.min_x, bb.min_y, bb.max_x, bb.max_y)
    None => (0.0, 0.0, 0.0, 0.0)
  }
  let est = estimate_job_time(
    doc,
    feed_rate~,
    travel_rate~,
    accel_mm_s2~,
    passes~,
  )
  {
    job_name,
    machine_profile,
    bbox_min_x: min_x,
    bbox_min_y: min_y,
    bbox_max_x: max_x,
    bbox_max_y: max_y,
    width_mm: max_x - min_x,
    height_mm: max_y - min_y,
    path_count: doc.polylines.length(),
    cut_length_mm: est.cut_distance_mm,
    travel_length_mm: est.travel_distance_mm,
    estimated_time_s: est.total_time_s,
    nesting_sheets,
    nesting_utilization_pct,
    tab_count,
    hatch_segments,
    thermal_min_step_mm,
    thermal_violations,
  }
}

///|
fn json_escape(s : String) -> String {
  let sb = StringBuilder()
  for ch in s {
    if ch == '"' {
      sb.write_string("\\\"")
    } else if ch == '\\' {
      sb.write_string("\\\\")
    } else if ch == '\n' {
      sb.write_string("\\n")
    } else if ch == '\r' {
      sb.write_string("\\r")
    } else if ch == '\t' {
      sb.write_string("\\t")
    } else {
      sb.write_char(ch)
    }
  }
  sb.to_string()
}

///|
/// Serialize a JobReport into deterministic, valid JSON.
pub fn build_job_report_json(r : JobReport) -> String {
  let sb = StringBuilder()
  sb.write_string("{\n")
  sb.write_string("  \"job_name\": \"\{json_escape(r.job_name)}\",\n")
  sb.write_string(
    "  \"machine_profile\": \"\{json_escape(r.machine_profile)}\",\n",
  )
  sb.write_string("  \"bbox\": {\n")
  sb.write_string("    \"min_x\": \{fmt_num(r.bbox_min_x)},\n")
  sb.write_string("    \"min_y\": \{fmt_num(r.bbox_min_y)},\n")
  sb.write_string("    \"max_x\": \{fmt_num(r.bbox_max_x)},\n")
  sb.write_string("    \"max_y\": \{fmt_num(r.bbox_max_y)},\n")
  sb.write_string("    \"width_mm\": \{fmt_num(r.width_mm)},\n")
  sb.write_string("    \"height_mm\": \{fmt_num(r.height_mm)}\n")
  sb.write_string("  },\n")
  sb.write_string("  \"path_count\": \{r.path_count},\n")
  sb.write_string("  \"cut_length_mm\": \{fmt_num(r.cut_length_mm)},\n")
  sb.write_string("  \"travel_length_mm\": \{fmt_num(r.travel_length_mm)},\n")
  sb.write_string("  \"estimated_time_s\": \{fmt_num(r.estimated_time_s)},\n")
  sb.write_string("  \"nesting_sheets\": \{r.nesting_sheets},\n")
  sb.write_string(
    "  \"nesting_utilization_pct\": \{fmt_num(r.nesting_utilization_pct)},\n",
  )
  sb.write_string("  \"tab_count\": \{r.tab_count},\n")
  sb.write_string("  \"hatch_segments\": \{r.hatch_segments},\n")
  sb.write_string(
    "  \"thermal_min_step_mm\": \{fmt_num(r.thermal_min_step_mm)},\n",
  )
  sb.write_string("  \"thermal_violations\": \{r.thermal_violations}\n")
  sb.write_string("}")
  sb.to_string()
}
