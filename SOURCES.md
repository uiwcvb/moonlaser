# Sources and Provenance (`uiwcvb/moonlaser`)

All library modules, CLI entrypoints, test suites, documentation, and CAD/SVG sample fixtures in this repository are original works written by `uiwcvb` and licensed under **Apache-2.0** (see [`LICENSE`](LICENSE) and [`NOTICE`](NOTICE)).

## Package Distribution Scope (`.moonignore`)

The published `mooncakes.io` archive (`moon package --list`) includes only the core `uiwcvb/moonlaser` library, `cmd/main`, `README.md`, `LICENSE`, `NOTICE`, and `SOURCES.md`. Development scripts, reference docs, and example inputs under `scripts/`, `tools/`, `docs/`, and `examples/` are excluded via [`.moonignore`](.moonignore).

## Example & Verification Assets Inventory

| File Path | Category | Author / Origin | License | Distributed in `moon package`? |
|---|---|---|---|---|
| `examples/arc_bracket.svg` | Original CAD/SVG test fixture | `uiwcvb` (original) | Apache-2.0 | No (excluded by `.moonignore`) |
| `examples/finger_joint_box.svg` | Original CAD/SVG test fixture | `uiwcvb` (original) | Apache-2.0 | No (excluded by `.moonignore`) |
| `examples/imperial_inch_plate.svg` | Original CAD/SVG test fixture | `uiwcvb` (original) | Apache-2.0 | No (excluded by `.moonignore`) |
| `examples/mechanical_gasket.svg` | Original CAD/SVG test fixture | `uiwcvb` (original) | Apache-2.0 | No (excluded by `.moonignore`) |
| `examples/overlapping_buildings.svg` | Original CAD/SVG test fixture | `uiwcvb` (original) | Apache-2.0 | No (excluded by `.moonignore`) |
| `examples/scaled_viewbox_part.svg` | Original CAD/SVG test fixture | `uiwcvb` (original) | Apache-2.0 | No (excluded by `.moonignore`) |
| `examples/public_consumer/*` | Standalone downstream consumer smoke test | `uiwcvb` (original) | Apache-2.0 | No (excluded by `.moonignore`) |
| `scripts/oracle_verify.py` | External oracle verification script (runtime `shapely` check) | `uiwcvb` (original) | Apache-2.0 | No (excluded by `.moonignore`) |
