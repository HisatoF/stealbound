class_name EnemyAnim
extends RefCounted
## Shared enemy skeleton + animation library (v17).
##
## Every enemy shell (Ignis / elite, Volt, Gravia, knight, imps,
## and any frame x core x pattern combination the factory makes)
## is bound to the SAME standard skeleton -- Godot
## SkeletonProfileHumanoid bone names, same hierarchy and rest
## directions, proportions varying per shell -- and posed by the
## SAME pruned clip library (models/enemy_anims.glb, built by
## tools/blender/build_enemy_skeletal.py). The clips are retargeted
## from the free packs already shipped for the hero: Explosive LLC
## RPG Animations GLB FREE (MIT) and Quaternius Universal Animation
## Library (CC0). They are in-place (rotation tracks only; gameplay
## moves the capsule) and time-warped so each attack's impact sits
## at IMPACT[slot] of the clip: play_impact() scales playback so
## the impact lands on the gameplay firing instant, which keeps
## every telegraph / timing ring honest.
##
## Mixamo intake: bone correspondence below; conversion tooling
## and the local-only drop folder are documented in
## docs/mixamo-import.md. No Mixamo data ships in this repo.

const BONES := [
	"Root", "Hips", "Spine", "Chest", "Neck", "Head",
	"LeftShoulder", "LeftUpperArm", "LeftLowerArm", "LeftHand",
	"RightShoulder", "RightUpperArm", "RightLowerArm", "RightHand",
	"LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "LeftToes",
	"RightUpperLeg", "RightLowerLeg", "RightFoot", "RightToes",
	"Prop_Base", "Prop_Robe", "Prop_Cape", "Prop_Orbit",
	"Prop_CoreCoverL", "Prop_CoreCoverR", "Prop_WeaponR", "Prop_ShieldL",
]

## Standard bone -> Mixamo bone (without the "mixamorig:" prefix
## variants are normalised by mixamo_to_standard()).
const STANDARD_TO_MIXAMO := {
	"Root": "mixamorig:Hips",
	"Hips": "mixamorig:Hips",
	"Spine": "mixamorig:Spine",
	"Chest": "mixamorig:Spine2",
	"Neck": "mixamorig:Neck",
	"Head": "mixamorig:Head",
	"LeftShoulder": "mixamorig:LeftShoulder",
	"LeftUpperArm": "mixamorig:LeftArm",
	"LeftLowerArm": "mixamorig:LeftForeArm",
	"LeftHand": "mixamorig:LeftHand",
	"RightShoulder": "mixamorig:RightShoulder",
	"RightUpperArm": "mixamorig:RightArm",
	"RightLowerArm": "mixamorig:RightForeArm",
	"RightHand": "mixamorig:RightHand",
	"LeftUpperLeg": "mixamorig:LeftUpLeg",
	"LeftLowerLeg": "mixamorig:LeftLeg",
	"LeftFoot": "mixamorig:LeftFoot",
	"LeftToes": "mixamorig:LeftToeBase",
	"RightUpperLeg": "mixamorig:RightUpLeg",
	"RightLowerLeg": "mixamorig:RightLeg",
	"RightFoot": "mixamorig:RightFoot",
	"RightToes": "mixamorig:RightToeBase",
}

const CLIPS := [
	"idle", "hover", "walk", "run", "slash", "slash_l", "sweep",
	"sweep_l", "thrust", "slam", "slam_l", "double_slam", "bash",
	"shove", "cast", "throw", "charge_windup", "charge", "leap",
	"hit", "stagger", "down", "getup", "roar", "death",
]

const LOOP_CLIPS := ["idle", "hover", "walk", "run", "charge", "stagger"]

## Fraction of the clip at which the blow / release lands.
const IMPACT := {
	"slash": 0.65, "slash_l": 0.65, "sweep": 0.65, "sweep_l": 0.65,
	"thrust": 0.65, "slam": 0.65, "slam_l": 0.65, "double_slam": 0.65,
	"bash": 0.60, "shove": 0.60, "cast": 0.80, "throw": 0.65,
	"charge_windup": 0.85, "leap": 0.55,
}

static var _library: AnimationLibrary
static var _library_tried := false

var player: AnimationPlayer
var slot := ""
var _lock_t := 0.0


static func mixamo_to_standard(bone_name: String) -> String:
	var n := bone_name
	for prefix in ["mixamorig:", "mixamorig", "MixamoRig:", "mixamo:"]:
		if n.begins_with(prefix):
			n = n.trim_prefix(prefix)
			break
	for std in STANDARD_TO_MIXAMO:
		var mix := String(STANDARD_TO_MIXAMO[std]).trim_prefix("mixamorig:")
		if mix == n and std != "Root":
			return std
	return ""


## A BoneMap from SkeletonProfileHumanoid onto the standard names,
## for Godot's own retargeting import path.
static func make_bone_map() -> BoneMap:
	var profile := SkeletonProfileHumanoid.new()
	var map := BoneMap.new()
	map.profile = profile
	for i in profile.get_bone_size():
		var pname := profile.get_bone_name(i)
		if BONES.has(pname):
			map.set_skeleton_bone_name(pname, pname)
	return map


static func library() -> AnimationLibrary:
	if _library != null or _library_tried:
		return _library
	_library_tried = true
	var path := "res://models/enemy_anims.glb"
	if not ResourceLoader.exists(path):
		return null
	var packed := load(path) as PackedScene
	if packed == null:
		return null
	var root := packed.instantiate()
	var ap := root.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if ap == null or not ap.has_animation_library(""):
		root.free()
		return null
	_library = ap.get_animation_library("")
	for clip in LOOP_CLIPS:
		if _library.has_animation(clip):
			_library.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	root.free()
	return _library


## Creates the AnimationPlayer for one enemy model root and wires
## the shared library. Tracks address EnemyRig/Skeleton3D:<bone>,
## which every enemy model carries. Returns null (caller falls
## back to code posing) when the library is unavailable.
static func attach(model_root: Node3D) -> EnemyAnim:
	var lib := library()
	if lib == null:
		return null
	var ap := AnimationPlayer.new()
	ap.name = "EnemyAnimationPlayer"
	ap.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_PHYSICS
	model_root.add_child(ap)
	ap.root_node = ap.get_path_to(model_root)
	ap.add_animation_library("", lib)
	var anim := EnemyAnim.new()
	anim.player = ap
	anim.play("idle", 0.0, 1.0, 0.0, true)
	return anim


## Scale clip amplitude toward the rest pose. Human-proportioned
## clips fold a colossus shell into its own base; heavy frames
## keep the same timing and direction at reduced amplitude, so
## the windup still reads without the armour collapsing.
static func apply_amplitude(skel: Skeleton3D, amp: float, torso_amp := -1.0) -> void:
	if skel == null:
		return
	if torso_amp < 0.0:
		torso_amp = amp
	for b in skel.get_bone_count():
		var name := skel.get_bone_name(b)
		var a := amp
		if name in ["Hips", "Spine", "Chest", "Neck", "Head"] \
				or name.contains("UpperLeg") or name.contains("LowerLeg") \
				or name.contains("Foot") or name.contains("Toes"):
			a = torso_amp
		elif name.begins_with("Prop_"):
			a = 1.0
		if a >= 0.999:
			continue
		var rest := skel.get_bone_rest(b).basis.get_rotation_quaternion()
		var pose := skel.get_bone_pose_rotation(b)
		skel.set_bone_pose_rotation(b, rest.slerp(pose, a))

## Moves a modelled node (core, shutter) out of the skinned mesh
## set onto a BoneAttachment3D, preserving its rest transform, so
## code can hinge / pulse it while the bone carries it.
static func extract_to_bone(skel: Skeleton3D, node: Node3D,
		bone_name: String) -> Node3D:
	if skel == null or node == null:
		return node
	var bone := skel.find_bone(bone_name)
	if bone < 0:
		return node
	var in_skel: Transform3D = skel.global_transform.affine_inverse() \
		* node.global_transform
	var attach := BoneAttachment3D.new()
	attach.name = "Attach_" + node.name
	skel.add_child(attach)
	attach.bone_name = bone_name
	attach.bone_idx = bone
	node.get_parent().remove_child(node)
	attach.add_child(node)
	node.transform = skel.get_bone_global_rest(bone).affine_inverse() * in_skel
	return node


## A BoneAttachment3D at a model-space position, for part cores
## and emitters that must ride a bone.
static func attachment_at(skel: Skeleton3D, bone_name: String,
		model_pos: Vector3, attach_name: String) -> BoneAttachment3D:
	var bone := skel.find_bone(bone_name)
	if bone < 0:
		return null
	var attach := BoneAttachment3D.new()
	attach.name = attach_name
	skel.add_child(attach)
	attach.bone_name = bone_name
	attach.bone_idx = bone
	var holder := Node3D.new()
	holder.name = "Holder"
	attach.add_child(holder)
	holder.transform = skel.get_bone_global_rest(bone).affine_inverse() \
		* Transform3D(Basis.IDENTITY, model_pos)
	return attach


func clip_length(clip: String) -> float:
	if player == null or not player.has_animation(clip):
		return 1.0
	return maxf(0.05, player.get_animation(clip).length)


func play(clip: String, blend := 0.12, speed := 1.0, lock := 0.0,
		force := false) -> void:
	if player == null or not player.has_animation(clip):
		return
	if not force and slot == clip and player.is_playing():
		player.speed_scale = speed
		return
	slot = clip
	player.speed_scale = speed
	player.play(clip, blend)
	_lock_t = maxf(_lock_t, lock)


## Plays an attack clip so its impact frame lands exactly
## `seconds_to_impact` from now (the gameplay firing instant).
func play_impact(clip: String, seconds_to_impact: float,
		blend := 0.08) -> void:
	var frac := float(IMPACT.get(clip, 0.65))
	var total := maxf(0.05, seconds_to_impact) / frac
	play(clip, blend, clip_length(clip) / total, total, true)


## Plays a clip stretched / compressed to a total duration.
func play_timed(clip: String, total: float, blend := 0.12,
		lock := -1.0) -> void:
	var t := maxf(0.05, total)
	play(clip, blend, clip_length(clip) / t, t if lock < 0.0 else lock, true)


## Per-frame driver: locked clips (attacks, casts, roars) run to
## their end; otherwise the desired locomotion / state clip takes
## over. Priority clips (stagger / down / death) interrupt locks.
func update(delta: float, desired: String, desired_speed := 1.0) -> void:
	_lock_t = maxf(0.0, _lock_t - delta)
	if desired == "":
		return
	var priority := desired in ["stagger", "down", "death"]
	if _lock_t > 0.0 and not priority:
		return
	if slot != desired or not player.is_playing():
		play(desired, 0.14, desired_speed, 0.0, priority)
	else:
		player.speed_scale = desired_speed


func current() -> String:
	return slot
