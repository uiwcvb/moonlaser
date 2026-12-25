///|
test "dxf parser handles $INSUNITS, LWPOLYLINE bulge arcs, CIRCLE/ARC, and round-trip" {
  // 2in x 1in rectangle (50.8mm x 25.4mm) via $INSUNITS = 1 (inches)
  let inch_dxf =
    #|0
    #|SECTION
    #|2
    #|HEADER
    #|9
    #|$INSUNITS
    #|70
    #|1
    #|0
    #|ENDSEC
    #|0
    #|SECTION
    #|2
    #|ENTITIES
    #|0
    #|LWPOLYLINE
    #|8
    #|cut
    #|70
    #|1
    #|10
    #|0.0
    #|20
    #|0.0
    #|10
    #|2.0
    #|20
    #|0.0
    #|10
    #|2.0
    #|20
    #|1.0
    #|10
    #|0.0
    #|20
    #|1.0
    #|0
    #|CIRCLE
    #|8
    #|hole
    #|10
    #|1.0
    #|20
    #|0.5
    #|40
    #|0.25
    #|0
    #|ENDSEC
    #|0
    #|EOF
  let doc = @moonlaser.parse_dxf(inch_dxf, circle_segments=32)
  assert_true(@moonlaser.abs_d(doc.width - 50.8) <= 0.01)
  assert_true(@moonlaser.abs_d(doc.height - 25.4) <= 0.01)
  assert_eq(doc.polylines.length(), 2)
  assert_eq(doc.polylines[1].layer, "hole")

  // Round-trip via export_dxf -> parse_dxf preserves millimeter geometry
  let exported = @moonlaser.export_dxf(doc)
  let reparsed = @moonlaser.parse_dxf(exported, circle_segments=32)
  assert_true(@moonlaser.abs_d(reparsed.width - 50.8) <= 0.01)
  assert_true(@moonlaser.abs_d(reparsed.height - 25.4) <= 0.01)
  assert_eq(reparsed.polylines.length(), 2)

  // LWPOLYLINE bulge=1.0 semicircle arc from (0,0) to (20,0) in mm
  let bulge_dxf =
    #|0
    #|SECTION
    #|2
    #|HEADER
    #|9
    #|$INSUNITS
    #|70
    #|4
    #|0
    #|ENDSEC
    #|0
    #|SECTION
    #|2
    #|ENTITIES
    #|0
    #|LWPOLYLINE
    #|8
    #|arc
    #|70
    #|0
    #|10
    #|0.0
    #|20
    #|0.0
    #|42
    #|1.0
    #|10
    #|20.0
    #|20
    #|0.0
    #|0
    #|ENDSEC
    #|0
    #|EOF
  let bdoc = @moonlaser.parse_dxf(bulge_dxf, circle_segments=32)
  assert_eq(bdoc.polylines.length(), 1)
  assert_true(@moonlaser.polyline_length(bdoc.polylines[0]) > 30.0)
  assert_true(
    @moonlaser.abs_d(
      @moonlaser.polyline_length(bdoc.polylines[0]) - @math.PI * 10.0,
    ) <=
    0.3,
  )
}

///|
test "hpgl exporter emits 40u/mm coordinates matching physical dimensions" {
  let svg =
    #|<svg xmlns="http://www.w3.org/2000/svg" width="100mm" height="80mm" viewBox="0 0 100 80">
    #|  <g id="cut"><rect x="10" y="10" width="60" height="40" /></g>
    #|  <g id="score"><line x1="10" y1="30" x2="70" y2="30" /></g>
    #|</svg>
  let doc = @moonlaser.parse_svg(svg)
  let hpgl = @moonlaser.to_hpgl(doc, @moonlaser.default_hpgl_config())
  match @moonlaser.validate_hpgl(hpgl) {
    Ok(st) => {
      assert_true(@moonlaser.abs_d(st.cut_width_mm - 60.0) <= 0.05)
      assert_true(@moonlaser.abs_d(st.cut_height_mm - 40.0) <= 0.05)
      assert_true(st.pen_changes >= 2)
      assert_true(@moonlaser.abs_d(st.pen_down_mm - 260.0) <= 0.1)
    }
    Err(e) => fail(e)
  }
}
