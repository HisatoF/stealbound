class_name IconKit
extends RefCounted
## The visual vocabulary (v13, glyphs swapped in v14): every skill,
## condition component, element and boss gets ONE icon with a
## consistent grammar -- the element colour carries the attribute,
## the shape carries the meaning, pips carry the count. Panels
## stopped asking the player to READ sentences; the same
## information now rides on icons + pips + short names, and the
## full sentences live behind a detail toggle (proposal ch.05:
## progress is icons and numbers).
##
## Since v14 the glyphs are bold silhouettes from game-icons.net
## (CC BY 3.0; authors credited in README and on the map screen),
## pre-rasterised white-on-transparent into assets/icons/ by
## tools/rasterize_icons.gd and tinted here with the grammar's
## colours, so the HUD, the build screen and the in-world strip
## all share one look. Pips, rings and the empty-slot mark stay
## code-drawn.

const SIZE := 112  ## standard icon canvas (px)
const ICON_DIR := "res://assets/icons/"

static var _cache: Dictionary = {}
static var _img_cache: Dictionary = {}  ## source rasters (verification)

## The source raster behind a skill icon: texture readback is
## unreliable headless, so verification probes the raster itself.
static func skill_image(skill_id: String) -> Image:
	skill_icon(skill_id)
	var info := EnemyData.skill_info(skill_id)
	var col := element_color(String(info["element_key"]))
	return _img_cache[_glyph_key(_skill_glyph_name(skill_id), col)]

## Slots whose approved main glyph read poorly on the real
## screens (v14 check): the sun-spear read as a burst, not a
## lance, so the lance rides on the crossed zeus-sword instead.
const SKILL_GLYPH_ALIAS := {"lightning_lance": "alt_lance1",
	"ember_step": "flame_dash_2", "ember_brand": "brand_flare", "void_ward": "anti_gravity_field",
	"stolen_sky": "heaven_drop",
	"spark_hop": "lightning_step", "thunder_chain": "storm_judgment"}
## The knight-helm read as a tower and the witch-face as a
## Halloween mask; the chess-knight and the robe read instantly.
const BOSS_GLYPH_ALIAS := {"volt": "alt_volt", "gravia": "alt_gravia",
	"cinder_knight": "alt_volt", "storm_imp": "volt", "sovereign": "alt_gravia"}

static func _skill_glyph_name(skill_id: String) -> String:
	return String(SKILL_GLYPH_ALIAS.get(skill_id, skill_id))

static func _glyph_key(name: String, col: Color) -> String:
	return "glyph:" + name + "#" + col.to_html()

## Load one pre-rasterised white silhouette and tint it with the
## grammar colour. The result is cached as texture AND as the
## source raster (verification probes the raster itself).
static func _glyph(name: String, col: Color) -> Texture2D:
	var key := _glyph_key(name, col)
	if _cache.has(key):
		return _cache[key]
	var tex := load(ICON_DIR + name + ".png") as Texture2D
	var img := tex.get_image()
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	if img.get_width() != SIZE:
		img.resize(SIZE, SIZE, Image.INTERPOLATE_LANCZOS)
	for y in SIZE:
		for x in SIZE:
			var p := img.get_pixel(x, y)
			if p.a > 0.001:
				img.set_pixel(x, y, Color(col.r, col.g, col.b, p.a))
	_img_cache[key] = img
	var out := _tex(img)
	_cache[key] = out
	return out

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
	var info := EnemyData.skill_info(skill_id)
	var col := element_color(String(info["element_key"]))
	var glyph_name := _skill_glyph_name(skill_id)
	if ResourceLoader.exists(ICON_DIR + glyph_name + ".png"):
		var tex := _glyph(glyph_name, col)
		_cache[key] = tex
		return tex
	# Unknown skill: a plain element disc (defensive fallback).
	var img := _canvas(SIZE, SIZE)
	var c := Vector2(SIZE, SIZE) * 0.5
	_disc(img, c, SIZE * 0.25, col)
	_disc(img, c, SIZE * 0.13, _light(col, 0.5))
	_img_cache[_glyph_key(glyph_name, col)] = img
	var tex2 := _tex(img)
	_cache[key] = tex2
	return tex2

## A bare element glyph (the synergy line's partner side).
static func element_icon(element_key: String) -> Texture2D:
	var key := "elem:" + element_key
	if _cache.has(key):
		return _cache[key]
	var col := element_color(element_key)
	var tex: Texture2D
	if ResourceLoader.exists(ICON_DIR + "elem_" + element_key + ".png"):
		tex = _glyph("elem_" + element_key, col)
	else:
		var img := _canvas(SIZE, SIZE)
		_disc(img, Vector2(SIZE, SIZE) * 0.5, SIZE * 0.25, col)
		tex = _tex(img)
	_cache[key] = tex
	return tex

# -------------------------------------------------------- condition icons

## The tint each condition glyph reads in (v14): the silhouette
## carries the meaning, the colour carries the verdict -- element
## colours for sources, green/red for the hit-limit shield, gold
## for finishes, the core and the steal.
static func _cond_color(kind: String) -> Color:
	match kind:
		"pillar", "parts", "parts_broken": return element_color("fire")
		"strike", "charge", "finish_electrocuted": return element_color("lightning")
		"melee", "hero": return STEEL
		"rubble": return STONE
		"air": return SKY
		"downed", "finish_flipped": return element_color("gravity")
		"hits": return GOOD
		"hits_over": return BAD
		"core_dark": return Color(0.42, 0.44, 0.52)
		"fresh": return Color(1.0, 0.62, 0.25)
	return GOLD

static func cond_icon(kind: String) -> Texture2D:
	var key := "cond:" + kind
	if _cache.has(key):
		return _cache[key]
	var tex: Texture2D
	if kind == "empty":
		# The empty slot stays code-drawn (a dashed ring, v13).
		var img := _canvas(SIZE, SIZE)
		_ring(img, Vector2(SIZE, SIZE) * 0.5, SIZE * 0.275, SIZE * 0.035,
			Color(0.6, 0.63, 0.72, 0.8), 0.7)
		_img_cache[key] = img
		tex = _tex(img)
	elif ResourceLoader.exists(ICON_DIR + kind + ".png"):
		tex = _glyph(kind, _cond_color(kind))
	else:
		var img2 := _canvas(SIZE, SIZE)
		_disc(img2, Vector2(SIZE, SIZE) * 0.5, SIZE * 0.225, STEEL)
		_img_cache[key] = img2
		tex = _tex(img2)
	_cache[key] = tex
	return tex

# -------------------------------------------------------------- boss icons

static func boss_icon(base_id: String) -> Texture2D:
	var key := "boss:" + base_id
	if _cache.has(key):
		return _cache[key]
	var tex: Texture2D
	var glyph_name := String(BOSS_GLYPH_ALIAS.get(base_id, base_id))
	if ResourceLoader.exists(ICON_DIR + glyph_name + ".png"):
		var col := element_color("fire")
		match base_id:
			"volt": col = element_color("lightning")
			"gravia": col = element_color("gravity")
		tex = _glyph(glyph_name, col)
	else:
		var img := _canvas(SIZE, SIZE)
		var c := Vector2(SIZE, SIZE) * 0.5
		_disc(img, c, SIZE * 0.31, STEEL_DARK)
		_disc(img, c, SIZE * 0.15, STEEL)
		_img_cache[key] = img
		tex = _tex(img)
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
		rimg.fill(Color(0.02, 0.03, 0.06, 0.18))
		_core(rimg, Vector2(100, 56), 50.0, GOLD)
		_ring(rimg, Vector2(100, 56), 45.0, 3.0, _light(GOLD, 0.3))
		return _tex(rimg)
	var block := 104
	var w := 116 + block * components.size()
	var img := _canvas(w, 112)
	# A translucent backing so the strip reads as one unit
	# wherever it lands on screen (v13 framing pass).
	img.fill(Color(0.02, 0.03, 0.06, 0.18))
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
