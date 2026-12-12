"""Shaded review views of a structure GLB (#2377), in Blender.

    blender -b --factory-startup --python-exit-code 1 -P tools/structure_kit/render_views.py -- <glb> <out dir> <views.json>

views.json is a list of {"name", "eye": [x, y, z], "target": [x, y, z], "fov": degrees}, in the site frame (x east,
y up, front toward -z). Writes <out dir>/<name>.jpg. A grey ground at y = 0, a dim key light and the model's own
emissive materials: enough to judge shape and lamp placement, not the game's water. `KIT_RES=800x450` sets the size.
"""

import json
import math
import os
import sys

import bpy
from mathutils import Vector


def site(p: list[float]) -> Vector:
    """A site-frame point in Blender's frame (the glTF importer turns y-up into z-up)."""
    return Vector((p[0], -p[2], p[1]))


def main() -> None:
    glb, out, views_path = sys.argv[sys.argv.index("--") + 1 :]
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=glb)
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_EEVEE_NEXT"
    width, height = (int(n) for n in os.environ.get("KIT_RES", "1600x900").split("x"))
    scene.render.resolution_x, scene.render.resolution_y = width, height
    scene.render.image_settings.file_format = "JPEG"
    scene.render.image_settings.quality = 90
    scene.view_settings.view_transform = "Standard"

    world = bpy.data.worlds.new("w")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.012, 0.05, 0.06, 1.0)
    world.node_tree.nodes["Background"].inputs[1].default_value = 1.0
    scene.world = world

    bpy.ops.mesh.primitive_plane_add(size=400.0, location=(0.0, 0.0, 0.0))
    ground = bpy.context.object
    mat = bpy.data.materials.new("ground")
    mat.diffuse_color = (0.16, 0.17, 0.15, 1.0)
    ground.data.materials.append(mat)

    for name, energy, rot in (("key", 2.2, (50, 0, 150)), ("fill", 0.6, (60, 0, -60))):
        light = bpy.data.lights.new(name, "SUN")
        light.energy = energy
        obj = bpy.data.objects.new(name, light)
        obj.rotation_euler = [math.radians(a) for a in rot]
        scene.collection.objects.link(obj)

    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    scene.collection.objects.link(cam)
    scene.camera = cam
    with open(views_path, encoding="utf-8") as fh:
        views = json.load(fh)
    for view in views:
        eye, target = site(view["eye"]), site(view["target"])
        cam.location = eye
        cam.rotation_euler = (target - eye).to_track_quat("-Z", "Y").to_euler()
        cam.data.sensor_fit = "HORIZONTAL"
        cam.data.angle = math.radians(view.get("fov", 50.0))
        scene.render.filepath = f"{out}/{view['name']}.jpg"
        bpy.ops.render.render(write_still=True)


main()
