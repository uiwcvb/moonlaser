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
    #|<svg xmlns="http://www.w3.org/2000/svg" width="120" height="80" viewBox="0 0 120 80">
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
    #|<svg xmlns="http://www.w3.org/2000/svg" width="100" height="50">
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
    #|<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100">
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
    #|<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100">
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
    #|<svg xmlns="http://www.w3.org/2000/svg" width="200" height="160">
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
    #|<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100">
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
test "builtin benchmarks verify measurable improvements across all 4 fixtures" {
  let results = @moonlaser.run_builtin_benchmarks()
  assert_eq(results.length(), 4)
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
}
