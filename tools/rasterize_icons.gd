extends SceneTree
## One-off build tool (v14): rasterise the game-icons.net candidate
## SVGs into white-glyph PNGs under assets/icons/. IconKit tints the
## silhouettes at runtime, so only the shape is baked here. The black
## background rect path is stripped; the white foreground path stays.
## Run: godot --headless --path . --script res://tools/rasterize_icons.gd

const SRC := "/home/hatch/workspace/stealbound-icon-candidates/svg/"
const ALT := SRC + "alternates/"
const OUT := "/home/hatch/workspace/stealbound/assets/icons/"
const BG := "<path d=\"M0 0h512v512H0z\"/>"
const MAINS := [
	"flame_dash", "flame_dash_2", "brand_flare", "ignis_form",
	"lightning_dash", "lightning_lance", "lightning_step", "storm_judgment",
	"gravity_orb", "gravity_orb_2", "anti_gravity_field", "heaven_drop",
	"pillar", "strike", "melee", "charge", "rubble", "parts", "parts_broken",
	"air", "downed", "hits", "hits_over", "finish_air_exposed",
	"finish_electrocuted", "finish_flipped", "all_lower", "core", "core_dark",
	"steal", "flag", "fresh", "met", "hero", "ignis", "volt", "gravia",
]

func _init() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	var jobs: Array = []
	for n in MAINS:
		jobs.append([n, SRC + n + ".svg"])
	# Element glyphs and weak-slot alternates (all Lorc / Skoll).
	jobs.append(["elem_fire", ALT + "lorc__burning-embers.svg"])
	jobs.append(["elem_lightning", ALT + "lorc__sonic-lightning.svg"])
	jobs.append(["elem_gravity", ALT + "lorc__vortex.svg"])
	jobs.append(["elem_brand", ALT + "lorc__flaming-claw.svg"])
	jobs.append(["alt_pillar", ALT + "lorc__flame-tunnel.svg"])
	jobs.append(["alt_downed", ALT + "skoll__knockout.svg"])
	jobs.append(["alt_gravia", ALT + "lorc__robe.svg"])
	jobs.append(["alt_volt", ALT + "skoll__chess-knight.svg"])
	jobs.append(["alt_lance1", ALT + "lorc__zeus-sword.svg"])
	jobs.append(["alt_lance2", ALT + "lorc__spears.svg"])
	jobs.append(["alt_lance3", ALT + "lorc__lightning-saber.svg"])
	var fails := 0
	for job in jobs:
		var svg := FileAccess.get_file_as_string(String(job[1]))
		if svg == "" or not svg.contains(BG):
			printerr("FAIL(no bg strip): ", job[0])
			fails += 1
			continue
		svg = svg.replace(BG, "")
		var img := Image.new()
		var err := img.load_svg_from_string(svg, 224.0 / 512.0)
		if err != OK:
			printerr("FAIL(svg): ", job[0], " err=", err)
			fails += 1
			continue
		var oerr := img.save_png(OUT + String(job[0]) + ".png")
		print("OK ", job[0], " ", img.get_size(), " save=", oerr)
	print("DONE fails=", fails)
	quit(1 if fails > 0 else 0)
