# moonlaser

[![mooncakes.io](https://img.shields.io/badge/mooncakes.io-uiwcvb%2Fmoonlaser-blue)](https://mooncakes.io/docs/uiwcvb/moonlaser)

**Pure MoonBit Industrial Laser-Cut & Pen-Plotter CAM Suite**

Package registry: [`https://mooncakes.io/docs/uiwcvb/moonlaser`](https://mooncakes.io/docs/uiwcvb/moonlaser) · Install via `moon add uiwcvb/moonlaser`

`moonlaser` converts CAD/SVG/DXF vector drawings (supporting `mm`, `cm`, `in`, `pt`, `pc`, `px`, `viewBox`, `preserveAspectRatio`, and AutoCAD `$INSUNITS`) into physically accurate millimeter toolpaths, 2D auto-nested sheets, micro-bridged parts, scanline cross-hatch infills, thermally dispersed cut schedules, validated `G21` GRBL G-code, and `40 u/mm` HPGL plotter output. The core library has **zero external dependencies and zero FFI** (pure `moonbitlang/core`), targeting `native`, `wasm`, `wasm-gc`, and `js`.

---

## Industrial CAM Pipeline Architecture

```mermaid
flowchart LR
  In["SVG / DXF Input"] --> Clean["Dedup + Occlude + Line Merge"]
  Clean --> Kerf["Physical-mm Kerf Offset"]
  Kerf --> Nest["2D BLF Auto-Nesting (0/90/180/270)"]
  Nest --> Hatch["Even-Odd Scanline & Cross-Hatch"]
  Hatch --> Tabs["Holding Tabs / Micro-Bridges"]
  Tabs --> Order["Thermal Cooling or Inside-First TSP"]
  Order --> Lead["Waste-Side Pierce Lead-In"]
  Lead --> Out["GRBL G21 G-Code / HPGL / DXF / SVG / JobReport JSON"]
```

---

## Core Capabilities

| Module | Purpose |
| --- | --- |
| [geom.mbt](geom.mbt) | 2D geometry kernel: signed area, winding normalization, winding-number point-in-ring, segment intersection, Douglas-Peucker simplification |
| [svg.mbt](svg.mbt) | Physical-mm SVG parser (`mm`/`cm`/`in`/`pt`/`pc`/`px`, `viewBox`, `preserveAspectRatio`, `--dpi`, `--unit-mm`, full `<path>` incl. `A/a` elliptical arcs, nested `<g transform>`) + `mm`-unit SVG & visual overlay SVG exporter |
| [dxf.mbt](dxf.mbt) | AutoCAD R12/R2000 ASCII DXF parser (`$INSUNITS` `in`/`mm`/`cm`/`m`, `LINE`, `LWPOLYLINE`/`POLYLINE` with bulge `42` arcs, `CIRCLE`, `ARC`) & Y-up `mm` exporter |
| [hpgl.mbt](hpgl.mbt) | Standard `40 units/mm` HPGL (`.plt`) pen-plotter exporter (`IN;`, `SP<n>;`, `PUx,y;`, `PDx,y;`) + bounding-box & travel validator |
| [dedup.mbt](dedup.mbt) | Collinear shared-edge deduplication via canonical line normalization + 1D interval merging + segment re-chaining |
| [offset.mbt](offset.mbt) | Nesting role classification and physical-mm kerf compensation with `trim_ring_self_intersections` for concave pockets |
| [occlude.mbt](occlude.mbt) | Painter's-order hidden-line removal (segment-vs-polygon boolean subtraction) |
| [optimize.mbt](optimize.mbt) | Endpoint tolerance `line_merge`, strict **Inside-First** topological ordering + closed-loop entry vertex rotation + dependency-safe 2-opt refinement |
| [nesting.mbt](nesting.mbt) | Multi-sheet 2D Bottom-Left-Fill (BLF) auto-nesting (`0/90/180/270` rotations, `spacing_mm` clearance, polygon-level interlocking overlap checks, `utilization_pct`) |
| [tabs.mbt](tabs.mbt) | Perimeter micro-bridge holding tab splitter (`tab_count` or `tab_spacing_mm`, exact `tab_width_mm` gaps preserving ring winding and seam continuity) |
| [thermal.mbt](thermal.mbt) | Thermal-aware cut sequence optimizer (`order_cuts_thermal`) enforcing `min_cooling_dist_mm` centroid jumps while respecting Inside-First constraints |
| [hatch.mbt](hatch.mbt) | Arbitrary-angle polygon scanline hatching (`hatch_polygon_with_holes`) with hole subtraction (even-odd parity), `--cross-hatch` orthogonal pass, and zig-zag traversal |
| [cam.mbt](cam.mbt) | Industrial CAM primitives: waste-side pierce `apply_lead_in`, multi-layer `Score`→`Cut` & Z-stepdown `to_multilayer_gcode`, and trapezoidal-acceleration `estimate_job_time` |
| [profiles.mbt](profiles.mbt) | Built-in machine presets (`diode_10w`, `co2_60w`, `axidraw_v3`, `fiber_20w`) and deterministic `JobReport` JSON builder (`build_job_report_json`) |
| [gcode.mbt](gcode.mbt) | Standard GRBL `G21` mm G-code emitter (`G90`, `M3 S<power>`, `M5`, `G0`, `G1`) + structural safety & cutting bounding-box (`cut_width x cut_height` mm) validator |
| [moonlaser.mbt](moonlaser.mbt) | Unified `run_cam_pipeline` facade, reporting helpers, built-in benchmarks, and `agent_skill_guide` |
| [cmd/main/main.mbt](cmd/main/main.mbt) | Full CLI (`optimize`, `dedup`, `kerf`, `occlude`, `gcode`, `profiles`, `benchmark`, `skill`) |

---

## Built-In Machine Profiles (`moon run cmd/main -- profiles`)

| Profile | Machine Kind | Feed Rate | Travel Rate | Power (`S`) | Default Kerf | Passes / Stepdown |
| --- | --- | --- | --- | --- | --- | --- |
| `diode_10w` | `laser_diode` | `420 mm/min` | `3000 mm/min` | `850` | `0.15 mm` | `1` / `0 mm` |
| `co2_60w` | `laser_co2` | `1200 mm/min` | `4500 mm/min` | `780` | `0.20 mm` | `1` / `0 mm` |
| `axidraw_v3` | `pen_plotter` | `2400 mm/min` | `4800 mm/min` | `0` | `0.0 mm` | `1` / `0 mm` |
| `fiber_20w` | `laser_fiber` | `1800 mm/min` | `6000 mm/min` | `950` | `0.05 mm` | `3` / `0.15 mm` |

---

## Measured Benchmarks & Shapely Oracle Matrix

### Built-in Benchmarks (`moon run cmd/main -- benchmark`)

| Fixture | Physical Size / Scale | Pipeline | Cut Length | Dedup Saved | Rapid Travel (`G0`) | Inside-First |
| --- | --- | --- | --- | --- | --- | --- |
| `examples/finger_joint_box.svg` | `240 x 180 mm` (`1 mm/u`) | `dedup` + `kerf 0.2mm` + `sort` | `1005.848 mm` | **13 segs (270 mm)** | `668.986 -> 381.347 mm` (**-42.996%**) | `true` |
| `examples/mechanical_gasket.svg` | `200 x 160 mm` (`1 mm/u`) | `inside-first` + `kerf 0.2mm` + `sort` | `964.951 mm` | `0` | `913.697 -> 424.33 mm` (**-53.559%**) | `true` |
| `examples/overlapping_buildings.svg` | `220 x 160 mm` (`1 mm/u`) | `occlude` + `sort` | `1473.446 mm` | `0` | `1122.636 -> 468.859 mm` (**-58.236%**) | `true` |
| `examples/arc_bracket.svg` | `220 x 160 mm` (`1 mm/u`) | `A`-arcs + `kerf 0.2mm` + `inside-first` | `1061.386 mm` | `0` | `814.854 -> 460.312 mm` (**-43.51%**) | `true` |
| `examples/scaled_viewbox_part.svg` | `100 x 80 mm` (`viewBox 200x160`, `0.5 mm/u`) | `kerf 0.2mm` + `inside-first` | `472.114 mm` | `0` | `314.521 -> 186.397 mm` (**-40.736%**) | `true` |

### Independent Python `shapely` & G-Code Oracle (`python scripts/oracle_verify.py`)

| Oracle Check | Verified Invariant |
| --- | --- |
| 6 `examples/*.svg` CAD fixtures | G21/G90/M3/M5/M2 safety, exact physical `cut_box`, `G1` cut-length parity, and strict `shapely.Polygon.contains` Inside-First order |
| 5-unit physical equivalence | `mm`, `cm`, `in`, `pt`, `px @ 96 DPI` produce identical `50.20 x 30.20 mm` cut boxes and `200.00 mm` `G1` length |
| DXF R12 & HPGL `40 u/mm` round-trip | Imperial SVG → R12 DXF → G-code preserves `76.40 x 51.00 mm`; HPGL emits valid `IN;`, `SP1;`, `PU0,0;SP0;` |
| Concave kerf trim & waste-side lead-in | `kerf=4.0mm` on narrow concave slot passes `shapely.is_simple`; lead-in pierces inside waste holes and outside outer contours |
| 2D BLF Auto-Nesting (`--nest 160x80 --spacing 4`) | All placed parts strictly inside `[0, 160] x [0, 80]`, zero pairwise overlap area, `>= 4.0mm` clearance |
| Holding Tabs (`--tabs 4:2.5`) | Exact 4 open segments, `2.50mm` gap width per bridge, `310.0mm` total `G1` length |
| Scanline Cross-Hatch (`--hatch 5.0:30 --cross-hatch`) | All 52 infill segment samples strictly inside `outer - hole`, orthogonal `30°` & `120°` passes |
| Thermal Ordering & `JobReport` JSON (`--thermal 80 --profile co2_60w`) | `0` cooling violations, `140.00mm` min centroid jump, valid JSON report with timing & profile metadata |

---

## Verified Toolchain & Targets

```text
moon 0.1.20261218 (6ec65ea 2026-12-18)
moonc v1.0.0-rc3+59b6157b9 (2026-12-22)
moonrun 0.1.20261218 (6ec65ea 2026-12-18)
```

All 40/40 unit tests and builds pass under `--deny-warn --target all` (`wasm`, `wasm-gc`, `js`, `native`), and `--release` tests and builds pass across `js`, `wasm-gc`, and `native`.

---

## Quick Start

### 1. Run tests, release checks, consumer smoke & benchmarks
```bash
python tools/check-moonc-version.py
moon fmt --check
moon check --deny-warn --target all
moon test --deny-warn --target all
moon test --target js --release --deny-warn
moon test --target wasm-gc --release --deny-warn
moon test --target native --release --deny-warn
moon build --target all
moon run cmd/main -- benchmark
moon run cmd/main -- profiles
(cd examples/public_consumer && moon run .)
```

### 2. Full industrial CAM workflow examples
```bash
# Auto-nest parts onto a 300x200mm acrylic sheet with 4mm spacing, CO2 60W preset, tabs, thermal dispersion & JSON report
moon run cmd/main -- optimize examples/mechanical_gasket.svg \
  --profile co2_60w \
  --nest 300x200 --spacing 4 \
  --tabs 4:1.5 \
  --thermal 60 \
  --out out/nested.svg \
  --gcode out/nested.gcode \
  --report out/job_report.json

# Generate 45-degree cross-hatch pen-plotter infill for AxiDraw V3 in HPGL
moon run cmd/main -- optimize examples/scaled_viewbox_part.svg \
  --profile axidraw_v3 \
  --hatch 2.5:45 --cross-hatch \
  --hpgl out/plot.plt \
  --report out/plot_report.json

# Run progressive-disclosure CLI usage guide
moon run cmd/main -- skill
```

---

## License & Attribution

Apache-2.0 — see [LICENSE](LICENSE), [NOTICE](NOTICE), and [SOURCES.md](SOURCES.md).
