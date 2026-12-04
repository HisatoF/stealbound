class_name Mob
extends CharacterBody3D
## A road-section mob, assembled by EnemyData.mob_spec from the same
## parts as the bosses (frame x core x pattern) — never hand-built.
## Mobs are the boss's rehearsal: a caster fires a small version of
## the boss's area skill, a charger rehearses the counter-stop, a
## chaser rehearses melee timing. Stealing stays boss-only for now;
## the spec already carries skill_id for a future expansion.

signal died(mob: Mob)
signal cast_fired(center: Vector3, radius: float, tag: String, damage: float)
signal melee_struck(mob: Mob, at: Vector3)
signal charge_stopped(mob: Mob)

enum State { IDLE, CHASE, MELEE_WINDUP, CAST, CHARGE_WINDUP, CHARGE, STAGGER, DEAD }

const ARENA_LIMIT := 14.6

var spec: Dictionary = {}
var max_hp := 36.0
var hp := 36.0
var target: Node3D

var _state: int = State.IDLE
var _t := 0.0
var _attack_cd := 0.0
var _cast_center := Vector3.ZERO
var _charge_dir := Vector3.ZERO
var _flash := 0.0
var _walk_phase := 0.0
var _dead_t := 0.0
var _beam_t := 0.0

var _rig: Node3D
var _arm_r: Node3D
var _arm_l: Node3D
var _body_mats: Array = []
var _tele_disc: MeshInstance3D
var _tele_mat: StandardMaterial3D
var _beam: MeshInstance3D
var _lane: MeshInstance3D
var _lane_mat: StandardMaterial3D

func _ready() -> void:
	if spec.is_empty():
		spec = EnemyData.mob_spec("imp", "flame", "chase")
	max_hp = float(spec["max_hp"])
	hp = max_hp
	scale = Vector3.ONE * float(spec["scale"])
	add_to_group("hostile")
	var shape := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.5
	cap.height = 1.9
	shape.shape = cap
	shape.position.y = 0.95
	add_child(shape)
	_build_body()
	_build_fx()

func activate(t: Node3D) -> void:
	target = t
	if _state == State.IDLE:
		_state = State.CHASE

func motion_state() -> String:
	match _state:
		State.IDLE: return "idle"
		State.CHASE: return "chase"
		State.MELEE_WINDUP: return "melee_windup"
		State.CAST: return "cast"
		State.CHARGE_WINDUP: return "charge_windup"
		State.CHARGE: return "charge"
		State.STAGGER: return "stagger"
		State.DEAD: return "dead"
	return "?"

# ------------------------------------------------------------------ combat

func take_damage(amount: float) -> void:
	if _state == State.DEAD:
		return
	if _state == State.CHARGE:
		# Counter-stop: a hit during the charge staggers it, exactly
		# like the boss's charge. This is the rehearsal's whole point.
		_state = State.STAGGER
		_t = 1.2
		charge_stopped.emit(self)
	hp -= amount
	_flash = 1.0
	if hp <= 0.0:
		_die()

func _die() -> void:
	_state = State.DEAD
	_dead_t = 0.0
	remove_from_group("hostile")
	_hide_fx()
	died.emit(self)
	for child in get_children():
		if child is CollisionShape3D:
			(child as CollisionShape3D).disabled = true

func _physics_process(delta: float) -> void:
	if _state == State.DEAD:
		_dead_t += delta
		if _dead_t > 0.6:
			queue_free()
		return
	if _state == State.IDLE or target == null:
		return
	_attack_cd = maxf(0.0, _attack_cd - delta)
	if is_on_floor():
		velocity.y = -0.5
	else:
		velocity.y -= 22.0 * delta
	var to: Vector3 = target.global_position - global_position
	to.y = 0.0
	var dist := to.length()
	var dir := to / maxf(dist, 0.001)

	match _state:
		State.CHASE:
			_face_target()
			var move := Vector3.ZERO
			match String(spec["pattern_id"]):
				"cast":
					var keep := float(spec["keep_distance"])
					if dist > keep + 1.0:
						move = dir
					elif dist < keep - 1.5:
						move = -dir
					if _attack_cd <= 0.0 and dist <= 12.0:
						_begin_cast()
				"charge":
					if dist > float(spec["melee_range"]):
						move = dir
					if _attack_cd <= 0.0:
						if dist <= 8.0 and dist > float(spec["melee_range"]):
							_begin_charge_windup()
						elif dist <= float(spec["melee_range"]):
							_begin_melee()
				_:  # chase
					if dist > float(spec["melee_range"]) * 0.8:
						move = dir
					if dist <= float(spec["melee_range"]) and _attack_cd <= 0.0:
						_begin_melee()
			velocity.x = move.x * float(spec["speed"])
			velocity.z = move.z * float(spec["speed"])
		State.MELEE_WINDUP:
			velocity.x = 0.0
			velocity.z = 0.0
			_t -= delta
			if _t <= 0.0:
				_strike()
		State.CAST:
			velocity.x = 0.0
			velocity.z = 0.0
			_t -= delta
			if _t <= 0.0:
				_fire_cast()
		State.CHARGE_WINDUP:
			velocity.x = 0.0
			velocity.z = 0.0
			_t -= delta
			if _t <= 0.0:
				_state = State.CHARGE
				_t = 1.15
				_lane.visible = false
		State.CHARGE:
			velocity.x = _charge_dir.x * float(spec["charge_speed"])
			velocity.z = _charge_dir.z * float(spec["charge_speed"])
			_t -= delta
			move_and_slide()
			_clamp_arena()
			if is_on_wall() or _t <= 0.0:
				_state = State.STAGGER if is_on_wall() else State.CHASE
				_t = 0.8 if is_on_wall() else 0.0
				_attack_cd = float(spec["charge_cooldown"])
				return
			if target and global_position.distance_to(target.global_position) < 1.3:
				target.take_damage(float(spec["charge_damage"]))
				_state = State.CHASE
				_attack_cd = float(spec["charge_cooldown"])
			return
		State.STAGGER:
			velocity.x = 0.0
			velocity.z = 0.0
			_t -= delta
			if _t <= 0.0:
				_state = State.CHASE
	move_and_slide()
	_clamp_arena()

func _clamp_arena() -> void:
	var flat := Vector2(global_position.x, global_position.z)
	if flat.length() > ARENA_LIMIT:
		flat = flat.normalized() * ARENA_LIMIT
		global_position.x = flat.x
		global_position.z = flat.y

func _face_target() -> void:
	if not target:
		return
	var look := Vector3(target.global_position.x, global_position.y, target.global_position.z)
	if look.distance_to(global_position) > 0.05:
		look_at(look, Vector3.UP)

func _begin_melee() -> void:
	_state = State.MELEE_WINDUP
	_t = float(spec["melee_windup"])

func _strike() -> void:
	_state = State.CHASE
	_attack_cd = float(spec["melee_cooldown"])
	melee_struck.emit(self, global_position)
	if target:
		var d := global_position.distance_to(target.global_position)
		if d <= float(spec["melee_range"]) + 0.7:
			target.take_damage(float(spec["melee_damage"]))

func _begin_cast() -> void:
	if String(spec["area_tag"]) == "":
		return
	_state = State.CAST
	_t = float(spec["cast_telegraph"])
	_cast_center = target.global_position
	_cast_center.y = 0.06
	_tele_disc.global_position = _cast_center
	_tele_disc.scale = Vector3.ONE * float(spec["cast_radius"])
	_tele_disc.visible = true

func _fire_cast() -> void:
	_state = State.CHASE
	_attack_cd = float(spec["cast_interval"])
	_tele_disc.visible = false
	_beam.global_position = _cast_center + Vector3(0, 3.5, 0)
	_beam.scale = Vector3.ONE * float(spec["cast_radius"]) * 0.45
	_beam.visible = true
	_beam_t = 0.22
	cast_fired.emit(_cast_center, float(spec["cast_radius"]), String(spec["area_tag"]), float(spec["cast_damage"]))

func _begin_charge_windup() -> void:
	_state = State.CHARGE_WINDUP
	_t = 0.6
	_face_target()
	var to: Vector3 = target.global_position - global_position
	to.y = 0.0
	_charge_dir = to.normalized() if to.length() > 0.05 else -global_transform.basis.z
	var len := 9.0
	_lane.global_position = global_position + _charge_dir * (len * 0.5) + Vector3(0, 0.07, 0)
	_lane.transform = Transform3D(Basis.looking_at(_charge_dir, Vector3.UP), _lane.global_position)
	_lane.scale = Vector3(1.0, 1.0, len)
	_lane.visible = true

# ------------------------------------------------------------------ visuals

func _mat(color: Color, emission := 0.0, rough := 0.85) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = emission
	return m

func _box(parent: Node, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi

func _build_body() -> void:
	_rig = Node3D.new()
	add_child(_rig)
	var body_mat := _mat(spec["body_color"])
	body_mat.emission_enabled = true
	body_mat.emission = Color(1.0, 0.3, 0.2)
	body_mat.emission_energy_multiplier = 0.0
	var trim_mat := _mat(spec["trim_color"])
	trim_mat.emission_enabled = true
	trim_mat.emission = Color(1.0, 0.3, 0.2)
	trim_mat.emission_energy_multiplier = 0.0
	_body_mats = [body_mat, trim_mat]
	# Preferred path: the Blender-built model for this part combo
	# (models/<model_id>.glb, tools/blender/build_enemies.py), hung
	# on the same arm pivots the motion code poses.
	if _attach_model(body_mat, trim_mat):
		return
	var core_mat := _mat(spec["core_color"], 2.6, 0.4)
	var eye_mat := _mat(spec["eye_color"], 3.0, 0.4)
	_box(_rig, Vector3(0.34, 0.7, 0.4), Vector3(-0.24, 0.35, 0), trim_mat)
	_box(_rig, Vector3(0.34, 0.7, 0.4), Vector3(0.24, 0.35, 0), trim_mat)
	_box(_rig, Vector3(1.15, 0.95, 0.62), Vector3(0, 1.18, 0), body_mat)
	# Chest core: the mob's small attribute light.
	var gem := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.17
	sm.height = 0.34
	gem.mesh = sm
	gem.material_override = core_mat
	gem.position = Vector3(0, 1.28, -0.33)
	_rig.add_child(gem)
	_box(_rig, Vector3(0.56, 0.52, 0.56), Vector3(0, 1.95, 0), body_mat)
	_box(_rig, Vector3(0.1, 0.07, 0.05), Vector3(-0.14, 1.98, -0.29), eye_mat)
	_box(_rig, Vector3(0.1, 0.07, 0.05), Vector3(0.14, 1.98, -0.29), eye_mat)
	match String(spec["core_id"]):
		"lightning":
			var rod_l := _box(_rig, Vector3(0.07, 0.6, 0.07), Vector3(-0.2, 2.45, 0), core_mat)
			rod_l.rotation.z = 0.25
			var rod_r := _box(_rig, Vector3(0.07, 0.6, 0.07), Vector3(0.2, 2.45, 0), core_mat)
			rod_r.rotation.z = -0.25
		"flame":
			var crest := _box(_rig, Vector3(0.12, 0.42, 0.3), Vector3(0, 2.4, 0), core_mat)
			crest.rotation.x = -0.2
	_arm_r = Node3D.new()
	_arm_r.position = Vector3(-0.74, 1.55, 0)
	_rig.add_child(_arm_r)
	_box(_arm_r, Vector3(0.3, 0.95, 0.3), Vector3(0, -0.42, 0), body_mat)
	_arm_l = Node3D.new()
	_arm_l.position = Vector3(0.74, 1.55, 0)
	_rig.add_child(_arm_l)
	_box(_arm_l, Vector3(0.3, 0.95, 0.3), Vector3(0, -0.42, 0), body_mat)

# ------------------------------------------------------------- 3D model

var _noise_albedo: Texture2D
var _noise_normal: Texture2D

## Same procedural stone grain as the boss path (boss.gd).
func _ensure_noise() -> void:
	if _noise_albedo != null:
		return
	var noise := FastNoiseLite.new()
	noise.seed = 7717
	noise.frequency = 0.055
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 4
	var img := Image.create(256, 256, false, Image.FORMAT_RGB8)
	for y in 256:
		for x in 256:
			var v := noise.get_noise_2d(float(x), float(y)) * 0.5 + 0.5
			var g := clampf(0.8 + v * 0.22, 0.0, 1.0)
			img.set_pixel(x, y, Color(g, g, g))
	_noise_albedo = ImageTexture.create_from_image(img)
	var nimg := img.duplicate() as Image
	nimg.bump_map_to_normal_map(1.6)
	_noise_normal = ImageTexture.create_from_image(nimg)

## Loads models/<model_id>.glb and hangs its parts (Body / ArmR /
## ArmL) on the rig, remapping Blender material names onto the
## spec-tinted materials (the flash-driven body/trim mats included).
func _attach_model(body_mat: StandardMaterial3D, trim_mat: StandardMaterial3D) -> bool:
	var model_id := String(spec.get("model_id", ""))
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
	for pname in ["Body", "ArmR", "ArmL"]:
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
	# Baked PBR sets (v8, TexLib): the 1K stone/metal/cloth/leather
	# sets replace the runtime noise grain. body/trim keep their
	# material objects (the hit flash drives their emission), only
	# their maps are swapped; the extra sets get flash-ready clones.
	var stone_src := TexLib.pbr("stone1k", Color.WHITE, 0.0, 1.0, 0.85)
	for bm in [body_mat, trim_mat]:
		bm.albedo_texture = stone_src.albedo_texture
		bm.normal_enabled = true
		bm.normal_texture = stone_src.normal_texture
		bm.normal_scale = 0.85
		bm.roughness_texture = stone_src.roughness_texture
		bm.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
		bm.roughness = 1.0
	var trim_col: Color = spec["trim_color"]
	var metal_mat := TexLib.pbr("metal1k", trim_col.lerp(Color(0.62, 0.66, 0.75), 0.55)).duplicate() as StandardMaterial3D
	var cloth_mat := TexLib.pbr("cloth", trim_col.lerp(Color(0.30, 0.36, 0.58), 0.45)).duplicate() as StandardMaterial3D
	var leather_mat := TexLib.pbr("leather", Color(0.92, 0.74, 0.55)).duplicate() as StandardMaterial3D
	for extra in [metal_mat, cloth_mat, leather_mat]:
		extra.emission_enabled = true
		extra.emission = Color(1.0, 0.3, 0.2)
		extra.emission_energy_multiplier = 0.0
		_body_mats.append(extra)
	var mats := {
		"stone": body_mat, "dark": trim_mat, "metal": metal_mat,
		"cloth": cloth_mat, "leather": leather_mat,
		"core": _mat(spec["core_color"], 2.6, 0.4),
		"eye": _mat(spec["eye_color"], 3.0, 0.4),
		"glow": _mat(spec["core_color"], 2.2, 0.4),
	}
	_rig.add_child(parts["Body"])
	_arm_r = Node3D.new()
	_arm_r.position = Vector3(-0.74, 1.55, 0)
	_rig.add_child(_arm_r)
	_arm_r.add_child(parts["ArmR"])
	_arm_l = Node3D.new()
	_arm_l.position = Vector3(0.74, 1.55, 0)
	_rig.add_child(_arm_l)
	_arm_l.add_child(parts["ArmL"])
	for pname in parts:
		_map_model_materials(parts[pname], mats)
	return true

func _map_model_materials(node: Node, mats: Dictionary) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			for i in mi.mesh.get_surface_count():
				var sm := mi.mesh.surface_get_material(i)
				var key := sm.resource_name if sm != null else ""
				var repl: Material = null
				if key.begins_with("Core"):
					repl = mats["core"]
				elif key.begins_with("Eye"):
					repl = mats["eye"]
				elif key.begins_with("Glow"):
					repl = mats["glow"]
				elif key.begins_with("Metal"):
					repl = mats["metal"]
				elif key.begins_with("Cloth"):
					repl = mats["cloth"]
				elif key.begins_with("Leather"):
					repl = mats["leather"]
				elif key.begins_with("StoneDark"):
					repl = mats["dark"]
				elif key.begins_with("Stone"):
					repl = mats["stone"]
				if repl != null:
					mi.set_surface_override_material(i, repl)
	for c in node.get_children():
		_map_model_materials(c, mats)

func _build_fx() -> void:
	var fx_parent := get_parent()
	_tele_mat = _mat(spec["tele_color"], 1.8, 0.5)
	_tele_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_tele_mat.albedo_color = Color(spec["tele_color"], 0.5)
	_tele_disc = MeshInstance3D.new()
	var dm := CylinderMesh.new()
	dm.top_radius = 1.0
	dm.bottom_radius = 1.0
	dm.height = 0.05
	_tele_disc.mesh = dm
	_tele_disc.material_override = _tele_mat
	_tele_disc.visible = false
	fx_parent.add_child(_tele_disc)
	var beam_mat := _mat(spec["core_color"], 3.2, 0.4)
	_beam = MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.5
	cm.bottom_radius = 0.5
	cm.height = 7.0
	_beam.mesh = cm
	_beam.material_override = beam_mat
	_beam.visible = false
	fx_parent.add_child(_beam)
	_lane_mat = _mat(spec["tele_color"], 1.6, 0.5)
	_lane_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_lane_mat.albedo_color = Color(spec["tele_color"], 0.4)
	_lane = MeshInstance3D.new()
	var lm := BoxMesh.new()
	lm.size = Vector3(1.1, 0.04, 1.0)
	_lane.mesh = lm
	_lane.material_override = _lane_mat
	_lane.visible = false
	fx_parent.add_child(_lane)

func _hide_fx() -> void:
	if _tele_disc:
		_tele_disc.visible = false
	if _beam:
		_beam.visible = false
	if _lane:
		_lane.visible = false

func _exit_tree() -> void:
	for n in [_tele_disc, _beam, _lane]:
		if is_instance_valid(n):
			n.queue_free()

func _process(delta: float) -> void:
	_flash = maxf(0.0, _flash - delta * 6.0)
	for m in _body_mats:
		(m as StandardMaterial3D).emission_energy_multiplier = _flash * 1.6
	if _beam_t > 0.0:
		_beam_t -= delta
		_beam.visible = _beam_t > 0.0
	if _tele_disc.visible:
		_tele_mat.emission_energy_multiplier = 1.6 + sin(Time.get_ticks_msec() * 0.02) * 0.7
	if not _rig:
		return
	match _state:
		State.CHASE:
			var moving := Vector2(velocity.x, velocity.z).length() > 0.4
			if moving:
				_walk_phase += delta * 10.0
				_rig.position.y = absf(sin(_walk_phase)) * 0.09
				_arm_r.rotation.x = sin(_walk_phase) * 0.55
				_arm_l.rotation.x = -sin(_walk_phase) * 0.55
			else:
				_rig.position.y = 0.0
				_arm_r.rotation.x = lerpf(_arm_r.rotation.x, 0.0, delta * 8.0)
				_arm_l.rotation.x = lerpf(_arm_l.rotation.x, 0.0, delta * 8.0)
		State.MELEE_WINDUP:
			_arm_r.rotation.x = lerpf(_arm_r.rotation.x, -2.4, delta * 14.0)
		State.CAST:
			_arm_r.rotation.x = lerpf(_arm_r.rotation.x, -2.8, delta * 10.0)
			_arm_l.rotation.x = lerpf(_arm_l.rotation.x, -2.8, delta * 10.0)
		State.CHARGE_WINDUP:
			_rig.rotation.x = lerpf(_rig.rotation.x, 0.32, delta * 10.0)
		State.CHARGE:
			_rig.rotation.x = 0.32
		State.STAGGER:
			_rig.rotation.x = 0.0
			_rig.rotation.z = sin(Time.get_ticks_msec() * 0.03) * 0.08
		State.DEAD:
			_rig.rotation.z = 0.0
			_rig.rotation.x = lerpf(_rig.rotation.x, -PI * 0.5, delta * 7.0)
			_rig.position.y = -_dead_t * 0.25
	if _state != State.CHARGE and _state != State.CHARGE_WINDUP and _state != State.DEAD:
		_rig.rotation.x = lerpf(_rig.rotation.x, 0.0, delta * 8.0)
