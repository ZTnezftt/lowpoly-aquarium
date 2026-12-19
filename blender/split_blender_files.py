"""Splits Aquarium assets into lightweight category-specific .blend files so Blender opens instantly!"""
import bpy
import os
import sys

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, SCRIPT_DIR)
import build_aquarium_assets as ba

MOD_DIR = os.path.join(SCRIPT_DIR, "modules")
os.makedirs(MOD_DIR, exist_ok=True)


def reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=False)
    for col in (bpy.data.objects, bpy.data.collections, bpy.data.meshes, bpy.data.materials, bpy.data.cameras, bpy.data.lights, bpy.data.worlds):
        for item in list(col):
            try: col.remove(item)
            except Exception: pass
    scene = bpy.context.scene
    mats = {
        "fish_matte":      ba.create_mat("LP_FishBody", rough=0.45, spec=0.55, coat=0.25),
        "eye_gloss":       ba.create_mat("LP_FishEye",  rough=0.06, spec=0.85, coat=0.80),
        "neon_glow":       ba.create_mat("LP_NeonGlow", rough=0.30, spec=0.60, emit=1.8),
        "fin_translucent": ba.create_mat("LP_FinSilky", rough=0.35, spec=0.55, coat=0.20),
        "aquascape_matte": ba.create_mat("LP_Aquascape", rough=0.82, spec=0.32),
    }
    wd = bpy.data.worlds.new("Studio"); scene.world = wd
    bg = wd.node_tree.nodes.get("Background")
    if bg: bg.inputs["Color"].default_value = (0.09, 0.14, 0.20, 1.0); bg.inputs["Strength"].default_value = 0.9
    ld = bpy.data.lights.new("KeySun", 'SUN'); ld.energy = 3.0
    lo = bpy.data.objects.new("KeySun", ld); lo.rotation_euler = (0.72, 0.25, 0.55)
    scene.collection.objects.link(lo)
    return scene, mats


def main():
    # 1. Lightweight Fish Library (.blend)
    scene, mats = reset_scene()
    col = bpy.data.collections.new("01_鱼类模型库"); scene.collection.children.link(col)
    fish_defs = [
        ("小丑鱼", ba.sculpt_clownfish), ("月光斗鱼", ba.sculpt_betta), ("琉金金鱼", ba.sculpt_goldfish),
        ("霓虹灯鱼", ba.sculpt_neon_tetra), ("神仙燕鱼", ba.sculpt_angelfish), ("孔雀鱼", ba.sculpt_guppy),
        ("蓝倒吊", ba.sculpt_bluetang), ("七彩神仙", ba.sculpt_discus), ("红白锦鲤", ba.sculpt_koicarp),
        ("黄金吊", ba.sculpt_yellowtang),
    ]
    ped = ba.build_pedestal_mesh(mats, radius=0.48, height=0.14)
    for i, (cn, fn) in enumerate(fish_defs):
        px = ((i % 5) - 2.0) * 1.45; py = -(i // 5) * 1.65
        po = bpy.data.objects.new(f"展台_{cn}", ped); po.location = (px, py, 0.0); col.objects.link(po)
        mo = bpy.data.objects.new(cn, fn(mats)); mo.location = (px, py, 0.52); mo.rotation_euler = (0, 0, -1.36); mo.scale = (0.75, 0.75, 0.75); col.objects.link(mo)
    out1 = os.path.join(MOD_DIR, "01_fish_assets.blend")
    bpy.ops.wm.save_as_mainfile(filepath=out1)
    print("SAVED ->", out1)

    # 2. Lightweight Plants & Corals Library (.blend)
    scene, mats = reset_scene()
    col = bpy.data.collections.new("02_水草与珊瑚库"); scene.collection.children.link(col)
    wood_m, plants_m, corals_m = ba.build_driftwood_and_plants(mats)
    for nm, md, px in [("全套水草", plants_m, -1.8), ("鹿角珊瑚", corals_m, 1.8)]:
        o = bpy.data.objects.new(nm, md); o.location = (px, 0.0, 0.0); col.objects.link(o)
    out2 = os.path.join(MOD_DIR, "02_plants_corals.blend")
    bpy.ops.wm.save_as_mainfile(filepath=out2)
    print("SAVED ->", out2)

    # 3. Lightweight Hardscape & Tank Hardware Library (.blend)
    scene, mats = reset_scene()
    col = bpy.data.collections.new("03_造景硬景与鱼缸硬件"); scene.collection.children.link(col)
    cab_m = ba.build_tank_cabinet(mats); lamp_m = ba.build_tank_lamp(mats)
    glass_m = ba.build_tank_glass_body(mats); sand_m = ba.build_sand_bed(mats)
    fbody_m, fpipes_m = ba.build_aquarium_filter(mats)
    rock_m = ba.build_chiseled_seiryu_rock("青龙石", mats, seed=11)
    wood_m, _, _ = ba.build_driftwood_and_plants(mats)
    for i, (nm, md, px, sc) in enumerate([
        ("胡桃木底座", cab_m, -4.2, 0.45), ("超白缸体", glass_m, -2.2, 0.45), ("悬挂灯具", lamp_m, -0.2, 0.45),
        ("外挂过滤器", fbody_m, 1.6, 0.72), ("玻璃百合管", fpipes_m, 3.0, 0.78),
        ("圆润青龙石", rock_m, -1.6, 0.9), ("盆景沉木", wood_m, 0.8, 0.65), ("底砂床", sand_m, 3.2, 0.45),
    ]):
        o = bpy.data.objects.new(nm, md); o.location = (px, 0.0 if i < 5 else -2.2, 0.0); o.scale = (sc, sc, sc); col.objects.link(o)
    out3 = os.path.join(MOD_DIR, "03_hardscape_hardware.blend")
    bpy.ops.wm.save_as_mainfile(filepath=out3)
    print("SAVED ->", out3)

    print("ALL_LIGHTWEIGHT_BLEND_MODULES_SAVED ->", MOD_DIR)


if __name__ == "__main__":
    main()
