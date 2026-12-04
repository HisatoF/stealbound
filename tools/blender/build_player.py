# STEALBOUND player model builder.
#
#   blender --background --python tools/blender/build_player.py
#
# The hero of the key visual -- a hooded, cloaked figure whose only
# strong colour is the cyan glow at the visor, chest and sword
# guard -- modelled in Blender and exported to models/player.glb.
# Replaces the primitive body player.gd used through v7.
#
# Contract with scripts/player.gd (same convention as the enemies):
# - Parts are empties named LegL / LegR / Torso / Head / ArmR / ArmL
#   whose origins are the rig pivots the motion code poses; geometry
#   is authored in world space relative to those pivots (Blender
#   Z-up, facing +Y -> Godot Y-up, facing -Z).
# - Pivots (Blender x, depth, height): LegL (-0.17, 0, 0.94),
#   LegR (0.17, 0, 0.94), Torso (0, 0, 0.98), Head (0, 0, 2.02),
#   ArmL (-0.47, 0, 1.82), ArmR (0.47, 0, 1.82).
# - "Cape" is an empty nested inside Torso at (0, -0.31, 1.20):
#   player.gd keeps its imported local transform and animates its
#   rotation.x for the flutter.
# - "SwordBase" / "SwordTip" empties nested inside ArmR mark the
#   blade ends for the sword-trail VFX.
# - Materials are named Stone / StoneDark / Metal / Cloth / Leather
#   / Glow / Core; player.gd maps them onto the baked PBR sets.

import math
import os
import sys

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import bpy
from build_enemies import (box, cone, cyl, torus, rock, sphere, mat,
                           make_part, set_origin, apply_cube_uv, tri_count)

OUT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)),
                                    "..", "..", "models", "player.glb"))


def build_player():
    import build_enemies as be
    be.reset_scene(31337)
    stone, dark, metal = mat("Stone"), mat("StoneDark"), mat("Metal")
    cloth_m, leather_m = mat("Cloth"), mat("Leather")
    glow_m, core_m = mat("Glow"), mat("Core")

    # ------------------------------------------------ legs (pivot y 0.94)
    def leg(side):
        x = 0.17 * side
        parts = []
        parts.append(box("Thigh", (x, 0, 0.62), (0.24, 0.26, 0.52), cloth_m, bevel=0.03))
        parts.append(box("Knee", (x, 0.13, 0.44), (0.26, 0.10, 0.20), metal, bevel=0.02))
        parts.append(box("Greave", (x, 0.01, 0.24), (0.25, 0.27, 0.42), metal, bevel=0.025))
        parts.append(box("GreaveTrim", (x, 0.145, 0.30), (0.20, 0.03, 0.30), dark, bevel=0.008))
        parts.append(box("Boot", (x, 0.05, 0.05), (0.24, 0.36, 0.11), leather_m, bevel=0.02))
        parts.append(torus("BootStrap", (x, 0, 0.13), 0.135, 0.018, leather_m, seg=14, seg2=5))
        return parts

    make_part("LegL", (-0.17, 0, 0.94), leg(-1.0))
    make_part("LegR", (0.17, 0, 0.94), leg(1.0))

    # ------------------------------------------------ torso (pivot y 0.98)
    torso = []
    torso.append(box("UnderCloth", (0, 0, 1.30), (0.62, 0.50, 0.68), cloth_m, bevel=0.05))
    torso.append(box("ChestPlate", (0, 0.24, 1.44), (0.66, 0.14, 0.52), metal,
                     rot=(math.radians(-6), 0, 0), bevel=0.035))
    torso.append(box("ChestPlateLow", (0, 0.22, 1.22), (0.60, 0.12, 0.30), metal,
                     rot=(math.radians(-4), 0, 0), bevel=0.03))
    torso.append(box("BackPlate", (0, -0.24, 1.42), (0.62, 0.12, 0.55), dark,
                     rot=(math.radians(5), 0, 0), bevel=0.03))
    # The hero's cyan chest slit, set into the plate.
    torso.append(box("ChestGlow", (0, 0.315, 1.50), (0.30, 0.03, 0.06), glow_m, bevel=0.005))
    torso.append(box("ChestGlowV", (0, 0.315, 1.40), (0.06, 0.03, 0.16), glow_m, bevel=0.005))
    # Faulds: two hanging plate rows over a leather belt.
    torso.append(torus("Belt", (0, 0, 1.06), 0.335, 0.045, leather_m, seg=20, seg2=6))
    for i, z in enumerate((0.98, 0.88)):
        torso.append(box("FauldF%d" % i, (0, 0.26 - i * 0.02, z), (0.56 - i * 0.05, 0.10, 0.16),
                         metal, rot=(math.radians(16 + i * 8), 0, 0), bevel=0.02))
        for side in (1.0, -1.0):
            torso.append(box("FauldS%d" % i, (0.28 * side, 0.10, z), (0.12, 0.42, 0.15),
                             metal, rot=(math.radians(8), 0, -0.25 * side), bevel=0.02))
    # Belt pouches and a hanging cloth panel at the front.
    torso.append(box("PouchA", (0.24, 0.26, 1.02), (0.16, 0.10, 0.20), leather_m, bevel=0.02))
    torso.append(box("PouchB", (-0.25, 0.24, 1.04), (0.13, 0.09, 0.16), leather_m, bevel=0.02))
    torso.append(box("LoinPanel", (0, 0.30, 0.86), (0.30, 0.05, 0.34), cloth_m,
                     rot=(math.radians(10), 0, 0), bevel=0.01))
    # Diagonal leather strap + cape clasps with a cyan gem.
    torso.append(box("Strap", (0, 0.27, 1.46), (0.78, 0.04, 0.11), leather_m,
                     rot=(0, 0, 0.55), bevel=0.008))
    for side in (1.0, -1.0):
        torso.append(cyl("Clasp", (0.20 * side, 0.30, 1.66), 0.055, 0.055, 0.04, metal,
                         verts=12, rot=(math.radians(90), 0, 0)))
    torso.append(sphere("ClaspGem", (0, 0.315, 1.60), 0.045, core_m, detail=1))
    torso.append(cyl("Neck", (0, 0, 1.94), 0.13, 0.15, 0.16, dark, verts=10))
    torso_empty = make_part("Torso", (0, 0, 0.98), torso)

    # ------------------------------------------------ cape (nested in Torso)
    cape = []
    cape.append(box("CapeMain", (0, -0.44, 1.28), (0.72, 0.06, 1.05), cloth_m,
                    rot=(math.radians(-16), 0, 0), bevel=0.015))
    for side in (1.0, -1.0):
        cape.append(box("CapeSide", (0.30 * side, -0.38, 1.26), (0.30, 0.05, 0.95), cloth_m,
                        rot=(math.radians(-13), 0, -0.10 * side), bevel=0.012))
    for i, x in enumerate((-0.24, 0.0, 0.24)):  # torn hem points
        cape.append(cone("CapeHem%d" % i, (x, -0.56, 0.78), 0.10, 0.0, 0.22, cloth_m,
                         verts=7, rot=(math.radians(180 - 12), 0, 0)))
    cape.append(box("CapeFold", (0, -0.36, 1.62), (0.66, 0.05, 0.24), cloth_m,
                    rot=(math.radians(-26), 0, 0), bevel=0.01))
    cape_empty = bpy.data.objects.new("Cape", None)
    cape_empty.location = (0, -0.31, 1.20)
    bpy.context.collection.objects.link(cape_empty)
    bpy.context.view_layer.update()
    inv = cape_empty.matrix_world.inverted()
    for obj in cape:
        obj.parent = cape_empty
        obj.matrix_parent_inverse = inv
    cape_empty.parent = torso_empty
    cape_empty.matrix_parent_inverse = torso_empty.matrix_world.inverted()

    # ------------------------------------------------ head (pivot y 2.02)
    head = []
    head.append(sphere("FaceShadow", (0, 0.01, 2.16), 0.155, dark, detail=2))
    # The hood: a cloth shell, a swept-back point, a stiff brim.
    hood = sphere("Hood", (0, -0.03, 2.22), 0.21, cloth_m, detail=3)
    hood.scale = (1.05, 1.1, 1.18)
    bpy.ops.object.select_all(action="DESELECT")
    hood.select_set(True)
    bpy.context.view_layer.objects.active = hood
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    head.append(hood)
    head.append(cone("HoodPoint", (0, -0.20, 2.38), 0.13, 0.0, 0.42, cloth_m, verts=10,
                     rot=(math.radians(-58), 0, 0)))
    head.append(box("HoodBrim", (0, 0.15, 2.33), (0.40, 0.16, 0.09), cloth_m,
                    rot=(math.radians(18), 0, 0), bevel=0.015))
    head.append(box("Visor", (0, 0.155, 2.20), (0.24, 0.03, 0.045), glow_m, bevel=0.004))
    head.append(box("HoodTrim", (0, -0.02, 2.06), (0.34, 0.30, 0.07), leather_m,
                    rot=(math.radians(8), 0, 0), bevel=0.01))
    make_part("Head", (0, 0, 2.02), head)

    # ------------------------------------------------ arms (pivot y 1.82)
    def arm_r():
        x = 0.47
        parts = []
        parts.append(box("PauldronA", (x, 0, 1.86), (0.34, 0.32, 0.20), metal,
                         rot=(0, 0, -0.15), bevel=0.03))
        parts.append(box("PauldronB", (x + 0.03, 0, 1.76), (0.30, 0.28, 0.14), dark,
                         rot=(0, 0, -0.22), bevel=0.025))
        parts.append(box("UpperArm", (x, 0, 1.56), (0.20, 0.21, 0.42), cloth_m, bevel=0.03))
        parts.append(box("Forearm", (x, 0, 1.32), (0.21, 0.22, 0.34), metal, bevel=0.025))
        parts.append(box("Gauntlet", (x, 0, 1.16), (0.20, 0.21, 0.18), dark, bevel=0.02))
        # --- The sword, gripped at (x, 0, 1.20), blade forward (+Y).
        parts.append(cyl("Grip", (x, 0.0, 1.20), 0.032, 0.032, 0.20, leather_m, verts=8,
                         rot=(math.radians(90), 0, 0)))
        parts.append(box("Guard", (x, 0.10, 1.20), (0.24, 0.05, 0.06), metal, bevel=0.01))
        parts.append(sphere("GuardGem", (x, 0.10, 1.20), 0.038, core_m, detail=1))
        blade = box("Blade", (x, 0.58, 1.20), (0.085, 0.95, 0.022), metal, bevel=0.006)
        parts.append(blade)
        parts.append(box("BladeInlay", (x, 0.56, 1.215), (0.025, 0.80, 0.008), glow_m, bevel=0.002))
        parts.append(cone("BladeTip", (x, 1.13, 1.20), 0.042, 0.0, 0.16, metal, verts=4,
                          rot=(math.radians(90), 0, math.radians(45)), scale=(1.0, 0.26, 1.0)))
        parts.append(sphere("Pommel", (x, -0.13, 1.20), 0.045, metal, detail=1))
        # Trail markers (empties nested in this part).
        for name, y in (("SwordBase", 0.14), ("SwordTip", 1.20)):
            e = bpy.data.objects.new(name, None)
            e.location = (x, y, 1.20)
            bpy.context.collection.objects.link(e)
            parts.append(e)
        return parts

    def arm_l():
        x = -0.47
        parts = []
        parts.append(box("PauldronA", (x, 0, 1.86), (0.30, 0.28, 0.18), metal,
                         rot=(0, 0, 0.15), bevel=0.03))
        parts.append(box("UpperArm", (x, 0, 1.56), (0.20, 0.21, 0.42), cloth_m, bevel=0.03))
        parts.append(box("Bracer", (x, 0, 1.34), (0.23, 0.24, 0.32), leather_m, bevel=0.025))
        for i, z in enumerate((1.44, 1.34, 1.24)):
            parts.append(torus("BracerWrap%d" % i, (x, 0, z), 0.125, 0.014, leather_m,
                               seg=12, seg2=5))
        parts.append(box("Gauntlet", (x, 0, 1.16), (0.19, 0.20, 0.17), dark, bevel=0.02))
        return parts

    armr_empty = make_part("ArmR", (0.47, 0, 1.82), arm_r())
    make_part("ArmL", (-0.47, 0, 1.82), arm_l())

    apply_cube_uv(1.2)
    bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB",
                              export_apply=True, export_yup=True)
    print("EXPORTED %s  tris=%d" % (OUT, tri_count()))


if __name__ == "__main__":
    build_player()
