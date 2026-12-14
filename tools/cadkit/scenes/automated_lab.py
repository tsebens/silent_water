"""automated_lab: the Raindrop automated lab site (concept #1053, program draft 2 #927): the wedge.

A low armoured gable pod on a stepped plinth, a ribbed ridge with a beacon mast, six science module bays set into its two
45 degree faces (three per side, each holding a science module scene), a sample carousel on the east gable end and the
power cell housing on the west, each behind a `service_hatch`, the sampling intake on a mast at a corner of the plinth, two
work lights, the `network_in` cable, and the shared `dry_cube` on its plinth. The `lab_link` cable is not built: it
is a pair of glands (`Gland_lab_link` on the pod's north wall and the cube's `Gland_south`, named by the
`Cable_lab_link` node) and is laid between them when the site is placed (`src/network/site_cables.gd`, #2465); its
path here is massing for the checks. A facilities scene
(docs/asset_process.md, 10): each rigid set is its own GLB; static; anchors only, no script.

The pod and the two plinths are baked structures (tools/structure_kit: `structure.py build automated_lab_pod`,
`automated_lab_plinth` and `access_cube_plinth`): the pod, a concrete gable armoured in steel, is instanced as `Pod`,
the plinths under `Exterior`. The pod, housing and plinth solids this script makes are their massing, for the checks,
and are never exported; the build fails if a baked one's bounds leave its massing's by more than `PLINTH_FIT`.

The layout is read from `assets/models/facilities/automated_lab/program.yaml` with `cadkit.site.load` and the program wins.
Site frame: metres in the scene, ground at Y=0, the front (where the sub comes in) toward -Z. CAD in millimetres.
Anchors: `carousel_hatch`, `power_cell`, `intake_head`, `diver_lock`, `chamber`, `sub_hover` (at the sub's keel),
`beacon`, `module_1`..`module_6`; the cube's own anchors are reused inside the `DryCube` instance.
"""
import json
import math

import build123d as bd

from cadkit import site as site_mod
from cadkit.facility_checks import expect_grounded
from cadkit.library import REPO, entry, note, out_dir, res, scene_path, write_entry
from cadkit.solids import Solid, at, bbox_mm, box, expect, export_solids_glb, ngon_prism, read_glb
from cadkit.tscn import Scene, Xform

SLUG, GROUP = "automated_lab", "facilities"
USES = ["service_hatch", "dry_cube", "cable_gland", "scan_module", "sweep_module", "probe_module", "camera_module"]
PROGRAM = REPO / "assets/models/facilities/automated_lab/program.yaml"
BUDGET = 60000
PLINTH_DIR = REPO / "assets/models/facilities/automated_lab/plinth"
POD_DIR = REPO / "assets/models/facilities/automated_lab/pod"
CUBE_PLINTH_DIR = REPO / "assets/models/facilities/dry_cube/plinth"
PLINTH_FIT = 60.0                # how far (mm) a baked plinth's bounds may differ from its massing's

# the wedge: all from the program's pod element, in mm
PLINTH_STEP_H, PLINTH_INSET = 150.0, 100.0        # the plinth's lower slab, and the inset of its upper slab
RIDGE_Y, EAVE_RISE = 1550.0, 350.0                # ridge height; the eave stands this far above the pod's base
SLAT_T, SLAT_PITCH, SLAT_RISE, SLAT_HALF_Z = 70.0, 150.0, 70.0, 250.0   # ridge ribs
RIB_T, RIB_OUT = 50.0, 45.0                        # rib bands across the faces between the bays
RIB_X = (-1100.0, -750.0, -250.0, 250.0, 750.0, 1100.0)
BAY_OUT_W, BAY_OUT_H, BAY_OUT_T = 410.0, 350.0, 22.0   # a bay's surround plate (across x, down the slope), proud
BAY_IN_W, BAY_IN_H, BAY_IN_D = 300.0, 240.0, 120.0     # the pocket cut through it into the pod
MODULE_GAP = 2.0                                   # the module's plate stands this far clear of the surround
HATCH_W, HATCH_H = 1000.0, 800.0                   # the service_hatch scene's own size (its entry)
HATCH_SCALE = {"carousel_hatch": 0.5, "power_cell": 0.35}   # uniform; the gable ends are 0.8 m across
MODULES = {1: "scan_module", 2: "sweep_module", 3: "probe_module", 4: "scan_module", 5: "camera_module", 6: "sweep_module"}
CABLE_R = 75.0
MAST_SIDES = 10
S2 = math.sqrt(0.5)

CAMERAS = {"three_quarter": "three_quarter", "north_east": "north_east", "approach": "approach", "site": "site"}


def _mm(v: float) -> float:
    return v * 1000.0


def _gable(x0: float, x1: float, hz: float, y0: float, y_eave: float, y_ridge: float, grow: float = 0.0) -> bd.Part:
    """A gable prism along X from x0 to x1: base y0, eaves at y_eave, ridge at y_ridge, half width hz."""
    pts = [(y0, -hz), (y0, hz), (y_eave, hz), (y_ridge, 0.0), (y_eave, -hz)]
    wire = bd.Wire.make_polygon([bd.Vector(x0, y, z) for y, z in pts], close=True)
    return bd.extrude(bd.Face(wire), amount=x1 - x0, dir=bd.Vector(1, 0, 0))


def _slab(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, chamfer: float = 0.0) -> bd.Part:
    b = bd.Box(x1 - x0, y1 - y0, z1 - z0, align=(bd.Align.CENTER,) * 3).moved(
        bd.Location(((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2)))
    return bd.chamfer(b.edges(), chamfer) if chamfer > 0 else b


def _post(x: float, z: float, y0: float, y1: float, r: float, sides: int = MAST_SIDES) -> bd.Part:
    """An upright prism with corner radius r from y0 to y1."""
    return at(ngon_prism(sides, r, y1 - y0), x, y0, z, rx=-90)


def _tube(p0, p1, r: float = CABLE_R) -> bd.Part:
    """A cable segment between two points (mm), 8 sided."""
    d = bd.Vector(*p1) - bd.Vector(*p0)
    cyl = ngon_prism(8, r, d.length)
    return cyl.moved(bd.Location(bd.Plane(origin=bd.Vector(*p0), z_dir=d)))


def _cable(points) -> bd.Part:
    parts = [_tube(a, b) for a, b in zip(points, points[1:])]
    parts += [bd.Sphere(CABLE_R).moved(bd.Location(p)) for p in points[1:-1]]
    return parts[0].fuse(*parts[1:])


class Lab:
    """The program's numbers, in millimetres, and every part of the build."""

    def __init__(self) -> None:
        self.site = site_mod.load(PROGRAM)
        el = self.site.els
        self.el = el
        self.pod = el["pod"]
        self.hz = (self.pod.box[3] - self.pod.box[2]) / 2 * 1000.0
        self.x0, self.x1 = _mm(self.pod.box[0]), _mm(self.pod.box[1])
        self.pod_y0 = _mm(self.pod.base)
        self.ridge_y = _mm(self.pod.top)
        expect(abs(self.ridge_y - RIDGE_Y) < 0.5, f"the pod's ridge is at {self.ridge_y:.0f} mm; the script expects {RIDGE_Y:.0f}")
        raw = next(e for e in self.site.p["elements"] if e["id"] == "pod")
        self.eave_y = self.pod_y0 + _mm(raw["gable_eave"])
        expect(abs(_mm(raw["gable_eave"]) - EAVE_RISE) < 0.5, "the pod's eave is not where the script expects")
        # the face is 45 degrees: the ridge stands as high over the eave as the half width
        expect(abs((self.ridge_y - self.eave_y) - self.hz) < 1.0,
               f"the pod's faces are not 45 degrees: ridge {self.ridge_y - self.eave_y:.0f} over the eave, half width {self.hz:.0f}")
        self.pad_x, self.pad_z = 3900.0 + 2600.0, 12100.0 + 1500.0    # extent of the plinths: x -2.6..3.9, z -1.5..12.1
        self.cube_at = (0.0, _mm(el["cube_plinth"].top), _mm(sum(el["cube_chamber"].box[2:4]) / 2))

    # ---- the bays ------------------------------------------------------------------------------------------------

    def slope_y(self, z_mm: float) -> float:
        return self.ridge_y - abs(z_mm)

    def bay_frame(self, n: int) -> tuple[Xform, tuple[float, float, float], tuple[float, float, float]]:
        """(frame of module n's anchor in metres, point on the face in mm, outward normal)."""
        e = self.el[f"module_{n}"]
        x, z = _mm(e.at[0]), _mm(e.at[1])
        y = self.slope_y(z)
        south = z < 0
        normal = (0.0, S2, -S2) if south else (0.0, S2, S2)
        if south:       # yaw 180, pitched: the module's up is up the slope
            frame = ((-1, 0, 0), (0, S2, S2), (0, S2, -S2))
        else:
            frame = ((1, 0, 0), (0, S2, -S2), (0, S2, S2))
        out = (BAY_OUT_T + MODULE_GAP) / 1000.0
        origin = (x / 1000.0 + normal[0] * out, y / 1000.0 + normal[1] * out, z / 1000.0 + normal[2] * out)
        return Xform.frame(*frame, origin=origin), (x, y, z), normal

    def bays(self) -> tuple[bd.Part, bd.Part, list[bd.Part]]:
        """(surrounds, pockets, the shapes) for the six bays, in CAD."""
        plates, pockets = [], []
        for n in MODULES:
            _, (x, y, z), normal = self.bay_frame(n)
            rx = -45.0 if normal[2] > 0 else -135.0
            plates.append(at(box(BAY_OUT_W, BAY_OUT_H, BAY_OUT_T + 0.5), x, y, z, rx=rx))
            pockets.append(at(box(BAY_IN_W, BAY_IN_H, 2 * BAY_IN_D, base_z=False), x, y, z, rx=rx))
        return plates[0].fuse(*plates[1:]), pockets[0].fuse(*pockets[1:]), plates

    # ---- solids ----------------------------------------------------------------------------------------------------

    def exterior(self) -> dict[str, bd.Shape]:
        el = self.el
        pl = el["plinth"]
        p0, p1, q0, q1 = (_mm(v) for v in pl.box)
        plinth = _slab(p0, p1, 0, _mm(pl.height), q0, q1, 20.0) + _slab(p0 + PLINTH_INSET, p1 - PLINTH_INSET, PLINTH_STEP_H,
                                                                       _mm(pl.height), q0 + PLINTH_INSET, q1 - PLINTH_INSET, 15.0)
        pod = _gable(self.x0, self.x1, self.hz, self.pod_y0, self.eave_y, self.ridge_y)
        pod_solid = pod
        plates, pockets, _ = self.bays()
        pod = pod + plates
        for rx in RIB_X:       # trawl ribs: bands stepping across both faces, between the bays
            band = _gable(rx - RIB_T / 2, rx + RIB_T / 2, self.hz + RIB_OUT, self.pod_y0, self.eave_y + RIB_OUT, self.ridge_y + RIB_OUT * 1.414)
            pod = pod + band
        # the ridge: slats across the crest and a spine beam along it
        slats = []
        for k in range(-6, 7):
            sx = k * SLAT_PITCH
            ya, yb = self.ridge_y - SLAT_HALF_Z, self.ridge_y
            wire = bd.Wire.make_polygon([bd.Vector(sx - SLAT_T / 2, y, z) for y, z in
                                         [(ya, -SLAT_HALF_Z), (yb, 0.0), (ya, SLAT_HALF_Z), (ya + SLAT_RISE, SLAT_HALF_Z),
                                          (yb + SLAT_RISE, 0.0), (ya + SLAT_RISE, -SLAT_HALF_Z)]], close=True)
            slats.append(bd.extrude(bd.Face(wire), amount=SLAT_T, dir=bd.Vector(1, 0, 0)))
        ridge = slats[0].fuse(*slats[1:])
        pod = (pod - pockets) + ridge
        carousel = el["carousel"]
        cell = el["cell_housing"]
        housings = (_slab(*(_mm(v) for v in carousel.box[:2]), _mm(carousel.base), _mm(carousel.top), *(_mm(v) for v in carousel.box[2:]), 20.0)
                    + _slab(*(_mm(v) for v in cell.box[:2]), _mm(cell.base), _mm(cell.top), *(_mm(v) for v in cell.box[2:]), 20.0))
        cp = el["cube_plinth"]
        c0, c1, d0, d1 = (_mm(v) for v in cp.box)
        chamber_plinth = _slab(c0, c1, 0, _mm(cp.height), d0, d1, 20.0)
        return {"plinth": plinth, "pod": pod, "housings": housings, "chamber_plinth": chamber_plinth, "pod_solid": pod_solid}

    def masts(self) -> dict[str, bd.Shape]:
        el = self.el
        it = el["intake"]
        ix, iz = _mm(it.at[0]), _mm(it.at[1])
        # the shaft stands from the ground through the plinth; its head, above the service point, is a wider sleeve
        shaft = _post(ix, iz, 0.0, _mm(it.top), _mm(it.r))
        head = _post(ix, iz, 1500.0, _mm(it.top), _mm(it.r) * 1.6)
        intake = shaft + head
        mast = el["mast"]
        ridge_mast = _post(_mm(mast.at[0]), _mm(mast.at[1]), _mm(mast.base), _mm(mast.top), _mm(mast.r))
        bc = el["beacon"]
        beacon = _post(_mm(bc.at[0]), _mm(bc.at[1]), _mm(bc.base), _mm(bc.top), _mm(bc.r), sides=8)
        lights, lamps = [], []
        for wl in (el["work_light_w"], el["work_light_e"]):
            x, z = _mm(wl.at[0]), _mm(wl.at[1])
            top = _mm(wl.top)
            lights.append(_post(x, z, 0.0, top - 260.0, _mm(wl.r)) + at(box(150, 260, 150, chamfer_mm=6.0, base_z=False), x, top - 130.0, z))
            toward = 1.0 if x < 0 else -1.0     # the lamp faces in, toward the pod
            lamps.append(at(box(40, 160, 110), x + toward * 80.0, top - 130.0, z))
        return {"intake": intake, "ridge_mast": ridge_mast, "beacon": beacon,
                "work_lights": lights[0] + lights[1], "work_lamps": lamps[0] + lamps[1]}

    def cable_paths(self) -> dict[str, list[tuple[float, float, float]]]:
        cp = self.el["cube_plinth"]
        top = _mm(cp.top)
        r = CABLE_R
        lab_link = [(0.0, 500.0, 800.0), (0.0, 500.0, 1800.0), (0.0, r, 2300.0), (0.0, r, 7000.0),
                    (0.0, top + r + 80.0, 7300.0), (0.0, top + r + 80.0, 8650.0)]
        far = self.site.p["cables"][1]["path"]
        ni = [(-1900.0, 850.0, 10000.0), (-3000.0, 850.0, 10000.0), (-3800.0, r, 10300.0),
              (_mm(far[1][0]), r, _mm(far[1][1])), (_mm(far[2][0]), r, _mm(far[2][1]))]
        return {"lab_link": lab_link, "network_in": ni}

    def cables(self) -> dict[str, bd.Shape]:
        out = {}
        for name, pts in self.cable_paths().items():
            cb = next(c for c in self.site.p["cables"] if c["id"] == name)
            if "break_at" in cb:        # cut where the program says the line breaks
                raise NotImplementedError(f"{name} has a break_at: cut the path there")
            out[name] = _cable(pts)
        return out


def _overlap_xz(a, b) -> bool:
    return min(a[1][0], b[1][0]) > max(a[0][0], b[0][0]) and min(a[1][2], b[1][2]) > max(a[0][2], b[0][2])


def _inside(shape: bd.Shape, p) -> bool:
    return bool(shape.is_inside(bd.Vector(*p)))


def checks(lab: Lab, ext: dict, masts: dict, cables: dict) -> dict:
    """Every constraint the arc and the program set; returns the placed hatches (name -> (origin y mm, scale))."""
    el, prog = lab.el, lab.site
    # the program itself passes (acceptance 1)
    failed, _ = site_mod.check(prog)
    expect(not failed, f"program.yaml has {len(failed)} problem(s): {'; '.join(failed)}")

    cube = entry("dry_cube")
    expect(cube["footprint_mm"] == [5500.0, 3000.0], f"dry_cube footprint is {cube['footprint_mm']}; the lab places it as 4 m + 1.5 m lock x 3 m")
    cx, cy, cz = lab.cube_at
    cube_box = ((cx - 2000.0, cy, cz - 1500.0), (cx + 3500.0, cy + 3000.0, cz + 1500.0))
    # the program's chamber box is where the cube stands
    ch = el["cube_chamber"]
    expect(abs(_mm(ch.box[0]) - cube_box[0][0]) < 1 and abs(_mm(ch.box[1]) - (cx + 2000.0)) < 1 and abs(_mm(ch.base) - cy) < 1,
           "the cube instance does not stand on the program's chamber box")
    expect(abs(_mm(prog.els["cube_lock"].box[1]) - cube_box[1][0]) < 1, "the cube's lock does not end where the program's lock does")

    # the obstacles for the water and keel checks: every built solid, by name, with its bbox
    parts = {**{k: v for k, v in ext.items() if k != "pod_solid"}, **masts, **cables}
    boxes = {k: bbox_mm(v) for k, v in parts.items()}
    boxes["dry_cube"] = cube_box

    # grounded: plinth, cube plinth, intake mast, work lights
    expect_grounded(ext["plinth"], "plinth")
    expect_grounded(ext["chamber_plinth"], "cube plinth")
    expect_grounded(masts["intake"], "intake mast")
    expect_grounded(masts["work_lights"], "work lights")
    # the pod stands on the plinth; the ridge mast on the pod; the beacon on the mast
    expect(abs(bbox_mm(ext["pod_solid"])[0][1] - _mm(el["plinth"].top)) < 1, "the pod does not stand on the plinth's top")
    pod_hi = bbox_mm(ext["pod_solid"])[1]
    expect(abs(pod_hi[1] - lab.ridge_y) < 1, f"the pod's ridge is at {pod_hi[1]:.0f} mm; the program's is {lab.ridge_y:.0f}")
    m_lo, m_hi = boxes["ridge_mast"]
    expect(m_lo[1] < lab.ridge_y < m_hi[1], "the ridge mast does not rise through the ridge")
    expect(abs(boxes["beacon"][0][1] - m_hi[1]) < 1, "the beacon does not sit on the ridge mast's top")
    expect(boxes["ridge_mast"][1][1] > 2150, "the ridge mast stands under 2.15 m")

    # service points: a hatch (or, with none, the point itself) at a diver's working height, with clear water in front
    lo_h, hi_h = (_mm(v) for v in prog.c["service_height_m"])
    room = _mm(prog.c["service_room_m"])
    hatch = entry("service_hatch")
    expect(hatch["footprint_mm"] == [HATCH_W, HATCH_H], f"service_hatch is {hatch['footprint_mm']}; the script was written for {HATCH_W:g} x {HATCH_H:g}")
    placed = {}
    for sp in prog.p["service_points"]:
        name = sp["id"].removeprefix("cube_")      # the included cube's points are prefixed by the include
        y_mm, stand = _mm(sp["y"]), _mm(sp.get("stand_y", 0.0))
        if name in HATCH_SCALE:
            s = HATCH_SCALE[name]
            e = el[sp["element"]]
            y0 = y_mm - 0.5 * HATCH_H * s        # so the hatch Centre (0, 0.4 m, 0) lands on the point's y
            centre = y0 + 0.5 * HATCH_H * s
            expect(abs(centre - y_mm) < 0.01, f"{name}: hatch centre {centre:.0f} is not the point's y {y_mm:.0f}")
            expect(lo_h <= centre - stand <= hi_h, f"{name}: hatch centre is {(centre - stand) / 1000:.2f} m above where the diver hangs (band {lo_h / 1000}-{hi_h / 1000})")
            # the hatch fits its face: across, and between the housing's base and top
            across = _mm(e.box[3] - e.box[2])
            expect(HATCH_W * s <= across - 1, f"{name}: the hatch is {HATCH_W * s:.0f} mm wide on a {across:.0f} mm gable end")
            expect(y0 >= _mm(e.base) and y0 + HATCH_H * s <= _mm(e.top) + 0.01, f"{name}: the hatch ({y0:.0f}..{y0 + HATCH_H * s:.0f}) is off the {e.id} face ({_mm(e.base):.0f}..{_mm(e.top):.0f})")
            placed[name] = (y0, s)
        else:
            expect(lo_h <= y_mm - stand <= hi_h, f"{name}: service point is {(y_mm - stand) / 1000:.2f} m above where the diver hangs")
        fx, fz = site_mod.FACES[sp["faces"]]
        p = (_mm(sp["at"][0]), y_mm, _mm(sp["at"][1]))
        w = 150.0                                          # a diver's reach: this wide each side, and this tall
        a = (p[0] + fx * 5.0, p[1] - 250.0, p[2] + fz * 5.0)
        b = (p[0] + fx * room, p[1] + 250.0, p[2] + fz * room)
        probe = ((min(a[0], b[0]) - (w if fx == 0 else 0), a[1], min(a[2], b[2]) - (w if fz == 0 else 0)),
                 (max(a[0], b[0]) + (w if fx == 0 else 0), b[1], max(a[2], b[2]) + (w if fz == 0 else 0)))
        # the probe starts 5 mm off the face so the element's own face does not count
        own = {"carousel_hatch": "housings", "power_cell": "housings", "intake_head": "intake", "diver_lock": "dry_cube"}[name]
        blockers = [k for k, bb in boxes.items() if k != own
                    and all(min(bb[1][i], probe[1][i]) > max(bb[0][i], probe[0][i]) for i in range(3))]
        expect(not blockers, f"{name}: {room / 1000:g} m of clear water in front is blocked by {', '.join(blockers)}")

    # the six bays: on the sloped faces at the program's positions
    for n in MODULES:
        e = el[f"module_{n}"]
        _, (x, y, z), normal = lab.bay_frame(n)
        expect(abs(x - _mm(e.at[0])) < 1 and abs(z - _mm(e.at[1])) < 1, f"module_{n} is not at the program's position")
        yc = _mm(e.base + e.height / 2)
        expect(abs(y - yc) < 25, f"module_{n}: the face is at y={y:.0f} where the program's bay centre is {yc:.0f}")
        expect(abs(normal[1] - S2) < 1e-6 and abs(abs(normal[2]) - S2) < 1e-6, f"module_{n}: the face is not 45 degrees")
        expect(normal[2] < 0 if z < 0 else normal[2] > 0, f"module_{n} faces the wrong side")
        below = (x - normal[0] * 1.0, y - normal[1] * 1.0, z - normal[2] * 1.0)
        above = (x + normal[0] * 1.0, y + normal[1] * 1.0, z + normal[2] * 1.0)
        expect(_inside(ext["pod_solid"], below) and not _inside(ext["pod_solid"], above),
               f"module_{n}: the program's point is not on the pod's sloped face")
        # the bay is a pocket: open at the face, and its mounting plate clear of the neighbours
        deep = (x - normal[0] * 60.0, y - normal[1] * 60.0, z - normal[2] * 60.0)
        expect(not _inside(ext["pod"], deep), f"module_{n}: no pocket behind the module")
    # bays do not overlap along the slope
    for side in ((1, 2, 3), (4, 5, 6)):
        xs = sorted(_mm(el[f"module_{n}"].at[0]) for n in side)
        expect(all(b - a >= BAY_OUT_W + 20 for a, b in zip(xs, xs[1:])), "two bay surrounds overlap")

    # cables: the ends meet the pod and the dry cube
    paths = lab.cable_paths()
    pod_box = bbox_mm(ext["pod_solid"])

    def inb(p, bb, slack=0.0):
        return all(bb[0][i] - slack <= p[i] <= bb[1][i] + slack for i in range(3))
    expect(inb(paths["lab_link"][0], pod_box), "lab_link does not start in the pod")
    expect(_inside(ext["pod_solid"], paths["lab_link"][0]), "lab_link's start is not inside the pod's solid")
    expect(inb(paths["lab_link"][-1], cube_box), "lab_link does not end in the dry cube")
    expect(inb(paths["network_in"][0], cube_box), "network_in does not start at the dry cube")
    cp_top = _mm(el["cube_plinth"].top)
    expect(paths["lab_link"][-2][1] - CABLE_R >= cp_top - 1, "lab_link crosses the cube's plinth below its top")
    for name, pts in paths.items():
        cb = next(c for c in prog.p["cables"] if c["id"] == name)
        ends = (_mm(cb["path"][0][0]), _mm(cb["path"][0][1])), (_mm(cb["path"][-1][0]), _mm(cb["path"][-1][1]))
        expect(math.dist((pts[-1][0], pts[-1][2]), ends[1]) < (500 if name == "lab_link" else 1), f"{name} ends away from the program's run")
        for p in pts:
            expect(p[1] >= CABLE_R - 1, f"{name} runs below the ground")

    # keel clearance under sub_hover: nothing of the lab within 2.0 m below the keel inside the sub's footprint
    keel = _mm(prog.keel_y)
    hb = prog.hover_box()
    foot = ((_mm(hb[0]), 0.0, _mm(hb[2])), (_mm(hb[1]), keel, _mm(hb[3])))
    under = {k: bb[1][1] for k, bb in boxes.items() if _overlap_xz(bb, foot) and bb[0][1] < keel}
    dock = prog.p["sub_hover"].get("dock")
    if dock and dock.get("from") == "below":
        # the sub rests on the access cube's roof saddle (#1007; the saddle itself arrives with the access cube scene):
        # nothing of the lab but the cube may stand under the hull, and the hull comes down onto the saddle's top
        saddle = el[dock["element"]]
        expect(abs(keel - _mm(saddle.top)) < 1, f"the sub's keel ({keel:.0f} mm) is not the saddle's top ({_mm(saddle.top):.0f} mm)")
        expect(abs(cube_box[1][1] - _mm(saddle.base)) < 1, "the dry cube's roof is not where the program's saddle starts")
        other = [k for k in under if k not in ("dry_cube", "chamber_plinth", "lab_link", "network_in")]   # the cube, its plinth and the cables that feed it
        expect(not other, f"resting on the cube, the sub's hull has {', '.join(other)} under it")
        return placed
    top = max(list(under.values()) + [0.0])
    need = _mm(prog.c["hover_clear_m"])
    expect(keel - top >= need - 0.01, f"sub_hover keel at {keel:.0f} mm is only {keel - top:.0f} mm above {', '.join(under) or 'the seabed'}; it needs {need:.0f}")
    return placed


def anchors(lab: Lab) -> dict[str, tuple[float, float, float]]:
    el = lab.el
    pts = {}
    for sp in lab.site.p["service_points"]:
        pts[sp["id"].removeprefix("cube_")] = (sp["at"][0], sp["y"], sp["at"][1])
    ch = el["cube_chamber"]
    pts["chamber"] = ((ch.box[0] + ch.box[1]) / 2, ch.base + ch.height / 2, (ch.box[2] + ch.box[3]) / 2)
    hx, hz = lab.site.p["sub_hover"]["at"]
    pts["sub_hover"] = (hx, lab.site.keel_y, hz)
    bc = el["beacon"]
    pts["beacon"] = (bc.at[0], bc.base + bc.height / 2, bc.at[1])
    return pts


def cameras(lab: Lab) -> list[dict]:
    out = []
    for c in lab.site.p["cameras"]:
        out.append({"name": c["id"], "pos": c["pos"], "look_at": c["look"], "fov": 40.0, "light": "sea", "reach": 100})
    return out


def build() -> dict:
    d = out_dir(GROUP, SLUG)
    lab = Lab()
    ext, masts, cables = lab.exterior(), lab.masts(), lab.cables()
    placed = checks(lab, ext, masts, cables)

    mast_solids = [Solid(masts["intake"], "infra_metal"),
                   Solid(masts["ridge_mast"], "trim_black"), Solid(masts["beacon"], "infra_lamp_red"),
                   Solid(masts["work_lights"], "trim_black"), Solid(masts["work_lamps"], "infra_lamp_amber")]
    cable_solids = [Solid(cables["network_in"], "concrete_dark")]
    cx, cy, cz = lab.cube_at
    plinth_tris = 0
    for massing, folder, stem, off in ((ext["plinth"], PLINTH_DIR, "automated_lab_plinth", (0.0, 0.0, 0.0)),
                                       (ext["chamber_plinth"], CUBE_PLINTH_DIR, "access_cube_plinth", (cx, 0.0, cz)),
                                       (ext["pod"] + ext["housings"], POD_DIR, "automated_lab_pod", (0.0, 0.0, 0.0))):
        built = read_glb(folder / f"{stem}.glb")
        m0, m1 = bbox_mm(massing)
        for ax, name in enumerate("xyz"):
            b0, b1 = built["bounds"][0][ax] * 1000.0 + off[ax], built["bounds"][1][ax] * 1000.0 + off[ax]
            lo_ok = b0 <= m0[ax] + PLINTH_FIT if ax == 1 else abs(b0 - m0[ax]) <= PLINTH_FIT
            expect(lo_ok and abs(b1 - m1[ax]) <= PLINTH_FIT,
                   f"the baked {stem} spans {b0:.0f}..{b1:.0f} mm in {name}; its massing spans {m0[ax]:.0f}..{m1[ax]:.0f}: "
                   f"rebuild it (structure.py build {stem})")
        plinth_tris += sum(built["surfaces"].values())
    r_mast = export_solids_glb(mast_solids, d / f"{SLUG}_masts.glb", "AutomatedLabMasts")
    r_cab = export_solids_glb(cable_solids, d / f"{SLUG}_cables.glb", "AutomatedLabCables")
    own = plinth_tris + r_mast["triangles"] + r_cab["triangles"]
    gland = entry("cable_gland")["sizes"]["field"]
    used = (sum(entry(m)["triangles"] for m in MODULES.values()) + 2 * entry("service_hatch")["triangles"] + entry("dry_cube")["triangles"]
            + gland["triangles"])
    total = own + used
    expect(total <= BUDGET, f"{total} triangles ({own} own, {used} instanced); the facilities budget is {BUDGET}")

    s = Scene("AutomatedLab")
    s.node("Exterior", type_="Node3D")
    s.node("Plinth", parent="Exterior", instance="res://assets/models/facilities/automated_lab/plinth/automated_lab_plinth.tscn")
    s.node("CubePlinth", parent="Exterior", instance="res://assets/models/facilities/dry_cube/plinth/access_cube_plinth.tscn",
           props={"transform": Xform(origin=(cx / 1000, 0.0, cz / 1000))})
    s.node("Pod", instance="res://assets/models/facilities/automated_lab/pod/automated_lab_pod.tscn")
    s.node("Masts", instance=r_mast["glb"])
    s.node("Cables", instance=r_cab["glb"])
    s.node("DryCube", instance=scene_path("dry_cube"), props={"transform": Xform(origin=(cx / 1000, cy / 1000, cz / 1000))})
    # lab_link: laid at runtime between the pod's gland (north wall, between the middle bands) and the cube's south one
    s.node("Gland_lab_link", instance=gland["scene"], props={"transform": Xform(origin=(0.0, lab.pod_y0 / 1000, lab.hz / 1000))})
    s.node("Cable_lab_link", props={"metadata/from": "Gland_lab_link", "metadata/to": "DryCube/Gland_south"})
    for name, pos in anchors(lab).items():
        s.node(name, type_="Marker3D", props={"transform": Xform(origin=pos)})
    for n, slug in MODULES.items():
        frame, _, _ = lab.bay_frame(n)
        s.node(f"module_{n}", type_="Marker3D", props={"transform": frame})
        s.node("Module", parent=f"module_{n}", instance=scene_path(slug))
    hatch_scene = scene_path("service_hatch")
    for name, label, face in (("carousel_hatch", "CarouselHatch", 1), ("power_cell", "CellHatch", -1)):
        y0, k = placed[name]
        sp = next(p for p in lab.site.p["service_points"] if p["id"] == name)
        x = sp["at"][0] + face * 0.002           # the mount gap: never coplanar with the housing's face
        if face > 0:
            fr = Xform.frame((0, 0, -k), (0, k, 0), (k, 0, 0), origin=(x, y0 / 1000, sp["at"][1]))
        else:
            fr = Xform.frame((0, 0, k), (0, k, 0), (-k, 0, 0), origin=(x, y0 / 1000, sp["at"][1]))
        s.node(label, instance=hatch_scene, props={"transform": fr})
    s.write(d / f"{SLUG}.tscn")

    review = d / "review"
    review.mkdir(parents=True, exist_ok=True)
    (review / ".gdignore").touch()
    (review / "cameras.json").write_text(json.dumps(cameras(lab), indent=1) + "\n")
    note(review / ".gdignore")
    note(review / "cameras.json")
    write_entry(GROUP, SLUG, {
        "kind": "facility",
        "summary": "Automated lab site: an armoured gable wedge on a stepped plinth with a ribbed ridge and beacon mast, six science "
                   "module bays (three per 45 degree face, each holding a module scene), a carousel hatch on the east end and the "
                   "power cell hatch on the west, an intake mast, two work lights, data and power cables and the shared dry cube. "
                   "Static; anchors only. Frame: ground at Y=0, front toward -Z.",
        "tags": ["facility", "site", "automated lab", "unmanned", "science", "module", "carousel", "intake", "beacon", "dry cube"],
        "scene": res(d / f"{SLUG}.tscn"),
        "behaviour": {"script": None},
        "anchors": sorted(list(anchors(lab)) + [f"module_{n}" for n in MODULES]),
        "uses": USES,
        "footprint_mm": [round(lab.pad_x), round(lab.pad_z)],
        "mount": "site frame: ground at Y=0, front toward -Z; sub_hover is at the sub's keel",
        "triangles": total,
    })
    return {"slug": SLUG, "triangles": total}
