class_name Player
extends CharacterBody3D
## Player character: move / 3-stage combo / dodge roll (i-frames) /
## stolen skill. The body is a small node rig (hips, torso, head, arm
## pivots, leg pivots, cape) posed procedurally every frame with
## smoothed blending, so motion quality can be judged before real
## model assets exist.

signal hp_changed(current: float, maximum: float)
signal died
signal skill_used
signal swung(stage: int)                 ## a combo swing started
signal hit_connected(at: Vector3, heavy: bool)
signal hurt
## v11: every point of damage the player deals reports itself, so
## main can float a number whose colour says WHAT was hit (body /
## breakable part / brand detonation). Emitted after the damage is
## applied, so a killing blow is recognisable by the target's HP.
signal damage_dealt(amount: float, at: Vector3, kind: String, target_node: Node)
signal landed(strength: float)  ## v18: touchdown after a real fall (dust / weight)
signal lock_changed(target: Node3D, part_id: String)  ## v21 lock-on / part cycle

## v11: the last hit taken, and where it came from -- main turns
## the source position into the hurt-direction indicator.
var last_damage_taken := 0.0
var last_hurt_from := Vector3.ZERO
var has_hurt_from := false

const SPEED := 6.0
const DODGE_SPEED := 17.0
const DODGE_TIME := 0.22
const DODGE_COOLDOWN := 0.55
const ATTACK_RANGE := 2.5
const SKILL_DAMAGE := 26.0
const SKILL_SPEED := 21.0
const SKILL_TIME := 0.30
const SKILL_COOLDOWN := 1.1

## Stolen-skill behaviour table. Each dash is deliberately different:
## flame = balanced single hit + fire trail; nokoribi (rank II flame)
## = same dash, but the trail stays as damaging fire zones;
## lightning = much faster, shorter cooldown, hits everything passed.
const SKILL_SPECS := {
	"flame_dash": {"kind": "dash", "speed": 21.0, "time": 0.30, "damage": 26.0, "cooldown": 1.1,
		"color": Color(1.0, 0.45, 0.1), "trail": "fire", "multi": false, "element": "fire"},
	"flame_dash_2": {"kind": "dash", "speed": 21.0, "time": 0.30, "damage": 26.0, "cooldown": 1.1,
		"color": Color(1.0, 0.55, 0.15), "trail": "fire_zone", "multi": false, "element": "fire"},
	"lightning_dash": {"kind": "dash", "speed": 36.0, "time": 0.17, "damage": 20.0, "cooldown": 0.65,
		"color": Color(0.45, 0.9, 1.0), "trail": "spark", "multi": true, "element": "lightning"},
	# Gravity skills are NOT dashes: the player stays put and looses
	# an orb that drags enemies in, then bursts and throws them back.
	"gravity_orb": {"kind": "orb", "speed": 13.0, "time": 1.1, "damage": 30.0, "cooldown": 1.6,
		"color": Color(0.74, 0.36, 1.0), "radius": 3.2, "pull": 5.5, "element": "gravity"},
	"gravity_orb_2": {"kind": "orb", "speed": 14.0, "time": 1.35, "damage": 42.0, "cooldown": 1.5,
		"color": Color(0.86, 0.48, 1.0), "radius": 3.9, "pull": 7.5, "element": "gravity"},
	# STEP5 skills. "element" drives the brand synergy (proposal
	# ch.08): 刻印フレア brands what it touches; lightning-element
	# skills detonate brands for bonus damage.
	"brand_flare": {"kind": "dash", "speed": 21.0, "time": 0.30, "damage": 30.0, "cooldown": 1.3,
		"color": Color(1.0, 0.5, 0.08), "trail": "fire", "multi": false, "element": "brand"},
	"ignis_form": {"kind": "form", "damage": 0.0, "cooldown": 1.0,
		"color": Color(1.0, 0.42, 0.05), "element": "fire"},
	"lightning_lance": {"kind": "dash", "speed": 40.0, "time": 0.20, "damage": 34.0, "cooldown": 0.8,
		"color": Color(0.5, 0.92, 1.0), "trail": "spark", "multi": true, "element": "lightning"},
	"lightning_step": {"kind": "step", "damage": 24.0, "cooldown": 0.9,
		"color": Color(0.5, 0.92, 1.0), "element": "lightning"},
	"storm_judgment": {"kind": "judgment", "damage": 40.0, "cooldown": 2.2,
		"color": Color(0.55, 0.95, 1.0), "element": "lightning"},
	"anti_gravity_field": {"kind": "field", "damage": 9.0, "cooldown": 2.4,
		"color": Color(0.8, 0.45, 1.0), "element": "gravity"},
	"heaven_drop": {"kind": "drop", "damage": 55.0, "cooldown": 2.6,
		"color": Color(0.85, 0.55, 1.0), "element": "gravity"},
	# v20 mid-boss steals: same verbs, different trade-offs, so a
	# mid-boss route changes the build instead of duplicating it.
	"ember_step": {"kind": "dash", "speed": 18.0, "time": 0.36, "damage": 18.0, "cooldown": 0.9,
		"color": Color(1.0, 0.52, 0.14), "trail": "fire_zone", "multi": true, "element": "fire"},
	"ember_brand": {"kind": "dash", "speed": 20.0, "time": 0.30, "damage": 24.0, "cooldown": 1.15,
		"color": Color(1.0, 0.38, 0.10), "trail": "fire", "multi": false, "element": "brand"},
	"spark_hop": {"kind": "step", "damage": 16.0, "cooldown": 0.65,
		"color": Color(0.55, 0.92, 1.0), "element": "lightning"},
	"thunder_chain": {"kind": "judgment", "damage": 28.0, "cooldown": 1.7,
		"color": Color(0.50, 0.90, 1.0), "element": "lightning"},
	# v22 sovereign steals: a ward and a stolen sky, not dashes.
	"void_ward": {"kind": "ward", "damage": 18.0, "cooldown": 3.0,
		"color": Color(0.80, 0.50, 1.0), "element": "gravity"},
	"stolen_sky": {"kind": "sky", "damage": 46.0, "cooldown": 2.6,
		"color": Color(0.88, 0.58, 1.0), "element": "gravity"},
}
const GRAVITY := 24.0
const JUMP_VELOCITY := 9.0
const FLIP_CEILING := 3.4  ## where the "floor" is while Gravia's flip lasts
const BRAND_TIME := 12.0
const BRAND_BURST := 30.0
const FORM_TIME := 12.0
const ARENA_RADIUS := 15.5
const HURT_TIME := 0.22

## Combo table: duration / hit moment / damage / lunge speed per stage.
const COMBO_DUR := [0.34, 0.34, 0.52]
const COMBO_HIT_AT := [0.16, 0.16, 0.27]
const COMBO_DMG := [10.0, 12.0, 20.0]
const COMBO_LUNGE := [3.1, 3.1, 6.4]

## Build (proposal ch.08): stolen skills are OWNED forever (for
## this run), but only EQUIPPED ones -- at most four -- can fire.
const MAX_EQUIP := 4

var max_hp := 100.0
var hp := 100.0
var input_enabled := false
var has_skill := false  ## True once any skill has been stolen.
var skill_ids: Array = []  ## OWNED skills (所持), in acquisition order. Never shrinks mid-run.
var equipped_ids: Array = []  ## EQUIPPED skills (装備): the Q/E/R/F slots, in slot order.
var fresh_ids: Array = []  ## Stolen since the build screen last closed (新着).
var current_skill := ""  ## Skill id of the dash in progress.
var touch_move := Vector2.ZERO  ## Set by HUD virtual joystick.
var arena_center := Vector3.ZERO
## v18 road travel: while true the player clamps to the ruin corridor
## (MeshKit.clamp_player_to_road) instead of the arena disc. Main
## flips this off when the boss fight starts; gate_open widens the
## corridor through the boss gate doorway.
var travel_mode := false
var gate_open := false
var _fall_speed := 0.0  ## fastest downward speed of the current fall

# Active dash parameters (resolved from SKILL_SPECS at dash start).
var _dash_speed := SKILL_SPEED
var _dash_damage := SKILL_DAMAGE
var _dash_trail := "fire"
var _dash_color := Color(1.0, 0.45, 0.1)
var _dash_multi := false
var _dash_hit_set: Dictionary = {}
var _zones: Array = []  ## lingering fire zones {node, life, tick}
var _orbs: Array = []  ## gravity orbs in flight {node, t, dir, spec}

var _dodge_timer := 0.0
var _dodge_cooldown := 0.0
var _skill_timer := 0.0
var _skill_cooldown := 0.0

# STEP5: vertical motion (jump / air attacks / gravity flip), brands,
# the Ignis form, the anti-gravity field and the heaven drop.
var gravity_flip := false  ## set by main while the boss's flip lasts
var _vy := 0.0
var _on_ceiling := false
var _coyote := 0.0  ## grace window after leaving the ground
var _dash_element := ""
var _brands: Dictionary = {}  ## instance_id -> {node, visual, t}
var _form_t := 0.0
var _form_cast_alt := false  ## v15: form recasts alternate pillar / breath
var _form_aura: GPUParticles3D
var _form_shell: Node3D  ## v19 dedicated Ignis shell (models/ignis.glb)
var _form_skel: Skeleton3D
var _form_anim: EnemyAnim
var _form_last_combo := 0
var _fields: Array = []  ## [{node, t, tick, spec}]
var _drop_phase := ""  ## "" / "rise" / "slam"
var _drop_t := 0.0
var _drop_target := Vector3.ZERO
var _trail_timer := 0.0
var _facing := 0.0  ## yaw radians
var last_dodge_start_msec := -100000
var _skill_hit_done := false
var _hurt_t := 0.0
var _planar_speed := 0.0

# Combo state.
var _lock_target: Node3D = null  ## v21 lock-on target (hostile group)
var _lock_part_id := ""  ## "" = body, otherwise a breakable part id
var _strong_t := -1.0  ## v21 strong attack clock; -1 = inactive
var _strong_hit_done := false
const STRONG_DUR := 0.62
const STRONG_HIT_AT := 0.34
const STRONG_DMG := 30.0
const STRONG_RANGE := 3.05
var _combo_stage := 0  ## 0 = not attacking, 1..3 = swing stage
var _combo_t := 0.0
var _combo_queued := false
var _combo_hit_done := false
var _attack_end_cooldown := 0.0

# Rig nodes.
var _rig: Node3D
var _hips: Node3D
var _torso: Node3D
var _head: Node3D
var _arm_r: Node3D
var _arm_l: Node3D
var _leg_l: Node3D
var _leg_r: Node3D
var _cape: Node3D
var _torso_mat: StandardMaterial3D
var _torso_base_color := Color(0.28, 0.35, 0.52)  ## captured at build; the hurt flash restores this
var _hand: Node3D  ## primitive-path sword anchor (trail fallback)
var _sword_base: Node3D  ## model-path trail markers (in ArmR)
var _sword_tip: Node3D
var _glow_mats: Array = []  ## [{mat, emission, albedo, energy}] cyan accents
var _accent_light: OmniLight3D
var _ignite_col := Color(0.05, 0.8, 0.95)
var _ignite_t := 0.0  ## seconds of steal-ignition left
var _trail_mi: MeshInstance3D
var _trail_pts: Array = []  ## sword-trail samples {base, tip, age}
const TRAIL_LIFE := 0.20

# Smoothed pose values.
var _p_torso := Vector3.ZERO
var _p_head := Vector3.ZERO
var _p_arm_r := Vector3(0.15, 0, -0.12)
var _p_arm_l := Vector3(0.15, 0, 0.12)
var _p_leg_l := 0.0
var _p_leg_r := 0.0
var _p_hips_y := 0.92
var _p_cape := 0.35

var _run_phase := 0.0
var _time := 0.0
var _ghost_timer := 0.0
var _ghosts: Array = []  ## [{node, life}]
var _trail_parts: Array = []  ## [{node, life}]

## Pooled short-lived FX (v9 commonisation): dash trail pieces,
## dodge ghosts and fire zones recycle hidden nodes instead of an
## alloc/free per spawn. Sizes, colours and lifetimes are unchanged;
## ghosts/zones keep a private material each (their alpha animates),
## trail pieces share meshes and cache one material per dash kind.
var _trail_pool: Array = []
var _trail_mesh_spark: BoxMesh
var _trail_mesh_cube: BoxMesh
var _trail_mat_cache: Dictionary = {}
var _ghost_pool: Array = []
var _ghost_mesh: CapsuleMesh
var _zone_pool: Array = []
var _zone_mesh: CylinderMesh

# Skeletal hero (v16): models/hero.glb -- one skinned figure on the
# Explosive LLC skeleton, presented by a code-built AnimationTree.
# Gameplay (movement, hit timing, conditions) stays code-driven
# exactly as before; the tree is the presentation layer that syncs
# clips to the gameplay state. When the GLB is missing the older
# part-model / primitive paths below remain as fallbacks.
var _skeletal := false
var _skel: Skeleton3D
var _anim_tree: AnimationTree
var _anim_playback: AnimationNodeStateMachinePlayback
var _hand_bone := -1
var _cape_bone := -1
var _hand_rest_inv := Transform3D.IDENTITY
var _sword_base_s := Vector3.ZERO  ## blade base point, skeleton space, rigid to B_R_Hand
var _sword_tip_s := Vector3.ZERO   ## blade tip point, skeleton space
var _prev_tip := Vector3.ZERO      ## last sampled tip (trail speed gate)
var _cast_t := 0.0
var _ward_t := 0.0  ## v22 void ward: invincible + contact repel       ## presentation timer: cast pose after an instant-cast skill
var _jump_anim_t := 0.0  ## presentation timer: jump clip just after leaving the ground
var _dodge_anim_t := 0.0 ## presentation timer: lets the roll clip outlive the i-frames

var _anim_target := ""  ## last state travel() was issued for

func _ready() -> void:
	add_to_group("player")
	_build_body()
	if _torso_mat != null:
		_torso_base_color = _torso_mat.albedo_color
	hp = max_hp
	# Ignis Form aura: a crown of flame that only burns while formed.
	_form_aura = GPUParticles3D.new()
	_form_aura.amount = 26
	_form_aura.lifetime = 0.7
	_form_aura.emitting = false
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 28.0
	pm.initial_velocity_min = 1.6
	pm.initial_velocity_max = 2.8
	pm.gravity = Vector3(0, 2.0, 0)
	pm.scale_min = 0.6
	pm.scale_max = 1.3
	_form_aura.process_material = pm
	var bm := BoxMesh.new()
	bm.size = Vector3(0.09, 0.16, 0.09)
	var bmat := StandardMaterial3D.new()
	bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bmat.albedo_color = Color(1.0, 0.5, 0.1)
	bmat.emission_enabled = true
	bmat.emission = Color(1.0, 0.45, 0.08)
	bmat.emission_energy_multiplier = 3.0
	bm.material = bmat
	_form_aura.draw_pass_1 = bm
	_form_aura.position.y = 0.7
	add_child(_form_aura)
	_build_form_shell()

## Ignis Form shell (v19): the stolen colossus worn as a real
## model, not a scaled hero. The Ignis shell (furnace mouth,
## red-hot armour, chimneys, chest core) is bound to the standard
## enemy skeleton and posed by the shared clip library, driven
## from the same gameplay state as the hero clips. Gameplay --
## damage, timing, duration, conditions -- is untouched; if the
## model is missing the old scaled-hero presentation remains.
func _build_form_shell() -> void:
	var path := "res://models/ignis.glb"
	if not ResourceLoader.exists(path):
		return
	var packed := load(path) as PackedScene
	if packed == null:
		return
	var root := packed.instantiate() as Node3D
	if root == null:
		return
	var skel := root.find_child("Skeleton3D", true, false) as Skeleton3D
	if skel == null:
		root.free()
		return
	root.name = "IgnisFormShell"
	root.scale = Vector3.ONE * 0.58
	root.visible = false
	add_child(root)
	var stone_mat := TexLib.pbr("stone", Color(0.30, 0.28, 0.34), 0.0, 1.0, 0.9).duplicate() as StandardMaterial3D
	var dark_mat := TexLib.pbr("stone", Color(0.16, 0.15, 0.20), 0.0, 1.0, 0.8).duplicate() as StandardMaterial3D
	var metal_mat := TexLib.pbr("metal", Color(0.45, 0.40, 0.42)).duplicate() as StandardMaterial3D
	var hot_mat := TexLib.pbr("metal", Color(0.62, 0.20, 0.08)).duplicate() as StandardMaterial3D
	hot_mat.emission_enabled = true
	hot_mat.emission = Color(1.0, 0.24, 0.02)
	hot_mat.emission_energy_multiplier = 1.9
	MeshKit.add_rim(stone_mat, Color(0.55, 0.62, 0.92), 0.32)
	MeshKit.add_rim(metal_mat, Color(1.0, 0.55, 0.25), 0.36)
	var mats := {
		"stone": stone_mat, "dark": dark_mat, "metal": metal_mat,
		"hot": hot_mat, "cloth": dark_mat, "leather": dark_mat,
		"core": MeshKit.glow_mat(Color(1.0, 0.42, 0.06), 3.2, 0.4),
		"eye": MeshKit.glow_mat(Color(1.0, 0.30, 0.03), 3.2, 0.4),
		"glow": MeshKit.glow_mat(Color(1.0, 0.45, 0.08), 2.8, 0.4),
	}
	MeshKit.map_materials(root, mats)
	_form_shell = root
	_form_skel = skel
	_form_anim = EnemyAnim.attach(root)

func _begin_form() -> void:
	_form_t = FORM_TIME
	_form_aura.emitting = true
	_form_last_combo = 0
	if _form_shell != null:
		_form_shell.visible = true
		_rig.visible = false
		if _form_anim != null:
			_form_anim.play("roar", 0.08, 1.15, 0.55, true)

## Test hooks (v19).
func form_shell_visible() -> bool:
	return _form_shell != null and _form_shell.visible and not _rig.visible

func form_shell_clip() -> String:
	return _form_anim.current() if _form_anim != null else ""

# ---------------------------------------------------------------- rig build

func _build_body() -> void:
	var col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.42
	cap.height = 1.5
	col.shape = cap
	col.position.y = 0.75
	add_child(col)

	# Ground marker: a soft cyan disc + bright rim under the feet, so the
	# player can be located at a glance even on dark stone / small screens.
	var marker := MeshInstance3D.new()
	var mm := QuadMesh.new()
	mm.size = Vector2(1.24, 1.24)
	mm.orientation = PlaneMesh.FACE_Y
	marker.mesh = mm
	marker.material_override = MeshKit.telegraph_mat(Color(0.25, 0.9, 1.0), 0.55)
	marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	marker.position.y = 0.09  # above the arena disc's top surface (0.06)
	add_child(marker)
	var edge_mat := StandardMaterial3D.new()
	edge_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	edge_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	edge_mat.albedo_color = Color(0.3, 0.95, 1.0, 0.85)
	var edge := MeshInstance3D.new()
	var em := TorusMesh.new()
	em.inner_radius = 0.56
	em.outer_radius = 0.64
	em.rings = 48
	em.ring_segments = 6
	edge.mesh = em
	edge.scale.y = 0.12
	edge.material_override = edge_mat
	edge.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	edge.position.y = 0.09
	add_child(edge)
	# A gentle personal light lifts the hero and the stone around him.
	_accent_light = OmniLight3D.new()
	_accent_light.light_color = Color(0.7, 0.85, 1.0)
	_accent_light.light_energy = 0.75
	_accent_light.omni_range = 6.5
	_accent_light.position.y = 2.3
	add_child(_accent_light)

	_rig = Node3D.new()
	add_child(_rig)
	_hips = Node3D.new()
	_hips.position.y = 0.92
	_rig.add_child(_hips)

	# Rig pivots first; the visible body is then either the
	# Blender-built model (models/player.glb, v8) hung on these
	# pivots, or the primitive build as a fallback.
	for side in [-1.0, 1.0]:
		var pivot := Node3D.new()
		pivot.position = Vector3(0.17 * side, 0.02, 0)
		_hips.add_child(pivot)
		if side < 0.0:
			_leg_l = pivot
		else:
			_leg_r = pivot
	_torso = Node3D.new()
	_torso.position.y = 0.06
	_hips.add_child(_torso)
	_head = Node3D.new()
	_head.position.y = 1.04
	_torso.add_child(_head)
	for side in [-1.0, 1.0]:
		var pivot := Node3D.new()
		pivot.position = Vector3(0.47 * side, 0.84, 0)
		_torso.add_child(pivot)
		if side < 0.0:
			_arm_l = pivot
		else:
			_arm_r = pivot
	if not _attach_skeletal():
		if not _attach_model():
			_build_primitives()
	# v21 signature silhouette: hood peak, split cape, pauldrons and
	# the cyan back sigil, readable from the play camera behind him.
	SilhouetteKit.hero_back(_rig)
	_build_sword_trail()

## The pre-v8 primitive body, kept as the fallback when the model
## file is missing. Poses identically -- same pivots, same cape.
func _build_primitives() -> void:
	var armor := MeshKit.std_mat(Color(0.24, 0.31, 0.47), 0.45)
	var armor_dark := MeshKit.std_mat(Color(0.15, 0.19, 0.30), 0.6)
	var cyan := MeshKit.lit_mat(Color(0.1, 0.9, 1.0), 0.3, Color(0.05, 0.8, 0.95), 3.4)
	_glow_mats = [{"mat": cyan, "emission": cyan.emission, "albedo": cyan.albedo_color,
		"energy": cyan.emission_energy_multiplier}]

	# Legs on hip pivots.
	for pair in [[_leg_l, -1.0], [_leg_r, 1.0]]:
		var pivot := pair[0] as Node3D
		MeshKit.box(pivot, Vector3(0.22, 0.9, 0.24), Vector3(0, -0.45, 0), armor_dark)
		MeshKit.box(pivot, Vector3(0.24, 0.14, 0.34), Vector3(0, -0.88, -0.04), armor)

	_torso_mat = MeshKit.std_mat(Color(0.28, 0.35, 0.52), 0.42)
	var torso_mesh := MeshInstance3D.new()
	var cap_mesh := CapsuleMesh.new()
	cap_mesh.radius = 0.34
	cap_mesh.height = 0.98
	torso_mesh.mesh = cap_mesh
	torso_mesh.material_override = _torso_mat
	torso_mesh.position.y = 0.48
	_torso.add_child(torso_mesh)
	# Glowing chest slit (the hero's cyan accent).
	MeshKit.box(_torso, Vector3(0.3, 0.07, 0.05), Vector3(0, 0.62, -0.31), cyan)
	# Cape behind the back.
	_cape = MeshKit.box(_torso, Vector3(0.78, 1.22, 0.07), Vector3(0, 0.22, 0.31), MeshKit.std_mat(Color(0.11, 0.14, 0.24), 0.9))
	_cape.rotation.x = 0.35

	# Head on its (pre-built) pivot.
	var head_mesh := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.24
	sphere.height = 0.48
	head_mesh.mesh = sphere
	head_mesh.material_override = armor_dark
	head_mesh.position.y = 0.14
	_head.add_child(head_mesh)
	MeshKit.box(_head, Vector3(0.3, 0.06, 0.05), Vector3(0, 0.16, -0.21), cyan)  # visor
	# Hood: a dark shell over the head with a point leaning back, so
	# the silhouette reads as the hooded figure of the key visual and
	# the visor glows out from under the brim.
	var hood_mat := MeshKit.std_mat(Color(0.08, 0.09, 0.15), 0.95)
	var hood := MeshInstance3D.new()
	var hs := SphereMesh.new()
	hs.radius = 0.27
	hs.height = 0.54
	hood.mesh = hs
	hood.material_override = hood_mat
	hood.position = Vector3(0, 0.19, 0.05)
	hood.scale = Vector3(1.08, 1.12, 1.08)
	_head.add_child(hood)
	var hood_tip := MeshInstance3D.new()
	var htm := CylinderMesh.new()
	htm.top_radius = 0.0
	htm.bottom_radius = 0.15
	htm.height = 0.32
	hood_tip.mesh = htm
	hood_tip.material_override = hood_mat
	hood_tip.position = Vector3(0, 0.47, 0.13)
	hood_tip.rotation.x = 0.45
	_head.add_child(hood_tip)

	# Arms on their (pre-built) shoulder pivots.
	for pair in [[_arm_l, -1.0], [_arm_r, 1.0]]:
		var pivot := pair[0] as Node3D
		MeshKit.box(pivot, Vector3(0.19, 0.62, 0.19), Vector3(0, -0.28, 0), armor)
		MeshKit.box(pivot, Vector3(0.21, 0.16, 0.21), Vector3(0, 0.02, 0), armor_dark)  # pauldron

	# Sword in the right hand.
	var hand := Node3D.new()
	hand.position = Vector3(0, -0.58, 0)
	_arm_r.add_child(hand)
	_hand = hand
	var sword_mat := MeshKit.std_mat(Color(0.85, 0.9, 0.95), 0.22)
	sword_mat.metallic = 0.75
	var sword := MeshInstance3D.new()
	var sm := BoxMesh.new()
	sm.size = Vector3(0.07, 0.07, 1.05)
	sword.mesh = sm
	sword.material_override = sword_mat
	sword.position = Vector3(0, 0, -0.5)
	hand.add_child(sword)
	MeshKit.box(hand, Vector3(0.2, 0.05, 0.05), Vector3(0, 0, 0.04), cyan)  # guard glow

## Loads models/hero.glb (tools/blender/build_hero_skeletal.py):
## the hooded hero as ONE skinned figure -- Explosive LLC's RPG
## skeleton and clips (MIT) with Quaternius's sword / spell clips
## retargeted on top (CC0) -- and builds the AnimationTree that
## presents the gameplay state. The identity is the same as the
## part model's: hood, cape, cyan glow at visor / chest / sword.
## Gameplay stays code-driven; the tree only poses the body.
func _attach_skeletal() -> bool:
	var path := "res://models/hero.glb"
	if not ResourceLoader.exists(path):
		return false
	var packed := load(path) as PackedScene
	if packed == null:
		return false
	var root := packed.instantiate() as Node3D
	if root == null:
		return false
	var skel := root.find_child("Skeleton3D", true, false) as Skeleton3D
	var ap := root.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if skel == null or ap == null:
		root.free()
		return false
	_rig.add_child(root)
	_skel = skel
	# Same PBR mapping as the part-model path.
	var armor_mat := TexLib.pbr("metal", Color(0.60, 0.66, 0.80)).duplicate() as StandardMaterial3D
	_torso_mat = armor_mat  # the hurt flash tints the armour
	var dark_mat := TexLib.pbr("stone", Color(0.40, 0.43, 0.53), 0.0, 1.0, 0.7).duplicate() as StandardMaterial3D
	var stone_mat := TexLib.pbr("stone", Color(0.55, 0.57, 0.66), 0.0, 1.0, 0.8).duplicate() as StandardMaterial3D
	var cloth_mat := TexLib.pbr("cloth", Color(0.15, 0.21, 0.44)).duplicate() as StandardMaterial3D
	var leather_mat := TexLib.pbr("leather", Color(0.95, 0.78, 0.60)).duplicate() as StandardMaterial3D
	var glow_mat := MeshKit.lit_mat(Color(0.1, 0.9, 1.0), 0.3, Color(0.05, 0.8, 0.95), 3.4)
	var gem_mat := MeshKit.lit_mat(Color(0.1, 0.9, 1.0), 0.3, Color(0.05, 0.8, 0.95), 2.6)
	_glow_mats = [
		{"mat": glow_mat, "emission": glow_mat.emission, "albedo": glow_mat.albedo_color, "energy": 3.4},
		{"mat": gem_mat, "emission": gem_mat.emission, "albedo": gem_mat.albedo_color, "energy": 2.6},
	]
	# v19 silhouette: moonlit rim on armour/cloth, cyan only in the glow.
	MeshKit.add_rim(armor_mat, Color(0.55, 0.72, 1.0), 0.38)
	MeshKit.add_rim(cloth_mat, Color(0.35, 0.55, 0.95), 0.18)
	MeshKit.add_rim(dark_mat, Color(0.45, 0.60, 0.90), 0.26)
	var mats := {"metal": armor_mat, "dark": dark_mat, "stone": stone_mat,
		"cloth": cloth_mat, "leather": leather_mat, "glow": glow_mat, "core": gem_mat}
	MeshKit.map_materials(root, mats)
	# Locomotion and the fall loop; every other clip plays once and
	# the state machine (or the driver) moves on.
	for lname in ["UnarmedIdle", "UnarmedRunForward", "UnarmedSprint", "UnarmedFall"]:
		var a := ap.get_animation(lname)
		if a != null:
			a.loop_mode = Animation.LOOP_LINEAR
	# Sword-trail landmarks, rigid to the right-hand bone: the
	# blade's bind AABB sits 10.6 (base) to 107 (tip) skeleton
	# units ahead of the hand origin along -Z (measured in-engine).
	_hand_bone = skel.find_bone("B_R_Hand")
	_cape_bone = skel.find_bone("Cape")
	if _hand_bone >= 0:
		var rest := skel.get_bone_global_rest(_hand_bone)
		_hand_rest_inv = rest.affine_inverse()
		_sword_base_s = rest.origin + Vector3(0, 0, -10.6)
		_sword_tip_s = rest.origin + Vector3(0, 0, -107.0)
	_build_anim_tree(ap)
	_skeletal = true
	return true

func _clip_node(clip: String) -> AnimationNodeAnimation:
	var n := AnimationNodeAnimation.new()
	n.animation = clip
	return n

## A state that plays one clip at a fixed speed (the sword clips
## are authored far slower than the gameplay swings they present).
## In Godot 4 the TimeScale factor is an AnimationTree parameter,
## not a node property: _build_anim_tree sets parameters/<state>/
## speed/scale after the tree exists.
func _timed_state(clip: String) -> AnimationNodeBlendTree:
	var bt := AnimationNodeBlendTree.new()
	bt.add_node("anim", _clip_node(clip), Vector2(-220, 0))
	bt.add_node("speed", AnimationNodeTimeScale.new(), Vector2(0, 0))
	bt.connect_node("speed", 0, "anim")
	bt.connect_node("output", 0, "speed")
	return bt

## One graph edge. The machine is driven with travel(), not
## advance conditions: in headless Godot 4.6.1 verification,
## condition AND expression transitions never advanced (even an
## always-true expression sat still), while travel() crossed the
## same edges reliably -- so the edges carry only their crossfade
## and the driver issues travel() calls. (The cond argument is
## kept at call sites as documentation of intent.)
func _sm_cond(sm: AnimationNodeStateMachine, from: String, to: String, _cond: String, xfade := 0.12) -> void:
	var t := AnimationNodeStateMachineTransition.new()
	t.advance_mode = AnimationNodeStateMachineTransition.ADVANCE_MODE_ENABLED
	t.switch_mode = AnimationNodeStateMachineTransition.SWITCH_MODE_IMMEDIATE
	t.xfade_time = xfade
	sm.add_transition(from, to, t)

## The presentation state machine. Locomotion is the hub (an
## idle<->run blend space driven by planar speed); every other
## state is a clip the driver reaches with travel(). Direct edges
## for the snappy paths (combo chains, dodge cancels) are added
## before the hub returns so travel prefers them when both apply.
func _build_anim_tree(ap: AnimationPlayer) -> void:
	var sm := AnimationNodeStateMachine.new()
	var loco := AnimationNodeBlendSpace1D.new()
	loco.min_space = 0.0
	loco.max_space = 6.5
	loco.sync = true
	loco.add_blend_point(_clip_node("UnarmedIdle"), 0.0)
	loco.add_blend_point(_clip_node("UnarmedRunForward"), 6.0)
	sm.add_node("Locomotion", loco, Vector2(0, 0))
	sm.add_node("Attack1", _timed_state("SwordAttack"), Vector2(300, -160))
	sm.add_node("Attack2", _timed_state("SwordAttackM"), Vector2(560, -160))
	sm.add_node("Attack3", _timed_state("SwordAttack"), Vector2(820, -160))
	sm.add_node("Dodge", _timed_state("UnarmedRollForward"), Vector2(300, 160))
	sm.add_node("Dash", _clip_node("UnarmedSprint"), Vector2(560, 160))
	sm.add_node("Cast", _clip_node("SpellShoot"), Vector2(820, 160))
	sm.add_node("Jump", _clip_node("UnarmedJump"), Vector2(300, 340))
	sm.add_node("Fall", _clip_node("UnarmedFall"), Vector2(560, 340))
	sm.add_node("Hurt", _clip_node("UnarmedGetHitF1"), Vector2(820, 340))
	sm.add_node("Death", _clip_node("UnarmedDeath1"), Vector2(1080, 0))
	var start_t := AnimationNodeStateMachineTransition.new()
	# AUTO, not ENABLED-with-no-condition: an enabled transition
	# whose condition name is empty never advances (measured: the
	# machine sat on "Start" forever), while AUTO leaves the
	# pseudo-node on the first process tick.
	start_t.advance_mode = AnimationNodeStateMachineTransition.ADVANCE_MODE_AUTO
	sm.add_transition("Start", "Locomotion", start_t)
	# Combo chains and cancels first: they outrank hub returns.
	_sm_cond(sm, "Attack1", "Attack2", "go_attack2", 0.06)
	_sm_cond(sm, "Attack2", "Attack3", "go_attack3", 0.06)
	_sm_cond(sm, "Attack2", "Attack1", "go_attack1", 0.06)
	_sm_cond(sm, "Attack3", "Attack1", "go_attack1", 0.06)
	_sm_cond(sm, "Attack3", "Attack2", "go_attack2", 0.06)
	for a in ["Attack1", "Attack2", "Attack3"]:
		_sm_cond(sm, a, "Dodge", "go_dodge", 0.05)
		_sm_cond(sm, a, "Cast", "go_cast", 0.08)
		_sm_cond(sm, a, "Dash", "go_dash", 0.08)
		_sm_cond(sm, a, "Jump", "go_jump", 0.08)
		_sm_cond(sm, a, "Fall", "go_fall", 0.10)
		_sm_cond(sm, a, "Death", "go_death", 0.08)
		_sm_cond(sm, a, "Locomotion", "go_locomotion", 0.10)
	_sm_cond(sm, "Dodge", "Attack1", "go_attack1", 0.05)
	_sm_cond(sm, "Dodge", "Fall", "go_fall", 0.10)
	_sm_cond(sm, "Dodge", "Death", "go_death", 0.08)
	_sm_cond(sm, "Dodge", "Locomotion", "go_locomotion", 0.08)
	# Hub out-edges.
	_sm_cond(sm, "Locomotion", "Attack1", "go_attack1", 0.06)
	_sm_cond(sm, "Locomotion", "Attack2", "go_attack2", 0.06)
	_sm_cond(sm, "Locomotion", "Attack3", "go_attack3", 0.06)
	_sm_cond(sm, "Locomotion", "Dodge", "go_dodge", 0.05)
	_sm_cond(sm, "Locomotion", "Dash", "go_dash", 0.08)
	_sm_cond(sm, "Locomotion", "Cast", "go_cast", 0.08)
	_sm_cond(sm, "Locomotion", "Jump", "go_jump", 0.08)
	_sm_cond(sm, "Locomotion", "Fall", "go_fall", 0.10)
	_sm_cond(sm, "Locomotion", "Hurt", "go_hurt", 0.05)
	_sm_cond(sm, "Locomotion", "Death", "go_death", 0.10)
	# Dash / cast / air / hurt returns and interrupts.
	_sm_cond(sm, "Dash", "Death", "go_death", 0.08)
	_sm_cond(sm, "Dash", "Locomotion", "go_locomotion", 0.10)
	_sm_cond(sm, "Cast", "Fall", "go_fall", 0.10)
	_sm_cond(sm, "Cast", "Death", "go_death", 0.08)
	_sm_cond(sm, "Cast", "Locomotion", "go_locomotion", 0.10)
	_sm_cond(sm, "Jump", "Fall", "go_fall", 0.08)
	_sm_cond(sm, "Jump", "Attack1", "go_attack1", 0.06)
	_sm_cond(sm, "Jump", "Attack2", "go_attack2", 0.06)
	_sm_cond(sm, "Jump", "Attack3", "go_attack3", 0.06)
	_sm_cond(sm, "Jump", "Hurt", "go_hurt", 0.05)
	_sm_cond(sm, "Jump", "Death", "go_death", 0.08)
	_sm_cond(sm, "Jump", "Locomotion", "go_locomotion", 0.08)
	_sm_cond(sm, "Fall", "Locomotion", "go_locomotion", 0.08)
	_sm_cond(sm, "Fall", "Attack1", "go_attack1", 0.06)
	_sm_cond(sm, "Fall", "Attack2", "go_attack2", 0.06)
	_sm_cond(sm, "Fall", "Attack3", "go_attack3", 0.06)
	_sm_cond(sm, "Fall", "Dodge", "go_dodge", 0.05)
	_sm_cond(sm, "Fall", "Hurt", "go_hurt", 0.05)
	_sm_cond(sm, "Fall", "Death", "go_death", 0.08)
	_sm_cond(sm, "Hurt", "Death", "go_death", 0.08)
	_sm_cond(sm, "Hurt", "Locomotion", "go_locomotion", 0.08)
	_sm_cond(sm, "Death", "Locomotion", "go_locomotion", 0.20)
	_anim_tree = AnimationTree.new()
	_anim_tree.tree_root = sm
	add_child(_anim_tree)
	# The anim_player path must be resolved FROM THE TREE (a
	# child of the player): resolving it from the player made the
	# path one level short, the tree never found its player, and
	# the graph travelled states while the skeleton sat in its
	# bind pose (measured: bone poses frozen at identity).
	_anim_tree.anim_player = _anim_tree.get_path_to(ap)
	_anim_tree.active = true
	_anim_playback = _anim_tree.get("parameters/playback")
	# Clip speeds (see _timed_state): the sword clips compress to
	# sit inside the gameplay swing windows; the roll likewise.
	_anim_tree.set("parameters/Attack1/speed/scale", 2.6)
	_anim_tree.set("parameters/Attack2/speed/scale", 2.6)
	_anim_tree.set("parameters/Attack3/speed/scale", 1.9)
	_anim_tree.set("parameters/Dodge/speed/scale", 2.0)

## Loads models/player.glb (tools/blender/build_player.py) and
## hangs its parts on the rig pivots, remapping Blender material
## names onto the baked PBR sets. The hero of the key visual:
## hooded, cloaked, cyan glow at visor / chest / sword guard.
func _attach_model() -> bool:
	var path := "res://models/player.glb"
	if not ResourceLoader.exists(path):
		return false
	var packed := load(path) as PackedScene
	if packed == null:
		return false
	var root := packed.instantiate()
	var parts := {}
	for pname in ["LegL", "LegR", "Torso", "Head", "ArmR", "ArmL"]:
		var n := root.get_node_or_null(pname) as Node3D
		if n == null:
			root.free()
			return false
		parts[pname] = n
	for pname in parts:
		var n := parts[pname] as Node3D
		root.remove_child(n)
		n.transform = Transform3D.IDENTITY
	root.free()
	var armor_mat := TexLib.pbr("metal", Color(0.60, 0.66, 0.80)).duplicate() as StandardMaterial3D
	_torso_mat = armor_mat  # the hurt flash tints the armour
	var dark_mat := TexLib.pbr("stone", Color(0.40, 0.43, 0.53), 0.0, 1.0, 0.7).duplicate() as StandardMaterial3D
	var stone_mat := TexLib.pbr("stone", Color(0.55, 0.57, 0.66), 0.0, 1.0, 0.8).duplicate() as StandardMaterial3D
	var cloth_mat := TexLib.pbr("cloth", Color(0.15, 0.21, 0.44)).duplicate() as StandardMaterial3D
	var leather_mat := TexLib.pbr("leather", Color(0.95, 0.78, 0.60)).duplicate() as StandardMaterial3D
	var glow_mat := MeshKit.lit_mat(Color(0.1, 0.9, 1.0), 0.3, Color(0.05, 0.8, 0.95), 3.4)
	var gem_mat := MeshKit.lit_mat(Color(0.1, 0.9, 1.0), 0.3, Color(0.05, 0.8, 0.95), 2.6)
	_glow_mats = [
		{"mat": glow_mat, "emission": glow_mat.emission, "albedo": glow_mat.albedo_color, "energy": 3.4},
		{"mat": gem_mat, "emission": gem_mat.emission, "albedo": gem_mat.albedo_color, "energy": 2.6},
	]
	# v19 silhouette: moonlit rim on armour/cloth, cyan only in the glow.
	MeshKit.add_rim(armor_mat, Color(0.55, 0.72, 1.0), 0.38)
	MeshKit.add_rim(cloth_mat, Color(0.35, 0.55, 0.95), 0.18)
	MeshKit.add_rim(dark_mat, Color(0.45, 0.60, 0.90), 0.26)
	var mats := {"metal": armor_mat, "dark": dark_mat, "stone": stone_mat,
		"cloth": cloth_mat, "leather": leather_mat, "glow": glow_mat, "core": gem_mat}
	_leg_l.add_child(parts["LegL"])
	_leg_r.add_child(parts["LegR"])
	_torso.add_child(parts["Torso"])
	_head.add_child(parts["Head"])
	_arm_r.add_child(parts["ArmR"])
	_arm_l.add_child(parts["ArmL"])
	for pname in parts:
		MeshKit.map_materials(parts[pname], mats)
	_cape = (parts["Torso"] as Node3D).get_node_or_null("Cape") as Node3D
	if _cape == null:
		_cape = Node3D.new()
		_torso.add_child(_cape)
	_sword_base = (parts["ArmR"] as Node3D).get_node_or_null("SwordBase") as Node3D
	_sword_tip = (parts["ArmR"] as Node3D).get_node_or_null("SwordTip") as Node3D
	return true

# ---------------------------------------------------------------- sword trail + ignite

## The sword trail: a world-space ribbon swept between the blade's
## base and tip markers during each swing's strike window, fading
## over TRAIL_LIFE seconds. Cyan-white normally; while the hero is
## steal-ignited it burns in the stolen attribute's colour.
func _build_sword_trail() -> void:
	_trail_mi = MeshInstance3D.new()
	_trail_mi.mesh = ImmediateMesh.new()
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.vertex_color_use_as_albedo = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_trail_mi.material_override = m
	_trail_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_trail_mi.top_level = true
	add_child(_trail_mi)

func _update_sword_trail(delta: float) -> void:
	var swinging := false
	if _combo_stage > 0:
		var st := _combo_stage - 1
		swinging = _combo_t >= COMBO_HIT_AT[st] - 0.10 and _combo_t <= COMBO_HIT_AT[st] + 0.15
	# Skeletal path: the blade points ride the B_R_Hand bone's real
	# motion (rest landmarks rigidly transformed by the live pose),
	# and sampling also follows the blade's actual speed, so the
	# ribbon traces the clip's arc, not just the code window.
	var b := Vector3.ZERO
	var t := Vector3.ZERO
	var have := false
	if _skeletal and _skel != null and _hand_bone >= 0:
		var m := _skel.global_transform * _skel.get_bone_global_pose(_hand_bone) * _hand_rest_inv
		b = m * _sword_base_s
		t = m * _sword_tip_s
		have = true
	elif _sword_base != null and _sword_tip != null:
		b = _sword_base.global_position
		t = _sword_tip.global_position
		have = true
	elif _hand != null:
		b = _hand.global_position
		t = _hand.global_transform * Vector3(0, 0, -1.1)
		have = true
	var sample := swinging and _form_t <= 0.0
	if have and _skeletal and _combo_stage > 0 and t.distance_to(_prev_tip) > 0.05:
		sample = true
	if have:
		_prev_tip = t
	if sample and have:
		_trail_pts.push_front({"base": b, "tip": t, "age": 0.0})
	for i in range(_trail_pts.size() - 1, -1, -1):
		var e: Dictionary = _trail_pts[i]
		e["age"] = float(e["age"]) + delta
		if float(e["age"]) > TRAIL_LIFE:
			_trail_pts.remove_at(i)
		else:
			_trail_pts[i] = e
	var im := _trail_mi.mesh as ImmediateMesh
	im.clear_surfaces()
	if _trail_pts.size() >= 2:
		var tint := Color(0.72, 0.93, 1.0)
		if _ignite_t > 0.0:
			tint = _ignite_col.lerp(Color(0.72, 0.93, 1.0), 0.3)
		im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
		for e in _trail_pts:
			var a := 1.0 - float(e["age"]) / TRAIL_LIFE
			var col := Color(tint.r, tint.g, tint.b, a * a * 0.8)
			im.surface_set_color(col)
			im.surface_add_vertex(e["base"])
			im.surface_set_color(col)
			im.surface_add_vertex(e["tip"])
		im.surface_end()

## The steal, on the hero's side: the stolen attribute's colour
## lights up in the visor, chest slit and sword guard, and the
## personal light takes the colour too, for a few seconds.
func ignite(color: Color) -> void:
	_ignite_col = color
	_ignite_t = 2.6

## v21 steal signature: the hero reaches toward the core while the
## light streams in (cast pose held), then ignites on arrival.
func steal_reach() -> void:
	_cast_t = maxf(_cast_t, 1.15)

func _update_ignite(delta: float) -> void:
	if _ignite_t > 0.0:
		_ignite_t = maxf(0.0, _ignite_t - delta)
	var k := clampf(_ignite_t / 1.4, 0.0, 1.0)
	for e in _glow_mats:
		var m := e["mat"] as StandardMaterial3D
		m.emission = (e["emission"] as Color).lerp(_ignite_col, k * 0.9)
		m.albedo_color = (e["albedo"] as Color).lerp(_ignite_col, k * 0.55)
		m.emission_energy_multiplier = float(e["energy"]) + 3.5 * k
	if _accent_light != null:
		_accent_light.light_color = Color(0.7, 0.85, 1.0).lerp(_ignite_col, k * 0.8)
		_accent_light.light_energy = 0.75 + 1.7 * k

# ---------------------------------------------------------------- movement

func _physics_process(delta: float) -> void:
	_dodge_cooldown = maxf(0.0, _dodge_cooldown - delta)
	_skill_cooldown = maxf(0.0, _skill_cooldown - delta)
	_attack_end_cooldown = maxf(0.0, _attack_end_cooldown - delta)
	_hurt_t = maxf(0.0, _hurt_t - delta)
	_cast_t = maxf(0.0, _cast_t - delta)
	_ward_t = maxf(0.0, _ward_t - delta)
	_jump_anim_t = maxf(0.0, _jump_anim_t - delta)
	_dodge_anim_t = maxf(0.0, _dodge_anim_t - delta)
	if is_on_floor() or _on_ceiling:
		_coyote = 0.12
	else:
		_coyote = maxf(0.0, _coyote - delta)

	var input_dir := Vector2.ZERO
	if input_enabled:
		input_dir = _read_input_dir()
		if Input.is_action_just_pressed("lock_on"):
			toggle_lock_on()
		if Input.is_action_just_pressed("part_cycle"):
			cycle_lock_part()
		if Input.is_action_just_pressed("attack"):
			try_attack()
		if Input.is_action_just_pressed("strong_attack"):
			try_strong_attack()
		if Input.is_action_just_pressed("dodge"):
			try_dodge()
		if Input.is_action_just_pressed("jump"):
			try_jump()
		if Input.is_action_just_pressed("skill"):
			try_skill_slot(0)
		if Input.is_action_just_pressed("skill2"):
			try_skill_slot(1)
		if Input.is_action_just_pressed("skill3"):
			try_skill_slot(2)
		if Input.is_action_just_pressed("skill4"):
			try_skill_slot(3)

	var move_dir := Vector3(input_dir.x, 0.0, input_dir.y)
	if move_dir.length() > 1.0:
		move_dir = move_dir.normalized()
	if move_dir.length() > 0.05 and _skill_timer <= 0.0 and _dodge_timer <= 0.0:
		_facing = lerp_angle(_facing, atan2(move_dir.x, move_dir.z) + PI, 1.0 - pow(0.0001, delta))
	rotation.y = _facing

	_validate_lock()
	_update_combo(delta)
	_update_strong(delta)

	var airborne := is_airborne()
	var planar := Vector3.ZERO
	if _drop_phase == "rise":
		# Heaven Drop ascent: locked onto the target, climbing fast.
		_drop_t -= delta
		global_position.x = lerpf(global_position.x, _drop_target.x, clampf(delta * 7.0, 0.0, 1.0))
		global_position.z = lerpf(global_position.z, _drop_target.z, clampf(delta * 7.0, 0.0, 1.0))
		_vy = 14.0
		if _drop_t <= 0.0:
			_drop_phase = "slam"
			_drop_t = 0.34
	elif _drop_phase == "slam":
		_drop_t -= delta
		_vy = -34.0
		if is_on_floor() or _drop_t <= 0.0:
			_finish_drop()
	elif _skill_timer > 0.0:
		_skill_timer -= delta
		planar = -global_transform.basis.z * _dash_speed
		_update_skill_dash(delta)
	elif _dodge_timer > 0.0:
		_dodge_timer -= delta
		planar = -global_transform.basis.z * DODGE_SPEED
		if move_dir.length() > 0.05:
			planar = move_dir * DODGE_SPEED
	elif _strong_t >= 0.0:
		if not airborne and _strong_t >= STRONG_HIT_AT - 0.10 and _strong_t <= STRONG_HIT_AT + 0.14:
			planar = -global_transform.basis.z * 7.2
	elif _combo_stage > 0:
		# Root motion: a step-in during the strike window. In the air
		# the lunge is cut -- air combos hold their line instead.
		var st := _combo_stage - 1
		var tw: float = COMBO_HIT_AT[st]
		if not airborne and _combo_t >= tw - 0.05 and _combo_t <= tw + 0.13:
			planar = -global_transform.basis.z * COMBO_LUNGE[st]
	else:
		planar = move_dir * (SPEED * (0.9 if airborne else 1.0))
	_planar_speed = planar.length()

	# Vertical: real gravity, a jump, and Gravia's flipped sky --
	# while the flip lasts, "down" is up and the ceiling is a floor.
	if _drop_phase == "":
		if gravity_flip:
			_vy += GRAVITY * delta
			_vy = minf(_vy, 16.0)
		else:
			_vy -= GRAVITY * delta
			_vy = maxf(_vy, -22.0)
		if _combo_stage > 0 and airborne:
			_vy = maxf(_vy, -2.2)  # air combos hang for a breath
	velocity = Vector3(planar.x, _vy, planar.z)
	if not is_on_floor() and _vy < _fall_speed:
		_fall_speed = _vy
	move_and_slide()
	if gravity_flip:
		if global_position.y >= FLIP_CEILING:
			global_position.y = FLIP_CEILING
			if _vy > 0.0:
				_vy = 0.0
			_on_ceiling = true
		else:
			_on_ceiling = false
	else:
		_on_ceiling = false
		if is_on_floor():
			# v18 landing weight: a real fall ends in dust and a
			# soft thud (main presents it); a hop's touchdown is
			# silent. Presentation only -- no timing changes.
			if _fall_speed < -5.0 and _drop_phase == "":
				landed.emit(clampf(-_fall_speed / 16.0, 0.3, 1.0))
			_fall_speed = 0.0
			if _vy < 0.0:
				_vy = 0.0
	_clamp_to_arena()
	_update_trail(delta)
	_update_zones(delta)
	_update_orbs(delta)
	_update_ghosts(delta)
	_update_step5(delta)

func _clamp_to_arena() -> void:
	if travel_mode:
		global_position = MeshKit.clamp_player_to_road(global_position, gate_open)
	else:
		global_position = MeshKit.clamp_to_radius(global_position, arena_center, ARENA_RADIUS)

## Clamp an arbitrary destination (blink skills) to wherever the
## player is currently allowed to stand: road corridor or arena.
func clamp_destination(pos: Vector3) -> Vector3:
	if travel_mode:
		return MeshKit.clamp_player_to_road(pos, gate_open)
	return MeshKit.clamp_to_radius(pos, arena_center, ARENA_RADIUS)

# ---------------------------------------------------------------- aiming

## The player's current directional input (keys / arrows / touch
## stick), as a 2D vector in world XZ terms. Zero when neutral.
func _read_input_dir() -> Vector2:
	var v := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if touch_move.length() > 0.12:
		v = touch_move
	return v

func _face_towards(world_dir: Vector3) -> void:
	if world_dir.length() < 0.01:
		return
	_facing = atan2(world_dir.x, world_dir.z) + PI
	rotation.y = _facing

## Called at the start of EVERY swing (each combo stage re-aims):
## a held direction turns the player that way before the blade
## moves, so a strafing enemy can be tracked swing by swing. With
## no direction held, a soft assist turns toward the nearest enemy
## inside the front cone — deliberately capped by the cone, so it
## never snaps the player around to something behind them.
func _aim_for_swing() -> void:
	_validate_lock()
	if _lock_target != null:
		_face_towards(lock_world_position() - global_position)
		return
	var dir := _read_input_dir()
	if dir.length() > 0.12:
		_face_towards(Vector3(dir.x, 0.0, dir.y))
		return
	var forward := -global_transform.basis.z
	forward.y = 0.0
	forward = forward.normalized()
	var best: Node3D = null
	var best_d := ATTACK_RANGE + 0.6
	for node in get_tree().get_nodes_in_group("hostile"):
		if not is_instance_valid(node):
			continue
		var to: Vector3 = (node as Node3D).global_position - global_position
		to.y = 0.0
		if to.length() <= best_d and to.length() > 0.05 and forward.dot(to.normalized()) > 0.2:
			best = node as Node3D
			best_d = to.length()
	if best != null:
		_face_towards(best.global_position - global_position)

# ---------------------------------------------------------------- lock-on + strong (v21)

## Lock-on: nearest living hostile within reach. Pressing again
## releases. The lock only aims swings, strong attacks and the
## camera focus; enemy windups, fixed aim and steal conditions are
## untouched.
func toggle_lock_on() -> void:
	_validate_lock()
	if _lock_target != null:
		_lock_target = null
		_lock_part_id = ""
		lock_changed.emit(null, "")
		return
	var best: Node3D = null
	var best_d := 20.0
	for node in get_tree().get_nodes_in_group("hostile"):
		if not is_instance_valid(node):
			continue
		if "hp" in node and float(node.hp) <= 0.0:
			continue
		var d := global_position.distance_to((node as Node3D).global_position)
		if d < best_d:
			best = node as Node3D
			best_d = d
	_lock_target = best
	_lock_part_id = ""
	lock_changed.emit(_lock_target, _lock_part_id)

## Cycle body -> each unbroken part -> body. Without a lock this
## first acquires one, so one button always does something useful.
func cycle_lock_part() -> void:
	_validate_lock()
	if _lock_target == null:
		toggle_lock_on()
		if _lock_target == null:
			return
	if not _lock_target.has_method("part_positions"):
		_lock_part_id = ""
		lock_changed.emit(_lock_target, _lock_part_id)
		return
	var ids: Array = [""]
	var parts: Dictionary = _lock_target.part_positions()
	var keys := parts.keys()
	keys.sort()
	for k in keys:
		ids.append(String(k))
	var idx := ids.find(_lock_part_id)
	_lock_part_id = String(ids[(idx + 1) % ids.size()])
	lock_changed.emit(_lock_target, _lock_part_id)

func _validate_lock() -> void:
	if _lock_target == null:
		return
	if not is_instance_valid(_lock_target) \
			or ("hp" in _lock_target and float(_lock_target.hp) <= 0.0) \
			or global_position.distance_to(_lock_target.global_position) > 24.0:
		_lock_target = null
		_lock_part_id = ""
		lock_changed.emit(null, "")
		return
	if _lock_part_id != "" and _lock_target.has_method("part_positions"):
		var parts: Dictionary = _lock_target.part_positions()
		if not parts.has(_lock_part_id):
			_lock_part_id = ""
			lock_changed.emit(_lock_target, _lock_part_id)

func lock_target_node() -> Node3D:
	_validate_lock()
	return _lock_target

func locked_part_id() -> String:
	return _lock_part_id

func lock_world_position() -> Vector3:
	_validate_lock()
	if _lock_target == null:
		return global_position
	if _lock_part_id != "" and _lock_target.has_method("part_positions"):
		var parts: Dictionary = _lock_target.part_positions()
		if parts.has(_lock_part_id):
			return parts[_lock_part_id]
	return _lock_target.global_position + Vector3(0, 1.5, 0)

func is_dodging() -> bool:
	return _dodge_timer > 0.0

func is_strong_attacking() -> bool:
	return _strong_t >= 0.0

## Strong attack: a slow, committed overhead strike. It is the
## part-breaking tool -- locked parts take bonus damage -- paid for
## with a long windup and recovery, so it never replaces the combo
## or the dodge read.
func try_strong_attack() -> void:
	if not input_enabled or _dodge_timer > 0.0 or _skill_timer > 0.0 or hp <= 0.0:
		return
	if _combo_stage > 0 or _strong_t >= 0.0 or _attack_end_cooldown > 0.0:
		return
	_aim_for_swing()
	_strong_t = 0.0
	_strong_hit_done = false
	emit_signal("swung", 3)

func _update_strong(delta: float) -> void:
	if _strong_t < 0.0:
		return
	_strong_t += delta
	if not _strong_hit_done and _strong_t >= STRONG_HIT_AT:
		_strong_hit_done = true
		_apply_strong_hit()
	if _strong_t >= STRONG_DUR:
		_strong_t = -1.0
		_attack_end_cooldown = 0.22

func _apply_strong_hit() -> void:
	var forward := -global_transform.basis.z
	forward.y = 0.0
	forward = forward.normalized()
	var airborne := is_airborne()
	var dmg: float = STRONG_DMG * (2.2 if _form_t > 0.0 else 1.0)
	for node in get_tree().get_nodes_in_group("hostile"):
		if not is_instance_valid(node):
			continue
		var to: Vector3 = (node as Node3D).global_position - global_position
		to.y = 0.0
		if to.length() > STRONG_RANGE + 0.8 or to.length() <= 0.05:
			continue
		if forward.dot(to.normalized()) <= 0.05:
			continue
		# A locked part inside the arc takes the blow, harder.
		if node == _lock_target and _lock_part_id != "" and node.has_method("part_positions"):
			var parts: Dictionary = node.part_positions()
			if parts.has(_lock_part_id):
				var pp: Vector3 = parts[_lock_part_id]
				var pv := Vector3(pp.x - global_position.x, 0, pp.z - global_position.z)
				if pv.length() <= STRONG_RANGE + 0.6 and forward.dot(pv.normalized()) > 0.05:
					node.set_hit_context(airborne)
					node.damage_part(_lock_part_id, dmg * 1.6)
					emit_signal("damage_dealt", dmg * 1.6, pp + Vector3(0, 0.55, 0), "part", node)
					emit_signal("hit_connected", pp, true)
					continue
		if to.length() <= STRONG_RANGE:
			_damage_enemy(node, dmg, "fire" if _form_t > 0.0 else "")
			emit_signal("hit_connected", (node as Node3D).global_position + Vector3(0, 1.4, 0), true)

# ---------------------------------------------------------------- combo

func try_attack() -> void:
	if not input_enabled or _dodge_timer > 0.0 or _skill_timer > 0.0 or hp <= 0.0:
		return
	if _combo_stage > 0:
		_combo_queued = true  # buffered: chain into the next stage
		return
	if _attack_end_cooldown > 0.0:
		return
	_start_swing(1)

func _start_swing(stage: int) -> void:
	_aim_for_swing()  # every stage re-aims: input direction wins
	_combo_stage = stage
	_combo_t = 0.0
	_combo_hit_done = false
	_combo_queued = false
	emit_signal("swung", stage)

func _update_combo(delta: float) -> void:
	if _combo_stage <= 0:
		return
	_combo_t += delta
	var st := _combo_stage - 1
	if not _combo_hit_done and _combo_t >= COMBO_HIT_AT[st]:
		_combo_hit_done = true
		_apply_combo_hit(st)
	if _combo_t >= COMBO_DUR[st]:
		if _combo_queued and _combo_stage < 3:
			_start_swing(_combo_stage + 1)
		else:
			_combo_stage = 0
			_combo_t = 0.0
			_combo_queued = false
			_attack_end_cooldown = 0.14

func _apply_combo_hit(st: int) -> void:
	var forward := -global_transform.basis.z
	var dmg: float = COMBO_DMG[st] * (2.2 if _form_t > 0.0 else 1.0)
	var airborne := is_airborne()
	var hit_any := false
	for node in get_tree().get_nodes_in_group("hostile"):
		if not is_instance_valid(node):
			continue
		var to: Vector3 = (node as Node3D).global_position - global_position
		to.y = 0.0
		var in_body := to.length() <= ATTACK_RANGE and to.length() > 0.05 \
			and forward.dot(to.normalized()) > 0.2
		# Part targeting (STEP5): a breakable part core can be struck
		# even from outside body range, and wins over the body when it
		# sits closer to the player -- position is the aiming.
		var part_hit := ""
		var part_dist := 1e9
		var part_pos := Vector3.ZERO
		if node.has_method("part_positions"):
			var parts: Dictionary = node.part_positions()
			for pid in parts:
				var pp: Vector3 = parts[pid]
				var pv := Vector3(pp.x - global_position.x, 0.0, pp.z - global_position.z)
				if pv.length() <= ATTACK_RANGE + 0.5 and pv.length() > 0.05 \
						and forward.dot(pv.normalized()) > 0.2 and pv.length() < part_dist:
					part_hit = pid
					part_dist = pv.length()
					part_pos = pp
		# Margin: skeletal arms swing the part core forward, so a
		# frontal body attack must not be stolen by the part; the
		# part wins only when the player clearly stands at it.
		var locked_part := node == _lock_target and _lock_part_id != "" and part_hit == _lock_part_id
		if part_hit != "" and (locked_part or not in_body or part_dist < to.length() - 0.55):
			node.set_hit_context(airborne)
			node.damage_part(part_hit, dmg)
			emit_signal("damage_dealt", dmg, part_pos + Vector3(0, 0.55, 0), "part", node)
			if not hit_any:
				hit_any = true
				emit_signal("hit_connected", (node as Node3D).global_position + Vector3(0, 1.4, 0), st == 2)
		elif in_body:
			_damage_enemy(node, dmg, "fire" if _form_t > 0.0 else "")
			if not hit_any:
				hit_any = true
				emit_signal("hit_connected", (node as Node3D).global_position + Vector3(0, 1.4, 0), st == 2)
	# Reflectables (Gravia's thrown rubble): a swing that reaches one
	# bats it back at the thrower. Wider reach and a looser cone than
	# a body hit — the rubble is fast and mid-air.
	for node in get_tree().get_nodes_in_group("reflectable"):
		if not is_instance_valid(node):
			continue
		var to: Vector3 = (node as Node3D).global_position - global_position
		to.y = 0.0
		if to.length() <= ATTACK_RANGE + 0.6 and to.length() > 0.05 and forward.dot(to.normalized()) > 0.0:
			if node.has_method("reflect"):
				node.reflect()
				emit_signal("hit_connected", (node as Node3D).global_position, st == 2)

# ---------------------------------------------------------------- actions

func try_dodge() -> void:
	if not input_enabled or _dodge_cooldown > 0.0 or _skill_timer > 0.0 or hp <= 0.0:
		return
	# The roll goes where the input points, and the player FACES that
	# way too, so attack -> dodge -> attack never breaks facing.
	var dir := _read_input_dir()
	if dir.length() > 0.12:
		_face_towards(Vector3(dir.x, 0.0, dir.y))
	_dodge_timer = DODGE_TIME
	_dodge_cooldown = DODGE_COOLDOWN
	_combo_stage = 0  # dodge cancels the swing
	_combo_queued = false
	_ghost_timer = 0.0
	_dodge_anim_t = 0.38  # the roll clip reads past the i-frames
	last_dodge_start_msec = Time.get_ticks_msec()

func is_invincible() -> bool:
	return _dodge_timer > 0.0 or _skill_timer > 0.0 or _drop_phase != "" or _ward_t > 0.0

## Off the ground (and not standing on the flipped ceiling)?
## Air attacks and the bosses' air conditions read this.
func is_airborne() -> bool:
	return not is_on_floor() and not _on_ceiling

func try_jump() -> void:
	if not input_enabled or hp <= 0.0 or _drop_phase != "":
		return
	if gravity_flip:
		if _on_ceiling:
			_vy = -JUMP_VELOCITY
			_on_ceiling = false
			_coyote = 0.0
			_jump_anim_t = 0.3
	elif is_on_floor() or _coyote > 0.0:
		_vy = JUMP_VELOCITY
		_coyote = 0.0
		_jump_anim_t = 0.3

## Touch button entry (HUD).
func touch_jump() -> void:
	try_jump()

## The single funnel for player-caused enemy damage: stamps the
## hit context (airborne?) the bosses' conditions read, applies
## the damage, then resolves the brand synergy -- a "brand" hit
## brands the target, a "lightning" hit detonates any brand.
func has_element_pair(a: String, b: String) -> bool:
	var seen := {}
	for sid in equipped_ids:
		seen[String(SKILL_SPECS.get(sid, {}).get("element", ""))] = true
	return seen.has(a) and seen.has(b)

func _damage_enemy(node: Node, dmg: float, element := "") -> void:
	if node == null or not is_instance_valid(node):
		return
	# v22 synergies: fire x gravity makes gravity hits burn harder;
	# fire x lightning makes both dash families hit harder.
	if element == "gravity" and has_element_pair("fire", "gravity"):
		dmg *= 1.4
	elif element in ["fire", "lightning"] and has_element_pair("fire", "lightning"):
		dmg *= 1.25
	if node.has_method("set_hit_context"):
		node.set_hit_context(is_airborne())
	if node.has_method("take_damage"):
		# v18: road mobs take the hit's origin so they can be
		# knocked back along it (weight); bosses keep the plain
		# one-argument contract their conditions rely on.
		if node is Mob:
			(node as Mob).take_damage(dmg, global_position)
		else:
			node.take_damage(dmg)
		if node is Node3D:
			emit_signal("damage_dealt", dmg, (node as Node3D).global_position + Vector3(0, 1.5, 0), "normal", node)
	if element == "lightning" or (element == "gravity" and has_element_pair("lightning", "gravity")):
		_detonate_brand(node)
	elif element == "brand":
		_apply_brand(node)

func is_branded(node: Node) -> bool:
	return node != null and _brands.has(node.get_instance_id())

func _apply_brand(node: Node) -> void:
	if node == null or not is_instance_valid(node) or not (node is Node3D):
		return
	_detonate_brand(node, true)  # re-branding refreshes silently
	var n3 := node as Node3D
	var vis := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.34
	sm.height = 0.68
	vis.mesh = sm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = Color(1.0, 0.45, 0.05, 0.55)
	m.emission_enabled = true
	m.emission = Color(1.0, 0.4, 0.04)
	m.emission_energy_multiplier = 2.4
	vis.material_override = m
	vis.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n3.add_child(vis)
	vis.position = Vector3(0, 2.0, 0)
	_brands[n3.get_instance_id()] = {"node": n3, "visual": vis, "t": BRAND_TIME}

func _detonate_brand(node: Node, silent := false) -> void:
	if node == null or not _brands.has(node.get_instance_id()):
		return
	var e: Dictionary = _brands[node.get_instance_id()]
	_brands.erase(node.get_instance_id())
	var vis := e["visual"] as Node
	if is_instance_valid(vis):
		vis.queue_free()
	if silent or not is_instance_valid(node):
		return
	# The detonation itself is element-neutral (no chain reactions).
	if node.has_method("take_damage"):
		node.take_damage(BRAND_BURST)
		emit_signal("damage_dealt", BRAND_BURST, (node as Node3D).global_position + Vector3(0, 1.6, 0), "detonate", node)
	emit_signal("hit_connected", (node as Node3D).global_position + Vector3(0, 1.6, 0), true)

func is_formed() -> bool:
	return _form_t > 0.0

func _update_step5(delta: float) -> void:
	# Brands burn down and fade.
	for id in _brands.keys():
		var e: Dictionary = _brands[id]
		e["t"] = float(e["t"]) - delta
		var n: Node = e["node"]
		if float(e["t"]) <= 0.0 or not is_instance_valid(n) \
				or (n is Node3D and (n as Node3D).is_queued_for_deletion()):
			_detonate_brand(n, true)
		else:
			var vis := e["visual"] as MeshInstance3D
			if is_instance_valid(vis):
				var s := 1.0 + 0.18 * sin(_time * 9.0)
				vis.scale = Vector3(s, s, s)
			_brands[id] = e
	# Ignis Form timer.
	if _form_t > 0.0:
		_form_t = maxf(0.0, _form_t - delta)
		if _form_t <= 0.0:
			_end_form()
	# Anti-gravity fields: ticking domes of reversed weight.
	for i in range(_fields.size() - 1, -1, -1):
		var f: Dictionary = _fields[i]
		f["t"] = float(f["t"]) - delta
		f["tick"] = float(f["tick"]) - delta
		var fn := f["node"] as Node3D
		if float(f["t"]) <= 0.0 or not is_instance_valid(fn):
			if is_instance_valid(fn):
				fn.queue_free()
			_fields.remove_at(i)
			continue
		fn.rotation.y += delta * 0.7
		if float(f["tick"]) <= 0.0:
			f["tick"] = 0.5
			var sp: Dictionary = f["spec"]
			for node in get_tree().get_nodes_in_group("hostile"):
				if not is_instance_valid(node):
					continue
				var to: Vector3 = (node as Node3D).global_position - fn.global_position
				to.y = 0.0
				if to.length() <= 3.6:
					_damage_enemy(node, float(sp["damage"]), "gravity")
					if node.has_method("apply_slow"):
						node.apply_slow(0.35, 0.6)
		_fields[i] = f

func _end_form() -> void:
	_form_t = 0.0
	if _form_aura != null:
		_form_aura.emitting = false
	if _form_shell != null:
		_form_shell.visible = false
	if _rig != null:
		_rig.visible = true

## Milliseconds since the current/last dodge started (large if never dodged).
func msec_since_dodge_start() -> int:
	return Time.get_ticks_msec() - last_dodge_start_msec

## Use the most recently EQUIPPED skill (touch button / legacy
## callers). Owned-but-unequipped skills never fire (ch.08).
func try_skill() -> void:
	if equipped_ids.is_empty():
		return
	_start_dash(equipped_ids[equipped_ids.size() - 1])

## Use the skill in the given EQUIP slot (Q/E/R/F = slots 0-3).
func try_skill_slot(idx: int) -> void:
	if idx < 0 or idx >= equipped_ids.size():
		# Fall back to the newest equipped skill so a single-skill
		# build always works.
		try_skill()
		return
	_start_dash(equipped_ids[idx])

func _start_dash(skill_id: String) -> void:
	if not input_enabled or not has_skill:
		return
	if _skill_cooldown > 0.0 or _skill_timer > 0.0 or _dodge_timer > 0.0 or _drop_phase != "":
		return
	var sp: Dictionary = SKILL_SPECS.get(skill_id, SKILL_SPECS["flame_dash"])
	current_skill = skill_id
	match String(sp.get("kind", "dash")):
		"orb":
			_skill_cooldown = float(sp["cooldown"])
			_combo_stage = 0
			_cast_t = 0.45
			_spawn_orb(sp)
			emit_signal("skill_used")
			return
		"form":
			_skill_cooldown = float(sp["cooldown"])
			_combo_stage = 0
			_cast_t = 0.45
			if _form_t > 0.0:
				# The form fights like the colossus (proposal ch.05):
				# its recasts alternate the flame pillar and the
				# flame BREATH the boss itself gained -- the stolen
				# style, mirrored.
				if _form_cast_alt:
					_cast_form_breath(sp)
				else:
					_cast_form_pillar(sp)
				_form_cast_alt = not _form_cast_alt
			else:
				_begin_form()
				ignite(Color(1.0, 0.5, 0.1))
			emit_signal("skill_used")
			return
		"step":
			_skill_cooldown = float(sp["cooldown"])
			_combo_stage = 0
			_cast_t = 0.35
			_cast_lightning_step(sp)
			emit_signal("skill_used")
			return
		"judgment":
			_skill_cooldown = float(sp["cooldown"])
			_combo_stage = 0
			_cast_t = 0.45
			_cast_storm_judgment(sp)
			emit_signal("skill_used")
			return
		"field":
			_skill_cooldown = float(sp["cooldown"])
			_combo_stage = 0
			_cast_t = 0.45
			_cast_field(sp)
			emit_signal("skill_used")
			return
		"ward":
			_skill_cooldown = float(sp["cooldown"])
			_combo_stage = 0
			_cast_t = 0.35
			_ward_t = 4.0
			_strike_area(global_position, 3.0, float(sp["damage"]), "gravity")
			emit_signal("skill_used")
			return
		"sky":
			_skill_cooldown = float(sp["cooldown"])
			_combo_stage = 0
			_cast_t = 0.45
			_strike_area(global_position, 6.5, float(sp["damage"]), "gravity")
			emit_signal("skill_used")
			return
		"drop":
			_skill_cooldown = float(sp["cooldown"])
			_combo_stage = 0
			_start_drop(sp)
			emit_signal("skill_used")
			return
	_dash_speed = float(sp["speed"])
	_dash_damage = float(sp["damage"])
	_dash_trail = sp["trail"]
	_dash_color = sp["color"]
	_dash_multi = bool(sp["multi"])
	_dash_element = String(sp.get("element", ""))
	_skill_timer = float(sp["time"])
	_skill_cooldown = float(sp["cooldown"])
	_skill_hit_done = false
	_dash_hit_set.clear()
	_trail_timer = 0.0
	_combo_stage = 0
	emit_signal("skill_used")

# ---------------------------------------------------------------- STEP5 skills

## Ignis Form, recast while formed: the colossus's own flame pillar
## technique, called down on the nearest enemy.
func _cast_form_pillar(sp: Dictionary) -> void:
	var target: Node3D = null
	var best := 9.0
	for node in get_tree().get_nodes_in_group("hostile"):
		if not is_instance_valid(node):
			continue
		var d := Vector2((node as Node3D).global_position.x - global_position.x,
			(node as Node3D).global_position.z - global_position.z).length()
		if d < best:
			best = d
			target = node as Node3D
	if target == null:
		return
	var at := target.global_position
	# Telegraph ring, then the pillar: a fair, readable half second.
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 2.2
	tm.outer_radius = 2.5
	tm.rings = 40
	tm.ring_segments = 6
	ring.mesh = tm
	ring.scale.y = 0.12
	var rmat := StandardMaterial3D.new()
	rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	rmat.albedo_color = Color(1.0, 0.45, 0.08, 0.75)
	ring.material_override = rmat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	get_parent().add_child(ring)
	ring.global_position = at + Vector3(0, 0.12, 0)
	var tw := create_tween()
	tw.tween_interval(0.5)
	tw.tween_callback(func() -> void:
		ring.queue_free()
		var col: Color = sp["color"]
		var pil := MeshInstance3D.new()
		var cm2 := CylinderMesh.new()
		cm2.top_radius = 2.5
		cm2.bottom_radius = 2.9
		cm2.height = 7.0
		pil.mesh = cm2
		var pm2 := StandardMaterial3D.new()
		pm2.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		pm2.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		pm2.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		pm2.albedo_color = Color(col.r, col.g, col.b, 0.5)
		pm2.emission_enabled = true
		pm2.emission = col
		pm2.emission_energy_multiplier = 3.0
		pil.material_override = pm2
		pil.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		get_parent().add_child(pil)
		pil.global_position = at + Vector3(0, 3.5, 0)
		for node in get_tree().get_nodes_in_group("hostile"):
			if not is_instance_valid(node):
				continue
			var d := Vector2((node as Node3D).global_position.x - at.x,
				(node as Node3D).global_position.z - at.z).length()
			if d <= 2.6:
				_damage_enemy(node, 34.0, "fire")
		emit_signal("hit_connected", at + Vector3(0, 1.5, 0), true)
		var tw2 := create_tween()
		tw2.tween_interval(0.4)
		tw2.tween_callback(func() -> void: pil.queue_free()))

## Ignis Form breath (v15): the colossus's other mouth technique --
## a fan of flame along the facing, the mirror of the boss's own
## breath. Same damage class as the form pillar; the difference is
## the shape (a lane you aim, not a circle you call down).
func _cast_form_breath(sp: Dictionary) -> void:
	var fwd := -global_transform.basis.z
	fwd.y = 0.0
	if fwd.length() < 0.05:
		fwd = Vector3(0, 0, -1)
	fwd = fwd.normalized()
	var col: Color = sp["color"]
	var fan := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 2.2
	cm.bottom_radius = 2.9
	cm.height = 7.0
	fan.mesh = cm
	var fm := StandardMaterial3D.new()
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	fm.albedo_color = Color(col.r, col.g, col.b, 0.5)
	fm.emission_enabled = true
	fm.emission = col
	fm.emission_energy_multiplier = 3.0
	fan.material_override = fm
	fan.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	get_parent().add_child(fan)
	var mid := global_position + fwd * 4.25
	fan.global_position = mid + Vector3(0, 2.2, 0)
	fan.rotation.y = atan2(fwd.x, fwd.z)
	fan.scale = Vector3(0.8, 0.62, 1.85)
	for node in get_tree().get_nodes_in_group("hostile"):
		if not is_instance_valid(node):
			continue
		var to: Vector3 = (node as Node3D).global_position - global_position
		to.y = 0.0
		if to.length() <= 8.8 and to.length() > 0.1 and fwd.dot(to.normalized()) >= 0.8:
			_damage_enemy(node, 34.0, "fire")
	emit_signal("hit_connected", mid + Vector3(0, 1.5, 0), true)
	var tw := create_tween()
	tw.tween_interval(0.38)
	tw.tween_callback(func() -> void: fan.queue_free())

## Lightning Step: a blink along the facing, striking both ends.
func _cast_lightning_step(sp: Dictionary) -> void:
	_strike_area(global_position, 2.4, float(sp["damage"]), "lightning")
	var fwd := -global_transform.basis.z
	fwd.y = 0.0
	var from := global_position
	global_position = clamp_destination(global_position + fwd.normalized() * 6.0)
	for i in 5:
		var piece := _acquire_trail_piece()
		piece.global_position = from.lerp(global_position, float(i) / 4.0) + Vector3(0, 0.6, 0)
		_trail_parts.append({"node": piece, "life": 0.22})
	_strike_area(global_position, 2.4, float(sp["damage"]), "lightning")

func _strike_area(at: Vector3, radius: float, dmg: float, element: String) -> void:
	for node in get_tree().get_nodes_in_group("hostile"):
		if not is_instance_valid(node):
			continue
		var to: Vector3 = (node as Node3D).global_position - at
		to.y = 0.0
		if to.length() <= radius:
			_damage_enemy(node, dmg, element)
			emit_signal("hit_connected", (node as Node3D).global_position + Vector3(0, 1.2, 0), true)

## Storm Judgment: after a breath, lightning falls on every enemy
## in reach (up to five) -- the sky itself passes sentence.
func _cast_storm_judgment(sp: Dictionary) -> void:
	var targets: Array = []
	for node in get_tree().get_nodes_in_group("hostile"):
		if not is_instance_valid(node):
			continue
		var d := Vector2((node as Node3D).global_position.x - global_position.x,
			(node as Node3D).global_position.z - global_position.z).length()
		if d <= 9.5:
			targets.append(node)
	targets.sort_custom(func(a: Node, b: Node) -> bool:
		return global_position.distance_squared_to((a as Node3D).global_position) \
			< global_position.distance_squared_to((b as Node3D).global_position))
	if targets.size() > 5:
		targets.resize(5)
	var dmg := float(sp["damage"])
	var col: Color = sp["color"]
	var tw := create_tween()
	tw.tween_interval(0.5)
	tw.tween_callback(func() -> void:
		for t in targets:
			if not is_instance_valid(t):
				continue
			var at := (t as Node3D).global_position
			# A jagged bolt: three stacked, jittered segments.
			for s in 3:
				var seg := MeshInstance3D.new()
				var bm := BoxMesh.new()
				bm.size = Vector3(0.16, 2.4, 0.16)
				seg.mesh = bm
				var smat := StandardMaterial3D.new()
				smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				smat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
				smat.albedo_color = Color(col.r, col.g, col.b, 0.85)
				smat.emission_enabled = true
				smat.emission = col
				smat.emission_energy_multiplier = 3.4
				seg.material_override = smat
				seg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				get_parent().add_child(seg)
				seg.global_position = at + Vector3(randf_range(-0.3, 0.3),
					1.2 + 2.4 * float(s), randf_range(-0.3, 0.3))
				seg.rotation.z = randf_range(-0.22, 0.22)
				var tw3 := create_tween()
				tw3.tween_interval(0.22)
				tw3.tween_callback(func() -> void: seg.queue_free())
			_damage_enemy(t, dmg, "lightning")
			emit_signal("hit_connected", at + Vector3(0, 1.6, 0), true))

## Anti-Gravity Field: a dome where weight reverses -- enemies
## inside are slowed and ground down, tick by tick.
func _cast_field(sp: Dictionary) -> void:
	var col: Color = sp["color"]
	var node := Node3D.new()
	var dome := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 3.6
	sm.height = 7.2
	dome.mesh = sm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = Color(col.r, col.g, col.b, 0.16)
	dome.material_override = m
	dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(dome)
	var ring := MeshInstance3D.new()
	var rm := TorusMesh.new()
	rm.inner_radius = 3.3
	rm.outer_radius = 3.6
	rm.rings = 48
	rm.ring_segments = 6
	ring.mesh = rm
	ring.scale.y = 0.12
	var rmat := StandardMaterial3D.new()
	rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	rmat.albedo_color = Color(col.r, col.g, col.b, 0.55)
	ring.material_override = rmat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.position.y = 0.15
	node.add_child(ring)
	get_parent().add_child(node)
	node.global_position = global_position + Vector3(0, 0.1, 0)
	_fields.append({"node": node, "t": 5.0, "tick": 0.0, "spec": sp})

## Heaven Drop: rocket up over the nearest enemy, hang, and fall
## on them like the sky itself. Untouchable throughout.
func _start_drop(sp: Dictionary) -> void:
	var target: Node3D = null
	var best := 11.0
	for node in get_tree().get_nodes_in_group("hostile"):
		if not is_instance_valid(node):
			continue
		var d := Vector2((node as Node3D).global_position.x - global_position.x,
			(node as Node3D).global_position.z - global_position.z).length()
		if d < best:
			best = d
			target = node as Node3D
	_drop_target = target.global_position if target != null else global_position
	_drop_phase = "rise"
	_drop_t = 0.42
	_vy = 0.0

func _finish_drop() -> void:
	_drop_phase = ""
	_vy = 0.0
	_strike_area(global_position, 3.4, 55.0, "gravity")
	_spawn_shock_ring(global_position, Color(0.85, 0.55, 1.0))

func _spawn_shock_ring(at: Vector3, col: Color) -> void:
	var ring := MeshInstance3D.new()
	var rm := TorusMesh.new()
	rm.inner_radius = 0.9
	rm.outer_radius = 1.0
	rm.rings = 40
	rm.ring_segments = 6
	ring.mesh = rm
	ring.scale.y = 0.12
	var rmat := StandardMaterial3D.new()
	rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	rmat.albedo_color = Color(col.r, col.g, col.b, 0.8)
	ring.material_override = rmat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	get_parent().add_child(ring)
	ring.global_position = Vector3(at.x, 0.15, at.z)
	var tw := create_tween()
	tw.tween_property(ring, "scale", Vector3(3.4, 0.12, 3.4), 0.4)
	tw.parallel().tween_property(rmat, "albedo_color:a", 0.0, 0.4)
	tw.tween_callback(func() -> void: ring.queue_free())

# ---------------------------------------------------------------- gravity orb

## Gravity Orb: a slow sphere of bent space that travels forward,
## dragging every enemy toward itself, then bursts — damage plus a
## knockback shove. Deliberately NOT a dash: it rewards placement
## and timing instead of movement.
func _spawn_orb(sp: Dictionary) -> void:
	var col: Color = sp["color"]
	var node := Node3D.new()
	var core := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.34
	sm.height = 0.68
	core.mesh = sm
	var cm := StandardMaterial3D.new()
	cm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cm.albedo_color = col
	cm.emission_enabled = true
	cm.emission = col
	cm.emission_energy_multiplier = 3.2
	core.material_override = cm
	node.add_child(core)
	var shell := MeshInstance3D.new()
	var shm := SphereMesh.new()
	shm.radius = 0.62
	shm.height = 1.24
	shell.mesh = shm
	var shmat := StandardMaterial3D.new()
	shmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	shmat.albedo_color = Color(col.r, col.g, col.b, 0.3)
	shell.material_override = shmat
	node.add_child(shell)
	var light := OmniLight3D.new()
	light.light_color = col
	light.light_energy = 1.6
	light.omni_range = 5.0
	node.add_child(light)
	# The pull, made visible (v8): motes spiral inward and die at
	# the shell, respawning at the pull radius; a flat ring keeps
	# contracting into the orb and restarting.
	var radius := float(sp["radius"])
	var motes: Array = []
	for i in 14:
		var mote := MeshInstance3D.new()
		var mm := BoxMesh.new()
		mm.size = Vector3(0.055, 0.055, 0.055)
		mote.mesh = mm
		mote.material_override = shmat
		mote.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.add_child(mote)
		motes.append({"node": mote, "ang": randf() * TAU,
			"rad": randf_range(0.6, radius), "h": randf_range(-0.55, 0.55),
			"spd": randf_range(1.4, 2.8)})
	var ring := MeshInstance3D.new()
	var rm := TorusMesh.new()
	rm.inner_radius = 0.93
	rm.outer_radius = 1.0
	rm.rings = 40
	rm.ring_segments = 6
	ring.mesh = rm
	ring.scale.y = 0.12
	var rmat := StandardMaterial3D.new()
	rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	rmat.albedo_color = Color(col.r, col.g, col.b, 0.5)
	ring.material_override = rmat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(ring)
	get_parent().add_child(node)
	var fwd := -global_transform.basis.z
	fwd.y = 0.0
	node.global_position = global_position + fwd.normalized() * 1.2 + Vector3(0, 1.2, 0)
	_orbs.append({"node": node, "t": float(sp["time"]), "dir": fwd.normalized(), "spec": sp,
		"motes": motes, "ring": ring, "ring_mat": rmat, "ring_t": randf()})

func _update_orbs(delta: float) -> void:
	for i in range(_orbs.size() - 1, -1, -1):
		var e: Dictionary = _orbs[i]
		var sp: Dictionary = e["spec"]
		var n := e["node"] as Node3D
		e["t"] = float(e["t"]) - delta
		n.global_position += (e["dir"] as Vector3) * float(sp["speed"]) * delta
		n.global_position.y = 1.2 + 0.15 * sin(Time.get_ticks_msec() * 0.006)
		var radius := float(sp["radius"])
		# Animate the infall: motes spiral in, the ring contracts.
		for me in (e["motes"] as Array):
			var md: Dictionary = me
			md["rad"] = float(md["rad"]) - float(md["spd"]) * delta
			md["ang"] = float(md["ang"]) + delta * 2.4
			if float(md["rad"]) < 0.5:
				md["rad"] = radius
				md["h"] = randf_range(-0.55, 0.55)
			var mn := md["node"] as MeshInstance3D
			var rr := float(md["rad"])
			mn.position = Vector3(cos(float(md["ang"])) * rr,
				float(md["h"]) * clampf(rr / radius, 0.0, 1.0), sin(float(md["ang"])) * rr)
		e["ring_t"] = float(e["ring_t"]) + delta * 0.9
		var rp := fmod(float(e["ring_t"]), 1.0)
		var rs := lerpf(radius, 0.8, rp)
		(e["ring"] as MeshInstance3D).scale = Vector3(rs, 0.12, rs)
		((e["ring_mat"]) as StandardMaterial3D).albedo_color.a = (1.0 - rp) * 0.55
		# Drag: everything hostile inside the radius slides toward
		# the orb's centre (bosses included — mass is theatre here).
		for node in get_tree().get_nodes_in_group("hostile"):
			if not is_instance_valid(node):
				continue
			var nd := node as Node3D
			var to: Vector3 = n.global_position - nd.global_position
			to.y = 0.0
			if to.length() <= radius and to.length() > 0.4:
				nd.global_position += to.normalized() * float(sp["pull"]) * delta
		if float(e["t"]) <= 0.0:
			# Burst: damage and a shove away from the orb.
			for node in get_tree().get_nodes_in_group("hostile"):
				if not is_instance_valid(node):
					continue
				var nd := node as Node3D
				var away: Vector3 = nd.global_position - n.global_position
				away.y = 0.0
				if away.length() <= radius + 0.4:
					if nd.has_method("take_damage"):
						nd.take_damage(float(sp["damage"]))
						emit_signal("damage_dealt", float(sp["damage"]), nd.global_position + Vector3(0, 1.2, 0), "normal", nd)
					if away.length() > 0.05:
						nd.global_position += away.normalized() * 1.3
					emit_signal("hit_connected", nd.global_position + Vector3(0, 1.2, 0), true)
			n.queue_free()
			_orbs.remove_at(i)
			continue
		_orbs[i] = e

func _update_skill_dash(delta: float) -> void:
	# Damage hostiles touched during the dash. Single-hit skills stop
	# at the first target; the lightning dash cuts through everything.
	for node in get_tree().get_nodes_in_group("hostile"):
		if not is_instance_valid(node):
			continue
		if _dash_hit_set.has(node.get_instance_id()):
			continue
		if not _dash_multi and _skill_hit_done:
			break
		var to: Vector3 = (node as Node3D).global_position - global_position
		to.y = 0.0
		if to.length() <= 1.9:
			_dash_hit_set[node.get_instance_id()] = true
			_damage_enemy(node, _dash_damage, _dash_element)
			emit_signal("hit_connected", (node as Node3D).global_position + Vector3(0, 1.2, 0), true)
			_skill_hit_done = true
	# Spawn trail pieces in the dash's element color.
	_trail_timer -= delta
	if _trail_timer <= 0.0:
		_trail_timer = 0.03
		var piece := _acquire_trail_piece()
		piece.global_position = global_position + Vector3(0, 0.6, 0)
		_trail_parts.append({"node": piece, "life": 0.25 if _dash_trail == "spark" else 0.45})
		if _dash_trail == "fire_zone":
			_spawn_zone(global_position)

func _acquire_trail_piece() -> MeshInstance3D:
	if _trail_mesh_spark == null:
		_trail_mesh_spark = BoxMesh.new()
		_trail_mesh_spark.size = Vector3(0.5, 1.2, 0.5)
		_trail_mesh_cube = BoxMesh.new()
		_trail_mesh_cube.size = Vector3(0.8, 1.1, 0.8)
	var key := _dash_trail + "|" + str(_dash_color)
	if not _trail_mat_cache.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(_dash_color.r, _dash_color.g, _dash_color.b, 0.75)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.emission_enabled = true
		m.emission = _dash_color
		m.emission_energy_multiplier = 2.6 if _dash_trail == "spark" else 2.0
		_trail_mat_cache[key] = m
	var piece: MeshInstance3D
	if _trail_pool.is_empty():
		piece = MeshInstance3D.new()
		get_parent().add_child(piece)
	else:
		piece = _trail_pool.pop_back()
	piece.mesh = _trail_mesh_spark if _dash_trail == "spark" else _trail_mesh_cube
	piece.material_override = _trail_mat_cache[key]
	piece.scale = Vector3.ONE
	piece.visible = true
	return piece

## Nokoribi Dash: the trail stays behind as burning ground that keeps
## damaging anything standing in it for a few seconds.
func _spawn_zone(at: Vector3) -> void:
	var zone: MeshInstance3D
	if _zone_pool.is_empty():
		if _zone_mesh == null:
			_zone_mesh = CylinderMesh.new()
			_zone_mesh.top_radius = 0.95
			_zone_mesh.bottom_radius = 0.95
			_zone_mesh.height = 0.9
		zone = MeshInstance3D.new()
		zone.mesh = _zone_mesh
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(1.0, 0.5, 0.12, 0.32)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.emission_enabled = true
		m.emission = Color(1.0, 0.42, 0.05)
		m.emission_energy_multiplier = 1.6
		zone.material_override = m
		zone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		get_parent().add_child(zone)
	else:
		zone = _zone_pool.pop_back()
	zone.visible = true
	zone.global_position = Vector3(at.x, 0.5, at.z)
	_zones.append({"node": zone, "life": 2.5, "tick": 0.0})

func _update_zones(delta: float) -> void:
	for i in range(_zones.size() - 1, -1, -1):
		var e: Dictionary = _zones[i]
		e["life"] = float(e["life"]) - delta
		e["tick"] = float(e["tick"]) - delta
		var n: MeshInstance3D = e["node"]
		if float(e["life"]) <= 0.0:
			n.visible = false
			_zone_pool.append(n)
			_zones.remove_at(i)
			continue
		if float(e["tick"]) <= 0.0:
			e["tick"] = 0.5
			for node in get_tree().get_nodes_in_group("hostile"):
				if not is_instance_valid(node):
					continue
				var to: Vector3 = (node as Node3D).global_position - n.global_position
				to.y = 0.0
				if to.length() <= 1.15 and node.has_method("take_damage"):
					node.take_damage(8.0)
					emit_signal("damage_dealt", 8.0, (node as Node3D).global_position + Vector3(0, 1.2, 0), "normal", node)
		var m := n.material_override as StandardMaterial3D
		var c := m.albedo_color
		c.a = 0.32 * clampf(float(e["life"]) / 2.5, 0.0, 1.0)
		m.albedo_color = c
		_zones[i] = e

func _update_trail(delta: float) -> void:
	for i in range(_trail_parts.size() - 1, -1, -1):
		var e: Dictionary = _trail_parts[i]
		e["life"] = float(e["life"]) - delta
		var n: MeshInstance3D = e["node"]
		if float(e["life"]) <= 0.0:
			n.visible = false
			_trail_pool.append(n)
			_trail_parts.remove_at(i)
		else:
			var s := clampf(float(e["life"]) / 0.45, 0.05, 1.0)
			n.scale = Vector3(s, s, s)
			_trail_parts[i] = e

# ---------------------------------------------------------------- ghosts (dodge afterimages)

func _spawn_ghost() -> void:
	var g: MeshInstance3D
	if _ghost_pool.is_empty():
		if _ghost_mesh == null:
			_ghost_mesh = CapsuleMesh.new()
			_ghost_mesh.radius = 0.36
			_ghost_mesh.height = 1.3
		g = MeshInstance3D.new()
		g.mesh = _ghost_mesh
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.35, 0.75, 1.0, 0.4)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		g.material_override = m
		get_parent().add_child(g)
	else:
		g = _ghost_pool.pop_back()
	g.visible = true
	g.global_position = global_position + Vector3(0, 0.85, 0)
	g.rotation.y = _facing
	_ghosts.append({"node": g, "life": 0.3})

func _update_ghosts(delta: float) -> void:
	if _dodge_timer > 0.0:
		_ghost_timer -= delta
		if _ghost_timer <= 0.0:
			_ghost_timer = 0.055
			_spawn_ghost()
	for i in range(_ghosts.size() - 1, -1, -1):
		var e: Dictionary = _ghosts[i]
		e["life"] = float(e["life"]) - delta
		var n: MeshInstance3D = e["node"]
		if float(e["life"]) <= 0.0:
			n.visible = false
			_ghost_pool.append(n)
			_ghosts.remove_at(i)
		else:
			var m := n.material_override as StandardMaterial3D
			var c := m.albedo_color
			c.a = 0.4 * clampf(float(e["life"]) / 0.3, 0.0, 1.0)
			m.albedo_color = c
			_ghosts[i] = e

# ---------------------------------------------------------------- motion

func motion_state() -> String:
	if hp <= 0.0:
		return "dead"
	if _skill_timer > 0.0:
		return "skill"
	if _dodge_timer > 0.0:
		return "dodge"
	if _combo_stage > 0:
		return "attack"
	if is_airborne():
		return "air"
	if _hurt_t > 0.0:
		return "hurt"
	if _planar_speed > 0.6:
		return "run"
	return "idle"

## The state the AnimationTree should be presenting right now
## (v16), derived from the same gameplay variables motion_state()
## reads, plus presentation timers that let a clip outlive its
## gameplay window by a breath (the roll finishing, the jump's
## rise, the cast pose after an instant-cast skill).
func _anim_want() -> String:
	if hp <= 0.0:
		return "Death"
	if _dodge_timer > 0.0:
		return "Dodge"
	if _combo_stage > 0:
		return "Attack" + str(_combo_stage)
	if _hurt_t > 0.0:
		return "Hurt"
	if _dodge_anim_t > 0.0:
		return "Dodge"
	if _cast_t > 0.0:
		return "Cast"
	if _drop_phase == "rise":
		return "Jump"
	if _drop_phase == "slam":
		return "Fall"
	if _skill_timer > 0.0:
		return "Dash"
	if is_airborne():
		return "Jump" if _jump_anim_t > 0.0 else "Fall"
	return "Locomotion"

func _drive_animation() -> void:
	if _anim_tree == null or _anim_playback == null:
		return
	_anim_tree.set("parameters/Locomotion/blend_position", _planar_speed)
	var want := _anim_want()
	if want == _anim_playback.get_current_node():
		_anim_target = want
		return
	if want == _anim_target:
		return  # a travel to this state is already in flight
	_anim_target = want
	# travel() path-finds through the graph edges, so pairs
	# without a direct edge route through the hub on their own.
	_anim_playback.travel(want)

## The AnimationTree state currently presented ("" on the
## fallback paths). Tests and diagnostics read this; gameplay
## never does.
func anim_state() -> String:
	if not _skeletal or _anim_playback == null:
		return ""
	return _anim_playback.get_current_node()

func is_skeletal() -> bool:
	return _skeletal

func _process(delta: float) -> void:
	_time += delta
	# Targets start at the neutral pose each frame.
	var t_torso := Vector3(0.03 * sin(_time * 1.8), 0.0, 0.0)
	var t_head := Vector3.ZERO
	var t_arm_r := Vector3(0.15 + 0.04 * sin(_time * 1.8), 0, -0.12)
	var t_arm_l := Vector3(0.15 - 0.04 * sin(_time * 1.8), 0, 0.12)
	var t_leg_l := 0.0
	var t_leg_r := 0.0
	var t_hips_y := 0.92 + 0.015 * sin(_time * 1.8)
	var t_cape := 0.35
	var rig_rot_x := 0.0
	var rig_y := 0.0
	var blend := 14.0

	var state := motion_state()
	match state:
		"run":
			_run_phase += delta * _planar_speed * 1.55
			var s := sin(_run_phase)
			t_leg_l = s * 0.68
			t_leg_r = -s * 0.68
			t_arm_l.x = 0.15 + s * 0.5
			t_arm_r.x = 0.15 - s * 0.32
			t_torso.x = 0.17
			t_hips_y = 0.9 + absf(cos(_run_phase)) * 0.05
			t_cape = 0.55 + 0.12 * sin(_run_phase * 2.0)
			blend = 18.0
		"attack":
			var pose := _combo_pose()
			t_arm_r = pose["arm_r"]
			t_torso = pose["torso"]
			t_arm_l = pose["arm_l"]
			t_cape = 0.5
			blend = 34.0
		"dodge":
			var q := 1.0 - clampf(_dodge_timer / DODGE_TIME, 0.0, 1.0)
			var e := q * q * (3.0 - 2.0 * q)  # smoothstep tumble
			rig_rot_x = -TAU * e
			rig_y = -0.3 * sin(PI * q)
			t_arm_r.x = 0.9
			t_arm_l.x = 0.9
			t_leg_l = 0.5
			t_leg_r = 0.3
			blend = 30.0
		"skill":
			t_torso.x = 0.52
			t_arm_r = Vector3(1.55, 0, -0.1)
			t_arm_l = Vector3(-0.7, 0, 0.5)
			t_leg_l = 0.55
			t_leg_r = -0.4
			t_cape = 1.0
			blend = 26.0
		"air":
			# Airborne: legs trail, sword arm stays ready.
			t_leg_l = 0.35
			t_leg_r = -0.2
			t_arm_r = Vector3(0.5, 0, -0.3)
			t_torso.x = 0.12
			t_cape = 0.7
			blend = 16.0
		"hurt":
			var f := clampf(_hurt_t / HURT_TIME, 0.0, 1.0)
			rig_rot_x = 0.3 * f
			t_head.x = 0.42 * f
			t_arm_r.x = 0.15 - 0.5 * f
			t_arm_l.x = 0.15 - 0.5 * f
			blend = 30.0
		"dead":
			rig_rot_x = 0.0
			t_torso.x = 0.25
			blend = 6.0

	if _skeletal:
		# The clips pose the whole body (the roll clip tumbles for
		# real); the rig-level tumble / lean would double it up.
		_rig.rotation.x = 0.0
		_rig.position.y = 0.0
	else:
		_rig.rotation.x = rig_rot_x
		_rig.position.y = rig_y
	# Ignis Form: the hero swells toward the colossus's frame.
	var form_scale := 1.32 if _form_t > 0.0 else 1.0
	_rig.scale = _rig.scale.lerp(Vector3(form_scale, form_scale, form_scale),
		clampf(delta * 6.0, 0.0, 1.0))
	if _form_t > 0.0 and _form_anim != null:
		_drive_form_shell(delta)
	var w := clampf(delta * blend, 0.0, 1.0)
	_p_torso = Vector3(lerp_angle(_p_torso.x, t_torso.x, w), lerp_angle(_p_torso.y, t_torso.y, w), lerp_angle(_p_torso.z, t_torso.z, w))
	_p_head = Vector3(lerp_angle(_p_head.x, t_head.x, w), lerp_angle(_p_head.y, t_head.y, w), lerp_angle(_p_head.z, t_head.z, w))
	_p_arm_r = Vector3(lerp_angle(_p_arm_r.x, t_arm_r.x, w), lerp_angle(_p_arm_r.y, t_arm_r.y, w), lerp_angle(_p_arm_r.z, t_arm_r.z, w))
	_p_arm_l = Vector3(lerp_angle(_p_arm_l.x, t_arm_l.x, w), lerp_angle(_p_arm_l.y, t_arm_l.y, w), lerp_angle(_p_arm_l.z, t_arm_l.z, w))
	_p_leg_l = lerp_angle(_p_leg_l, t_leg_l, w)
	_p_leg_r = lerp_angle(_p_leg_r, t_leg_r, w)
	_p_hips_y = lerpf(_p_hips_y, t_hips_y, w)
	_p_cape = lerpf(_p_cape, t_cape, w)
	_torso.rotation = _p_torso
	_head.rotation = _p_head
	_arm_r.rotation = _p_arm_r
	_arm_l.rotation = _p_arm_l
	_leg_l.rotation.x = _p_leg_l
	_leg_r.rotation.x = _p_leg_r
	_hips.position.y = _p_hips_y
	if _skeletal:
		if _skel != null and _cape_bone >= 0:
			# No clip touches the Cape bone, so the flutter pose
			# set here survives the mixer's pass untouched.
			_skel.set_bone_pose_rotation(_cape_bone,
				Quaternion(Vector3(1, 0, 0), _p_cape * 0.75))
	elif _cape != null:
		_cape.rotation.x = _p_cape
	_update_sword_trail(delta)
	_update_ignite(delta)
	if _skeletal:
		_drive_animation()

## Pose the Ignis shell from gameplay state (v19). Combo stages
## map to colossus blows with the impact on the gameplay hit
## instant; locomotion, cast, hurt and death reuse the shared
## enemy clips at colossus tempo.
func _drive_form_shell(delta: float) -> void:
	if _combo_stage > 0 and _combo_stage != _form_last_combo:
		var clips := ["slash", "slash_l", "slam"]
		var st := clampi(_combo_stage - 1, 0, 2)
		_form_anim.play_impact(clips[st], maxf(0.05, COMBO_HIT_AT[st] - _combo_t))
	_form_last_combo = _combo_stage
	var desired := "idle"
	var speed := 0.72
	if hp <= 0.0:
		desired = "death"
	elif _hurt_t > 0.0:
		desired = "hit"
	elif _cast_t > 0.0:
		desired = "cast"
	elif _skill_timer > 0.0 or _dodge_timer > 0.0:
		desired = "charge"
		speed = 1.0
	elif is_airborne():
		desired = "leap"
	elif _planar_speed > 3.4:
		desired = "run"
		speed = 0.85
	elif _planar_speed > 0.6:
		desired = "walk"
		speed = 0.9
	_form_anim.update(delta, desired, speed)
	EnemyAnim.apply_amplitude(_form_skel, 0.85, 0.45)

## Keyframed poses per combo stage: windup -> strike, eased by phase.
func _combo_pose() -> Dictionary:
	var st := _combo_stage - 1
	var dur: float = COMBO_DUR[st]
	var p := clampf(_combo_t / dur, 0.0, 1.0)
	# (arm_r, torso) at windup and at strike for each stage.
	var windup := [
		{"arm_r": Vector3(1.1, 0, -1.05), "torso": Vector3(0.05, -0.55, 0)},
		{"arm_r": Vector3(1.5, 0, 0.6), "torso": Vector3(0.12, 0.5, 0)},
		{"arm_r": Vector3(2.95, 0, -0.15), "torso": Vector3(-0.3, -0.2, 0)},
	]
	var strike := [
		{"arm_r": Vector3(1.5, 0, 0.55), "torso": Vector3(0.12, 0.5, 0)},
		{"arm_r": Vector3(1.0, 0, -1.05), "torso": Vector3(0.05, -0.55, 0)},
		{"arm_r": Vector3(0.15, 0, 0.0), "torso": Vector3(0.55, 0.1, 0)},
	]
	var wu: Dictionary = windup[st]
	var sk: Dictionary = strike[st]
	var neutral_arm := Vector3(0.15, 0, -0.12)
	var neutral_torso := Vector3.ZERO
	var arm: Vector3
	var torso: Vector3
	var w_frac := 0.45 if st == 2 else 0.38
	if p < w_frac:
		var k := 1.0 - pow(1.0 - p / w_frac, 3.0)  # ease-out into anticipation
		arm = neutral_arm.lerp(wu["arm_r"], k)
		torso = neutral_torso.lerp(wu["torso"], k)
	elif p < w_frac + 0.27:
		var k := (p - w_frac) / 0.27
		k = k * k  # accelerating strike
		arm = (wu["arm_r"] as Vector3).lerp(sk["arm_r"], k)
		torso = (wu["torso"] as Vector3).lerp(sk["torso"], k)
	else:
		var k := clampf((p - w_frac - 0.27) / (1.0 - w_frac - 0.27), 0.0, 1.0)
		k = 1.0 - pow(1.0 - k, 2.0)
		arm = (sk["arm_r"] as Vector3).lerp(neutral_arm, k)
		torso = (sk["torso"] as Vector3).lerp(neutral_torso, k)
	var arm_l := Vector3(0.3, 0, 0.35).lerp(Vector3(-0.4, 0, 0.6), sin(PI * p))
	return {"arm_r": arm, "torso": torso, "arm_l": arm_l}

# ---------------------------------------------------------------- damage

func take_damage(amount: float, from_pos := Vector3.INF) -> void:
	if is_invincible() or hp <= 0.0:
		return
	if _form_t > 0.0:
		amount *= 0.65  # the colossus's frame shrugs off a third
	last_damage_taken = amount
	if from_pos != Vector3.INF:
		last_hurt_from = from_pos
		has_hurt_from = true
	hp = maxf(0.0, hp - amount)
	emit_signal("hp_changed", hp, max_hp)
	_hurt_t = HURT_TIME
	emit_signal("hurt")
	_torso_mat.albedo_color = Color(0.9, 0.35, 0.3)
	var tw := create_tween()
	tw.tween_interval(0.09)
	tw.tween_callback(func() -> void: _torso_mat.albedo_color = _torso_base_color)
	if hp <= 0.0:
		emit_signal("died")

func unlock_skill(skill_id := "flame_dash") -> void:
	if not skill_ids.has(skill_id):
		skill_ids.append(skill_id)
		if not fresh_ids.has(skill_id):
			fresh_ids.append(skill_id)
		# A free slot takes the new skill at once, so a steal is
		# triable on the spot (proposal ch.02). When all four slots
		# are full it waits in 所持, flagged fresh for the build
		# screen -- owned is never lost (ch.08).
		if equipped_ids.size() < MAX_EQUIP and not equipped_ids.has(skill_id):
			equipped_ids.append(skill_id)
	has_skill = true

# ---------------------------------------------------------------- build (ch.08)

func is_equipped(skill_id: String) -> bool:
	return equipped_ids.has(skill_id)

## Equip an owned skill into a free slot. False when it is not
## owned, already equipped, or the four slots are full.
func equip_skill(skill_id: String) -> bool:
	if not skill_ids.has(skill_id) or equipped_ids.has(skill_id):
		return false
	if equipped_ids.size() >= MAX_EQUIP:
		return false
	equipped_ids.append(skill_id)
	return true

## Unequip: the skill returns to owned-only; it is NOT lost.
func unequip_skill(skill_id: String) -> bool:
	if not equipped_ids.has(skill_id):
		return false
	equipped_ids.erase(skill_id)
	return true

## Put an owned, unequipped skill into an occupied slot; the
## evicted skill stays owned, just unequipped.
func swap_equip(slot_idx: int, skill_id: String) -> bool:
	if slot_idx < 0 or slot_idx >= equipped_ids.size():
		return false
	if not skill_ids.has(skill_id) or equipped_ids.has(skill_id):
		return false
	equipped_ids[slot_idx] = skill_id
	return true

func equipped_skill(idx: int) -> String:
	if idx < 0 or idx >= equipped_ids.size():
		return ""
	return String(equipped_ids[idx])

## The build screen has been seen: the 新着 flags clear.
func mark_fresh_seen() -> void:
	fresh_ids.clear()

func reset_hp() -> void:
	hp = max_hp
	_vy = 0.0
	gravity_flip = false
	_on_ceiling = false
	_drop_phase = ""
	emit_signal("hp_changed", hp, max_hp)

func reset_full() -> void:
	hp = max_hp
	has_skill = false
	skill_ids.clear()
	equipped_ids.clear()
	fresh_ids.clear()
	current_skill = ""
	_vy = 0.0
	gravity_flip = false
	_on_ceiling = false
	_drop_phase = ""
	_form_cast_alt = false
	_end_form()
	for id in _brands.keys():
		_detonate_brand(_brands[id]["node"], true)
	for f in _fields:
		var fn := f["node"] as Node
		if is_instance_valid(fn):
			fn.queue_free()
	_fields.clear()
	emit_signal("hp_changed", hp, max_hp)
