fn main {
  let svg =
    #|<svg xmlns="http://www.w3.org/2000/svg" width="120mm" height="80mm" viewBox="0 0 120 80">
    #|  <rect x="10" y="10" width="80" height="50" fill="none" stroke="black"/>
    #|  <circle cx="50" cy="35" r="10" fill="none" stroke="black"/>
    #|</svg>
  let doc = @moonlaser.parse_svg(svg)
  let cfg = @moonlaser.default_cam_pipeline_config()
  let outcome = @moonlaser.run_cam_pipeline("smoke", doc, cfg)
  let gcode = @moonlaser.to_grbl_gcode(
    outcome.primary_doc,
    @moonlaser.default_gcode_config(),
  )
  let hpgl = @moonlaser.to_hpgl(
    outcome.primary_doc,
    @moonlaser.default_hpgl_config(),
  )
  match
    (
      @moonlaser.validate_grbl_gcode(gcode),
      @moonlaser.validate_hpgl(hpgl),
    ) {
    (Ok(gstats), Ok(hstats)) =>
      println(
        "MOONLASER_PUBLIC_CONSUMER_OK paths=\{outcome.primary_doc.polylines.length()} g1=\{gstats.g1_moves} pu=\{hstats.pu_count} pd=\{hstats.pd_count}",
      )
    _ => println("MOONLASER_PUBLIC_CONSUMER_FAIL")
  }
}
