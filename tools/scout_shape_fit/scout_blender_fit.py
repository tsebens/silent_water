"""Exploratory: render the fitted scout shell (fit.json from fit.py) in Blender with the fitted camera.
Run: blender -b -P scout_blender_fit.py -- <program.yaml> <fit.json> <out.png>"""
import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
import bpy
import json
import numpy as np
from mathutils import Vector

import shape as S
from scout_blender import new_object

COLOURS = {"hull": ((0.42, 0.44, 0.46), 0.45), "dome": ((0.45, 0.75, 0.85), 0.15), "duct": ((0.12, 0.12, 0.13), 0.4), "deck": ((0.40, 0.42, 0.44), 0.5), "rim": ((0.75, 0.42, 0.12), 0.4)}

args = sys.argv[sys.argv.index("--") + 1:]
fit = json.loads(Path(args[1]).read_text())
P = S.defaults(Path(args[0]))
P.update({k: (np.array(v) if isinstance(v, list) else v) for k, v in fit["shape"].items()})
cam_fit = fit["camera"]
bpy.ops.wm.read_factory_settings(use_empty=True)
for name, (verts, quads) in S.build(P, ns=96, na=96).items():
    col, rough = COLOURS[name]
    new_object(name.title(), [(v[2], v[0], v[1]) for v in verts], [tuple(int(i) for i in q) for q in quads], col, smooth=name != "deck", rough=rough)

scene = bpy.context.scene
cd = bpy.data.cameras.new("Cam")
cd.lens, cd.shift_x, cd.shift_y = cam_fit["focal_mm"], cam_fit["shift_x"], cam_fit["shift_y"]
cam = bpy.data.objects.new("Cam", cd)
scene.collection.objects.link(cam)
az, el = math.radians(cam_fit["azimuth_deg"]), math.radians(cam_fit["elevation_deg"])
tgt = Vector(cam_fit["target"])
cam.location = tgt + cam_fit["distance_m"] * Vector((-math.sin(az) * math.cos(el), math.cos(az) * math.cos(el), math.sin(el)))
cam.rotation_euler = (tgt - cam.location).to_track_quat("-Z", "Y").to_euler()
scene.camera = cam
sd = bpy.data.lights.new("Key", "SUN"); sd.energy = 3.0
sun = bpy.data.objects.new("Key", sd); scene.collection.objects.link(sun)
sun.rotation_euler = Vector((0.3, -0.5, -0.8)).to_track_quat("-Z", "Y").to_euler()
world = bpy.data.worlds.new("W"); world.use_nodes = True
world.node_tree.nodes["Background"].inputs[0].default_value = (0.25, 0.3, 0.35, 1.0)
scene.world = world
scene.render.engine = "CYCLES"; scene.cycles.device = "CPU"; scene.cycles.samples = 32
scene.render.film_transparent = True
scene.render.resolution_x, scene.render.resolution_y = 1376, 768
scene.render.filepath = args[2]
bpy.ops.render.render(write_still=True)
bpy.ops.wm.save_as_mainfile(filepath=args[2].replace(".png", ".blend"))
