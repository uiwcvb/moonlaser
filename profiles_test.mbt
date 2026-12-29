///|
test "builtin machine profiles cover diode_10w, co2_60w, axidraw_v3, and fiber_20w" {
  let all = @moonlaser.list_machine_profiles()
  assert_eq(all.length(), 4)
  match @moonlaser.get_machine_profile("diode_10w") {
    Some(p) => {
      assert_eq(p.machine_kind, "laser_diode")
      assert_true(p.default_kerf_mm > 0.0)
      assert_true(p.laser_power > 0)
    }
    None => fail("missing diode_10w")
  }
  match @moonlaser.get_machine_profile("CO2_60W") {
    Some(p) => {
      assert_eq(p.name, "co2_60w")
      assert_true(p.feed_rate >= 1000.0)
    }
    None => fail("case-insensitive lookup failed for co2_60w")
  }
  match @moonlaser.get_machine_profile("axidraw_v3") {
    Some(p) => {
      assert_eq(p.machine_kind, "pen_plotter")
      assert_eq(p.laser_power, 0)
      assert_eq(p.default_kerf_mm, 0.0)
    }
    None => fail("missing axidraw_v3")
  }
  match @moonlaser.get_machine_profile("fiber_20w") {
    Some(p) => {
      assert_true(p.stepdown_mm > 0.0)
      assert_true(p.passes >= 2)
    }
    None => fail("missing fiber_20w")
  }
  assert_true(@moonlaser.get_machine_profile("unknown_cnc") is None)
}

///|
test "build_job_report and build_job_report_json serialize complete metrics cleanly" {
  let svg =
    #|<svg xmlns="http://www.w3.org/2000/svg" width="120mm" height="80mm" viewBox="0 0 120 80">
    #|  <rect x="10" y="10" width="60" height="40" />
    #|</svg>
  let doc = @moonlaser.parse_svg(svg)
  let rep = @moonlaser.build_job_report(
    "dir\\part\"test\".svg",
    doc,
    machine_profile="co2_60w",
    feed_rate=1200.0,
    travel_rate=4500.0,
    accel_mm_s2=800.0,
    passes=1,
    nesting_sheets=1,
    nesting_utilization_pct=48.5,
    tab_count=4,
    hatch_segments=12,
    thermal_min_step_mm=65.0,
    thermal_violations=0,
  )
  assert_true(@moonlaser.abs_d(rep.width_mm - 60.0) < 1.0e-5)
  assert_true(@moonlaser.abs_d(rep.height_mm - 40.0) < 1.0e-5)
  assert_true(@moonlaser.abs_d(rep.cut_length_mm - 200.0) < 1.0e-4)
  assert_true(rep.estimated_time_s > 0.0)

  let json = @moonlaser.build_job_report_json(rep)
  assert_true(json.contains("\"machine_profile\": \"co2_60w\""))
  assert_true(json.contains("\"job_name\": \"dir\\\\part\\\"test\\\".svg\""))
  assert_true(json.contains("\"nesting_utilization_pct\": 48.5"))
  assert_true(json.contains("\"tab_count\": 4"))
  assert_true(json.contains("\"hatch_segments\": 12"))
  assert_true(json.contains("\"thermal_min_step_mm\": 65"))
}
