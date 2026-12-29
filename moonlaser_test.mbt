///|
fn approx(a : Double, b : Double, eps : Double) -> Bool {
  @moonlaser.abs_d(a - b) <= eps
}

///|
test "signed area, winding, and point_in_ring" {
  let sq = [
    @moonlaser.pt(0.0, 0.0),
    @moonlaser.pt(10.0, 0.0),
    @moonlaser.pt(10.0, 10.0),
    @moonlaser.pt(0.0, 10.0),
  ]
  assert_true(approx(@moonlaser.signed_area(sq), 100.0, 1.0e-6))
  let cw = @moonlaser.ensure_winding(sq, false)
  assert_true(approx(@moonlaser.signed_area(cw), -100.0, 1.0e-6))
  assert_true(@moonlaser.point_in_ring(@moonlaser.pt(5.0, 5.0), sq))
  assert_false(@moonlaser.point_in_ring(@moonlaser.pt(15.0, 5.0), sq))
}

///|
test "douglas-peucker simplification preserves endpoints and corners" {
  let pts = [
    @moonlaser.pt(0.0, 0.0),
    @moonlaser.pt(5.0, 0.02),
    @moonlaser.pt(10.0, 0.0),
    @moonlaser.pt(10.0, 10.0),
  ]
  let simplified = @moonlaser.simplify_points(pts, 0.1)
  assert_eq(simplified.length(), 3)
  assert_eq(simplified[0], @moonlaser.pt(0.0, 0.0))
  assert_eq(simplified[1], @moonlaser.pt(10.0, 0.0))
  assert_eq(simplified[2], @moonlaser.pt(10.0, 10.0))
}

///|
test "svg parser handles primitives, paths, transforms, and export round-trip" {
  let svg =
    #|<svg xmlns="http://www.w3.org/2000/svg" width="120mm" height="80mm" viewBox="0 0 120 80">
    #|  <g id="parts" transform="translate(10, 5)">
    #|    <rect x="0" y="0" width="20" height="10" />
    #|    <path d="M 30 0 h 10 v 10 h -10 z" />
    #|    <line x1="0" y1="20" x2="25" y2="20" />
    #|    <circle cx="60" cy="20" r="5" />
    #|  </g>
    #|</svg>
  let doc = @moonlaser.parse_svg(svg, circle_segments=16)
  assert_true(approx(doc.width, 120.0, 1.0e-6))
  assert_eq(doc.polylines.length(), 4)
  // First rect transformed by (+10, +5)
  assert_eq(doc.polylines[0].points[0], @moonlaser.pt(10.0, 5.0))
  assert_eq(doc.polylines[0].points[2], @moonlaser.pt(30.0, 15.0))
  assert_eq(doc.polylines[0].layer, "parts")
  // Round-trip export and re-parse preserves path count and cut length
  let exported = @moonlaser.export_svg(doc)
  let reparsed = @moonlaser.parse_svg(exported)
  assert_eq(reparsed.polylines.length(), doc.polylines.length())
  assert_true(
    approx(
      @moonlaser.total_cut_length(reparsed.polylines),
      @moonlaser.total_cut_length(doc.polylines),
      0.05,
    ),
  )
}

///|
test "svg elliptical arc (A/a) flattening follows arc geometry accurately" {
  // SVG Y-down: sweep=1 (clockwise) from (0,0) to (20,0) arcs through (10, -10)
  let pls_cw = @moonlaser.parse_svg_path_d(
    "M 0 0 A 10 10 0 0 1 20 0",
    "arc",
    bezier_tol=0.05,
  )
  assert_eq(pls_cw.length(), 1)
  assert_true(pls_cw[0].points.length() >= 8)
  assert_eq(pls_cw[0].points[0], @moonlaser.pt(0.0, 0.0))
  assert_eq(
    pls_cw[0].points[pls_cw[0].points.length() - 1],
    @moonlaser.pt(20.0, 0.0),
  )
  let mut min_y = 0.0
  for p in pls_cw[0].points {
    if p.y < min_y {
      min_y = p.y
    }
  }
  assert_true(approx(min_y, -10.0, 0.1))
  assert_true(
    approx(@moonlaser.polyline_length(pls_cw[0]), @math.PI * 10.0, 0.3),
  )
  // sweep=0 (CCW) arcs through (10, +10)
  let pls_ccw = @moonlaser.parse_svg_path_d(
    "M 0 0 A 10 10 0 0 0 20 0",
    "arc",
    bezier_tol=0.05,
  )
  let mut max_y = 0.0
  for p in pls_ccw[0].points {
    if p.y > max_y {
      max_y = p.y
    }
  }
  assert_true(approx(max_y, 10.0, 0.1))
}

///|
test "svg cubic and quadratic bezier flattening" {
  let pls = @moonlaser.parse_svg_path_d(
    "M 0 0 C 0 20 20 20 20 0",
    "b",
    bezier_tol=0.1,
  )
  assert_eq(pls.length(), 1)
  assert_true(pls[0].points.length() > 4)
  assert_eq(pls[0].points[0], @moonlaser.pt(0.0, 0.0))
  assert_eq(pls[0].points[pls[0].points.length() - 1], @moonlaser.pt(20.0, 0.0))
}

///|
test "shared-edge deduplication removes overlapping edges of adjacent rectangles" {
  let svg =
    #|<svg xmlns="http://www.w3.org/2000/svg" width="100mm" height="50mm" viewBox="0 0 100 50">
    #|  <rect x="0" y="0" width="20" height="20" />
    #|  <rect x="20" y="0" width="20" height="20" />
    #|</svg>
  let doc = @moonlaser.parse_svg(svg)
  // Two 20x20 squares = 160 mm raw cut:
  // - shared vertical edge x=20 deduplicated (saves 20mm)
  // - collinear top (y=0) and bottom (y=20) seams merged into 40mm continuous cuts -> 5 segments, 140mm
  let (deduped, stats) = @moonlaser.deduplicate_shared_edges(doc, eps=0.01)
  assert_eq(stats.input_segments, 8)
  assert_eq(stats.output_segments, 5)
  assert_eq(stats.removed_segments, 3)
  assert_true(approx(stats.input_length, 160.0, 1.0e-5))
  assert_true(approx(stats.output_length, 140.0, 1.0e-5))
  assert_true(approx(stats.saved_length, 20.0, 1.0e-5))
  // Re-running dedup on already-deduped output must remove 0 segments (idempotence invariant)
  let (_, stats2) = @moonlaser.deduplicate_shared_edges(deduped, eps=0.01)
  assert_eq(stats2.removed_segments, 0)
  assert_true(approx(stats2.saved_length, 0.0, 1.0e-5))
}

///|
test "kerf offset expands outer contour and contracts inner hole accurately" {
  let svg =
    #|<svg xmlns="http://www.w3.org/2000/svg" width="100mm" height="100mm" viewBox="0 0 100 100">
    #|  <rect x="10" y="10" width="40" height="40" />
    #|  <rect x="20" y="20" width="10" height="10" />
    #|</svg>
  let doc = @moonlaser.parse_svg(svg)
  // Kerf = 0.4 mm -> half = 0.2 mm -> outer becomes 40.4x40.4, inner hole becomes 9.6x9.6
  let kerfed = @moonlaser.apply_kerf_to_doc(doc, 0.4)
  assert_eq(kerfed.polylines.length(), 2)
  assert_eq(kerfed.polylines[0].role, @moonlaser.OuterContour)
  assert_eq(kerfed.polylines[1].role, @moonlaser.InnerHole)
  assert_true(
    approx(@moonlaser.abs_area(kerfed.polylines[0].points), 40.4 * 40.4, 1.0e-3),
  )
  assert_true(
    approx(@moonlaser.abs_area(kerfed.polylines[1].points), 9.6 * 9.6, 1.0e-3),
  )
}

///|
test "insert_tabs carves exact holding bridges along outer perimeter" {
  let sq : @moonlaser.Polyline = {
    points: [
      @moonlaser.pt(0.0, 0.0),
      @moonlaser.pt(50.0, 0.0),
      @moonlaser.pt(50.0, 50.0),
      @moonlaser.pt(0.0, 50.0),
    ],
    closed: true,
    layer: "cut",
    role: @moonlaser.OuterContour,
  }
  let tabbed = @moonlaser.insert_tabs(sq, 1.0, 50.0)
  // Total perimeter = 200mm; spacing=50 -> 4 tabs at 25, 75, 125, 175 -> cut length = 196mm
  assert_true(tabbed.length() >= 4)
  let cut_len = @moonlaser.total_cut_length(tabbed)
  assert_true(approx(cut_len, 196.0, 1.0e-3))
}

///|
test "hidden-line occlusion removes segments covered by upper polygon" {
  let svg =
    #|<svg xmlns="http://www.w3.org/2000/svg" width="100mm" height="100mm" viewBox="0 0 100 100">
    #|  <line x1="0" y1="50" x2="100" y2="50" />
    #|  <rect x="30" y="20" width="40" height="60" />
    #|</svg>
  let doc = @moonlaser.parse_svg(svg)
  let occ = @moonlaser.remove_hidden_lines(doc, eps=0.01)
  // Line 0..100 occluded across x=30..70 -> remaining visible line length = 60mm (0..30 + 70..100)
  let mut line_len = 0.0
  for pl in occ.polylines {
    if !pl.closed {
      line_len += @moonlaser.polyline_length(pl)
    }
  }
  assert_true(approx(line_len, 60.0, 1.0e-3))
}

///|
test "inside-first topological TSP sort cuts holes before outer ring and reduces travel" {
  // Intentionally bad input order: huge outer box first, then faraway scattered holes
  let svg =
    #|<svg xmlns="http://www.w3.org/2000/svg" width="200mm" height="160mm" viewBox="0 0 200 160">
    #|  <rect x="10" y="10" width="180" height="140" />
    #|  <circle cx="170" cy="130" r="5" />
    #|  <circle cx="30" cy="30" r="5" />
    #|  <circle cx="170" cy="30" r="5" />
    #|  <circle cx="30" cy="130" r="5" />
    #|</svg>
  let doc = @moonlaser.parse_svg(svg, circle_segments=16)
  let (opt_doc, report) = @moonlaser.optimize_document(
    doc,
    @moonlaser.default_optimize_config(),
  )
  assert_true(report.inside_first_ok)
  assert_true(@moonlaser.verify_inside_first(opt_doc.polylines))
  assert_true(report.optimized_travel < report.raw_travel)
  // Last cut path MUST be the enclosing outer 180x140 contour
  let last = opt_doc.polylines[opt_doc.polylines.length() - 1]
  assert_eq(last.role, @moonlaser.OuterContour)
}

///|
test "grbl gcode generation passes structural safety validation" {
  let svg =
    #|<svg xmlns="http://www.w3.org/2000/svg" width="100mm" height="100mm" viewBox="0 0 100 100">
    #|  <rect x="10" y="10" width="80" height="80" />
    #|  <circle cx="50" cy="50" r="10" />
    #|</svg>
  let (opt_doc, _) = @moonlaser.optimize_document(
    @moonlaser.parse_svg(svg),
    @moonlaser.default_optimize_config(),
  )
  let gcode = @moonlaser.to_grbl_gcode(
    opt_doc,
    @moonlaser.default_gcode_config(),
  )
  let check_res = @moonlaser.validate_grbl_gcode(gcode)
  assert_true(check_res is Ok(_))
  match check_res {
    Ok(st) => {
      assert_true(st.has_units_mm)
      assert_true(st.has_absolute_mode)
      assert_true(st.has_program_end)
      assert_eq(st.m3_count, 2)
      assert_true(st.g1_moves > 10)
    }
    Err(_) => fail("unreachable")
  }
}

///|
test "grbl validator rejects unsafe laser-on rapid moves and laser-off cuts" {
  let bad_rapid = "G21\nG90\nM3 S800\nG0 X10 Y10\nM5\nM2\n"
  assert_true(@moonlaser.validate_grbl_gcode(bad_rapid) is Err(_))
  let bad_cut = "G21\nG90\nM5\nG1 X10 Y10 F600\nM2\n"
  assert_true(@moonlaser.validate_grbl_gcode(bad_cut) is Err(_))
}

///|
test "kerf offset bevel fallback handles acute corners safely" {
  let tri = [
    @moonlaser.pt(0.0, 0.0),
    @moonlaser.pt(20.0, 0.0),
    @moonlaser.pt(10.0, 1.0),
  ]
  let expanded = @moonlaser.kerf_offset_ring(tri, 0.5, miter_limit=2.0)
  // Sharp vertices bevel into extra points without exploding
  assert_true(expanded.length() >= 4)
  assert_true(@moonlaser.abs_area(expanded) > @moonlaser.abs_area(tri))
}

///|
test "report_to_json emits machine-readable metrics" {
  let results = @moonlaser.run_builtin_benchmarks()
  let js = @moonlaser.report_to_json("box", results[0].1)
  assert_true(js.contains("\"name\":\"box\""))
  assert_true(js.contains("\"dedup_removed_segments\":13"))
  assert_true(js.contains("\"inside_first_ok\":true"))
}

///|
test "scaled viewBox converts user units to physical mm and preserves kerf in G21 G-code" {
  // 100mm x 80mm physical with viewBox 0 0 200 160 => 0.5 mm/unit
  // Outer rect 100x80 user units = 50.0 x 40.0 mm physical; inner circle r=20 = 10.0 mm radius (20.0 mm dia)
  let svg =
    #|<svg xmlns="http://www.w3.org/2000/svg" width="100mm" height="80mm" viewBox="0 0 200 160">
    #|  <rect x="20" y="20" width="100" height="80" />
    #|  <circle cx="70" cy="60" r="20" />
    #|</svg>
  let raw_doc = @moonlaser.parse_svg(svg, circle_segments=64)
  assert_true(approx(raw_doc.width, 100.0, 1.0e-6))
  assert_true(approx(raw_doc.height, 80.0, 1.0e-6))
  assert_true(approx(raw_doc.scale_x, 0.5, 1.0e-6))
  assert_true(approx(raw_doc.scale_y, 0.5, 1.0e-6))
  match @moonlaser.bbox_of_points(raw_doc.polylines[0].points) {
    Some(b) => {
      assert_true(approx(b.max_x - b.min_x, 50.0, 1.0e-4))
      assert_true(approx(b.max_y - b.min_y, 40.0, 1.0e-4))
    }
    None => fail("missing outer bbox")
  }
  // Apply 0.2mm kerf: outer expands +0.1mm/side -> 50.2 x 40.2mm; inner hole shrinks -0.1mm/side -> 19.8mm dia
  let cfg = { ..@moonlaser.default_optimize_config(), kerf_width: 0.2, }
  let (opt_doc, _) = @moonlaser.optimize_document(raw_doc, cfg)
  assert_eq(opt_doc.polylines.length(), 2)
  assert_eq(opt_doc.polylines[0].role, @moonlaser.InnerHole)
  assert_eq(opt_doc.polylines[1].role, @moonlaser.OuterContour)
  match @moonlaser.bbox_of_points(opt_doc.polylines[0].points) {
    Some(hb) => {
      assert_true(approx(hb.max_x - hb.min_x, 19.8, 0.02))
      assert_true(approx(hb.max_y - hb.min_y, 19.8, 0.02))
    }
    None => fail("missing hole bbox")
  }
  let gcode = @moonlaser.to_grbl_gcode(
    opt_doc,
    @moonlaser.default_gcode_config(),
  )
  match @moonlaser.validate_grbl_gcode(gcode) {
    Ok(st) => {
      assert_true(approx(st.cut_width, 50.2, 0.01))
      assert_true(approx(st.cut_height, 40.2, 0.01))
    }
    Err(e) => fail(e)
  }
}

///|
test "physical SVG units (cm, in, pt, pc, px @ 96/72 DPI) and element mm attributes" {
  // 4in x 3in = 101.6mm x 76.2mm; 3in x 2in rect = 76.2mm x 50.8mm
  let inch_svg =
    #|<svg xmlns="http://www.w3.org/2000/svg" width="4in" height="3in" viewBox="0 0 400 300">
    #|  <rect x="50" y="50" width="300" height="200" />
    #|</svg>
  let inch_doc = @moonlaser.parse_svg(inch_svg)
  assert_true(approx(inch_doc.width, 101.6, 1.0e-4))
  assert_true(approx(inch_doc.height, 76.2, 1.0e-4))
  match @moonlaser.bbox_of_points(inch_doc.polylines[0].points) {
    Some(b) => {
      assert_true(approx(b.max_x - b.min_x, 76.2, 1.0e-4))
      assert_true(approx(b.max_y - b.min_y, 50.8, 1.0e-4))
    }
    None => fail("missing inch bbox")
  }
  // Round-trip export_svg -> parse_svg -> G-code must NOT double-scale!
  let exported = @moonlaser.export_svg(inch_doc)
  let reparsed = @moonlaser.parse_svg(exported)
  assert_true(approx(reparsed.width, 101.6, 0.01))
  assert_true(approx(reparsed.scale_x, 1.0, 1.0e-4))
  let gcode = @moonlaser.to_grbl_gcode(
    reparsed,
    @moonlaser.default_gcode_config(),
  )
  match @moonlaser.validate_grbl_gcode(gcode) {
    Ok(st) => {
      assert_true(approx(st.cut_width, 76.2, 0.01))
      assert_true(approx(st.cut_height, 50.8, 0.01))
    }
    Err(e) => fail(e)
  }

  // 10cm x 72pt = 100mm x 25.4mm
  let cm_pt = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"10cm\" height=\"72pt\" viewBox=\"0 0 100 25.4\"><rect x=\"0\" y=\"0\" width=\"50\" height=\"12.7\"/></svg>"
  let cm_doc = @moonlaser.parse_svg(cm_pt)
  assert_true(approx(cm_doc.width, 100.0, 1.0e-4))
  assert_true(approx(cm_doc.height, 25.4, 1.0e-4))

  // CSS px @ 96 DPI (96px = 25.4mm) vs 72 DPI (72px = 25.4mm) and element explicit mm
  let px_svg =
    #|<svg xmlns="http://www.w3.org/2000/svg" width="96px" height="96px">
    #|  <rect x="0" y="0" width="96" height="48" />
    #|  <rect x="1mm" y="1mm" width="10mm" height="5mm" />
    #|</svg>
  let px_doc = @moonlaser.parse_svg(px_svg, dpi=96.0)
  assert_true(approx(px_doc.width, 25.4, 1.0e-4))
  match @moonlaser.bbox_of_points(px_doc.polylines[0].points) {
    Some(b) => {
      assert_true(approx(b.max_x - b.min_x, 25.4, 1.0e-4))
      assert_true(approx(b.max_y - b.min_y, 12.7, 1.0e-4))
    }
    None => fail("missing px bbox")
  }
  match @moonlaser.bbox_of_points(px_doc.polylines[1].points) {
    Some(b) => {
      assert_true(approx(b.min_x, 1.0, 1.0e-4))
      assert_true(approx(b.max_x - b.min_x, 10.0, 1.0e-4))
      assert_true(approx(b.max_y - b.min_y, 5.0, 1.0e-4))
    }
    None => fail("missing elem mm bbox")
  }
  let dpi72 = @moonlaser.parse_svg(
    "<svg width=\"72\" height=\"72\"><rect x=\"0\" y=\"0\" width=\"72\" height=\"72\"/></svg>",
    dpi=72.0,
  )
  assert_true(approx(dpi72.width, 25.4, 1.0e-4))
}

///|
test "non-zero viewBox origin and preserveAspectRatio map cleanly to mm" {
  let vb_svg =
    #|<svg xmlns="http://www.w3.org/2000/svg" width="100mm" height="80mm" viewBox="-50 -40 100 80">
    #|  <rect x="-25" y="-20" width="50" height="40" />
    #|</svg>
  let doc = @moonlaser.parse_svg(vb_svg)
  match @moonlaser.bbox_of_points(doc.polylines[0].points) {
    Some(b) => {
      assert_true(approx(b.min_x, 25.0, 1.0e-4))
      assert_true(approx(b.min_y, 20.0, 1.0e-4))
      assert_true(approx(b.max_x, 75.0, 1.0e-4))
      assert_true(approx(b.max_y, 60.0, 1.0e-4))
    }
    None => fail("missing centered bbox")
  }

  // preserveAspectRatio="xMidYMid meet" vs "none" on 200x100mm viewport with 100x100 viewBox
  let par_meet = @moonlaser.parse_svg(
    "<svg width=\"200mm\" height=\"100mm\" viewBox=\"0 0 100 100\" preserveAspectRatio=\"xMidYMid meet\"><rect x=\"0\" y=\"0\" width=\"100\" height=\"100\"/></svg>",
  )
  assert_true(approx(par_meet.scale_x, 1.0, 1.0e-4))
  match @moonlaser.bbox_of_points(par_meet.polylines[0].points) {
    Some(b) => {
      assert_true(approx(b.min_x, 50.0, 1.0e-4))
      assert_true(approx(b.max_x, 150.0, 1.0e-4))
    }
    None => fail("missing meet bbox")
  }
  let par_none = @moonlaser.parse_svg(
    "<svg width=\"200mm\" height=\"100mm\" viewBox=\"0 0 100 100\" preserveAspectRatio=\"none\"><rect x=\"0\" y=\"0\" width=\"100\" height=\"100\"/></svg>",
  )
  assert_true(approx(par_none.scale_x, 2.0, 1.0e-4))
  assert_true(approx(par_none.scale_y, 1.0, 1.0e-4))
}

///|
test "builtin benchmarks verify measurable improvements across all 5 fixtures" {
  let results = @moonlaser.run_builtin_benchmarks()
  assert_eq(results.length(), 5)
  // Fixture 1: finger_joint_box has shared edges removed
  assert_true(results[0].1.dedup_removed_segments > 0)
  assert_true(results[0].1.dedup_saved_length > 100.0)
  assert_true(results[0].1.inside_first_ok)
  // Fixture 2: mechanical_gasket cuts inside holes first and cuts travel distance
  assert_true(results[1].1.inside_first_ok)
  assert_true(results[1].1.optimized_travel < results[1].1.raw_travel)
  // Fixture 3: overlapping_buildings removes hidden interior segments
  assert_true(results[2].1.cut_length > 0.0)
  // Fixture 4: arc_bracket exercises elliptical arcs + kerf + inside-first travel reduction
  assert_true(results[3].1.inside_first_ok)
  assert_true(results[3].1.optimized_travel < results[3].1.raw_travel)
  // Fixture 5: scaled_viewbox_part maps 200x160 viewBox to 100x80mm physical + kerf
  assert_true(approx(results[4].1.canvas_width_mm, 100.0, 1.0e-4))
  assert_true(approx(results[4].1.canvas_height_mm, 80.0, 1.0e-4))
  assert_true(results[4].1.inside_first_ok)
  assert_true(results[4].1.optimized_travel < results[4].1.raw_travel)
}

///|
test "5-unit physical equivalence (mm, cm, in, pt, px) produces identical G21 cut box & length" {
  // Identical 50.0mm x 30.0mm outer plate with a centered 10.0mm x 10.0mm square cutout
  let mm_svg =
    #|<svg xmlns="http://www.w3.org/2000/svg" width="80mm" height="60mm" viewBox="0 0 80 60">
    #|  <rect x="10" y="10" width="50" height="30" />
    #|  <rect x="25" y="20" width="10" height="10" />
    #|</svg>
  let cm_svg =
    #|<svg xmlns="http://www.w3.org/2000/svg" width="8cm" height="6cm" viewBox="0 0 8 6">
    #|  <rect x="1" y="1" width="5" height="3" />
    #|  <rect x="2.5" y="2" width="1" height="1" />
    #|</svg>
  let in_svg =
    #|<svg xmlns="http://www.w3.org/2000/svg" width="3.149606299in" height="2.362204724in" viewBox="0 0 80 60">
    #|  <rect x="10" y="10" width="50" height="30" />
    #|  <rect x="25" y="20" width="10" height="10" />
    #|</svg>
  let pt_svg =
    #|<svg xmlns="http://www.w3.org/2000/svg" width="226.771653543pt" height="170.078740157pt" viewBox="0 0 80 60">
    #|  <rect x="10" y="10" width="50" height="30" />
    #|  <rect x="25" y="20" width="10" height="10" />
    #|</svg>
  let px_svg =
    #|<svg xmlns="http://www.w3.org/2000/svg" width="302.362204724px" height="226.771653543px" viewBox="0 0 80 60">
    #|  <rect x="10" y="10" width="50" height="30" />
    #|  <rect x="25" y="20" width="10" height="10" />
    #|</svg>

  let cfg = { ..@moonlaser.default_optimize_config(), kerf_width: 0.2, }
  for s in [mm_svg, cm_svg, in_svg, pt_svg, px_svg] {
    let doc = @moonlaser.parse_svg(s, dpi=96.0)
    let (opt, rep) = @moonlaser.optimize_document(doc, cfg)
    assert_true(rep.inside_first_ok)
    // Nominal cut length: outer (50+30)*2 + kerf expansion + inner (10+10)*2 - kerf contraction
    assert_true(approx(rep.cut_length, 200.0, 0.05))
    let gcode = @moonlaser.to_grbl_gcode(opt, @moonlaser.default_gcode_config())
    match @moonlaser.validate_grbl_gcode(gcode) {
      Ok(st) => {
        assert_true(approx(st.cut_width, 50.2, 0.02))
        assert_true(approx(st.cut_height, 30.2, 0.02))
      }
      Err(e) => fail(e)
    }
  }
}

///|
test "4-level nested contours alternate kerf sign and enforce strict inside-first order" {
  // Concentric squares: D0=100x100 (Outer), D1=70x70 (Hole), D2=40x40 (Outer island), D3=10x10 (Inner hole)
  let nested =
    #|<svg xmlns="http://www.w3.org/2000/svg" width="120mm" height="120mm" viewBox="0 0 120 120">
    #|  <rect x="10" y="10" width="100" height="100" />
    #|  <rect x="25" y="25" width="70" height="70" />
    #|  <rect x="40" y="40" width="40" height="40" />
    #|  <rect x="55" y="55" width="10" height="10" />
    #|</svg>
  let doc = @moonlaser.parse_svg(nested)
  let cfg = { ..@moonlaser.default_optimize_config(), kerf_width: 0.4, }
  let (opt, rep) = @moonlaser.optimize_document(doc, cfg)
  assert_true(rep.inside_first_ok)
  assert_eq(opt.polylines.length(), 4)
  // First cut must be smallest innermost hole (depth 3: 10mm - 0.4 = 9.6mm width)
  match @moonlaser.bbox_of_points(opt.polylines[0].points) {
    Some(b) => assert_true(approx(b.max_x - b.min_x, 9.6, 0.02))
    None => fail("missing depth-3 bbox")
  }
  // Last cut must be outermost contour (depth 0: 100mm + 0.4 = 100.4mm width)
  match @moonlaser.bbox_of_points(opt.polylines[3].points) {
    Some(b) => assert_true(approx(b.max_x - b.min_x, 100.4, 0.02))
    None => fail("missing depth-0 bbox")
  }
}

///|
test "run_cam_pipeline chains nesting, hatch, tabs, thermal, and job report" {
  let svg =
    #|<svg xmlns="http://www.w3.org/2000/svg" width="200mm" height="100mm" viewBox="0 0 200 100">
    #|  <rect x="10" y="10" width="40" height="30" />
    #|  <rect x="130" y="10" width="40" height="30" />
    #|</svg>
  let raw = @moonlaser.parse_svg(svg)
  let base = @moonlaser.default_cam_pipeline_config()
  let prof = match @moonlaser.get_machine_profile("co2_60w") {
    Some(p) => p
    None => fail("missing co2_60w")
  }
  let cfg : @moonlaser.CamPipelineConfig = {
    ..base,
    optimize: { ..base.optimize, kerf_width: prof.default_kerf_mm, },
    nest_sheet: Some(
      @moonlaser.default_sheet_spec(
        width_mm=200.0,
        height_mm=100.0,
        spacing_mm=5.0,
      ),
    ),
    tab_cfg: Some(@moonlaser.default_tab_config(tab_count=2, tab_width_mm=2.0)),
    hatch_cfg: Some(
      @moonlaser.default_hatch_config(spacing_mm=5.0, angle_deg=0.0),
    ),
    thermal_min_dist_mm: 40.0,
    profile_name: prof.name,
    feed_rate: prof.feed_rate,
    travel_rate: prof.travel_rate,
    laser_power: prof.laser_power,
    accel_mm_s2: prof.accel_mm_s2,
  }
  let out = @moonlaser.run_cam_pipeline("panel_job", raw, cfg)
  assert_eq(out.job_report.machine_profile, "co2_60w")
  assert_eq(out.job_report.nesting_sheets, 1)
  assert_true(out.job_report.nesting_utilization_pct > 10.0)
  assert_eq(out.tab_count, 4)
  assert_true(out.hatch_segments >= 12)
  assert_true(out.primary_doc.polylines.length() > 4)
  let json = @moonlaser.build_job_report_json(out.job_report)
  assert_true(json.contains("\"tab_count\": 4"))
}

///|
test "CLI flag parsers handle nest dims, tabs spec, and hatch spec" {
  match @moonlaser.parse_nest_dims("300x200") {
    Some((w, h)) => {
      assert_eq(w, 300.0)
      assert_eq(h, 200.0)
    }
    None => fail("failed to parse 300x200")
  }
  assert_true(@moonlaser.parse_nest_dims("invalid") is None)

  let t1 = @moonlaser.parse_tabs_spec("4:1.5", 40.0)
  assert_eq(t1.tab_count, 4)
  assert_eq(t1.tab_width_mm, 1.5)

  let t2 = @moonlaser.parse_tabs_spec("0.8", 40.0)
  assert_eq(t2.tab_count, 0)
  assert_eq(t2.tab_width_mm, 0.8)
  assert_eq(t2.tab_spacing_mm, 40.0)

  let h1 = @moonlaser.parse_hatch_spec("2.5:45", true)
  assert_eq(h1.spacing_mm, 2.5)
  assert_eq(h1.angle_deg, 45.0)
  assert_true(h1.cross_hatch)
}
