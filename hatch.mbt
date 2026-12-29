///|
/// Infill pattern mode for polygon scanline hatching.
#derive(Eq, @debug.Debug)
pub(all) enum HatchPattern {
  Parallel
  CrossHatch
}

///|
/// Configuration for polygon scanline hatching / engraving infill.
#derive(Eq, @debug.Debug)
pub(all) struct HatchConfig {
  spacing_mm : Double
  angle_deg : Double
  pattern : HatchPattern
  cross_hatch : Bool
  inset_mm : Double
  zigzag : Bool
  layer : String
}

///|
pub fn default_hatch_config(
  spacing_mm~ : Double = 2.0,
  angle_deg~ : Double = 0.0,
  cross_hatch~ : Bool = false,
  inset_mm~ : Double = 0.0,
  zigzag~ : Bool = true,
  layer~ : String = "hatch",
) -> HatchConfig {
  {
    spacing_mm,
    angle_deg,
    pattern: if cross_hatch {
      CrossHatch
    } else {
      Parallel
    },
    cross_hatch,
    inset_mm,
    zigzag,
    layer,
  }
}

///|
fn rotate_ring_by_cos_sin(
  ring : Array[Point],
  cos_a : Double,
  sin_a : Double,
) -> Array[Point] {
  let out : Array[Point] = Array(capacity=ring.length())
  for p in ring {
    out.push(pt(p.x * cos_a - p.y * sin_a, p.x * sin_a + p.y * cos_a))
  }
  out
}

///|
fn scanline_pass(
  rings : Array[Array[Point]],
  angle_deg : Double,
  spacing_mm : Double,
  inset_mm : Double,
  zigzag : Bool,
  layer : String,
) -> Array[Polyline] {
  if rings.is_empty() || spacing_mm <= 1.0e-5 {
    return []
  }
  let rad = angle_deg * @math.PI / 180.0
  let cos_neg = @math.cos(-rad)
  let sin_neg = @math.sin(-rad)
  let cos_pos = @math.cos(rad)
  let sin_pos = @math.sin(rad)

  let rot_rings : Array[Array[Point]] = Array(capacity=rings.length())
  let mut min_v = 1.0e30
  let mut max_v = -1.0e30
  for r in rings {
    let clean = clean_ring(r, 1.0e-7)
    if clean.length() < 3 {
      continue
    }
    let rr = rotate_ring_by_cos_sin(clean, cos_neg, sin_neg)
    for p in rr {
      if p.y < min_v {
        min_v = p.y
      }
      if p.y > max_v {
        max_v = p.y
      }
    }
    rot_rings.push(rr)
  }
  if rot_rings.is_empty() || max_v - min_v <= 1.0e-6 {
    return []
  }

  let out : Array[Polyline] = []
  let mut line_idx = 0
  let mut v = min_v + spacing_mm * 0.5
  while v < max_v - 1.0e-6 {
    // Nudge scanline slightly away from any exact vertex Y to guarantee non-degenerate even crossings
    let mut scan_v = v
    let mut nudged = true
    let mut guard_iter = 0
    while nudged && guard_iter < 4 {
      nudged = false
      guard_iter += 1
      for rr in rot_rings {
        for p in rr {
          if abs_d(p.y - scan_v) < 1.0e-7 {
            scan_v += 1.0e-5
            nudged = true
            break
          }
        }
        if nudged {
          break
        }
      }
    }
    if scan_v >= max_v - 1.0e-7 {
      break
    }

    let xs : Array[Double] = []
    for rr in rot_rings {
      let m = rr.length()
      for i = 0; i < m; i = i + 1 {
        let a = rr[i]
        let b = rr[(i + 1) % m]
        if (a.y <= scan_v && b.y > scan_v) || (b.y <= scan_v && a.y > scan_v) {
          let t = (scan_v - a.y) / (b.y - a.y)
          xs.push(a.x + (b.x - a.x) * t)
        }
      }
    }
    xs.sort()

    let spans : Array[(Double, Double)] = []
    let mut k = 0
    while k + 1 < xs.length() {
      let u0 = xs[k] + max_d(0.0, inset_mm)
      let u1 = xs[k + 1] - max_d(0.0, inset_mm)
      if u1 > u0 + 1.0e-5 {
        spans.push((u0, u1))
      }
      k += 2
    }

    let reverse_dir = zigzag && line_idx % 2 == 1
    if reverse_dir {
      let mut s_i = spans.length() - 1
      while s_i >= 0 {
        let (u0, u1) = spans[s_i]
        let p_start = pt(
          u1 * cos_pos - scan_v * sin_pos,
          u1 * sin_pos + scan_v * cos_pos,
        )
        let p_end = pt(
          u0 * cos_pos - scan_v * sin_pos,
          u0 * sin_pos + scan_v * cos_pos,
        )
        out.push({
          points: [p_start, p_end],
          closed: false,
          layer,
          role: OpenStroke,
        })
        s_i -= 1
      }
    } else {
      for sp in spans {
        let (u0, u1) = sp
        let p_start = pt(
          u0 * cos_pos - scan_v * sin_pos,
          u0 * sin_pos + scan_v * cos_pos,
        )
        let p_end = pt(
          u1 * cos_pos - scan_v * sin_pos,
          u1 * sin_pos + scan_v * cos_pos,
        )
        out.push({
          points: [p_start, p_end],
          closed: false,
          layer,
          role: OpenStroke,
        })
      }
    }
    line_idx += 1
    v += spacing_mm
  }
  out
}

///|
/// Generate scanline hatch segments inside a polygon with interior holes subtracted
/// via exact even-odd parity, supporting arbitrary angles, cross-hatch, and zig-zag traversal.
pub fn hatch_polygon_with_holes(
  poly : Polygon,
  cfg : HatchConfig,
) -> Array[Polyline] {
  let rings : Array[Array[Point]] = [poly.outer]
  for h in poly.holes {
    rings.push(h)
  }
  let layer = if cfg.layer.is_empty() { poly.layer } else { cfg.layer }
  let out = scanline_pass(
    rings,
    cfg.angle_deg,
    cfg.spacing_mm,
    cfg.inset_mm,
    cfg.zigzag,
    layer,
  )
  let do_cross = cfg.cross_hatch || cfg.pattern == CrossHatch
  if do_cross {
    let ortho = scanline_pass(
      rings,
      cfg.angle_deg + 90.0,
      cfg.spacing_mm,
      cfg.inset_mm,
      cfg.zigzag,
      layer,
    )
    for pl in ortho {
      out.push(pl)
    }
  }
  out
}

///|
/// Generate scanline hatch segments inside a single closed boundary ring.
pub fn generate_hatch_lines(
  ring : Array[Point],
  cfg : HatchConfig,
) -> Array[Polyline] {
  hatch_polygon_with_holes({ outer: ring, holes: [], layer: cfg.layer, }, cfg)
}

///|
/// Generate hatch infill for every OuterContour (subtracting its enclosed InnerHoles) in a Document.
/// Returns `(hatch_polylines, count)`.
pub fn generate_doc_hatch_lines(
  doc : Document,
  cfg : HatchConfig,
) -> (Array[Polyline], Int32) {
  let classified = classify_roles(doc.polylines)
  let n = classified.length()
  let areas : Array[Double] = Array::makei(n, fn(i) {
    if classified[i].closed && classified[i].points.length() >= 3 {
      abs_area(classified[i].points)
    } else {
      0.0
    }
  })

  let hatch_all : Array[Polyline] = []
  for i = 0; i < n; i = i + 1 {
    let pl = classified[i]
    if !pl.closed || pl.points.length() < 3 || pl.role != OuterContour {
      continue
    }
    // Collect direct child InnerHoles enclosed inside this OuterContour
    let holes : Array[Array[Point]] = []
    for j = 0; j < n; j = j + 1 {
      if i == j {
        continue
      }
      let cand = classified[j]
      if !cand.closed || cand.points.length() < 3 || cand.role != InnerHole {
        continue
      }
      if areas[i] > areas[j] + 1.0e-5 {
        match ring_interior_probe(cand.points) {
          Some(pb) =>
            if point_in_ring(pb, pl.points) {
              // Ensure cand is not inside a smaller intermediate OuterContour inside i
              let mut direct = true
              for k = 0; k < n; k = k + 1 {
                if k == i || k == j {
                  continue
                }
                let mid = classified[k]
                if mid.closed &&
                  mid.points.length() >= 3 &&
                  mid.role == OuterContour &&
                  areas[k] < areas[i] - 1.0e-5 &&
                  areas[k] > areas[j] + 1.0e-5 &&
                  point_in_ring(pb, mid.points) {
                  direct = false
                  break
                }
              }
              if direct {
                holes.push(cand.points)
              }
            }
          None => ()
        }
      }
    }
    let lines = hatch_polygon_with_holes(
      { outer: pl.points, holes, layer: cfg.layer, },
      cfg,
    )
    for l in lines {
      hatch_all.push(l)
    }
  }
  (hatch_all, hatch_all.length())
}
