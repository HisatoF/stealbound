class_name TexLib
extends RefCounted

## Baked PBR texture sets (v8). The sets live in
## assets/textures/<set>_{albedo,rough,normal[,metal]}.* and are
## baked procedurally by tools/blender/bake_textures.py +
## height_to_normal.py. They are sampled in mirror-folded UV space
## by the bake, so plain REPEAT sampling tiles seamlessly; models
## get world-density cube-projected UVs from the Blender builders.
##
## Textures go through the import pipeline (an Image.load of a raw
## res:// file silently fails in exported builds), with mipmaps
## enabled in their .import files; imported 3D textures sample
## with REPEAT wrapping, which the mirror-folded bakes rely on.

const TEX_DIR := "res://assets/textures/"
static var _tex_cache: Dictionary = {}
static var _mat_cache: Dictionary = {}


static func tex(file_name: String) -> Texture2D:
	if _tex_cache.has(file_name):
		return _tex_cache[file_name]
	if not ResourceLoader.exists(TEX_DIR + file_name):
		_tex_cache[file_name] = null  # e.g. *_metal.png for non-metal sets
		return null
	var t := load(TEX_DIR + file_name) as Texture2D
	_tex_cache[file_name] = t
	return t


## A full PBR material from one baked set.
##   set_name: "stone" / "stone1k" / "metal" / "metal1k" /
##             "paving" / "cloth" / "leather"
##   tint:     albedo multiplier (the sets are authored mid-grey;
##             the tint carries the per-part colour identity)
##   metallic: uniform metallic when the set has no metalness map
##             (metal sets carry one and ignore this)
##   rough_scale: multiplies the baked roughness map
static func pbr(set_name: String, tint: Color, metallic: float = 0.0,
		rough_scale: float = 1.0, normal_scale: float = 1.0) -> StandardMaterial3D:
	var key := "%s|%s|%.2f|%.2f|%.2f" % [set_name, tint.to_html(), metallic, rough_scale, normal_scale]
	if _mat_cache.has(key):
		return _mat_cache[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = tint
	m.albedo_texture = tex(set_name + "_albedo.jpg")
	m.roughness = rough_scale
	m.roughness_texture = tex(set_name + "_rough.jpg")
	if m.roughness_texture != null:
		m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	m.normal_enabled = true
	m.normal_texture = tex(set_name + "_normal.png")
	m.normal_scale = normal_scale
	var metal_tex := tex(set_name + "_metal.png")
	if metal_tex != null:
		m.metallic_texture = metal_tex
		m.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
		m.metallic = 1.0
	else:
		m.metallic = metallic
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_mat_cache[key] = m
	return m
