# STEALBOUND enemy model builder.
#
# Builds every enemy model headlessly and exports one .glb per enemy
# into assets-adjacent models/ folder:
#   blender --background --python tools/blender/build_enemies.py
#
# Contract with the Godot side (scripts/boss.gd, scripts/mob.gd):
# - Each .glb root holds part nodes named Body / Head / ArmR / ArmL /
#   Base. A part node's origin is the rig pivot the game animates, and
#   its geometry is authored relative to that pivot. The game reparents
#   each part under the matching pivot node and zeroes its transform.
# - Authoring space is Blender Z-up, character facing +Y. glTF export
#   converts that to Godot Y-up facing -Z, which is how the rigs are
#   built in code.
# - Boss rig pivots (rig space, metres): Body (0, 0, 1.00),
#   Head (0, 0, 3.25), ArmR (+1.33, 0, 2.75), ArmL (-1.33, 0, 2.75),
#   Base (0, 0, 0). Mob pivots: Body (0,0,0), ArmR (-0.74, 0, 1.55),
#   ArmL (+0.74, 0, 1.55). (Blender coords: x, depth, height.)
# - Mesh materials are named Stone / StoneDark / Metal / Core / Eye /
#   Glow. The game maps those names onto its own spec-tinted materials
#   (body colour, trim, emissive core...), so Blender colours here are
#   only placeholders for previewing.
# - The chest core must be a single mesh object named "CoreMesh" so the
#   game can find it (steal-light origin + pulse scaling).
#
# Poly budget (web verification build on phones): bosses ~10-25k tris,
# mobs ~3-6k tris. Counts are printed per model.

import bpy
import math
import os
import random
import sys
from mathutils import Vector

OUT_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "models")
OUT_DIR = os.path.normpath(OUT_DIR)

PLACEHOLDER = {
    "Stone": (0.33, 0.31, 0.39, 1.0),
    "StoneDark": (0.21, 0.20, 0.26, 1.0),
    "Metal": (0.24, 0.25, 0.32, 1.0),
    "Core": (1.0, 0.35, 0.03, 1.0),
    "Eye": (1.0, 0.25, 0.02, 1.0),
    "Glow": (1.0, 0.45, 0.08, 1.0),
}


def reset_scene(seed):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    random.seed(seed)
    for name, rgba in PLACEHOLDER.items():
        mat = bpy.data.materials.new(name)
        mat.use_nodes = True
        bsdf = mat.node_tree.nodes["Principled BSDF"]
        bsdf.inputs["Base Color"].default_value = rgba
        bsdf.inputs["Roughness"].default_value = 0.85


def mat(name):
    return bpy.data.materials[name]


def _finish(obj, material, bevel=0.0, flat=False):
    if material is not None:
        obj.data.materials.append(material)
    if bevel > 0.0:
        mod = obj.modifiers.new("bev", "BEVEL")
        mod.width = bevel
        mod.segments = 2
        bpy.context.view_layer.objects.active = obj
        bpy.ops.object.modifier_apply(modifier=mod.name)
    if flat:
        for p in obj.data.polygons:
            p.use_smooth = False
    return obj


def box(name, loc, size, material, rot=(0.0, 0.0, 0.0), bevel=0.02):
    bpy.ops.mesh.primitive_cube_add(location=loc)
    obj = bpy.context.active_object
    obj.name = name
    obj.dimensions = size
    obj.rotation_euler = rot
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    return _finish(obj, material, bevel=bevel)


def cone(name, loc, r1, r2, depth, material, verts=10, rot=(0.0, 0.0, 0.0)):
    bpy.ops.mesh.primitive_cone_add(vertices=verts, radius1=r1, radius2=r2,
                                    depth=depth, location=loc, rotation=rot)
    obj = bpy.context.active_object
    obj.name = name
    return _finish(obj, material, flat=True)


def cyl(name, loc, r1, r2, depth, material, verts=12, rot=(0.0, 0.0, 0.0)):
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=r1, depth=depth,
                                        location=loc, rotation=rot)
    obj = bpy.context.active_object
    obj.name = name
    if abs(r2 - r1) > 1e-6:  # taper by scaling the top ring
        bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
        top = max(v.co.z for v in obj.data.vertices)
        for v in obj.data.vertices:
            if v.co.z > top - 1e-4:
                v.co.x *= r2 / r1
                v.co.y *= r2 / r1
    return _finish(obj, material, flat=True)


def torus(name, loc, major, minor, material, rot=(0.0, 0.0, 0.0)):
    bpy.ops.mesh.primitive_torus_add(major_radius=major, minor_radius=minor,
                                     major_segments=28, minor_segments=8,
                                     location=loc, rotation=rot)
    obj = bpy.context.active_object
    obj.name = name
    return _finish(obj, material)


def rock(name, loc, scale, material, detail=2, jitter=0.16, squash=1.0):
    """A jittered icosphere: the basic 'chunk of rock' of this world."""
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=detail, radius=1.0, location=loc)
    obj = bpy.context.active_object
    obj.name = name
    for v in obj.data.vertices:
        n = v.co.normalized()
        f = 1.0 + random.uniform(-jitter, jitter)
        v.co = n * f
    obj.scale = (scale[0], scale[1], scale[2] * squash)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    return _finish(obj, material, flat=True)


def sphere(name, loc, r, material, detail=2):
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=detail, radius=r, location=loc)
    obj = bpy.context.active_object
    obj.name = name
    return _finish(obj, material)


def set_origin(obj, point):
    """Move a mesh object's origin to `point` (world), geometry stays."""
    bpy.context.scene.cursor.location = point
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.origin_set(type="ORIGIN_CURSOR")
    obj.select_set(False)


def make_part(name, loc, children):
    empty = bpy.data.objects.new(name, None)
    empty.location = loc
    bpy.context.collection.objects.link(empty)
    bpy.context.view_layer.update()
    inv = empty.matrix_world.inverted()
    for obj in children:
        obj.parent = empty
        obj.matrix_parent_inverse = inv
    return empty


def tri_count():
    dg = bpy.context.evaluated_depsgraph_get()
    total = 0
    for obj in bpy.context.scene.objects:
        if obj.type != "MESH":
            continue
        ev = obj.evaluated_get(dg)
        mesh = ev.to_mesh()
        mesh.calc_loop_triangles()
        total += len(mesh.loop_triangles)
        ev.to_mesh_clear()
    return total


def export_glb(filename):
    path = os.path.join(OUT_DIR, filename)
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB",
                              export_apply=True, export_yup=True)
    print("EXPORTED %s  tris=%d" % (path, tri_count()))


# ------------------------------------------------------------------ ignis
# Flame colossus: rock and iron, asymmetric shoulders, a big core in
# the chest and fire glowing out of cracks. Rig space ~3.9 m tall.

def build_ignis(elite=False):
    reset_scene(1204 if not elite else 1219)
    stone, dark, metal = mat("Stone"), mat("StoneDark"), mat("Metal")
    core_m, eye_m, glow_m = mat("Core"), mat("Eye"), mat("Glow")

    # --- Base: broken rock cone it hovers over + floating shards.
    base_parts = []
    base_parts.append(cone("BaseCone", (0, 0, 0.55), 0.28, 0.92, 1.1, dark, verts=9))
    for i, (x, y, z, s) in enumerate([(1.15, 0.3, 0.75, 0.22), (-1.05, -0.45, 0.5, 0.17),
                                     (0.55, -0.95, 0.95, 0.14), (-0.7, 0.85, 0.35, 0.12)]):
        base_parts.append(rock("Shard%d" % i, (x, y, z), (s, s, s * 1.5), dark, detail=1, jitter=0.25))
    for i in range(5):  # fire cracks glowing around the cone's rim
        a = i * (math.tau / 5.0) + 0.4
        base_parts.append(box("BaseCrack%d" % i, (math.cos(a) * 0.62, math.sin(a) * 0.62, 0.92),
                              (0.2, 0.05, 0.07), glow_m, rot=(0, 0, a), bevel=0.01))
    make_part("Base", (0, 0, 0), base_parts)

    # --- Body (pivot z=1.00). Local z here = world z - 1.00.
    body = []
    body.append(rock("TorsoLow", (0, 0, 1.55), (1.02, 0.68, 0.62), stone, detail=3, jitter=0.13))
    body.append(rock("Chest", (0, 0.05, 2.28), (1.22, 0.78, 0.62), stone, detail=3, jitter=0.13))
    body.append(box("WaistBand", (0, 0, 1.08), (1.95, 1.3, 0.3), metal, bevel=0.03))
    body.append(cyl("Neck", (0, 0, 2.98), 0.34, 0.4, 0.35, dark, verts=8))
    # Chest plate the core sits in, metal socket ring + the core itself.
    body.append(box("ChestPlate", (0, 0.66, 2.18), (1.15, 0.22, 1.15), dark, bevel=0.04))
    body.append(torus("CoreRing", (0, 0.78, 2.20), 0.44, 0.07, metal, rot=(math.radians(90), 0, 0)))
    core_obj = sphere("CoreMesh", (0, 0.80, 2.20), 0.35, core_m, detail=3)
    set_origin(core_obj, (0, 0.80, 2.20))
    body.append(core_obj)
    # Fire cracks across the chest and shoulders.
    crack_spots = [(0.55, 0.72, 2.55, 0.5), (-0.62, 0.70, 2.38, -0.4), (0.3, 0.74, 1.95, 0.9),
                   (-0.35, 0.72, 2.72, 0.2), (0.85, 0.55, 2.2, 1.2), (-0.9, 0.5, 2.45, -1.0),
                   (0.12, 0.75, 2.62, 1.5), (-0.15, 0.6, 1.7, 0.6)]
    if elite:
        crack_spots += [(0.7, 0.68, 2.05, -0.7), (-0.5, 0.74, 2.2, 1.1), (0.0, 0.7, 1.6, 0.3),
                        (0.95, 0.4, 2.6, 0.8), (-0.8, 0.62, 1.95, -1.3)]
    for i, (x, y, z, r) in enumerate(crack_spots):
        body.append(box("Crack%d" % i, (x, y, z), (0.055, 0.05, random.uniform(0.3, 0.62)),
                        glow_m, rot=(0, r, random.uniform(-0.3, 0.3)), bevel=0.008))
    # Asymmetric shoulders: left a huge rock slab, right an iron plate.
    body.append(rock("ShoulderRockL", (1.28, 0, 2.78), (0.52, 0.5, 0.34), stone, detail=3, jitter=0.18))
    body.append(box("ShoulderPlateR", (-1.3, 0, 2.82), (0.95, 0.85, 0.3), metal,
                    rot=(0, 0, -0.18), bevel=0.05))
    # Back spikes.
    for i, (x, z, h) in enumerate([(-0.55, 2.7, 0.65), (0.1, 2.85, 0.85), (0.65, 2.6, 0.55)]):
        body.append(cone("BackSpike%d" % i, (x, -0.62, z), 0.16, 0.0, h, dark, verts=7,
                         rot=(math.radians(-24), 0, 0)))
    if elite:
        # Second, smaller core set into the left shoulder + extra armour.
        body.append(torus("SubRing", (1.3, 0.34, 2.95), 0.2, 0.045, metal,
                          rot=(math.radians(65), 0, math.radians(-18))))
        sub = sphere("SubCore", (1.34, 0.42, 2.97), 0.17, core_m, detail=2)
        body.append(sub)
        body.append(box("ArmourL", (0.78, 0.45, 1.6), (0.6, 0.5, 1.0), metal, rot=(0, 0, 0.15), bevel=0.04))
        body.append(box("ArmourR", (-0.8, 0.42, 1.75), (0.55, 0.5, 0.8), metal, rot=(0, 0, -0.12), bevel=0.04))
        body.append(box("ChestTrim", (0, 0.62, 2.78), (1.5, 0.18, 0.22), metal, bevel=0.03))
    make_part("Body", (0, 0, 1.0), body)

    # --- Head (pivot z=3.25).
    head = []
    head.append(rock("Helm", (0, 0, 3.48), (0.5, 0.46, 0.44), stone, jitter=0.1))
    head.append(box("Brow", (0, 0.4, 3.62), (0.85, 0.22, 0.18), dark, bevel=0.03))
    head.append(box("EyeSlit", (0, 0.47, 3.52), (0.58, 0.04, 0.07), eye_m, bevel=0.005))
    head.append(box("Jaw", (0, 0.28, 3.22), (0.6, 0.3, 0.22), dark, bevel=0.03))
    head.append(cone("Horn", (0.38, -0.05, 3.78), 0.11, 0.0, 0.55, dark, verts=7,
                     rot=(0, math.radians(-28), 0)))
    if elite:  # a crown of horns for the elite build
        head.append(cone("HornL", (-0.36, -0.05, 3.74), 0.09, 0.0, 0.45, dark, verts=7,
                         rot=(0, math.radians(30), 0)))
        head.append(cone("HornC", (0, -0.12, 3.86), 0.09, 0.0, 0.5, dark, verts=7,
                         rot=(math.radians(14), 0, 0)))
    make_part("Head", (0, 0, 3.25), head)

    # --- Arms (pivots z=2.75, x=+-1.33). Geometry hangs downward.
    def arm(side, big):
        parts = []
        s = 1.08 if big else 1.0
        x = 1.33 * side
        parts.append(box("Guard", (x, 0, 2.72), (0.82 * s, 0.76 * s, 0.44), metal, bevel=0.05))
        parts.append(cyl("Upper", (x, 0, 2.2), 0.35 * s, 0.29 * s, 0.95, stone, verts=10))
        parts.append(rock("Elbow", (x, 0, 1.68), (0.33 * s, 0.33 * s, 0.33 * s), dark, detail=1, jitter=0.2))
        parts.append(cyl("Fore", (x, 0, 1.18), 0.31 * s, 0.4 * s, 0.85, stone, verts=10))
        parts.append(rock("Fist", (x, 0, 0.72), (0.43 * s, 0.4 * s, 0.37 * s), dark, jitter=0.12))
        for i in range(3):  # knuckle ridges on the fist
            parts.append(box("Knuckle%d" % i, (x + (i - 1) * 0.22 * s, 0.18, 0.5),
                             (0.16, 0.3, 0.22), stone, bevel=0.02))
        if big:
            parts.append(box("ForeCrack", (x, 0.3, 1.25), (0.05, 0.05, 0.5), glow_m,
                             rot=(0, 0.4, 0), bevel=0.008))
        return parts

    make_part("ArmR", (1.33, 0, 2.75), arm(1.0, False))
    make_part("ArmL", (-1.33, 0, 2.75), arm(-1.0, True))
    export_glb("ignis_elite.glb" if elite else "ignis.glb")


# ------------------------------------------------------------------ volt
# Storm knight on the same colossus rig: slim steel cuirass, huge
# angular pauldrons reaching out to the arm pivots, cyan core, a fin
# crest and lightning rods. Base is a hovering ring of plates.

def build_volt():
    reset_scene(777)
    stone, dark, metal = mat("Stone"), mat("StoneDark"), mat("Metal")
    core_m, eye_m, glow_m = mat("Core"), mat("Eye"), mat("Glow")

    base = []
    base.append(cyl("HoverDisc", (0, 0, 0.78), 0.95, 0.95, 0.18, metal, verts=18))
    base.append(torus("HoverGlow", (0, 0, 0.66), 0.68, 0.045, glow_m))
    base.append(cone("BaseSpike", (0, 0, 0.38), 0.3, 0.0, 0.5, dark, verts=8,
                     rot=(math.radians(180), 0, 0)))
    for i in range(4):  # skirt of angled plates
        a = i * (math.tau / 4.0) + math.tau / 8.0
        base.append(box("Skirt%d" % i, (math.cos(a) * 0.72, math.sin(a) * 0.72, 0.92),
                        (0.55, 0.08, 0.55), dark,
                        rot=(math.radians(24) * math.sin(a), 0, 0) if abs(math.cos(a)) < 0.5
                        else (0, 0, math.radians(-24) * math.cos(a)), bevel=0.02))
    make_part("Base", (0, 0, 0), base)

    body = []
    cuirass = cyl("Cuirass", (0, 0, 1.95), 0.58, 0.5, 1.85, metal, verts=10)
    cuirass.scale = (1.28, 0.85, 1.0)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    body.append(cuirass)
    body.append(box("ChestPlate", (0, 0.42, 2.15), (0.95, 0.25, 1.1), dark, bevel=0.04))
    body.append(box("WaistBand", (0, 0, 1.12), (1.3, 0.95, 0.26), dark, bevel=0.03))
    body.append(cyl("Gorget", (0, 0, 3.0), 0.42, 0.3, 0.35, dark, verts=10))
    body.append(torus("CoreRing", (0, 0.56, 2.2), 0.3, 0.05, metal, rot=(math.radians(90), 0, 0)))
    core_obj = sphere("CoreMesh", (0, 0.58, 2.2), 0.26, core_m, detail=2)
    set_origin(core_obj, (0, 0.58, 2.2))
    body.append(core_obj)
    for i, (x, z, rx, rz) in enumerate([(0.42, 2.48, 0, -0.5), (-0.42, 2.48, 0, 0.5),
                                        (0.42, 1.92, 0, -0.5), (-0.42, 1.92, 0, 0.5)]):
        body.append(cone("SocketSpike%d" % i, (x, 0.55, z), 0.05, 0.0, 0.3, metal, verts=6,
                         rot=(math.radians(90), 0, rz)))
    # Pauldrons: layered angular plates reaching out to the pivots.
    for side in (1.0, -1.0):
        body.append(box("PauldronA", (1.08 * side, 0, 2.8), (0.95, 0.8, 0.42), metal,
                        rot=(0, 0, -0.22 * side), bevel=0.04))
        body.append(box("PauldronB", (1.22 * side, 0, 2.62), (0.8, 0.7, 0.3), dark,
                        rot=(0, 0, -0.35 * side), bevel=0.03))
        body.append(cone("PauldronSpike", (1.35 * side, 0, 3.08), 0.07, 0.0, 0.42, metal,
                         verts=6, rot=(0, -0.3 * side, 0)))
    # Arc strips glowing down the chest.
    body.append(box("ArcStripL", (0.3, 0.5, 1.75), (0.06, 0.06, 0.55), glow_m, bevel=0.008))
    body.append(box("ArcStripR", (-0.3, 0.5, 1.75), (0.06, 0.06, 0.55), glow_m, bevel=0.008))
    make_part("Body", (0, 0, 1.0), body)

    head = []
    head.append(box("Helm", (0, 0, 3.5), (0.68, 0.62, 0.62), metal, bevel=0.05))
    head.append(box("FacePlate", (0, 0.3, 3.38), (0.55, 0.12, 0.5), dark,
                    rot=(math.radians(18), 0, 0), bevel=0.02))
    head.append(box("EyeSlit", (0, 0.33, 3.55), (0.5, 0.04, 0.06), eye_m, bevel=0.005))
    head.append(box("EyeStem", (0, 0.335, 3.42), (0.06, 0.04, 0.22), eye_m, bevel=0.005))
    head.append(box("Crest", (0, -0.05, 3.95), (0.07, 0.55, 0.42), dark,
                    rot=(math.radians(-12), 0, 0), bevel=0.015))
    for side in (1.0, -1.0):  # lightning rods with glowing tips
        head.append(cyl("Rod", (0.3 * side, -0.05, 3.95), 0.035, 0.035, 0.55, metal, verts=6,
                        rot=(0, -0.3 * side, 0)))
        head.append(sphere("RodTip", (0.39 * side, -0.05, 4.2), 0.07, glow_m, detail=1))
    make_part("Head", (0, 0, 3.25), head)

    def arm(side):
        parts = []
        x = 1.33 * side
        parts.append(box("Guard", (x, 0, 2.74), (0.6, 0.58, 0.34), dark, bevel=0.04))
        parts.append(cyl("Upper", (x, 0, 2.25), 0.2, 0.17, 0.85, metal, verts=10))
        parts.append(sphere("Elbow", (x, 0, 1.8), 0.21, dark, detail=1))
        parts.append(box("Fore", (x, 0, 1.3), (0.44, 0.44, 0.85), metal, bevel=0.04))
        parts.append(box("ForeGlowA", (x, 0.2, 1.42), (0.07, 0.06, 0.6), glow_m, bevel=0.008))
        parts.append(box("ForeGlowB", (x, -0.2, 1.42), (0.07, 0.06, 0.6), glow_m, bevel=0.008))
        parts.append(box("Hand", (x, 0, 0.82), (0.4, 0.38, 0.3), dark, bevel=0.03))
        for i in range(3):  # claw fingers
            parts.append(cone("Claw%d" % i, (x + (i - 1) * 0.13, 0.05, 0.58), 0.05, 0.0, 0.28,
                              metal, verts=6, rot=(math.radians(180), 0, 0)))
        return parts

    make_part("ArmR", (1.33, 0, 2.75), arm(1.0))
    make_part("ArmL", (-1.33, 0, 2.75), arm(-1.0))
    export_glb("volt.glb")


# ------------------------------------------------------------------ imp
# Road mob (~2.2 m in local space, node-scaled 0.5 in game). One body,
# three core variants: horns and crest change with the core, matching
# EnemyData.mob_spec's imp x flame/lightning/none.

def build_imp(core_id):
    reset_scene({"flame": 41, "lightning": 42, "none": 43}[core_id])
    stone, dark, metal = mat("Stone"), mat("StoneDark"), mat("Metal")
    core_m, eye_m, glow_m = mat("Core"), mat("Eye"), mat("Glow")

    body = []
    for side in (1.0, -1.0):
        body.append(box("Leg", (0.24 * side, 0, 0.32), (0.3, 0.32, 0.64), dark, bevel=0.03))
        body.append(box("Foot", (0.24 * side, 0.08, 0.05), (0.32, 0.5, 0.1), dark, bevel=0.02))
    body.append(rock("Torso", (0, 0, 1.18), (0.66, 0.38, 0.5), stone, jitter=0.1))
    body.append(box("Belly", (0, 0.3, 1.1), (0.7, 0.18, 0.6), dark, bevel=0.03))
    gem = sphere("CoreMesh", (0, 0.38, 1.32), 0.16, core_m, detail=2)
    set_origin(gem, (0, 0.38, 1.32))
    body.append(gem)
    body.append(rock("Head", (0, 0, 2.0), (0.46, 0.38, 0.38), stone, jitter=0.08))
    body.append(box("Brow", (0, 0.34, 2.1), (0.7, 0.16, 0.14), dark, bevel=0.02))
    body.append(box("EyeL", (-0.15, 0.4, 2.02), (0.11, 0.04, 0.08), eye_m, bevel=0.005))
    body.append(box("EyeR", (0.15, 0.4, 2.02), (0.11, 0.04, 0.08), eye_m, bevel=0.005))
    body.append(box("Jaw", (0, 0.3, 1.78), (0.45, 0.22, 0.16), dark, bevel=0.02))
    for side in (1.0, -1.0):  # pointed ears
        body.append(cone("Ear", (0.48 * side, 0, 2.12), 0.09, 0.0, 0.34, stone, verts=7,
                         rot=(0, -1.15 * side, 0)))
    if core_id == "flame":  # a single flame crest, glowing at the tip
        body.append(cone("Crest", (0, -0.05, 2.5), 0.16, 0.02, 0.5, dark, verts=7,
                         rot=(math.radians(-16), 0, 0)))
        body.append(cone("CrestTip", (0, -0.13, 2.68), 0.07, 0.0, 0.22, glow_m, verts=7,
                         rot=(math.radians(-16), 0, 0)))
    elif core_id == "lightning":  # twin rods, like the storm knight's
        for side in (1.0, -1.0):
            body.append(cyl("Rod", (0.22 * side, 0, 2.5), 0.03, 0.03, 0.5, metal, verts=6,
                            rot=(0, -0.28 * side, 0)))
            body.append(sphere("RodTip", (0.29 * side, 0, 2.72), 0.06, glow_m, detail=1))
    else:  # plain stubs
        for side in (1.0, -1.0):
            body.append(cone("Stub", (0.24 * side, 0, 2.42), 0.08, 0.0, 0.22, dark, verts=7,
                             rot=(0, -0.35 * side, 0)))
    make_part("Body", (0, 0, 0), body)

    def arm(x):
        parts = []
        parts.append(cyl("ArmSeg", (x, 0, 1.12), 0.16, 0.19, 0.85, stone, verts=8))
        parts.append(rock("Fist", (x, 0, 0.62), (0.22, 0.21, 0.22), dark, detail=1, jitter=0.15))
        return parts

    make_part("ArmR", (-0.74, 0, 1.55), arm(-0.74))
    make_part("ArmL", (0.74, 0, 1.55), arm(0.74))
    export_glb("imp_%s.glb" % core_id)


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    build_ignis(elite=False)
    build_ignis(elite=True)
    build_volt()
    for core_id in ("flame", "lightning", "none"):
        build_imp(core_id)
    print("ALL DONE ->", OUT_DIR)


if __name__ == "__main__":
    main()
