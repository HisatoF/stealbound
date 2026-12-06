# STEALBOUND enemy skeletal builder (v17).
#
#   blender --background --python tools/blender/build_enemy_skeletal.py
#
# Standardises every enemy on ONE humanoid skeleton and ONE shared
# animation library, without replacing the dark-fantasy shells the
# proposal calls for (Ignis's furnace mouth / red-hot armour /
# chimneys, Volt's lightning spear + shield, Gravia's floating
# robe, every chest core and its shutters):
#
#   1. build_enemies.py regenerates the part models (Body / Head /
#      ArmR / ArmL / Base) into a scratch folder;
#   2. each part model is rigidly bound (one bone per armour piece,
#      arms split at elbow/wrist, legs at knee/ankle) onto the
#      standard skeleton below, proportions varying per enemy, and
#      written back to models/<id>.glb with NO clips of its own;
#   3. models/enemy_anims.glb carries the same skeleton (unit
#      proportions) plus the shared clips, retargeted in world
#      space from the clips already shipped for the hero
#      (Explosive LLC RPG Animations, MIT; Quaternius Universal
#      Animation Library sword/spell, CC0 -- see README credits).
#      Clips are in-place (no translation tracks at all: gameplay
#      moves the capsule, code adds the bob), pruned to the slots
#      the game drives, and time-warped so each attack's impact
#      frame sits at a known fraction -- the runtime scales
#      playback so the impact lands exactly on the gameplay
#      firing instant, keeping telegraphs honest.
#
# Standard skeleton (Godot SkeletonProfileHumanoid names; the
# Mixamo correspondence lives in scripts/enemy_anim.gd and
# docs/mixamo-import.md):
#   Root > Hips > Spine > Chest > Neck > Head
#   Chest > Left/RightShoulder > UpperArm > LowerArm > Hand
#   Hips > Left/RightUpperLeg > LowerLeg > Foot > Toes
#   Prop_Base (Root), Prop_Robe (Hips), Prop_Cape / Prop_Orbit /
#   Prop_CoreCoverL/R (Chest), Prop_WeaponR (RightHand),
#   Prop_ShieldL (LeftLowerArm)
# Rest pose: arms hanging (the shells are authored that way),
# facing +Y in Blender space (Godot -Z after export).

import math
import os
import sys

import bpy
from mathutils import Matrix, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
MODELS = os.path.join(ROOT, "models")
PARTS_DIR = "/tmp/stealbound-enemy-parts"
sys.path.append(HERE)
import build_enemies as be  # noqa: E402

FPS = 30

# Proportions per shell family. Only bone HEAD positions vary;
# hierarchy, names and rest directions are identical everywhere.
PROPORTIONS = {
    "unit": dict(hips=0.95, spine=1.10, chest=1.30, neck=1.52, head=1.63,
                 head_top=1.84, shoulder_x=0.20, shoulder_z=1.48,
                 upper_x=0.28, upper_z=1.46, elbow_x=0.34, elbow_z=1.08,
                 wrist_x=0.38, wrist_z=0.72, hip_x=0.11, knee_x=0.13,
                 knee_z=0.52, ankle_x=0.14, ankle_z=0.10, core_z=1.36,
                 core_y=0.24, cover_x=0.16),
    "boss": dict(hips=1.35, spine=1.74, chest=2.20, neck=2.94, head=3.24,
                 head_top=3.74, shoulder_x=0.92, shoulder_z=2.80,
                 upper_x=1.33, upper_z=2.75, elbow_x=1.38, elbow_z=1.84,
                 wrist_x=1.42, wrist_z=0.94, hip_x=0.48, knee_x=0.55,
                 knee_z=0.78, ankle_x=0.58, ankle_z=0.16, core_z=2.22,
                 core_y=0.85, cover_x=0.44),
    "imp": dict(hips=0.82, spine=1.04, chest=1.26, neck=1.60, head=1.82,
                head_top=2.30, shoulder_x=0.46, shoulder_z=1.52,
                upper_x=0.74, upper_z=1.55, elbow_x=0.78, elbow_z=1.04,
                wrist_x=0.80, wrist_z=0.60, hip_x=0.24, knee_x=0.26,
                knee_z=0.38, ankle_x=0.27, ankle_z=0.08, core_z=1.32,
                core_y=0.40, cover_x=0.18),
    "knight": dict(hips=1.02, spine=1.24, chest=1.46, neck=1.72, head=1.86,
                   head_top=2.20, shoulder_x=0.34, shoulder_z=1.68,
                   upper_x=0.58, upper_z=1.62, elbow_x=0.64, elbow_z=1.18,
                   wrist_x=0.68, wrist_z=0.78, hip_x=0.19, knee_x=0.20,
                   knee_z=0.54, ankle_x=0.21, ankle_z=0.10, core_z=1.46,
                   core_y=0.30, cover_x=0.18),
}

MODELS_TO_BUILD = [
    ("ignis", "boss"), ("ignis_elite", "boss"), ("volt", "boss"),
    ("gravia", "boss"), ("knight", "knight"),
    ("imp_flame", "imp"), ("imp_lightning", "imp"),
    ("imp_none", "imp"), ("imp_gravity", "imp"),
]

STANDARD_BONES = [
    "Root", "Hips", "Spine", "Chest", "Neck", "Head",
    "LeftShoulder", "LeftUpperArm", "LeftLowerArm", "LeftHand",
    "RightShoulder", "RightUpperArm", "RightLowerArm", "RightHand",
    "LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "LeftToes",
    "RightUpperLeg", "RightLowerLeg", "RightFoot", "RightToes",
    "Prop_Base", "Prop_Robe", "Prop_Cape", "Prop_Orbit",
    "Prop_CoreCoverL", "Prop_CoreCoverR", "Prop_WeaponR", "Prop_ShieldL",
]

# Hero-skeleton bone -> standard bone (the retarget source map).
SOURCE_MAP = {
    "Hips": "B_Pelvis", "Spine": "B_Spine", "Chest": "B_Spine2",
    "Neck": "B_Neck", "Head": "B_Head",
    "LeftShoulder": "B_L_Clavicle", "LeftUpperArm": "B_L_UpperArm",
    "LeftLowerArm": "B_L_Forearm", "LeftHand": "B_L_Hand",
    "RightShoulder": "B_R_Clavicle", "RightUpperArm": "B_R_UpperArm",
    "RightLowerArm": "B_R_Forearm", "RightHand": "B_R_Hand",
    "LeftUpperLeg": "B_L_Thigh", "LeftLowerLeg": "B_L_Calf",
    "LeftFoot": "B_L_Foot", "LeftToes": "B_L_Toe0",
    "RightUpperLeg": "B_R_Thigh", "RightLowerLeg": "B_R_Calf",
    "RightFoot": "B_R_Foot", "RightToes": "B_R_Toe0",
}

# slot -> (source action in hero.glb, mirror, output frames,
#          source impact fraction, output impact fraction)
# Impact fractions are None for loops / holds. The runtime reads
# the same output fractions from scripts/enemy_anim.gd (IMPACT).
CLIPS = {
    "idle":          ("UnarmedIdleAlert1", False, 32, None, None),
    "hover":         ("UnarmedIdleAlert1", False, 32, None, None),
    "walk":          ("UnarmedRunForward", False, 20, None, None),
    "run":           ("UnarmedSprint", False, 16, None, None),
    "slash":         ("SwordAttack", False, 30, 0.45, 0.65),
    "slash_l":       ("SwordAttack", True, 30, 0.45, 0.65),
    "sweep":         ("UnarmedAttackR3", False, 30, 0.45, 0.65),
    "sweep_l":       ("UnarmedAttackR3", True, 30, 0.45, 0.65),
    "thrust":        ("UnarmedAttackR2", False, 30, 0.45, 0.65),
    "slam":          ("UnarmedAttackR1", False, 30, 0.45, 0.65),
    "slam_l":        ("UnarmedAttackR1", True, 30, 0.45, 0.65),
    "double_slam":   ("UnarmedAttackL1", False, 30, 0.45, 0.65),
    "bash":          ("UnarmedAttackL1", False, 30, 0.45, 0.60),
    "shove":         ("UnarmedAttackR2", False, 24, 0.45, 0.60),
    "cast":          ("SpellShoot", False, 36, 0.65, 0.80),
    "throw":         ("UnarmedAttackR1", False, 30, 0.45, 0.65),
    "charge_windup": ("UnarmedBlock", False, 24, 0.60, 0.85),
    "charge":        ("UnarmedSprint", False, 16, None, None),
    "leap":          ("UnarmedJump", False, 24, 0.55, 0.55),
    "hit":           ("UnarmedGetHitF1", False, 15, None, None),
    "stagger":       ("UnarmedStunned", False, 48, None, None),
    "down":          ("UnarmedKnockdown1", False, 36, None, None),
    "getup":         ("UnarmedGetup1", False, 48, None, None),
    "roar":          ("UnarmedActivate", False, 30, None, None),
    "death":         ("UnarmedDeath1", False, 36, None, None),
}


def bone_specs(p):
    """(name, parent, head, tail) for the standard skeleton."""
    specs = [
        ("Root", None, (0, 0, 0), (0, 0, p["hips"])),
        ("Hips", "Root", (0, 0, p["hips"]), (0, 0, p["spine"])),
        ("Spine", "Hips", (0, 0, p["spine"]), (0, 0, p["chest"])),
        ("Chest", "Spine", (0, 0, p["chest"]), (0, 0, p["neck"])),
        ("Neck", "Chest", (0, 0, p["neck"]), (0, 0, p["head"])),
        ("Head", "Neck", (0, 0, p["head"]), (0, 0, p["head_top"])),
        ("Prop_Base", "Root", (0, 0, 0.10), (0, 0, 0.55)),
        ("Prop_Robe", "Hips", (0, -0.08, p["hips"]),
         (0, -0.20, max(0.05, p["hips"] - 0.75))),
        ("Prop_Cape", "Chest", (0, -0.24, p["neck"] - 0.10),
         (0, -0.42, p["hips"] + 0.05)),
        ("Prop_Orbit", "Chest", (0, 0, p["chest"] + 0.15),
         (0, 0, p["neck"])),
        ("Prop_CoreCoverL", "Chest", (-p["cover_x"], p["core_y"], p["core_z"]),
         (-p["cover_x"] - 0.25, p["core_y"], p["core_z"])),
        ("Prop_CoreCoverR", "Chest", (p["cover_x"], p["core_y"], p["core_z"]),
         (p["cover_x"] + 0.25, p["core_y"], p["core_z"])),
    ]
    for side, s in (("Left", -1.0), ("Right", 1.0)):
        specs += [
            (side + "Shoulder", "Chest",
             (s * p["shoulder_x"] * 0.45, 0, p["shoulder_z"]),
             (s * p["upper_x"], 0, p["upper_z"])),
            (side + "UpperArm", side + "Shoulder",
             (s * p["upper_x"], 0, p["upper_z"]),
             (s * p["elbow_x"], 0, p["elbow_z"])),
            (side + "LowerArm", side + "UpperArm",
             (s * p["elbow_x"], 0, p["elbow_z"]),
             (s * p["wrist_x"], 0, p["wrist_z"])),
            (side + "Hand", side + "LowerArm",
             (s * p["wrist_x"], 0, p["wrist_z"]),
             (s * (p["wrist_x"] + 0.02), 0.02, p["wrist_z"] - 0.26)),
            (side + "UpperLeg", "Hips",
             (s * p["hip_x"], 0, p["hips"] - 0.05),
             (s * p["knee_x"], 0.02, p["knee_z"])),
            (side + "LowerLeg", side + "UpperLeg",
             (s * p["knee_x"], 0.02, p["knee_z"]),
             (s * p["ankle_x"], 0, p["ankle_z"])),
            (side + "Foot", side + "LowerLeg",
             (s * p["ankle_x"], 0, p["ankle_z"]),
             (s * p["ankle_x"], 0.20, max(0.02, p["ankle_z"] - 0.05))),
            (side + "Toes", side + "Foot",
             (s * p["ankle_x"], 0.20, max(0.02, p["ankle_z"] - 0.05)),
             (s * p["ankle_x"], 0.34, 0.02)),
        ]
    specs += [
        ("Prop_WeaponR", "RightHand",
         (p["wrist_x"], 0.02, p["wrist_z"]),
         (p["wrist_x"], 0.02, p["wrist_z"] - 0.55)),
        ("Prop_ShieldL", "LeftLowerArm",
         (-p["elbow_x"], 0, p["elbow_z"]),
         (-p["wrist_x"], 0, p["wrist_z"])),
    ]
    return specs


def create_armature(name, prop_key):
    p = PROPORTIONS[prop_key]
    arm_data = bpy.data.armatures.new(name + "Data")
    arm = bpy.data.objects.new(name, arm_data)
    bpy.context.collection.objects.link(arm)
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="EDIT")
    made = {}
    for bname, parent, head, tail in bone_specs(p):
        eb = arm_data.edit_bones.new(bname)
        eb.head = head
        eb.tail = tail
        eb.use_deform = True
        eb.use_connect = False
        if parent:
            eb.parent = made[parent]
        made[bname] = eb
    bpy.ops.object.mode_set(mode="OBJECT")
    for pb in arm.pose.bones:
        pb.rotation_mode = "QUATERNION"
    return arm


def rest_world_map(arm):
    # bone.matrix_local is already armature-space (ancestors
    # included); multiplying parents again double-transforms and
    # folds the torso -- the v17 first-pass bug.
    return {b.name: b.matrix_local.copy() for b in arm.data.bones}


def rot3(m):
    r = m.to_3x3()
    x = r.col[0].normalized()
    y = (r.col[1] - x * r.col[1].dot(x)).normalized()
    z = x.cross(y)
    return Matrix((x, y, z)).transposed()


def _mirror_bone(name):
    if "_L_" in name:
        return name.replace("_L_", "_R_")
    if "_R_" in name:
        return name.replace("_R_", "_L_")
    return name


def retarget_clip(src_arm, src_action, tgt_arm, slot, mirror,
                  out_frames, src_impact, out_impact, src_ref):
    """World-space delta retarget, rotation-only (in-place by
    construction), optionally time-warped around the impact.
    Deltas are taken against the source IDLE pose, not the source
    rest pose: the shells are authored arms-hanging, so idle must
    map to the target rest pose or every clip starts folded
    inward and part cores leave their authored positions."""
    src_rest = src_ref
    tgt_rest = rest_world_map(tgt_arm)
    order = [n for n, _p, _h, _t in bone_specs(PROPORTIONS["unit"])
             if n in SOURCE_MAP]
    refl = Matrix.Diagonal((-1.0, 1.0, 1.0)).to_3x3()
    last_key = {}
    act = bpy.data.actions.new(slot)
    act.use_fake_user = True
    tgt_arm.animation_data_create()
    tgt_arm.animation_data.action = act
    src_arm.animation_data_create()
    src_arm.animation_data.action = src_action
    f0 = int(math.floor(src_action.frame_range[0]))
    f1 = int(math.ceil(src_action.frame_range[1]))
    for f in range(f0, f1 + 1):
        bpy.context.scene.frame_set(f)
        bpy.context.view_layer.update()
        u = (f - f0) / max(1, f1 - f0)
        if src_impact is not None and out_impact is not None:
            if u <= src_impact:
                ou = u / src_impact * out_impact
            else:
                ou = out_impact + (u - src_impact) / (1.0 - src_impact) \
                    * (1.0 - out_impact)
        else:
            ou = u
        out_f = ou * out_frames
        world_rot = {}
        for t_name in order:
            s_name = SOURCE_MAP[t_name]
            if mirror:
                s_name = _mirror_bone(s_name)
            sb = src_arm.pose.bones[s_name]
            tb = tgt_arm.pose.bones[t_name]
            delta = rot3(sb.matrix) @ rot3(src_rest[s_name]).inverted()
            if mirror:
                delta = refl @ delta @ refl
            tw = delta @ rot3(tgt_rest[t_name])
            world_rot[t_name] = tw
            if tb.parent is None or tb.parent.name == "Root":
                parent_rot = rot3(tgt_rest["Root"])
                parent_rest = rot3(tgt_rest["Root"])
            elif tb.parent.name in world_rot:
                parent_rot = world_rot[tb.parent.name]
                parent_rest = rot3(tgt_rest[tb.parent.name])
            else:
                parent_rot = rot3(tgt_rest[tb.parent.name])
                parent_rest = parent_rot
            # pose world = parent_world @ (parent_rest^-1 @ rest) @ q
            pose_rot = rot3(tb.bone.matrix_local).inverted() \
                @ parent_rest @ parent_rot.inverted() @ tw
            q = pose_rot.to_quaternion()
            tb.rotation_quaternion = q
            prev = last_key.get(t_name)
            if prev is None or f == f1 or abs(prev.dot(q)) < 0.9992:
                tb.keyframe_insert("rotation_quaternion", frame=out_f)
                last_key[t_name] = q.copy()
    return act


def build_animation_library():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.render.fps = FPS
    bpy.ops.import_scene.gltf(filepath=os.path.join(MODELS, "hero.glb"))
    src_arm = next(o for o in bpy.data.objects if o.type == "ARMATURE")
    for o in list(bpy.data.objects):
        if o.type == "MESH":
            bpy.data.objects.remove(o, do_unlink=True)
    tgt = create_armature("EnemyRig", "unit")
    # Reference pose: first frame of the idle clip.
    idle_action = next(a for a in bpy.data.actions
                       if a.name == "UnarmedIdleAlert1"
                       or a.name.startswith("UnarmedIdleAlert1_"))
    src_arm.animation_data_create()
    src_arm.animation_data.action = idle_action
    bpy.context.scene.frame_set(int(idle_action.frame_range[0]))
    bpy.context.view_layer.update()
    src_ref = {b.name: rot3(src_arm.pose.bones[b.name].matrix)
               for b in src_arm.data.bones}
    # src_ref values are rotation matrices; wrap as Matrix for rot3()
    src_ref = {k: v.to_4x4() for k, v in src_ref.items()}
    made = []
    for slot, (src_name, mirror, frames, si, oi) in CLIPS.items():
        src_action = None
        for a in bpy.data.actions:
            if a.name == src_name or a.name.startswith(src_name + "_"):
                src_action = a
                break
        if src_action is None:
            raise RuntimeError("source clip missing: " + src_name)
        made.append(retarget_clip(src_arm, src_action, tgt, slot,
                                  mirror, frames, si, oi, src_ref))
        print("CLIP", slot, "<-", src_name, "mirror" if mirror else "")
    bpy.data.objects.remove(src_arm, do_unlink=True)
    for a in list(bpy.data.actions):
        if a not in made:
            bpy.data.actions.remove(a)
    tgt.animation_data.action = None
    bpy.ops.object.select_all(action="DESELECT")
    tgt.select_set(True)
    bpy.context.view_layer.objects.active = tgt
    out = os.path.join(MODELS, "enemy_anims.glb")
    bpy.ops.export_scene.gltf(
        filepath=out, export_format="GLB", use_selection=True,
        export_animation_mode="ACTIONS", export_animations=True,
        export_skins=True, export_apply=False, export_morph=False,
        export_lights=False, export_cameras=False)
    print("EXPORTED", out, "clips", len(made))


def _ancestor_part(obj):
    n = obj
    while n is not None:
        if n.name.split(".")[0] in ("Body", "Head", "ArmR", "ArmL", "Base"):
            return n.name.split(".")[0]
        n = n.parent
    return ""


def _bone_for(obj, part, center, p):
    name = obj.name.split(".")[0]
    low = name.lower()
    side = "Right" if center.x >= 0 else "Left"
    if low.startswith("corecoverl"):
        return "Prop_CoreCoverL"
    if low.startswith("corecoverr"):
        return "Prop_CoreCoverR"
    if "coverrib" in low:
        return "Prop_CoreCoverL" if center.x < 0 else "Prop_CoreCoverR"
    if low.startswith(("spear", "staff", "weapon")):
        return "Prop_WeaponR"
    if low.startswith("shield"):
        return "Prop_ShieldL"
    if low.startswith("cape"):
        return "Prop_Cape"
    if low.startswith(("robeskirt", "robehem", "robetip")) or low == "robe":
        return "Prop_Robe"
    if low.startswith(("orbit", "farrock", "runeshard")):
        return "Prop_Orbit"
    if part == "Base":
        return "Prop_Base"
    if part == "Head":
        return "Head"
    if part in ("ArmR", "ArmL"):
        if center.z > p["elbow_z"] + 0.02:
            return side + "UpperArm"
        if center.z > p["wrist_z"] + 0.14:
            return side + "LowerArm"
        return side + "Hand"
    # Body part: legs / hips / spine / chest / shoulders / head.
    if center.z > p["neck"] + 0.05 and abs(center.x) < p["shoulder_x"]:
        return "Head"
    if abs(center.x) > p["shoulder_x"] * 0.92 and center.z > p["chest"]:
        return side + "Shoulder"
    if center.z < p["hips"] - 0.12 and abs(center.x) > 0.07:
        if center.z > p["knee_z"] + 0.10:
            return side + "UpperLeg"
        if center.z > p["ankle_z"] + 0.10:
            return side + "LowerLeg"
        return side + "Foot"
    if center.z < p["spine"] - 0.05:
        return "Hips"
    if center.z < p["chest"] - 0.05:
        return "Spine"
    return "Chest"


def convert_model(model_id, prop_key):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.render.fps = FPS
    src = os.path.join(PARTS_DIR, model_id + ".glb")
    bpy.ops.import_scene.gltf(filepath=src)
    p = PROPORTIONS[prop_key]
    meshes = [o for o in bpy.data.objects if o.type == "MESH"]
    info = []
    for o in meshes:
        corners = [o.matrix_world @ Vector(c) for c in o.bound_box]
        center = sum(corners, Vector()) / len(corners)
        info.append((o, _ancestor_part(o), center, o.matrix_world.copy()))
    arm = create_armature("EnemyRig", prop_key)
    counts = {}
    for o, part, center, world in info:
        bone = _bone_for(o, part, center, p)
        counts[bone] = counts.get(bone, 0) + 1
        # Mesh node names must not collide with bone names
        # (Godot would rename the bone, e.g. Chest -> Chest_2,
        # breaking the shared animation tracks).
        if not o.name.split(".")[0].startswith(("CoreMesh", "CoreCover")):
            o.name = "Mesh_" + o.name
        vg = o.vertex_groups.new(name=bone)
        vg.add(list(range(len(o.data.vertices))), 1.0, "REPLACE")
        mod = o.modifiers.new("Armature", "ARMATURE")
        mod.object = arm
        # Keep cover ribs parented to their shutter plate so the
        # game's hinge swing carries them; everything else hangs
        # directly under the armature.
        if o.parent is None or o.parent.type != "MESH":
            o.parent = arm
            o.matrix_world = world
    # Join rigid pieces sharing a bone and material: fewer mesh
    # resources and draw calls, same shell. Core and shutters stay
    # separate so the game can find and hinge them.
    groups = {}
    for o, _part, _c, _w in info:
        if o.name.split(".")[0].startswith(("CoreMesh", "CoreCover")):
            continue
        bone = o.vertex_groups[0].name if o.vertex_groups else "Chest"
        mats = tuple(m.name.split(".")[0] if m else "" for m in o.data.materials)
        groups.setdefault((bone, mats), []).append(o)
    for (bone, mats), objs in groups.items():
        if len(objs) < 2:
            continue
        bpy.ops.object.select_all(action="DESELECT")
        for o in objs:
            o.select_set(True)
        bpy.context.view_layer.objects.active = objs[0]
        bpy.ops.object.join()
        objs[0].name = "Mesh_" + bone + "_" + (mats[0] if mats else "Mat")
    info = [(o, "", Vector(), Matrix()) for o in bpy.data.objects
            if o.type == "MESH"]
    for o in list(bpy.data.objects):
        if o is not arm and o.type != "MESH":
            bpy.data.objects.remove(o, do_unlink=True)
    bpy.ops.object.select_all(action="DESELECT")
    arm.select_set(True)
    for o, _part, _c, _w in info:
        o.select_set(True)
    bpy.context.view_layer.objects.active = arm
    out = os.path.join(MODELS, model_id + ".glb")
    bpy.ops.export_scene.gltf(
        filepath=out, export_format="GLB", use_selection=True,
        export_animations=False, export_skins=True,
        export_apply=False, export_morph=False,
        export_lights=False, export_cameras=False)
    print("EXPORTED", out, "meshes", len(info), "bones used",
          len(counts), sorted(counts.items()))


def main():
    os.makedirs(PARTS_DIR, exist_ok=True)
    be.OUT_DIR = PARTS_DIR
    be.main()
    build_animation_library()
    for model_id, prop_key in MODELS_TO_BUILD:
        convert_model(model_id, prop_key)
    print("ALL SKELETAL DONE ->", MODELS)


if __name__ == "__main__":
    main()
