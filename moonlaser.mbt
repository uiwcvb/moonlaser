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
/// Progressive-disclosure agent usage guide (`moonlaser skill`), inspired by ego-browser.
pub fn agent_skill_guide() -> String {
  let sb = StringBuilder()
  sb.write_string("[moonlaser:skill] moonlaser usage guide v0.1.0\n\n")
  sb.write_string("# moonlaser — Laser-Cut & Plotter Path Optimizer\n\n")
  sb.write_string("## Core workflow\n")
  sb.write_string(
    "Run one command per pass; every command prints a compact single-line status footer.\n\n",
  )
  sb.write_string("## Commands\n")
  sb.write_string(
    "- `moonlaser optimize <in.svg> [--out <out.svg>] [--visual <vis.svg>] [--gcode <out.gcode>] [--kerf 0.2] [--tabs 0.8] [--tab-spacing 40] [--occlude] [--dpi 96] [--unit-mm <mm>]`\n",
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
    "- `moonlaser gcode <in.svg> [--out <out.gcode>] [--feed 600] [--travel 3000] [--power 800] [--passes 1]`\n",
  )
  sb.write_string(
    "- `moonlaser benchmark`                                      Run built-in multi-fixture benchmarks.\n",
  )
  sb.write_string(
    "- `moonlaser skill`                                          Print this version-matched guide.\n\n",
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
