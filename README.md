# moonlaser

**Pure MoonBit Laser-Cut & Pen-Plotter Vector Path Optimizer, Physical Unit Scaler, and Kerf Compensation Engine**

`moonlaser` converts CAD/SVG vector drawings (with `mm`, `cm`, `in`, `pt`, `pc`, `px`, `viewBox`, and `preserveAspectRatio` scaling) into physically accurate millimeter toolpaths and validated `G21` GRBL G-code. The core library has **zero external dependencies and zero FFI** (pure `moonbitlang/core`), targeting `native`, `wasm`, `wasm-gc`, and `js`.

---

## Why `moonlaser`?

1. **Physical SVG-to-mm dimensional accuracy** — CAD/Inkscape/Illustrator exports mix `mm`, `cm`, `in`, `pt`, `px`, non-zero `viewBox` origins, and viewport scaling (`width="100mm" viewBox="0 0 200 160"`). `moonlaser` maps every root & element coordinate into true physical millimeters before kerf offsetting and `G21` G-code generation, and exports `mm`-tagged SVGs for lossless round-trips.
2. **Double-cut shared seams burn material** — Adjacent laser-cut panels share edges, causing the laser head to cut the same seam twice.
3. **Missing kerf compensation ruins press-fits** — Outer contours expand (`+kerf/2`) and inner holes contract (`-kerf/2`) in physical mm so finished parts match nominal CAD dimensions.
4. **Wrong cut order & excessive rapid travel (`G0`)** — Enforces strict **Inside-First** ordering (holes cut before enclosing outer contours) and TSP path sorting to cut air-travel moves by 26%–58%.

---

## Core Capabilities

| Module | Purpose |
| --- | --- |
| [geom.mbt](geom.mbt) | 2D geometry kernel: signed area, winding normalization, winding-number point-in-ring, segment intersection, Douglas-Peucker simplification |
| [svg.mbt](svg.mbt) | Physical-mm SVG parser (`mm`/`cm`/`in`/`pt`/`pc`/`px`, `viewBox`, `preserveAspectRatio`, `--dpi`, `--unit-mm`, `<path>` `M/m/L/l/H/h/V/v/Z/z/C/c/Q/q/S/s/T/t/A/a`, `<rect>`, `<circle>`, `<ellipse>`, `<line>`, `<polyline>`, `<polygon>`, nested `<g transform>`) + `mm`-unit SVG & visual overlay SVG exporter |
| [dxf.mbt](dxf.mbt) | AutoCAD R12/R2000 ASCII DXF parser (`$INSUNITS` `in`/`mm`/`cm`/`m`, `LINE`, `LWPOLYLINE`/`POLYLINE` with bulge `42` arcs, `CIRCLE`, `ARC`) & Y-up `mm` exporter |
| [hpgl.mbt](hpgl.mbt) | Standard `40 units/mm` HPGL (`.plt`) pen-plotter exporter (`IN;`, `SP<n>;`, `PUx,y;`, `PDx,y;`) + bounding-box & travel validator |
| [cam.mbt](cam.mbt) | Industrial CAM kernel: waste-side pierce `apply_lead_in`, multi-layer `Score`→`Cut` & Z-stepdown `to_multilayer_gcode`, and trapezoidal-acceleration `estimate_job_time` |
| [dedup.mbt](dedup.mbt) | Collinear shared-edge deduplication via canonical line normalization + 1D interval merging + segment re-chaining |
| [offset.mbt](offset.mbt) | Nesting role classification, physical-mm kerf compensation with `trim_ring_self_intersections` for concave pockets, and micro-bridge tab insertion |
| [occlude.mbt](occlude.mbt) | Painter's-order hidden-line removal (segment-vs-polygon boolean subtraction) |
| [optimize.mbt](optimize.mbt) | Endpoint tolerance `line_merge`, strict **Inside-First** topological ordering + closed-loop entry vertex rotation + reversible Nearest-Neighbor + dependency-safe 2-opt refinement |
| [gcode.mbt](gcode.mbt) | Standard GRBL `G21` mm G-code emitter (`G90`, `M3 S<power>`, `M5`, `G0`, `G1`) + structural safety & cutting bounding-box (`cut_width x cut_height` mm) validator |
| [cmd/main/main.mbt](cmd/main/main.mbt) | Full CLI (`optimize`, `dedup`, `kerf`, `occlude`, `gcode`, `benchmark`, `--json`, `--dpi`, `--unit-mm`, and `ego-browser`-style `skill` guide + single-line status footer) |

---

## Measured Benchmarks & Dimensional Checks (`moon run cmd/main -- benchmark`)

| Fixture | Physical Size / Scale | Pipeline | Cut Length | Dedup Saved | Rapid Travel (`G0`) | Inside-First |
| --- | --- | --- | --- | --- | --- | --- |
| `examples/finger_joint_box.svg` | `240 x 180 mm` (`1 mm/u`) | `dedup` + `kerf 0.2mm` + `sort` | `1005.848 mm` | **13 segs (270 mm)** | `668.986 -> 381.347 mm` (**-42.996%**) | `true` |
| `examples/mechanical_gasket.svg` | `200 x 160 mm` (`1 mm/u`) | `inside-first` + `kerf 0.2mm` + `sort` | `964.951 mm` | `0` | `913.697 -> 424.33 mm` (**-53.559%**) | `true` |
| `examples/overlapping_buildings.svg` | `220 x 160 mm` (`1 mm/u`) | `occlude` + `sort` | `1473.446 mm` | `0` | `1122.636 -> 468.859 mm` (**-58.236%**) | `true` |
| `examples/arc_bracket.svg` | `220 x 160 mm` (`1 mm/u`) | `A`-arcs + `kerf 0.2mm` + `inside-first` | `1061.386 mm` | `0` | `814.854 -> 460.312 mm` (**-43.51%**) | `true` |
| `examples/scaled_viewbox_part.svg` | `100 x 80 mm` (`viewBox 200x160`, `0.5 mm/u`) | `kerf 0.2mm` + `inside-first` | `472.114 mm` | `0` | `314.521 -> 186.397 mm` (**-40.736%**) | `true` |

End-to-end physical G-code verification (`--kerf 0.2 --gcode`):
- `examples/scaled_viewbox_part.svg` (outer `160x120 u` = `80.0x60.0 mm`): verified `G21` cut bounding box `cut_box = 80.2 x 60.2 mm`.
- `examples/imperial_inch_plate.svg` (`4in x 3in` = `101.6 x 76.2 mm`, outer `3in x 2in` = `76.2 x 50.8 mm`): verified `G21` cut bounding box `cut_box = 76.4 x 51 mm` (`-25.994%` travel).
- **Independent Python `shapely` & G-code Oracle (`python scripts/oracle_verify.py`)**: verifies all 6 `examples/*.svg` fixtures, 5-unit equivalent inputs (`mm`/`cm`/`in`/`pt`/`px @ 96 DPI`), DXF R12 & HPGL `40u/mm` round-trips, concave narrow-slot `kerf=4.0mm` self-intersection trimming (`shapely.is_simple=True`), waste-side pierce `lead-in` placement, balanced `M3`/`M5` laser states, and strict `shapely.Polygon.contains` Inside-First order across all 23 nested pairs.

---

## Verified Toolchain & Targets

```text
moon 0.1.20261207 (454d7df 2026-12-07)
moonc v1.0.0-rc2+ca74ebe6d (2026-12-04)
moonrun 0.1.20261207 (454d7df 2026-12-07)
```

All 25/25 unit tests and builds pass under `--deny-warn --target all` (`wasm`, `wasm-gc`, `js`, `native`).

---

## Quick Start

### 1. Run tests & built-in benchmarks
```bash
moon check --deny-warn --target all
moon test --deny-warn --target all
moon build --target all
moon run cmd/main -- benchmark
```

### 2. Optimize scaled or imperial SVGs into mm SVG & GRBL G-code
```bash
moon run cmd/main -- optimize examples/scaled_viewbox_part.svg \
  --kerf 0.2 \
  --out out/scaled_opt.svg \
  --visual out/scaled_vis.svg \
  --gcode out/scaled.gcode

moon run cmd/main -- optimize examples/imperial_inch_plate.svg \
  --kerf 0.2 \
  --out out/inch_opt.svg \
  --gcode out/inch.gcode

moon run cmd/main -- optimize examples/mechanical_gasket.svg \
  --kerf 0.2 --tabs 0.8 --tab-spacing 40 \
  --out out/gasket_opt.svg \
  --gcode out/gasket.gcode
```

### 3. Progressive-disclosure Agent CLI guide
```bash
moon run cmd/main -- skill
```

---

## License

Apache-2.0 — see [LICENSE](LICENSE).
