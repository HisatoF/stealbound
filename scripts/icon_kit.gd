class_name IconKit
extends RefCounted
## The visual vocabulary (v13): every skill, condition component,
## element and boss gets ONE icon, drawn in code with a consistent
## grammar -- the element colour carries the attribute, the shape
## carries the meaning, pips carry the count. Panels stopped asking
## the player to READ sentences; the same information now rides on
## icons + pips + short names, and the full sentences live behind
## a detail toggle (proposal ch.05: progress is icons and numbers).
##
## Icons are rasterised once into cached ImageTextures from vector
## primitives (discs, rings, thick segments, polygons), so the HUD,
## the build screen and the in-world strip all share one look.

const SIZE := 112  ## standard icon canvas (px)

static var _cache: Dictionary = {}
static var _img_cache: Dictionary = {}  ## source rasters (verification)

## The source raster behind a skill icon: texture readback is
## unreliable headless, so verification probes the raster itself.
static func skill_image(skill_id: String) -> Image:
	skill_icon(skill_id)
	return _img_cache["skill:" + skill_id]

# ---------------------------------------------------------------- colours

static func element_color(element_key: String) -> Color:
	match element_key:
		"fire": return Color(1.0, 0.45, 0.10)
		"lightning": return Color(0.40, 0.85, 1.0)
		"gravity": return Color(0.72, 0.38, 1.0)
		"brand": return Color(1.0, 0.30, 0.15)
	return Color(0.85, 0.88, 0.95)

static func _light(col: Color, f := 0.45) -> Color:
	return col.lerp(Color.WHITE, f)

static func _dark(col: Color, f := 0.4) -> Color:
	return col.lerp(Color.BLACK, f)

const GOLD := Color(1.0, 0.82, 0.30)
const STEEL := Color(0.84, 0.88, 0.97)
const STEEL_DARK := Color(0.38, 0.42, 0.55)
const STONE := Color(0.58, 0.59, 0.66)
const GOOD := Color(0.45, 0.90, 0.50)
const BAD := Color(1.0, 0.32, 0.22)
const SKY := Color(0.55, 0.85, 1.0)

## The pip / accent colour a condition component reads in.
static func comp_color(comp: Dictionary) -> Color:
	match String(comp.get("kind", "")):
		"layer":
			match String(comp.get("source", "")):
				"pillar": return element_color("fire")
				"strike", "charge": return element_color("lightning")
				"rubble": return element_color("gravity")
			return STEEL
		"parts": return element_color("fire")
		"air": return SKY
		"hits": return BAD if not bool(comp.get("ok", true)) else GOOD
		"finish": return GOLD
		"downed": return element_color("gravity")
	return Color(0.85, 0.88, 0.95)

## Which condition icon a component dict draws.
static func comp_icon_kind(comp: Dictionary) -> String:
	match String(comp.get("kind", "")):
		"layer": return String(comp.get("source", "melee"))
		"parts": return "parts_broken" if int(comp.get("count", 0)) >= int(comp.get("needed", 1)) and int(comp.get("needed", 0)) > 0 else "parts"
		"air": return "air"
		"downed": return "downed"
		"hits": return "hits" if bool(comp.get("ok", true)) else "hits_over"
		"finish": return "finish_" + String(comp.get("finish", ""))
		"all_lower": return "all_lower"
	return "core"

# ------------------------------------------------------- component data

## The shared component extraction: one variation state dict ->
## the flat component list every surface renders (condition panel,
## disclosure cards, result rows, the in-world strip). Pure data.
static func components_of(v: Dictionary, player_hits: int) -> Array:
	var out: Array = []
	for l in v.get("layers", []):
		out.append({"kind": "layer", "source": String(l["source"]),
			"count": int(l["count"]), "needed": int(l["needed"])})
	if int(v.get("parts_needed", 0)) > 0:
		out.append({"kind": "parts", "count": int(v.get("parts_broken", 0)),
			"needed": int(v["parts_needed"])})
	if int(v.get("air_needed", 0)) > 0:
		out.append({"kind": "air", "air_kind": String(v.get("air_kind", "")),
			"count": int(v.get("air_count", 0)), "needed": int(v["air_needed"])})
	if bool(v.get("needs_downed", false)):
		out.append({"kind": "downed", "done": bool(v.get("downed_done", false)),
			"count": 1 if bool(v.get("downed_done", false)) else 0, "needed": 1})
	if int(v.get("max_hits", -1)) >= 0:
		out.append({"kind": "hits", "count": player_hits,
			"needed": int(v["max_hits"]), "ok": player_hits <= int(v["max_hits"])})
	if bool(v.get("all_lower", false)):
		out.append({"kind": "all_lower", "done": false, "count": 0, "needed": 1})
	if String(v.get("finish", "")) != "":
		out.append({"kind": "finish", "finish": String(v["finish"]),
			"done": false, "count": 0, "needed": 0})
	return out

# ------------------------------------------------------------- raster kit

static func _canvas(w: int, h: int) -> Image:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	return img

static func _put(img: Image, x: int, y: int, col: Color) -> void:
	if x < 0 or y < 0 or x >= img.get_width() or y >= img.get_height():
		return
	if col.a <= 0.0:
		return
	var d := img.get_pixel(x, y)
	var a := col.a + d.a * (1.0 - col.a)
	if a <= 0.001:
		return
	var r := (col.r * col.a + d.r * d.a * (1.0 - col.a)) / a
	var g := (col.g * col.a + d.g * d.a * (1.0 - col.a)) / a
	var b := (col.b * col.a + d.b * d.a * (1.0 - col.a)) / a
	img.set_pixel(x, y, Color(r, g, b, a))

static func _disc(img: Image, c: Vector2, r: float, col: Color) -> void:
	var x0 := int(floor(c.x - r - 1.0))
	var x1 := int(ceil(c.x + r + 1.0))
	var y0 := int(floor(c.y - r - 1.0))
	var y1 := int(ceil(c.y + r + 1.0))
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			if Vector2(x, y).distance_to(c) <= r:
				_put(img, x, y, col)

static func _ring(img: Image, c: Vector2, r: float, w: float, col: Color, dash := 0.0) -> void:
	var x0 := int(floor(c.x - r - w))
	var x1 := int(ceil(c.x + r + w))
	var y0 := int(floor(c.y - r - w))
	var y1 := int(ceil(c.y + r + w))
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var p := Vector2(x, y)
			if absf(p.distance_to(c) - r) <= w * 0.5:
				if dash > 0.0:
					var ang := fposmod(atan2(p.y - c.y, p.x - c.x), TAU)
					if fposmod(ang, dash) > dash * 0.55:
						continue
				_put(img, x, y, col)

static func _seg(img: Image, a: Vector2, b: Vector2, w: float, col: Color) -> void:
	var x0 := int(floor(minf(a.x, b.x) - w))
	var x1 := int(ceil(maxf(a.x, b.x) + w))
	var y0 := int(floor(minf(a.y, b.y) - w))
	var y1 := int(ceil(maxf(a.y, b.y) + w))
	var ab := b - a
	var len2 := ab.length_squared()
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var p := Vector2(x, y)
			var t := 0.0
			if len2 > 0.001:
				t = clampf((p - a).dot(ab) / len2, 0.0, 1.0)
			if p.distance_to(a + ab * t) <= w * 0.5:
				_put(img, x, y, col)

static func _poly(img: Image, pts: PackedVector2Array, col: Color) -> void:
	if pts.size() < 3:
		return
	var mn := pts[0]
	var mx := pts[0]
	for p in pts:
		mn = mn.min(p)
		mx = mx.max(p)
	for y in range(int(floor(mn.y)), int(ceil(mx.y)) + 1):
		for x in range(int(floor(mn.x)), int(ceil(mx.x)) + 1):
			var p := Vector2(x, y)
			var inside := false
			var j := pts.size() - 1
			for i in pts.size():
				var pi := pts[i]
				var pj := pts[j]
				if (pi.y > p.y) != (pj.y > p.y):
					var xint := (pj.x - pi.x) * (p.y - pi.y) / (pj.y - pi.y) + pi.x
					if p.x < xint:
						inside = not inside
				j = i
			if inside:
				_put(img, x, y, col)

## Points -> canvas points around centre c with unit u (half-size).
static func _pts(c: Vector2, u: float, rel: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for r in rel:
		out.append(c + Vector2(float(r[0]), float(r[1])) * u)
	return out

static func _chevron(img: Image, c: Vector2, u: float, up: bool, col: Color, w := 0.16) -> void:
	var s := 1.0 if up else -1.0
	_seg(img, c + Vector2(-0.62, 0.34 * s) * u, c + Vector2(0, -0.38 * s) * u, w * u, col)
	_seg(img, c + Vector2(0, -0.38 * s) * u, c + Vector2(0.62, 0.34 * s) * u, w * u, col)

static func _bolt(img: Image, c: Vector2, u: float, col: Color, stretch := 1.0) -> void:
	_poly(img, _pts(c, u, [
		[0.20, -0.88 * stretch], [-0.34, 0.14], [-0.03, 0.14],
		[-0.20, 0.88 * stretch], [0.36, -0.12], [0.05, -0.12]]), col)

static func _flame(img: Image, c: Vector2, u: float, col: Color) -> void:
	_poly(img, _pts(c, u, [
		[0.0, -0.92], [0.16, -0.48], [0.42, -0.18], [0.50, 0.22],
		[0.36, 0.66], [0.13, 0.86], [-0.13, 0.86], [-0.36, 0.66],
		[-0.50, 0.22], [-0.40, -0.22], [-0.18, -0.52]]), col)
	_poly(img, _pts(c, u, [
		[0.02, -0.30], [0.24, 0.05], [0.22, 0.42], [0.08, 0.68],
		[-0.10, 0.68], [-0.24, 0.38], [-0.18, 0.0]]), _light(col, 0.4))
	_disc(img, c + Vector2(0, 0.52) * u, 0.16 * u, _light(col, 0.68))

static func _orb(img: Image, c: Vector2, u: float, col: Color, rings := 1) -> void:
	_disc(img, c, 0.44 * u, _dark(col, 0.25))
	_disc(img, c, 0.34 * u, col)
	_disc(img, c + Vector2(-0.10, -0.12) * u, 0.15 * u, _light(col, 0.55))
	for r in rings:
		# A tilted orbit: small discs walked along an ellipse.
		var tilt := -0.5 + 0.45 * float(r)
		var steps := 40
		for i in steps:
			var t := TAU * float(i) / float(steps)
			var e := Vector2(cos(t) * 0.78, sin(t) * 0.30)
			var rot := Vector2(e.x * cos(tilt) - e.y * sin(tilt), e.x * sin(tilt) + e.y * cos(tilt))
			_disc(img, c + rot * u, 0.045 * u, _light(col, 0.3))

static func _shield(img: Image, c: Vector2, u: float, col: Color, cracked: bool) -> void:
	_poly(img, _pts(c, u, [
		[0, -0.80], [0.62, -0.55], [0.62, 0.10], [0.45, 0.55],
		[0, 0.85], [-0.45, 0.55], [-0.62, 0.10], [-0.62, -0.55]]), col)
	_poly(img, _pts(c, u, [
		[0, -0.58], [0.42, -0.38], [0.42, 0.06], [0.30, 0.40],
		[0, 0.62], [-0.30, 0.40], [-0.42, 0.06], [-0.42, -0.38]]), _light(col, 0.35))
	if cracked:
		var dk := Color(0.10, 0.02, 0.02, 0.95)
		_seg(img, c + Vector2(0.05, -0.55) * u, c + Vector2(-0.12, -0.05) * u, 0.07 * u, dk)
		_seg(img, c + Vector2(-0.12, -0.05) * u, c + Vector2(0.16, 0.28) * u, 0.07 * u, dk)
		_seg(img, c + Vector2(0.16, 0.28) * u, c + Vector2(0.02, 0.60) * u, 0.07 * u, dk)

static func _sword(img: Image, c: Vector2, u: float) -> void:
	_seg(img, c + Vector2(-0.52, 0.52) * u, c + Vector2(0.38, -0.38) * u, 0.13 * u, STEEL)
	_poly(img, _pts(c, u, [[0.38, -0.38], [0.62, -0.60], [0.52, -0.28]]), STEEL)
	_seg(img, c + Vector2(-0.30, 0.16) * u, c + Vector2(0.16, 0.62) * u, 0.10 * u, GOLD)
	_seg(img, c + Vector2(-0.52, 0.52) * u, c + Vector2(-0.68, 0.68) * u, 0.12 * u, STEEL_DARK)

static func _core(img: Image, c: Vector2, u: float, col: Color) -> void:
	_ring(img, c, 0.62 * u, 0.10 * u, _dark(col, 0.15))
	_disc(img, c, 0.40 * u, col)
	_disc(img, c, 0.22 * u, _light(col, 0.6))
	for i in 4:
		var a := TAU * float(i) / 4.0 + PI / 4.0
		_disc(img, c + Vector2(cos(a), sin(a)) * 0.82 * u, 0.07 * u, _light(col, 0.35))

static func _tex(img: Image) -> Texture2D:
	return ImageTexture.create_from_image(img)

# ------------------------------------------------------------ skill icons

static func skill_icon(skill_id: String) -> Texture2D:
	var key := "skill:" + skill_id
	if _cache.has(key):
		return _cache[key]
	var img := _canvas(SIZE, SIZE)
	var c := Vector2(SIZE, SIZE) * 0.5
	var u := SIZE * 0.5
	var info := EnemyData.skill_info(skill_id)
	var col := element_color(String(info["element_key"]))
	match skill_id:
		"flame_dash":
			_flame(img, c + Vector2(0.14, 0) * u, u * 0.92, col)
			_seg(img, c + Vector2(-0.80, -0.18) * u, c + Vector2(-0.38, -0.18) * u, 0.10 * u, _light(col))
			_seg(img, c + Vector2(-0.88, 0.16) * u, c + Vector2(-0.42, 0.16) * u, 0.10 * u, _light(col))
		"flame_dash_2":
			_flame(img, c + Vector2(0.30, -0.05) * u, u * 0.78, col)
			_disc(img, c + Vector2(-0.42, 0.30) * u, 0.13 * u, col)
			_disc(img, c + Vector2(-0.62, 0.52) * u, 0.10 * u, _light(col))
			_disc(img, c + Vector2(-0.30, 0.62) * u, 0.08 * u, _light(col, 0.2))
		"brand_flare":
			_flame(img, c, u * 0.9, element_color("fire"))
			_ring(img, c + Vector2(0, 0.08) * u, 0.34 * u, 0.09 * u, Color(1.0, 0.92, 0.55))
			_disc(img, c + Vector2(0, 0.08) * u, 0.10 * u, Color(1.0, 0.95, 0.65))
		"ignis_form":
			_flame(img, c + Vector2(0, 0.10) * u, u * 0.98, col)
			_poly(img, _pts(c, u, [[-0.52, -0.30], [-0.78, -0.78], [-0.30, -0.52]]), _dark(col, 0.2))
			_poly(img, _pts(c, u, [[0.52, -0.30], [0.78, -0.78], [0.30, -0.52]]), _dark(col, 0.2))
			_seg(img, c + Vector2(-0.55, 0.78) * u, c + Vector2(0.55, 0.78) * u, 0.12 * u, _dark(col, 0.35))
		"lightning_dash":
			_bolt(img, c + Vector2(0.12, 0) * u, u * 0.92, col)
			_seg(img, c + Vector2(-0.82, -0.30) * u, c + Vector2(-0.40, -0.30) * u, 0.10 * u, _light(col))
			_seg(img, c + Vector2(-0.88, 0.05) * u, c + Vector2(-0.44, 0.05) * u, 0.10 * u, _light(col))
			_seg(img, c + Vector2(-0.82, 0.40) * u, c + Vector2(-0.40, 0.40) * u, 0.10 * u, _light(col))
		"lightning_lance":
			_bolt(img, c, u * 0.98, col, 1.0)
			_poly(img, _pts(c, u, [[-0.10, -0.98], [0.10, -0.98], [0.0, -0.72]]), _light(col, 0.5))
		"lightning_step":
			_bolt(img, c + Vector2(0, -0.22) * u, u * 0.62, col)
			_ring(img, c + Vector2(-0.48, 0.62) * u, 0.20 * u, 0.07 * u, _light(col), 0.9)
			_ring(img, c + Vector2(0.48, 0.62) * u, 0.20 * u, 0.07 * u, _light(col), 0.9)
		"storm_judgment":
			_disc(img, c + Vector2(-0.34, -0.52) * u, 0.30 * u, STEEL_DARK)
			_disc(img, c + Vector2(0.05, -0.60) * u, 0.36 * u, STEEL_DARK)
			_disc(img, c + Vector2(0.42, -0.50) * u, 0.28 * u, STEEL_DARK)
			_seg(img, c + Vector2(-0.55, -0.38) * u, c + Vector2(0.62, -0.38) * u, 0.16 * u, STEEL_DARK)
			_bolt(img, c + Vector2(-0.34, 0.28) * u, u * 0.52, col)
			_bolt(img, c + Vector2(0.30, 0.28) * u, u * 0.52, col)
		"gravity_orb":
			_orb(img, c, u * 0.95, col, 1)
		"gravity_orb_2":
			_orb(img, c, u * 0.95, col, 2)
		"anti_gravity_field":
			_ring(img, c + Vector2(0, 0.30) * u, 0.78 * u, 0.09 * u, col)
			_seg(img, c + Vector2(-0.80, 0.72) * u, c + Vector2(0.80, 0.72) * u, 0.09 * u, _dark(col, 0.2))
			_chevron(img, c + Vector2(-0.38, 0.22) * u, u * 0.34, true, _light(col))
			_chevron(img, c + Vector2(0.38, 0.22) * u, u * 0.34, true, _light(col))
			_chevron(img, c + Vector2(0, 0.05) * u, u * 0.40, true, _light(col, 0.6))
		"heaven_drop":
			_disc(img, c + Vector2(0, -0.62) * u, 0.20 * u, col)
			_poly(img, _pts(c, u, [[-0.16, -0.30], [0.16, -0.30], [0.16, 0.28],
				[0.42, 0.28], [0, 0.72], [-0.42, 0.28], [-0.16, 0.28]]), col)
			_seg(img, c + Vector2(-0.55, 0.82) * u, c + Vector2(-0.20, 0.82) * u, 0.08 * u, _light(col))
			_seg(img, c + Vector2(0.20, 0.82) * u, c + Vector2(0.55, 0.82) * u, 0.08 * u, _light(col))
		_:
			_disc(img, c, 0.5 * u, col)
			_disc(img, c, 0.26 * u, _light(col, 0.5))
	_img_cache[key] = img
	var tex := _tex(img)
	_cache[key] = tex
	return tex

## A bare element glyph (the synergy line's partner side).
static func element_icon(element_key: String) -> Texture2D:
	var key := "elem:" + element_key
	if _cache.has(key):
		return _cache[key]
	var img := _canvas(SIZE, SIZE)
	var c := Vector2(SIZE, SIZE) * 0.5
	var u := SIZE * 0.5
	var col := element_color(element_key)
	match element_key:
		"fire", "brand": _flame(img, c, u * 0.92, col)
		"lightning": _bolt(img, c, u * 0.95, col)
		"gravity": _orb(img, c, u * 0.95, col, 1)
		_: _disc(img, c, 0.5 * u, col)
	_img_cache[key] = img
	var tex := _tex(img)
	_cache[key] = tex
	return tex

# -------------------------------------------------------- condition icons

static func cond_icon(kind: String) -> Texture2D:
	var key := "cond:" + kind
	if _cache.has(key):
		return _cache[key]
	var img := _canvas(SIZE, SIZE)
	var c := Vector2(SIZE, SIZE) * 0.5
	var u := SIZE * 0.5
	match kind:
		"pillar":
			var col := element_color("fire")
			_poly(img, _pts(c, u, [[-0.26, 0.72], [-0.26, -0.30], [0, -0.80],
				[0.26, -0.30], [0.26, 0.72]]), col)
			_poly(img, _pts(c, u, [[-0.11, 0.72], [-0.11, -0.05], [0, -0.38],
				[0.11, -0.05], [0.11, 0.72]]), _light(col, 0.55))
			_seg(img, c + Vector2(-0.62, 0.78) * u, c + Vector2(0.62, 0.78) * u, 0.10 * u, STONE)
		"strike":
			_bolt(img, c + Vector2(0, -0.10) * u, u * 0.9, element_color("lightning"))
			_seg(img, c + Vector2(-0.62, 0.80) * u, c + Vector2(0.62, 0.80) * u, 0.10 * u, STONE)
		"melee":
			_sword(img, c, u * 0.95)
			_seg(img, c + Vector2(0.55, 0.30) * u, c + Vector2(0.72, 0.62) * u, 0.08 * u, SKY)
			_seg(img, c + Vector2(0.30, 0.55) * u, c + Vector2(0.62, 0.80) * u, 0.08 * u, SKY)
		"charge":
			var col := element_color("lightning")
			_poly(img, _pts(c, u, [[-0.05, -0.55], [0.78, 0], [-0.05, 0.55]]), col)
			_seg(img, c + Vector2(-0.85, -0.30) * u, c + Vector2(-0.35, -0.30) * u, 0.11 * u, _light(col))
			_seg(img, c + Vector2(-0.92, 0.05) * u, c + Vector2(-0.38, 0.05) * u, 0.11 * u, _light(col))
			_seg(img, c + Vector2(-0.85, 0.40) * u, c + Vector2(-0.35, 0.40) * u, 0.11 * u, _light(col))
		"rubble":
			var col := element_color("gravity")
			_poly(img, _pts(c, u, [[-0.55, 0.05], [-0.30, -0.42], [0.28, -0.50],
				[0.58, -0.02], [0.34, 0.44], [-0.28, 0.46]]), STONE)
			_seg(img, c + Vector2(-0.28, -0.42) * u, c + Vector2(0.10, 0.05) * u, 0.06 * u, STEEL_DARK)
			for i in 9:
				var t := float(i) / 8.0
				var a := lerpf(2.6, 0.5, t)
				_disc(img, c + Vector2(cos(a), -sin(a)) * Vector2(0.78, 0.62) * u + Vector2(0, -0.25) * u, 0.055 * u, col)
			_poly(img, _pts(c + Vector2(0.72, -0.72) * u, u, [[0.16, 0], [-0.02, -0.14], [-0.02, 0.14]]), col)
		"parts", "parts_broken":
			var col := element_color("fire")
			_ring(img, c, 0.52 * u, 0.20 * u, col)
			for i in 8:
				var a := TAU * float(i) / 8.0
				_disc(img, c + Vector2(cos(a), sin(a)) * 0.62 * u, 0.13 * u, col)
			_disc(img, c, 0.20 * u, _dark(col, 0.3))
			if kind == "parts_broken":
				var dk := Color(0.08, 0.02, 0.02, 0.95)
				_seg(img, c + Vector2(-0.55, -0.62) * u, c + Vector2(-0.08, -0.02) * u, 0.08 * u, dk)
				_seg(img, c + Vector2(-0.08, -0.02) * u, c + Vector2(0.30, 0.34) * u, 0.08 * u, dk)
				_seg(img, c + Vector2(0.30, 0.34) * u, c + Vector2(0.12, 0.66) * u, 0.08 * u, dk)
		"air":
			_chevron(img, c + Vector2(0, -0.28) * u, u * 0.52, true, SKY)
			_chevron(img, c + Vector2(0, 0.18) * u, u * 0.52, true, _light(SKY, 0.25))
			_sword(img, c + Vector2(0.42, 0.30) * u, u * 0.42)
		"downed":
			_chevron(img, c + Vector2(0, -0.30) * u, u * 0.55, false, element_color("gravity"))
			_seg(img, c + Vector2(-0.66, 0.55) * u, c + Vector2(0.66, 0.55) * u, 0.09 * u, STONE)
			for i in 5:
				var a := lerpf(-2.6, -0.5, float(i) / 4.0)
				_disc(img, c + Vector2(cos(a), sin(a)) * 0.42 * u + Vector2(0, 0.55) * u, 0.06 * u, GOLD)
		"hits":
			_shield(img, c, u * 0.92, GOOD, false)
		"hits_over":
			_shield(img, c, u * 0.92, BAD, true)
		"finish_air_exposed":
			_sword(img, c + Vector2(-0.15, 0.05) * u, u * 0.8)
			_chevron(img, c + Vector2(0.48, -0.42) * u, u * 0.36, true, GOLD)
			_ring(img, c + Vector2(-0.15, 0.05) * u, 0.30 * u, 0.07 * u, GOLD, 0.8)
		"finish_electrocuted":
			_ring(img, c, 0.66 * u, 0.09 * u, GOLD)
			_bolt(img, c, u * 0.66, element_color("lightning"))
		"finish_flipped":
			_ring(img, c, 0.68 * u, 0.08 * u, element_color("gravity"), 1.1)
			_chevron(img, c + Vector2(0, -0.30) * u, u * 0.40, true, GOLD)
			_chevron(img, c + Vector2(0, 0.34) * u, u * 0.40, false, GOLD)
		"all_lower":
			_chevron(img, c + Vector2(0, 0.48) * u, u * 0.5, true, STEEL_DARK)
			_chevron(img, c + Vector2(0, 0.05) * u, u * 0.5, true, STEEL)
			_chevron(img, c + Vector2(0, -0.38) * u, u * 0.5, true, GOLD)
		"core":
			_core(img, c, u, GOLD)
		"core_dark":
			_ring(img, c, 0.58 * u, 0.12 * u, STEEL_DARK)
			_disc(img, c, 0.36 * u, Color(0.16, 0.16, 0.20))
			var dk := Color(0.45, 0.46, 0.52)
			_seg(img, c + Vector2(-0.3, -0.4) * u, c + Vector2(0.02, 0.0) * u, 0.06 * u, dk)
			_seg(img, c + Vector2(0.02, 0.0) * u, c + Vector2(-0.14, 0.42) * u, 0.06 * u, dk)
		"steal":
			_core(img, c, u, GOLD)
			for i in 4:
				var a := TAU * float(i) / 4.0
				var tip := c + Vector2(cos(a), sin(a)) * 0.30 * u
				var bas := c + Vector2(cos(a), sin(a)) * 0.52 * u
				var side := Vector2(-sin(a), cos(a)) * 0.10 * u
				_poly(img, PackedVector2Array([tip, bas + side, bas - side]), GOLD)
		"flag":
			_ring(img, c, 0.55 * u, 0.10 * u, GOLD)
			_ring(img, c, 0.30 * u, 0.08 * u, GOLD)
			_disc(img, c, 0.12 * u, GOLD)
		"fresh":
			_disc(img, c, 0.30 * u, Color(1.0, 0.55, 0.25))
			_ring(img, c, 0.52 * u, 0.09 * u, Color(1.0, 0.75, 0.35))
			_disc(img, c, 0.13 * u, Color(1.0, 0.9, 0.6))
		"empty":
			_ring(img, c, 0.55 * u, 0.07 * u, Color(0.6, 0.63, 0.72, 0.8), 0.7)
		"met":
			_disc(img, c, 0.52 * u, GOLD)
			_seg(img, c + Vector2(-0.30, 0.02) * u, c + Vector2(-0.08, 0.26) * u, 0.11 * u, Color(0.15, 0.10, 0.02))
			_seg(img, c + Vector2(-0.08, 0.26) * u, c + Vector2(0.34, -0.28) * u, 0.11 * u, Color(0.15, 0.10, 0.02))
		"hero":
			_poly(img, _pts(c, u, [[0, -0.85], [0.55, 0.15], [0.42, 0.80],
				[-0.42, 0.80], [-0.55, 0.15]]), STEEL_DARK)
			_disc(img, c + Vector2(0, -0.05) * u, 0.30 * u, Color(0.85, 0.78, 0.70))
			_seg(img, c + Vector2(-0.16, -0.08) * u, c + Vector2(0.16, -0.08) * u, 0.07 * u, Color(0.10, 0.10, 0.14))
		_:
			_disc(img, c, 0.45 * u, STEEL)
	_img_cache[key] = img
	var tex := _tex(img)
	_cache[key] = tex
	return tex

# -------------------------------------------------------------- boss icons

static func boss_icon(base_id: String) -> Texture2D:
	var key := "boss:" + base_id
	if _cache.has(key):
		return _cache[key]
	var img := _canvas(SIZE, SIZE)
	var c := Vector2(SIZE, SIZE) * 0.5
	var u := SIZE * 0.5
	match base_id:
		"ignis":
			var col := element_color("fire")
			_poly(img, _pts(c, u, [[-0.72, 0.85], [-0.55, -0.45], [-0.30, -0.72],
				[0.30, -0.72], [0.55, -0.45], [0.72, 0.85]]), STEEL_DARK)
			_poly(img, _pts(c, u, [[-0.55, -0.45], [-0.85, -0.90], [-0.28, -0.68]]), _dark(col, 0.25))
			_poly(img, _pts(c, u, [[0.55, -0.45], [0.85, -0.90], [0.28, -0.68]]), _dark(col, 0.25))
			_poly(img, _pts(c, u, [[-0.34, 0.18], [0.34, 0.18], [0.26, 0.52], [-0.26, 0.52]]), col)
			_poly(img, _pts(c, u, [[-0.34, 0.18], [0.34, 0.18], [0.30, 0.30], [-0.30, 0.30]]), _light(col, 0.55))
			_disc(img, c + Vector2(-0.30, -0.28) * u, 0.07 * u, col)
			_disc(img, c + Vector2(0.30, -0.28) * u, 0.07 * u, col)
		"volt":
			var col := element_color("lightning")
			_poly(img, _pts(c, u, [[-0.55, 0.85], [-0.55, -0.10], [-0.30, -0.55],
				[0.30, -0.55], [0.55, -0.10], [0.55, 0.85], [0.20, 0.55],
				[0, 0.85], [-0.20, 0.55]]), STEEL_DARK)
			_seg(img, c + Vector2(-0.55, -0.12) * u, c + Vector2(0.55, -0.12) * u, 0.09 * u, STEEL)
			_bolt(img, c + Vector2(0, -0.55) * u, u * 0.34, col)
			_disc(img, c + Vector2(-0.26, 0.12) * u, 0.06 * u, col)
			_disc(img, c + Vector2(0.26, 0.12) * u, 0.06 * u, col)
		"gravia":
			var col := element_color("gravity")
			_poly(img, _pts(c, u, [[-0.62, -0.05], [0.05, -0.92], [0.30, -0.30],
				[0.68, -0.02], [0.30, 0.16], [-0.30, 0.16]]), Color(0.30, 0.20, 0.45))
			_seg(img, c + Vector2(-0.62, 0.02) * u, c + Vector2(0.68, 0.02) * u, 0.10 * u, _dark(col, 0.2))
			_orb(img, c + Vector2(0, 0.58) * u, u * 0.34, col, 1)
		_:
			_disc(img, c, 0.62 * u, STEEL_DARK)
			_disc(img, c, 0.3 * u, STEEL)
	_img_cache[key] = img
	var tex := _tex(img)
	_cache[key] = tex
	return tex

# ------------------------------------------------------- in-world strip

## The strip texture over the boss's core (v13): the focused
## variation's skill icon + rank dots, then one icon per component
## with its pips underneath. When the steal is ready the strip is
## a single large golden core. No words fly over the boss anymore.
static func render_strip(skill_id: String, rank: int, components: Array, ready: bool) -> Texture2D:
	if ready:
		var rimg := _canvas(200, 112)
		rimg.fill(Color(0.02, 0.03, 0.06, 0.55))
		_core(rimg, Vector2(100, 56), 50.0, GOLD)
		_ring(rimg, Vector2(100, 56), 45.0, 3.0, _light(GOLD, 0.3))
		return _tex(rimg)
	var block := 104
	var w := 116 + block * components.size()
	var img := _canvas(w, 112)
	# A translucent backing so the strip reads as one unit
	# wherever it lands on screen (v13 framing pass).
	img.fill(Color(0.02, 0.03, 0.06, 0.55))
	# Skill block: icon + rank dots under it.
	var simg := skill_icon(skill_id).get_image()
	simg.resize(68, 68)
	img.blend_rect(simg, Rect2i(0, 0, 68, 68), Vector2i(18, 8))
	for i in rank:
		_disc(img, Vector2(30 + i * 22, 94), 7.0, GOLD)
	for i in components.size():
		var comp: Dictionary = components[i]
		var bx := 116 + block * i
		var cc := Vector2(bx + block * 0.5, 40)
		var cimg := cond_icon(comp_icon_kind(comp)).get_image()
		cimg.resize(64, 64)
		img.blend_rect(cimg, Rect2i(0, 0, 64, 64), Vector2i(int(cc.x) - 32, 8))
		var col := comp_color(comp)
		var needed := int(comp.get("needed", 0))
		var count := int(comp.get("count", 0))
		if needed > 0:
			var total := needed * 24.0
			for k in needed:
				var pc := Vector2(cc.x - total * 0.5 + 12 + k * 24, 94)
				if String(comp.get("kind", "")) == "hits":
					if k < count:
						_disc(img, pc, 8.0, BAD)
					else:
						_ring(img, pc, 8.0, 2.6, GOOD)
				elif k < count:
					_disc(img, pc, 8.5, col)
				else:
					_ring(img, pc, 8.5, 2.6, Color(1, 1, 1, 0.55))
		elif bool(comp.get("done", false)):
			_disc(img, Vector2(cc.x, 94), 9.0, GOLD)
		else:
			_ring(img, Vector2(cc.x, 94), 9.0, 2.6, Color(1, 1, 1, 0.45))
	return _tex(img)
