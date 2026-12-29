///|
test "apply_holding_tabs inserts exact count and width micro-bridges without breaking order" {
  let rect : @moonlaser.Polyline = {
    points: [
      @moonlaser.pt(0.0, 0.0),
      @moonlaser.pt(80.0, 0.0),
      @moonlaser.pt(80.0, 40.0),
      @moonlaser.pt(0.0, 40.0),
    ],
    closed: true,
    layer: "cut",
    role: @moonlaser.PathRole::OuterContour,
  }
  let cfg = @moonlaser.default_tab_config(tab_count=4, tab_width_mm=2.0)
  let res = @moonlaser.apply_holding_tabs(rect, cfg)
  assert_eq(res.tab_count, 4)
  assert_eq(res.segments.length(), 4)
  assert_true(@moonlaser.abs_d(res.total_gap_mm - 8.0) < 1.0e-5)

  // Total cut length = 240 - 8 = 232mm
  let cut_sum = @moonlaser.total_cut_length(res.segments)
  assert_true(@moonlaser.abs_d(cut_sum - 232.0) < 1.0e-4)

  // Each gap between consecutive segments (mod 4) has chord width == 2.0mm (all tabs lie on straight sides at 30, 90, 150, 210mm? Let's check perimeter!)
  // Perimeter = 240: centers at 30, 90, 150, 210:
  // 30 is on bottom edge (0..80) -> straight!
  // 90 is on right edge (80..120) -> straight!
  // 150 is on top edge (120..200) -> straight!
  // 210 is on left edge (200..240) -> straight!
  for i = 0; i < 4; i = i + 1 {
    let cur = res.segments[i]
    let nxt = res.segments[(i + 1) % 4]
    let end_p = cur.points[cur.points.length() - 1]
    let start_p = nxt.points[0]
    let gap_w = @moonlaser.dist(end_p, start_p)
    assert_true(@moonlaser.abs_d(gap_w - 2.0) < 1.0e-4)
  }
}

///|
test "apply_tabs_to_paths respects spacing mode and skips inner holes when outer_only=true" {
  let outer : @moonlaser.Polyline = {
    points: [
      @moonlaser.pt(0.0, 0.0),
      @moonlaser.pt(100.0, 0.0),
      @moonlaser.pt(100.0, 100.0),
      @moonlaser.pt(0.0, 100.0),
    ],
    closed: true,
    layer: "cut",
    role: @moonlaser.PathRole::OuterContour,
  }
  let hole : @moonlaser.Polyline = {
    points: [
      @moonlaser.pt(30.0, 30.0),
      @moonlaser.pt(70.0, 30.0),
      @moonlaser.pt(70.0, 70.0),
      @moonlaser.pt(30.0, 70.0),
    ],
    closed: true,
    layer: "cut",
    role: @moonlaser.PathRole::InnerHole,
  }
  let cfg = @moonlaser.default_tab_config(
    tab_count=0,
    tab_spacing_mm=100.0,
    tab_width_mm=1.5,
    outer_only=true,
  )
  let (out, count) = @moonlaser.apply_tabs_to_paths([hole, outer], cfg)
  // Perimeter 400 / 100 = 4 tabs on outer; hole stays 1 intact closed loop
  assert_eq(count, 4)
  assert_eq(out.length(), 5)
  assert_true(out[0].closed)
  assert_eq(out[0].role, @moonlaser.PathRole::InnerHole)
}
