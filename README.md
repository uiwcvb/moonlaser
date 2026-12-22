# moonlaser

**Pure MoonBit Laser-Cut & Pen-Plotter Vector Path Optimizer and Kerf Compensation Engine**

`moonlaser` turns raw CAD/SVG vector drawings into production-ready laser-cutting and pen-plotting toolpaths & validated GRBL G-code. The core library has **zero external dependencies and zero FFI** (pure `moonbitlang/core`), targeting `native`, `wasm`, `wasm-gc`, and `js`.

---

## Why `moonlaser`?

Raw SVG exports from CAD tools, Inkscape, or generative scripts routinely waste machine time and ruin parts when sent straight to a laser cutter or pen plotter:

1. **Double-cut shared seams burn material** — Adjacent laser-cut panels share edges, causing the laser head to cut the same seam twice.
2. **Missing kerf compensation ruins press-fits** — A laser beam vaporizes a ~0.1–0.3 mm kerf; outer contours shrink and inner holes enlarge unless compensated in opposite directions.
3. **Wrong cut order drops parts early** — Cutting an outer perimeter before its interior bolt holes causes the workpiece to fall or shift in the honeycomb bed before holes are cut.
4. **Excessive rapid travel (`G0`) & hidden lines** — Unsorted paths and overlapping layers waste 40%–60% of job time on air moves or draw occluded lines underneath foreground objects.

---

## Core Capabilities

| Module | Purpose |
| --- | --- |
| [geom.mbt](geom.mbt) | 2D geometry kernel: signed area, winding normalization, winding-number point-in-ring, segment intersection, Douglas-Peucker simplification |
| [svg.mbt](svg.mbt) | Pure MoonBit SVG parser (`<path>` `M/m/L/l/H/h/V/v/Z/z/C/c/Q/q/S/s/T/t/A/a`, `<rect>`, `<circle>`, `<ellipse>`, `<line>`, `<polyline>`, `<polygon>`, nested `<g transform>`) + cut-ready SVG & visual rapid-travel overlay SVG exporter |
| [dedup.mbt](dedup.mbt) | Collinear shared-edge deduplication via canonical line normalization + 1D interval merging + segment re-chaining |
| [offset.mbt](offset.mbt) | Automatic nesting role classification (`OuterContour` vs `InnerHole`), signed-area kerf compensation (`+kerf/2` outer, `-kerf/2` hole) with miter-limit bevel fallback, and holding tab/bridge insertion |
| [occlude.mbt](occlude.mbt) | Painter's-order hidden-line removal (segment-vs-polygon boolean subtraction) |
| [optimize.mbt](optimize.mbt) | Endpoint tolerance `line_merge`, strict **Inside-First** topological ordering + closed-loop entry vertex rotation + reversible Nearest-Neighbor + dependency-safe 2-opt refinement |
| [gcode.mbt](gcode.mbt) | Standard GRBL G-code emitter (`G21`, `G90`, `M3 S<power>`, `M5`, `G0`, `G1`) + structural safety validator |
| [cmd/main/main.mbt](cmd/main/main.mbt) | Full CLI (`optimize`, `dedup`, `kerf`, `occlude`, `gcode`, `benchmark`, and `ego-browser`-style `skill` self-bootstrap guide + single-line status footer) |

---

## Measured Benchmarks (Reproducible via `moon run cmd/main -- benchmark`)

| Fixture | Pipeline | Paths | Cut Length | Dedup Saved | Rapid Travel (`G0`) | Inside-First |
| --- | --- | --- | --- | --- | --- | --- |
| `examples/finger_joint_box.svg` | `dedup` + `kerf 0.2mm` + `sort` | `8 -> 9` | `1005.848 mm` | **13 segs (270 mm)** | `668.986 -> 381.347 mm` (**-42.996%**) | `true` |
| `examples/mechanical_gasket.svg` | `inside-first` + `kerf 0.2mm` + `sort` | `9 -> 9` | `964.951 mm` | `0` | `913.697 -> 424.33 mm` (**-53.559%**) | `true` |
| `examples/overlapping_buildings.svg` | `occlude` + `sort` | `10 -> 13` | `1473.446 mm` | `0` | `1122.636 -> 468.859 mm` (**-58.236%**) | `true` |
| `examples/arc_bracket.svg` | `A`-arcs + `kerf 0.2mm` + `inside-first` | `8 -> 8` | `1060.882 mm` | `0` | `814.854 -> 460.68 mm` (**-43.465%**) | `true` |

With holding tabs (`--kerf 0.2 --tabs 0.8 --tab-spacing 40`) on `examples/mechanical_gasket.svg`, rapid travel drops `913.697 -> 418.441 mm` (**-54.204%**) and validated GRBL G-code is emitted (`G0=23, G1=249, M3/M5=22/23`).

---

## Quick Start

### 1. Run tests & built-in benchmarks
```bash
moon check --deny-warn --target all
moon test --deny-warn --target native
moon test --deny-warn --target wasm-gc
moon test --deny-warn --target js
moon run cmd/main -- benchmark
```

### 2. Optimize an SVG into cut-ready SVG, visual debug overlay, and GRBL G-code
```bash
moon run cmd/main -- optimize examples/finger_joint_box.svg \
  --kerf 0.2 \
  --out out/box_opt.svg \
  --visual out/box_vis.svg \
  --gcode out/box.gcode

moon run cmd/main -- optimize examples/mechanical_gasket.svg \
  --kerf 0.2 --tabs 0.8 --tab-spacing 40 \
  --out out/gasket_opt.svg \
  --visual out/gasket_vis.svg \
  --gcode out/gasket.gcode

moon run cmd/main -- occlude examples/overlapping_buildings.svg \
  --out out/buildings_opt.svg \
  --visual out/buildings_vis.svg \
  --gcode out/buildings.gcode
```

### 3. Progressive-disclosure Agent CLI guide
```bash
moon run cmd/main -- skill
```

---

## License

Apache-2.0 — see [LICENSE](LICENSE).
