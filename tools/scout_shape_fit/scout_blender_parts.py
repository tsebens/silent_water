"""Exploratory: render a parts JSON (from dump_parts.py) in Blender with its camera.
Run: blender -b -P scout_blender_parts.py -- <parts.json> <out.png>"""
import json
import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
import bpy
from mathutils import Vector

from scout_blender import new_object

args = sys.argv[sys.argv.index("--") + 1:]
data = json.loads(Path(args[0]).read_text())
c = data["camera"]
bpy.ops.wm.read_factory_settings(use_empty=True)
for name, p in data["parts"].items():
    new_object(name, [(v[2], v[0], v[1]) for v in p["verts"]], [tuple(q) for q in p["quads"]], tuple(p["colour"]), smooth=p["smooth"], rough=p["rough"])
scene = bpy.context.scene
cd = bpy.data.cameras.new("Cam")
cd.lens, cd.shift_x, cd.shift_y = c["focal_mm"], c["shift_x"], c["shift_y"]
cam = bpy.data.objects.new("Cam", cd); scene.collection.objects.link(cam)
az, el = math.radians(c["azimuth_deg"]), math.radians(c["elevation_deg"])
tgt = Vector(c["target"])
cam.location = tgt + c["distance_m"] * Vector((-math.sin(az) * math.cos(el), math.cos(az) * math.cos(el), math.sin(el)))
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
scene.render.filepath = args[1]
bpy.ops.render.render(write_still=True)
bpy.ops.wm.save_as_mainfile(filepath=args[1].replace(".png", ".blend"))
