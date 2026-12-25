///|
fn parse_double_arg(s : String, fallback : Double) -> Double {
  @string.parse_double(s) catch {
    _ => fallback
  }
}

///|
fn parse_int_arg(s : String, fallback : Int32) -> Int32 {
  @string.parse_int(s) catch {
    _ => fallback
  }
}

///|
fn read_input_or_die(path : String) -> String {
  @fs.read_file_to_string(path) catch {
    @fs.IOError(msg) => {
      println("Error reading '\{path}': \{msg}")
      @env.exit(1)
    }
  }
}

///|
fn write_output_or_die(path : String, content : String) -> Unit {
  @fs.write_string_to_file(path, content) catch {
    @fs.IOError(msg) => {
      println("Error writing '\{path}': \{msg}")
      @env.exit(1)
    }
  }
}

///|
fn print_usage() -> Unit {
  println(
    "moonlaser v\{@lib.version()} — Pure MoonBit Laser & Plotter Path Optimizer",
  )
  println("")
  println("Usage:")
  println("  moonlaser optimize <in.svg> [options]")
  println("  moonlaser dedup <in.svg> [--out <out.svg>] [--eps 0.01]")
  println("  moonlaser kerf <in.svg> --kerf <mm> [--out <out.svg>]")
  println("  moonlaser occlude <in.svg> [--out <out.svg>]")
  println(
    "  moonlaser gcode <in.svg> [--out <out.gcode>] [--feed 600] [--travel 3000] [--power 800] [--passes 1]",
  )
  println("  moonlaser benchmark")
  println("  moonlaser skill")
  println("")
  println("Options for optimize:")
  println("  --out <file.svg>        Write clean optimized SVG")
  println(
    "  --visual <vis.svg>      Write visual cut-order + rapid travel overlay SVG",
  )
  println("  --gcode <out.gcode>     Write validated GRBL G-code")
  println("  --kerf <mm>             Laser kerf width (default 0.0)")
  println("  --tabs <mm>             Holding tab width (default 0.0)")
  println(
    "  --tab-spacing <mm>      Spacing between holding tabs (default 40.0)",
  )
  println("  --occlude               Enable layer-ordered hidden-line removal")
  println("  --no-dedup              Disable shared-edge deduplication")
  println("  --no-inside-first       Disable inside-first topological ordering")
  println(
    "  --feed <mm/min>         Cutting feed rate for G-code (default 600)",
  )
  println(
    "  --travel <mm/min>       Rapid travel rate for G-code (default 3000)",
  )
  println("  --power <0-1000>        Laser PWM S-value (default 800)")
  println("  --passes <n>            Number of cut passes (default 1)")
  println(
    "  --dpi <96|72>           DPI for px/unitless SVG lengths (default 96)",
  )
  println("  --unit-mm <mm/unit>     Override mm per unitless SVG/DXF unit")
  println("  --dxf <out.dxf>         Write AutoCAD R12 mm DXF output")
  println(
    "  --hpgl <out.plt>        Write validated HPGL (40 u/mm) plotter output",
  )
  println(
    "  --lead-in <mm>          Attach waste-side pierce lead-in (default 0.0)",
  )
  println(
    "  --accel <mm/s2>         Kinematic acceleration for job time (default 500)",
  )
  println("  --json                  Print machine-readable JSON report")
}

///|
fn parse_input_doc(
  path : String,
  raw_text : String,
  dpi : Double,
  user_unit_mm : Double?,
) -> @lib.Document {
  let lower = path.to_lower()
  if lower.has_suffix(".dxf") {
    match user_unit_mm {
      Some(u) if u > 0.0 => @lib.parse_dxf(raw_text, default_unit_mm=u)
      _ => @lib.parse_dxf(raw_text)
    }
  } else {
    @lib.parse_svg(raw_text, dpi~, user_unit_mm?)
  }
}

///|
fn main {
  let raw_args = @env.args()
  // Skip argv[0] executable name when present
  let args : Array[String] = []
  for i = 1; i < raw_args.length(); i = i + 1 {
    args.push(raw_args[i])
  }
  if args.is_empty() || args[0] == "--help" || args[0] == "-h" {
    print_usage()
    return
  }

  let cmd = args[0]
  if cmd == "skill" {
    println(@lib.agent_skill_guide())
    return
  }
  if cmd == "benchmark" {
    let results = @lib.run_builtin_benchmarks()
    for item in results {
      println(@lib.format_report(item.0, item.1))
    }
    if !results.is_empty() {
      println(@lib.format_status_line("benchmark", results[0].1))
    }
    return
  }

  let mut input_path : String? = None
  let mut out_path : String? = None
  let mut visual_path : String? = None
  let mut gcode_path : String? = None
  let mut dxf_path : String? = None
  let mut hpgl_path : String? = None
  let mut lead_in_mm = 0.0
  let mut accel_mm_s2 = 500.0
  let mut json_mode = false
  let mut dpi = 96.0
  let mut user_unit_mm : Double? = None
  let mut opt_cfg = @lib.default_optimize_config()
  let mut g_cfg = @lib.default_gcode_config()

  if cmd == "occlude" {
    opt_cfg = { ..opt_cfg, occlude: true, dedup: false, }
  } else if cmd == "dedup" {
    opt_cfg = { ..opt_cfg, dedup: true, }
  }

  let mut i = 1
  while i < args.length() {
    let a = args[i]
    if a == "--out" && i + 1 < args.length() {
      out_path = Some(args[i + 1])
      i += 2
    } else if a == "--visual" && i + 1 < args.length() {
      visual_path = Some(args[i + 1])
      i += 2
    } else if a == "--gcode" && i + 1 < args.length() {
      gcode_path = Some(args[i + 1])
      i += 2
    } else if a == "--dxf" && i + 1 < args.length() {
      dxf_path = Some(args[i + 1])
      i += 2
    } else if a == "--hpgl" && i + 1 < args.length() {
      hpgl_path = Some(args[i + 1])
      i += 2
    } else if a == "--lead-in" && i + 1 < args.length() {
      lead_in_mm = parse_double_arg(args[i + 1], 0.0)
      i += 2
    } else if a == "--accel" && i + 1 < args.length() {
      accel_mm_s2 = parse_double_arg(args[i + 1], 500.0)
      i += 2
    } else if a == "--kerf" && i + 1 < args.length() {
      opt_cfg = { ..opt_cfg, kerf_width: parse_double_arg(args[i + 1], 0.0), }
      i += 2
    } else if a == "--tabs" && i + 1 < args.length() {
      opt_cfg = { ..opt_cfg, tab_width: parse_double_arg(args[i + 1], 0.0), }
      i += 2
    } else if a == "--tab-spacing" && i + 1 < args.length() {
      opt_cfg = { ..opt_cfg, tab_spacing: parse_double_arg(args[i + 1], 40.0), }
      i += 2
    } else if a == "--eps" && i + 1 < args.length() {
      opt_cfg = { ..opt_cfg, dedup_eps: parse_double_arg(args[i + 1], 0.01), }
      i += 2
    } else if a == "--simplify" && i + 1 < args.length() {
      opt_cfg = { ..opt_cfg, simplify_tol: parse_double_arg(args[i + 1], 0.0), }
      i += 2
    } else if a == "--feed" && i + 1 < args.length() {
      g_cfg = { ..g_cfg, feed_rate: parse_double_arg(args[i + 1], 600.0), }
      i += 2
    } else if a == "--travel" && i + 1 < args.length() {
      g_cfg = { ..g_cfg, travel_rate: parse_double_arg(args[i + 1], 3000.0), }
      i += 2
    } else if a == "--power" && i + 1 < args.length() {
      g_cfg = { ..g_cfg, laser_power: parse_int_arg(args[i + 1], 800), }
      i += 2
    } else if a == "--passes" && i + 1 < args.length() {
      g_cfg = { ..g_cfg, passes: parse_int_arg(args[i + 1], 1), }
      i += 2
    } else if a == "--dpi" && i + 1 < args.length() {
      dpi = parse_double_arg(args[i + 1], 96.0)
      i += 2
    } else if a == "--unit-mm" && i + 1 < args.length() {
      user_unit_mm = Some(parse_double_arg(args[i + 1], 1.0))
      i += 2
    } else if a == "--occlude" {
      opt_cfg = { ..opt_cfg, occlude: true, }
      i += 1
    } else if a == "--no-dedup" {
      opt_cfg = { ..opt_cfg, dedup: false, }
      i += 1
    } else if a == "--no-inside-first" {
      opt_cfg = { ..opt_cfg, inside_first: false, }
      i += 1
    } else if a == "--no-flip-y" {
      g_cfg = { ..g_cfg, flip_y: false, }
      i += 1
    } else if a == "--json" {
      json_mode = true
      i += 1
    } else if !a.has_prefix("-") && input_path is None {
      input_path = Some(a)
      i += 1
    } else {
      println("Unknown or incomplete argument: \{a}")
      @env.exit(1)
    }
  }

  let in_file = match input_path {
    Some(p) => p
    None => {
      println("Missing input SVG file.")
      print_usage()
      @env.exit(1)
      ""
    }
  }

  let in_text = read_input_or_die(in_file)
  let raw_doc = parse_input_doc(in_file, in_text, dpi, user_unit_mm)

  match cmd {
    "optimize" | "dedup" | "kerf" | "occlude" => {
      let (opt_base, report) = @lib.optimize_document(raw_doc, opt_cfg)
      let opt_doc = if lead_in_mm > 1.0e-5 {
        @lib.apply_lead_in(opt_base, lead_in_mm)
      } else {
        opt_base
      }
      if json_mode {
        println(@lib.report_to_json(in_file, report))
      } else {
        println(@lib.format_report(in_file, report))
        let est = @lib.estimate_job_time(
          opt_doc,
          feed_rate=g_cfg.feed_rate,
          travel_rate=g_cfg.travel_rate,
          accel_mm_s2~,
          passes=g_cfg.passes,
        )
        println(
          "Estimated time: \{@lib.fmt_num(est.total_time_s)} s (cut=\{@lib.fmt_num(est.cut_time_s)} s, travel=\{@lib.fmt_num(est.travel_time_s)} s, accel=\{@lib.fmt_num(accel_mm_s2)} mm/s^2)",
        )
      }
      match out_path {
        Some(p) =>
          if p.to_lower().has_suffix(".dxf") {
            write_output_or_die(p, @lib.export_dxf(opt_doc))
          } else {
            write_output_or_die(p, @lib.export_svg(opt_doc))
          }
        None => ()
      }
      match dxf_path {
        Some(p) => write_output_or_die(p, @lib.export_dxf(opt_doc))
        None => ()
      }
      match hpgl_path {
        Some(p) => {
          let hpgl = @lib.to_hpgl(opt_doc, @lib.default_hpgl_config())
          match @lib.validate_hpgl(hpgl) {
            Ok(st) => {
              write_output_or_die(p, hpgl)
              println(
                "HPGL verified: PU=\{st.pu_count}, PD=\{st.pd_count}, pens=\{st.pen_changes}, cut_box=\{@lib.fmt_num(st.cut_width_mm)}x\{@lib.fmt_num(st.cut_height_mm)}mm",
              )
            }
            Err(msg) => {
              println("HPGL validation failed: \{msg}")
              @env.exit(1)
            }
          }
        }
        None => ()
      }
      match visual_path {
        Some(p) => write_output_or_die(p, @lib.export_visual_svg(opt_doc))
        None => ()
      }
      match gcode_path {
        Some(p) => {
          let gcode = @lib.to_grbl_gcode(opt_doc, g_cfg)
          match @lib.validate_grbl_gcode(gcode) {
            Ok(st) => {
              write_output_or_die(p, gcode)
              println(
                "G-code verified: G0=\{st.g0_moves}, G1=\{st.g1_moves}, M3/M5=\{st.m3_count}/\{st.m5_count}, cut_box=\{@lib.fmt_num(st.cut_width)}x\{@lib.fmt_num(st.cut_height)}mm",
              )
            }
            Err(msg) => {
              println("G-code validation failed: \{msg}")
              @env.exit(1)
            }
          }
        }
        None => ()
      }
      println(@lib.format_status_line(cmd, report))
    }
    "gcode" => {
      let (opt_doc, report) = @lib.optimize_document(raw_doc, opt_cfg)
      let gcode = @lib.to_grbl_gcode(opt_doc, g_cfg)
      match @lib.validate_grbl_gcode(gcode) {
        Ok(st) => {
          match out_path {
            Some(p) => write_output_or_die(p, gcode)
            None =>
              match gcode_path {
                Some(p) => write_output_or_die(p, gcode)
                None => println(gcode)
              }
          }
          println(
            "G-code verified: G0=\{st.g0_moves}, G1=\{st.g1_moves}, M3/M5=\{st.m3_count}/\{st.m5_count}, cut_box=\{@lib.fmt_num(st.cut_width)}x\{@lib.fmt_num(st.cut_height)}mm",
          )
          println(@lib.format_status_line("gcode", report))
        }
        Err(msg) => {
          println("G-code validation failed: \{msg}")
          @env.exit(1)
        }
      }
    }
    _ => {
      println("Unknown subcommand: \{cmd}")
      print_usage()
      @env.exit(1)
    }
  }
}
