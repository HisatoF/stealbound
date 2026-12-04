class_name Player
extends CharacterBody3D
## Player character: move / melee attack / dodge (i-frames) / stolen skill.
## Builds its own primitive meshes so the prototype needs no external assets.

signal hp_changed(current: float, maximum: float)
signal died
signal skill_used

const SPEED := 6.0
const DODGE_SPEED := 17.0
const DODGE_TIME := 0.22
const DODGE_COOLDOWN := 0.55
const ATTACK_DAMAGE := 12.0
const ATTACK_RANGE := 2.4
const ATTACK_COOLDOWN := 0.35
const SKILL_DAMAGE := 26.0
const SKILL_SPEED := 21.0
const SKILL_TIME := 0.30
const SKILL_COOLDOWN := 1.1
const ARENA_RADIUS := 15.5

var max_hp := 100.0
var hp := 100.0
var input_enabled := false
var has_skill := false  ## True once the Flame Dash has been stolen.
var touch_move := Vector2.ZERO  ## Set by HUD virtual joystick.
var arena_center := Vector3.ZERO

var _dodge_timer := 0.0
var _dodge_cooldown := 0.0
var _attack_cooldown := 0.0
var _attack_flash := 0.0
var _skill_timer := 0.0
var _skill_cooldown := 0.0
var _trail_timer := 0.0
var _facing := 0.0  ## yaw radians
var last_dodge_start_msec := -100000
var _skill_hit_done := false

var _body_mat: StandardMaterial3D
var _sword: MeshInstance3D
var _trail_parts: Array = []  ## [{node, life}]

func _ready() -> void:
	add_to_group("player")
	_build_body()
	hp = max_hp

func _build_body() -> void:
	var col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.42
	cap.height = 1.5
	col.shape = cap
	col.position.y = 0.75
	add_child(col)

	_body_mat = StandardMaterial3D.new()
	_body_mat.albedo_color = Color(0.25, 0.55, 0.95)
	_body_mat.roughness = 0.5
	var body := MeshInstance3D.new()
	var cap_mesh := CapsuleMesh.new()
	cap_mesh.radius = 0.42
	cap_mesh.height = 1.5
	body.mesh = cap_mesh
	body.material_override = _body_mat
	body.position.y = 0.75
	add_child(body)

	var head := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.26
	sphere.height = 0.52
	head.mesh = sphere
	var head_mat := StandardMaterial3D.new()
	head_mat.albedo_color = Color(0.95, 0.85, 0.7)
	head.material_override = head_mat
	head.position.y = 1.72
	add_child(head)

	# Sword: shown briefly on attack.
	_sword = MeshInstance3D.new()
	var sword_mesh := BoxMesh.new()
	sword_mesh.size = Vector3(0.09, 0.09, 1.1)
	_sword.mesh = sword_mesh
	var sword_mat := StandardMaterial3D.new()
	sword_mat.albedo_color = Color(0.9, 0.92, 0.95)
	sword_mat.metallic = 0.7
	sword_mat.roughness = 0.25
	_sword.material_override = sword_mat
	_sword.position = Vector3(0.45, 1.05, -0.7)
	_sword.visible = false
	add_child(_sword)

# ---------------------------------------------------------------- movement

func _physics_process(delta: float) -> void:
	_dodge_cooldown = maxf(0.0, _dodge_cooldown - delta)
	_attack_cooldown = maxf(0.0, _attack_cooldown - delta)
	_skill_cooldown = maxf(0.0, _skill_cooldown - delta)
	_attack_flash = maxf(0.0, _attack_flash - delta)
	_sword.visible = _attack_flash > 0.0

	var input_dir := Vector2.ZERO
	if input_enabled:
		input_dir = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		if touch_move.length() > 0.12:
			input_dir = touch_move
		if Input.is_action_just_pressed("attack"):
			try_attack()
		if Input.is_action_just_pressed("dodge"):
			try_dodge()
		if Input.is_action_just_pressed("skill"):
			try_skill()

	var move_dir := Vector3(input_dir.x, 0.0, input_dir.y)
	if move_dir.length() > 1.0:
		move_dir = move_dir.normalized()
	if move_dir.length() > 0.05 and _skill_timer <= 0.0:
		_facing = lerp_angle(_facing, atan2(move_dir.x, move_dir.z) + PI, 1.0 - pow(0.0001, delta))
	rotation.y = _facing

	var planar := Vector3.ZERO
	if _skill_timer > 0.0:
		_skill_timer -= delta
		planar = -global_transform.basis.z * SKILL_SPEED
		_update_skill_dash(delta)
	elif _dodge_timer > 0.0:
		_dodge_timer -= delta
		planar = -global_transform.basis.z * DODGE_SPEED
		if move_dir.length() > 0.05:
			planar = move_dir * DODGE_SPEED
	else:
		planar = move_dir * SPEED

	velocity = Vector3(planar.x, -9.8 if not is_on_floor() else 0.0, planar.z)
	move_and_slide()
	_clamp_to_arena()
	_update_trail(delta)

func _clamp_to_arena() -> void:
	var p := global_position - arena_center
	p.y = 0.0
	if p.length() > ARENA_RADIUS:
		p = p.normalized() * ARENA_RADIUS
		global_position = Vector3(arena_center.x + p.x, global_position.y, arena_center.z + p.z)

# ---------------------------------------------------------------- actions

func try_attack() -> void:
	if not input_enabled or _attack_cooldown > 0.0 or _dodge_timer > 0.0 or _skill_timer > 0.0:
		return
	_attack_cooldown = ATTACK_COOLDOWN
	_attack_flash = 0.15
	# Hit everything hostile in front within range (distance-based, prototype).
	var forward := -global_transform.basis.z
	for node in get_tree().get_nodes_in_group("hostile"):
		if not is_instance_valid(node):
			continue
		var to: Vector3 = (node as Node3D).global_position - global_position
		to.y = 0.0
		if to.length() <= ATTACK_RANGE and forward.dot(to.normalized()) > 0.35:
			if node.has_method("take_damage"):
				node.take_damage(ATTACK_DAMAGE)

func try_dodge() -> void:
	if not input_enabled or _dodge_cooldown > 0.0 or _skill_timer > 0.0:
		return
	_dodge_timer = DODGE_TIME
	_dodge_cooldown = DODGE_COOLDOWN
	last_dodge_start_msec = Time.get_ticks_msec()

func is_invincible() -> bool:
	return _dodge_timer > 0.0 or _skill_timer > 0.0

## Milliseconds since the current/last dodge started (large if never dodged).
func msec_since_dodge_start() -> int:
	return Time.get_ticks_msec() - last_dodge_start_msec

func try_skill() -> void:
	if not input_enabled or not has_skill:
		return
	if _skill_cooldown > 0.0 or _skill_timer > 0.0 or _dodge_timer > 0.0:
		return
	_skill_timer = SKILL_TIME
	_skill_cooldown = SKILL_COOLDOWN
	_skill_hit_done = false
	_trail_timer = 0.0
	emit_signal("skill_used")

func _update_skill_dash(delta: float) -> void:
	# Damage hostiles touched during the dash, once per dash.
	if not _skill_hit_done:
		for node in get_tree().get_nodes_in_group("hostile"):
			if not is_instance_valid(node):
				continue
			var to: Vector3 = (node as Node3D).global_position - global_position
			to.y = 0.0
			if to.length() <= 1.9:
				if node.has_method("take_damage"):
					node.take_damage(SKILL_DAMAGE)
				_skill_hit_done = true
	# Spawn fire trail pieces.
	_trail_timer -= delta
	if _trail_timer <= 0.0:
		_trail_timer = 0.03
		var piece := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.8, 1.1, 0.8)
		piece.mesh = bm
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(1.0, 0.45, 0.1, 0.75)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.emission_enabled = true
		m.emission = Color(1.0, 0.4, 0.05)
		m.emission_energy_multiplier = 2.0
		piece.material_override = m
		get_parent().add_child(piece)
		piece.global_position = global_position + Vector3(0, 0.6, 0)
		_trail_parts.append({"node": piece, "life": 0.45})

func _update_trail(delta: float) -> void:
	for i in range(_trail_parts.size() - 1, -1, -1):
		var e: Dictionary = _trail_parts[i]
		e["life"] = float(e["life"]) - delta
		var n: MeshInstance3D = e["node"]
		if float(e["life"]) <= 0.0:
			n.queue_free()
			_trail_parts.remove_at(i)
		else:
			var s := clampf(float(e["life"]) / 0.45, 0.05, 1.0)
			n.scale = Vector3(s, s, s)
			_trail_parts[i] = e

# ---------------------------------------------------------------- damage

func take_damage(amount: float) -> void:
	if is_invincible() or hp <= 0.0:
		return
	hp = maxf(0.0, hp - amount)
	emit_signal("hp_changed", hp, max_hp)
	_body_mat.albedo_color = Color(0.95, 0.35, 0.3)
	var tw := create_tween()
	tw.tween_interval(0.09)
	tw.tween_callback(func() -> void: _body_mat.albedo_color = Color(0.25, 0.55, 0.95))
	if hp <= 0.0:
		emit_signal("died")

func unlock_skill() -> void:
	has_skill = true

func reset_full() -> void:
	hp = max_hp
	has_skill = false
	emit_signal("hp_changed", hp, max_hp)
