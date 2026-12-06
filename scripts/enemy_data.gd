class_name EnemyData
extends RefCounted
## Enemy factory data: every enemy is a combination of parts, never
## hand-built one by one (proposal ch.04 "Enemy Factory").
##   frame (素体)     : body plan, movement, base stats
##   core (スキル核)   : element, signature area skill, stealable skill
##   pattern (行動)   : how the parts are used in the fight
##   rank (ランク補正) : multiplies stats and deepens steal conditions
## compose() merges the four into one flat spec the Boss consumes.
## Steal conditions are data too: a list of layers, each layer being
## {source, needed, text}. All layers must be filled to steal.

# ------------------------------------------------------------------ parts

const FRAMES := {
	"colossus": {
		"label": "巨像型",
		"scale": 1.0, "bulk": 1.0, "mob_hp": 150.0,
		"body_color": Color(0.225, 0.215, 0.27),
		"trim_color": Color(0.125, 0.12, 0.155),
		"hp": 300.0, "speed": 2.3, "speed_enraged": 3.0,
		"melee_range": 3.1, "melee_damage": 10.0,
		"melee_windup": 0.5, "melee_windup_chain": 0.45, "melee_cooldown": 1.1,
	},
	"knight": {
		"label": "騎士型",
		"scale": 0.8, "bulk": 0.6, "mob_hp": 95.0,
		"body_color": Color(0.20, 0.225, 0.29),
		"trim_color": Color(0.105, 0.11, 0.145),
		"hp": 230.0, "speed": 3.3, "speed_enraged": 3.9,
		"melee_range": 2.6, "melee_damage": 8.0,
		"melee_windup": 0.45, "melee_windup_chain": 0.45, "melee_cooldown": 0.8,
	},
	"imp": {
		"label": "小鬼",
		"scale": 0.5, "bulk": 0.45, "mob_hp": 36.0,
		"body_color": Color(0.25, 0.235, 0.30),
		"trim_color": Color(0.135, 0.13, 0.165),
		"hp": 36.0, "speed": 3.6, "speed_enraged": 3.6,
		"melee_range": 1.8, "melee_damage": 7.0,
		"melee_windup": 0.5, "melee_windup_chain": 0.45, "melee_cooldown": 0.9,
	},
	"float": {
		"label": "浮遊型",
		"scale": 0.9, "bulk": 0.7, "hover": true, "mob_hp": 80.0,
		"body_color": Color(0.27, 0.21, 0.36),
		"trim_color": Color(0.155, 0.115, 0.225),
		"hp": 250.0, "speed": 2.8, "speed_enraged": 3.4,
		"melee_range": 2.7, "melee_damage": 9.0,
		"melee_windup": 0.45, "melee_windup_chain": 0.45, "melee_cooldown": 0.95,
	},
}

const CORES := {
	"flame": {
		"label": "炎",
		"area_tag": "pillar",
		"area_damage": 25.0, "area_radius": 2.4,
		"telegraph": 1.15, "telegraph_enraged": 0.95, "telegraph_chain": 0.8,
		"core_color": Color(1.0, 0.35, 0.03),
		"light_color": Color(1.0, 0.45, 0.1),
		"eye_color": Color(1.0, 0.25, 0.02),
		"tele_color": Color(1.0, 0.2, 0.05),
		"bar_color": Color(0.95, 0.35, 0.15),
		"charge_damage": 0.0, "charge_speed": 0.0,
	},
	"lightning": {
		"label": "雷",
		"area_tag": "strike",
		"area_damage": 22.0, "area_radius": 2.2,
		"telegraph": 1.0, "telegraph_enraged": 0.85, "telegraph_chain": 0.7,
		"core_color": Color(0.45, 0.9, 1.0),
		"light_color": Color(0.4, 0.8, 1.0),
		"eye_color": Color(0.6, 0.95, 1.0),
		"tele_color": Color(0.35, 0.85, 1.0),
		"bar_color": Color(0.35, 0.75, 1.0),
		"charge_damage": 18.0, "charge_speed": 15.0,
	},
	"gravity": {
		"label": "重力",
		"area_tag": "rubble",
		"area_damage": 24.0, "area_radius": 2.3,
		"telegraph": 1.1, "telegraph_enraged": 0.9, "telegraph_chain": 0.75,
		"core_color": Color(0.78, 0.32, 1.0),
		"light_color": Color(0.72, 0.38, 1.0),
		"eye_color": Color(0.88, 0.55, 1.0),
		"tele_color": Color(0.74, 0.32, 0.98),
		"bar_color": Color(0.65, 0.32, 0.92),
		"charge_damage": 0.0, "charge_speed": 0.0,
	},
	"none": {
		"label": "灰",
		"area_tag": "",
		"area_damage": 0.0, "area_radius": 0.0,
		"telegraph": 1.0, "telegraph_enraged": 1.0, "telegraph_chain": 1.0,
		"core_color": Color(0.45, 0.45, 0.5),
		"light_color": Color(0.6, 0.6, 0.65),
		"eye_color": Color(0.8, 0.8, 0.85),
		"tele_color": Color(0.5, 0.5, 0.55),
		"bar_color": Color(0.55, 0.55, 0.6),
		"charge_damage": 0.0, "charge_speed": 0.0,
	},
}

const PATTERNS := {
	"siege": {
		"label": "攻城",
		"speed_mult": 1.0,
		"melee_chain": 2, "melee_chain_enraged": 3,
		"skill_interval": 3.6, "skill_interval_enraged": 2.6,
		"seq": 2, "seq_enraged": 3,
		"has_charge": false,
	},
	"storm": {
		"label": "嵐",
		"speed_mult": 1.15,
		"melee_chain": 1, "melee_chain_enraged": 2,
		"skill_interval": 3.0, "skill_interval_enraged": 2.4,
		"seq": 1, "seq_enraged": 2,
		"has_charge": true,
	},
	"orbit": {
		"label": "旋回",
		"speed_mult": 1.05,
		"melee_chain": 2, "melee_chain_enraged": 2,
		"skill_interval": 3.2, "skill_interval_enraged": 2.5,
		"seq": 2, "seq_enraged": 3,
		"has_charge": false,
	},
}

## Rank = "complexity added by fixed steps": stats scale up, and the
## steal condition gains layers (defined per enemy, following this).
const RANKS := {
	1: {"hp": 1.0, "speed": 1.0, "dmg": 1.0, "telegraph": 1.0},
	2: {"hp": 1.15, "speed": 1.06, "dmg": 1.08, "telegraph": 0.93},
	3: {"hp": 1.3, "speed": 1.12, "dmg": 1.16, "telegraph": 0.86},
	4: {"hp": 1.5, "speed": 1.18, "dmg": 1.25, "telegraph": 0.8},
}

const RANK_LABELS := ["I", "II", "III", "IV"]

const SKILLS := {
	"flame_dash": {"name": "フレイムダッシュ", "rank": 1},
	"flame_dash_2": {"name": "残り火ダッシュ", "rank": 2},
	"brand_flare": {"name": "刻印フレア", "rank": 3},
	"ignis_form": {"name": "イグニスフォーム", "rank": 4},
	"lightning_dash": {"name": "ライトニングダッシュ", "rank": 2},  # legacy (pre-STEP5 Volt reward)
	"lightning_lance": {"name": "ライトニングランス", "rank": 1},
	"lightning_step": {"name": "落雷ステップ", "rank": 2},
	"storm_judgment": {"name": "嵐の裁き", "rank": 3},
	"gravity_orb": {"name": "グラビティオーブ", "rank": 1},
	"gravity_orb_2": {"name": "反重力オーブ", "rank": 2},
	"anti_gravity_field": {"name": "反重力フィールド", "rank": 2},
	"heaven_drop": {"name": "天落とし", "rank": 3},
	# v20 mass-produced mid-bosses: two stealable variations each.
	"ember_step": {"name": "灰燼ステップ", "rank": 1},
	"ember_brand": {"name": "灰燼の刻印", "rank": 2},
	"spark_hop": {"name": "火花跳び", "rank": 1},
	"thunder_chain": {"name": "連雷", "rank": 2},
	# v22 final boss steals: a ward and a sky, deliberately not dashes.
	"void_ward": {"name": "終核の結界", "rank": 1},
	"stolen_sky": {"name": "奪った空", "rank": 2},
}

## Display metadata for the build screen (proposal ch.08): the
## element and a one-line summary per skill. element_key is the
## synergy element: brand_flare carries "brand"; the detonators
## carry "lightning" (mirrors Player.SKILL_SPECS' element field).
const SKILL_INFO := {
	"flame_dash": {"element": "炎", "element_key": "fire", "desc": "炎をまとって突進する"},
	"flame_dash_2": {"element": "炎", "element_key": "fire", "desc": "軌跡に残り火が残る突進"},
	"brand_flare": {"element": "刻印", "element_key": "brand", "desc": "当たった敵に印を刻む突進"},
	"ignis_form": {"element": "炎", "element_key": "fire", "desc": "12秒間、巨像の姿と技で戦う変身"},
	"lightning_dash": {"element": "雷", "element_key": "lightning", "desc": "高速で敵を貫く雷の突進"},
	"lightning_lance": {"element": "雷", "element_key": "lightning", "desc": "雷槍の高速突進"},
	"lightning_step": {"element": "雷", "element_key": "lightning", "desc": "瞬間移動し、両端に落雷を落とす"},
	"storm_judgment": {"element": "雷", "element_key": "lightning", "desc": "周囲に嵐の裁き（範囲落雷）"},
	"gravity_orb": {"element": "重力", "element_key": "gravity", "desc": "敵を引き寄せて爆発する重力球"},
	"gravity_orb_2": {"element": "重力", "element_key": "gravity", "desc": "より強く引き寄せる反重力の球"},
	"anti_gravity_field": {"element": "重力", "element_key": "gravity", "desc": "敵を減速させる反重力ドーム"},
	"heaven_drop": {"element": "重力", "element_key": "gravity", "desc": "天高く跳び、重力ごと叩き落とす"},
	"ember_step": {"element": "炎", "element_key": "fire", "desc": "敵を貫き、灰の残り火を置く短い突進"},
	"ember_brand": {"element": "刻印", "element_key": "brand", "desc": "盾の灰で印を刻む突進。雷で起爆できる"},
	"spark_hop": {"element": "雷", "element_key": "lightning", "desc": "短距離を跳び、両端に小さな落雷を落とす"},
	"thunder_chain": {"element": "雷", "element_key": "lightning", "desc": "周囲へ連鎖する小さな落雷を呼ぶ"},
	"void_ward": {"element": "重力", "element_key": "gravity", "desc": "4秒の結界。被弾を無効化し、触れた敵を弾く"},
	"stolen_sky": {"element": "重力", "element_key": "gravity", "desc": "空そのものを奪い、周囲を落下させる"},
}

static func skill_info(skill_id: String) -> Dictionary:
	return SKILL_INFO.get(skill_id, {"element": "?", "element_key": "", "desc": ""})

## Intentional synergies (proposal ch.08): combinations planted so
## that two skills complete an effect neither half has alone. A
## synergy is live when the brand skill AND a skill of the partner
## element are both EQUIPPED -- owning them is not enough, which
## is exactly the build choice the four slots are for.
const SYNERGIES := [
	{"brand_skill": "brand_flare", "with_element": "lightning",
		"name": "刻印 × 雷",
		"text": "刻印フレアの印を、雷スキルの命中で起爆できる（追加30ダメージ）",
		"need": "刻印フレアと雷スキルを両方装備で成立"},
	{"elements": ["fire", "gravity"], "name": "炎 × 重力",
		"text": "重力スキルが炎をまとい、威力が40%上がる",
		"need": "炎スキルと重力スキルを両方装備で成立"},
	{"elements": ["lightning", "gravity"], "name": "雷 × 重力",
		"text": "重力スキルの命中でも刻印を起爆できる",
		"need": "雷スキルと重力スキルを両方装備で成立"},
	{"elements": ["fire", "lightning"], "name": "炎 × 雷",
		"text": "炎と雷の突進系スキルの威力が25%上がる",
		"need": "炎スキルと雷スキルを両方装備で成立"},
]

## Every known synergy with its live state for the given equipment.
static func synergy_states(equipped: Array) -> Array:
	var out: Array = []
	for s in SYNERGIES:
		var active := false
		if s.has("elements"):
			active = true
			for el in s["elements"]:
				var has_el := false
				for sid in equipped:
					if String(skill_info(sid)["element_key"]) == String(el):
						has_el = true
						break
				if not has_el:
					active = false
					break
		else:
			active = equipped.has(s["brand_skill"])
			if active:
				var found := false
				for sid in equipped:
					if sid != s["brand_skill"] \
							and String(skill_info(sid)["element_key"]) == String(s["with_element"]):
						found = true
						break
				active = found
		var d: Dictionary = s.duplicate()
		d["active"] = active
		out.append(d)
	return out

static func active_synergies(equipped: Array) -> Array:
	var out: Array = []
	for s in synergy_states(equipped):
		if bool(s["active"]):
			out.append(s)
	return out

## Steal variations per base boss (proposal ch.03 / ch.06): one
## enemy offers 1-4 skills; which one is granted is decided at the
## killing moment -- the HIGHEST rank whose condition is fulfilled
## wins, and only one skill is granted per fight. A variation's
## condition is a bundle of components:
##   layers       event counters (just dodges / counters / reflects)
##   parts        breakable part cores that must all be destroyed
##   air_exposed  air attacks landed while the core is exposed
##   air_float    air attacks landed on the floating boss (topples her)
##   needs_downed the boss must have been knocked down first
##   finish       the killing blow itself must satisfy this context
##                ("air_exposed" / "electrocuted" / "flipped")
##   max_hits     the player may be hit at most this many times
##   all_lower    every lower rank's components must also be filled
const VARIATIONS := {
	"ignis": [
		{"rank": 1, "skill_id": "flame_dash",
			"layers": [{"source": "pillar", "needed": 3, "text": "炎柱の瞬間、範囲内でジャスト回避"}],
			"desc": "炎柱の瞬間、範囲内でジャスト回避 ×3"},
		{"rank": 2, "skill_id": "flame_dash_2", "parts": 2,
			"desc": "両腕のコアを破壊してから倒す"},
		{"rank": 3, "skill_id": "brand_flare", "air_exposed": 5, "finish": "air_exposed",
			"desc": "コア露出中に空中攻撃を5回当て、空中でとどめ"},
		{"rank": 4, "skill_id": "ignis_form", "all_lower": true, "max_hits": 3,
			"desc": "被弾3回以内で、I〜IIIの条件を全て段階達成する"},
	],
	"volt": [
		{"rank": 1, "skill_id": "lightning_lance",
			"layers": [{"source": "charge", "needed": 3, "text": "雷槍の突進を攻撃で迎え撃ち、止めろ"}],
			"desc": "雷槍の突進をカウンターで3回止める"},
		{"rank": 2, "skill_id": "lightning_step", "parts": 1,
			"desc": "雷槍の穂先のコアを破壊してから倒す"},
		{"rank": 3, "skill_id": "storm_judgment", "finish": "electrocuted",
			"desc": "濡れ地面への落雷を誘導して自らを感電させ、その状態でとどめ"},
	],
	"gravia": [
		{"rank": 1, "skill_id": "gravity_orb",
			"layers": [{"source": "rubble", "needed": 3, "text": "投げられた瓦礫を攻撃で弾き返し、命中させろ"}],
			"desc": "投げられた瓦礫を攻撃で弾き返し、命中させろ ×3"},
		{"rank": 2, "skill_id": "anti_gravity_field", "air_float": 5, "needs_downed": true,
			"desc": "浮遊中に空中攻撃を5回当てて落下させ、倒す"},
		{"rank": 3, "skill_id": "heaven_drop", "finish": "flipped",
			"desc": "彼女の重力反転を利用し、天井側からとどめ"},
	],
	# v20 mid-bosses: the same component grammar, different verbs.
	# Cinder Knight asks for pillar + melee reads, then shield work;
	# Storm Imp is a counter-stop lesson at imp speed; Grave
	# (grave colossus cut: same shell and verbs as existing bosses)
	"cinder_knight": [
		{"rank": 1, "skill_id": "ember_step",
			"layers": [{"source": "pillar", "needed": 2, "text": "炎柱の瞬間、範囲内でジャスト回避"},
				{"source": "melee", "needed": 1, "text": "騎士の振りをジャスト回避"}],
			"desc": "炎柱を2回、騎士の振りを1回ジャスト回避"},
		{"rank": 2, "skill_id": "ember_brand", "parts": 1,
			"desc": "盾のコアを破壊してから倒す"},
	],
	"sovereign": [
		{"rank": 1, "skill_id": "void_ward",
			"layers": [{"source": "rubble", "needed": 2, "text": "瓦礫を弾き返して命中させろ"},
				{"source": "melee", "needed": 2, "text": "簒奪者の振りをジャスト回避"}],
			"desc": "瓦礫の弾き返し2回と、振りのジャスト回避2回"},
		{"rank": 2, "skill_id": "stolen_sky", "all_lower": true, "max_hits": 2,
			"desc": "被弾2回以内でIの条件を満たして倒す"},
	],
	"storm_imp": [
		{"rank": 1, "skill_id": "spark_hop",
			"layers": [{"source": "charge", "needed": 2, "text": "雷の突進を攻撃で迎え撃ち、止めろ"}],
			"desc": "雷の突進をカウンターで2回止める"},
		{"rank": 2, "skill_id": "thunder_chain", "parts": 1,
			"desc": "雷槍の穂先のコアを破壊してから倒す"},
	],
}

## Breakable part cores per base boss (proposal ch.04: 装甲・弱点).
## attach: which boss rig pivot carries the part core.
const PARTS := {
	"ignis": [
		{"id": "arm_r", "label": "右腕のコア", "hp": 60.0, "attach": "arm_r"},
		{"id": "arm_l", "label": "左腕のコア", "hp": 60.0, "attach": "arm_l"},
	],
	"volt": [
		{"id": "spear", "label": "雷槍の穂先", "hp": 50.0, "attach": "spear"},
	],
	"gravia": [],
	"cinder_knight": [
		{"id": "arm_l", "label": "盾のコア", "hp": 45.0, "attach": "arm_l"},
	],
	"storm_imp": [
		{"id": "spear", "label": "雷槍の穂先", "hp": 35.0, "attach": "spear"},
	],
}

static func variations_for(base_id: String) -> Array:
	return VARIATIONS.get(base_id, [])

static func parts_for(base_id: String) -> Array:
	return PARTS.get(base_id, [])

## Fresh, mutable runtime state for a spec's variations: layer
## counters, part-break counts and air-hit counts all start at 0.
static func variation_states(spec: Dictionary) -> Array:
	var out: Array = []
	for v in spec.get("variations", []):
		var layers: Array = []
		for l in v.get("layers", []):
			layers.append({"source": l["source"], "needed": int(l["needed"]),
				"text": l["text"], "count": 0})
		var air_kind := ""
		var air_needed := 0
		if v.has("air_exposed"):
			air_kind = "exposed"
			air_needed = int(v["air_exposed"])
		elif v.has("air_float"):
			air_kind = "float"
			air_needed = int(v["air_float"])
		out.append({
			"rank": int(v["rank"]), "skill_id": v["skill_id"],
			"skill_name": SKILLS[v["skill_id"]]["name"],
			"desc": v["desc"], "layers": layers,
			"parts_needed": int(v.get("parts", 0)), "parts_broken": 0,
			"air_kind": air_kind, "air_needed": air_needed, "air_count": 0,
			"needs_downed": bool(v.get("needs_downed", false)),
			"finish": String(v.get("finish", "")),
			"max_hits": int(v.get("max_hits", -1)),
			"all_lower": bool(v.get("all_lower", false)),
		})
	return out

## The three base bosses a run is built from. A run fights each base
## at most once: stage 1 picks one of two, stage 2 offers the third
## base (Gravia) or the elite of the unchosen one, and the final
## stage is the elite of whichever base is still unfought.
const BASE_BOSSES := ["ignis", "volt", "gravia"]
const MID_BOSSES := ["cinder_knight", "storm_imp"]
const CODEX_BOSSES := ["ignis", "volt", "gravia", "cinder_knight", "storm_imp", "sovereign"]
const ELITE_OF := {"ignis": "ignis_iii", "volt": "volt_ii", "gravia": "gravia_ii"}

## Branch options for the skill-hunting map, given the base ids
## already fought this run (in order). v20: each stage offers a
## real hunt choice -- a symbolic boss, a mass-produced mid-boss
## with different steal verbs, or an elite -- and the road not
## taken stays closed for this run. Pure data: main.gd drives it.
static func branch_options(fought: Array, fought_ids: Array = []) -> Array:
	## v22: six battles. Five hunts, then the sovereign. The pool is
	## the five huntable bases plus elites of bases already fought, so
	## a route can skip a base entirely and instead re-hunt an elite
	## for a different variation -- owned skills can exceed the four
	## equip slots before the final, and the build choice is real.
	if fought.size() >= 5:
		return ["sovereign"]
	if fought.is_empty():
		return ["ignis", "volt", "cinder_knight"]
	var out: Array = []
	for base in ["gravia", "storm_imp", "ignis", "volt", "cinder_knight"]:
		if not fought.has(base) and out.size() < 2:
			out.append(base)
	for base in fought:
		var elite := String(ELITE_OF.get(String(base), ""))
		if elite != "" and not fought_ids.has(elite) and not out.has(elite):
			out.append(elite)
		if out.size() >= 3:
			break
	for base in ["ignis", "volt", "gravia", "cinder_knight", "storm_imp"]:
		if out.size() >= 3:
			break
		if not fought.has(base) and not out.has(base):
			out.append(base)
	if out.is_empty():
		out.append("sovereign")
	return out

# ------------------------------------------------------------------ compose

static func rank_label(rank: int) -> String:
	return RANK_LABELS[clampi(rank - 1, 0, 3)]

static func compose(frame_id: String, core_id: String, pattern_id: String, rank: int,
		enemy_id := "", display_name := "", skill_id := "",
		conditions: Array = [], enrage_banner := "", note := "",
		model_id := "", place := "", base_id := "") -> Dictionary:
	var f: Dictionary = FRAMES[frame_id]
	var c: Dictionary = CORES[core_id]
	var p: Dictionary = PATTERNS[pattern_id]
	var r: Dictionary = RANKS[clampi(rank, 1, 4)]
	if display_name == "":
		display_name = "%sの%s" % [c["label"], f["label"]]
	var spec := {
		"id": enemy_id,
		"name": display_name,
		"place": place,
		"base_id": base_id if base_id != "" else enemy_id,
		"hover": bool(f.get("hover", false)),
		"frame_id": frame_id, "core_id": core_id, "pattern_id": pattern_id,
		"rank": rank, "rank_label": rank_label(rank),
		"scale": f["scale"], "bulk": f["bulk"],
		"body_color": f["body_color"], "trim_color": f["trim_color"],
		"max_hp": roundf(float(f["hp"]) * float(r["hp"])),
		"speed": float(f["speed"]) * float(p["speed_mult"]) * float(r["speed"]),
		"speed_enraged": float(f["speed_enraged"]) * float(p["speed_mult"]) * float(r["speed"]),
		"melee_range": f["melee_range"],
		"melee_damage": float(f["melee_damage"]) * float(r["dmg"]),
		"melee_windup": f["melee_windup"], "melee_windup_chain": f["melee_windup_chain"],
		"melee_cooldown": f["melee_cooldown"],
		"melee_chain": p["melee_chain"], "melee_chain_enraged": p["melee_chain_enraged"],
		"area_tag": c["area_tag"],
		"area_damage": float(c["area_damage"]) * float(r["dmg"]),
		"area_radius": c["area_radius"],
		"telegraph": float(c["telegraph"]) * float(r["telegraph"]),
		"telegraph_enraged": float(c["telegraph_enraged"]) * float(r["telegraph"]),
		"telegraph_chain": float(c["telegraph_chain"]) * float(r["telegraph"]),
		"skill_interval": p["skill_interval"], "skill_interval_enraged": p["skill_interval_enraged"],
		"seq": p["seq"], "seq_enraged": p["seq_enraged"],
		"has_charge": p["has_charge"],
		"charge_damage": float(c["charge_damage"]) * float(r["dmg"]),
		"charge_speed": c["charge_speed"],
		"core_color": c["core_color"], "light_color": c["light_color"],
		"eye_color": c["eye_color"], "tele_color": c["tele_color"],
		"bar_color": c["bar_color"],
		"skill_id": skill_id,
		"skill_name": SKILLS[skill_id]["name"] if SKILLS.has(skill_id) else "",
		"skill_rank": SKILLS[skill_id]["rank"] if SKILLS.has(skill_id) else 0,
		"conditions": conditions,
		"enrage_banner": enrage_banner,
		"note": note,
		"model_id": model_id if model_id != "" else frame_model(frame_id, core_id),
		"model_scale": frame_model_scale(frame_id, true),
		"anim_style": anim_style(frame_id, core_id),
	}
	return spec

## v17: every frame has a skeletal shell on the standard enemy
## skeleton (EnemyAnim), so any frame x core x pattern combination
## the factory composes is posed by the shared clip library --
## no combination falls back to primitives. Bosses keep their
## handcrafted shells; generic combinations reuse the frame's.
static func frame_model(frame_id: String, core_id: String) -> String:
	match frame_id:
		"imp":
			return "imp_" + core_id
		"knight":
			return "knight"
		"float":
			return "gravia"
		_:
			return "ignis"

## Per-frame presentation style on the shared clips (v17): the
## same clip must not read as mass-produced -- locomotion tempo,
## posture hunch and arm spread differ by frame, so a colossus
## lumbers, a knight marches, an imp scampers and the float frame
## drifts, while attack impacts stay locked to gameplay timing.
static func anim_style(frame_id: String, _core_id: String) -> Dictionary:
	match frame_id:
		"knight":
			return {"tempo": 0.95, "hunch": 0.08, "spread": 0.10, "amp": 0.90, "torso_amp": 0.60}
		"imp":
			return {"tempo": 1.30, "hunch": 0.18, "spread": 0.30, "amp": 1.0, "torso_amp": 0.85}
		"float":
			return {"tempo": 0.85, "hunch": 0.05, "spread": 0.26, "amp": 0.80, "torso_amp": 0.35}
		_:
			return {"tempo": 0.72, "hunch": 0.12, "spread": 0.18, "amp": 0.75, "torso_amp": 0.18}

## Shell height compensation: the knight / imp shells are authored
## near human size, the colossus / float shells at boss size.
static func frame_model_scale(frame_id: String, boss: bool) -> float:
	match frame_id:
		"knight":
			return 1.7 if boss else 1.0
		"imp":
			return 1.45 if boss else 1.0
		"float":
			return 1.0 if boss else 0.5
		_:
			return 1.0 if boss else 0.55

static func enemy_spec(enemy_id: String) -> Dictionary:
	var spec := _enemy_spec_raw(enemy_id)
	# STEP5: every encounter of a base boss offers that base's full
	# variation list (proposal ch.03); the encounter tier only scales
	# stats. The spec's headline skill is the rank I variation, and
	# "conditions" mirrors its layers for older readers.
	var base := String(spec.get("base_id", enemy_id))
	var vars := variations_for(base)
	spec["variations"] = vars
	spec["parts"] = parts_for(base)
	if not vars.is_empty():
		var v1: Dictionary = vars[0]
		spec["skill_id"] = v1["skill_id"]
		spec["skill_name"] = SKILLS[v1["skill_id"]]["name"]
		spec["skill_rank"] = int(v1["rank"])
		spec["conditions"] = v1.get("layers", [])
	return spec

static func _enemy_spec_raw(enemy_id: String) -> Dictionary:
	match enemy_id:
		"ignis":
			return compose("colossus", "flame", "siege", 1, "ignis",
				"炎の巨像 イグニス", "flame_dash",
				[{"source": "pillar", "needed": 3, "text": "炎柱の瞬間、範囲内でジャスト回避"}],
				"イグニスが怒りに燃える！",
				"HPが半分を切ると激化する。炎柱と連撃が苛烈になるぞ。",
				"ignis", "炎の工廠", "ignis")
		"ignis_ii":
			return compose("colossus", "flame", "siege", 2, "ignis_ii",
				"紅蓮の巨像 イグニス", "flame_dash_2",
				[{"source": "pillar", "needed": 3, "text": "炎柱の瞬間、範囲内でジャスト回避"},
				 {"source": "melee", "needed": 2, "text": "近接の振り下ろしをジャスト回避"}],
				"紅蓮のイグニスが怒りに燃える！",
				"上位個体：本人の数値が上がっている。狙うバリエーションは戦闘前に宣言できる。",
				"ignis_elite", "炎の工廠", "ignis")
		"ignis_iii":
			return compose("colossus", "flame", "siege", 3, "ignis_iii",
				"真紅蓮の巨像 イグニス", "flame_dash_2",
				[{"source": "pillar", "needed": 3, "text": "炎柱の瞬間、範囲内でジャスト回避"},
				 {"source": "melee", "needed": 3, "text": "近接の振り下ろしをジャスト回避"}],
				"真紅蓮のイグニスが怒りに燃える！",
				"最終戦の上位個体：最も硬い。どのバリエーションを狙うかは戦闘前に宣言できる。",
				"ignis_elite", "炎の工廠", "ignis")
		"volt":
			return compose("colossus", "lightning", "storm", 2, "volt",
				"嵐の騎士 ヴォルト", "lightning_dash",
				[{"source": "strike", "needed": 2, "text": "落雷の瞬間、範囲内でジャスト回避"},
				 {"source": "charge", "needed": 1, "text": "雷の突進を攻撃で迎え撃ち、止めろ"}],
				"ヴォルトの雷が荒れ狂う！",
				"巨像の素体に雷核を積んだ騎士。落雷と突進で間合いを詰めてくる。突進は攻撃で迎え撃つと止められる。",
				"volt", "嵐の尖塔", "volt")
		"volt_ii":
			return compose("colossus", "lightning", "storm", 3, "volt_ii",
				"蒼嵐の騎士 ヴォルト", "lightning_dash",
				[{"source": "strike", "needed": 3, "text": "落雷の瞬間、範囲内でジャスト回避"},
				 {"source": "charge", "needed": 1, "text": "雷の突進を攻撃で迎え撃ち、止めろ"}],
				"蒼嵐のヴォルトの雷が荒れ狂う！",
				"上位個体：数値が上がり、予告も速い。狙うバリエーションは戦闘前に宣言できる。",
				"volt", "嵐の尖塔", "volt")
		"gravia":
			return compose("float", "gravity", "orbit", 1, "gravia",
				"重力の魔女 グラヴィア", "gravity_orb",
				[{"source": "rubble", "needed": 3, "text": "投げられた瓦礫を攻撃で弾き返し、命中させろ"}],
				"グラヴィアの重力が乱れる！",
				"浮遊する魔女。瓦礫は空中で攻撃すると弾き返せる——当たれば彼女の弱点になる。",
				"gravia", "重力の庭園", "gravia")
		"gravia_ii":
			return compose("float", "gravity", "orbit", 2, "gravia_ii",
				"真重力の魔女 グラヴィア", "gravity_orb_2",
				[{"source": "rubble", "needed": 3, "text": "投げられた瓦礫を攻撃で弾き返し、命中させろ"},
				 {"source": "melee", "needed": 2, "text": "近接の振り下ろしをジャスト回避"}],
				"真重力のグラヴィアの重力が乱れる！",
				"上位個体：数値が上がっている。狙うバリエーションは戦闘前に宣言できる。",
				"gravia", "重力の庭園", "gravia")
		"cinder_knight":
			var cinder := compose("knight", "flame", "orbit", 2, "cinder_knight",
				"灰燼の騎士 カルデラ", "ember_step",
				[{"source": "pillar", "needed": 2, "text": "炎柱の瞬間、範囲内でジャスト回避"},
				 {"source": "melee", "needed": 1, "text": "騎士の振りをジャスト回避"}],
				"カルデラの盾が赤熱する！",
				"騎士型×炎核×旋回。炎柱と炎ブレスで間合いを焼き、盾のコアが弱点。",
				"knight", "灰燼の回廊", "cinder_knight")
			cinder["max_hp"] = 215.0
			cinder["model_scale"] = float(cinder["model_scale"]) * 1.30
			return cinder
		"storm_imp":
			var imp := compose("imp", "lightning", "storm", 2, "storm_imp",
				"雷小鬼 ピリカ", "spark_hop",
				[{"source": "charge", "needed": 2, "text": "雷の突進を攻撃で迎え撃ち、止めろ"}],
				"ピリカの雷が跳ね回る！",
				"小鬼型×雷核×嵐。小さく速い突進と跳躍突き、穂先のコアが弱点。",
				"imp_lightning", "雷鳴の梁", "storm_imp")
			imp["max_hp"] = 155.0
			imp["model_scale"] = 3.20
			return imp
		"sovereign":
			var sov := compose("float", "gravity", "orbit", 4, "sovereign",
				"終核の簒奪者 アブソルート", "void_ward",
				[{"source": "rubble", "needed": 2, "text": "瓦礫を弾き返して命中させろ"},
				 {"source": "melee", "needed": 2, "text": "簒奪者の振りをジャスト回避"}],
				"アブソルートが奪った技を振るう！",
				"全ての核の源。戦闘中、装備中の技を奪い返してくる。奪われた技はしばらく使えない。",
				"gravia", "終核の玉座", "sovereign")
			sov["max_hp"] = 560.0
			sov["model_scale"] = 1.38
			return sov
	return compose("colossus", "flame", "siege", 1, enemy_id)

## Fresh, mutable copy of the spec's condition layers with counters.
static func condition_layers(spec: Dictionary) -> Array:
	var out: Array = []
	for c in spec.get("conditions", []):
		out.append({
			"source": c["source"], "needed": int(c["needed"]),
			"text": c["text"], "count": 0,
		})
	return out

# ------------------------------------------------------------------ mobs (道中)
## Road-section mobs come from the SAME parts as the bosses: a small
## frame x a core x one simple behaviour pattern. They are the boss's
## rehearsal — a caster mob fires a small version of the boss's area
## skill, a charger mob rehearses the counter-stop. Mobs carry an
## empty skill_id for now: stealing stays a boss-only system, but the
## data shape already allows mob skills later.

const MOB_PATTERNS := {
	"chase": {
		"label": "追跡", "speed_mult": 1.0,
		"cast_interval": 0.0, "cast_damage": 0.0, "cast_radius": 0.0,
		"cast_telegraph": 0.0, "keep_distance": 0.0,
		"charge_damage": 0.0, "charge_speed": 0.0, "charge_cooldown": 0.0,
	},
	"cast": {
		"label": "詠唱", "speed_mult": 0.8,
		"cast_interval": 2.8, "cast_damage": 9.0, "cast_radius": 1.7,
		"cast_telegraph": 0.75, "keep_distance": 6.5,
		"charge_damage": 0.0, "charge_speed": 0.0, "charge_cooldown": 0.0,
	},
	"charge": {
		"label": "突進", "speed_mult": 0.95,
		"cast_interval": 0.0, "cast_damage": 0.0, "cast_radius": 0.0,
		"cast_telegraph": 0.0, "keep_distance": 0.0,
		"charge_damage": 10.0, "charge_speed": 11.0, "charge_cooldown": 2.6,
	},
}

static func mob_spec(frame_id: String, core_id: String, pattern_id: String) -> Dictionary:
	var f: Dictionary = FRAMES[frame_id]
	var c: Dictionary = CORES[core_id]
	var p: Dictionary = MOB_PATTERNS[pattern_id]
	# v15 attack signatures: the FRAME gives every mob its signature
	# normal attack (imp = plain slash + a leaping slash at mid
	# range, knight = shield-bash into a thrust, colossus = a ground
	# slam whose shockwave must be jumped or dodged), and the cast
	# pattern adds a close-range shove so a caster is never helpless
	# in melee. Every windup obeys the v12 floor of 0.45 s.
	var melee_kind := "slash"
	match frame_id:
		"knight":
			melee_kind = "bash"
		"colossus":
			melee_kind = "slam"
	return {
		"frame_id": frame_id, "core_id": core_id, "pattern_id": pattern_id,
		"label": "%sの%s" % [c["label"], f["label"]],
		# v12: mobs read 25% larger than the raw frame scale -- at
		# 0.5 the imps sank into the dark arena (device feedback).
		"scale": float(f["scale"]) * 1.25, "bulk": f["bulk"],
		"body_color": f["body_color"], "trim_color": f["trim_color"],
		# Road mobs use the frame's mob HP, not its boss HP: a
		# knight-FRAME mob is a brute, not a 230 HP boss.
		"max_hp": float(f.get("mob_hp", f["hp"])),
		"speed": float(f["speed"]) * float(p["speed_mult"]),
		"melee_range": f["melee_range"], "melee_damage": f["melee_damage"],
		# v12: every normal attack carries a readable windup of at
		# least 0.45 s (device feedback: no anticipation, no dodge).
		"melee_windup": maxf(float(f["melee_windup"]), 0.45), "melee_cooldown": f["melee_cooldown"],
		"charge_windup": 0.6,
		"melee_kind": melee_kind,
		"has_leap": frame_id == "imp",
		"leap_windup": 0.5, "leap_range_min": 2.6, "leap_range_max": 4.4, "leap_cooldown": 3.5,
		"bash_windup": 0.45, "thrust_windup": 0.45, "thrust_range": 3.4,
		"slam_windup": 0.6, "slam_radius": 2.7,
		"has_shove": pattern_id == "cast",
		"shove_windup": 0.45, "shove_range": 2.1,
		# Attribute residue (v15): flame / lightning cores leave a
		# short-lived burning / crackling patch where a melee strike
		# lands. Grey (none) and gravity cores leave nothing.
		"residue": core_id == "flame" or core_id == "lightning",
		"area_tag": c["area_tag"],
		"core_color": c["core_color"], "light_color": c["light_color"],
		"eye_color": c["eye_color"], "tele_color": c["tele_color"],
		"cast_interval": p["cast_interval"], "cast_damage": p["cast_damage"],
		"cast_radius": p["cast_radius"], "cast_telegraph": p["cast_telegraph"],
		"keep_distance": p["keep_distance"],
		"charge_damage": p["charge_damage"], "charge_speed": p["charge_speed"],
		"charge_cooldown": p["charge_cooldown"],
		"skill_id": "",  # future expansion: mob steal skills
		"model_id": frame_model(frame_id, core_id),
		"model_scale": frame_model_scale(frame_id, false),
		"anim_style": anim_style(frame_id, core_id),
	}

## Encounters per boss stage (v18: three beats along the traversable
## road -- a lone rehearsal, a mixed pair, then a gate guard in front
## of the boss gate). Each mob's tricks are small versions of that
## stage's boss.
static func road_waves(enemy_id: String) -> Array:
	match enemy_id:
		"cinder_knight":
			return [
				[{"frame": "imp", "core": "flame", "pattern": "chase"}],
				[{"frame": "knight", "core": "flame", "pattern": "chase"},
				 {"frame": "imp", "core": "flame", "pattern": "cast"}],
				[{"frame": "knight", "core": "flame", "pattern": "charge"}],
			]
		"storm_imp":
			return [
				[{"frame": "imp", "core": "lightning", "pattern": "charge"}],
				[{"frame": "imp", "core": "lightning", "pattern": "cast"},
				 {"frame": "imp", "core": "lightning", "pattern": "charge"}],
				[{"frame": "knight", "core": "lightning", "pattern": "charge"}],
			]
		"volt", "volt_ii":
			return [
				[{"frame": "imp", "core": "lightning", "pattern": "cast"}],
				[{"frame": "imp", "core": "lightning", "pattern": "charge"},
				 {"frame": "knight", "core": "lightning", "pattern": "chase"}],
				[{"frame": "knight", "core": "lightning", "pattern": "charge"}],
			]
		"gravia", "gravia_ii", "sovereign":
			return [
				[{"frame": "imp", "core": "gravity", "pattern": "cast"}],
				[{"frame": "knight", "core": "gravity", "pattern": "chase"},
				 {"frame": "imp", "core": "gravity", "pattern": "cast"}],
				[{"frame": "float", "core": "gravity", "pattern": "chase"}],
			]
		"ignis_ii", "ignis_iii":
			return [
				[{"frame": "imp", "core": "flame", "pattern": "chase"},
				 {"frame": "imp", "core": "none", "pattern": "chase"}],
				[{"frame": "imp", "core": "flame", "pattern": "cast"},
				 {"frame": "imp", "core": "flame", "pattern": "chase"}],
				[{"frame": "knight", "core": "flame", "pattern": "chase"}],
			]
		_:  # ignis and any future flame stage
			return [
				[{"frame": "imp", "core": "flame", "pattern": "chase"}],
				[{"frame": "imp", "core": "flame", "pattern": "cast"},
				 {"frame": "knight", "core": "none", "pattern": "chase"}],
				[{"frame": "knight", "core": "flame", "pattern": "charge"}],
			]

## Teaching lines shown during the road: what to practise, and how it
## maps onto the boss waiting at the end of the stage.
static func road_hint(enemy_id: String) -> PackedStringArray:
	match enemy_id:
		"cinder_knight":
			return PackedStringArray([
				"灰燼の騎士：炎柱と盾の振りを読む練習を",
				"炎柱は発動の瞬間に回避で抜ける",
				"盾側へ回り込むと、盾のコアを狙える",
			])
		"storm_imp":
			return PackedStringArray([
				"雷小鬼：小さい突進を攻撃で止める練習を",
				"突進は照準が固定されてから迎え撃つ",
				"穂先のコアは突進を止めた隙に狙える",
			])
		"volt", "volt_ii":
			return PackedStringArray([
				"雷の小鬼：落雷の小型版と雷の突進を使う",
				"突進は攻撃で迎え撃つと止められる（ボスも同じ）",
				"落雷は発動の瞬間に回避で抜ける練習を",
			])
		"gravia", "gravia_ii":
			return PackedStringArray([
				"重力の小鬼：瓦礫落下の小型版を放つ",
				"落下は発動の瞬間に回避で抜ける練習を",
				"ボスの瓦礫は空中で攻撃すると弾き返せる",
			])
		_:  # flame stages
			return PackedStringArray([
				"炎の小鬼：近づいて殴る／炎柱の小型版を放つ",
				"炎柱は発動の瞬間に回避で抜ける練習を",
				"ボスの炎柱も同じ読みで避けられる",
			])

## Codex catalogue (v20): every huntable base enemy with its
## factory recipe and steal variations, as pure data for the
## codex screen. Saved progress is merged by main.gd.
static func codex_entries() -> Array:
	var out: Array = []
	for base in CODEX_BOSSES:
		var sp := enemy_spec(base)
		var vars: Array = []
		for v in sp["variations"]:
			vars.append({"rank": int(v["rank"]), "skill_id": String(v["skill_id"]),
				"skill_name": SKILLS[v["skill_id"]]["name"], "desc": String(v["desc"])})
		out.append({
			"base_id": base, "name": sp["name"], "place": sp["place"],
			"frame_id": sp["frame_id"], "core_id": sp["core_id"],
			"pattern_id": sp["pattern_id"], "rank": int(sp["rank"]),
			"frame_label": FRAMES[sp["frame_id"]]["label"],
			"core_label": CORES[sp["core_id"]]["label"],
			"pattern_label": PATTERNS[sp["pattern_id"]]["label"],
			"variations": vars,
		})
	return out
