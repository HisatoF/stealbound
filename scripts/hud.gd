class_name HUD
extends CanvasLayer
## All UI is built in code. Since v13 the presentation is a
## visual language (proposal ch.05: progress is icons + numbers):
## skills, condition components and outcomes are ICONS drawn by
## IconKit, progress is PIPS, and names shrink to short labels.
## Full sentences survive only behind a 詳細 (detail) toggle.
## Touch controls (virtual joystick + buttons) show on touch
## devices for the smartphone verification builds.

signal start_pressed
signal restart_pressed
signal close_pressed
signal map_chosen(enemy_id: String)
signal next_pressed
signal retry_pressed
signal declare_chosen(rank: int)
signal build_pressed
signal build_closed
signal build_owned_pressed(skill_id: String)
signal build_slot_pressed(idx: int)
signal codex_pressed
signal codex_closed
signal title_start_pressed
signal pause_resume_pressed
signal settings_changed(bgm: float, sfx: float, guide: int)

var player_ref: Player

var _player_bar: ProgressBar
var _boss_bar: ProgressBar
var _boss_fill: StyleBoxFlat
var _boss_wrap: Control
var _boss_ghost: ProgressBar
var _boss_cur := 100.0
var _boss_max := 100.0
var _ghost_value := 100.0
var _ghost_delay := 0.0
## v11 part gauges: small screen-space bars projected over the
## boss's breakable part cores (pool of 3: name + remaining bar).
var _part_gauges: Array = []  ## {root, fill, label, frac}
## v11 JUST banner: its own label, bigger and cyan, so a just
## judgement never shares a channel with story banners.
var _just_label: Label
var _just_alpha := 0.0
var _just_text := ""
## v11 screen-edge feedback: red flash on hurt, cyan on JUST.
var _flash_hurt_rect: ColorRect
var _flash_just_rect: ColorRect
var _hurt_arc: HurtArc

## The hurt-direction arc (v11): a red arc segment drawn at the
## screen edge on the side the damage came from.
class HurtArc:
	extends Control
	var angle := 0.0  ## screen-space radians (0 = right, + = clockwise)
	var strength := 0.0
	func _draw() -> void:
		if strength <= 0.01:
			return
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.40
		var col := Color(1.0, 0.25, 0.2, 0.6 * strength)
		draw_arc(c, r, angle - 0.55, angle + 0.55, 28, col, 15.0, true)
		draw_arc(c, r - 20.0, angle - 0.4, angle + 0.4, 24, Color(1.0, 0.4, 0.3, 0.35 * strength), 6.0, true)

## v13 pips: `needed` circles, the first `count` filled. In
## "hits" mode the filled ones are red (damage taken) and the
## hollow ones are the allowance left, in green.
class Pips:
	extends Control
	var count := 0
	var needed := 0
	var color := Color(0.85, 0.88, 0.95)
	var mode := "fill"
	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func setup(c: int, n: int, col: Color, m := "fill") -> void:
		count = c
		needed = n
		color = col
		mode = m
		custom_minimum_size = Vector2(maxi(n, 1) * 16.0, 14.0)
		queue_redraw()
	func filled() -> int:
		return mini(count, needed)
	func _draw() -> void:
		for i in needed:
			var c := Vector2(8.0 + i * 16.0, 7.0)
			if mode == "hits":
				if i < count:
					draw_circle(c, 5.5, Color(1.0, 0.35, 0.25))
				else:
					draw_arc(c, 5.5, 0, TAU, 12, Color(0.45, 0.9, 0.5, 0.8), 2.0, true)
			elif i < count:
				draw_circle(c, 5.5, color)
			else:
				draw_arc(c, 5.5, 0, TAU, 12, Color(1, 1, 1, 0.5), 2.0, true)

## v13 synergy link: two icons joined by a line. Live synergy
## runs gold with travelling sparks; a dormant one is a grey
## dashed line between dimmed icons. No words carry it.
class SynergyView:
	extends Control
	var active := false
	var _phase := 0.0
	var _icon_a: TextureRect
	var _icon_b: TextureRect
	func _init() -> void:
		custom_minimum_size = Vector2(190, 56)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_icon_a = TextureRect.new()
		_icon_a.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_icon_a.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		_icon_a.position = Vector2(0, 6)
		_icon_a.size = Vector2(44, 44)
		_icon_a.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_icon_a)
		_icon_b = TextureRect.new()
		_icon_b.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_icon_b.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		_icon_b.position = Vector2(146, 6)
		_icon_b.size = Vector2(44, 44)
		_icon_b.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_icon_b)
	func setup(tex_a: Texture2D, tex_b: Texture2D, is_active: bool) -> void:
		_icon_a.texture = tex_a
		_icon_b.texture = tex_b
		active = is_active
		var m := Color(1, 1, 1) if is_active else Color(0.45, 0.45, 0.5, 0.7)
		_icon_a.modulate = m
		_icon_b.modulate = m
		set_process(is_active)
		queue_redraw()
	func _process(delta: float) -> void:
		_phase = fposmod(_phase + delta * 1.4, 1.0)
		queue_redraw()
	func _draw() -> void:
		var a := Vector2(48, 28)
		var b := Vector2(142, 28)
		if active:
			draw_line(a, b, Color(1.0, 0.82, 0.3, 0.55), 5.0, true)
			draw_line(a, b, Color(1.0, 0.9, 0.5, 0.95), 2.0, true)
			for k in 3:
				var t := fposmod(_phase + float(k) / 3.0, 1.0)
				draw_circle(a.lerp(b, t), 3.2, Color(1.0, 0.95, 0.65))
		else:
			var segs := 7
			for i in segs:
				if i % 2 == 0:
					draw_line(a.lerp(b, float(i) / segs), a.lerp(b, float(i + 1) / segs),
						Color(0.6, 0.62, 0.7, 0.6), 2.0, true)

var _boss_name_label: Label
var _condition_panel: PanelContainer
var _cond_rows: VBoxContainer
var _cond_state: Dictionary = {}
var _cond_pips: Dictionary = {}  ## "v:c" -> Pips (verification)
var _declared_expanded := false
var _banner: Label
var _banner_alpha := 0.0
var _map_panel: CenterContainer
var _map_title: Label
var _map_intro: Label
var _map_options: VBoxContainer
var _map_footer_box: VBoxContainer
var _map_build_btn: Button
var _map_option_count := 0
var _intro_panel: CenterContainer
var _disc_title: Label
var _disc_boss_icon: TextureRect
var _disc_boss_name: Label
var _disc_body: Label
var _disc_scroll: ScrollContainer
var _disc_detail_btn: Button
var _declare_row: GridContainer
var _declare_cards: Dictionary = {}  ## rank -> {btn, flag}
var _result_panel: CenterContainer
var _result_head: TextureRect
var _result_rows: VBoxContainer
var _result_counts: Label
var _result_detail: Label
var _result_scroll: ScrollContainer
var _result_detail_btn: Button
var _result_row_count := 0
var _result_unmet_count := 0
var _close_btn: Button
var _next_btn: Button
var _retry_btn: Button
var _font: Font
## v12 build screen (proposal ch.08): owned vs equipped skills.
var _codex_panel: CenterContainer
var _codex_grid: GridContainer
var _codex_summary: Label
var _codex_entry_count := 0
var _build_panel: CenterContainer
var _build_slots: HBoxContainer
var _build_owned: GridContainer
var _build_synergy_box: VBoxContainer
var _build_note: Label
var _synergy_active_any := false
var _equip_box: HBoxContainer  ## combat-HUD strip: 4 equip icons
var _equip_ids: Array = []
var _title_panel: CenterContainer
var _pause_panel: CenterContainer
var _bgm_slider: HSlider
var _sfx_slider: HSlider
var _guide_btn: Button
var _guide_level := 2

# Touch controls
var _touch_root: Control
var _joy_view: JoyView
var _joy_touch := -1

class JoyView extends Control:
	var knob := Vector2.ZERO  ## -1..1
	var active := false
	func _draw() -> void:
		var c := size * 0.5
		var r := size.x * 0.5 - 6.0
		draw_circle(c, r, Color(1, 1, 1, 0.16))
		draw_arc(c, r, 0, TAU, 48, Color(1, 1, 1, 0.5), 3.0)
		var k := c + knob * r * 0.55
		draw_circle(k, 34.0, Color(1, 1, 1, 0.5) if active else Color(1, 1, 1, 0.32))

func _ready() -> void:
	_font = _load_font()
	_build_top_bar()
	_build_banner()
	_build_guides()
	_build_map()
	_build_intro()
	_build_result()
	_build_build()
	_build_codex()
	_build_touch()
	_build_title_pause()

## v11 guide layer: JUST banner, edge flashes, the hurt-direction
## arc and the part-gauge pool. All built once, driven per frame.
func _build_guides() -> void:
	_flash_hurt_rect = ColorRect.new()
	_flash_hurt_rect.color = Color(0.85, 0.12, 0.08, 0.0)
	_flash_hurt_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash_hurt_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_flash_hurt_rect)
	_flash_just_rect = ColorRect.new()
	_flash_just_rect.color = Color(0.3, 0.85, 1.0, 0.0)
	_flash_just_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash_just_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_flash_just_rect)
	_hurt_arc = HurtArc.new()
	_hurt_arc.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hurt_arc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hurt_arc)
	_just_label = _label("", 60, Color(0.55, 0.97, 1.0))
	_just_label.set_anchors_preset(Control.PRESET_CENTER)
	_just_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_just_label.offset_left = -600
	_just_label.offset_right = 600
	_just_label.offset_top = -215
	_just_label.offset_bottom = -150
	_just_label.modulate.a = 0.0
	add_child(_just_label)
	# Part gauges: a name strip over a thin bar, 104 px wide.
	for i in 3:
		var root := Control.new()
		root.custom_minimum_size = Vector2(104, 30)
		root.size = Vector2(104, 30)
		root.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var lab := _label("", 11, Color(0.95, 0.95, 0.95))
		lab.position = Vector2(0, -2)
		root.add_child(lab)
		var bg := ColorRect.new()
		bg.color = Color(0.05, 0.05, 0.08, 0.8)
		bg.position = Vector2(0, 15)
		bg.size = Vector2(104, 9)
		root.add_child(bg)
		var fill := ColorRect.new()
		fill.color = Color(0.45, 0.9, 0.5)
		fill.position = Vector2(1, 16)
		fill.size = Vector2(102, 7)
		root.add_child(fill)
		root.visible = false
		add_child(root)
		_part_gauges.append({"root": root, "fill": fill, "label": lab, "frac": 1.0})

func _load_font() -> Font:
	var path := "res://assets/noto-sans-jp-v57-japanese-regular.ttf"
	if ResourceLoader.exists(path):
		var f := load(path) as Font
		if f != null:
			return f
	var sf := SystemFont.new()
	sf.font_names = PackedStringArray(["Noto Sans JP", "Noto Sans CJK JP", "Hiragino Sans", "Yu Gothic", "Meiryo", "sans-serif"])
	return sf

func _label(text: String, size: int, color := Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", _font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.65))
	l.add_theme_constant_override("shadow_offset_x", 2)
	l.add_theme_constant_override("shadow_offset_y", 2)
	return l

func _bar(width: float, fill: Color) -> ProgressBar:
	var b := ProgressBar.new()
	b.custom_minimum_size = Vector2(width, 20)
	b.max_value = 100
	b.value = 100
	b.show_percentage = false
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.08, 0.08, 0.1, 0.95)
	bg.set_corner_radius_all(4)
	bg.set_border_width_all(1)
	bg.border_color = Color(1, 1, 1, 0.3)
	var fg := StyleBoxFlat.new()
	fg.bg_color = fill
	fg.set_corner_radius_all(4)
	b.add_theme_stylebox_override("background", bg)
	b.add_theme_stylebox_override("fill", fg)
	return b

## An icon in a fixed square (v13 visual vocabulary).
func _icon_rect(tex: Texture2D, px: float) -> TextureRect:
	var t := TextureRect.new()
	t.texture = tex
	t.custom_minimum_size = Vector2(px, px)
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return t

## The rank badge: a small dark chip with the element-coloured
## border and the Roman numeral (numerals stay -- they are the
## shortest possible label, not a sentence).
func _rank_badge(rank: int, element_key: String) -> Label:
	var l := _label(EnemyData.rank_label(rank), 13, Color(0.95, 0.93, 0.88))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.custom_minimum_size = Vector2(30, 22)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.05, 0.09, 0.92)
	sb.set_corner_radius_all(5)
	sb.set_border_width_all(2)
	sb.border_color = IconKit.element_color(element_key)
	l.add_theme_stylebox_override("normal", sb)
	return l

## Children of a Button must not eat its clicks.
func _ignore_mouse(ctrl: Control) -> void:
	ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for ch in ctrl.get_children():
		_ignore_mouse(ch)

## One condition component as icon + pips (v13). `register_key`
## files the Pips control for verification lookups.
func _comp_view(comp: Dictionary, icon_px: float, register_key := "") -> Control:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 4)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var kind := IconKit.comp_icon_kind(comp)
	hb.add_child(_icon_rect(IconKit.cond_icon(kind), icon_px))
	var needed := int(comp.get("needed", 0))
	if needed > 0:
		var p := Pips.new()
		var mode := "hits" if String(comp.get("kind", "")) == "hits" else "fill"
		p.setup(int(comp.get("count", 0)), needed, IconKit.comp_color(comp), mode)
		hb.add_child(p)
		if register_key != "":
			_cond_pips[register_key] = p
	elif String(comp.get("kind", "")) == "finish":
		# A finish is a single pending ring: hollow until the blow
		# lands in the right context, gold when it did.
		var p2 := Pips.new()
		p2.setup(1 if bool(comp.get("done", false)) else 0, 1, IconKit.GOLD)
		hb.add_child(p2)
		if register_key != "":
			_cond_pips[register_key] = p2
	return hb

func _build_top_bar() -> void:
	var top := HBoxContainer.new()
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_left = 14
	top.offset_top = 10
	top.offset_right = -14
	top.offset_bottom = 92
	top.add_theme_constant_override("separation", 18)
	add_child(top)

	var pbox := VBoxContainer.new()
	_player_bar = _bar(250, Color(0.3, 0.65, 1.0))
	pbox.add_child(_player_bar)
	# The equip strip (v12 text -> v13 icons): four icon slots
	# under the player bar, driven by set_equip_display.
	_equip_box = HBoxContainer.new()
	_equip_box.add_theme_constant_override("separation", 5)
	_equip_box.visible = false
	pbox.add_child(_equip_box)
	top.add_child(pbox)

	var sp1 := Control.new()
	sp1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(sp1)

	var bbox := VBoxContainer.new()
	_boss_name_label = _label("炎の巨像 イグニス", 17, Color(1.0, 0.8, 0.6))
	_boss_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bbox.add_child(_boss_name_label)
	# The ghost bar (v11) sits UNDER the real fill: damage leaves a
	# pale afterimage that drains a beat later, so the size of a
	# hit stays visible after the number is gone.
	_boss_wrap = Control.new()
	_boss_wrap.custom_minimum_size = Vector2(440, 20)
	_boss_ghost = _bar(440, Color(0.95, 0.93, 0.88))
	(_boss_ghost.get_theme_stylebox("fill") as StyleBoxFlat).bg_color = Color(0.95, 0.93, 0.88, 0.55)
	_boss_ghost.set_anchors_preset(Control.PRESET_FULL_RECT)
	_boss_ghost.custom_minimum_size = Vector2.ZERO
	_boss_wrap.add_child(_boss_ghost)
	_boss_bar = _bar(440, Color(0.95, 0.35, 0.15))
	_boss_fill = _boss_bar.get_theme_stylebox("fill") as StyleBoxFlat
	_boss_bar.set_anchors_preset(Control.PRESET_FULL_RECT)
	_boss_bar.custom_minimum_size = Vector2.ZERO
	_boss_wrap.add_child(_boss_bar)
	bbox.add_child(_boss_wrap)
	top.add_child(bbox)

	var sp2 := Control.new()
	sp2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(sp2)

	_condition_panel = PanelContainer.new()
	_condition_panel.custom_minimum_size = Vector2(300, 0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.05, 0.08, 0.9)
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(10)
	sb.set_border_width_all(1)
	sb.border_color = Color(1.0, 0.8, 0.35, 0.45)
	_condition_panel.add_theme_stylebox_override("panel", sb)
	_cond_rows = VBoxContainer.new()
	_cond_rows.add_theme_constant_override("separation", 5)
	_condition_panel.add_child(_cond_rows)
	top.add_child(_condition_panel)
	set_condition_state({"mode": "battle", "variations": [], "ready": false})

# ------------------------------------------------------- condition panel

## The combat condition display (v13): one compact row per
## variation -- skill icon, rank badge, then each component as
## icon + pips. The DECLARED variation expands into one row per
## component, with per-part HP bars (the declaration bonus of
## proposal ch.05, now drawn instead of written). When the steal
## is ready a gold steal icon heads the panel.
func set_condition_state(state: Dictionary) -> void:
	_cond_state = state
	_cond_pips.clear()
	_declared_expanded = false
	for c in _cond_rows.get_children():
		c.queue_free()
	if bool(state.get("ready", false)):
		var rr := HBoxContainer.new()
		rr.add_theme_constant_override("separation", 6)
		var si := _icon_rect(IconKit.cond_icon("steal"), 34)
		si.modulate = Color(1.3, 1.15, 0.6)
		rr.add_child(si)
		var rl := _label("奪取可能", 17, Color(1.0, 0.85, 0.35))
		rr.add_child(rl)
		_cond_rows.add_child(rr)
	if String(state.get("mode", "battle")) == "road":
		var br := HBoxContainer.new()
		br.add_theme_constant_override("separation", 6)
		br.add_child(_icon_rect(IconKit.boss_icon(String(state.get("boss_id", ""))), 34))
		# v18: road progress as pips beside the boss portrait --
		# encounters cleared on the way to the gate, no words.
		var rp := Pips.new()
		rp.setup(int(state.get("road_done", 0)), maxi(1, int(state.get("road_total", 1))),
			Color(0.95, 0.8, 0.4))
		br.add_child(rp)
		_cond_rows.add_child(br)
	var vars: Array = state.get("variations", [])
	for vi in vars.size():
		var v: Dictionary = vars[vi]
		var sid := String(v.get("skill_id", ""))
		var ekey := String(EnemyData.skill_info(sid)["element_key"])
		var comps: Array = v.get("components", [])
		if bool(v.get("declared", false)):
			_declared_expanded = true
			var head := HBoxContainer.new()
			head.add_theme_constant_override("separation", 5)
			head.add_child(_icon_rect(IconKit.skill_icon(sid), 30))
			head.add_child(_rank_badge(int(v.get("rank", 1)), ekey))
			head.add_child(_icon_rect(IconKit.cond_icon("flag"), 22))
			_cond_rows.add_child(head)
			for ci in comps.size():
				var comp: Dictionary = comps[ci]
				_cond_rows.add_child(_comp_view(comp, 24, "%d:%d" % [vi, ci]))
				if String(comp.get("kind", "")) == "parts" and comp.has("detail"):
					for pd in comp["detail"]:
						_cond_rows.add_child(_part_detail_row(pd))
		else:
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 5)
			row.add_child(_icon_rect(IconKit.skill_icon(sid), 30))
			row.add_child(_rank_badge(int(v.get("rank", 1)), ekey))
			for ci in comps.size():
				row.add_child(_comp_view(comps[ci], 24, "%d:%d" % [vi, ci]))
			if bool(v.get("met", false)):
				row.add_child(_icon_rect(IconKit.cond_icon("met"), 22))
			_cond_rows.add_child(row)

## One breakable part inside the declared expansion: the parts
## icon, a mini HP bar, and the broken icon once it is gone.
func _part_detail_row(pd: Dictionary) -> Control:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 5)
	var broken := bool(pd.get("broken", false))
	hb.add_child(_icon_rect(IconKit.cond_icon("parts_broken" if broken else "parts"), 20))
	var bar := _bar(110, Color(1.0, 0.55, 0.25))
	bar.custom_minimum_size = Vector2(110, 10)
	bar.value = 0.0 if broken else float(pd.get("frac", 1.0)) * 100.0
	hb.add_child(bar)
	if broken:
		hb.add_child(_icon_rect(IconKit.cond_icon("met"), 18))
	return hb

## The last condition state main handed over (verification).
func condition_state() -> Dictionary:
	return _cond_state

## Filled pips of variation vi's component ci (verification).
func condition_pip_filled(vi: int, ci: int) -> int:
	var p = _cond_pips.get("%d:%d" % [vi, ci], null)
	return (p as Pips).filled() if p != null else -1

## Whether the declared variation is currently expanded.
func condition_declared_expanded() -> bool:
	return _declared_expanded

func _build_banner() -> void:
	_banner = _label("", 46, Color(1.0, 0.85, 0.3))
	_banner.set_anchors_preset(Control.PRESET_CENTER)
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner.offset_left = -500
	_banner.offset_right = 500
	_banner.offset_top = -140
	_banner.offset_bottom = -80
	_banner.modulate.a = 0.0
	add_child(_banner)

## The shared modal-panel scaffold (v9): centred dark panel with
## the standard style; returns [CenterContainer, VBoxContainer].
## Every full-screen panel (map / disclosure / result) uses it.
func _panel_shell(separation := 14) -> Array:
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(cc)
	var pc := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.07, 0.1, 0.95)
	sb.set_corner_radius_all(12)
	sb.set_content_margin_all(26)
	sb.set_border_width_all(1)
	sb.border_color = Color(1, 1, 1, 0.2)
	pc.add_theme_stylebox_override("panel", sb)
	cc.add_child(pc)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", separation)
	pc.add_child(vb)
	cc.visible = false
	return [cc, vb]

func _panel_box(title: String, title_color: Color) -> VBoxContainer:
	var pair := _panel_shell(14)
	var vb := pair[1] as VBoxContainer
	var t := _label(title, 30, title_color)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(t)
	return vb

func _panel_button(text: String, min_size := Vector2(220, 52), font_size := 20) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size = min_size
	btn.add_theme_font_override("font", _font)
	btn.add_theme_font_size_override("font_size", font_size)
	return btn

## A card-style button carrying icon children (v13): the button
## itself is the hit area; everything visual rides on top with
## mouse input ignored.
func _card_button(min_size: Vector2) -> Button:
	var b := Button.new()
	b.custom_minimum_size = min_size
	b.add_theme_font_override("font", _font)
	return b

func _card_style(b: Button, highlighted: bool) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.10, 0.11, 0.16, 0.95) if not highlighted else Color(0.16, 0.13, 0.05, 0.97)
	sb.set_corner_radius_all(9)
	sb.set_border_width_all(2 if highlighted else 1)
	sb.border_color = Color(1.0, 0.82, 0.3, 0.95) if highlighted else Color(1, 1, 1, 0.22)
	b.add_theme_stylebox_override("normal", sb)
	var sb2 := sb.duplicate() as StyleBoxFlat
	sb2.bg_color = sb.bg_color.lightened(0.12)
	b.add_theme_stylebox_override("hover", sb2)
	b.add_theme_stylebox_override("pressed", sb2)

# ------------------------------------------------------------------- map

## The skill-hunting map (proposal ch.07): shown at run start and
## between stages. Since v13 each node is a boss portrait + the
## stealable skill icons with rank badges + the rank I condition
## icons; the boss name and place ride along as short labels only.
## Options are rebuilt per stage by show_map().
func _build_map() -> void:
	var pair := _panel_shell(12)
	var cc := pair[0] as CenterContainer
	var vb := pair[1] as VBoxContainer
	_map_title = _label("技の狩猟マップ", 30, Color(1.0, 0.85, 0.4))
	_map_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_map_title)
	_map_intro = _label("", 15, Color(0.85, 0.88, 0.95))
	vb.add_child(_map_intro)
	_map_options = VBoxContainer.new()
	_map_options.add_theme_constant_override("separation", 10)
	vb.add_child(_map_options)
	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 10)
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_child(btn_row)
	_map_build_btn = _panel_button("ビルド", Vector2(220, 46), 17)
	_map_build_btn.pressed.connect(func() -> void: emit_signal("build_pressed"))
	btn_row.add_child(_map_build_btn)
	var codex_btn := _panel_button("図鑑", Vector2(220, 46), 17)
	codex_btn.pressed.connect(func() -> void: emit_signal("codex_pressed"))
	btn_row.add_child(codex_btn)
	_map_footer_box = VBoxContainer.new()
	_map_footer_box.add_theme_constant_override("separation", 4)
	vb.add_child(_map_footer_box)
	# Icon credits (CC BY 3.0): a small line in the map corner.
	var credit := _label("Icons: game-icons.net (CC BY 3.0) — Lorc / Delapouite / Skoll / sbed / DarkZaitzev", 11, Color(0.45, 0.49, 0.60))
	credit.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(credit)
	_map_panel = cc
	_map_panel.visible = false

## options: [{id, place, boss, base_id, skills: [{skill_id, rank}],
## conds: [component dicts]}]; footer: {equip_ids, owned, codex}.
func show_map(stage_title: String, intro: String, options: Array, footer: Dictionary) -> void:
	_map_title.text = stage_title
	_map_intro.text = intro
	for c in _map_options.get_children():
		c.queue_free()
	for c in _map_footer_box.get_children():
		c.queue_free()
	_map_option_count = options.size()
	for opt in options:
		var o: Dictionary = opt
		var btn := _card_button(Vector2(620, 132))
		_card_style(btn, false)
		var hb := HBoxContainer.new()
		hb.set_anchors_preset(Control.PRESET_FULL_RECT)
		hb.add_theme_constant_override("separation", 12)
		btn.add_child(hb)
		hb.add_child(_icon_rect(IconKit.boss_icon(String(o["base_id"])), 88))
		var vb2 := VBoxContainer.new()
		vb2.add_theme_constant_override("separation", 4)
		hb.add_child(vb2)
		var nm := _label(String(o["boss"]), 19, Color(1.0, 0.92, 0.78))
		vb2.add_child(nm)
		var pl := _label("%s　%s" % [String(o["place"]), String(o.get("recipe", ""))], 13, Color(0.62, 0.68, 0.8))
		vb2.add_child(pl)
		var srow := HBoxContainer.new()
		srow.add_theme_constant_override("separation", 8)
		vb2.add_child(srow)
		for s in o["skills"]:
			var sd: Dictionary = s
			var cell := HBoxContainer.new()
			cell.add_theme_constant_override("separation", 2)
			cell.add_child(_icon_rect(IconKit.skill_icon(String(sd["skill_id"])), 40))
			cell.add_child(_rank_badge(int(sd["rank"]), String(EnemyData.skill_info(String(sd["skill_id"]))["element_key"])))
			srow.add_child(cell)
		var crow := HBoxContainer.new()
		crow.add_theme_constant_override("separation", 5)
		vb2.add_child(crow)
		for comp in o["conds"]:
			crow.add_child(_comp_view(comp, 22))
		crow.add_child(_label(String(o.get("codex_state", "")), 12, Color(0.95, 0.82, 0.45)))
		_ignore_mouse(hb)
		var id := String(o["id"])
		btn.pressed.connect(func() -> void: emit_signal("map_chosen", id))
		_map_options.add_child(btn)
	# Footer: the current build as icons + two counted chips.
	var frow := HBoxContainer.new()
	frow.add_theme_constant_override("separation", 6)
	_map_footer_box.add_child(frow)
	var eq: Array = footer.get("equip_ids", [])
	for i in 4:
		var sid := String(eq[i]) if i < eq.size() else ""
		frow.add_child(_icon_rect(IconKit.skill_icon(sid) if sid != "" else IconKit.cond_icon("empty"), 26))
	frow.add_child(_label("所持 %d" % int(footer.get("owned", 0)), 14, Color(0.8, 0.85, 0.95)))
	var crow2 := HBoxContainer.new()
	crow2.add_theme_constant_override("separation", 6)
	_map_footer_box.add_child(crow2)
	crow2.add_child(_icon_rect(IconKit.cond_icon("core"), 22))
	crow2.add_child(_label("図鑑 %d種" % int(footer.get("codex", 0)), 14, Color(0.8, 0.85, 0.95)))
	_intro_panel.visible = false
	_result_panel.visible = false
	if _build_panel:
		_build_panel.visible = false
	if _codex_panel:
		_codex_panel.visible = false
	_map_panel.visible = true

func hide_map() -> void:
	_map_panel.visible = false

## How many branch options the map currently offers (verification).
func map_option_count() -> int:
	return _map_option_count

# -------------------------------------------------------------- disclosure

## Per-battle disclosure (proposal ch.05): the boss portrait and
## name up top, one CARD per stealable variation -- big skill
## icon, rank badge, condition icons with their pips. A card is
## also the declaration button. The full sentences (what the
## conditions mean, the controls) sit behind the 詳細 toggle.
func _build_intro() -> void:
	var pair := _panel_shell(12)
	var cc := pair[0] as CenterContainer
	var vb := pair[1] as VBoxContainer
	_disc_title = _label("", 24, Color(1.0, 0.85, 0.4))
	_disc_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_disc_title)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	head.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_child(head)
	_disc_boss_icon = _icon_rect(null, 72)
	head.add_child(_disc_boss_icon)
	var nvb := VBoxContainer.new()
	head.add_child(nvb)
	_disc_boss_name = _label("", 22, Color(1.0, 0.92, 0.78))
	nvb.add_child(_disc_boss_name)
	_declare_row = GridContainer.new()
	_declare_row.columns = 2
	_declare_row.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_declare_row.add_theme_constant_override("h_separation", 8)
	_declare_row.add_theme_constant_override("v_separation", 8)
	vb.add_child(_declare_row)
	_disc_detail_btn = _panel_button("詳細", Vector2(140, 38), 15)
	_disc_detail_btn.pressed.connect(func() -> void:
		_disc_body.visible = not _disc_body.visible
		_disc_scroll.visible = _disc_body.visible)
	vb.add_child(_disc_detail_btn)
	_disc_body = _label("", 14)
	_disc_body.visible = false
	# The full text scrolls inside a capped area so opening 詳細
	# never pushes 戦闘開始 off a short screen (v13 fix).
	_disc_scroll = ScrollContainer.new()
	_disc_scroll.custom_minimum_size = Vector2(0, 180)
	_disc_scroll.visible = false
	_disc_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_disc_scroll.add_child(_disc_body)
	vb.add_child(_disc_scroll)
	var build_btn := _panel_button("装備を付け替える", Vector2(260, 44), 16)
	build_btn.pressed.connect(func() -> void: emit_signal("build_pressed"))
	vb.add_child(build_btn)
	var btn := _panel_button("戦闘開始")
	btn.pressed.connect(func() -> void: emit_signal("start_pressed"))
	vb.add_child(btn)
	_intro_panel = cc
	_intro_panel.visible = false

func show_disclosure(title: String, base_id: String, boss_name: String, detail: String) -> void:
	_map_panel.visible = false
	if _build_panel:
		_build_panel.visible = false
	_disc_title.text = title
	_disc_boss_icon.texture = IconKit.boss_icon(base_id)
	_disc_boss_name.text = boss_name
	_disc_body.text = detail
	_disc_body.visible = false
	_disc_scroll.visible = false
	_intro_panel.visible = true

## Whether the disclosure's detail text is open (verification).
func detail_open() -> bool:
	return _disc_body.visible

## Declaration cards (proposal ch.05): one per variation of the
## upcoming boss. Pressing emits declare_chosen; main owns the
## state and calls set_declared back to refresh the marks.
func setup_declarations(variations: Array) -> void:
	for c in _declare_row.get_children():
		c.queue_free()
	_declare_cards.clear()
	for v in variations:
		var rank := int(v["rank"])
		var sid := String(v["skill_id"])
		var b := _card_button(Vector2(300, 94))
		_card_style(b, false)
		var hb := HBoxContainer.new()
		hb.set_anchors_preset(Control.PRESET_FULL_RECT)
		hb.add_theme_constant_override("separation", 8)
		b.add_child(hb)
		hb.add_child(_icon_rect(IconKit.skill_icon(sid), 62))
		var vb2 := VBoxContainer.new()
		vb2.add_theme_constant_override("separation", 3)
		hb.add_child(vb2)
		var top := HBoxContainer.new()
		top.add_theme_constant_override("separation", 5)
		vb2.add_child(top)
		top.add_child(_rank_badge(rank, String(EnemyData.skill_info(sid)["element_key"])))
		top.add_child(_label(String(v["skill_name"]), 15, Color(0.96, 0.94, 0.9)))
		var flag := _icon_rect(IconKit.cond_icon("flag"), 20)
		flag.visible = false
		top.add_child(flag)
		var crow := HBoxContainer.new()
		crow.add_theme_constant_override("separation", 5)
		vb2.add_child(crow)
		for comp in IconKit.components_of(v, 0):
			crow.add_child(_comp_view(comp, 24))
		_ignore_mouse(hb)
		b.pressed.connect(func() -> void: emit_signal("declare_chosen", rank))
		_declare_row.add_child(b)
		_declare_cards[rank] = {"btn": b, "flag": flag}
	set_declared(0)

func set_declared(rank: int) -> void:
	for r in _declare_cards:
		var card: Dictionary = _declare_cards[r]
		var on := int(r) == rank
		_card_style(card["btn"], on)
		(card["flag"] as TextureRect).visible = on

# ------------------------------------------------------------------ result

## The result panel (v13): a headline icon, then one icon row per
## variation / battle -- outcome icon (stolen gold / dark lost
## core / gold check when merely outranked) plus the unmet
## components as icon + pips. The explanatory sentences live
## behind the 詳細 toggle.
func _build_result() -> void:
	var pair := _panel_shell(10)
	var cc := pair[0] as CenterContainer
	var vb := pair[1] as VBoxContainer
	_result_panel = cc
	var t := _label("結果", 28, Color.WHITE)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(t)
	var hrow := HBoxContainer.new()
	hrow.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_child(hrow)
	_result_head = _icon_rect(null, 84)
	hrow.add_child(_result_head)
	_result_rows = VBoxContainer.new()
	_result_rows.add_theme_constant_override("separation", 6)
	vb.add_child(_result_rows)
	_result_counts = _label("", 15, Color(0.85, 0.88, 0.95))
	_result_counts.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_result_counts)
	_result_detail_btn = _panel_button("詳細", Vector2(140, 38), 15)
	_result_detail_btn.pressed.connect(func() -> void:
		_result_detail.visible = not _result_detail.visible
		_result_scroll.visible = _result_detail.visible)
	vb.add_child(_result_detail_btn)
	_result_detail = _label("", 14)
	_result_detail.visible = false
	_result_scroll = ScrollContainer.new()
	_result_scroll.custom_minimum_size = Vector2(0, 200)
	_result_scroll.visible = false
	_result_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_result_scroll.add_child(_result_detail)
	vb.add_child(_result_scroll)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_child(row)
	_next_btn = _panel_button("次の戦いへ", Vector2(180, 48), 18)
	_next_btn.pressed.connect(func() -> void: emit_signal("next_pressed"))
	row.add_child(_next_btn)
	_retry_btn = _panel_button("ステージ頭から再挑戦", Vector2(220, 48), 18)
	_retry_btn.pressed.connect(func() -> void: emit_signal("retry_pressed"))
	row.add_child(_retry_btn)
	var restart := _panel_button("リスタート", Vector2(180, 48), 18)
	restart.pressed.connect(func() -> void: emit_signal("restart_pressed"))
	row.add_child(restart)
	_close_btn = _panel_button("閉じて技を試す", Vector2(200, 48), 18)
	_close_btn.pressed.connect(_on_close_pressed)
	row.add_child(_close_btn)

func _on_close_pressed() -> void:
	_result_panel.visible = false
	emit_signal("close_pressed")

## data: {kind, headline_skill, headline_boss, rows: [{skill_id,
## boss_id, outcome, met, unmet: [comp]}], counts: {stolen,
## missed, codex} (summary only), detail}
func show_result(data: Dictionary, can_close: bool, can_next := false, next_text := "次の戦いへ", can_retry := false) -> void:
	if _build_panel:
		_build_panel.visible = false
	for c in _result_rows.get_children():
		c.queue_free()
	_result_row_count = 0
	_result_unmet_count = 0
	var kind := String(data.get("kind", ""))
	if String(data.get("headline_skill", "")) != "":
		_result_head.texture = IconKit.skill_icon(String(data["headline_skill"]))
	elif String(data.get("headline_boss", "")) != "":
		_result_head.texture = IconKit.boss_icon(String(data["headline_boss"]))
	elif kind == "dead":
		_result_head.texture = IconKit.cond_icon("hero")
	else:
		_result_head.texture = IconKit.cond_icon("steal")
	_result_head.visible = true
	for r in data.get("rows", []):
		var rd: Dictionary = r
		_result_row_count += 1
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		if String(rd.get("boss_id", "")) != "":
			row.add_child(_icon_rect(IconKit.boss_icon(String(rd["boss_id"])), 40))
		if String(rd.get("skill_id", "")) != "":
			row.add_child(_icon_rect(IconKit.skill_icon(String(rd["skill_id"])), 40))
		var outcome := String(rd.get("outcome", ""))
		if outcome == "stolen":
			row.add_child(_icon_rect(IconKit.cond_icon("steal"), 30))
		elif outcome == "missed":
			row.add_child(_icon_rect(IconKit.cond_icon("core_dark"), 30))
		elif bool(rd.get("met", false)):
			row.add_child(_icon_rect(IconKit.cond_icon("met"), 26))
		for comp in rd.get("unmet", []):
			_result_unmet_count += 1
			row.add_child(_comp_view(comp, 24))
		_result_rows.add_child(row)
	if data.has("counts"):
		var cn: Dictionary = data["counts"]
		_result_counts.text = "奪取 %d ・ 喪失 %d ・ 図鑑 %d種" % [int(cn.get("stolen", 0)), int(cn.get("missed", 0)), int(cn.get("codex", 0))]
	else:
		_result_counts.text = ""
	_result_detail.text = String(data.get("detail", ""))
	_result_detail.visible = false
	_result_scroll.visible = false
	_close_btn.visible = can_close
	_next_btn.visible = can_next
	_next_btn.text = next_text
	_retry_btn.visible = can_retry
	_result_panel.visible = true

## Icon rows / unmet components currently on the result panel
## (verification), and the detail toggle state.
func result_row_count() -> int:
	return _result_row_count

func result_unmet_count() -> int:
	return _result_unmet_count

func result_detail_open() -> bool:
	return _result_detail.visible

func hide_result() -> void:
	_result_panel.visible = false

func hide_intro() -> void:
	_intro_panel.visible = false
	_map_panel.visible = false

# ---------------------------------------------------------------- build (v12)

## The build screen (proposal ch.08): owned skills are never lost;
## only the four equipped ones can fire. Re-equipping happens here
## -- on the map or at the disclosure -- never mid-fight. Since
## v13 the screen is an icon grid: big skill icons, rank badges,
## a fresh marker dot, and synergies drawn as a glowing link
## between the two icons that form them.
func _build_build() -> void:
	var pair := _panel_shell(10)
	var cc := pair[0] as CenterContainer
	var vb := pair[1] as VBoxContainer
	var t := _label("ビルド", 26, Color(1.0, 0.85, 0.4))
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(t)
	var note_btn := _panel_button("詳細", Vector2(140, 36), 14)
	note_btn.pressed.connect(func() -> void: _build_note.visible = not _build_note.visible)
	vb.add_child(note_btn)
	_build_note = _label("奪った技は全て「所持」に残り、失われることはない。戦闘で使えるのは「装備」した4つまで。\n付け替えはマップと戦闘前だけ（戦闘中はできない）。キー操作：1〜8＝所持、Q/E/R/F＝枠、Esc＝閉じる", 13, Color(0.85, 0.88, 0.95))
	_build_note.visible = false
	vb.add_child(_build_note)
	vb.add_child(_label("装備", 15, Color(0.75, 0.85, 1.0)))
	_build_slots = HBoxContainer.new()
	_build_slots.add_theme_constant_override("separation", 8)
	vb.add_child(_build_slots)
	vb.add_child(_label("所持", 15, Color(0.75, 0.85, 1.0)))
	_build_owned = GridContainer.new()
	_build_owned.columns = 2
	_build_owned.add_theme_constant_override("h_separation", 8)
	_build_owned.add_theme_constant_override("v_separation", 8)
	vb.add_child(_build_owned)
	_build_synergy_box = VBoxContainer.new()
	_build_synergy_box.add_theme_constant_override("separation", 4)
	vb.add_child(_build_synergy_box)
	var close := _panel_button("閉じる", Vector2(200, 48), 18)
	close.pressed.connect(func() -> void: emit_signal("build_closed"))
	vb.add_child(close)
	_build_panel = cc
	_build_panel.visible = false

## data (composed by main): {slots: [{key,id,candidate_armed}],
## owned: [{id,slot,fresh,candidate}],
## synergies: [{a_skill,b_element,active}]}
func show_build(data: Dictionary) -> void:
	for c in _build_slots.get_children():
		c.queue_free()
	for c in _build_owned.get_children():
		c.queue_free()
	for c in _build_synergy_box.get_children():
		c.queue_free()
	_synergy_active_any = false
	var keys := ["Q", "E", "R", "F"]
	var slots: Array = data["slots"]
	for i in slots.size():
		var s: Dictionary = slots[i]
		var sid := String(s["id"])
		var b := _card_button(Vector2(132, 108))
		_card_style(b, bool(s["candidate_armed"]) and sid != "")
		var vb2 := VBoxContainer.new()
		vb2.set_anchors_preset(Control.PRESET_FULL_RECT)
		b.add_child(vb2)
		var kl := _label(keys[i], 12, Color(0.7, 0.78, 0.92))
		vb2.add_child(kl)
		if sid == "":
			var ei := _icon_rect(IconKit.cond_icon("empty"), 52)
			ei.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			vb2.add_child(ei)
		else:
			var ii := _icon_rect(IconKit.skill_icon(sid), 56)
			ii.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			vb2.add_child(ii)
			var bl := _rank_badge(int(EnemyData.SKILLS[sid]["rank"]), String(EnemyData.skill_info(sid)["element_key"]))
			bl.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			vb2.add_child(bl)
		_ignore_mouse(vb2)
		var idx := i
		b.pressed.connect(func() -> void: emit_signal("build_slot_pressed", idx))
		_build_slots.add_child(b)
	var owned: Array = data["owned"]
	if owned.is_empty():
		_build_owned.add_child(_icon_rect(IconKit.cond_icon("core_dark"), 44))
	for o in owned:
		var od: Dictionary = o
		var sid2 := String(od["id"])
		var b := _card_button(Vector2(300, 92))
		_card_style(b, bool(od["candidate"]))
		var hb := HBoxContainer.new()
		hb.set_anchors_preset(Control.PRESET_FULL_RECT)
		hb.add_theme_constant_override("separation", 8)
		b.add_child(hb)
		hb.add_child(_icon_rect(IconKit.skill_icon(sid2), 58))
		var vb3 := VBoxContainer.new()
		hb.add_child(vb3)
		var top := HBoxContainer.new()
		top.add_theme_constant_override("separation", 5)
		vb3.add_child(top)
		top.add_child(_label(String(EnemyData.SKILLS[sid2]["name"]), 15, Color(0.96, 0.94, 0.9)))
		if bool(od["fresh"]):
			top.add_child(_icon_rect(IconKit.cond_icon("fresh"), 20))
		var bot := HBoxContainer.new()
		bot.add_theme_constant_override("separation", 5)
		vb3.add_child(bot)
		bot.add_child(_rank_badge(int(EnemyData.SKILLS[sid2]["rank"]), String(EnemyData.skill_info(sid2)["element_key"])))
		bot.add_child(_icon_rect(IconKit.element_icon(String(EnemyData.skill_info(sid2)["element_key"])), 22))
		if int(od["slot"]) >= 0:
			var eq := _label(keys[int(od["slot"])], 13, Color(1.0, 0.85, 0.4))
			bot.add_child(eq)
		_ignore_mouse(hb)
		b.pressed.connect(func() -> void: emit_signal("build_owned_pressed", sid2))
		_build_owned.add_child(b)
	for s in data.get("synergies", []):
		var sd: Dictionary = s
		var sv := SynergyView.new()
		sv.setup(IconKit.skill_icon(String(sd["a_skill"])),
			IconKit.element_icon(String(sd["b_element"])), bool(sd["active"]))
		if bool(sd["active"]):
			_synergy_active_any = true
		_build_synergy_box.add_child(sv)
	_map_panel.visible = false
	_intro_panel.visible = false
	_result_panel.visible = false
	if _codex_panel:
		_codex_panel.visible = false
	_build_panel.visible = true

func hide_build() -> void:
	_build_panel.visible = false

func is_build_visible() -> bool:
	return _build_panel.visible

## Whether any synergy link is live on the build screen.
func build_synergy_active() -> bool:
	return _synergy_active_any

## The map's build button advertises unreviewed steals with a
## dot + count (the star glyph is not in the bundled font).
func set_build_button_fresh(count: int) -> void:
	_map_build_btn.text = "ビルド" + (" (%d)" % count if count > 0 else "")

## The combat-HUD equip strip: four icon slots, key letter in
## the corner, empty ring when a slot is free.
func set_equip_display(ids: Array) -> void:
	_equip_ids = ids.duplicate()
	for c in _equip_box.get_children():
		c.queue_free()
	var keys := ["Q", "E", "R", "F"]
	for i in 4:
		var sid := String(ids[i]) if i < ids.size() else ""
		var cell := Control.new()
		cell.custom_minimum_size = Vector2(36, 36)
		cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var tr := _icon_rect(IconKit.skill_icon(sid) if sid != "" else IconKit.cond_icon("empty"), 36)
		cell.add_child(tr)
		var kl := _label(keys[i], 10, Color(0.75, 0.82, 0.95))
		kl.position = Vector2(1, 0)
		cell.add_child(kl)
		_equip_box.add_child(cell)

## Skill ids currently shown in the equip strip (verification).
func equip_icon_ids() -> Array:
	return _equip_ids


# ---------------------------------------------------------------- codex (v20)

## The codex: every huntable enemy as a card -- portrait, factory
## recipe (frame x core x pattern), seen / defeated / stolen pips,
## and each steal variation with its condition record. Undiscovered
## entries stay silhouettes; the hunt itself is the disclosure.
func _build_codex() -> void:
	var pair := _panel_shell(10)
	var cc := pair[0] as CenterContainer
	var vb := pair[1] as VBoxContainer
	var t := _label("図鑑", 28, Color(1.0, 0.85, 0.4))
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(t)
	_codex_summary = _label("", 14, Color(0.82, 0.86, 0.95))
	_codex_summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_codex_summary)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(660, 470)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vb.add_child(scroll)
	_codex_grid = GridContainer.new()
	_codex_grid.columns = 2
	_codex_grid.add_theme_constant_override("h_separation", 10)
	_codex_grid.add_theme_constant_override("v_separation", 10)
	scroll.add_child(_codex_grid)
	var close := _panel_button("閉じる", Vector2(220, 46), 17)
	close.pressed.connect(func() -> void: emit_signal("codex_closed"))
	vb.add_child(close)
	_codex_panel = cc
	_codex_panel.visible = false

## data: {entries: [{base_id,name,place,recipe,seen,defeated,
## stolen_count,best_rank,variations:[{rank,skill_id,desc,stolen}]}],
## seen, defeated, stolen_kinds, total}
func show_codex(data: Dictionary) -> void:
	for c in _codex_grid.get_children():
		c.queue_free()
	var entries: Array = data.get("entries", [])
	_codex_entry_count = entries.size()
	_codex_summary.text = "遭遇 %d/%d　撃破 %d　奪取した技 %d種" % [
		int(data.get("seen", 0)), int(data.get("total", entries.size())),
		int(data.get("defeated", 0)), int(data.get("stolen_kinds", 0))]
	for e in entries:
		var ed: Dictionary = e
		var seen := bool(ed.get("seen", false))
		var card := PanelContainer.new()
		card.custom_minimum_size = Vector2(322, 168)
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.09, 0.10, 0.15, 0.96)
		sb.set_corner_radius_all(9)
		sb.set_content_margin_all(10)
		sb.set_border_width_all(2 if int(ed.get("stolen_count", 0)) > 0 else 1)
		sb.border_color = Color(1.0, 0.82, 0.3, 0.9) if int(ed.get("stolen_count", 0)) > 0 else Color(1, 1, 1, 0.20)
		card.add_theme_stylebox_override("panel", sb)
		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 10)
		card.add_child(hb)
		var icon := _icon_rect(IconKit.boss_icon(String(ed["base_id"])), 72)
		if not seen:
			icon.modulate = Color(0.12, 0.13, 0.18, 0.9)
		hb.add_child(icon)
		var vb2 := VBoxContainer.new()
		vb2.add_theme_constant_override("separation", 3)
		hb.add_child(vb2)
		vb2.add_child(_label(String(ed["name"]) if seen else "？？？", 16, Color(1.0, 0.92, 0.78)))
		vb2.add_child(_label(String(ed.get("recipe", "")) if seen else "未遭遇", 12, Color(0.62, 0.68, 0.8)))
		var state := "遭遇:未　撃破:未　奪取:未"
		if seen:
			state = "遭遇:済　撃破:%s　奪取:%s" % [
				"済" if int(ed.get("defeated", 0)) > 0 else "未",
				"済" if int(ed.get("stolen_count", 0)) > 0 else "未"]
		vb2.add_child(_label(state, 12, Color(0.95, 0.82, 0.45)))
		if seen:
			for v in ed.get("variations", []):
				var vd: Dictionary = v
				var row := HBoxContainer.new()
				row.add_theme_constant_override("separation", 4)
				var si := _icon_rect(IconKit.skill_icon(String(vd["skill_id"])), 26)
				if not bool(vd.get("stolen", false)):
					si.modulate = Color(0.45, 0.47, 0.55, 0.8)
				row.add_child(si)
				row.add_child(_rank_badge(int(vd["rank"]), String(EnemyData.skill_info(String(vd["skill_id"]))["element_key"])))
				var dl := _label(String(vd["desc"]), 11, Color(0.82, 0.86, 0.95))
				dl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				dl.custom_minimum_size = Vector2(150, 0)
				row.add_child(dl)
				vb2.add_child(row)
		_codex_grid.add_child(card)
	_map_panel.visible = false
	_intro_panel.visible = false
	_result_panel.visible = false
	if _build_panel:
		_build_panel.visible = false
	_codex_panel.visible = true

func hide_codex() -> void:
	_codex_panel.visible = false

func is_codex_visible() -> bool:
	return _codex_panel.visible

func codex_entry_count() -> int:
	return _codex_entry_count

# ---------------------------------------------------------------- touch

func _build_touch() -> void:
	_touch_root = Control.new()
	_touch_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_touch_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_touch_root)

	_joy_view = JoyView.new()
	_joy_view.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_joy_view.offset_left = 26
	_joy_view.offset_top = -236
	_joy_view.offset_right = 236
	_joy_view.offset_bottom = -26
	_joy_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_touch_root.add_child(_joy_view)

	_make_touch_button("攻撃", Vector2(-96, -116), _on_touch_attack)
	_make_touch_button("回避", Vector2(-196, -96), _on_touch_dodge)
	_make_touch_button("跳躍", Vector2(-296, -96), _on_touch_jump)
	_make_touch_button("技1", Vector2(-106, -216), _on_touch_skill)
	_make_touch_button("技2", Vector2(-216, -216), func() -> void: _on_touch_skill_slot(1))
	_make_touch_button("技3", Vector2(-316, -116), func() -> void: _on_touch_skill_slot(2))
	_make_touch_button("技4", Vector2(-106, -316), func() -> void: _on_touch_skill_slot(3))

	var show := DisplayServer.is_touchscreen_available() or OS.has_feature("android") or OS.has_feature("ios")
	_touch_root.visible = show

func _on_touch_attack() -> void:
	if player_ref:
		player_ref.try_attack()

func _on_touch_dodge() -> void:
	if player_ref:
		player_ref.try_dodge()

func _on_touch_jump() -> void:
	if player_ref:
		player_ref.touch_jump()

func _on_touch_skill() -> void:
	if player_ref:
		player_ref.try_skill_slot(0)

func _on_touch_skill_slot(idx: int) -> void:
	if player_ref:
		player_ref.try_skill_slot(idx)

func _make_touch_button(text: String, offset: Vector2, on_press: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(84, 84)
	b.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	b.offset_left = offset.x - 84
	b.offset_top = offset.y - 84
	b.offset_right = offset.x
	b.offset_bottom = offset.y
	b.add_theme_font_override("font", _font)
	b.add_theme_font_size_override("font_size", 17)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1, 1, 1, 0.24)
	sb.set_corner_radius_all(42)
	b.add_theme_stylebox_override("normal", sb)
	var sb2 := StyleBoxFlat.new()
	sb2.bg_color = Color(1, 1, 1, 0.42)
	sb2.set_corner_radius_all(42)
	b.add_theme_stylebox_override("pressed", sb2)
	b.button_down.connect(on_press)
	_touch_root.add_child(b)

func _input(event: InputEvent) -> void:
	if not _touch_root.visible:
		return
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		var joy_rect := Rect2(_joy_view.global_position, _joy_view.size)
		if t.pressed and _joy_touch == -1 and joy_rect.has_point(t.position):
			_joy_touch = t.index
			_update_joy(t.position)
		elif not t.pressed and t.index == _joy_touch:
			_joy_touch = -1
			_joy_view.knob = Vector2.ZERO
			_joy_view.active = false
			_joy_view.queue_redraw()
			if player_ref:
				player_ref.touch_move = Vector2.ZERO
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		if d.index == _joy_touch:
			_update_joy(d.position)

func _update_joy(global_pos: Vector2) -> void:
	var c := _joy_view.global_position + _joy_view.size * 0.5
	var v := (global_pos - c) / (_joy_view.size.x * 0.5)
	if v.length() > 1.0:
		v = v.normalized()
	_joy_view.knob = v
	_joy_view.active = true
	_joy_view.queue_redraw()
	if player_ref:
		player_ref.touch_move = v

# ---------------------------------------------------------------- API

func set_player_hp(cur: float, maximum: float) -> void:
	_player_bar.max_value = maximum
	_player_bar.value = cur

func set_boss_hp(cur: float, maximum: float) -> void:
	_boss_bar.max_value = maximum
	_boss_bar.value = cur
	_boss_ghost.max_value = maximum
	_boss_cur = cur
	_boss_max = maximum
	if cur >= _ghost_value:
		# A new boss (or a heal): the ghost snaps to the truth.
		_ghost_value = cur
		_boss_ghost.value = cur
		_ghost_delay = 0.0
	elif _ghost_delay <= 0.0 and _boss_ghost.value <= cur + 0.01:
		# Fresh damage on a settled bar: hold the ghost, then drain.
		_ghost_delay = 0.55

## The ghost bar's current value (verification reads the lag).
func boss_ghost_value() -> float:
	return _ghost_value

## v11 part gauges: entries are {screen, frac, label, warn} in
## viewport coordinates, fed every frame by main's projection of
## the boss's part cores. Unused pool slots hide. Since v13 the
## strip shows the SHORT part name (右腕, not 右腕のコア).
func set_part_gauges(entries: Array) -> void:
	for i in _part_gauges.size():
		var g: Dictionary = _part_gauges[i]
		var root := g["root"] as Control
		if i >= entries.size():
			root.visible = false
			continue
		var e: Dictionary = entries[i]
		var frac := clampf(float(e["frac"]), 0.0, 1.0)
		g["frac"] = frac
		root.visible = true
		root.position = (e["screen"] as Vector2) - Vector2(52, 52)
		(g["label"] as Label).text = String(e["label"]).replace("のコア", "")
		var fill := g["fill"] as ColorRect
		fill.size.x = 102.0 * frac
		if bool(e.get("warn", false)):
			# Under 35%: red, and the whole gauge throbs.
			fill.color = Color(1.0, 0.3, 0.2)
			var s := 1.0 + 0.07 * sin(Time.get_ticks_msec() * 0.012)
			root.scale = Vector2(s, s)
		else:
			fill.color = Color(0.45, 0.9, 0.5) if frac > 0.55 else Color(1.0, 0.75, 0.3)
			root.scale = Vector2.ONE

func part_gauge_visible_count() -> int:
	var n := 0
	for g in _part_gauges:
		if (g["root"] as Control).visible:
			n += 1
	return n

## The JUST judgement gets its own oversized cyan display (v11),
## with a scale pop -- it must never be mistaken for a story banner.
func just_banner(text: String) -> void:
	_just_text = text
	_just_label.text = text
	_just_alpha = 1.0
	_just_label.pivot_offset = Vector2(600, 32)
	_just_label.scale = Vector2(1.45, 1.45)
	var tw := create_tween()
	tw.tween_property(_just_label, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func just_banner_text() -> String:
	return _just_text

func just_alpha() -> float:
	return _just_alpha

func flash_hurt() -> void:
	_flash_hurt_rect.color.a = 0.26

func flash_just() -> void:
	_flash_just_rect.color.a = 0.16

## Point the hurt arc: angle in screen space (0 = right, positive
## clockwise, so -PI/2 = straight ahead / up-screen).
func show_hurt_direction(angle: float) -> void:
	_hurt_arc.angle = angle
	_hurt_arc.strength = 1.0
	_hurt_arc.queue_redraw()

func hurt_arc_strength() -> float:
	return _hurt_arc.strength

func hurt_arc_angle() -> float:
	return _hurt_arc.angle

## Boss bar + condition panel only belong to a battle; the branch
## map and the run summary hide them so no stale boss leaks through.
func set_combat_hud_visible(v: bool) -> void:
	_boss_name_label.visible = v
	_boss_wrap.visible = v
	_condition_panel.visible = v
	_equip_box.visible = v
	if not v:
		set_part_gauges([])

## v18: on the road the boss is a sealed presence, not a health
## bar -- the bar appears when the gate is crossed.
func set_boss_bar_visible(v: bool) -> void:
	_boss_name_label.visible = v
	_boss_wrap.visible = v

func set_boss_name(text: String, color: Color) -> void:
	_boss_name_label.text = text
	_boss_name_label.add_theme_color_override("font_color", color)

func set_boss_fill(color: Color) -> void:
	if _boss_fill:
		_boss_fill.bg_color = color

## Punchy feedback when the steal counter advances: the condition
## panel pops and flashes so progress is felt, not just read.
func pop_condition() -> void:
	_condition_panel.pivot_offset = _condition_panel.size * 0.5
	_condition_panel.scale = Vector2(1.16, 1.16)
	_condition_panel.modulate = Color(1.7, 1.45, 0.8)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(_condition_panel, "scale", Vector2.ONE, 0.26).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(_condition_panel, "modulate", Color.WHITE, 0.3)

func banner(text: String, color := Color(1.0, 0.85, 0.3)) -> void:
	_banner.text = text
	_banner.add_theme_color_override("font_color", color)
	_banner_alpha = 1.0

func _process(delta: float) -> void:
	if _banner_alpha > 0.0:
		_banner_alpha = maxf(0.0, _banner_alpha - delta * 0.55)
		_banner.modulate.a = _banner_alpha
	# Ghost bar (v11): hold for a beat after damage, then drain
	# toward the real value so the lost chunk stays readable.
	if _ghost_value > _boss_cur:
		if _ghost_delay > 0.0:
			_ghost_delay -= delta
		else:
			_ghost_value = maxf(_boss_cur, _ghost_value - delta * _boss_max * 0.38)
			_boss_ghost.value = _ghost_value
	if _just_alpha > 0.0:
		_just_alpha = maxf(0.0, _just_alpha - delta * 1.15)
		_just_label.modulate.a = _just_alpha
	if _flash_hurt_rect.color.a > 0.0:
		_flash_hurt_rect.color.a = maxf(0.0, _flash_hurt_rect.color.a - delta * 0.55)
	if _flash_just_rect.color.a > 0.0:
		_flash_just_rect.color.a = maxf(0.0, _flash_just_rect.color.a - delta * 0.5)
	if _hurt_arc.strength > 0.0:
		_hurt_arc.strength = maxf(0.0, _hurt_arc.strength - delta * 1.3)
		_hurt_arc.queue_redraw()


# ---------------------------------------------------------------- v22 title / pause / settings
func _build_title_pause() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var pair := _panel_shell(16)
	_title_panel = pair[0]
	var vb := pair[1] as VBoxContainer
	var t := _label("STEALBOUND", 64, Color(0.85, 0.92, 1.0))
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(t)
	var sub := _label("条件をやり切って、ボスの技を奪え。\n奪えなければ、その技はこの周回では二度と手に入らない。", 19, Color(0.75, 0.8, 0.92))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(sub)
	var start := _panel_button("狩猟を始める", Vector2(300, 60), 24)
	start.pressed.connect(func() -> void: emit_signal("title_start_pressed"))
	vb.add_child(start)
	var pair2 := _panel_shell(14)
	_pause_panel = pair2[0]
	var vb2 := pair2[1] as VBoxContainer
	var pt := _label("ポーズ／設定", 32, Color(0.85, 0.92, 1.0))
	pt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb2.add_child(pt)
	_bgm_slider = _settings_slider(vb2, "BGM・環境音")
	_sfx_slider = _settings_slider(vb2, "効果音")
	_guide_btn = _panel_button("ガイド密度：全て", Vector2(320, 48), 19)
	_guide_btn.pressed.connect(func() -> void:
		_guide_level = (_guide_level + 1) % 3
		_refresh_guide_btn()
		_emit_settings())
	vb2.add_child(_guide_btn)
	var resume := _panel_button("戻る", Vector2(300, 56), 22)
	resume.pressed.connect(func() -> void: emit_signal("pause_resume_pressed"))
	vb2.add_child(resume)
	for sl in [_bgm_slider, _sfx_slider]:
		sl.value_changed.connect(func(_v: float) -> void: _emit_settings())

func _settings_slider(parent: Container, caption: String) -> HSlider:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var l := _label(caption, 18, Color(0.8, 0.85, 0.95))
	l.custom_minimum_size = Vector2(150, 36)
	row.add_child(l)
	var sl := HSlider.new()
	sl.min_value = 0.0
	sl.max_value = 1.0
	sl.step = 0.05
	sl.value = 0.8
	sl.custom_minimum_size = Vector2(240, 36)
	row.add_child(sl)
	parent.add_child(row)
	return sl

func _refresh_guide_btn() -> void:
	_guide_btn.text = "ガイド密度：" + ["最小", "標準", "全て"][_guide_level]

func _emit_settings() -> void:
	emit_signal("settings_changed", _bgm_slider.value, _sfx_slider.value, _guide_level)

func show_title() -> void:
	_map_panel.visible = false
	_title_panel.visible = true

func hide_title() -> void:
	_title_panel.visible = false

func title_visible() -> bool:
	return _title_panel.visible

func show_pause(bgm: float, sfxv: float, guide: int) -> void:
	_bgm_slider.value = bgm
	_sfx_slider.value = sfxv
	_guide_level = guide
	_refresh_guide_btn()
	_pause_panel.visible = true

func hide_pause() -> void:
	_pause_panel.visible = false

func pause_visible() -> bool:
	return _pause_panel.visible
