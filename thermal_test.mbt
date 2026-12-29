///|
fn make_box(cx : Double, cy : Double, size : Double) -> @moonlaser.Polyline {
  let h = size * 0.5
  {
    points: [
      @moonlaser.pt(cx - h, cy - h),
      @moonlaser.pt(cx + h, cy - h),
      @moonlaser.pt(cx + h, cy + h),
      @moonlaser.pt(cx - h, cy + h),
    ],
    closed: true,
    layer: "cut",
    role: @moonlaser.PathRole::OuterContour,
  }
}

///|
test "order_cuts_thermal enforces minimum cooling jump across clustered grid with zero violations" {
  // Two clusters separated by 120mm: 3 boxes near x=20 and 3 boxes near x=140
  let pls = [
    make_box(20.0, 20.0, 10.0),
    make_box(20.0, 40.0, 10.0),
    make_box(20.0, 60.0, 10.0),
    make_box(140.0, 20.0, 10.0),
    make_box(140.0, 40.0, 10.0),
    make_box(140.0, 60.0, 10.0),
  ]
  let (ordered, stats) = @moonlaser.order_cuts_thermal(
    pls,
    80.0,
    inside_first=true,
  )
  assert_eq(ordered.length(), 6)
  assert_eq(stats.path_count, 6)
  assert_eq(stats.violations, 0)
  assert_true(stats.min_step_dist >= 80.0)
}

///|
test "order_cuts_thermal preserves inside-first ordering across nested multi-part layout" {
  let part1_outer = make_box(20.0, 20.0, 30.0)
  let part1_hole : @moonlaser.Polyline = {
    ..make_box(20.0, 20.0, 10.0),
    role: @moonlaser.PathRole::InnerHole,
  }
  let part2_outer = make_box(150.0, 20.0, 30.0)
  let part2_hole : @moonlaser.Polyline = {
    ..make_box(150.0, 20.0, 10.0),
    role: @moonlaser.PathRole::InnerHole,
  }
  let (ordered, stats) = @moonlaser.order_cuts_thermal(
    [part1_outer, part1_hole, part2_outer, part2_hole],
    100.0,
    inside_first=true,
  )
  assert_eq(ordered.length(), 4)
  assert_true(@moonlaser.verify_inside_first(ordered))
  assert_eq(stats.violations, 0)
  assert_true(stats.min_step_dist >= 100.0)
}

///|
test "order_cuts_thermal reports violations accurately when remaining parts are unavoidably close" {
  // Only two boxes 25mm apart while requesting 50mm cooling distance
  let pls = [make_box(10.0, 10.0, 8.0), make_box(35.0, 10.0, 8.0)]
  let (_, stats) = @moonlaser.order_cuts_thermal(pls, 50.0)
  assert_eq(stats.violations, 1)
  assert_true(@moonlaser.abs_d(stats.min_step_dist - 25.0) < 1.0e-5)
}
