"""Writes scout_program_6m.yaml: the exterior from the art trace, the rest of program_old.yaml mapped onto the bigger hull."""
import re
from trace import TRACE, z as zpx, y as ypx

OLD_LEN, NEW_LEN = 8.0, 13.4
OLD_Y_TOP, OLD_Y_KEEL, NEW_H = 2.5, -2.1, 6.0
OLD_W, NEW_W = 3.0, 4.4
KZ, KY, KX = NEW_LEN / OLD_LEN, NEW_H / (OLD_Y_TOP - OLD_Y_KEEL), NEW_W / OLD_W
YOFF = (OLD_Y_TOP + OLD_Y_KEEL) / 2.0
def X(v): return round(v * KX, 2)
def Y(v): return round((v - YOFF) * KY, 2)
def Z(v): return round(v * KZ, 2)
def P(v): return [X(v[0]), Y(v[1]), Z(v[2])]

HALF_W = [1.75, 1.95, 2.05, 2.15, 2.2, 2.2, 2.15, 2.05, 1.95, 1.85, 1.75, 1.6, 1.45, 1.25]
FRAC   = [0.45, 0.44, 0.42, 0.40, 0.38, 0.37, 0.37, 0.38, 0.40, 0.42, 0.44, 0.46, 0.48, 0.50]
NOTES = {0: "dome ring", 5: "deepest", 8: "roof steps down aft of the forward hump", 13: "tail end, at the duct"}

old = open("program_old.yaml").read()
sections: dict[str, list[str]] = {}
order: list[str] = []
pre: list[str] = []
cur = None
for line in old.splitlines():
    if line and not line.startswith(" ") and not line.startswith("#") and line.rstrip().endswith(":"):
        cur = line.rstrip(":").strip(); order.append(cur); sections[cur] = [line]; sections[cur + "#pre"] = pre; pre = []
    elif cur is None or line.startswith("#") or not line.strip():
        pre.append(line)
    else:
        sections[cur].append(line)
tail_comments = pre

def nums(s): return [float(t) for t in re.findall(r"-?\d+(?:\.\d+)?", s)]
def fmt(v): return "[" + ", ".join(fmt(x) if isinstance(x, list) else (f"{x:g}" if isinstance(x, float) else str(x)) for x in v) + "]"

def remap(sec: str, line: str) -> str:
    m = re.match(r"(\s+)([\w]+):\s*(.*?)(\s*#.*)?$", line)
    if not m: return line
    ind, key, val, com = m.group(1), m.group(2), m.group(3), m.group(4) or ""
    v = nums(val) if val.startswith("[") else None
    if sec in ("hatches", "pods", "arm_mount", "lights", "seats") and v and len(v) == 3 and "axis" not in key:
        return f"{ind}{key}: {fmt(P(v))}{com}"
    if sec == "module_plate" and key == "centre": return f"{ind}{key}: {fmt(P(v))}{com}"
    if sec == "levels" and key.endswith("floor_y_m"): return f"{ind}{key}: {Y(float(val))}{com}"
    if sec == "shaft":
        f = {"x": X, "y": Y, "z": Z}[key]; return f"{ind}{key}: {fmt([f(t) for t in v])}{com}"
    if sec == "rooms":
        lvl = val[1:].split(",")[0].strip(); r = nums(val)
        return f"{ind}{key}: [{lvl}, {X(r[0])}, {X(r[1])}, {Y(r[2])}, {Y(r[3])}, {Z(r[4])}, {Z(r[5])}]{com}"
    if sec == "stations":
        room = val[1:].split(",")[0].strip(); r = nums(val)
        return f"{ind}{key}: [{room}, {X(r[0])}, {X(r[1])}, {Z(r[2])}, {Z(r[3])}]{com}"
    if sec == "plates":
        if key == "seam_dome_collar": return f"{ind}{key}: [{Z(v[0])}, {Y(v[1])}, {v[2]:g}]{com}"
        if key in ("seam_roof_edge", "seam_belly_line"): return f"{ind}{key}: [{v[0]:g}, {Z(v[1])}, {Z(v[2])}]{com}"
        if key == "seam_centreline": return f"{ind}{key}: [{Z(v[0])}, {Z(v[1])}]{com}"
        if key == "seam_side_bay": return f"{ind}{key}: [{Z(v[0])}, {Y(v[1])}, {round(v[2]*KY,2)}]{com}"
        if key == "seam_tail_break": return f"{ind}{key}: [{Z(v[0])}]{com}"
        if key == "band_z": return f"{ind}{key}: [[{Z(v[0])}, {Z(v[1])}], [{Z(v[2])}, {Z(v[3])}]]{com}"
    return line

out = ["# EXPLORATORY (2026-12-04, not committed): the scout at 6 m tall, its shape traced from",
       "# concepts/sub/scout/concept/scout_side_profile.png. Tristan: the cutaways put the sub at about three crew heights, so",
       "# 6 m keel to roof; every other dimension follows the art's proportions (scale 0.01316 m per art pixel).",
       "# The exterior sections (envelope, profile, section, dome, stern_duct) are rebuilt from the art. The rest of the file is",
       f"# the 4.6 m program mapped onto the bigger hull (x x{KX:.3f}, y x{KY:.3f} about the old centre, z x{KZ:.3f}): a placeholder",
       "# layout, not re-planned. Clearances and door sizes are unchanged.", ""]
for sec in order:
    pre_lines = sections[sec + "#pre"]
    if sec == "envelope":
        out += [l for l in pre_lines if not l.startswith("#")] 
        out += ["envelope:",
                f"  length_m: {NEW_LEN}             # dome front (z -6.7) to stern duct lip (z +6.7)",
                f"  width_m: {NEW_W}               # at the widest station, on the section's widest line",
                f"  belly_height_m: {NEW_H}         # level roof to the keel's lowest point, at the deepest station",
                "  top_y_m: 3.0", "  belly_y_m: -3.0",
                "  plan_exponent: 2.6", "  section_exponent: 2.4", "  wall_m: 0.12", "",
                "# Side profile stations, bow to stern: [z, top_y, bottom_y, half_width], traced from the art. The forward roof is a",
                "# hump that steps down aft of the side bay; the keel is deepest just forward of amidships and climbs steeply to the",
                "# high, round tail.",
                "profile:"]
        for i, (x, t, b) in enumerate(TRACE):
            note = f"     # {NOTES[i]}" if i in NOTES else ""
            out.append(f"  s{i}: [{zpx(x)}, {ypx(t)}, {ypx(b)}, {HALF_W[i]}]{note}")
        out += ["",
                "# The cross-section at each station is an egg: a superellipse (section_exponent) whose widest line sits this fraction",
                "# of the way up from the keel. Below 0.5 the belly bulges out from the roof down; the tail is round (0.5).",
                "section:"] + [f"  s{i}: {FRAC[i]}" for i in range(len(TRACE))] + [""]
        continue
    if sec == "profile":
        continue
    if sec == "dome":
        out += pre_lines + ["dome:",
                "  diameter_m: 3.3                 # the ring's clear aperture; the glass fills the bow, as in the art",
                f"  ring_centre: [0.0, {ypx(358)}, {zpx(265)}]",
                "  ring_axis: [0.0, 0.0, -1.0]",
                "  ring_width_m: 0.16",
                "  cap_depth_m: 0.86               # the glass bulges this far forward of the ring: a cap, not a hemisphere",
                "  centre_below_eye_m: 0.1",
                f"  floor_y_m: {Y(-1.5)}"]
        continue
    if sec == "stern_duct":
        out += pre_lines + ["stern_duct:",
                f"  centre: [0.0, {ypx(272)}, {zpx(1070)}]     # the duct's front face; it runs aft from here",
                "  axis: [0.0, 0.0, 1.0]",
                f"  outer_diameter_m: {round(200 * 0.013158, 2)}",
                "  inner_diameter_m: 2.3",
                f"  length_m: {round((1218 - 1070) * 0.013158, 2)}",
                f"  prop_centre: [0.0, {ypx(272)}, {zpx(1100)}]"]
        continue
    out += pre_lines + [sections[sec][0]] + [remap(sec, l) for l in sections[sec][1:]]
out += tail_comments
open("scout_program_6m.yaml", "w").write("\n".join(out) + "\n")
