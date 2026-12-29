///|
test "generate_hatch_lines produces exact spacing and zig-zag traversal inside square" {
  let sq = [
    @moonlaser.pt(0.0, 0.0),
    @moonlaser.pt(40.0, 0.0),
    @moonlaser.pt(40.0, 40.0),
    @moonlaser.pt(0.0, 40.0),
  ]
  let cfg = @moonlaser.default_hatch_config(
    spacing_mm=5.0,
    angle_deg=0.0,
    zigzag=true,
  )
  let lines = @moonlaser.generate_hatch_lines(sq, cfg)
  // y = 2.5, 7.5, ..., 37.5 -> 8 scanlines
  assert_eq(lines.length(), 8)
  // Line 0 goes left->right (0 -> 40), Line 1 goes right->left (40 -> 0)
  assert_true(lines[0].points[0].x < lines[0].points[1].x)
  assert_true(lines[1].points[0].x > lines[1].points[1].x)

  let cfg_oneway = @moonlaser.default_hatch_config(
    spacing_mm=5.0,
    angle_deg=0.0,
    zigzag=false,
  )
  let oneway = @moonlaser.generate_hatch_lines(sq, cfg_oneway)
  let travel_zz = @moonlaser.total_travel_distance(
    lines,
    @moonlaser.pt(0.0, 0.0),
  )
  let travel_ow = @moonlaser.total_travel_distance(
    oneway,
    @moonlaser.pt(0.0, 0.0),
  )
  assert_true(travel_zz < travel_ow * 0.3)
}

///|
test "hatch_polygon_with_holes subtracts interior hole and keeps all segments strictly inside outer minus hole" {
  let outer = [
    @moonlaser.pt(0.0, 0.0),
    @moonlaser.pt(60.0, 0.0),
    @moonlaser.pt(60.0, 40.0),
    @moonlaser.pt(0.0, 40.0),
  ]
  let hole = [
    @moonlaser.pt(20.0, 10.0),
    @moonlaser.pt(40.0, 10.0),
    @moonlaser.pt(40.0, 30.0),
    @moonlaser.pt(20.0, 30.0),
  ]
  let poly : @moonlaser.Polygon = { outer, holes: [hole], layer: "hatch", }
  let cfg = @moonlaser.default_hatch_config(
    spacing_mm=4.0,
    angle_deg=45.0,
    cross_hatch=true,
    zigzag=true,
  )
  let lines = @moonlaser.hatch_polygon_with_holes(poly, cfg)
  assert_true(lines.length() > 16)
  for seg in lines {
    assert_eq(seg.points.length(), 2)
    let a = seg.points[0]
    let b = seg.points[1]
    let mid = @moonlaser.pt((a.x + b.x) * 0.5, (a.y + b.y) * 0.5)
    assert_true(@moonlaser.point_strictly_in_ring(mid, outer, 1.0e-5))
    assert_false(@moonlaser.point_in_ring(mid, hole))
  }
}

///|
test "generate_doc_hatch_lines extracts outer contours and holes from SVG document" {
  let svg =
    #|<svg xmlns="http://www.w3.org/2000/svg" width="100mm" height="100mm" viewBox="0 0 100 100">
    #|  <rect x="10" y="10" width="80" height="80" />
    #|  <rect x="35" y="35" width="30" height="30" />
    #|</svg>
  let doc = @moonlaser.parse_svg(svg)
  let cfg = @moonlaser.default_hatch_config(spacing_mm=5.0, angle_deg=0.0)
  let (hatches, count) = @moonlaser.generate_doc_hatch_lines(doc, cfg)
  assert_eq(count, hatches.length())
  assert_true(count >= 16)
  // Middle lines pass through the 30x30 hole so total segments > 16 single lines
  assert_true(count > 16)
}
