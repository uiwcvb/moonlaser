///|
test "concave L-bracket kerf expansion trims self-intersections cleanly" {
  // Narrow slot L/U concave polygon where outward/inward offset pushes opposing walls past each other
  let concave = [
    @moonlaser.pt(0.0, 0.0),
    @moonlaser.pt(40.0, 0.0),
    @moonlaser.pt(40.0, 40.0),
    @moonlaser.pt(21.0, 40.0),
    @moonlaser.pt(21.0, 10.0),
    @moonlaser.pt(19.0, 10.0),
    @moonlaser.pt(19.0, 40.0),
    @moonlaser.pt(0.0, 40.0),
  ]
  // Outward offset (+2.0mm) across a 2.0mm-wide gap forces the inner gap edges to cross!
  let expanded = @moonlaser.kerf_offset_ring(concave, 2.0)
  assert_true(expanded.length() >= 4)
  // Verify no non-adjacent segments cross after trim_ring_self_intersections
  let m = expanded.length()
  for i = 0; i < m; i = i + 1 {
    let a0 = expanded[i]
    let a1 = expanded[(i + 1) % m]
    for j = i + 2; j < m; j = j + 1 {
      if i == 0 && j == m - 1 {
        continue
      }
      let b0 = expanded[j]
      let b1 = expanded[(j + 1) % m]
      match @moonlaser.segment_intersection_t(a0, a1, b0, b1, 1.0e-5) {
        Some(t) => assert_false(t > 1.0e-4 && t < 1.0 - 1.0e-4)
        None => ()
      }
    }
  }
}

///|
test "lead-in places pierce point on waste side for outer contour and inner hole" {
  let svg =
    #|<svg xmlns="http://www.w3.org/2000/svg" width="100mm" height="100mm" viewBox="0 0 100 100">
    #|  <rect x="10" y="10" width="80" height="80" />
    #|  <rect x="35" y="35" width="30" height="30" />
    #|</svg>
  let raw = @moonlaser.parse_svg(svg)
  let (opt, _) = @moonlaser.optimize_document(
    raw,
    @moonlaser.default_optimize_config(),
  )
  let with_lead = @moonlaser.apply_lead_in(opt, 2.0)
  assert_eq(with_lead.polylines.length(), 2)
  // Polyline 0 is InnerHole (inside-first): pierce start point must lie INSIDE the 30x30 hole ring
  let hole_ring = opt.polylines[0].points
  assert_true(
    @moonlaser.point_in_ring(with_lead.polylines[0].points[0], hole_ring),
  )
  // Polyline 1 is OuterContour: pierce start point must lie OUTSIDE the 80x80 outer ring
  let outer_ring = opt.polylines[1].points
  assert_false(
    @moonlaser.point_in_ring(with_lead.polylines[1].points[0], outer_ring),
  )
}

///|
test "multilayer score-then-cut G-code and trapezoidal job time estimation" {
  let svg =
    #|<svg xmlns="http://www.w3.org/2000/svg" width="100mm" height="80mm" viewBox="0 0 100 80">
    #|  <g id="cut"><rect x="10" y="10" width="60" height="40" /></g>
    #|  <g id="score"><line x1="15" y1="30" x2="65" y2="30" /></g>
    #|</svg>
  let doc = @moonlaser.parse_svg(svg)
  let procs : Map[String, @moonlaser.LayerProcess] = {
    "score": {
      kind: @moonlaser.ProcessKind::Score,
      feed_rate: 1800.0,
      laser_power: 200,
      passes: 1,
      stepdown_mm: 0.0,
    },
    "cut": {
      kind: @moonlaser.ProcessKind::Cut,
      feed_rate: 500.0,
      laser_power: 900,
      passes: 2,
      stepdown_mm: 0.5,
    },
  }
  let gcode = @moonlaser.to_multilayer_gcode(
    doc,
    procs,
    @moonlaser.default_gcode_config(),
  )
  assert_true(gcode.contains("; Layer score"))
  assert_true(gcode.contains("S200"))
  assert_true(gcode.contains("Z-0.5"))
  assert_true(gcode.contains("Z-1"))
  // Score must appear before Cut in output
  match (gcode.find("; Layer score"), gcode.find("; Layer cut")) {
    (Some(s_idx), Some(c_idx)) => assert_true(s_idx < c_idx)
    _ => fail("missing layer markers")
  }
  let est = @moonlaser.estimate_job_time(
    doc,
    feed_rate=600.0,
    travel_rate=3000.0,
    accel_mm_s2=500.0,
  )
  assert_true(est.cut_distance_mm > 249.0)
  assert_true(est.total_time_s > est.cut_time_s)
  assert_true(est.segment_count == 5)
}
