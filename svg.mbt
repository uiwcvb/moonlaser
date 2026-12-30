///|
/// 2D affine matrix [a b c d e f] representing:
/// x' = a*x + c*y + e
/// y' = b*x + d*y + f
priv struct Mat2D {
  a : Double
  b : Double
  c : Double
  d : Double
  e : Double
  f : Double
}

///|
fn mat_identity() -> Mat2D {
  { a: 1.0, b: 0.0, c: 0.0, d: 1.0, e: 0.0, f: 0.0, }
}

///|
fn mat_mul(m1 : Mat2D, m2 : Mat2D) -> Mat2D {
  {
    a: m1.a * m2.a + m1.c * m2.b,
    b: m1.b * m2.a + m1.d * m2.b,
    c: m1.a * m2.c + m1.c * m2.d,
    d: m1.b * m2.c + m1.d * m2.d,
    e: m1.a * m2.e + m1.c * m2.f + m1.e,
    f: m1.b * m2.e + m1.d * m2.f + m1.f,
  }
}

///|
fn mat_apply(m : Mat2D, p : Point) -> Point {
  pt(m.a * p.x + m.c * p.y + m.e, m.b * p.x + m.d * p.y + m.f)
}

///|
fn is_ws(ch : Char) -> Bool {
  ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r'
}

///|
fn is_digit(ch : Char) -> Bool {
  ch >= '0' && ch <= '9'
}

///|
fn is_alpha(ch : Char) -> Bool {
  (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z')
}

///|
fn parse_num_safe(s : String) -> Double {
  let trimmed = s.trim().to_owned()
  if trimmed.is_empty() {
    return 0.0
  }
  @string.parse_double(trimmed) catch {
    _ => 0.0
  }
}

///|
/// Extract all floating-point numbers from a string (space/comma separated).
fn extract_numbers(s : String) -> Array[Double] {
  let chars = s.to_array()
  let n = chars.length()
  let out : Array[Double] = []
  let mut i = 0
  while i < n {
    let ch = chars[i]
    if ch == '-' || ch == '+' || ch == '.' || is_digit(ch) {
      let start = i
      if ch == '-' || ch == '+' {
        i += 1
      }
      let mut seen_dot = false
      while i < n && (is_digit(chars[i]) || (!seen_dot && chars[i] == '.')) {
        if chars[i] == '.' {
          seen_dot = true
        }
        i += 1
      }
      if i < n && (chars[i] == 'e' || chars[i] == 'E') {
        let exp_pos = i
        i += 1
        if i < n && (chars[i] == '+' || chars[i] == '-') {
          i += 1
        }
        let mut has_exp_digit = false
        while i < n && is_digit(chars[i]) {
          has_exp_digit = true
          i += 1
        }
        if !has_exp_digit {
          i = exp_pos
        }
      }
      let sb = StringBuilder()
      for k = start; k < i; k = k + 1 {
        sb.write_char(chars[k])
      }
      let tok = sb.to_string()
      if tok != "-" && tok != "+" && tok != "." && tok != "-." && tok != "+." {
        out.push(parse_num_safe(tok))
      }
    } else {
      i += 1
    }
  }
  out
}

///|
fn parse_transform(spec : String) -> Mat2D {
  if spec.is_empty() {
    return mat_identity()
  }
  let mut cur = mat_identity()
  let chars = spec.to_array()
  let n = chars.length()
  let mut i = 0
  while i < n {
    while i < n && !is_alpha(chars[i]) {
      i += 1
    }
    if i >= n {
      break
    }
    let name_sb = StringBuilder()
    while i < n && is_alpha(chars[i]) {
      name_sb.write_char(chars[i])
      i += 1
    }
    while i < n && chars[i] != '(' {
      i += 1
    }
    if i >= n {
      break
    }
    i += 1
    let args_sb = StringBuilder()
    while i < n && chars[i] != ')' {
      args_sb.write_char(chars[i])
      i += 1
    }
    if i < n {
      i += 1
    }
    let fname = name_sb.to_string().to_lower()
    let nums = extract_numbers(args_sb.to_string())
    let m = match fname {
      "translate" => {
        let tx = if nums.length() >= 1 { nums[0] } else { 0.0 }
        let ty = if nums.length() >= 2 { nums[1] } else { 0.0 }
        { a: 1.0, b: 0.0, c: 0.0, d: 1.0, e: tx, f: ty, }
      }
      "scale" => {
        let sx = if nums.length() >= 1 { nums[0] } else { 1.0 }
        let sy = if nums.length() >= 2 { nums[1] } else { sx }
        { a: sx, b: 0.0, c: 0.0, d: sy, e: 0.0, f: 0.0, }
      }
      "rotate" => {
        let deg = if nums.length() >= 1 { nums[0] } else { 0.0 }
        let rad = deg * @math.PI / 180.0
        let cos_a = @math.cos(rad)
        let sin_a = @math.sin(rad)
        let rot : Mat2D = {
          a: cos_a,
          b: sin_a,
          c: -sin_a,
          d: cos_a,
          e: 0.0,
          f: 0.0,
        }
        if nums.length() >= 3 {
          let cx = nums[1]
          let cy = nums[2]
          let t1 : Mat2D = { a: 1.0, b: 0.0, c: 0.0, d: 1.0, e: cx, f: cy, }
          let t2 : Mat2D = { a: 1.0, b: 0.0, c: 0.0, d: 1.0, e: -cx, f: -cy, }
          mat_mul(t1, mat_mul(rot, t2))
        } else {
          rot
        }
      }
      "matrix" =>
        if nums.length() >= 6 {
          {
            a: nums[0],
            b: nums[1],
            c: nums[2],
            d: nums[3],
            e: nums[4],
            f: nums[5],
          }
        } else {
          mat_identity()
        }
      _ => mat_identity()
    }
    cur = mat_mul(cur, m)
  }
  cur
}

///|
fn vec_angle(ux : Double, uy : Double, vx : Double, vy : Double) -> Double {
  let sign = if ux * vy - uy * vx < 0.0 { -1.0 } else { 1.0 }
  let dot_val = ux * vx + uy * vy
  let len = @math.hypot(ux, uy) * @math.hypot(vx, vy)
  if len <= 1.0e-12 {
    return 0.0
  }
  let mut ratio = dot_val / len
  if ratio > 1.0 {
    ratio = 1.0
  } else if ratio < -1.0 {
    ratio = -1.0
  }
  sign * @math.acos(ratio)
}

///|
/// Flatten an SVG elliptical arc (W3C SVG 1.1 Appendix F.6.5/F.6.6 endpoint-to-center).
fn flatten_arc(
  p0 : Point,
  rx_in : Double,
  ry_in : Double,
  x_rot_deg : Double,
  large_arc : Bool,
  sweep : Bool,
  p1 : Point,
  tol : Double,
  out : Array[Point],
) -> Unit {
  if point_near(p0, p1, 1.0e-7) {
    return
  }
  let mut rx = abs_d(rx_in)
  let mut ry = abs_d(ry_in)
  if rx <= 1.0e-9 || ry <= 1.0e-9 {
    out.push(p1)
    return
  }
  let phi = x_rot_deg * @math.PI / 180.0
  let cos_phi = @math.cos(phi)
  let sin_phi = @math.sin(phi)
  let dx2 = (p0.x - p1.x) * 0.5
  let dy2 = (p0.y - p1.y) * 0.5
  let x1p = cos_phi * dx2 + sin_phi * dy2
  let y1p = -sin_phi * dx2 + cos_phi * dy2

  let rx2 = rx * rx
  let ry2 = ry * ry
  let x1p2 = x1p * x1p
  let y1p2 = y1p * y1p
  let lambda = x1p2 / rx2 + y1p2 / ry2
  if lambda > 1.0 {
    let s = lambda.sqrt()
    rx = rx * s
    ry = ry * s
  }
  let rx2_s = rx * rx
  let ry2_s = ry * ry
  let num = max_d(0.0, rx2_s * ry2_s - rx2_s * y1p2 - ry2_s * x1p2)
  let den = rx2_s * y1p2 + ry2_s * x1p2
  let factor = if den <= 1.0e-12 { 0.0 } else { (num / den).sqrt() }
  let sign = if large_arc == sweep { -1.0 } else { 1.0 }
  let cxp = sign * factor * (rx * y1p / ry)
  let cyp = sign * factor * (-ry * x1p / rx)
  let cx = cos_phi * cxp - sin_phi * cyp + (p0.x + p1.x) * 0.5
  let cy = sin_phi * cxp + cos_phi * cyp + (p0.y + p1.y) * 0.5

  let ux = (x1p - cxp) / rx
  let uy = (y1p - cyp) / ry
  let vx = (-x1p - cxp) / rx
  let vy = (-y1p - cyp) / ry
  let theta1 = vec_angle(1.0, 0.0, ux, uy)
  let mut dtheta = vec_angle(ux, uy, vx, vy)
  if !sweep && dtheta > 0.0 {
    dtheta -= 2.0 * @math.PI
  } else if sweep && dtheta < 0.0 {
    dtheta += 2.0 * @math.PI
  }

  let r_max = max_d(rx, ry)
  let seg_by_tol = if r_max > tol && tol > 1.0e-5 {
    let cos_half = max_d(-1.0, min_d(1.0, 1.0 - tol / r_max))
    let max_step = max_d(0.05, 2.0 * @math.acos(cos_half))
    @math.ceil(abs_d(dtheta) / max_step).to_int()
  } else {
    16
  }
  let steps = if seg_by_tol < 4 {
    4
  } else if seg_by_tol > 128 {
    128
  } else {
    seg_by_tol
  }
  for k = 1; k <= steps; k = k + 1 {
    if k == steps {
      out.push(p1)
    } else {
      let t = k.to_double() / steps.to_double()
      let ang = theta1 + dtheta * t
      let ex = rx * @math.cos(ang)
      let ey = ry * @math.sin(ang)
      out.push(
        pt(cos_phi * ex - sin_phi * ey + cx, sin_phi * ex + cos_phi * ey + cy),
      )
    }
  }
}

///|
/// Flatten cubic Bezier curve recursively by midpoint flatness error.
fn flatten_cubic(
  p0 : Point,
  p1 : Point,
  p2 : Point,
  p3 : Point,
  tol : Double,
  depth : Int32,
  out : Array[Point],
) -> Unit {
  if depth >= 10 {
    out.push(p3)
    return
  }
  let d1 = point_to_segment_dist(p1, p0, p3)
  let d2 = point_to_segment_dist(p2, p0, p3)
  if d1 <= tol && d2 <= tol {
    out.push(p3)
    return
  }
  let p01 = pt((p0.x + p1.x) * 0.5, (p0.y + p1.y) * 0.5)
  let p12 = pt((p1.x + p2.x) * 0.5, (p1.y + p2.y) * 0.5)
  let p23 = pt((p2.x + p3.x) * 0.5, (p2.y + p3.y) * 0.5)
  let p012 = pt((p01.x + p12.x) * 0.5, (p01.y + p12.y) * 0.5)
  let p123 = pt((p12.x + p23.x) * 0.5, (p12.y + p23.y) * 0.5)
  let mid = pt((p012.x + p123.x) * 0.5, (p012.y + p123.y) * 0.5)
  flatten_cubic(p0, p01, p012, mid, tol, depth + 1, out)
  flatten_cubic(mid, p123, p23, p3, tol, depth + 1, out)
}

///|
/// Flatten quadratic Bezier curve by converting to cubic or recursive midpoint.
fn flatten_quad(
  p0 : Point,
  p1 : Point,
  p2 : Point,
  tol : Double,
  depth : Int32,
  out : Array[Point],
) -> Unit {
  if depth >= 10 || point_to_segment_dist(p1, p0, p2) <= tol {
    out.push(p2)
    return
  }
  let p01 = pt((p0.x + p1.x) * 0.5, (p0.y + p1.y) * 0.5)
  let p12 = pt((p1.x + p2.x) * 0.5, (p1.y + p2.y) * 0.5)
  let mid = pt((p01.x + p12.x) * 0.5, (p01.y + p12.y) * 0.5)
  flatten_quad(p0, p01, mid, tol, depth + 1, out)
  flatten_quad(mid, p12, p2, tol, depth + 1, out)
}

///|
priv enum PathToken {
  Cmd(Char)
  Num(Double)
}

///|
fn tokenize_path_d(d : String) -> Array[PathToken] {
  let chars = d.to_array()
  let n = chars.length()
  let out : Array[PathToken] = []
  let mut i = 0
  while i < n {
    let ch = chars[i]
    if is_ws(ch) || ch == ',' {
      i += 1
    } else if is_alpha(ch) {
      out.push(Cmd(ch))
      i += 1
    } else if ch == '-' || ch == '+' || ch == '.' || is_digit(ch) {
      let start = i
      if ch == '-' || ch == '+' {
        i += 1
      }
      let mut seen_dot = false
      while i < n && (is_digit(chars[i]) || (!seen_dot && chars[i] == '.')) {
        if chars[i] == '.' {
          seen_dot = true
        }
        i += 1
      }
      if i < n && (chars[i] == 'e' || chars[i] == 'E') {
        let exp_pos = i
        i += 1
        if i < n && (chars[i] == '+' || chars[i] == '-') {
          i += 1
        }
        let mut has_exp = false
        while i < n && is_digit(chars[i]) {
          has_exp = true
          i += 1
        }
        if !has_exp {
          i = exp_pos
        }
      }
      let sb = StringBuilder()
      for k = start; k < i; k = k + 1 {
        sb.write_char(chars[k])
      }
      out.push(Num(parse_num_safe(sb.to_string())))
    } else {
      i += 1
    }
  }
  out
}

///|
/// Parse an SVG path `d` string into one or more polylines.
pub fn parse_svg_path_d(
  d : String,
  layer : String,
  bezier_tol~ : Double = 0.25,
) -> Array[Polyline] {
  let tokens = tokenize_path_d(d)
  let out : Array[Polyline] = []
  let mut cur_pts : Array[Point] = []
  let mut cur = pt(0.0, 0.0)
  let mut sub_start = pt(0.0, 0.0)
  let mut last_ctrl : Point? = None
  let mut last_cmd = ' '
  let mut idx = 0
  let n = tokens.length()

  fn flush_open(pts : Array[Point], closed : Bool) -> Unit {
    let cleaned = if closed {
      clean_ring(pts, 1.0e-6)
    } else {
      let tmp : Array[Point] = []
      for p in pts {
        if tmp.is_empty() || !point_near(tmp[tmp.length() - 1], p, 1.0e-6) {
          tmp.push(p)
        }
      }
      tmp
    }
    if (closed && cleaned.length() >= 3) || (!closed && cleaned.length() >= 2) {
      out.push({
        points: cleaned,
        closed,
        layer,
        role: if closed {
          OuterContour
        } else {
          OpenStroke
        },
      })
    }
  }

  let mut active_cmd = ' '
  while idx < n {
    match tokens[idx] {
      Cmd(c) => {
        active_cmd = c
        idx += 1
        if active_cmd == 'Z' || active_cmd == 'z' {
          if !cur_pts.is_empty() {
            flush_open(cur_pts, true)
            cur_pts = []
          }
          cur = sub_start
          last_ctrl = None
          last_cmd = active_cmd
          active_cmd = ' '
          continue
        }
      }
      Num(_) =>
        if active_cmd == 'M' {
          active_cmd = 'L'
        } else if active_cmd == 'm' {
          active_cmd = 'l'
        }
    }
    match active_cmd {
      'M' | 'm' => {
        if idx + 1 >= n {
          break
        }
        match (tokens[idx], tokens[idx + 1]) {
          (Num(x), Num(y)) => {
            if !cur_pts.is_empty() {
              flush_open(cur_pts, false)
              cur_pts = []
            }
            let next = if active_cmd == 'm' {
              pt(cur.x + x, cur.y + y)
            } else {
              pt(x, y)
            }
            cur = next
            sub_start = next
            cur_pts.push(next)
            last_ctrl = None
            last_cmd = active_cmd
            idx += 2
          }
          _ => idx += 1
        }
      }
      'L' | 'l' => {
        if idx + 1 >= n {
          break
        }
        match (tokens[idx], tokens[idx + 1]) {
          (Num(x), Num(y)) => {
            let next = if active_cmd == 'l' {
              pt(cur.x + x, cur.y + y)
            } else {
              pt(x, y)
            }
            cur = next
            cur_pts.push(next)
            last_ctrl = None
            last_cmd = active_cmd
            idx += 2
          }
          _ => idx += 1
        }
      }
      'H' | 'h' => {
        if idx >= n {
          break
        }
        match tokens[idx] {
          Num(x) => {
            let nx = if active_cmd == 'h' { cur.x + x } else { x }
            cur = pt(nx, cur.y)
            cur_pts.push(cur)
            last_ctrl = None
            last_cmd = active_cmd
            idx += 1
          }
          _ => idx += 1
        }
      }
      'V' | 'v' => {
        if idx >= n {
          break
        }
        match tokens[idx] {
          Num(y) => {
            let ny = if active_cmd == 'v' { cur.y + y } else { y }
            cur = pt(cur.x, ny)
            cur_pts.push(cur)
            last_ctrl = None
            last_cmd = active_cmd
            idx += 1
          }
          _ => idx += 1
        }
      }
      'C' | 'c' => {
        if idx + 5 >= n {
          break
        }
        match
          (
            tokens[idx],
            tokens[idx + 1],
            tokens[idx + 2],
            tokens[idx + 3],
            tokens[idx + 4],
            tokens[idx + 5],
          ) {
          (Num(x1), Num(y1), Num(x2), Num(y2), Num(x), Num(y)) => {
            let rel = active_cmd == 'c'
            let p1 = if rel { pt(cur.x + x1, cur.y + y1) } else { pt(x1, y1) }
            let p2 = if rel { pt(cur.x + x2, cur.y + y2) } else { pt(x2, y2) }
            let p3 = if rel { pt(cur.x + x, cur.y + y) } else { pt(x, y) }
            flatten_cubic(cur, p1, p2, p3, bezier_tol, 0, cur_pts)
            cur = p3
            last_ctrl = Some(p2)
            last_cmd = active_cmd
            idx += 6
          }
          _ => idx += 1
        }
      }
      'S' | 's' => {
        if idx + 3 >= n {
          break
        }
        match (tokens[idx], tokens[idx + 1], tokens[idx + 2], tokens[idx + 3]) {
          (Num(x2), Num(y2), Num(x), Num(y)) => {
            let rel = active_cmd == 's'
            let p1 = match last_ctrl {
              Some(lc) if last_cmd == 'C' ||
                last_cmd == 'c' ||
                last_cmd == 'S' ||
                last_cmd == 's' => pt(2.0 * cur.x - lc.x, 2.0 * cur.y - lc.y)
              _ => cur
            }
            let p2 = if rel { pt(cur.x + x2, cur.y + y2) } else { pt(x2, y2) }
            let p3 = if rel { pt(cur.x + x, cur.y + y) } else { pt(x, y) }
            flatten_cubic(cur, p1, p2, p3, bezier_tol, 0, cur_pts)
            cur = p3
            last_ctrl = Some(p2)
            last_cmd = active_cmd
            idx += 4
          }
          _ => idx += 1
        }
      }
      'Q' | 'q' => {
        if idx + 3 >= n {
          break
        }
        match (tokens[idx], tokens[idx + 1], tokens[idx + 2], tokens[idx + 3]) {
          (Num(x1), Num(y1), Num(x), Num(y)) => {
            let rel = active_cmd == 'q'
            let p1 = if rel { pt(cur.x + x1, cur.y + y1) } else { pt(x1, y1) }
            let p2 = if rel { pt(cur.x + x, cur.y + y) } else { pt(x, y) }
            flatten_quad(cur, p1, p2, bezier_tol, 0, cur_pts)
            cur = p2
            last_ctrl = Some(p1)
            last_cmd = active_cmd
            idx += 4
          }
          _ => idx += 1
        }
      }
      'T' | 't' => {
        if idx + 1 >= n {
          break
        }
        match (tokens[idx], tokens[idx + 1]) {
          (Num(x), Num(y)) => {
            let rel = active_cmd == 't'
            let p1 = match last_ctrl {
              Some(lc) if last_cmd == 'Q' ||
                last_cmd == 'q' ||
                last_cmd == 'T' ||
                last_cmd == 't' => pt(2.0 * cur.x - lc.x, 2.0 * cur.y - lc.y)
              _ => cur
            }
            let p2 = if rel { pt(cur.x + x, cur.y + y) } else { pt(x, y) }
            flatten_quad(cur, p1, p2, bezier_tol, 0, cur_pts)
            cur = p2
            last_ctrl = Some(p1)
            last_cmd = active_cmd
            idx += 2
          }
          _ => idx += 1
        }
      }
      'A' | 'a' => {
        if idx + 6 >= n {
          break
        }
        match
          (
            tokens[idx],
            tokens[idx + 1],
            tokens[idx + 2],
            tokens[idx + 3],
            tokens[idx + 4],
            tokens[idx + 5],
            tokens[idx + 6],
          ) {
          (
            Num(rx),
            Num(ry),
            Num(rot),
            Num(large_f),
            Num(sweep_f),
            Num(x),
            Num(y),
          ) => {
            let rel = active_cmd == 'a'
            let target = if rel { pt(cur.x + x, cur.y + y) } else { pt(x, y) }
            flatten_arc(
              cur,
              rx,
              ry,
              rot,
              abs_d(large_f) > 0.5,
              abs_d(sweep_f) > 0.5,
              target,
              bezier_tol,
              cur_pts,
            )
            cur = target
            last_ctrl = None
            last_cmd = active_cmd
            idx += 7
          }
          _ => idx += 1
        }
      }
      _ => idx += 1
    }
  }
  if !cur_pts.is_empty() {
    flush_open(cur_pts, false)
  }
  out
}

///|
fn circle_to_points(
  cx : Double,
  cy : Double,
  rx : Double,
  ry : Double,
  segments : Int32,
) -> Array[Point] {
  let pts : Array[Point] = Array(capacity=segments)
  let two_pi = 2.0 * @math.PI
  for i = 0; i < segments; i = i + 1 {
    let ang = two_pi * i.to_double() / segments.to_double()
    pts.push(pt(cx + rx * @math.cos(ang), cy + ry * @math.sin(ang)))
  }
  pts
}

///|
fn parse_attr_map(tag_body : String) -> Map[String, String] {
  let attrs : Map[String, String] = Map([])
  let chars = tag_body.to_array()
  let n = chars.length()
  let mut i = 0
  // Skip tag name
  while i < n && !is_ws(chars[i]) {
    i += 1
  }
  while i < n {
    while i < n && (is_ws(chars[i]) || chars[i] == '/') {
      i += 1
    }
    if i >= n {
      break
    }
    let key_sb = StringBuilder()
    while i < n && chars[i] != '=' && !is_ws(chars[i]) && chars[i] != '/' {
      key_sb.write_char(chars[i])
      i += 1
    }
    let key = key_sb.to_string().to_lower()
    while i < n && is_ws(chars[i]) {
      i += 1
    }
    if i < n && chars[i] == '=' {
      i += 1
      while i < n && is_ws(chars[i]) {
        i += 1
      }
      if i < n && (chars[i] == '"' || chars[i] == '\'') {
        let quote = chars[i]
        i += 1
        let val_sb = StringBuilder()
        while i < n && chars[i] != quote {
          val_sb.write_char(chars[i])
          i += 1
        }
        if i < n {
          i += 1
        }
        if !key.is_empty() {
          attrs[key] = val_sb.to_string()
        }
      } else {
        let val_sb = StringBuilder()
        while i < n && !is_ws(chars[i]) {
          val_sb.write_char(chars[i])
          i += 1
        }
        if !key.is_empty() {
          attrs[key] = val_sb.to_string()
        }
      }
    }
  }
  attrs
}

///|
fn transform_polyline(pl : Polyline, m : Mat2D) -> Polyline {
  let pts : Array[Point] = Array(capacity=pl.points.length())
  for p in pl.points {
    pts.push(mat_apply(m, p))
  }
  { points: pts, closed: pl.closed, layer: pl.layer, role: pl.role, }
}

///|
/// Split an SVG length string like "100mm", "4in", "50%", or "200" into (value, unit_lowercase).
fn split_length_unit(raw : String) -> (Double, String)? {
  let s = raw.trim().to_owned()
  if s.is_empty() {
    return None
  }
  let chars = s.to_array()
  let n = chars.length()
  let mut i = 0
  if chars[i] == '+' || chars[i] == '-' {
    i += 1
  }
  let mut has_digit = false
  let mut seen_dot = false
  while i < n && (is_digit(chars[i]) || (!seen_dot && chars[i] == '.')) {
    if is_digit(chars[i]) {
      has_digit = true
    } else {
      seen_dot = true
    }
    i += 1
  }
  if !has_digit {
    return None
  }
  if i < n && (chars[i] == 'e' || chars[i] == 'E') {
    let exp_pos = i
    i += 1
    if i < n && (chars[i] == '+' || chars[i] == '-') {
      i += 1
    }
    let mut exp_digits = false
    while i < n && is_digit(chars[i]) {
      exp_digits = true
      i += 1
    }
    if !exp_digits {
      i = exp_pos
    }
  }
  let num_sb = StringBuilder()
  for k = 0; k < i; k = k + 1 {
    num_sb.write_char(chars[k])
  }
  let unit_sb = StringBuilder()
  for k = i; k < n; k = k + 1 {
    if !is_ws(chars[k]) {
      unit_sb.write_char(chars[k])
    }
  }
  let val = @string.parse_double(num_sb.to_string()) catch { _ => return None }
  Some((val, unit_sb.to_string().to_lower()))
}

///|
/// Convert an SVG length attribute into physical millimeters (mm).
/// Returns Some((mm, unit_tag, is_explicit_physical)) or None for percentages/invalid strings.
fn parse_svg_length_mm(
  raw : String,
  dpi : Double,
  unitless_mm : Double,
) -> (Double, String, Bool)? {
  match split_length_unit(raw) {
    None => None
    Some((v, unit)) =>
      match unit {
        "mm" => Some((v, "mm", true))
        "cm" => Some((v * 10.0, "cm", true))
        "in" => Some((v * 25.4, "in", true))
        "pt" => Some((v * (25.4 / 72.0), "pt", true))
        "pc" => Some((v * (25.4 / 6.0), "pc", true))
        "px" => Some((v * (25.4 / dpi), "px", true))
        "" => Some((v * unitless_mm, "unitless", false))
        _ => None
      }
  }
}

///|
/// Parse an element coordinate/dimension into root user units so that multiplying by
/// `root_scale` yields exact physical millimeters.
fn parse_elem_coord(
  raw : String,
  dpi : Double,
  root_scale : Double,
  ref_vb_size : Double,
) -> Double {
  match split_length_unit(raw) {
    None => 0.0
    Some((v, unit)) => {
      let safe_scale = if abs_d(root_scale) <= 1.0e-12 {
        1.0
      } else {
        root_scale
      }
      match unit {
        "" => v
        "%" => v * 0.01 * ref_vb_size
        "mm" => v / safe_scale
        "cm" => v * 10.0 / safe_scale
        "in" => v * 25.4 / safe_scale
        "pt" => v * (25.4 / 72.0) / safe_scale
        "pc" => v * (25.4 / 6.0) / safe_scale
        "px" => v * (25.4 / dpi) / safe_scale
        _ => v
      }
    }
  }
}

///|
fn parse_preserve_aspect_ratio(spec : String) -> (Bool, Double, Double, Bool) {
  let parts : Array[String] = []
  for tok in spec.split(" ") {
    let t = tok.trim().to_owned()
    if !t.is_empty() {
      parts.push(t)
    }
  }
  let mut idx = 0
  if idx < parts.length() && parts[idx].to_lower() == "defer" {
    idx += 1
  }
  if idx >= parts.length() {
    return (false, 0.5, 0.5, false)
  }
  let align = parts[idx].to_lower()
  if align == "none" {
    return (true, 0.0, 0.0, false)
  }
  let ax = if align.has_prefix("xmin") {
    0.0
  } else if align.has_prefix("xmax") {
    1.0
  } else {
    0.5
  }
  let ay = if align.contains("ymin") {
    0.0
  } else if align.contains("ymax") {
    1.0
  } else {
    0.5
  }
  let is_slice = idx + 1 < parts.length() &&
    parts[idx + 1].to_lower() == "slice"
  (false, ax, ay, is_slice)
}

///|
/// Build the root <svg> viewport-to-physical-millimeters affine transform.
fn build_svg_root_transform(
  attrs : Map[String, String],
  dpi : Double,
  user_unit_mm : Double?,
) -> (Double, Double, Double, Double, Double, Double, Mat2D, String) {
  let safe_dpi = if dpi > 0.0 { dpi } else { 96.0 }
  let default_px_mm = 25.4 / safe_dpi
  let unitless_mm = match user_unit_mm {
    Some(u) if u > 0.0 => u
    _ => default_px_mm
  }

  let vb_nums = match attrs.get("viewbox") {
    Some(vb) => extract_numbers(vb)
    None => []
  }
  let has_vb = vb_nums.length() >= 4 && vb_nums[2] > 0.0 && vb_nums[3] > 0.0
  let vb_x = if has_vb { vb_nums[0] } else { 0.0 }
  let vb_y = if has_vb { vb_nums[1] } else { 0.0 }
  let vb_w = if has_vb { vb_nums[2] } else { 240.0 }
  let vb_h = if has_vb { vb_nums[3] } else { 180.0 }

  let w_parsed = match attrs.get("width") {
    Some(w) => parse_svg_length_mm(w, safe_dpi, unitless_mm)
    None => None
  }
  let h_parsed = match attrs.get("height") {
    Some(h) => parse_svg_length_mm(h, safe_dpi, unitless_mm)
    None => None
  }

  if has_vb {
    let (phys_w, phys_h, src_desc) = match (w_parsed, h_parsed) {
      (Some((pw, wu, _)), Some((ph, hu, _))) =>
        (pw, ph, "explicit \{wu}/\{hu} + viewBox")
      (Some((pw, wu, _)), None) =>
        (pw, pw * (vb_h / vb_w), "explicit width(\{wu}) + viewBox aspect")
      (None, Some((ph, hu, _))) =>
        (ph * (vb_w / vb_h), ph, "explicit height(\{hu}) + viewBox aspect")
      (None, None) => {
        let s = unitless_mm
        let note = match user_unit_mm {
          Some(u) => "viewBox-only @ --unit-mm \{fmt_num(u)}"
          None => "viewBox-only @ \{fmt_num(safe_dpi)} DPI"
        }
        (vb_w * s, vb_h * s, note)
      }
    }
    let sx_raw = phys_w / vb_w
    let sy_raw = phys_h / vb_h
    let par_str = match attrs.get("preserveaspectratio") {
      Some(p) => p
      None => "xMidYMid meet"
    }
    let (is_none, ax, ay, is_slice) = parse_preserve_aspect_ratio(par_str)
    let (sx, sy, tx, ty) = if is_none {
      (sx_raw, sy_raw, -vb_x * sx_raw, -vb_y * sy_raw)
    } else {
      let s = if is_slice {
        max_d(sx_raw, sy_raw)
      } else {
        min_d(sx_raw, sy_raw)
      }
      let extra_x = phys_w - vb_w * s
      let extra_y = phys_h - vb_h * s
      (s, s, ax * extra_x - vb_x * s, ay * extra_y - vb_y * s)
    }
    let mat : Mat2D = { a: sx, b: 0.0, c: 0.0, d: sy, e: tx, f: ty, }
    let note = "\{src_desc} (\{fmt_num(phys_w)}x\{fmt_num(phys_h)}mm, scale=\{fmt_num(sx)} mm/u)"
    (phys_w, phys_h, vb_w, vb_h, sx, sy, mat, note)
  } else {
    let phys_w = match w_parsed {
      Some((pw, _, _)) => pw
      None => 240.0 * unitless_mm
    }
    let phys_h = match h_parsed {
      Some((ph, _, _)) => ph
      None => 180.0 * unitless_mm
    }
    let s = unitless_mm
    let note = match (w_parsed, h_parsed) {
      (Some((_, wu, true)), Some((_, hu, true))) =>
        "viewport \{wu}/\{hu} (\{fmt_num(phys_w)}x\{fmt_num(phys_h)}mm, unit=\{fmt_num(s)} mm/u)"
      _ =>
        match user_unit_mm {
          Some(u) => "user-unit @ \{fmt_num(u)} mm/u"
          None => "CSS px @ \{fmt_num(safe_dpi)} DPI (\{fmt_num(s)} mm/px)"
        }
    }
    let mat : Mat2D = { a: s, b: 0.0, c: 0.0, d: s, e: 0.0, f: 0.0, }
    (phys_w, phys_h, phys_w / s, phys_h / s, s, s, mat, note)
  }
}

///|
/// Parse an SVG XML string into a physical-millimeter Document with hierarchical <g> transforms,
/// physical unit scaling (mm, cm, in, pt, pc, px), viewBox/preserveAspectRatio mapping, and layer IDs.
pub fn parse_svg(
  svg : String,
  circle_segments~ : Int32 = 32,
  bezier_tol~ : Double = 0.1,
  dpi~ : Double = 96.0,
  user_unit_mm? : Double,
) -> Document {
  let chars = svg.to_array()
  let n = chars.length()
  let safe_dpi = if dpi > 0.0 { dpi } else { 96.0 }
  let default_s = match user_unit_mm {
    Some(u) if u > 0.0 => u
    _ => 25.4 / safe_dpi
  }
  let polylines : Array[Polyline] = []
  let mut root_sx = default_s
  let mut root_sy = default_s
  let mut vb_w = 240.0
  let mut vb_h = 180.0
  let mut doc_w = 240.0 * default_s
  let mut doc_h = 180.0 * default_s
  let mut unit_note = "CSS px @ \{fmt_num(safe_dpi)} DPI"
  let mat_stack : Array[Mat2D] = [
    { a: default_s, b: 0.0, c: 0.0, d: default_s, e: 0.0, f: 0.0, },
  ]
  let layer_stack : Array[String] = ["default"]
  let mut i = 0

  while i < n {
    if chars[i] != '<' {
      i += 1
      continue
    }
    if i + 3 < n &&
      chars[i + 1] == '!' &&
      chars[i + 2] == '-' &&
      chars[i + 3] == '-' {
      i += 4
      while i + 2 < n &&
            !(chars[i] == '-' && chars[i + 1] == '-' && chars[i + 2] == '>') {
        i += 1
      }
      i += 3
      continue
    }
    if i + 1 < n && (chars[i + 1] == '?' || chars[i + 1] == '!') {
      while i < n && chars[i] != '>' {
        i += 1
      }
      i += 1
      continue
    }
    let start = i + 1
    let mut quote : Char? = None
    i = start
    while i < n {
      let ch = chars[i]
      match quote {
        Some(q) => if ch == q { quote = None }
        None =>
          if ch == '"' || ch == '\'' {
            quote = Some(ch)
          } else if ch == '>' {
            break
          }
      }
      i += 1
    }
    if i >= n {
      break
    }
    let raw_sb = StringBuilder()
    for k = start; k < i; k = k + 1 {
      raw_sb.write_char(chars[k])
    }
    i += 1
    let tag_raw = raw_sb.to_string().trim().to_owned()
    if tag_raw.is_empty() {
      continue
    }
    if tag_raw.has_prefix("/") {
      let close_name = tag_raw[1:].trim().to_lower()
      if close_name == "g" {
        if mat_stack.length() > 1 {
          let _ = mat_stack.pop()
        }
        if layer_stack.length() > 1 {
          let _ = layer_stack.pop()
        }
      }
      continue
    }
    let self_closing = tag_raw.has_suffix("/")
    let tag_chars = tag_raw.to_array()
    let name_sb = StringBuilder()
    let mut ti = 0
    while ti < tag_chars.length() &&
          !is_ws(tag_chars[ti]) &&
          tag_chars[ti] != '/' {
      name_sb.write_char(tag_chars[ti])
      ti += 1
    }
    let tag_name = name_sb.to_string().to_lower()
    let attrs = parse_attr_map(tag_raw)
    let cur_mat = mat_stack[mat_stack.length() - 1]
    let cur_layer = layer_stack[layer_stack.length() - 1]

    if tag_name == "svg" {
      let (pw, ph, vbw, vbh, sx, sy, root_mat, note) = build_svg_root_transform(
        attrs, safe_dpi, user_unit_mm,
      )
      doc_w = pw
      doc_h = ph
      vb_w = vbw
      vb_h = vbh
      root_sx = sx
      root_sy = sy
      unit_note = note
      mat_stack[0] = root_mat
      continue
    }

    if tag_name == "g" {
      if !self_closing {
        let local_m = match attrs.get("transform") {
          Some(t) => parse_transform(t)
          None => mat_identity()
        }
        mat_stack.push(mat_mul(cur_mat, local_m))
        let next_layer = match attrs.get("id") {
          Some(id) => id
          None => cur_layer
        }
        layer_stack.push(next_layer)
      }
      continue
    }

    let elem_mat = match attrs.get("transform") {
      Some(t) => mat_mul(cur_mat, parse_transform(t))
      None => cur_mat
    }
    let elem_layer = match attrs.get("id") {
      Some(id) => if cur_layer == "default" { id } else { cur_layer }
      None => cur_layer
    }

    let max_root_s = max_d(abs_d(root_sx), abs_d(root_sy))
    let local_tol = if max_root_s > 1.0e-9 {
      max_d(1.0e-4, min_d(10.0, bezier_tol / max_root_s))
    } else {
      bezier_tol
    }
    let avg_root_s = (abs_d(root_sx) + abs_d(root_sy)) * 0.5
    let vb_avg = (vb_w + vb_h) * 0.5

    match tag_name {
      "path" =>
        match attrs.get("d") {
          Some(d) =>
            for pl in parse_svg_path_d(d, elem_layer, bezier_tol=local_tol) {
              polylines.push(transform_polyline(pl, elem_mat))
            }
          None => ()
        }
      "rect" => {
        let x = match attrs.get("x") {
          Some(v) => parse_elem_coord(v, safe_dpi, root_sx, vb_w)
          None => 0.0
        }
        let y = match attrs.get("y") {
          Some(v) => parse_elem_coord(v, safe_dpi, root_sy, vb_h)
          None => 0.0
        }
        let w = match attrs.get("width") {
          Some(v) => parse_elem_coord(v, safe_dpi, root_sx, vb_w)
          None => 0.0
        }
        let h = match attrs.get("height") {
          Some(v) => parse_elem_coord(v, safe_dpi, root_sy, vb_h)
          None => 0.0
        }
        if w > 0.0 && h > 0.0 {
          let pts = [pt(x, y), pt(x + w, y), pt(x + w, y + h), pt(x, y + h)]
          polylines.push(
            transform_polyline(
              {
                points: pts,
                closed: true,
                layer: elem_layer,
                role: OuterContour,
              },
              elem_mat,
            ),
          )
        }
      }
      "circle" => {
        let cx = match attrs.get("cx") {
          Some(v) => parse_elem_coord(v, safe_dpi, root_sx, vb_w)
          None => 0.0
        }
        let cy = match attrs.get("cy") {
          Some(v) => parse_elem_coord(v, safe_dpi, root_sy, vb_h)
          None => 0.0
        }
        let r = match attrs.get("r") {
          Some(v) => parse_elem_coord(v, safe_dpi, avg_root_s, vb_avg)
          None => 0.0
        }
        if r > 0.0 {
          let pts = circle_to_points(cx, cy, r, r, circle_segments)
          polylines.push(
            transform_polyline(
              {
                points: pts,
                closed: true,
                layer: elem_layer,
                role: OuterContour,
              },
              elem_mat,
            ),
          )
        }
      }
      "ellipse" => {
        let cx = match attrs.get("cx") {
          Some(v) => parse_elem_coord(v, safe_dpi, root_sx, vb_w)
          None => 0.0
        }
        let cy = match attrs.get("cy") {
          Some(v) => parse_elem_coord(v, safe_dpi, root_sy, vb_h)
          None => 0.0
        }
        let rx = match attrs.get("rx") {
          Some(v) => parse_elem_coord(v, safe_dpi, root_sx, vb_w)
          None => 0.0
        }
        let ry = match attrs.get("ry") {
          Some(v) => parse_elem_coord(v, safe_dpi, root_sy, vb_h)
          None => 0.0
        }
        if rx > 0.0 && ry > 0.0 {
          let pts = circle_to_points(cx, cy, rx, ry, circle_segments)
          polylines.push(
            transform_polyline(
              {
                points: pts,
                closed: true,
                layer: elem_layer,
                role: OuterContour,
              },
              elem_mat,
            ),
          )
        }
      }
      "line" => {
        let x1 = match attrs.get("x1") {
          Some(v) => parse_elem_coord(v, safe_dpi, root_sx, vb_w)
          None => 0.0
        }
        let y1 = match attrs.get("y1") {
          Some(v) => parse_elem_coord(v, safe_dpi, root_sy, vb_h)
          None => 0.0
        }
        let x2 = match attrs.get("x2") {
          Some(v) => parse_elem_coord(v, safe_dpi, root_sx, vb_w)
          None => 0.0
        }
        let y2 = match attrs.get("y2") {
          Some(v) => parse_elem_coord(v, safe_dpi, root_sy, vb_h)
          None => 0.0
        }
        polylines.push(
          transform_polyline(
            {
              points: [pt(x1, y1), pt(x2, y2)],
              closed: false,
              layer: elem_layer,
              role: OpenStroke,
            },
            elem_mat,
          ),
        )
      }
      "polyline" | "polygon" =>
        match attrs.get("points") {
          Some(raw_pts) => {
            let nums = extract_numbers(raw_pts)
            let pts : Array[Point] = []
            let mut pi = 0
            while pi + 1 < nums.length() {
              pts.push(pt(nums[pi], nums[pi + 1]))
              pi += 2
            }
            let closed = tag_name == "polygon"
            if (closed && pts.length() >= 3) || (!closed && pts.length() >= 2) {
              polylines.push(
                transform_polyline(
                  {
                    points: pts,
                    closed,
                    layer: elem_layer,
                    role: if closed {
                      OuterContour
                    } else {
                      OpenStroke
                    },
                  },
                  elem_mat,
                ),
              )
            }
          }
          None => ()
        }
      other => ignore(other)
    }
  }
  {
    width: doc_w,
    height: doc_h,
    scale_x: root_sx,
    scale_y: root_sy,
    unit_note,
    polylines,
  }
}

///|
pub fn fmt_num(v : Double) -> String {
  let scaled = @math.round(v * 1000.0)
  let clean = if abs_d(scaled) < 0.5 { 0.0 } else { scaled / 1000.0 }
  clean.to_string()
}

///|
/// Render polylines to a clean cut-ready SVG document with explicit physical mm dimensions.
pub fn export_svg(doc : Document) -> String {
  let sb = StringBuilder()
  sb.write_string(
    "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\{fmt_num(doc.width)}mm\" height=\"\{fmt_num(doc.height)}mm\" viewBox=\"0 0 \{fmt_num(doc.width)} \{fmt_num(doc.height)}\">\n",
  )
  for pl in doc.polylines {
    if pl.points.length() < 2 {
      continue
    }
    let stroke = match pl.role {
      OuterContour => "#0f172a"
      InnerHole => "#0284c7"
      OpenStroke => "#16a34a"
      TabBridge => "#ea580c"
    }
    sb.write_string("  <path d=\"")
    sb.write_string("M \{fmt_num(pl.points[0].x)} \{fmt_num(pl.points[0].y)}")
    for i = 1; i < pl.points.length(); i = i + 1 {
      sb.write_string(
        " L \{fmt_num(pl.points[i].x)} \{fmt_num(pl.points[i].y)}",
      )
    }
    if pl.closed {
      sb.write_string(" Z")
    }
    sb.write_string(
      "\" fill=\"none\" stroke=\"\{stroke}\" stroke-width=\"0.35\" data-layer=\"\{pl.layer}\" />\n",
    )
  }
  sb.write_string("</svg>\n")
  sb.to_string()
}

///|
/// Render a visual debug SVG showing cut order, inner holes (teal), outer contours (blue),
/// and rapid G0 laser-off travel moves (red dashed lines), with explicit mm dimensions.
pub fn export_visual_svg(doc : Document) -> String {
  let sb = StringBuilder()
  sb.write_string(
    "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\{fmt_num(doc.width)}mm\" height=\"\{fmt_num(doc.height)}mm\" viewBox=\"0 0 \{fmt_num(doc.width)} \{fmt_num(doc.height)}\">\n",
  )
  sb.write_string(
    "  <rect x=\"0\" y=\"0\" width=\"\{fmt_num(doc.width)}\" height=\"\{fmt_num(doc.height)}\" fill=\"#fafafa\" />\n",
  )
  // Rapid travel moves from origin (0,0) and between cut paths
  let mut head = pt(0.0, 0.0)
  for pl in doc.polylines {
    if pl.points.is_empty() {
      continue
    }
    let start_p = pl.points[0]
    if !point_near(head, start_p, 1.0e-5) {
      sb.write_string(
        "  <line x1=\"\{fmt_num(head.x)}\" y1=\"\{fmt_num(head.y)}\" x2=\"\{fmt_num(start_p.x)}\" y2=\"\{fmt_num(start_p.y)}\" stroke=\"#ef4444\" stroke-width=\"0.25\" stroke-dasharray=\"1.5,1.5\" opacity=\"0.75\" />\n",
      )
    }
    head = if pl.closed {
      pl.points[0]
    } else {
      pl.points[pl.points.length() - 1]
    }
  }
  // Cut paths colored by role
  for idx = 0; idx < doc.polylines.length(); idx = idx + 1 {
    let pl = doc.polylines[idx]
    if pl.points.length() < 2 {
      continue
    }
    let stroke = match pl.role {
      OuterContour => "#1d4ed8"
      InnerHole => "#0d9488"
      OpenStroke => "#16a34a"
      TabBridge => "#ea580c"
    }
    sb.write_string("  <path d=\"")
    sb.write_string("M \{fmt_num(pl.points[0].x)} \{fmt_num(pl.points[0].y)}")
    for i = 1; i < pl.points.length(); i = i + 1 {
      sb.write_string(
        " L \{fmt_num(pl.points[i].x)} \{fmt_num(pl.points[i].y)}",
      )
    }
    if pl.closed {
      sb.write_string(" Z")
    }
    sb.write_string(
      "\" fill=\"none\" stroke=\"\{stroke}\" stroke-width=\"0.45\" data-order=\"\{idx}\" />\n",
    )
  }
  sb.write_string("</svg>\n")
  sb.to_string()
}
