"""
Independent Python Shapely & GRBL G-code Oracle Verifier for `moonlaser`.

Verifies end-to-end physical accuracy, G21 G-code safety invariants, 5-unit equivalence
(mm / cm / in / pt / px), and strict Inside-First nesting order using Shapely.
"""

import json
import os
import re
import subprocess
import sys
import tempfile
from shapely.geometry import Polygon

ROOT_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CLI_EXE = os.path.join(ROOT_DIR, "_build", "native", "debug", "build", "cmd", "main", "main.exe")


def run_cli(*args: str) -> str:
    res = subprocess.run([CLI_EXE, *args], cwd=ROOT_DIR, capture_output=True, text=True, check=True)
    return res.stdout.strip()


def parse_gcode_strokes(gcode_path: str) -> dict:
    lines = open(gcode_path, encoding="utf-8").read().splitlines()
    has_g21 = False
    has_g90 = False
    has_m2 = False
    laser_on = False
    cur = (0.0, 0.0)
    strokes: list[list[tuple[float, float]]] = []
    cur_stroke: list[tuple[float, float]] = []
    g0_dist = 0.0
    g1_dist = 0.0

    for raw in lines:
        line = raw.split(";", 1)[0].strip()
        if not line:
            continue
        if line.startswith("G21"):
            has_g21 = True
        elif line.startswith("G90"):
            has_g90 = True
        elif line.startswith("M2"):
            assert not laser_on, "M2 emitted while laser still ON"
            has_m2 = True
        elif line.startswith("M3"):
            assert has_g21 and has_g90, "Laser M3 emitted before G21/G90"
            laser_on = True
            cur_stroke = [cur]
        elif line.startswith("M5"):
            if laser_on and len(cur_stroke) >= 2:
                strokes.append(cur_stroke)
            laser_on = False
            cur_stroke = []
        elif line.startswith("G0") or line.startswith("G1"):
            mx = re.search(r"X([+-]?\d+(?:\.\d+)?)", line)
            my = re.search(r"Y([+-]?\d+(?:\.\d+)?)", line)
            nx = float(mx.group(1)) if mx else cur[0]
            ny = float(my.group(1)) if my else cur[1]
            dist = ((nx - cur[0]) ** 2 + (ny - cur[1]) ** 2) ** 0.5
            if line.startswith("G0"):
                assert not laser_on, f"Rapid G0 while laser ON: {line}"
                g0_dist += dist
            else:
                assert laser_on, f"Cutting G1 while laser OFF: {line}"
                g1_dist += dist
                cur_stroke.append((nx, ny))
            cur = (nx, ny)

    assert has_g21 and has_g90 and has_m2, "Missing G21/G90/M2 structural markers"
    xs = [p[0] for st in strokes for p in st]
    ys = [p[1] for st in strokes for p in st]
    return {
        "strokes": strokes,
        "cut_width": max(xs) - min(xs) if xs else 0.0,
        "cut_height": max(ys) - min(ys) if ys else 0.0,
        "g0_dist": g0_dist,
        "g1_dist": g1_dist,
    }


def check_shapely_inside_first(strokes: list[list[tuple[float, float]]]) -> int:
    closed_polys: list[tuple[int, Polygon]] = []
    for idx, st in enumerate(strokes):
        if len(st) >= 4 and abs(st[0][0] - st[-1][0]) < 1e-3 and abs(st[0][1] - st[-1][1]) < 1e-3:
            poly = Polygon(st)
            if poly.is_valid and poly.area > 1e-3:
                closed_polys.append((idx, poly))
    # Any closed polygon contained strictly inside an outer closed polygon must appear earlier in G-code!
    nested_pairs = 0
    for i in range(len(closed_polys)):
        idx_a, poly_a = closed_polys[i]
        for j in range(len(closed_polys)):
            if i == j:
                continue
            idx_b, poly_b = closed_polys[j]
            if poly_b.area > poly_a.area + 1e-2 and poly_b.contains(poly_a.representative_point()):
                nested_pairs += 1
                assert idx_a < idx_b, (
                    f"Inside-First violated: inner stroke {idx_a} (area={poly_a.area:.2f}) "
                    f"cut AFTER outer stroke {idx_b} (area={poly_b.area:.2f})"
                )
    return nested_pairs


def main() -> int:
    if not os.path.exists(CLI_EXE):
        print(f"CLI binary not found: {CLI_EXE}; run `moon build --target native` first.", file=sys.stderr)
        return 1

    fixture_specs = [
        ("examples/scaled_viewbox_part.svg", 80.2, 60.2, True),
        ("examples/imperial_inch_plate.svg", 76.4, 51.0, True),
        ("examples/mechanical_gasket.svg", None, None, True),
        ("examples/arc_bracket.svg", None, None, True),
        ("examples/finger_joint_box.svg", None, None, False),
        ("examples/overlapping_buildings.svg", None, None, False),
    ]

    with tempfile.TemporaryDirectory() as tmpdir:
        print("=== Oracle Verification: 6 CAD SVG Fixtures ===")
        for rel_path, exp_w, exp_h, check_nest in fixture_specs:
            base = os.path.splitext(os.path.basename(rel_path))[0]
            out_svg = os.path.join(tmpdir, f"{base}_opt.svg")
            out_gcode = os.path.join(tmpdir, f"{base}.gcode")
            args = ["optimize", rel_path, "--kerf", "0.2", "--out", out_svg, "--gcode", out_gcode, "--json"]
            if "overlapping" in base:
                args.append("--occlude")
            raw_out = run_cli(*args)
            rep = json.loads(raw_out.splitlines()[0])
            parsed = parse_gcode_strokes(out_gcode)
            pairs = check_shapely_inside_first(parsed["strokes"]) if check_nest else 0
            if exp_w is not None:
                assert abs(parsed["cut_width"] - exp_w) <= 0.05, f"{base} width {parsed['cut_width']} != {exp_w}"
                assert abs(parsed["cut_height"] - exp_h) <= 0.05, f"{base} height {parsed['cut_height']} != {exp_h}"
            assert abs(parsed["g1_dist"] - rep["cut_length"]) <= 0.25, (
                f"{base} G1 {parsed['g1_dist']:.3f} != report cut_length {rep['cut_length']:.3f}"
            )
            print(
                f"  - {base:24s} cut_box={parsed['cut_width']:.2f}x{parsed['cut_height']:.2f}mm "
                f"G1={parsed['g1_dist']:.2f}mm nested_pairs={pairs} OK"
            )

        print("=== Oracle Verification: 5-Unit Equivalence (mm, cm, in, pt, px @ 96 DPI) ===")
        unit_svgs = {
            "mm": '<svg xmlns="http://www.w3.org/2000/svg" width="80mm" height="60mm" viewBox="0 0 80 60"><rect x="10" y="10" width="50" height="30"/><rect x="25" y="20" width="10" height="10"/></svg>',
            "cm": '<svg xmlns="http://www.w3.org/2000/svg" width="8cm" height="6cm" viewBox="0 0 8 6"><rect x="1" y="1" width="5" height="3"/><rect x="2.5" y="2" width="1" height="1"/></svg>',
            "in": '<svg xmlns="http://www.w3.org/2000/svg" width="3.149606299in" height="2.362204724in" viewBox="0 0 80 60"><rect x="10" y="10" width="50" height="30"/><rect x="25" y="20" width="10" height="10"/></svg>',
            "pt": '<svg xmlns="http://www.w3.org/2000/svg" width="226.771653543pt" height="170.078740157pt" viewBox="0 0 80 60"><rect x="10" y="10" width="50" height="30"/><rect x="25" y="20" width="10" height="10"/></svg>',
            "px": '<svg xmlns="http://www.w3.org/2000/svg" width="302.362204724px" height="226.771653543px" viewBox="0 0 80 60"><rect x="10" y="10" width="50" height="30"/><rect x="25" y="20" width="10" height="10"/></svg>',
        }
        for unit, xml in unit_svgs.items():
            in_svg = os.path.join(tmpdir, f"unit_{unit}.svg")
            out_gcode = os.path.join(tmpdir, f"unit_{unit}.gcode")
            open(in_svg, "w", encoding="utf-8").write(xml)
            run_cli("optimize", in_svg, "--kerf", "0.2", "--dpi", "96", "--gcode", out_gcode)
            parsed = parse_gcode_strokes(out_gcode)
            pairs = check_shapely_inside_first(parsed["strokes"])
            assert abs(parsed["cut_width"] - 50.2) <= 0.02, f"{unit}: {parsed['cut_width']}"
            assert abs(parsed["cut_height"] - 30.2) <= 0.02, f"{unit}: {parsed['cut_height']}"
            assert abs(parsed["g1_dist"] - 200.0) <= 0.05, f"{unit}: G1={parsed['g1_dist']}"
            assert pairs == 1
            print(
                f"  - unit={unit:3s} cut_box={parsed['cut_width']:.2f}x{parsed['cut_height']:.2f}mm "
                f"G1={parsed['g1_dist']:.2f}mm inside_first_pairs={pairs} OK"
            )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
