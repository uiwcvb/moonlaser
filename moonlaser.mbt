///|
pub fn version() -> String {
  "0.1.0"
}

///|
/// Format an OptimizeReport into a human-readable engineering summary.
pub fn format_report(name : String, r : OptimizeReport) -> String {
  let sb = StringBuilder()
  sb.write_string("=== \{name} ===\n")
  sb.write_string(
    "Physical size:  \{fmt_num(r.canvas_width_mm)} x \{fmt_num(r.canvas_height_mm)} mm (\{r.unit_note})\n",
  )
  sb.write_string("Paths:          \{r.raw_paths} -> \{r.optimized_paths}\n")
  sb.write_string("Cut length:     \{fmt_num(r.cut_length)} mm\n")
  sb.write_string(
    "Dedup saved:    \{r.dedup_removed_segments} segments (\{fmt_num(r.dedup_saved_length)} mm)\n",
  )
  sb.write_string(
    "Rapid travel:   \{fmt_num(r.raw_travel)} mm -> \{fmt_num(r.optimized_travel)} mm (-\{fmt_num(r.travel_reduction_pct)}%)\n",
  )
  sb.write_string("Inside-First:   \{r.inside_first_ok}\n")
  sb.to_string()
}

///|
/// Serialize an OptimizeReport as deterministic JSON for CI & automation pipelines.
pub fn report_to_json(name : String, r : OptimizeReport) -> String {
  let sb = StringBuilder()
  sb.write_string("{")
  sb.write_string("\"name\":\"\{name}\",")
  sb.write_string("\"canvas_width_mm\":\{fmt_num(r.canvas_width_mm)},")
  sb.write_string("\"canvas_height_mm\":\{fmt_num(r.canvas_height_mm)},")
  sb.write_string("\"unit_note\":\"\{r.unit_note}\",")
  sb.write_string("\"raw_paths\":\{r.raw_paths},")
  sb.write_string("\"optimized_paths\":\{r.optimized_paths},")
  sb.write_string("\"raw_travel\":\{fmt_num(r.raw_travel)},")
  sb.write_string("\"optimized_travel\":\{fmt_num(r.optimized_travel)},")
  sb.write_string("\"travel_saved\":\{fmt_num(r.travel_saved)},")
  sb.write_string(
    "\"travel_reduction_pct\":\{fmt_num(r.travel_reduction_pct)},",
  )
  sb.write_string("\"cut_length\":\{fmt_num(r.cut_length)},")
  sb.write_string("\"dedup_removed_segments\":\{r.dedup_removed_segments},")
  sb.write_string("\"dedup_saved_length\":\{fmt_num(r.dedup_saved_length)},")
  sb.write_string("\"inside_first_ok\":\{r.inside_first_ok}")
  sb.write_string("}")
  sb.to_string()
}

///|
/// Compact single-line status bar inspired by ego-browser CLI conventions.
pub fn format_status_line(cmd : String, r : OptimizeReport) -> String {
  "[moonlaser v0.1.0 \{cmd}: size=\{fmt_num(r.canvas_width_mm)}x\{fmt_num(r.canvas_height_mm)}mm, paths=\{r.raw_paths}->\{r.optimized_paths}, travel=\{fmt_num(r.raw_travel)}->\{fmt_num(r.optimized_travel)}mm (-\{fmt_num(r.travel_reduction_pct)}%), dedup_saved=\{fmt_num(r.dedup_saved_length)}mm, inside_first=\{r.inside_first_ok}]"
}

///|
/// High-level industrial CAM pipeline configuration combining cleanup, kerf, nesting,
/// hatching, holding tabs, thermal sequencing, lead-in, and machine profile presets.
#derive(Eq, @debug.Debug)
pub(all) struct CamPipelineConfig {
  optimize : OptimizeConfig
  nest_sheet : SheetSpec?
  tab_cfg : TabConfig?
  hatch_cfg : HatchConfig?
  thermal_min_dist_mm : Double
  lead_in_mm : Double
  profile_name : String
  feed_rate : Double
  travel_rate : Double
  laser_power : Int32
  accel_mm_s2 : Double
  passes : Int32
}

///|
pub fn default_cam_pipeline_config() -> CamPipelineConfig {
  {
    optimize: default_optimize_config(),
    nest_sheet: None,
    tab_cfg: None,
    hatch_cfg: None,
    thermal_min_dist_mm: 0.0,
    lead_in_mm: 0.0,
    profile_name: "custom",
    feed_rate: 600.0,
    travel_rate: 3000.0,
    laser_power: 800,
    accel_mm_s2: 500.0,
    passes: 1,
  }
}

///|
/// Complete output of the industrial CAM pipeline.
#derive(Eq, @debug.Debug)
pub(all) struct CamPipelineOutcome {
  primary_doc : Document
  sheets : Array[Document]
  optimize_report : OptimizeReport
  job_report : JobReport
  nesting_result : NestingResult?
  thermal_stats : ThermalStats
  tab_count : Int32
  hatch_segments : Int32
}

///|
fn process_single_sheet_cam(
  doc : Document,
  cfg : CamPipelineConfig,
) -> (Document, Int32, Int32, ThermalStats) {
  let classified = classify_roles(doc.polylines)
  let base_doc : Document = { ..doc, polylines: classified, }

  let (hatch_lines, hatch_count) = match cfg.hatch_cfg {
    Some(hc) => generate_doc_hatch_lines(base_doc, hc)
    None => ([], 0)
  }

  let (tabbed_cuts, tab_count) = match cfg.tab_cfg {
    Some(tc) => apply_tabs_to_paths(classified, tc)
    None =>
      if cfg.optimize.tab_width > 0.0 {
        let tc = default_tab_config(
          tab_count=0,
          tab_spacing_mm=cfg.optimize.tab_spacing,
          tab_width_mm=cfg.optimize.tab_width,
          outer_only=true,
        )
        apply_tabs_to_paths(classified, tc)
      } else {
        (classified, 0)
      }
  }

  let (ordered_cuts, t_stats) = if cfg.thermal_min_dist_mm > 1.0e-5 {
    order_cuts_thermal(
      tabbed_cuts,
      cfg.thermal_min_dist_mm,
      inside_first=cfg.optimize.inside_first,
      start_point=cfg.optimize.start_point,
    )
  } else {
    let sorted = line_sort(
      tabbed_cuts,
      start_point=cfg.optimize.start_point,
      inside_first=cfg.optimize.inside_first,
    )
    (sorted, evaluate_thermal_stats(sorted, 0.0))
  }

  // Apply pierce lead-in AFTER inside-first / thermal ordering so closed rings keep their topological deps
  // and open lead-in strokes are not reversed by line_sort.
  let cuts_final = if cfg.lead_in_mm > 1.0e-5 {
    apply_lead_in({ ..base_doc, polylines: ordered_cuts, }, cfg.lead_in_mm).polylines
  } else {
    ordered_cuts
  }

  // Execute hatch infill before cutting contours so parts remain anchored to the sheet
  let combined : Array[Polyline] = Array(
    capacity=hatch_lines.length() + cuts_final.length(),
  )
  for h in hatch_lines {
    combined.push(h)
  }
  for c in cuts_final {
    combined.push(c)
  }
  ({ ..base_doc, polylines: combined, }, tab_count, hatch_count, t_stats)
}

///|
/// Execute the end-to-end industrial CAM pipeline on a parsed Document.
pub fn run_cam_pipeline(
  job_name : String,
  raw_doc : Document,
  cfg : CamPipelineConfig,
) -> CamPipelineOutcome {
  let raw_paths = raw_doc.polylines.length()
  let raw_travel = total_travel_distance(
    raw_doc.polylines,
    cfg.optimize.start_point,
  )

  // Step 1: Cleanup & kerf compensation without splitting tabs/ordering yet
  let pre_cfg : OptimizeConfig = {
    ..cfg.optimize,
    tab_width: 0.0,
    inside_first: false,
  }
  let mut cur = raw_doc
  if pre_cfg.occlude {
    cur = remove_hidden_lines(cur, eps=pre_cfg.dedup_eps)
  }
  let mut dedup_removed : Int32 = 0
  let mut dedup_saved = 0.0
  if pre_cfg.dedup {
    let (deduped, stats) = deduplicate_shared_edges(cur, eps=pre_cfg.dedup_eps)
    cur = deduped
    dedup_removed = stats.removed_segments
    dedup_saved = stats.saved_length
  }
  let merged = if pre_cfg.merge_tol > 0.0 {
    line_merge(cur.polylines, tol=pre_cfg.merge_tol)
  } else {
    cur.polylines
  }
  let simplified : Array[Polyline] = Array(capacity=merged.length())
  for pl in merged {
    let pts = if pre_cfg.simplify_tol > 0.0 {
      simplify_points(pl.points, pre_cfg.simplify_tol)
    } else {
      pl.points
    }
    if (pl.closed && pts.length() >= 3) || (!pl.closed && pts.length() >= 2) {
      simplified.push({ ..pl, points: pts, })
    }
  }
  cur = { ..cur, polylines: simplified, }
  if abs_d(pre_cfg.kerf_width) > 1.0e-9 {
    cur = apply_kerf_to_doc(cur, pre_cfg.kerf_width)
  } else {
    cur = { ..cur, polylines: classify_roles(cur.polylines), }
  }

  // Step 2: Optional 2D BLF auto-nesting onto sheet(s)
  let nest_res = match cfg.nest_sheet {
    Some(spec) => Some(nest_document_blf(cur, spec))
    None => None
  }
  let raw_sheets : Array[Document] = match nest_res {
    Some(nr) =>
      if nr.sheets.is_empty() {
        [{ ..cur, polylines: [], }]
      } else {
        nr.sheets
      }
    None => [cur]
  }

  // Step 3: Per-sheet hatch, holding tabs, lead-in, and thermal/TSP sequencing
  let processed_sheets : Array[Document] = Array(capacity=raw_sheets.length())
  let mut total_tabs : Int32 = 0
  let mut total_hatches : Int32 = 0
  let mut primary_thermal = evaluate_thermal_stats([], cfg.thermal_min_dist_mm)
  for idx = 0; idx < raw_sheets.length(); idx = idx + 1 {
    let (s_doc, t_cnt, h_cnt, t_st) = process_single_sheet_cam(
      raw_sheets[idx],
      cfg,
    )
    processed_sheets.push(s_doc)
    total_tabs += t_cnt
    total_hatches += h_cnt
    if idx == 0 {
      primary_thermal = t_st
    }
  }

  let primary_doc = processed_sheets[0]
  let opt_travel = total_travel_distance(
    primary_doc.polylines,
    cfg.optimize.start_point,
  )
  let saved = max_d(0.0, raw_travel - opt_travel)
  let pct = if raw_travel > 1.0e-9 { saved / raw_travel * 100.0 } else { 0.0 }
  let optimize_report : OptimizeReport = {
    canvas_width_mm: primary_doc.width,
    canvas_height_mm: primary_doc.height,
    unit_note: primary_doc.unit_note,
    raw_paths,
    optimized_paths: primary_doc.polylines.length(),
    raw_travel,
    optimized_travel: opt_travel,
    travel_saved: saved,
    travel_reduction_pct: pct,
    cut_length: total_cut_length(primary_doc.polylines),
    dedup_removed_segments: dedup_removed,
    dedup_saved_length: dedup_saved,
    pen_lifts_before: raw_paths,
    pen_lifts_after: primary_doc.polylines.length(),
    inside_first_ok: verify_inside_first(primary_doc.polylines),
  }

  let (nest_sheets, nest_util) = match nest_res {
    Some(nr) => (nr.sheet_count, nr.utilization_pct)
    None => (1, 0.0)
  }
  let job_report = build_job_report(
    job_name,
    primary_doc,
    machine_profile=cfg.profile_name,
    feed_rate=cfg.feed_rate,
    travel_rate=cfg.travel_rate,
    accel_mm_s2=cfg.accel_mm_s2,
    passes=cfg.passes,
    nesting_sheets=nest_sheets,
    nesting_utilization_pct=nest_util,
    tab_count=total_tabs,
    hatch_segments=total_hatches,
    thermal_min_step_mm=primary_thermal.min_step_dist,
    thermal_violations=primary_thermal.violations,
  )
  {
    primary_doc,
    sheets: processed_sheets,
    optimize_report,
    job_report,
    nesting_result: nest_res,
    thermal_stats: primary_thermal,
    tab_count: total_tabs,
    hatch_segments: total_hatches,
  }
}

///|
fn split_pair(s : String, sep : String) -> (String, String)? {
  match s.find(sep) {
    Some(pos) => {
      let left = s[:pos].to_owned()
      let right = s[pos + sep.length():].to_owned()
      Some((left, right))
    }
    None => None
  }
}

///|
/// Parse `<W>x<H>` sheet dimensions in millimeters (e.g. `"300x200"`).
pub fn parse_nest_dims(s : String) -> (Double, Double)? {
  let lower = s.trim().to_owned().to_lower()
  match split_pair(lower, "x") {
    Some((w_str, h_str)) => {
      let w = @string.parse_double(w_str) catch { _ => -1.0 }
      let h = @string.parse_double(h_str) catch { _ => -1.0 }
      if w > 0.0 && h > 0.0 {
        Some((w, h))
      } else {
        None
      }
    }
    None => None
  }
}

///|
/// Parse `<count>:<width>` or `<width>` holding tab CLI specification.
pub fn parse_tabs_spec(s : String, tab_spacing : Double) -> TabConfig {
  match split_pair(s, ":") {
    Some((cnt_str, width_str)) => {
      let count = @string.parse_int(cnt_str) catch { _ => 0 }
      let width = @string.parse_double(width_str) catch { _ => 0.0 }
      default_tab_config(
        tab_count=count,
        tab_spacing_mm=tab_spacing,
        tab_width_mm=width,
      )
    }
    None => {
      let width = @string.parse_double(s) catch { _ => 0.0 }
      default_tab_config(
        tab_count=0,
        tab_spacing_mm=tab_spacing,
        tab_width_mm=width,
      )
    }
  }
}

///|
/// Parse `<spacing>:<angle>` or `<spacing>` hatch CLI specification.
pub fn parse_hatch_spec(s : String, cross_hatch : Bool) -> HatchConfig {
  match split_pair(s, ":") {
    Some((sp_str, ang_str)) => {
      let sp = @string.parse_double(sp_str) catch { _ => 2.0 }
      let ang = @string.parse_double(ang_str) catch { _ => 0.0 }
      default_hatch_config(
        spacing_mm=if sp > 0.0 { sp } else { 2.0 },
        angle_deg=ang,
        cross_hatch~,
      )
    }
    None => {
      let sp = @string.parse_double(s) catch { _ => 2.0 }
      default_hatch_config(
        spacing_mm=if sp > 0.0 { sp } else { 2.0 },
        angle_deg=0.0,
        cross_hatch~,
      )
    }
  }
}

///|
/// Progressive-disclosure agent usage guide (`moonlaser skill`), inspired by ego-browser.
pub fn agent_skill_guide() -> String {
  let sb = StringBuilder()
  sb.write_string("[moonlaser:skill] moonlaser usage guide v0.1.0\n\n")
  sb.write_string(
    "# moonlaser — Industrial Laser-Cut & Plotter CAM Suite\n\n",
  )
  sb.write_string("## Core workflow\n")
  sb.write_string(
    "Run one command per pass; every command prints a compact single-line status footer.\n\n",
  )
  sb.write_string("## Commands\n")
  sb.write_string(
    "- `moonlaser optimize <in.svg|in.dxf> [--out <out.svg|out.dxf>] [--visual <vis.svg>] [--gcode <out.gcode>] [--hpgl <out.plt>] [--kerf 0.2] [--nest 300x200] [--spacing 2.0] [--tabs <count>:<width>] [--hatch <spacing>:<angle>] [--cross-hatch] [--thermal <min_dist>] [--profile <name>] [--report <out.json>] [--occlude] [--dpi 96] [--unit-mm <mm>]`\n",
  )
  sb.write_string(
    "- `moonlaser dedup <in.svg> [--out <out.svg>] [--eps 0.01]`  Remove shared overlapping cut lines.\n",
  )
  sb.write_string(
    "- `moonlaser kerf <in.svg> --kerf <mm> [--out <out.svg>]`   Expand outer contours (+k/2), shrink holes (-k/2).\n",
  )
  sb.write_string(
    "- `moonlaser occlude <in.svg> [--out <out.svg>]`             Hidden-line removal in SVG layer order.\n",
  )
  sb.write_string(
    "- `moonlaser gcode <in.svg> [--out <out.gcode>] [--profile co2_60w] [--feed 600] [--travel 3000] [--power 800] [--passes 1]`\n",
  )
  sb.write_string(
    "- `moonlaser benchmark`                                      Run built-in multi-fixture benchmarks.\n",
  )
  sb.write_string(
    "- `moonlaser skill`                                          Print this version-matched guide.\n\n",
  )
  sb.write_string(
    "Profiles: `diode_10w`, `co2_60w`, `axidraw_v3`, `fiber_20w`.\n",
  )
  sb.write_string("[moonlaser:skill] end of guide v0.1.0\n")
  sb.to_string()
}

///|
/// Built-in benchmark suite exercising dedup, inside-first kerf, and hidden-line occlusion.
pub fn run_builtin_benchmarks() -> Array[(String, OptimizeReport)] {
  let box_svg =
    #|<svg xmlns="http://www.w3.org/2000/svg" width="240mm" height="180mm" viewBox="0 0 240 180">
    #|  <path d="M 10 10 L 30 10 L 30 13 L 50 13 L 50 10 L 90 10 L 90 35 L 87 35 L 87 55 L 90 55 L 90 80 L 10 80 Z" />
    #|  <path d="M 90 10 L 170 10 L 170 80 L 90 80 L 90 55 L 93 55 L 93 35 L 90 35 Z" />
    #|  <rect x="10" y="80" width="80" height="60" />
    #|  <rect x="90" y="80" width="80" height="60" />
    #|  <circle cx="25" cy="125" r="4" />
    #|  <circle cx="155" cy="25" r="4" />
    #|  <circle cx="75" cy="95" r="4" />
    #|  <circle cx="105" cy="125" r="4" />
    #|</svg>
  let gasket_svg =
    #|<svg xmlns="http://www.w3.org/2000/svg" width="200mm" height="160mm" viewBox="0 0 200 160">
    #|  <path d="M 20 30 L 30 20 L 170 20 L 180 30 L 180 130 L 170 140 L 30 140 L 20 130 Z" />
    #|  <circle cx="100" cy="80" r="28" />
    #|  <rect x="94" y="46" width="12" height="10" />
    #|  <circle cx="165" cy="125" r="6" />
    #|  <circle cx="35" cy="35" r="6" />
    #|  <circle cx="165" cy="35" r="6" />
    #|  <circle cx="35" cy="125" r="6" />
    #|  <circle cx="100" cy="125" r="5" />
    #|  <circle cx="100" cy="35" r="5" />
    #|</svg>
  let buildings_svg =
    #|<svg xmlns="http://www.w3.org/2000/svg" width="220mm" height="160mm" viewBox="0 0 220 160">
    #|  <rect x="20" y="30" width="180" height="110" />
    #|  <line x1="20" y1="60" x2="200" y2="60" />
    #|  <line x1="20" y1="90" x2="200" y2="90" />
    #|  <line x1="20" y1="120" x2="200" y2="120" />
    #|  <line x1="60" y1="30" x2="60" y2="140" />
    #|  <line x1="110" y1="30" x2="110" y2="140" />
    #|  <line x1="160" y1="30" x2="160" y2="140" />
    #|  <polygon points="45,140 45,50 95,25 145,50 145,140" />
    #|  <rect x="95" y="45" width="75" height="95" />
    #|  <circle cx="132.5" cy="78" r="14" />
    #|</svg>

  let bracket_svg =
    #|<svg xmlns="http://www.w3.org/2000/svg" width="220mm" height="160mm" viewBox="0 0 220 160">
    #|  <path d="M 35 20 L 185 20 A 15 15 0 0 1 200 35 L 200 125 A 15 15 0 0 1 185 140 L 35 140 A 15 15 0 0 1 20 125 L 20 35 A 15 15 0 0 1 35 20 Z" />
    #|  <circle cx="182" cy="122" r="4.5" />
    #|  <circle cx="38" cy="38" r="4.5" />
    #|  <path d="M 135 65 L 165 65 A 10 10 0 0 1 175 75 L 175 85 A 10 10 0 0 1 165 95 L 135 95 A 10 10 0 0 1 125 85 L 125 75 A 10 10 0 0 1 135 65 Z" />
    #|  <circle cx="95" cy="80" r="22" />
    #|  <circle cx="182" cy="38" r="4.5" />
    #|  <circle cx="38" cy="122" r="4.5" />
    #|  <path d="M 50 65 L 62 65 A 6 6 0 0 1 68 71 L 68 89 A 6 6 0 0 1 62 95 L 50 95 A 6 6 0 0 1 44 89 L 44 71 A 6 6 0 0 1 50 65 Z" />
    #|</svg>

  let scaled_svg =
    #|<svg xmlns="http://www.w3.org/2000/svg" width="100mm" height="80mm" viewBox="0 0 200 160">
    #|  <rect x="20" y="20" width="160" height="120" />
    #|  <circle cx="100" cy="80" r="30" />
    #|  <circle cx="40" cy="40" r="8" />
    #|  <circle cx="160" cy="40" r="8" />
    #|  <circle cx="40" cy="120" r="8" />
    #|  <circle cx="160" cy="120" r="8" />
    #|</svg>

  let cfg_box = { ..default_optimize_config(), kerf_width: 0.2, }
  let (_, r_box) = optimize_document(parse_svg(box_svg), cfg_box)

  let cfg_gasket = { ..default_optimize_config(), kerf_width: 0.2, }
  let (_, r_gasket) = optimize_document(parse_svg(gasket_svg), cfg_gasket)

  let cfg_occ = { ..default_optimize_config(), dedup: false, occlude: true, }
  let (_, r_occ) = optimize_document(parse_svg(buildings_svg), cfg_occ)

  let cfg_bracket = { ..default_optimize_config(), kerf_width: 0.2, }
  let (_, r_bracket) = optimize_document(parse_svg(bracket_svg), cfg_bracket)

  let cfg_scaled = { ..default_optimize_config(), kerf_width: 0.2, }
  let (_, r_scaled) = optimize_document(parse_svg(scaled_svg), cfg_scaled)

  [
    ("finger_joint_box (dedup + kerf 0.2mm + sort)", r_box),
    ("mechanical_gasket (inside-first + kerf 0.2mm + sort)", r_gasket),
    ("overlapping_buildings (hidden-line occlusion + sort)", r_occ),
    ("arc_bracket (SVG A-arcs + kerf 0.2mm + inside-first)", r_bracket),
    ("scaled_viewbox_part (100x80mm / viewBox 200x160 + kerf 0.2mm)", r_scaled),
  ]
}
