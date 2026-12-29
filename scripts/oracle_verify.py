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

        print("=== Oracle Verification: DXF R12 Round-Trip, HPGL 40u/mm, Concave Trim & Lead-In ===")
        # 1. DXF R12 + HPGL round-trip on imperial_inch_plate
        dxf_out = os.path.join(tmpdir, "inch_plate.dxf")
        plt_out = os.path.join(tmpdir, "inch_plate.plt")
        dxf_gcode = os.path.join(tmpdir, "from_dxf.gcode")
        run_cli("optimize", "examples/imperial_inch_plate.svg", "--kerf", "0.2", "--dxf", dxf_out, "--hpgl", plt_out)
        run_cli("optimize", dxf_out, "--gcode", dxf_gcode)
        dxf_parsed = parse_gcode_strokes(dxf_gcode)
        assert abs(dxf_parsed["cut_width"] - 76.4) <= 0.05
        assert abs(dxf_parsed["cut_height"] - 51.0) <= 0.05
        plt_text = open(plt_out, encoding="utf-8").read()
        assert plt_text.startswith("IN;") and "SP1;" in plt_text and "PU0,0;SP0;" in plt_text
        print(f"  - dxf_roundtrip + hpgl     cut_box={dxf_parsed['cut_width']:.2f}x{dxf_parsed['cut_height']:.2f}mm OK")

        # 2. Concave narrow-slot L/U part kerf self-intersection freedom via Shapely is_simple
        slot_svg = os.path.join(tmpdir, "concave_slot.svg")
        slot_gcode = os.path.join(tmpdir, "concave_slot.gcode")
        open(slot_svg, "w", encoding="utf-8").write(
            '<svg xmlns="http://www.w3.org/2000/svg" width="60mm" height="60mm" viewBox="0 0 60 60">'
            '<polygon points="10,10 50,10 50,50 31,50 31,20 29,20 29,50 10,50"/></svg>'
        )
        run_cli("optimize", slot_svg, "--kerf", "4.0", "--gcode", slot_gcode)
        slot_parsed = parse_gcode_strokes(slot_gcode)
        assert len(slot_parsed["strokes"]) == 1
        poly_slot = Polygon(slot_parsed["strokes"][0])
        assert poly_slot.is_simple and poly_slot.is_valid, "Offset ring self-intersected!"
        print(f"  - concave_slot kerf=4.0mm  shapely.is_simple={poly_slot.is_simple} area={poly_slot.area:.2f} OK")

        # 3. Waste-side pierce lead-in geometry check via Shapely
        lead_svg = os.path.join(tmpdir, "lead_part.svg")
        lead_gcode = os.path.join(tmpdir, "lead_part.gcode")
        open(lead_svg, "w", encoding="utf-8").write(
            '<svg xmlns="http://www.w3.org/2000/svg" width="100mm" height="100mm" viewBox="0 0 100 100">'
            '<rect x="10" y="10" width="80" height="80"/><rect x="35" y="35" width="30" height="30"/></svg>'
        )
        run_cli("optimize", lead_svg, "--lead-in", "2.0", "--gcode", lead_gcode)
        lead_parsed = parse_gcode_strokes(lead_gcode)
        assert len(lead_parsed["strokes"]) == 2
        hole_poly = Polygon([(35, 35), (65, 35), (65, 65), (35, 65)])
        outer_poly = Polygon([(10, 10), (90, 10), (90, 90), (10, 90)])
        from shapely.geometry import Point as ShPoint
        hole_start = ShPoint(lead_parsed["strokes"][0][0])
        outer_start = ShPoint(lead_parsed["strokes"][1][0])
        assert hole_poly.contains(hole_start), f"Hole lead-in {hole_start} not inside waste hole!"
        assert not outer_poly.contains(outer_start), f"Outer lead-in {outer_start} inside finished outer part!"
        print(f"  - waste_side lead_in=2.0mm hole_pierce_inside=True outer_pierce_outside=True OK")

        print("=== Oracle Verification: 2D Nesting, Holding Tabs, Hatching, Thermal & JobReport ===")
        # 4. 2D BLF Nesting oracle: strict [0, W] x [0, H] bounds, zero overlap, >= spacing_mm separation
        nest_svg = os.path.join(tmpdir, "nest_parts.svg")
        nest_gcode = os.path.join(tmpdir, "nest_parts.gcode")
        nest_report = os.path.join(tmpdir, "nest_report.json")
        open(nest_svg, "w", encoding="utf-8").write(
            '<svg xmlns="http://www.w3.org/2000/svg" width="300mm" height="300mm" viewBox="0 0 300 300">'
            '<rect x="10" y="10" width="50" height="30"/>'
            '<rect x="20" y="18" width="12" height="12"/>'
            '<rect x="90" y="10" width="20" height="60"/>'
            '<rect x="140" y="10" width="35" height="25"/>'
            '<rect x="200" y="10" width="30" height="30"/>'
            '</svg>'
        )
        run_cli(
            "optimize", nest_svg, "--no-dedup", "--nest", "160x80", "--spacing", "4",
            "--no-flip-y", "--gcode", nest_gcode, "--report", nest_report,
        )
        nest_rep = json.loads(open(nest_report, encoding="utf-8").read())
        assert nest_rep["nesting_sheets"] == 1, f"Expected 1 sheet, got {nest_rep['nesting_sheets']}"
        assert nest_rep["nesting_utilization_pct"] > 20.0
        nest_parsed = parse_gcode_strokes(nest_gcode)
        raw_polys = [Polygon(st) for st in nest_parsed["strokes"] if len(st) >= 4]
        outer_parts = []
        for idx_p, pa in enumerate(raw_polys):
            inside_other = any(
                idx_p != idx_q and pb.area > pa.area + 1e-2 and pb.contains(pa.representative_point())
                for idx_q, pb in enumerate(raw_polys)
            )
            if not inside_other:
                outer_parts.append(pa)
        assert len(outer_parts) == 4, f"Expected 4 nested outer parts, got {len(outer_parts)}"
        for p_idx, pa in enumerate(outer_parts):
            minx, miny, maxx, maxy = pa.bounds
            assert minx >= -1e-4 and miny >= -1e-4 and maxx <= 160.0 + 1e-4 and maxy <= 80.0 + 1e-4, (
                f"Nested part {p_idx} out of [0,160]x[0,80]: {pa.bounds}"
            )
            for q_idx in range(p_idx + 1, len(outer_parts)):
                pb = outer_parts[q_idx]
                inter_area = pa.intersection(pb).area
                gap = pa.distance(pb)
                assert inter_area <= 1e-4, f"Nested parts {p_idx},{q_idx} overlap area={inter_area}"
                assert gap >= 4.0 - 1e-2, f"Nested parts {p_idx},{q_idx} spacing={gap:.3f} < 4.0mm"
        print(
            f"  - nesting_blf 160x80       parts={len(outer_parts)} util={nest_rep['nesting_utilization_pct']:.1f}% min_gap>=4.0mm OK"
        )

        # 5. Holding tabs oracle: verify exact tab count and gap widths along ring perimeter
        tabs_svg = os.path.join(tmpdir, "tabs_part.svg")
        tabs_gcode = os.path.join(tmpdir, "tabs_part.gcode")
        tabs_report = os.path.join(tmpdir, "tabs_report.json")
        open(tabs_svg, "w", encoding="utf-8").write(
            '<svg xmlns="http://www.w3.org/2000/svg" width="120mm" height="80mm" viewBox="0 0 120 80">'
            '<rect x="10" y="10" width="100" height="60"/></svg>'
        )
        run_cli(
            "optimize", tabs_svg, "--tabs", "4:2.5", "--no-flip-y",
            "--gcode", tabs_gcode, "--report", tabs_report,
        )
        tabs_rep = json.loads(open(tabs_report, encoding="utf-8").read())
        assert tabs_rep["tab_count"] == 4
        tabs_parsed = parse_gcode_strokes(tabs_gcode)
        t_strokes = tabs_parsed["strokes"]
        assert len(t_strokes) == 4, f"Expected 4 tabbed segments, got {len(t_strokes)}"
        for i in range(4):
            end_pt = t_strokes[i][-1]
            start_nxt = t_strokes[(i + 1) % 4][0]
            gap_w = ((end_pt[0] - start_nxt[0]) ** 2 + (end_pt[1] - start_nxt[1]) ** 2) ** 0.5
            assert abs(gap_w - 2.5) <= 0.02, f"Tab gap {i} width {gap_w:.3f} != 2.5"
        assert abs(tabs_parsed["g1_dist"] - 310.0) <= 0.05
        print(f"  - holding_tabs 4x2.5mm     segments={len(t_strokes)} cut_len={tabs_parsed['g1_dist']:.1f}mm OK")

        # 6. Scanline cross-hatch oracle: verify every infill segment lies strictly inside outer minus hole
        hatch_svg = os.path.join(tmpdir, "hatch_part.svg")
        hatch_gcode = os.path.join(tmpdir, "hatch_part.gcode")
        hatch_report = os.path.join(tmpdir, "hatch_report.json")
        open(hatch_svg, "w", encoding="utf-8").write(
            '<svg xmlns="http://www.w3.org/2000/svg" width="100mm" height="80mm" viewBox="0 0 100 80">'
            '<rect x="10" y="10" width="80" height="60"/>'
            '<rect x="35" y="30" width="30" height="20"/></svg>'
        )
        run_cli(
            "optimize", hatch_svg, "--hatch", "5.0:30", "--cross-hatch", "--no-flip-y",
            "--gcode", hatch_gcode, "--report", hatch_report,
        )
        hatch_rep = json.loads(open(hatch_report, encoding="utf-8").read())
        hatch_parsed = parse_gcode_strokes(hatch_gcode)
        hatch_segs = [st for st in hatch_parsed["strokes"] if len(st) == 2]
        assert len(hatch_segs) == hatch_rep["hatch_segments"] and len(hatch_segs) > 20
        donut = Polygon([(10, 10), (90, 10), (90, 70), (10, 70)], [[(35, 30), (65, 30), (65, 50), (35, 50)]])
        angles_seen = set()
        import math
        for st in hatch_segs:
            p0, p1 = st[0], st[1]
            for t in (0.1, 0.5, 0.9):
                probe = ShPoint(p0[0] + (p1[0] - p0[0]) * t, p0[1] + (p1[1] - p0[1]) * t)
                assert donut.contains(probe), f"Hatch probe {probe} fell outside outer-minus-hole!"
            ang = round(math.degrees(math.atan2(p1[1] - p0[1], p1[0] - p0[0])) % 180.0)
            angles_seen.add(ang)
        assert 30 in angles_seen and 120 in angles_seen, f"Missing 30/120 cross-hatch angles: {angles_seen}"
        print(
            f"  - scanline_hatch 5mm@30+120 segments={len(hatch_segs)} inside_outer_minus_hole=True OK"
        )

        # 7. Thermal ordering & JobReport JSON oracle
        therm_svg = os.path.join(tmpdir, "thermal_parts.svg")
        therm_gcode = os.path.join(tmpdir, "thermal_parts.gcode")
        therm_report = os.path.join(tmpdir, "thermal_report.json")
        open(therm_svg, "w", encoding="utf-8").write(
            '<svg xmlns="http://www.w3.org/2000/svg" width="200mm" height="100mm" viewBox="0 0 200 100">'
            '<rect x="10" y="10" width="12" height="12"/>'
            '<rect x="10" y="35" width="12" height="12"/>'
            '<rect x="10" y="60" width="12" height="12"/>'
            '<rect x="150" y="10" width="12" height="12"/>'
            '<rect x="150" y="35" width="12" height="12"/>'
            '<rect x="150" y="60" width="12" height="12"/></svg>'
        )
        run_cli(
            "optimize", therm_svg, "--no-dedup", "--thermal", "80", "--profile", "co2_60w",
            "--no-flip-y", "--gcode", therm_gcode, "--report", therm_report,
        )
        t_rep = json.loads(open(therm_report, encoding="utf-8").read())
        assert t_rep["machine_profile"] == "co2_60w"
        assert t_rep["cut_length_mm"] > 0 and t_rep["estimated_time_s"] > 0
        assert t_rep["thermal_violations"] == 0 and t_rep["thermal_min_step_mm"] >= 80.0
        t_parsed = parse_gcode_strokes(therm_gcode)
        centroids = [
            (sum(p[0] for p in st[:-1]) / (len(st) - 1), sum(p[1] for p in st[:-1]) / (len(st) - 1))
            for st in t_parsed["strokes"]
        ]
        min_jump = min(
            ((centroids[i][0] - centroids[i - 1][0]) ** 2 + (centroids[i][1] - centroids[i - 1][1]) ** 2) ** 0.5
            for i in range(1, len(centroids))
        )
        assert min_jump >= 80.0 - 1e-3, f"Thermal jump {min_jump:.2f} < 80mm"
        print(
            f"  - thermal_order profile=co2_60w min_jump={min_jump:.2f}mm est_time={t_rep['estimated_time_s']:.2f}s OK"
        )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
