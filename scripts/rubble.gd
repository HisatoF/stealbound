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

## Throw variants (v15), set by the boss BEFORE add_child: a heavy
## chunk flies slower, lands in a wider, harder burst and hurts
## more when batted back; scatter shards are smaller, quicker and
## can NOT be batted back (no reflect marker, no reflectable
## group) -- they are area denial, not a condition tool.
var can_reflect := true
var visual_scale := 1.0
var land_radius := 2.3
var land_damage := 24.0
var reflect_damage := REFLECT_DAMAGE

var _state: int = State.FLYING
var _start := Vector3.ZERO
var _t := 0.0
var _flight := 0.8
var _burst_t := 0.0
var _spin := Vector3(2.3, 3.1, 1.7)
var _mesh_root: Node3D
var _mats: Array = []
## v11 reflect guide: a bobbing diamond marker + a throbbing glow
## strip, shown ONLY while the rubble can be batted back. The
## moment it is reflected or lands, both stop -- "reflectable now"
## is a state, not a permanent decoration.
var _marker: MeshInstance3D
var _marker_mat: StandardMaterial3D
var _time := 0.0

func _ready() -> void:
	if can_reflect:
		add_to_group("reflectable")
	_build_visual()
	_mesh_root.scale = Vector3.ONE * visual_scale
	_marker.visible = can_reflect

func setup(boss: Boss, from: Vector3, to: Vector3, flight := 0.8) -> void:
	boss_ref = boss
	_start = from
	target_point = to
	_flight = flight
	global_position = from

func _build_visual() -> void:
	_mesh_root = Node3D.new()
	add_child(_mesh_root)
	var stone := MeshKit.std_mat(Color(0.23, 0.20, 0.30), 0.95)
	var glow := MeshKit.lit_mat(Color(0.78, 0.32, 1.0), 1.0, Color(0.72, 0.3, 1.0), 2.4)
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
	# The reflect marker: a small white-violet diamond hovering
	# over the chunk, spinning slowly so the eye catches it.
	_marker_mat = MeshKit.lit_mat(Color(0.92, 0.8, 1.0), 1.0, Color(0.85, 0.6, 1.0), 3.2)
	_marker = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.17
	sm.height = 0.44
	sm.radial_segments = 4
	sm.rings = 4
	_marker.mesh = sm
	_marker.material_override = _marker_mat
	_marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_marker.position = Vector3(0, 0.85, 0)
	add_child(_marker)

## Is the "you can bat this back NOW" marker showing?
func marker_visible() -> bool:
	return can_reflect and _marker != null and _marker.visible and _state == State.FLYING

## Player attack reached the flying rubble: send it back at the boss.
func reflect() -> void:
	if _state != State.FLYING:
		return
	_state = State.REFLECTED
	_marker.visible = false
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
	_time += delta
	match _state:
		State.FLYING:
			_t += delta / _flight
			var t := clampf(_t, 0.0, 1.0)
			var pos := _start.lerp(target_point + Vector3(0, 0.3, 0), t)
			pos.y = lerpf(_start.y, 0.3, t) + sin(t * PI) * 2.4
			global_position = pos
			_mesh_root.rotation += _spin * delta
			# Reflect-window guide: the marker bobs and spins, and
			# the glow strip throbs -- both only while it can be hit.
			_marker.visible = can_reflect
			_marker.position.y = 0.85 + 0.16 * sin(_time * 6.0)
			_marker.rotation.y += delta * 3.2
			(_mats[1] as StandardMaterial3D).emission_energy_multiplier = 2.4 + 1.7 * (0.5 + 0.5 * sin(_time * 11.0))
			if _t >= 1.0:
				_state = State.BURST
				_burst_t = 0.16
				_marker.visible = false
				remove_from_group("reflectable")
				emit_signal("landed", self)
		State.REFLECTED:
			if boss_ref == null or not is_instance_valid(boss_ref) or boss_ref.hp <= 0.0:
				dismiss()
				return
			var chest := boss_ref.global_position + Vector3(0, 2.0, 0)
			var to := chest - global_position
			if to.length() <= 1.8:
				boss_ref.take_damage(reflect_damage)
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
