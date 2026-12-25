///|
/// HPGL pen-plotter configuration (`units_per_mm = 40.0` matches standard 1016 units/inch).
#derive(Eq, @debug.Debug)
pub(all) struct HpglConfig {
  units_per_mm : Double
  flip_y : Bool
}

///|
pub fn default_hpgl_config() -> HpglConfig {
  { units_per_mm: 40.0, flip_y: true, }
}

///|
/// Summary statistics and physical millimeter cutting bounds parsed from an HPGL stream.
#derive(Eq, @debug.Debug)
pub(all) struct HpglStats {
  pu_count : Int32
  pd_count : Int32
  pen_changes : Int32
  pen_up_mm : Double
  pen_down_mm : Double
  cut_width_mm : Double
  cut_height_mm : Double
}

///|
fn layer_to_pen_index(layer : String) -> Int32 {
  let l = layer.to_lower()
  if l.contains("score") || l.contains("engrave") || l.contains("etch") {
    2
  } else if l.contains("annot") || l.contains("guide") {
    3
  } else {
    1
  }
}

///|
fn hpgl_coord(v_mm : Double, scale : Double) -> Int32 {
  @math.round(v_mm * scale).to_int()
}

///|
/// Emit standard HPGL (`IN;`, `SP<pen>;`, `PUx,y;`, `PDx,y;`) plotter commands from a physical-mm Document.
pub fn to_hpgl(doc : Document, cfg : HpglConfig) -> String {
  let scale = if cfg.units_per_mm > 0.0 { cfg.units_per_mm } else { 40.0 }
  let sb = StringBuilder()
  sb.write_string("IN;\n")
  let mut cur_pen = -1
  for pl in doc.polylines {
    if pl.points.length() < 2 {
      continue
    }
    let pen = layer_to_pen_index(pl.layer)
    if pen != cur_pen {
      sb.write_string("SP\{pen};\n")
      cur_pen = pen
    }
    let p0 = pl.points[0]
    let x0 = hpgl_coord(p0.x, scale)
    let y0 = hpgl_coord(
      if cfg.flip_y {
        doc.height - p0.y
      } else {
        p0.y
      },
      scale,
    )
    sb.write_string("PU\{x0},\{y0};\n")
    for i = 1; i < pl.points.length(); i = i + 1 {
      let p = pl.points[i]
      let xi = hpgl_coord(p.x, scale)
      let yi = hpgl_coord(
        if cfg.flip_y {
          doc.height - p.y
        } else {
          p.y
        },
        scale,
      )
      sb.write_string("PD\{xi},\{yi};\n")
    }
    if pl.closed {
      sb.write_string("PD\{x0},\{y0};\n")
    }
  }
  sb.write_string("PU0,0;SP0;\n")
  sb.to_string()
}

///|
/// Independently validate an HPGL command stream and return physical millimeter bounds and travel lengths.
pub fn validate_hpgl(
  hpgl : String,
  units_per_mm~ : Double = 40.0,
) -> Result[HpglStats, String] {
  let scale = if units_per_mm > 0.0 { units_per_mm } else { 40.0 }
  let mut has_in = false
  let mut has_sp = false
  let mut pu_count : Int32 = 0
  let mut pd_count : Int32 = 0
  let mut pen_changes : Int32 = 0
  let mut pen_up_mm = 0.0
  let mut pen_down_mm = 0.0
  let mut cur_x = 0.0
  let mut cur_y = 0.0
  let mut has_draw = false
  let mut min_x = 0.0
  let mut min_y = 0.0
  let mut max_x = 0.0
  let mut max_y = 0.0

  let stmts = hpgl.split(";").collect()
  for raw in stmts {
    let cmd = raw.to_owned().trim().to_owned()
    if cmd.is_empty() {
      continue
    }
    if cmd == "IN" {
      has_in = true
    } else if cmd.has_prefix("SP") {
      has_sp = true
      pen_changes += 1
    } else if cmd.has_prefix("PU") || cmd.has_prefix("PD") {
      let is_down = cmd.has_prefix("PD")
      if is_down {
        pd_count += 1
      } else {
        pu_count += 1
      }
      let arg_str = cmd[2:].to_owned().trim().to_owned()
      if arg_str.is_empty() {
        continue
      }
      let parts = arg_str.split(",").collect()
      let mut k = 0
      while k + 1 < parts.length() {
        let nx = parse_dxf_double_safe(parts[k].to_owned()) / scale
        let ny = parse_dxf_double_safe(parts[k + 1].to_owned()) / scale
        let d = @math.hypot(nx - cur_x, ny - cur_y)
        if is_down {
          pen_down_mm += d
          for px_pair in [(cur_x, cur_y), (nx, ny)] {
            if !has_draw {
              min_x = px_pair.0
              max_x = px_pair.0
              min_y = px_pair.1
              max_y = px_pair.1
              has_draw = true
            } else {
              if px_pair.0 < min_x {
                min_x = px_pair.0
              }
              if px_pair.0 > max_x {
                max_x = px_pair.0
              }
              if px_pair.1 < min_y {
                min_y = px_pair.1
              }
              if px_pair.1 > max_y {
                max_y = px_pair.1
              }
            }
          }
        } else {
          pen_up_mm += d
        }
        cur_x = nx
        cur_y = ny
        k += 2
      }
    }
  }
  if !has_in {
    return Err("HPGL missing initialize command IN;")
  }
  if !has_sp {
    return Err("HPGL missing pen selection command SP<n>;")
  }
  Ok({
    pu_count,
    pd_count,
    pen_changes,
    pen_up_mm,
    pen_down_mm,
    cut_width_mm: if has_draw {
      max_x - min_x
    } else {
      0.0
    },
    cut_height_mm: if has_draw {
      max_y - min_y
    } else {
      0.0
    },
  })
}
