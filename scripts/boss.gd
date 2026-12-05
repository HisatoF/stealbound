class_name Boss
extends CharacterBody3D
## A boss assembled from parts (see EnemyData): frame x core x pattern
## x rank. The body is primitive meshes on a posed rig (body pivot,
## head pivot, two arm pivots, hover base), tinted by the core.
## Cores bring the signature area skill (flame = fire pillar,
## lightning = thunder strike) and the storm pattern adds a charge
## that can be countered by attacking it head-on.
## The steal condition is judged in main.gd from these signals.

signal hp_changed(current: float, maximum: float)
signal died
signal skill_telegraphed(center: Vector3)
signal skill_fired(center: Vector3, radius: float, tag: String)
signal ground_slam(at: Vector3)
signal stepped
signal phase_changed
signal melee_struck(at: Vector3)
signal charge_started
signal charge_stopped
signal rubble_reflected
signal hit_registered(airborne: bool)  ## a hit landed; airborne = struck from the air
signal part_broken(part_id: String)
signal part_near_break(part_id: String)  ## a part core dropped under 35% HP (once per part)
signal toppled                       ## Gravia: knocked out of the sky by air attacks
signal electrocuted                  ## Volt: his own strike conducted through wet ground
signal gravity_flip_warning
signal gravity_flip_started
signal gravity_flip_ended

## Ignis defaults, kept for compatibility with older callers/tests.
const MAX_HP := 300.0
const SKILL_DAMAGE := 25.0
const ARENA_RADIUS := 14.6
const SKILL_RANGE := 16.0
const CHARGE_WINDUP := 0.75
const CHARGE_WINDUP_ENRAGED := 0.6
const CHARGE_TIME := 1.25
const STAGGER_COUNTER := 2.0
const STAGGER_WALL := 0.9

enum State { INACTIVE, CHASE, MELEE_WINDUP, MELEE_STRIKE, TELEGRAPH, CHARGE_WINDUP, CHARGE, STAGGER, DOWNED }

## Air attacks needed to knock the floating frame out of the sky.
const TOPPLE_HITS := 5
const DOWNED_TIME := 4.5
const FLIP_TIME := 5.0
const FLIP_INTERVAL := 12.0

var spec: Dictionary = {}
var enemy_id := "ignis"
var display_name := "炎の巨像 イグニス"
var max_hp := MAX_HP
var hp := MAX_HP
var active := false
var target: Node3D
var enraged := false

# Spec-derived tuning (filled by _apply_spec).
var _speed := 2.3
var _speed_enraged := 3.0
var _melee_range := 3.1
var _melee_damage := 10.0
var _melee_windup := 0.5
var _melee_windup_chain := 0.34
var _melee_cooldown_t := 1.1
var _melee_chain_n := 2
var _melee_chain_e := 3
var _area_tag := "pillar"
var _area_damage := SKILL_DAMAGE
var _area_radius := 2.4
var _telegraph_t := 1.15
var _telegraph_t_e := 0.95
var _telegraph_chain_t := 0.8
var _skill_interval := 3.6
var _skill_interval_e := 2.6
var _seq_n := 2
var _seq_e := 3
var _has_charge := false
var _charge_damage := 0.0
var _charge_speed := 0.0
var _hover := false  ## float frame: glides and bobs instead of stepping
var _active_rubbles: Array = []

var _state: int = State.INACTIVE
var _skill_timer := 2.0  ## first skill comes a bit early so the loop is seen fast
var _melee_cooldown := 0.0
var _windup_timer := 0.0
var _windup_duration := 0.5
var _strike_timer := 0.0
var _melee_chain_left := 0
var _melee_use_left_arm := false
var _telegraph_timer := 0.0
var _telegraph_duration := 1.15
var _telegraph_center := Vector3.ZERO
var _seq_left := 0        ## area skills remaining in the current sequence
var _seq_continue := false
var _next_is_charge := false
var _charge_timer := 0.0
var _charge_windup_timer := 0.0
var _charge_dir := Vector3.ZERO
var _charge_hit_done := false
var _charge_chain_left := 0
var _stagger_timer := 0.0
var _after_stagger := "chase"
var _flash := 0.0
var _flinch := 0.0

# STEP5: breakable part cores, hit context, and per-boss gimmicks.
var _parts: Dictionary = {}  ## id -> {hp, max_hp, label, node, mat, broken}
var _arm_broken := {"arm_r": false, "arm_l": false}
var _spear_broken := false
var _ctx_airborne := false  ## set by the attacker just before take_damage
var _topple_hits := 0
var _downed_timer := 0.0
var _electrocuted_t := 0.0
var _flip_timer := FLIP_INTERVAL
var _flip_warn_t := 0.0
var _flip_t := 0.0
var _slow_t := 0.0
var _slow_factor := 1.0

# Rig nodes.
var _rig: Node3D
var _body_p: Node3D
var _head_p: Node3D
var _arm_r: Node3D
var _arm_l: Node3D
var _base: MeshInstance3D
var _core: MeshInstance3D
var _core_mat: StandardMaterial3D
var _core_light: OmniLight3D
var _core_halo: MeshInstance3D
var _body_mat: StandardMaterial3D
var _body_color := Color(0.33, 0.31, 0.39)

var _telegraph_ring: MeshInstance3D
var _telegraph_inner: MeshInstance3D
var _telegraph_edge: MeshInstance3D
## v11 timing guide: a bright ring that starts wide and contracts
## onto the exact blast radius at the firing instant, so "when" is
## as readable as "where". It is reused for the charge windup, where
## it collapses onto the boss as the charge launches.
var _telegraph_timing: MeshInstance3D
var _telegraph_timing_mat: StandardMaterial3D
var _charge_windup_duration := CHARGE_WINDUP
const TIMING_START := 2.1  ## timing ring starts at this x blast radius
## v11 in-world condition display: compact progress floating over
## the boss's core, fed by main (which owns the variation state).
var _cond_label: Label3D
var _cond_text := ""
var _pillar: MeshInstance3D
var _pillar_mat: ShaderMaterial
var _pillar_timer := 0.0
var _bolt: Node3D
var _bolt_ribbons: Array = []  ## pooled ribbon nodes (see _regenerate_bolt)
var _bolt_timer := 0.0
var _bolt_core_mat: StandardMaterial3D
var _bolt_glow_mat: StandardMaterial3D
var _shards: Array = []  ## core-shatter debris {node, vel, spin, t}
var _lane: MeshInstance3D
var _core_exposed := false
var _core_dead := false  ## missed-steal death: the core went dark
var _cover_l: Node3D
var _cover_r: Node3D
var _cover_home := {}  ## Node3D -> [position, rotation] as modelled
var _cover_tween: Tween
var _core_home_z := 0.0
var _has_spear := false  ## lightning knight: charge poses aim the spear
var _arc_tip: GPUParticles3D  ## electric arcs crackling off the spear
var _arc_core: GPUParticles3D
var _core_pulse := 0.0
var _time := 0.0
var _walk_phase := 0.0
var _was_step_down := false
var _moving := false

# Smoothed pose values.
var _p_body := Vector3.ZERO
var _p_head := Vector3.ZERO
var _p_arm_r := Vector3.ZERO
var _p_arm_l := Vector3.ZERO
var _p_rig_y := 0.0

func _ready() -> void:
	add_to_group("hostile")
	if spec.is_empty():
		spec = EnemyData.enemy_spec("ignis")
	_apply_spec()
	_build_body()
	_build_skill_visuals()
	hp = max_hp

func _apply_spec() -> void:
	enemy_id = spec.get("id", "ignis")
	display_name = spec.get("name", display_name)
	max_hp = float(spec.get("max_hp", MAX_HP))
	_speed = float(spec.get("speed", _speed))
	_speed_enraged = float(spec.get("speed_enraged", _speed_enraged))
	_melee_range = float(spec.get("melee_range", _melee_range))
	_melee_damage = float(spec.get("melee_damage", _melee_damage))
	_melee_windup = float(spec.get("melee_windup", _melee_windup))
	_melee_windup_chain = float(spec.get("melee_windup_chain", _melee_windup_chain))
	_melee_cooldown_t = float(spec.get("melee_cooldown", _melee_cooldown_t))
	_melee_chain_n = int(spec.get("melee_chain", _melee_chain_n))
	_melee_chain_e = int(spec.get("melee_chain_enraged", _melee_chain_e))
	_area_tag = spec.get("area_tag", _area_tag)
	_area_damage = float(spec.get("area_damage", _area_damage))
	_area_radius = float(spec.get("area_radius", _area_radius))
	_telegraph_t = float(spec.get("telegraph", _telegraph_t))
	_telegraph_t_e = float(spec.get("telegraph_enraged", _telegraph_t_e))
	_telegraph_chain_t = float(spec.get("telegraph_chain", _telegraph_chain_t))
	_skill_interval = float(spec.get("skill_interval", _skill_interval))
	_skill_interval_e = float(spec.get("skill_interval_enraged", _skill_interval_e))
	_seq_n = int(spec.get("seq", _seq_n))
	_seq_e = int(spec.get("seq_enraged", _seq_e))
	_has_charge = bool(spec.get("has_charge", false))
	_charge_damage = float(spec.get("charge_damage", 0.0))
	_charge_speed = float(spec.get("charge_speed", 0.0))
	_hover = bool(spec.get("hover", false))
	_body_color = spec.get("body_color", _body_color)

func get_area_damage() -> float:
	return _area_damage

func get_melee_range() -> float:
	return _melee_range

func _build_body() -> void:
	var bulk := float(spec.get("bulk", 1.0))
	var body_col: Color = spec.get("body_color", _body_color)
	var trim_col: Color = spec.get("trim_color", Color(0.21, 0.20, 0.26))
	var core_col: Color = spec.get("core_color", Color(1.0, 0.35, 0.03))
	var light_col: Color = spec.get("light_color", Color(1.0, 0.45, 0.1))
	var eye_col: Color = spec.get("eye_color", Color(1.0, 0.25, 0.02))

	var col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.95 * bulk + 0.3
	cap.height = 3.2
	col.shape = cap
	col.position.y = 1.6
	add_child(col)

	_rig = Node3D.new()
	_rig.scale = Vector3.ONE * float(spec.get("scale", 1.0))
	add_child(_rig)

	_body_mat = MeshKit.std_mat(body_col)
	var trim_mat := MeshKit.std_mat(trim_col, 0.7)
	trim_mat.metallic = 0.35

	_body_p = Node3D.new()
	_body_p.position.y = 1.0
	_rig.add_child(_body_p)

	_head_p = Node3D.new()
	_head_p.position.y = 2.25
	_body_p.add_child(_head_p)

	for side in [-1.0, 1.0]:
		var pivot := Node3D.new()
		pivot.position = Vector3((1.05 * bulk + 0.28) * side, 1.75, 0)
		_body_p.add_child(pivot)
		if side < 0.0:
			_arm_l = pivot
		else:
			_arm_r = pivot

	# The core material is shared by both build paths: its emission
	# is driven by the fight state in _process.
	_core_mat = StandardMaterial3D.new()
	_core_mat.albedo_color = core_col
	_core_mat.emission_enabled = true
	_core_mat.emission = core_col
	_core_mat.emission_energy_multiplier = 0.8

	# Preferred path: a Blender-built model (models/<model_id>.glb,
	# see tools/blender/build_enemies.py) whose parts hang on the same
	# pivots the motion code poses. Primitives remain as the fallback.
	var model_ok := _attach_model(String(spec.get("model_id", "")), trim_col, core_col, eye_col)
	if not model_ok:
		_build_body_primitives(bulk, trim_mat, eye_col)
	if _core == null:
		_build_core_sphere()
	_build_core_fx(core_col, light_col, model_ok)
	_build_parts(core_col)
	_build_condition_label()
	# Lightning builds crackle: arc emitters on the spear tip and the
	# core, switched by fight state in _process.
	_has_spear = String(spec.get("core_id", "")) == "lightning"
	if _has_spear:
		_arc_tip = _make_arc_emitter(22)
		_arc_tip.position = Vector3(0, -2.55, -0.02)
		_arm_r.add_child(_arc_tip)
		_arc_core = _make_arc_emitter(14)
		_arc_core.position = Vector3(0, 1.2, -0.8)
		_body_p.add_child(_arc_core)
	if not model_ok:
		# Hover base (floating colossus: a rock cone instead of legs).
		_base = MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.85
		cm.bottom_radius = 0.25
		cm.height = 1.1
		_base.mesh = cm
		_base.material_override = trim_mat
		_base.position.y = 0.55
		_rig.add_child(_base)

## Fallback body: the original primitive build, hung on the same
## pivots (torso boxes, head + eye slit, horn or lightning rods,
## arms with emissive arc strips for lightning cores).
func _build_body_primitives(bulk: float, trim_mat: Material, eye_col: Color) -> void:
	var core_col: Color = spec.get("core_color", Color(1.0, 0.35, 0.03))
	MeshKit.box(_body_p, Vector3(1.9 * bulk + 0.35, 2.4, 1.2), Vector3(0, 0.9, 0), _body_mat)
	MeshKit.box(_body_p, Vector3(2.1 * bulk + 0.35, 0.35, 1.35), Vector3(0, 1.95, 0), trim_mat)  # shoulder slab
	MeshKit.box(_body_p, Vector3(2.0 * bulk + 0.35, 0.3, 1.3), Vector3(0, -0.15, 0), trim_mat)   # waist slab

	var eye_mat := MeshKit.glow_mat(eye_col, 3.0, 1.0)
	MeshKit.box(_head_p, Vector3(0.9, 0.7, 0.9), Vector3(0, 0.25, 0), _body_mat)
	MeshKit.box(_head_p, Vector3(0.6, 0.08, 0.05), Vector3(0, 0.3, -0.46), eye_mat)
	if spec.get("core_id", "flame") == "lightning":
		# Twin lightning rods instead of the flame horn.
		var rod_l := MeshKit.box(_head_p, Vector3(0.09, 0.85, 0.09), Vector3(0.28, 0.85, 0), trim_mat)
		rod_l.rotation.z = -0.22
		var rod_r := MeshKit.box(_head_p, Vector3(0.09, 0.85, 0.09), Vector3(-0.28, 0.85, 0), trim_mat)
		rod_r.rotation.z = 0.22
		var tip_mat := MeshKit.glow_mat(core_col, 3.2, 1.0)
		MeshKit.box(_head_p, Vector3(0.14, 0.14, 0.14), Vector3(0.37, 1.25, 0), tip_mat)
		MeshKit.box(_head_p, Vector3(0.14, 0.14, 0.14), Vector3(-0.37, 1.25, 0), tip_mat)
	elif spec.get("core_id", "flame") == "gravity":
		# A floating crystal shard above the brow (primitive fallback).
		var cry_mat := MeshKit.glow_mat(core_col, 2.8, 1.0)
		var cry := MeshKit.box(_head_p, Vector3(0.2, 0.42, 0.2), Vector3(0, 0.95, 0), cry_mat)
		cry.rotation = Vector3(0.3, 0.4, 0.3)
	else:
		MeshKit.box(_head_p, Vector3(0.16, 0.5, 0.16), Vector3(0.3, 0.75, 0), trim_mat)  # horn

	# Arms hang from the shoulder pivots. Lightning builds get
	# emissive arc strips along the arms: the core shows.
	var arc_mat: StandardMaterial3D = null
	if spec.get("core_id", "flame") == "lightning":
		arc_mat = MeshKit.glow_mat(core_col, 2.4, 1.0)
	for side in [-1.0, 1.0]:
		var pivot := _arm_l if side < 0.0 else _arm_r
		MeshKit.box(pivot, Vector3(0.55, 1.9, 0.55), Vector3(0, -0.9, 0), _body_mat)
		MeshKit.box(pivot, Vector3(0.68, 0.5, 0.68), Vector3(0, -1.95, 0), trim_mat)  # fist
		MeshKit.box(pivot, Vector3(0.7, 0.4, 0.7), Vector3(0, -0.1, 0), trim_mat)     # shoulder guard
		if arc_mat:
			MeshKit.box(pivot, Vector3(0.6, 0.1, 0.6), Vector3(0, -0.55, 0), arc_mat)
			MeshKit.box(pivot, Vector3(0.6, 0.1, 0.6), Vector3(0, -1.3, 0), arc_mat)

## Primitive core sphere (fallback path, and insurance if a model
## ships without a CoreMesh part).
func _build_core_sphere() -> void:
	_core = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.34
	sm.height = 0.68
	_core.mesh = sm
	_core.material_override = _core_mat
	_core.position = Vector3(0, 1.2, -0.62)
	_body_p.add_child(_core)

## Additive halo + point light at the core, so the steal target reads
## as glowing even without bloom. Model cores sit a little further
## forward than the primitive sphere, hence the two depths.
func _build_core_fx(core_col: Color, light_col: Color, model_ok: bool) -> void:
	var front_z := -1.0 if model_ok else -0.7
	_core_halo = MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(2.4, 2.4)
	_core_halo.mesh = qm
	var halo_mat := StandardMaterial3D.new()
	halo_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	halo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	halo_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	halo_mat.albedo_texture = _radial_texture()
	halo_mat.albedo_color = Color(core_col.r, core_col.g, core_col.b, 0.4)
	halo_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_core_halo.material_override = halo_mat
	_core_halo.position = Vector3(0, 1.2, front_z)
	_body_p.add_child(_core_halo)

	_core_light = OmniLight3D.new()
	_core_light.light_color = light_col
	_core_light.light_energy = 1.7
	_core_light.omni_range = 7.0
	_core_light.position = Vector3(0, 1.2, front_z - 0.3)
	_body_p.add_child(_core_light)

## Small white-cyan sparks for the lightning knight's arcs: short
## lived, thrown in every direction, switched by fight state.
func _make_arc_emitter(count: int) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = count
	p.lifetime = 0.3
	p.explosiveness = 0.25
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 180.0
	pm.initial_velocity_min = 1.2
	pm.initial_velocity_max = 3.2
	pm.gravity = Vector3(0, 1.5, 0)
	pm.scale_min = 0.6
	pm.scale_max = 1.3
	pm.color = Color(0.75, 0.95, 1.0)
	p.process_material = pm
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.035, 0.035, 0.035)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(0.8, 0.96, 1.0)
	m.emission_enabled = true
	m.emission = Color(0.6, 0.9, 1.0)
	m.emission_energy_multiplier = 3.0
	mesh.material = m
	p.draw_pass_1 = mesh
	p.emitting = false
	return p

# ------------------------------------------------------------- 3D model

var _heat_tex: Texture2D
var _flash_extra: Array = []  ## [{mat, base}] extra mats joining the hit flash
var _flash_on := false

## High-contrast noise for the red-hot material: as an emission
## texture it breaks the glow into mottled hot patches, so heated
## armour reads as metal heated unevenly from inside.
func _ensure_heat() -> void:
	if _heat_tex != null:
		return
	var noise := FastNoiseLite.new()
	noise.seed = 4242
	noise.frequency = 0.09
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 3
	var img := Image.create(128, 128, false, Image.FORMAT_RGB8)
	for y in 128:
		for x in 128:
			var v := noise.get_noise_2d(float(x), float(y)) * 0.5 + 0.5
			var g := clampf(0.12 + v * 1.2, 0.0, 1.0)
			img.set_pixel(x, y, Color(g, g, g))
	_heat_tex = ImageTexture.create_from_image(img)

## Loads models/<model_id>.glb and hangs its parts (Body / Head /
## ArmR / ArmL / Base) on the rig pivots, remapping the Blender
## material names (Stone / StoneDark / Metal / Core / Eye / Glow)
## onto spec-tinted game materials. Returns false when the model is
## missing or incomplete, so the caller can fall back to primitives.
func _attach_model(model_id: String, trim_col: Color, core_col: Color, eye_col: Color) -> bool:
	if model_id == "":
		return false
	var path := "res://models/%s.glb" % model_id
	if not ResourceLoader.exists(path):
		return false
	var packed := load(path) as PackedScene
	if packed == null:
		return false
	var root := packed.instantiate()
	var parts := {}
	for pname in ["Body", "Head", "ArmR", "ArmL", "Base"]:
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

	# Baked PBR sets (v8, TexLib): Blender-baked stone / metal /
	# cloth / leather replace the runtime noise grain. The body
	# material stays a private duplicate so the hit flash can keep
	# driving its albedo colour.
	_body_mat = TexLib.pbr("stone", _body_color, 0.0, 1.0, 0.9).duplicate() as StandardMaterial3D

	var dark_mat := TexLib.pbr("stone", trim_col, 0.0, 1.0, 0.8).duplicate() as StandardMaterial3D
	var metal_mat := TexLib.pbr("metal", trim_col.lerp(Color(0.62, 0.66, 0.75), 0.6)).duplicate() as StandardMaterial3D
	var cloth_mat := TexLib.pbr("cloth", trim_col.lerp(Color(0.30, 0.36, 0.58), 0.45)).duplicate() as StandardMaterial3D
	var leather_mat := TexLib.pbr("leather", Color(0.92, 0.74, 0.55)).duplicate() as StandardMaterial3D
	var eye_mat := MeshKit.glow_mat(eye_col, 3.0, 1.0)
	var glow_mat := MeshKit.glow_mat(core_col, 2.2, 1.0)
	# Red-hot metal (flame core heating its armour from inside):
	# the baked metal set underneath, its emission broken into
	# mottled hot patches by the heat-noise texture.
	_ensure_heat()
	var hot_mat := TexLib.pbr("metal", Color(0.62, 0.20, 0.08)).duplicate() as StandardMaterial3D
	hot_mat.emission_enabled = true
	hot_mat.emission = Color(1.0, 0.24, 0.02)
	hot_mat.emission_energy_multiplier = 1.6
	hot_mat.emission_texture = _heat_tex
	_flash_extra = [
		{"mat": dark_mat, "base": dark_mat.albedo_color},
		{"mat": metal_mat, "base": metal_mat.albedo_color},
		{"mat": hot_mat, "base": hot_mat.albedo_color},
		{"mat": cloth_mat, "base": cloth_mat.albedo_color},
		{"mat": leather_mat, "base": leather_mat.albedo_color},
	]
	var mats := {
		"stone": _body_mat, "dark": dark_mat, "metal": metal_mat,
		"core": _core_mat, "eye": eye_mat, "glow": glow_mat,
		"hot": hot_mat, "cloth": cloth_mat, "leather": leather_mat,
	}
	_body_p.add_child(parts["Body"])
	_head_p.add_child(parts["Head"])
	_arm_r.add_child(parts["ArmR"])
	_arm_l.add_child(parts["ArmL"])
	_rig.add_child(parts["Base"])
	for pname in parts:
		var core_found := MeshKit.map_materials(parts[pname], mats)
		if core_found != null:
			_core = core_found as MeshInstance3D
	# The core's armour shutters (modelled closed, origins on their
	# hinges): set_core_exposed swings them open.
	_cover_l = _find_named(parts["Body"], "CoreCoverL")
	_cover_r = _find_named(parts["Body"], "CoreCoverR")
	for cv in [_cover_l, _cover_r]:
		if cv != null:
			_cover_home[cv] = [cv.position, cv.rotation]
	if _core != null:
		_core_home_z = _core.position.z
	return true

func _find_named(node: Node, target: String) -> Node3D:
	if node.name == target:
		return node as Node3D
	for c in node.get_children():
		var hit := _find_named(c, target)
		if hit != null:
			return hit
	return null

func _apply_flash(on: bool) -> void:
	_flash_on = on
	_body_mat.albedo_color = Color(0.7, 0.4, 0.32) if on else _body_color
	for e in _flash_extra:
		(e["mat"] as StandardMaterial3D).albedo_color = Color(0.7, 0.4, 0.32) if on else (e["base"] as Color)

func _radial_texture() -> Texture2D:
	var size := 128
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var center := Vector2(size, size) * 0.5
	for y in size:
		for x in size:
			var d := Vector2(x, y).distance_to(center) / (size * 0.5)
			var a := clampf(1.0 - d, 0.0, 1.0)
			a = a * a
			img.set_pixel(x, y, Color(1, 1, 1, a))
	return ImageTexture.create_from_image(img)

func core_world_position() -> Vector3:
	return _core.global_position

func _build_skill_visuals() -> void:
	var tele_col: Color = spec.get("tele_color", Color(1.0, 0.2, 0.05))
	# Telegraph: translucent disc + shrinking inner disc (timing cue).
	var ring_mat := StandardMaterial3D.new()
	ring_mat.albedo_color = Color(tele_col.r, tele_col.g, tele_col.b, 0.5)
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_telegraph_ring = MeshInstance3D.new()
	var rm := CylinderMesh.new()
	rm.top_radius = _area_radius
	rm.bottom_radius = _area_radius
	rm.height = 0.06
	_telegraph_ring.mesh = rm
	_telegraph_ring.material_override = ring_mat
	_telegraph_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_telegraph_ring.visible = false

	var inner_mat := StandardMaterial3D.new()
	inner_mat.albedo_color = Color(tele_col.r, tele_col.g, tele_col.b, 0.68)
	inner_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	inner_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_telegraph_inner = MeshInstance3D.new()
	var im := CylinderMesh.new()
	im.top_radius = _area_radius
	im.bottom_radius = _area_radius
	im.height = 0.08
	_telegraph_inner.mesh = im
	_telegraph_inner.material_override = inner_mat
	_telegraph_inner.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_telegraph_inner.visible = false

	# Bright outline at the exact blast radius: the boundary must read
	# instantly, even on a small phone screen in daylight.
	var edge_mat := StandardMaterial3D.new()
	edge_mat.albedo_color = Color(tele_col.r, tele_col.g, tele_col.b, 0.95)
	edge_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	edge_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_telegraph_edge = MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = _area_radius - 0.1
	tm.outer_radius = _area_radius + 0.1
	tm.rings = 64
	tm.ring_segments = 6
	_telegraph_edge.mesh = tm
	_telegraph_edge.scale.y = 0.15
	_telegraph_edge.material_override = edge_mat
	_telegraph_edge.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_telegraph_edge.visible = false

	# Timing ring (v11): a unit ring AT the blast radius, scaled up
	# at the telegraph's start and contracting so it lands exactly
	# on the edge torus at the firing instant. White-cyan and
	# additive so it reads as a guide, not as part of the blast.
	_telegraph_timing_mat = StandardMaterial3D.new()
	_telegraph_timing_mat.albedo_color = Color(0.85, 0.98, 1.0, 0.4)
	_telegraph_timing_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_telegraph_timing_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_telegraph_timing_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_telegraph_timing = MeshInstance3D.new()
	var ttm := TorusMesh.new()
	ttm.inner_radius = _area_radius - 0.07
	ttm.outer_radius = _area_radius + 0.07
	ttm.rings = 64
	ttm.ring_segments = 6
	_telegraph_timing.mesh = ttm
	_telegraph_timing.scale.y = 0.15
	_telegraph_timing.material_override = _telegraph_timing_mat
	_telegraph_timing.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_telegraph_timing.visible = false

	# Fire pillar shown at the moment of firing (flame core):
	# a shader column of rising, churning flame with a white-hot
	# heart (v8) instead of the old flat emissive cylinder.
	_pillar_mat = ShaderMaterial.new()
	_pillar_mat.shader = _flame_shader()
	_pillar = MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = _area_radius * 0.92
	pm.bottom_radius = _area_radius
	pm.height = 7.0
	pm.cap_top = false
	pm.cap_bottom = false
	pm.radial_segments = 24
	_pillar.mesh = pm
	_pillar.material_override = _pillar_mat
	_pillar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_pillar.visible = false

	# Lightning bolt (lightning core): jagged ribbon arcs with
	# branches, regenerated at every strike (v8) -- the smooth
	# cylinder "sheath" of the old build never read as lightning.
	_bolt = Node3D.new()
	_bolt.visible = false
	_bolt_core_mat = StandardMaterial3D.new()
	_bolt_core_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_bolt_core_mat.albedo_color = Color(0.95, 1.0, 1.0, 0.95)
	_bolt_core_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_bolt_core_mat.emission_enabled = true
	_bolt_core_mat.emission = Color(0.9, 0.98, 1.0)
	_bolt_core_mat.emission_energy_multiplier = 4.0
	_bolt_core_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_bolt_glow_mat = StandardMaterial3D.new()
	_bolt_glow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_bolt_glow_mat.albedo_color = Color(0.4, 0.85, 1.0, 0.3)
	_bolt_glow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_bolt_glow_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_bolt_glow_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_regenerate_bolt()

	# Charge lane: a glowing strip on the ground during the windup, so
	# the charge line can be read and sidestepped (or intercepted).
	var lane_mat := StandardMaterial3D.new()
	lane_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lane_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	lane_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	lane_mat.albedo_color = Color(tele_col.r, tele_col.g, tele_col.b, 0.3)
	_lane = MeshInstance3D.new()
	var lm := BoxMesh.new()
	lm.size = Vector3(2.4, 0.05, 1.0)
	_lane.mesh = lm
	_lane.material_override = lane_mat
	_lane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_lane.visible = false

func _attach_skill_visuals() -> void:
	# Telegraph/pillar/bolt/lane live in the arena (parent), in world space.
	if _telegraph_ring.get_parent() == null:
		get_parent().add_child(_telegraph_ring)
		get_parent().add_child(_telegraph_inner)
		get_parent().add_child(_telegraph_edge)
		get_parent().add_child(_telegraph_timing)
		get_parent().add_child(_pillar)
		get_parent().add_child(_bolt)
		get_parent().add_child(_lane)

func _hide_skill_visuals() -> void:
	_telegraph_ring.visible = false
	_telegraph_inner.visible = false
	_telegraph_edge.visible = false
	_telegraph_timing.visible = false
	_pillar.visible = false
	_bolt.visible = false
	_lane.visible = false

## Current world radius of the timing ring, or -1 while no timing
## guide is up. Verification reads this to prove the ring lands on
## the blast radius exactly at the firing instant.
func telegraph_timing_radius() -> float:
	if _telegraph_timing == null or not _telegraph_timing.visible:
		return -1.0
	return _area_radius * _telegraph_timing.scale.x

## Drive the timing ring for the current telegraph fraction
## (frac = time remaining / duration, 1 -> 0): the ring's radius
## eases from TIMING_START x the blast radius down to exactly the
## blast radius, brightening as the instant approaches.
func _update_timing_ring(frac: float, center: Vector3, y := 0.09) -> void:
	var k := lerpf(1.0, TIMING_START, clampf(frac, 0.0, 1.0))
	_telegraph_timing.global_position = center + Vector3(0, y, 0)
	_telegraph_timing.scale = Vector3(k, 0.15, k)
	_telegraph_timing_mat.albedo_color.a = lerpf(0.95, 0.35, clampf(frac, 0.0, 1.0))
	_telegraph_timing.visible = true

# ------------------------------------------------- condition display

## The in-world progress label over the core (v11): main feeds it
## compact text ("how much more" for the focused variation) so the
## condition can be tracked without opening the HUD panel.
func _build_condition_label() -> void:
	_cond_label = Label3D.new()
	_cond_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_cond_label.pixel_size = 0.0058
	_cond_label.font_size = 58
	_cond_label.outline_size = 12
	_cond_label.outline_modulate = Color(0, 0, 0, 0.85)
	_cond_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_cond_label.modulate = Color(0.92, 0.96, 1.0)
	var path := "res://assets/noto-sans-jp-v57-japanese-regular.ttf"
	if ResourceLoader.exists(path):
		_cond_label.font = load(path) as Font
	_cond_label.position = Vector3(0, 4.5 * float(spec.get("scale", 1.0)), 0)
	_cond_label.visible = false
	add_child(_cond_label)

func set_condition_display(text: String, ready: bool) -> void:
	_cond_text = text
	if _cond_label == null:
		return
	_cond_label.text = text
	_cond_label.modulate = Color(1.0, 0.85, 0.3) if ready else Color(0.92, 0.96, 1.0)
	_cond_label.visible = text != "" and hp > 0.0

func condition_display_text() -> String:
	return _cond_text

func condition_label_visible() -> bool:
	return _cond_label != null and _cond_label.visible

## The flame-pillar shader: two octaves of value noise scrolling
## upward make the column churn and rise; the heart of the column
## (high noise, low height) burns near-white. Alpha comes from the
## noise body, so the silhouette flickers instead of ending at a
## hard cylinder wall. Heat shimmer on the air around it would need
## a screen-space refraction pass the Compatibility renderer does
## not offer; the churning silhouette is the approximation.
func _flame_shader() -> Shader:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;
uniform vec4 hot : source_color = vec4(1.0, 0.40, 0.05, 1.0);
uniform vec4 heart : source_color = vec4(1.0, 0.86, 0.50, 1.0);
uniform float intensity = 1.0;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
void fragment() {
	float rise = TIME * 1.9;
	float n = vnoise(vec2(UV.x * 9.0, UV.y * 3.5 - rise)) * 0.62
		+ vnoise(vec2(UV.x * 23.0 + 7.0, UV.y * 8.0 - rise * 1.9)) * 0.38;
	float body = smoothstep(0.24, 0.80, n + 0.22);
	float vert = smoothstep(0.0, 0.16, UV.y) * smoothstep(1.0, 0.80, UV.y);
	float a = body * vert * intensity;
	vec3 col = mix(hot.rgb, heart.rgb, pow(body, 3.5));
	ALBEDO = col * (0.85 + body * 1.25);
	ALPHA = a * 0.8;
}
"""
	return sh

## One ribbon strip along `pts`: a triangle strip whose width runs
## along `side_axis`, so two crossed strips (+X and +Z) read as a
## volumetric arc from any gameplay angle. Geometry only -- the
## ribbon nodes themselves are pooled (see _regenerate_bolt).
func _ribbon_mesh(pts: Array, width: float, side_axis: Vector3) -> ImmediateMesh:
	var im := ImmediateMesh.new()
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in pts.size():
		var p: Vector3 = pts[i]
		var dir := Vector3.DOWN
		if i + 1 < pts.size():
			dir = (pts[i + 1] as Vector3) - p
		elif i > 0:
			dir = p - (pts[i - 1] as Vector3)
		var side := side_axis - dir.normalized() * side_axis.dot(dir.normalized())
		if side.length() < 0.01:
			side = Vector3.RIGHT
		side = side.normalized() * width * 0.5
		im.surface_add_vertex(p - side)
		im.surface_add_vertex(p + side)
	im.surface_end()
	return im

## Rebuild the lightning bolt: a jagged main channel from the sky
## to the telegraph centre (mid-displacement random walk) plus two
## shorter branches. Called at build time and at every strike, so
## no two bolts share a silhouette.
func _regenerate_bolt() -> void:
	# The eight ribbon nodes are created once and reused; only the
	# (inherently random) ImmediateMesh geometry is rebuilt per
	# strike, so a cast no longer frees/allocates a node set.
	if _bolt_ribbons.is_empty():
		for i in 8:
			var mi := MeshInstance3D.new()
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_bolt.add_child(mi)
			_bolt_ribbons.append(mi)
	var jobs: Array = []  # [pts, width, mat, side_axis] in node order
	var pts: Array = []
	var n := 8
	var pos := Vector3(0, 5.0, 0)
	pts.append(pos)
	for i in range(1, n):
		var t := float(i) / float(n - 1)
		var spread := sin(t * PI) * 0.55
		pos = Vector3(randf_range(-spread, spread), 5.0 - 10.0 * t, randf_range(-spread, spread))
		pts.append(pos)
	pts[pts.size() - 1] = Vector3(0, -5.0, 0)
	for axis in [Vector3.RIGHT, Vector3.FORWARD]:
		jobs.append([pts, 0.16, _bolt_core_mat, axis])
		jobs.append([pts, 0.62, _bolt_glow_mat, axis])
	for b in 2:
		var start_i := 2 + b * 2
		var bp: Array = [pts[start_i]]
		var bp_pos: Vector3 = pts[start_i]
		var bdir := Vector3(randf_range(-1.0, 1.0), -0.7, randf_range(-1.0, 1.0)).normalized()
		for k in 3:
			bp_pos += bdir * randf_range(0.7, 1.2) + Vector3(randf_range(-0.2, 0.2), 0, randf_range(-0.2, 0.2))
			bp.append(bp_pos)
		for axis in [Vector3.RIGHT, Vector3.FORWARD]:
			jobs.append([bp, 0.07, _bolt_core_mat, axis])
	for i in jobs.size():
		var job: Array = jobs[i]
		var rmi := _bolt_ribbons[i] as MeshInstance3D
		rmi.mesh = _ribbon_mesh(job[0], job[1], job[3])
		rmi.material_override = job[2]

## The missed steal, staged (v8): the core does not just go dark --
## it SHATTERS. Bright shards burst out of the housing, tumble,
## fall and die, and only then does the light fail.
func _spawn_core_shards() -> void:
	_spawn_shards_at(core_world_position(),
		spec.get("core_color", Color(1.0, 0.35, 0.03)), 12)

func _spawn_shards_at(at: Vector3, col: Color, count: int) -> void:
	for i in count:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		var s := randf_range(0.07, 0.17)
		bm.size = Vector3(s, s * 1.6, s * 0.6)
		mi.mesh = bm
		var m := StandardMaterial3D.new()
		m.albedo_color = col * 0.7
		m.emission_enabled = true
		m.emission = col
		m.emission_energy_multiplier = 2.6
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		get_parent().add_child(mi)
		mi.global_position = at + Vector3(randf_range(-0.2, 0.2), randf_range(-0.2, 0.2), randf_range(-0.2, 0.2))
		var vel := Vector3(randf_range(-2.6, 2.6), randf_range(1.5, 4.5), randf_range(-2.6, 2.6))
		_shards.append({"node": mi, "vel": vel,
			"spin": Vector3(randf_range(-9, 9), randf_range(-9, 9), randf_range(-9, 9)), "t": 0.0})

func _update_shards(delta: float) -> void:
	for i in range(_shards.size() - 1, -1, -1):
		var e: Dictionary = _shards[i]
		e["t"] = float(e["t"]) + delta
		var t := float(e["t"])
		var mi := e["node"] as MeshInstance3D
		var vel := e["vel"] as Vector3
		vel.y -= 12.0 * delta
		e["vel"] = vel
		mi.global_position += vel * delta
		if mi.global_position.y < 0.1:
			mi.global_position.y = 0.1
			vel.y = absf(vel.y) * 0.35
			vel.x *= 0.7
			vel.z *= 0.7
			e["vel"] = vel
		var spin := e["spin"] as Vector3
		mi.rotation += spin * delta
		var k := clampf(1.0 - t / 0.9, 0.0, 1.0)
		mi.scale = Vector3.ONE * (0.3 + 0.7 * k)
		((mi.material_override) as StandardMaterial3D).emission_energy_multiplier = 2.6 * k
		if t >= 0.9:
			mi.queue_free()
			_shards.remove_at(i)
			continue
		_shards[i] = e

## Called by main before this boss is freed on a battle change: the
## skill visuals are parented to the arena, not to the boss.
func cleanup_visuals() -> void:
	_dismiss_rubbles()
	for e in _shards:
		if is_instance_valid(e["node"]):
			(e["node"] as Node).queue_free()
	_shards.clear()
	for n in [_telegraph_ring, _telegraph_inner, _telegraph_edge, _telegraph_timing, _pillar, _bolt, _lane]:
		if is_instance_valid(n) and (n as Node).get_parent() != null:
			(n as Node).get_parent().remove_child(n)
			(n as Node).queue_free()

# ---------------------------------------------------------------- lifecycle

func activate(t: Node3D) -> void:
	target = t
	active = true
	_state = State.CHASE
	_attach_skill_visuals()

func set_core_exposed(exposed: bool) -> void:
	_core_exposed = exposed
	_core_mat.emission_energy_multiplier = 4.0 if exposed else 0.8
	if exposed:
		_animate_covers(true)

## Swing the core's armour shutters open (or shut): they slide out
## and rotate forward on their hinges while the core pushes out of
## its housing, so "the core is exposed" reads in the model itself.
func _animate_covers(open: bool, dur := 0.45) -> void:
	if _cover_l == null and _cover_r == null:
		return
	if _cover_tween != null and _cover_tween.is_valid():
		_cover_tween.kill()
	_cover_tween = create_tween()
	_cover_tween.set_parallel(true)
	for pair in [[_cover_l, -1.0], [_cover_r, 1.0]]:
		var cv := pair[0] as Node3D
		if cv == null or not _cover_home.has(cv):
			continue
		var home: Array = _cover_home[cv]
		var hp: Vector3 = home[0]
		var hr: Vector3 = home[1]
		var s := float(pair[1])  # outward sign: L=-1, R=+1
		if open:
			_cover_tween.tween_property(cv, "position:x", hp.x + 0.20 * s, dur)
			_cover_tween.tween_property(cv, "rotation:y", hr.y - 0.85 * s, dur)
		else:
			_cover_tween.tween_property(cv, "position:x", hp.x, dur)
			_cover_tween.tween_property(cv, "rotation:y", hr.y, dur)
	if open and _core != null:
		_cover_tween.tween_property(_core, "position:z", _core_home_z - 0.14, dur)

## Missed-steal death (v8 staging): the core SHATTERS -- shards
## burst out and scatter -- the light flares once and dies, the
## shutters slam shut over the empty housing.
func extinguish_core() -> void:
	_core_dead = true
	_spawn_core_shards()
	_core_light.light_energy = 5.0  # one last flare before the dark
	_animate_covers(false, 0.22)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(_core_mat, "emission_energy_multiplier", 0.0, 0.45)
	tw.tween_property(_core_light, "light_energy", 0.0, 0.5)
	if _core != null:
		tw.tween_property(_core, "scale", Vector3.ONE * 0.3, 0.4)

func motion_state() -> String:
	if hp <= 0.0:
		return "dead"
	match _state:
		State.TELEGRAPH:
			return "cast"
		State.MELEE_WINDUP:
			return "melee_windup"
		State.MELEE_STRIKE:
			return "melee_strike"
		State.CHARGE_WINDUP:
			return "charge_windup"
		State.CHARGE:
			return "charge"
		State.STAGGER:
			return "stagger"
		State.DOWNED:
			return "downed"
		State.CHASE:
			return "walk" if _moving else "idle"
	return "idle"

# ---------------------------------------------------------------- process

func _physics_process(delta: float) -> void:
	_flash = maxf(0.0, _flash - delta)
	if _flash <= 0.0 and _flash_on:
		_apply_flash(false)
	_flinch = maxf(0.0, _flinch - delta)
	_melee_cooldown = maxf(0.0, _melee_cooldown - delta)
	_electrocuted_t = maxf(0.0, _electrocuted_t - delta)
	_slow_t = maxf(0.0, _slow_t - delta)
	# Gravity flip (gravity core): while enraged she periodically
	# warns, then reverses the sky for FLIP_TIME seconds. Warning
	# and flip progression run even between states; only the
	# countdown to the next flip needs her active and enraged.
	if _flip_t > 0.0:
		_flip_t -= delta
		if _flip_t <= 0.0:
			emit_signal("gravity_flip_ended")
			_flip_timer = FLIP_INTERVAL
	elif _flip_warn_t > 0.0:
		_flip_warn_t -= delta
		if _flip_warn_t <= 0.0:
			_flip_t = FLIP_TIME
			emit_signal("gravity_flip_started")
	elif active and enraged and hp > 0.0 and _state != State.DOWNED \
			and String(spec.get("core_id", "")) == "gravity":
		_flip_timer -= delta
		if _flip_timer <= 0.0:
			_flip_warn_t = 1.0
			emit_signal("gravity_flip_warning")
	if _pillar_timer > 0.0:
		_pillar_timer -= delta
		if _pillar_mat != null:
			# Eruption curve: full force instantly, dying over the
			# last third of the burn.
			_pillar_mat.set_shader_parameter("intensity", clampf(_pillar_timer / 0.14, 0.0, 1.0))
		if _pillar_timer <= 0.0:
			_pillar.visible = false
	_update_shards(delta)
	if _bolt_timer > 0.0:
		_bolt_timer -= delta
		_bolt.scale = Vector3(randf_range(0.8, 1.25), 1.0, randf_range(0.8, 1.25))
		if _bolt_timer <= 0.0:
			_bolt.visible = false
	if _core_exposed:
		_core_pulse += delta * 6.0
		var s := 1.0 + 0.18 * sin(_core_pulse)
		_core.scale = Vector3(s, s, s)
	_moving = false

	if not active or hp <= 0.0 or target == null:
		velocity = Vector3.ZERO
		return

	var to_target: Vector3 = target.global_position - global_position
	to_target.y = 0.0
	var dist := to_target.length()
	var speed := _speed_enraged if enraged else _speed
	if _slow_t > 0.0:
		speed *= _slow_factor

	match _state:
		State.CHASE:
			if dist > 0.1:
				rotation.y = lerp_angle(rotation.y, atan2(to_target.x, to_target.z) + PI, 1.0 - pow(0.001, delta))
			var planar := Vector3.ZERO
			if dist > _melee_range * 0.9:
				planar = to_target.normalized() * speed
				_moving = true
			velocity = Vector3(planar.x, -9.8 if not is_on_floor() else 0.0, planar.z)
			move_and_slide()
			_clamp_to_arena()
			if dist <= _melee_range and _melee_cooldown <= 0.0:
				_melee_chain_left = _melee_chain_e if enraged else _melee_chain_n
				# A broken arm never strikes: start with the sound one.
				_melee_use_left_arm = _arm_broken["arm_r"] and not _arm_broken["arm_l"]
				if _arm_broken["arm_r"] and _arm_broken["arm_l"]:
					_melee_chain_left = 1  # both cores gone: a single body slam
				_begin_melee_windup(_melee_windup)
			if _state == State.CHASE:
				_skill_timer -= delta
				if _skill_timer <= 0.0 and dist <= SKILL_RANGE:
					if _seq_continue:
						_seq_continue = false
						_begin_telegraph(_telegraph_chain_t)
					elif _has_charge and _next_is_charge and dist > _melee_range + 1.2:
						_next_is_charge = false
						_charge_chain_left = 1 if enraged else 0
						_begin_charge()
					else:
						if _has_charge:
							_next_is_charge = true
						_begin_skill_sequence()
		State.MELEE_WINDUP:
			velocity = Vector3.ZERO
			_windup_timer -= delta
			if _windup_timer <= 0.0:
				_do_melee_strike(dist)
		State.MELEE_STRIKE:
			velocity = Vector3.ZERO
			_strike_timer -= delta
			if _strike_timer <= 0.0:
				if _melee_chain_left > 0 and dist <= _melee_range + 1.4:
					var other_broken: bool = _arm_broken["arm_r"] if _melee_use_left_arm else _arm_broken["arm_l"]
					if not other_broken:
						_melee_use_left_arm = not _melee_use_left_arm
					_begin_melee_windup(_melee_windup_chain)
				else:
					_melee_cooldown = _melee_cooldown_t
					_state = State.CHASE
		State.TELEGRAPH:
			velocity = Vector3.ZERO
			_telegraph_timer -= delta
			var frac := clampf(_telegraph_timer / _telegraph_duration, 0.0, 1.0)
			_telegraph_inner.scale = Vector3(frac, 1.0, frac)
			_update_timing_ring(frac, _telegraph_center)
			if _telegraph_timer <= 0.0:
				_fire_skill()
		State.CHARGE_WINDUP:
			velocity = Vector3.ZERO
			_charge_windup_timer -= delta
			# The timing ring collapses onto the boss: when it closes,
			# the charge launches (the counter window's "when").
			var cfrac := clampf(_charge_windup_timer / _charge_windup_duration, 0.0, 1.0)
			var cr := lerpf(1.7, 3.6, cfrac) / _area_radius
			_telegraph_timing.global_position = global_position + Vector3(0, 0.09, 0)
			_telegraph_timing.scale = Vector3(cr, 0.15, cr)
			_telegraph_timing_mat.albedo_color.a = lerpf(0.95, 0.35, cfrac)
			_telegraph_timing.visible = true
			if _charge_windup_timer <= 0.0:
				_lane.visible = false
				_telegraph_timing.visible = false
				_state = State.CHARGE
				_charge_timer = CHARGE_TIME
				_charge_hit_done = false
				emit_signal("charge_started")
		State.CHARGE:
			velocity = Vector3(_charge_dir.x * _charge_speed, -9.8 if not is_on_floor() else 0.0, _charge_dir.z * _charge_speed)
			move_and_slide()
			_moving = true
			if not _charge_hit_done and dist <= 1.9:
				_charge_hit_done = true
				if target.has_method("take_damage"):
					target.take_damage(_charge_damage * (0.5 if _spear_broken else 1.0), global_position)
				emit_signal("ground_slam", target.global_position)
			_charge_timer -= delta
			var flat := Vector3(global_position.x, 0.0, global_position.z)
			if _charge_timer <= 0.0 or flat.length() >= ARENA_RADIUS - 0.4:
				_end_charge()
		State.DOWNED:
			velocity = Vector3.ZERO
			_downed_timer -= delta
			if _downed_timer <= 0.0:
				_state = State.CHASE
				_skill_timer = maxf(_skill_timer, 1.2)
		State.STAGGER:
			velocity = Vector3.ZERO
			_stagger_timer -= delta
			if _stagger_timer <= 0.0:
				if _after_stagger == "charge" and _charge_chain_left > 0:
					_charge_chain_left -= 1
					_begin_charge()
				else:
					_state = State.CHASE
					_skill_timer = maxf(_skill_timer, 0.9)

func _begin_melee_windup(duration: float) -> void:
	_state = State.MELEE_WINDUP
	_windup_duration = duration
	_windup_timer = duration
	# Aim once, here at the windup's start, then lock (v12): the
	# boss visibly squares up to where the player stands NOW, and
	# the facing never updates again until the strike is done --
	# so a sidestep during the windup is a guaranteed dodge.
	if target:
		var look := Vector3(target.global_position.x, global_position.y, target.global_position.z)
		if look.distance_to(global_position) > 0.05:
			look_at(look, Vector3.UP)

func _do_melee_strike(dist: float) -> void:
	_state = State.MELEE_STRIKE
	_strike_timer = 0.3
	_melee_chain_left -= 1
	var hand_pos := global_position + -global_transform.basis.z * 2.6 + Vector3(0, 0.2, 0)
	emit_signal("ground_slam", hand_pos)
	emit_signal("melee_struck", hand_pos)
	if dist <= _melee_range + 0.5 and _target_in_front():
		if target.has_method("take_damage"):
			var dmg := _melee_damage
			if _arm_broken["arm_r"] and _arm_broken["arm_l"]:
				dmg *= 0.55  # no arms left to swing: the slam is weaker
			target.take_damage(dmg, global_position)

## The slam lands in a frontal arc only (v12): the boss never
## re-aims once the windup starts (rotation happens in CHASE
## only), so stepping beside or behind it during the windup is a
## clean dodge -- the same rule the mobs follow.
func _target_in_front() -> bool:
	if target == null:
		return false
	var fwd := -global_transform.basis.z
	fwd.y = 0.0
	var to := target.global_position - global_position
	to.y = 0.0
	if fwd.length() < 0.01 or to.length() < 0.01:
		return true
	return fwd.normalized().dot(to.normalized()) >= 0.31

func _clamp_to_arena() -> void:
	global_position = MeshKit.clamp_to_radius(global_position, Vector3.ZERO, ARENA_RADIUS)

# ---------------------------------------------------------------- skill

func _default_telegraph_time() -> float:
	return _telegraph_t_e if enraged else _telegraph_t

func _begin_skill_sequence() -> void:
	_seq_left = _seq_e if enraged else _seq_n
	_begin_telegraph(_default_telegraph_time())

func _begin_telegraph(duration := -1.0) -> void:
	_attach_skill_visuals()
	_state = State.TELEGRAPH
	_telegraph_duration = duration if duration > 0.0 else _default_telegraph_time()
	_telegraph_timer = _telegraph_duration
	_telegraph_center = target.global_position
	_telegraph_center.y = 0.0
	_telegraph_ring.global_position = _telegraph_center + Vector3(0, 0.05, 0)
	_telegraph_inner.global_position = _telegraph_center + Vector3(0, 0.06, 0)
	_telegraph_edge.global_position = _telegraph_center + Vector3(0, 0.07, 0)
	_telegraph_ring.visible = true
	_telegraph_inner.visible = true
	_telegraph_edge.visible = true
	_telegraph_inner.scale = Vector3.ONE
	_update_timing_ring(1.0, _telegraph_center)
	emit_signal("skill_telegraphed", _telegraph_center)

func _fire_skill() -> void:
	_telegraph_ring.visible = false
	_telegraph_inner.visible = false
	_telegraph_edge.visible = false
	_telegraph_timing.visible = false
	if _area_tag == "rubble":
		# Gravity core: the telegraph marks where the thrown rubble
		# will land. The damage (and its just-dodge judgement) happens
		# at landing, via the rubble's own signal.
		_spawn_rubble()
	elif _area_tag == "strike":
		_regenerate_bolt()
		_bolt.global_position = _telegraph_center + Vector3(0, 5.0, 0)
		_bolt.visible = true
		_bolt_timer = 0.22
		if _arc_core != null:
			_arc_core.restart()
		emit_signal("skill_fired", _telegraph_center, _area_radius, _area_tag)
	else:
		_pillar.global_position = _telegraph_center + Vector3(0, 3.5, 0)
		_pillar.visible = true
		_pillar_timer = 0.35
		emit_signal("skill_fired", _telegraph_center, _area_radius, _area_tag)
	_state = State.CHASE
	if _seq_left > 1:
		_seq_left -= 1
		_seq_continue = true
		_skill_timer = 0.5
	else:
		_seq_left = 0
		_skill_timer = _skill_interval_e if enraged else _skill_interval

# ---------------------------------------------------------------- rubble (gravity core)

## Gravia throws a chunk of the ruins themselves. It arcs to the
## telegraphed point; the player can bat it back mid-flight.
func _spawn_rubble() -> void:
	var r := Rubble.new()
	get_parent().add_child(r)
	var from := global_position + Vector3(0, 3.1, 0) + -global_transform.basis.z * 0.6
	r.setup(self, from, _telegraph_center)
	r.landed.connect(_on_rubble_landed)
	r.hit_boss.connect(_on_rubble_hit_boss)
	_active_rubbles.append(r)

func _on_rubble_landed(r: Rubble) -> void:
	_active_rubbles.erase(r)
	emit_signal("ground_slam", r.target_point)
	emit_signal("skill_fired", r.target_point, _area_radius, "rubble_land")

func _on_rubble_hit_boss(r: Rubble) -> void:
	_active_rubbles.erase(r)
	emit_signal("rubble_reflected")

func get_active_rubble() -> Rubble:
	for r in _active_rubbles:
		if is_instance_valid(r):
			return r
	return null

func _dismiss_rubbles() -> void:
	for r in _active_rubbles:
		if is_instance_valid(r):
			(r as Rubble).dismiss()
	_active_rubbles.clear()

# ---------------------------------------------------------------- charge

func _begin_charge() -> void:
	_attach_skill_visuals()
	if _arc_tip != null:
		_arc_tip.restart()
	_state = State.CHARGE_WINDUP
	_charge_windup_duration = CHARGE_WINDUP_ENRAGED if enraged else CHARGE_WINDUP
	_charge_windup_timer = _charge_windup_duration
	if target:
		var to: Vector3 = target.global_position - global_position
		to.y = 0.0
		_charge_dir = to.normalized() if to.length() > 0.1 else -global_transform.basis.z
	else:
		_charge_dir = -global_transform.basis.z
	rotation.y = atan2(_charge_dir.x, _charge_dir.z) + PI
	# Show the lane the charge will travel.
	var len := clampf(global_position.distance_to(target.global_position) + 4.0, 6.0, 22.0) if target else 10.0
	_lane.scale = Vector3(1.0, 1.0, len)
	_lane.global_position = global_position + _charge_dir * (len * 0.5) + Vector3(0, 0.09, 0)
	_lane.rotation.y = atan2(_charge_dir.x, _charge_dir.z) + PI
	_lane.visible = true

func _end_charge() -> void:
	# Brief recovery after a charge; while enraged, one follow-up
	# charge is chained after this pause (re-aimed at the player).
	_after_stagger = "charge" if _charge_chain_left > 0 else "chase"
	_stagger_timer = STAGGER_WALL
	_state = State.STAGGER
	_skill_timer = maxf(_skill_timer, (_skill_interval_e if enraged else _skill_interval) * 0.7)

func _enter_stagger(duration: float) -> void:
	_after_stagger = "chase"
	_stagger_timer = duration
	_state = State.STAGGER
	_lane.visible = false
	_telegraph_timing.visible = false

# ---------------------------------------------------------------- motion

func _process(delta: float) -> void:
	_time += delta
	# Near-break part cores throb (v11): under 35% HP the core's
	# emission and size pulse hard, so "a few more hits" reads from
	# across the arena even before the gauge is checked.
	for pid in _parts:
		var pe: Dictionary = _parts[pid]
		if bool(pe["broken"]):
			continue
		var pfrac := float(pe["hp"]) / maxf(1.0, float(pe["max_hp"]))
		if pfrac < 0.35:
			var pulse := 0.5 + 0.5 * sin(_time * 10.0)
			(pe["mat"] as StandardMaterial3D).emission_energy_multiplier = 3.6 + 2.2 * pulse
			var ps := 1.0 + 0.13 * pulse
			(pe["node"] as Node3D).scale = Vector3(ps, ps, ps)
	# Neutral: slow heavy sway, core breathing.
	var t_body := Vector3(0.02 * sin(_time * 0.6), 0.0, 0.03 * sin(_time * 0.45))
	var t_head := Vector3.ZERO
	var t_arm_r := Vector3(0.06 * sin(_time * 0.6), 0, -0.05)
	var t_arm_l := Vector3(-0.06 * sin(_time * 0.6), 0, 0.05)
	var t_rig_y := 0.05 * sin(_time * 0.9)
	if _hover:
		# Floating frame: the whole rig rides a slow gravity swell,
		# in every state, instead of standing on the ground.
		t_rig_y = 0.24 + 0.09 * sin(_time * 1.35)
	var blend := 8.0
	if not _core_exposed and hp > 0.0:
		if _state == State.STAGGER:
			_core_mat.emission_energy_multiplier = 2.6 + 1.3 * sin(_time * 26.0)  # flickering, vulnerable
			_core_light.light_energy = 2.2 + 0.9 * sin(_time * 26.0)
		else:
			_core_mat.emission_energy_multiplier = (1.5 if enraged else 0.8) + 0.25 * sin(_time * 2.2)
			_core_light.light_energy = (2.6 if enraged else 1.7) + 0.4 * sin(_time * 2.2)

	var state := motion_state()
	match state:
		"walk":
			_walk_phase += delta * (3.4 if enraged else 2.6)
			var s := sin(_walk_phase)
			t_rig_y = -absf(s) * 0.09
			t_body.z = s * 0.045
			t_body.x = 0.05
			t_arm_r.x = s * 0.16
			t_arm_l.x = -s * 0.16
			t_head.x = 0.04
			blend = 12.0
			if _hover:
				t_rig_y = 0.24 + 0.07 * sin(_time * 1.35)  # glide, no footfalls
			var down := s < -0.85
			if down and not _was_step_down and not _hover:
				emit_signal("stepped")
			_was_step_down = down
		"cast":
			# Both arms rise with the telegraph: the cast reads in motion.
			var prog := 1.0 - clampf(_telegraph_timer / _telegraph_duration, 0.0, 1.0)
			t_arm_r = Vector3(lerpf(0.0, 2.7, prog), 0, -0.35 * prog)
			t_arm_l = Vector3(lerpf(0.0, 2.45, prog), 0, 0.35 * prog)
			t_head.x = -0.3 * prog
			t_body.x = -0.06 * prog
			t_rig_y = 0.22 * prog
			_core_mat.emission_energy_multiplier = lerpf(1.0, 3.4, prog)
			_core_light.light_energy = lerpf(1.4, 4.5, prog)
			blend = 16.0
		"melee_windup":
			# Big anticipation: striking arm goes high, torso twists away.
			var prog := 1.0 - clampf(_windup_timer / _windup_duration, 0.0, 1.0)
			var wind_arm := Vector3(lerpf(0.0, 2.95, prog), 0, -0.25 * prog)
			var rest_arm := Vector3(lerpf(0.0, 0.5, prog), 0, 0.3 * prog)
			if _melee_use_left_arm:
				t_arm_l = wind_arm
				t_arm_r = rest_arm
			else:
				t_arm_r = wind_arm
				t_arm_l = rest_arm
			t_body.y = -0.38 * prog
			t_body.x = -0.1 * prog
			t_head.y = 0.2 * prog
			# v12: the core visibly charges with the windup, the
			# same cue language as the cast and the charge.
			if not _core_exposed:
				_core_mat.emission_energy_multiplier = lerpf(1.0, 3.2, prog)
				_core_light.light_energy = lerpf(1.4, 4.2, prog)
			blend = 14.0
		"melee_strike":
			# The slam: arm crashes down, torso pitches into it.
			var slam := Vector3(0.55, 0, 0.1)
			var up := Vector3(2.6, 0, -0.3)
			if _melee_use_left_arm:
				t_arm_l = slam
				t_arm_r = up * 0.3
			else:
				t_arm_r = slam
				t_arm_l = up * 0.3
			t_body.x = 0.3
			t_body.y = 0.15
			t_rig_y = -0.12
			blend = 42.0
		"charge_windup":
			# Crouched coil, arms swept back: the charge is coming.
			var prog := 1.0 - clampf(_charge_windup_timer / (CHARGE_WINDUP_ENRAGED if enraged else CHARGE_WINDUP), 0.0, 1.0)
			t_body.x = 0.38 * prog
			t_rig_y = -0.34 * prog
			t_arm_r.x = -0.7 * prog
			t_arm_l.x = -0.7 * prog
			t_head.x = -0.15 * prog
			if _has_spear:
				# The spear arm rises to aim instead of coiling: the
				# thrust is telegraphed by the spear itself.
				t_arm_r = Vector3(lerpf(0.0, 1.15, prog), 0, -0.12 * prog)
			_core_mat.emission_energy_multiplier = lerpf(1.0, 3.6, prog)
			_core_light.light_energy = lerpf(1.4, 5.0, prog)
			blend = 16.0
		"charge":
			t_body.x = 0.52
			t_arm_r.x = -0.9
			t_arm_l.x = -0.9
			if _has_spear:
				# Spear levelled forward: the charge IS the thrust.
				t_arm_r = Vector3(1.5, 0, -0.05)
			t_head.x = -0.1
			t_rig_y = -0.15 + 0.05 * sin(_time * 30.0)
			blend = 30.0
		"stagger":
			# Kneeling, head down, arms drooping: the punish window.
			t_rig_y = -0.55
			t_head.x = 0.5
			t_body.x = 0.22
			t_arm_r = Vector3(0.75, 0, -0.3)
			t_arm_l = Vector3(0.75, 0, 0.3)
			blend = 10.0
		"downed":
			# Knocked out of the sky: slumped on the ground, wide open.
			t_rig_y = -0.72
			t_head.x = 0.55
			t_body.x = 0.3
			t_arm_r = Vector3(0.8, 0, -0.55)
			t_arm_l = Vector3(0.8, 0, 0.55)
			blend = 8.0
		"dead":
			t_arm_r = Vector3(0.85, 0, -0.4)
			t_arm_l = Vector3(0.85, 0, 0.4)
			t_head.x = 0.4
			blend = 5.0

	if _flinch > 0.0 and hp > 0.0:
		var f := clampf(_flinch / 0.12, 0.0, 1.0)
		t_body.x -= 0.07 * f  # a colossus barely flinches
		t_head.x += 0.08 * f

	if _flip_t > 0.0:
		t_rig_y += 1.1  # during her gravity flip she rides the reversed sky
	if state != "dead":
		# A destroyed arm core leaves the arm hanging dead.
		if _arm_broken["arm_r"]:
			t_arm_r = Vector3(0.85, 0, -0.35)
		if _arm_broken["arm_l"]:
			t_arm_l = Vector3(0.85, 0, 0.35)

	if _arc_tip != null:
		_arc_tip.emitting = (state == "charge" or state == "charge_windup" or state == "cast") and not _spear_broken
		_arc_core.emitting = enraged or state == "cast" or state == "charge_windup"

	var w := clampf(delta * blend, 0.0, 1.0)
	_p_body = Vector3(lerp_angle(_p_body.x, t_body.x, w), lerp_angle(_p_body.y, t_body.y, w), lerp_angle(_p_body.z, t_body.z, w))
	_p_head = Vector3(lerp_angle(_p_head.x, t_head.x, w), lerp_angle(_p_head.y, t_head.y, w), lerp_angle(_p_head.z, t_head.z, w))
	_p_arm_r = Vector3(lerp_angle(_p_arm_r.x, t_arm_r.x, w), lerp_angle(_p_arm_r.y, t_arm_r.y, w), lerp_angle(_p_arm_r.z, t_arm_r.z, w))
	_p_arm_l = Vector3(lerp_angle(_p_arm_l.x, t_arm_l.x, w), lerp_angle(_p_arm_l.y, t_arm_l.y, w), lerp_angle(_p_arm_l.z, t_arm_l.z, w))
	_p_rig_y = lerpf(_p_rig_y, t_rig_y, w)
	_body_p.rotation = _p_body
	_head_p.rotation = _p_head
	_arm_r.rotation = _p_arm_r
	_arm_l.rotation = _p_arm_l
	_rig.position.y = _p_rig_y
	var halo_a := 0.0 if _core_dead else (0.55 if _core_exposed else (0.4 if enraged else 0.26))
	var hm := _core_halo.material_override as StandardMaterial3D
	var hc := hm.albedo_color
	hc.a = halo_a + 0.08 * sin(_time * 2.2)
	hm.albedo_color = hc

# ---------------------------------------------------------------- parts (STEP5)

## Breakable part cores (proposal ch.04 装甲・弱点 / ch.06): a
## glowing core rides each arm pivot (and the spear tip for the
## lightning knight). The player damages a part by standing closer
## to it than to the body's centre and striking -- position IS the
## targeting. A broken arm hangs limp and stops striking; a broken
## spear halves the charge and kills the arcs.
func _build_parts(core_col: Color) -> void:
	for p in spec.get("parts", []):
		var attach := String(p["attach"])
		var pivot: Node3D = null
		var pos := Vector3(0, -1.5, -0.38)
		var radius := 0.30
		if attach == "arm_r":
			pivot = _arm_r
		elif attach == "arm_l":
			pivot = _arm_l
		elif attach == "spear":
			pivot = _arm_r
			pos = Vector3(0, -2.42, -0.05)
			radius = 0.20
		if pivot == null:
			continue
		var mat := StandardMaterial3D.new()
		mat.albedo_color = core_col
		mat.emission_enabled = true
		mat.emission = core_col
		mat.emission_energy_multiplier = 2.6
		var mi := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = radius
		sm.height = radius * 2.0
		mi.mesh = sm
		mi.material_override = mat
		mi.position = pos
		pivot.add_child(mi)
		# A dark housing cup behind the core so it reads as set in.
		var cup := MeshInstance3D.new()
		var cm := SphereMesh.new()
		cm.radius = radius * 1.25
		cm.height = radius * 2.5
		cup.mesh = cm
		cup.material_override = MeshKit.std_mat(Color(0.10, 0.10, 0.13), 0.6)
		cup.position = pos + Vector3(0, 0, 0.10)
		pivot.add_child(cup)
		_parts[String(p["id"])] = {"hp": float(p["hp"]), "max_hp": float(p["hp"]),
			"label": String(p["label"]), "node": mi, "mat": mat, "broken": false,
			"warned": false}

## World positions of the parts that can still be hit.
func part_positions() -> Dictionary:
	var out := {}
	for pid in _parts:
		var e: Dictionary = _parts[pid]
		if not bool(e["broken"]):
			out[pid] = (e["node"] as Node3D).global_position
	return out

func part_hp(part_id: String) -> float:
	return float(_parts[part_id]["hp"]) if _parts.has(part_id) else 0.0

func part_max_hp(part_id: String) -> float:
	return float(_parts[part_id]["max_hp"]) if _parts.has(part_id) else 0.0

## Remaining fraction of a part core (1 = intact, 0 = broken).
func part_frac(part_id: String) -> float:
	if not _parts.has(part_id):
		return 0.0
	var e: Dictionary = _parts[part_id]
	return clampf(float(e["hp"]) / maxf(1.0, float(e["max_hp"])), 0.0, 1.0)

func part_is_broken(part_id: String) -> bool:
	return bool(_parts[part_id]["broken"]) if _parts.has(part_id) else false

func damage_part(part_id: String, amount: float) -> void:
	if not _parts.has(part_id) or hp <= 0.0:
		return
	var e: Dictionary = _parts[part_id]
	if bool(e["broken"]):
		return
	emit_signal("hit_registered", _ctx_airborne)
	_ctx_airborne = false
	e["hp"] = maxf(0.0, float(e["hp"]) - amount)
	_parts[part_id] = e
	var mat := e["mat"] as StandardMaterial3D
	if float(e["hp"]) <= 0.0:
		e["broken"] = true
		_parts[part_id] = e
		mat.emission_energy_multiplier = 0.05
		mat.albedo_color = Color(0.08, 0.08, 0.1)
		_spawn_shards_at((e["node"] as Node3D).global_position,
			spec.get("core_color", Color(1.0, 0.35, 0.03)), 7)
		if part_id == "arm_r" or part_id == "arm_l":
			_arm_broken[part_id] = true
		elif part_id == "spear":
			_spear_broken = true
			if _arc_tip != null:
				_arc_tip.emitting = false
		emit_signal("part_broken", part_id)
	else:
		# The part core flickers harder as it cracks.
		mat.emission_energy_multiplier = 2.6 + 2.2 * (1.0 - float(e["hp"]) / float(e["max_hp"]))
		# Crossing into "almost broken" is announced once (v11):
		# main pairs it with the warning sound and the part gauge
		# turning red, so the last stretch is a visible target.
		if float(e["hp"]) / float(e["max_hp"]) < 0.35 and not bool(e["warned"]):
			e["warned"] = true
			_parts[part_id] = e
			emit_signal("part_near_break", part_id)

## The attacker declares the context of the next hit (from the air
## or not) immediately before damaging; take_damage reports it.
func set_hit_context(airborne: bool) -> void:
	_ctx_airborne = airborne

## Anti-gravity field and similar: a timed speed multiplier.
func apply_slow(factor: float, dur: float) -> void:
	_slow_factor = factor
	_slow_t = maxf(_slow_t, dur)

func is_electrocuted() -> bool:
	return _electrocuted_t > 0.0

func is_flipped() -> bool:
	return _flip_t > 0.0

func is_downed() -> bool:
	return _state == State.DOWNED

## Volt, staged by main: his own lightning, conducted through the
## wet ground, wrecks him -- heavy damage and a long stagger with
## the electrocuted flag up (his rank III finishing window).
func electrocute() -> void:
	if hp <= 0.0 or _electrocuted_t > 0.0:
		return
	_electrocuted_t = 3.5
	emit_signal("electrocuted")
	_enter_stagger(3.5)
	take_damage(30.0)

## Test/screenshot hook: start the gravity flip now.
func debug_start_flip() -> void:
	if _flip_t <= 0.0 and _flip_warn_t <= 0.0:
		_flip_warn_t = 0.6
		emit_signal("gravity_flip_warning")

func _enter_downed() -> void:
	_state = State.DOWNED
	_downed_timer = DOWNED_TIME
	_lane.visible = false
	_hide_telegraph_only()
	emit_signal("toppled")

func _hide_telegraph_only() -> void:
	_telegraph_ring.visible = false
	_telegraph_inner.visible = false
	_telegraph_edge.visible = false
	_telegraph_timing.visible = false

# ---------------------------------------------------------------- damage

func take_damage(amount: float) -> void:
	if hp <= 0.0:
		return
	var airborne_hit := _ctx_airborne
	_ctx_airborne = false
	emit_signal("hit_registered", airborne_hit)
	if _state == State.STAGGER or _state == State.DOWNED:
		amount *= 1.3  # punish window while staggered / downed
	if _hover and airborne_hit and _state != State.DOWNED:
		# Air attacks knock the floating frame out of the sky.
		_topple_hits += 1
		if _topple_hits >= TOPPLE_HITS:
			_topple_hits = 0
			_enter_downed()
	hp = maxf(0.0, hp - amount)
	emit_signal("hp_changed", hp, max_hp)
	_flash = 0.08
	_flinch = 0.12
	_apply_flash(true)
	if hp <= 0.0:
		active = false
		_hide_skill_visuals()
		_dismiss_rubbles()
		_core_light.light_energy = 0.4
		emit_signal("died")
		# Collapse: fall over and sink.
		var tw := create_tween()
		tw.tween_property(self, "rotation:z", deg_to_rad(78.0), 0.7)
		tw.tween_property(self, "position:y", -0.6, 0.8)
		return
	# Counter: a hit taken mid-charge stops the charge cold.
	if _state == State.CHARGE:
		emit_signal("charge_stopped")
		_enter_stagger(STAGGER_COUNTER)
		return
	if not enraged and hp <= max_hp * 0.5:
		enraged = true
		emit_signal("phase_changed")
