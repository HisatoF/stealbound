class_name PracticeDummy
extends StaticBody3D
## A training target that appears after a successful steal so the player
## can immediately try the stolen skill. Respawns a few seconds after
## being destroyed.

const MAX_HP := 60.0
var hp := MAX_HP
var _mat: StandardMaterial3D
var _respawn := 0.0
var _alive := true

func _ready() -> void:
	add_to_group("hostile")
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.1, 2.0, 1.1)
	col.shape = box
	col.position.y = 1.0
	add_child(col)
	_mat = StandardMaterial3D.new()
	_mat.albedo_color = Color(0.75, 0.6, 0.25)
	_mat.roughness = 0.7
	var mesh := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.1, 2.0, 1.1)
	mesh.mesh = bm
	mesh.material_override = _mat
	mesh.position.y = 1.0
	add_child(mesh)
	var head := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.32
	sm.height = 0.64
	head.mesh = sm
	head.material_override = _mat
	head.position.y = 2.3
	add_child(head)

func _process(delta: float) -> void:
	if not _alive:
		_respawn -= delta
		if _respawn <= 0.0:
			_alive = true
			hp = MAX_HP
			visible = true
			_mat.albedo_color = Color(0.75, 0.6, 0.25)

func take_damage(amount: float) -> void:
	if not _alive:
		return
	hp = maxf(0.0, hp - amount)
	_mat.albedo_color = Color(0.95, 0.35, 0.25)
	var tw := create_tween()
	tw.tween_interval(0.08)
	tw.tween_callback(func() -> void:
		if _alive:
			_mat.albedo_color = Color(0.75, 0.6, 0.25))
	if hp <= 0.0:
		_alive = false
		visible = false
		_respawn = 3.0
