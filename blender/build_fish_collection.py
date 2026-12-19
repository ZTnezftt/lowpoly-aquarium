"""Build all five editable fish together and export each at the local origin."""
import importlib
import sys
from pathlib import Path
import bpy

base = Path(__file__).resolve().parent
sys.path.insert(0, str(base))
from aquatic_mesh import LOW
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.context.preferences.filepaths.save_version = 0
for i, name in enumerate(("mandarin", "bannerfish", "puffer", "cardinal", "gramma")):
    fish = importlib.import_module(name).build()
    assert fish.name == name
    assert len(fish.v) == len(fish.uv) == len(fish.c)
    assert all(abs(k) < 1.25 for xyz in fish.v for k in xyz)
    fish.export((0, (i % 3 - 1) * 1.32 + (i // 3) * .66, .56 - (i // 3) * 1.15))
for area in bpy.context.screen.areas:
    if area.type == 'VIEW_3D':
        from mathutils import Vector
        view = area.spaces.active
        view.shading.color_type = 'VERTEX'
        view.region_3d.view_rotation = Vector((-1,0,-.05)).to_track_quat('-Z','Y')
        view.region_3d.view_distance = 3.9
if not LOW:
    bpy.ops.wm.save_as_mainfile(filepath=str(base/'modules'/'06_fish_collection.blend'), compress=True)
