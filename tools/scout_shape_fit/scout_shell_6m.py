"""Exploratory: the scout's outer shell at 6 m tall, shaped from concept/scout_side_profile.png.

Not a cadkit scene (no component.yaml, no expects): one solid for judging the overall shape. It reads the `envelope`,
`profile`, `section`, `dome` and `stern_duct` sections of the scratch program (scout_program_6m.yaml) and writes an STL
plus orthographic silhouettes.

The hull is a loft through cross-sections, one per profile station. Each section is an egg: a superellipse whose widest
line sits at `widest_frac` of the way up from the keel, with separate upper and lower semi-heights. A low widest line
is what makes the belly bulge out from the roof down to the keel; the deep forward stations make it bulge from the
tail forward.

Run: uv run --project tools/cadkit python scout_shell_6m.py <program.yaml> <out_dir>
"""
from __future__ import annotations

import math
import sys
from pathlib import Path

import numpy as np
from scipy.interpolate import PchipInterpolator

from build123d import (
    Box, Cylinder, Location, Solid, Sphere, Spline, Wire, export_stl,
)

SECTION_POINTS = 48
RESAMPLED_SECTIONS = 36   # evenly spaced along the hull


def parse(path: Path) -> dict[str, dict[str, object]]:
    """The program's YAML subset: `section:` headers, then indented `key: value` lines (numbers, lists or words)."""
    out: dict[str, dict[str, object]] = {}
    cur: dict[str, object] | None = None
    for raw in path.read_text().splitlines():
        line = raw.split("#", 1)[0].rstrip()
        if not line.strip():
            continue
        if not line.startswith(" "):
            cur = out.setdefault(line.rstrip(":").strip(), {})
            continue
        k, v = line.strip().split(":", 1)
        v = v.strip()
        if v.startswith("["):
            assert cur is not None
            try:
                cur[k] = eval(v, {})  # nested lists of numbers (scratch tool)
            except NameError:
                cur[k] = v  # lists with words (rooms, stations): not needed here
        else:
            try:
                cur[k] = float(v)
            except ValueError:
                cur[k] = v
    return out


def egg_points(z: float, top: float, bottom: float, half_w: float, frac: float, n: float) -> list[tuple[float, float, float]]:
    """A closed egg section in the plane at `z`: widest at bottom + frac * (top - bottom)."""
    yw = bottom + frac * (top - bottom)
    up, down = top - yw, yw - bottom
    pts = []
    for i in range(SECTION_POINTS):
        t = 2.0 * math.pi * i / SECTION_POINTS
        c, s = math.cos(t), math.sin(t)
        x = half_w * math.copysign(abs(c) ** (2.0 / n), c)
        h = up if s >= 0.0 else down
        y = yw + h * math.copysign(abs(s) ** (2.0 / n), s)
        pts.append((x, y, z))
    return pts


def build(p: dict[str, dict[str, object]]):
    env = p["envelope"]
    n = float(env["section_exponent"])
    fracs = p["section"]
    keys = sorted(p["profile"], key=lambda k: p["profile"][k][0])
    # The traced stations are uneven and change size quickly along the tail, and lofting straight through them lets the
    # surface overshoot between them (ripples). Fit a shape-preserving (PCHIP) curve to each of roof, keel, half-width
    # and widest line along z, so nothing overshoots its neighbours, then loft through evenly spaced sections from it.
    zs = np.array([float(p["profile"][k][0]) for k in keys])
    cols = {name: np.array([float(p["profile"][k][i]) for k in keys]) for i, name in ((1, "top"), (2, "bottom"), (3, "half_w"))}
    cols["frac"] = np.array([float(fracs[k]) for k in keys])
    curves = {name: PchipInterpolator(zs, v) for name, v in cols.items()}
    sections = []
    for z in np.linspace(zs[0], zs[-1], RESAMPLED_SECTIONS):
        pts = egg_points(float(z), *(float(curves[c](z)) for c in ("top", "bottom", "half_w", "frac")), n)
        sections.append(Wire([Spline(*pts, periodic=True)]))
    hull = Solid.make_loft(sections, ruled=False)

    # Dome: a spherical cap bulging forward of the first station's ring.
    d = p["dome"]
    ring_z = float(d["ring_centre"][2])
    a = float(d["diameter_m"]) / 2.0
    h = float(d["cap_depth_m"])
    r = (a * a + h * h) / (2.0 * h)
    cz = ring_z - h + r
    cy = float(d["ring_centre"][1])
    cap = Sphere(r).moved(Location((0.0, cy, cz))) & Box(2 * r, 2 * r, h).moved(Location((0.0, cy, ring_z - h / 2.0)))

    # Stern duct: a short tube on the tail axis.
    sd = p["stern_duct"]
    c = sd["centre"]
    ro, ri, ln = float(sd["outer_diameter_m"]) / 2.0, float(sd["inner_diameter_m"]) / 2.0, float(sd["length_m"])
    duct = (Cylinder(ro, ln) - Cylinder(ri, ln)).moved(Location((c[0], c[1], c[2] + ln / 2.0)))
    return hull, cap, duct


def main() -> None:
    prog, out = Path(sys.argv[1]), Path(sys.argv[2])
    out.mkdir(parents=True, exist_ok=True)
    hull, cap, duct = build(parse(prog))
    for name, part in (("hull", hull), ("dome", cap), ("duct", duct)):
        export_stl(part, str(out / f"scout6m_{name}.stl"), tolerance=0.004, angular_tolerance=0.08)
    bb = (hull + cap + duct).bounding_box()
    print(f"bbox x {bb.min.X:.2f}..{bb.max.X:.2f}  y {bb.min.Y:.2f}..{bb.max.Y:.2f}  z {bb.min.Z:.2f}..{bb.max.Z:.2f}")
    print(f"size  w {bb.size.X:.2f}  h {bb.size.Y:.2f}  l {bb.size.Z:.2f}")


if __name__ == "__main__":
    main()
