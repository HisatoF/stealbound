class_name Rubble
extends Node3D
## A chunk of ruin Gravia throws at the player (proposal ch.06).
## It arcs from her hand to the telegraphed landing point; while it
## flies it sits in the "reflectable" group, and a player attack that
## reaches it knocks it straight back at her — three reflected hits
## are her rank I steal condition. Unreflected, it lands and bursts
## for area damage (judged by main via the boss's skill_fired).

signal landed(rubble: Rubble)
signal hit_boss(rubble: Rubble)

enum State { FLYING, REFLECTED, BURST, DONE }

const REFLECT_SPEED := 17.0
const REFLECT_DAMAGE := 14.0

var boss_ref: Boss
var target_point := Vector3.ZERO

var _state: int = State.FLYING
var _start := Vector3.ZERO
var _t := 0.0
var _flight := 0.8
var _burst_t := 0.0
var _spin := Vector3(2.3, 3.1, 1.7)
var _mesh_root: Node3D
var _mats: Array = []

func _ready() -> void:
	add_to_group("reflectable")
	_build_visual()

func setup(boss: Boss, from: Vector3, to: Vector3, flight := 0.8) -> void:
	boss_ref = boss
	_start = from
	target_point = to
	_flight = flight
	global_position = from

func _build_visual() -> void:
	_mesh_root = Node3D.new()
	add_child(_mesh_root)
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(0.23, 0.20, 0.30)
	stone.roughness = 0.95
	var glow := StandardMaterial3D.new()
	glow.albedo_color = Color(0.78, 0.32, 1.0)
	glow.emission_enabled = true
	glow.emission = Color(0.72, 0.3, 1.0)
	glow.emission_energy_multiplier = 2.4
	_mats = [stone, glow]
	var chunks := [
		[Vector3(0.62, 0.5, 0.58), Vector3.ZERO, Vector3(0.2, 0.4, 0.1), stone],
		[Vector3(0.4, 0.36, 0.4), Vector3(0.3, 0.22, 0.1), Vector3(0.7, 0.1, 0.5), stone],
		[Vector3(0.5, 0.1, 0.14), Vector3(0, 0.05, 0.26), Vector3(0.3, 0.0, 0.2), glow],
	]
	for c in chunks:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = c[0]
		mi.mesh = bm
		mi.material_override = c[3]
		mi.position = c[1]
		mi.rotation = c[2]
		_mesh_root.add_child(mi)

## Player attack reached the flying rubble: send it back at the boss.
func reflect() -> void:
	if _state != State.FLYING:
		return
	_state = State.REFLECTED
	remove_from_group("reflectable")

func is_reflected() -> bool:
	return _state == State.REFLECTED

## Freed without any effect (boss died / battle changed mid-flight).
func dismiss() -> void:
	if _state == State.DONE:
		return
	_state = State.DONE
	queue_free()

func _physics_process(delta: float) -> void:
	match _state:
		State.FLYING:
			_t += delta / _flight
			var t := clampf(_t, 0.0, 1.0)
			var pos := _start.lerp(target_point + Vector3(0, 0.3, 0), t)
			pos.y = lerpf(_start.y, 0.3, t) + sin(t * PI) * 2.4
			global_position = pos
			_mesh_root.rotation += _spin * delta
			if _t >= 1.0:
				_state = State.BURST
				_burst_t = 0.16
				remove_from_group("reflectable")
				emit_signal("landed", self)
		State.REFLECTED:
			if boss_ref == null or not is_instance_valid(boss_ref) or boss_ref.hp <= 0.0:
				dismiss()
				return
			var chest := boss_ref.global_position + Vector3(0, 2.0, 0)
			var to := chest - global_position
			if to.length() <= 1.8:
				boss_ref.take_damage(REFLECT_DAMAGE)
				emit_signal("hit_boss", self)
				dismiss()
				return
			global_position += to.normalized() * REFLECT_SPEED * delta
			_mesh_root.rotation += _spin * 2.2 * delta
		State.BURST:
			_burst_t -= delta
			var s := 1.0 + (0.16 - _burst_t) * 4.0
			_mesh_root.scale = Vector3.ONE * s
			if _burst_t <= 0.0:
				dismiss()
