///|
fn make_rect_ring(
  x : Double,
  y : Double,
  w : Double,
  h : Double,
) -> @moonlaser.Polyline {
  {
    points: [
      @moonlaser.pt(x, y),
      @moonlaser.pt(x + w, y),
      @moonlaser.pt(x + w, y + h),
      @moonlaser.pt(x, y + h),
    ],
    closed: true,
    layer: "cut",
    role: @moonlaser.PathRole::OuterContour,
  }
}

///|
test "BLF nesting places parts within sheet bounds, rotates 90 deg, and respects spacing" {
  // 80x40 strip sheet, spacing 4mm. Part 0 is 70x30 (fits 0 deg), Part 1 is 30x70 (must rotate 90 deg on a 100x40? Let's test 100x50!)
  let part_a = [
    make_rect_ring(10.0, 10.0, 40.0, 20.0),
    {
      points: [
        @moonlaser.pt(18.0, 15.0),
        @moonlaser.pt(26.0, 15.0),
        @moonlaser.pt(26.0, 25.0),
        @moonlaser.pt(18.0, 25.0),
      ],
      closed: true,
      layer: "cut",
      role: @moonlaser.PathRole::InnerHole,
    },
  ]
  // Tall 15x35 bar only fits inside a 100x30 strip if rotated 90 degrees -> 35x15!
  let part_b = [make_rect_ring(0.0, 0.0, 15.0, 35.0)]
  let part_c = [make_rect_ring(50.0, 50.0, 20.0, 20.0)]

  let sheet = @moonlaser.default_sheet_spec(
    width_mm=110.0,
    height_mm=30.0,
    spacing_mm=4.0,
    allow_rotations=true,
  )
  let res = @moonlaser.nest_parts_blf([part_a, part_b, part_c], sheet)
  assert_eq(res.sheet_count, 1)
  assert_eq(res.placed_parts.length(), 3)
  assert_eq(res.unplaced_indices.length(), 0)

  // Verify every placed vertex is strictly within [0, 110] x [0, 30]
  for np in res.placed_parts {
    for pl in np.placed_polylines {
      for p in pl.points {
        assert_true(p.x >= -1.0e-6 && p.x <= 110.0 + 1.0e-6)
        assert_true(p.y >= -1.0e-6 && p.y <= 30.0 + 1.0e-6)
      }
    }
  }

  // Verify part_b (index 1) was rotated 90 or 270 degrees
  let mut rotated_b = false
  for np in res.placed_parts {
    if np.part_index == 1 {
      rotated_b = np.rotation_deg == 90 || np.rotation_deg == 270
    }
  }
  assert_true(rotated_b)

  // Utilization = (40*20 + 15*35 + 20*20) / (110*30) * 100 = 1725 / 3300 * 100 = 52.2727%
  assert_true(@moonlaser.abs_d(res.utilization_pct - 52.2727) < 0.1)
}

///|
test "BLF nesting spills to multiple sheets and flags oversized unplaced parts" {
  let p1 = [make_rect_ring(0.0, 0.0, 60.0, 40.0)]
  let p2 = [make_rect_ring(0.0, 0.0, 60.0, 40.0)]
  let p3 = [make_rect_ring(0.0, 0.0, 60.0, 40.0)]
  let too_big = [make_rect_ring(0.0, 0.0, 150.0, 150.0)]

  let sheet = @moonlaser.default_sheet_spec(
    width_mm=100.0,
    height_mm=60.0,
    spacing_mm=5.0,
  )
  let res = @moonlaser.nest_parts_blf([p1, p2, p3, too_big], sheet)
  assert_eq(res.sheet_count, 3)
  assert_eq(res.placed_parts.length(), 3)
  assert_eq(res.unplaced_indices, [3])
  assert_eq(res.sheets.length(), 3)
}

///|
test "BLF nesting polygon-level separation keeps concave L-parts non-overlapping" {
  // Two L-shaped parts that can interlock cleanly inside a compact sheet without touching
  let l_pts = [
    @moonlaser.pt(0.0, 0.0),
    @moonlaser.pt(40.0, 0.0),
    @moonlaser.pt(40.0, 15.0),
    @moonlaser.pt(15.0, 15.0),
    @moonlaser.pt(15.0, 40.0),
    @moonlaser.pt(0.0, 40.0),
  ]
  let l1 : @moonlaser.Polyline = {
    points: l_pts,
    closed: true,
    layer: "cut",
    role: @moonlaser.PathRole::OuterContour,
  }
  let l2 : @moonlaser.Polyline = {
    points: l_pts,
    closed: true,
    layer: "cut",
    role: @moonlaser.PathRole::OuterContour,
  }
  let sheet = @moonlaser.default_sheet_spec(
    width_mm=60.0,
    height_mm=60.0,
    spacing_mm=3.0,
  )
  let res = @moonlaser.nest_parts_blf([[l1], [l2]], sheet)
  assert_eq(res.sheet_count, 1)
  assert_eq(res.placed_parts.length(), 2)
  // Verify minimum vertex-to-segment distance >= 3.0mm - 1e-3
  let r0 = res.placed_parts[0].placed_polylines[0]
  let r1 = res.placed_parts[1].placed_polylines[0]
  let segs0 = @moonlaser.polyline_to_segments(r0)
  let segs1 = @moonlaser.polyline_to_segments(r1)
  for s0 in segs0 {
    for s1 in segs1 {
      assert_true(
        @moonlaser.segment_intersection_t(s0.a, s0.b, s1.a, s1.b, 1.0e-6)
        is None,
      )
    }
  }
  for p in r0.points {
    for s1 in segs1 {
      assert_true(
        @moonlaser.point_to_segment_dist(p, s1.a, s1.b) >= 3.0 - 1.0e-3,
      )
    }
  }
}
