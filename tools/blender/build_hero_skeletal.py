# STEALBOUND skeletal hero builder (v16).
#
#   blender --background --python tools/blender/build_hero_skeletal.py
#
# Builds models/hero.glb: the hooded hero (same design language as
# build_player.py -- hood, cape, cyan glow at visor / chest / sword
# guard) as ONE skinned figure on the Explosive LLC "RPG Animations
# GLB FREE" skeleton (MIT), with that pack's 64 in-place clips plus
# three clips retargeted from the Quaternius Universal Animation
# Library STANDARD (CC0): the sword attack, its mirror, and the
# one-handed spell shot.
#
# Why this skeleton: the Explosive pack carries locomotion in 8
# directions, dodges, hit reactions, knockdown / getup, jump / fall
# / land and death on a single rig, so only the sword + spell clips
# need retargeting. Retargeting is done in world space (delta
# rotations against each rig's rest pose), which is immune to the
# two rigs' different bone-axis conventions.
#
# Cleanups applied to every clip (gameplay moves the capsule, so
# clips must be in-place):
# - the "Motion" root bone's curves are deleted (root motion off);
# - B_Pelvis is pinned horizontally to its first-frame position
#   (vertical bob / crouch / knockdown height is kept).
#
# Materials are named Stone / StoneDark / Metal / Cloth / Leather /
# Glow / Core; scripts/player.gd maps them onto the baked PBR sets
# exactly like the part models. A "Cape" bone (child of B_Spine2,
# untouched by every clip) carries the cape so player.gd can keep
# fluttering it through the skeleton pose.
#
# Sword orientation: the blade is authored along +Y (character
# forward) out of the right hand. SwordBase / SwordTip world
# positions at rest are printed at the end; player.gd derives its
# trail-marker bone offsets from the same numbers.

import math
import os
import sys

import bpy
from mathutils import Matrix, Quaternion, Vector

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import build_enemies as be

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.normpath(os.path.join(HERE, "..", "..", "models", "hero.glb"))
EXPLOSIVE_GLB = "/tmp/v16assets/x/rpg_anims/Unarmed.glb"
QUATERNIUS_GLB = "/tmp/v16assets/x/quaternius/Animation Library[Standard]/Godot/AnimationLibrary_Godot_Standard.glb"

FPS = 30


# ------------------------------------------------------------------ utils

def rest_world_map(arm):
    """bone name -> rest world matrix (armature space)."""
    out = {}

    def walk(bone, parent_mat):
        m = parent_mat @ bone.matrix_local if parent_mat else bone.matrix_local.copy()
        out[bone.name] = m
        for c in bone.children:
            walk(c, m)

    for b in arm.data.bones:
        if b.parent is None:
            walk(b, None)
    return out


def rot3(m):
    """The rotation part of a matrix, Gram-Schmidt orthonormalised
    (Blender 4.2's Matrix has no orthonormalized())."""
    r = m.to_3x3()
    x = r.col[0].normalized()
    y = (r.col[1] - x * r.col[1].dot(x)).normalized()
    z = x.cross(y)
    return Matrix((x, y, z)).transposed()


# ------------------------------------------------------------------ cleanup

def strip_motion_curves(action):
    kill = [fc for fc in action.fcurves if 'pose.bones["Motion"]' in fc.data_path]
    for fc in kill:
        action.fcurves.remove(fc)


def pin_pelvis(arm, action):
    """Pin B_Pelvis horizontally (armature-space X/Y) to its first
    frame, keeping Z. Uses a rest-pose Jacobian: pelvis location is
    applied through a fixed rotation (its parent, Motion, never
    moves), so the world->local map is one constant orthonormal
    matrix measured by finite differences."""
    pelvis = arm.pose.bones["B_Pelvis"]
    saved = arm.animation_data.action
    arm.animation_data.action = None
    bpy.context.scene.frame_set(0)
    bpy.context.view_layer.update()
    base_loc = pelvis.location.copy()
    head0 = pelvis.head.copy()
    cols = []
    for i in range(3):
        d = Vector((0.0, 0.0, 0.0))
        d[i] = 1.0
        pelvis.location = base_loc + d
        bpy.context.view_layer.update()
        cols.append(pelvis.head.copy() - head0)
    pelvis.location = base_loc
    bpy.context.view_layer.update()
    j = Matrix((cols[0], cols[1], cols[2])).transposed()  # columns = axes images
    j_inv = j.inverted()
    arm.animation_data.action = action
    f0, f1 = int(math.floor(action.frame_range[0])), int(math.ceil(action.frame_range[1]))
    ref = None
    for f in range(f0, f1 + 1):
        bpy.context.scene.frame_set(f)
        bpy.context.view_layer.update()
        head = pelvis.head.copy()
        if ref is None:
            ref = head.copy()
        delta = Vector((ref.x - head.x, ref.y - head.y, 0.0))
        if delta.length > 0.01:
            pelvis.location = pelvis.location + j_inv @ delta
            pelvis.keyframe_insert("location", frame=f)
    arm.animation_data.action = saved


# ------------------------------------------------------------------ retarget

PAIRS = [
    ("DEF-hips", "B_Pelvis"),
    ("DEF-spine.001", "B_Spine"),
    ("DEF-spine.002", "B_Spine1"),
    ("DEF-spine.003", "B_Spine2"),
    ("DEF-neck", "B_Neck"),
    ("DEF-head", "B_Head"),
    ("DEF-shoulder.L", "B_L_Clavicle"),
    ("DEF-upper_arm.L", "B_L_UpperArm"),
    ("DEF-forearm.L", "B_L_Forearm"),
    ("DEF-hand.L", "B_L_Hand"),
    ("DEF-shoulder.R", "B_R_Clavicle"),
    ("DEF-upper_arm.R", "B_R_UpperArm"),
    ("DEF-forearm.R", "B_R_Forearm"),
    ("DEF-hand.R", "B_R_Hand"),
    ("DEF-thigh.L", "B_L_Thigh"),
    ("DEF-shin.L", "B_L_Calf"),
    ("DEF-foot.L", "B_L_Foot"),
    ("DEF-toe.L", "B_L_Toe0"),
    ("DEF-thigh.R", "B_R_Thigh"),
    ("DEF-shin.R", "B_R_Calf"),
    ("DEF-foot.R", "B_R_Foot"),
    ("DEF-toe.R", "B_R_Toe0"),
]


def bake_retarget(src_arm, tgt_arm, src_action, new_name, mirror=False):
    src_rest = rest_world_map(src_arm)
    tgt_rest = rest_world_map(tgt_arm)
    pairs = []
    for s_name, t_name in PAIRS:
        if mirror:
            if s_name.endswith(".L"):
                s_name = s_name[:-2] + ".R"
            elif s_name.endswith(".R"):
                s_name = s_name[:-2] + ".L"
        pairs.append((s_name, t_name))
    s_hip_h = src_rest["DEF-hips"].translation.z
    t_hip_h = tgt_rest["B_Pelvis"].translation.z
    ratio = t_hip_h / s_hip_h
    s_rest_hip = src_rest["DEF-hips"].translation.copy()
    t_rest_hip = tgt_rest["B_Pelvis"].translation.copy()
    if mirror:
        s_rest_hip = Vector((-s_rest_hip.x, s_rest_hip.y, s_rest_hip.z))
    refl = Matrix.Diagonal((-1.0, 1.0, 1.0, 1.0))
    act = bpy.data.actions.new(new_name)
    act.use_fake_user = True
    tgt_arm.animation_data.action = act
    src_arm.animation_data.action = src_action
    for pb in tgt_arm.pose.bones:
        pb.rotation_mode = "QUATERNION"
    f0 = int(math.floor(src_action.frame_range[0]))
    f1 = int(math.ceil(src_action.frame_range[1]))
    motion_rest_rot = rot3(tgt_rest["Motion"])
    for f in range(f0, f1 + 1):
        bpy.context.scene.frame_set(f)
        bpy.context.view_layer.update()
        world_rot = {}  # target bone name -> animated world rotation (3x3)
        for s_name, t_name in pairs:
            sb = src_arm.pose.bones[s_name]
            tb = tgt_arm.pose.bones[t_name]
            w = sb.matrix.copy()
            src_rest_w = src_rest[s_name]
            if mirror:
                w = refl @ w @ refl
                src_rest_w = refl @ src_rest_w @ refl
            delta = rot3(w) @ rot3(src_rest_w).inverted()
            tw = delta @ rot3(tgt_rest[t_name])
            world_rot[t_name] = tw
            if tb.parent is None or tb.parent.name == "Motion":
                parent_rot = motion_rest_rot
            else:
                parent_rot = world_rot[tb.parent.name]
            # world = parent_world * rest_local * pose  =>
            # pose = rest_local^-1 * parent_world^-1 * world
            pose_rot = rot3(tb.bone.matrix_local).inverted() @ parent_rot.inverted() @ tw
            tb.rotation_quaternion = pose_rot.to_quaternion()
            if t_name == "B_Pelvis":
                hip_pos = w.translation.copy()
                off = hip_pos - s_rest_hip
                tgt_pos = t_rest_hip + off * ratio
                a_mat = tgt_rest["B_Pelvis"]
                desired = Matrix.Translation(tgt_pos) @ tw.to_4x4()
                tb.matrix_basis = a_mat.inverted() @ desired
                tb.keyframe_insert("location", frame=f)
            tb.keyframe_insert("rotation_quaternion", frame=f)
    return act


# ------------------------------------------------------------------ hero mesh

def build_hero_mesh(arm):
    for name in ("Stone", "StoneDark", "Metal", "Cloth", "Leather", "Glow", "Core"):
        if name not in bpy.data.materials:
            bpy.data.materials.new(name)
    stone, dark, metal = be.mat("Stone"), be.mat("StoneDark"), be.mat("Metal")
    cloth, leather = be.mat("Cloth"), be.mat("Leather")
    glow, core = be.mat("Glow"), be.mat("Core")
    box, cone, cyl, torus, sphere = be.box, be.cone, be.cyl, be.torus, be.sphere
    groups = {}  # bone name -> [objects]

    def put(bone, obj):
        groups.setdefault(bone, []).append(obj)

    # ---- pelvis: belt, faulds, hip cloth (heights: pelvis 1.33)
    put("B_Pelvis", torus("Belt", (0, 0, 1.335), 0.295, 0.042, leather, seg=20, seg2=6))
    put("B_Pelvis", box("HipCloth", (0, 0, 1.285), (0.54, 0.42, 0.22), cloth, bevel=0.04))
    put("B_Pelvis", box("FauldF", (0, 0.235, 1.235), (0.52, 0.09, 0.16), metal,
                        rot=(math.radians(16), 0, 0), bevel=0.02))
    for s in (1.0, -1.0):
        put("B_Pelvis", box("FauldS", (0.265 * s, 0.08, 1.245), (0.11, 0.40, 0.15), metal,
                            rot=(math.radians(8), 0, -0.22 * s), bevel=0.02))
    # ---- spine (1.42) / spine1 (1.60): cloth + low plate
    put("B_Spine", box("UnderLow", (0, 0.005, 1.485), (0.56, 0.44, 0.26), cloth, bevel=0.05))
    put("B_Spine1", box("UnderMid", (0, 0.005, 1.675), (0.58, 0.46, 0.26), cloth, bevel=0.05))
    put("B_Spine1", box("ChestLow", (0, 0.205, 1.655), (0.58, 0.11, 0.26), metal,
                        rot=(math.radians(-4), 0, 0), bevel=0.03))
    # ---- spine2 (1.85): chest plate, back plate, the cyan chest cross
    put("B_Spine2", box("ChestPlate", (0, 0.215, 1.905), (0.64, 0.13, 0.34), metal,
                        rot=(math.radians(-6), 0, 0), bevel=0.035))
    put("B_Spine2", box("BackPlate", (0, -0.215, 1.885), (0.60, 0.11, 0.36), dark,
                        rot=(math.radians(5), 0, 0), bevel=0.03))
    put("B_Spine2", box("ChestGlow", (0, 0.295, 1.945), (0.28, 0.03, 0.055), glow, bevel=0.005))
    put("B_Spine2", box("ChestGlowV", (0, 0.295, 1.855), (0.055, 0.03, 0.15), glow, bevel=0.005))
    put("B_Spine2", box("CapeDrape", (0, -0.185, 2.03), (0.64, 0.26, 0.10), cloth,
                        rot=(math.radians(18), 0, 0), bevel=0.03))
    # ---- cape (own bone): the hanging cloth
    put("Cape", box("CapeCloth", (0, -0.315, 1.565), (0.72, 0.055, 1.00), cloth,
                    rot=(math.radians(-4), 0, 0), bevel=0.02))
    # ---- neck + head: collar, skull, visor, hood
    put("B_Neck", cyl("Collar", (0, 0, 2.175), 0.125, 0.145, 0.10, dark, verts=12))
    put("B_Head", sphere("Skull", (0, -0.005, 2.375), 0.122, dark))
    put("B_Head", box("Visor", (0, 0.104, 2.385), (0.148, 0.026, 0.03), glow, bevel=0.004))
    hood = sphere("Hood", (0, -0.022, 2.385), 0.148, cloth)
    hood.scale = (1.06, 1.12, 1.10)
    bpy.context.view_layer.objects.active = hood
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    put("B_Head", hood)
    put("B_Head", cone("HoodTip", (0, -0.085, 2.545), 0.085, 0.0, 0.24, cloth, verts=10,
                       rot=(math.radians(38), 0, 0)))
    put("B_Head", box("ChinGuard", (0, 0.075, 2.30), (0.16, 0.06, 0.10), metal, bevel=0.015))
    # ---- arms: pauldron (clavicle), upper arm, forearm, hand
    for s, side in ((1.0, "R"), (-1.0, "L")):
        put("B_%s_Clavicle" % side, box("Pauldron", (0.155 * s, 0.01, 1.995), (0.21, 0.25, 0.18),
                                        dark, bevel=0.03))
        put("B_%s_Clavicle" % side, box("PauldronTrim", (0.155 * s, 0.01, 2.075), (0.22, 0.26, 0.045),
                                        metal, bevel=0.01))
        put("B_%s_UpperArm" % side, box("UpperArm", (0.503 * s, 0.018, 1.972), (0.335, 0.175, 0.175),
                                        metal, bevel=0.025))
        put("B_%s_Forearm" % side, box("Forearm", (0.855 * s, 0.018, 1.972), (0.315, 0.16, 0.16),
                                       metal, bevel=0.025))
        put("B_%s_Forearm" % side, box("BracerTrim", (0.955 * s, 0.018, 1.972), (0.05, 0.175, 0.175),
                                       dark, bevel=0.008))
        put("B_%s_Hand" % side, box("Hand", (1.062 * s, 0.019, 1.972), (0.125, 0.125, 0.125),
                                    leather, bevel=0.02))
    # ---- sword in the right hand: blade along +Y (forward)
    put("B_R_Hand", cyl("Grip", (1.035, 0.019, 1.972), 0.021, 0.021, 0.15, leather, verts=8,
                        rot=(math.radians(90), 0, 0)))
    put("B_R_Hand", box("Guard", (1.035, 0.105, 1.972), (0.155, 0.035, 0.045), glow, bevel=0.006))
    put("B_R_Hand", box("Blade", (1.035, 0.565, 1.972), (0.032, 0.88, 0.068), metal, bevel=0.006))
    put("B_R_Hand", cone("BladeTip", (1.035, 1.045, 1.972), 0.034, 0.0, 0.09, metal, verts=4,
                         rot=(math.radians(-90), 0, 0)))
    put("B_R_Hand", sphere("Pommel", (1.035, -0.055, 1.972), 0.032, core))
    # ---- legs: thigh cloth, knee, greave, boot
    for s, side in ((1.0, "R"), (-1.0, "L")):
        put("B_%s_Thigh" % side, box("Thigh", (0.135 * s, -0.004, 1.035), (0.215, 0.235, 0.55),
                                     cloth, bevel=0.035))
        put("B_%s_Calf" % side, box("Knee", (0.152 * s, 0.105, 0.725), (0.235, 0.095, 0.185),
                                    metal, bevel=0.02))
        put("B_%s_Calf" % side, box("Greave", (0.168 * s, -0.038, 0.445), (0.225, 0.245, 0.52),
                                    metal, bevel=0.025))
        put("B_%s_Calf" % side, box("GreaveTrim", (0.168 * s, 0.093, 0.50), (0.19, 0.028, 0.30),
                                    dark, bevel=0.006))
        put("B_%s_Foot" % side, box("Boot", (0.19 * s, 0.028, 0.062), (0.205, 0.345, 0.115),
                                    leather, bevel=0.02))

    made = []
    for bone_name, objs in groups.items():
        bpy.ops.object.select_all(action="DESELECT")
        for o in objs:
            o.select_set(True)
        bpy.context.view_layer.objects.active = objs[0]
        if len(objs) > 1:
            bpy.ops.object.join()
        part = bpy.context.view_layer.objects.active
        part.name = "Hero_" + bone_name
        vg = part.vertex_groups.new(name=bone_name)
        vg.add(list(range(len(part.data.vertices))), 1.0, "REPLACE")
        mod = part.modifiers.new("Armature", "ARMATURE")
        mod.object = arm
        made.append(part)
    return made


# ------------------------------------------------------------------ main

def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.fps = FPS
    scene.render.fps_base = 1.0

    # --- Explosive rig + clips (the base) ---
    bpy.ops.import_scene.gltf(filepath=EXPLOSIVE_GLB)
    arm = next(o for o in bpy.data.objects if o.type == "ARMATURE")
    arm.name = "HeroRig"
    for o in list(bpy.data.objects):
        if o.type == "MESH":
            bpy.data.objects.remove(o, do_unlink=True)
    native_actions = list(bpy.data.actions)
    for a in native_actions:
        a.use_fake_user = True

    # --- Quaternius clips retargeted onto the Explosive rig ---
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=QUATERNIUS_GLB)
    src_arm = next(o for o in bpy.data.objects
                   if o.type == "ARMATURE" and o not in before)
    baked = []
    baked.append(bake_retarget(src_arm, arm, bpy.data.actions["Sword_Attack_Rig"],
                               "SwordAttack"))
    baked.append(bake_retarget(src_arm, arm, bpy.data.actions["Sword_Attack_Rig"],
                               "SwordAttackM", mirror=True))
    baked.append(bake_retarget(src_arm, arm, bpy.data.actions["Spell_Simple_Shoot_Rig"],
                               "SpellShoot"))
    # Drop the source rig, its mesh and its clips.
    for o in list(bpy.data.objects):
        if o not in before:
            bpy.data.objects.remove(o, do_unlink=True)
    for a in list(bpy.data.actions):
        if a.name.endswith("_Rig"):
            bpy.data.actions.remove(a)

    # --- In-place cleanup on every remaining clip ---
    for a in list(bpy.data.actions):
        strip_motion_curves(a)
        pin_pelvis(arm, a)

    # --- Cape bone (no clip touches it; player.gd poses it) ---
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="EDIT")
    eb = arm.data.edit_bones.new("Cape")
    eb.head = (0.0, -14.0, 207.0)
    eb.tail = (0.0, -40.0, 128.0)
    eb.parent = arm.data.edit_bones["B_Spine2"]
    eb.use_deform = True
    bpy.ops.object.mode_set(mode="OBJECT")

    # --- The hero's body on the rig ---
    parts = build_hero_mesh(arm)

    # --- Export ---
    # Parent the parts to the armature (the glTF exporter wants the
    # skin's meshes under it) and drop any stray object the two
    # imports left behind (an Icosphere helper rides in both packs).
    keep = {arm} | set(parts)
    for o in list(bpy.data.objects):
        if o not in keep:
            bpy.data.objects.remove(o, do_unlink=True)
    inv = arm.matrix_world.inverted()
    for p in parts:
        p.parent = arm
        p.matrix_parent_inverse = inv
    arm.animation_data.action = None
    bpy.ops.object.select_all(action="DESELECT")
    arm.select_set(True)
    for p in parts:
        p.select_set(True)
    bpy.context.view_layer.objects.active = arm
    bpy.ops.export_scene.gltf(
        filepath=OUT, export_format="GLB", use_selection=True,
        export_animation_mode="ACTIONS", export_animations=True,
        export_skins=True, export_apply=False, export_morph=False,
        export_lights=False, export_cameras=False)
    print("HERO EXPORTED:", OUT)
    print("ACTIONS:", len(bpy.data.actions))
    # Sword rest landmarks (armature space, cm) for player.gd markers:
    hand = arm.data.bones["B_R_Hand"].head_local
    print("SWORD HAND (armature cm):", tuple(round(v, 2) for v in hand))
    print("SWORD BASE (armature cm):", tuple(round(v, 2) for v in (hand + Vector((0, 10, 0)))))
    print("SWORD TIP  (armature cm):", tuple(round(v, 2) for v in (hand + Vector((0, 104, 0)))))


main()
