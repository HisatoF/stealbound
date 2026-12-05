class_name DamageNumbers
extends Node3D
## Floating damage numbers (v11 guide pass). The point is not juice
## for its own sake: the colour and size carry the judgement --
## cream = a normal hit, orange = a breakable PART took the hit,
## cyan = a brand detonation (synergy), gold and large = the killing
## blow, red = damage the PLAYER took. A fixed pool with a short
## life and a horizontal scatter keeps the screen readable even in
## a combo: at most POOL numbers exist, and the oldest is recycled.

const POOL := 24
const LIFE := 0.9

var numbers_enabled := true  ## guide level 0 turns the numbers off

var _items: Array = []  ## {label, t, vel, base, kind}
var _font: Font

static func style_for(kind: String) -> Dictionary:
	match kind:
		"part":
			return {"color": Color(1.0, 0.62, 0.15), "scale": 1.2}
		"detonate":
			return {"color": Color(0.45, 0.95, 1.0), "scale": 1.4}
		"finish":
			return {"color": Color(1.0, 0.85, 0.3), "scale": 1.75}
		"player":
			return {"color": Color(1.0, 0.38, 0.3), "scale": 1.05}
		_:
			return {"color": Color(1.0, 0.97, 0.9), "scale": 1.0}

func _ready() -> void:
	var path := "res://assets/noto-sans-jp-v57-japanese-regular.ttf"
	if ResourceLoader.exists(path):
		_font = load(path) as Font
	for i in POOL:
		var l := Label3D.new()
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.no_depth_test = true  # a guide must read through the action
		l.render_priority = 10
		l.pixel_size = 0.0075
		l.font_size = 72
		l.outline_size = 14
		l.outline_modulate = Color(0, 0, 0, 0.85)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		if _font != null:
			l.font = _font
		l.visible = false
		add_child(l)
		_items.append({"label": l, "t": LIFE, "vel": Vector3.ZERO, "base": 1.0, "kind": ""})

## Show one number. `kind` selects colour/size (see style_for).
func spawn(at: Vector3, amount: float, kind := "normal") -> void:
	if not numbers_enabled or amount <= 0.0:
		return
	var slot: Dictionary = {}
	for e in _items:
		if float(e["t"]) >= LIFE:
			slot = e
			break
	if slot.is_empty():
		# Recycle the oldest living number rather than dropping the
		# newest information.
		var oldest := -1.0
		for e in _items:
			if float(e["t"]) > oldest:
				oldest = float(e["t"])
				slot = e
	var st := style_for(kind)
	var l := slot["label"] as Label3D
	l.text = str(int(round(amount)))
	l.modulate = Color(st["color"], 1.0)
	l.position = at + Vector3(randf_range(-0.4, 0.4), randf_range(0.0, 0.3), randf_range(-0.4, 0.4))
	l.visible = true
	slot["t"] = 0.0
	slot["base"] = float(st["scale"])
	slot["kind"] = kind
	slot["vel"] = Vector3(randf_range(-0.3, 0.3), 1.7, randf_range(-0.3, 0.3))

func active_count() -> int:
	var n := 0
	for e in _items:
		if float(e["t"]) < LIFE:
			n += 1
	return n

func _process(delta: float) -> void:
	for e in _items:
		if float(e["t"]) >= LIFE:
			continue
		e["t"] = float(e["t"]) + delta
		var t := float(e["t"])
		var l := e["label"] as Label3D
		if t >= LIFE:
			l.visible = false
			continue
		l.position += (e["vel"] as Vector3) * delta
		e["vel"] = (e["vel"] as Vector3) * (1.0 - delta * 1.6)
		# Pop in fast, then settle; fade only in the last third so the
		# value stays readable for most of its life.
		var pop := 1.0 + 0.45 * maxf(0.0, 1.0 - t / 0.13)
		var s := float(e["base"]) * pop
		l.scale = Vector3(s, s, s)
		var a := clampf((LIFE - t) / (LIFE * 0.35), 0.0, 1.0)
		l.modulate.a = a
