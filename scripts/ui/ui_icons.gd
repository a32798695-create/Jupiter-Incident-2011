class_name UIIcons
extends RefCounted
## Cached access to the SVG icon set in res://ui/icons/ (imported as DPITexture).
## get_icon(name, size) returns a texture whose base size equals `size` canvas
## units, so it is rasterized exactly at the on-screen pixel size (DPITexture
## also follows the viewport oversampling of the canvas_items stretch).

const DIR := "res://ui/icons/"

static var _cache: Dictionary = {}


static func get_icon(icon_name: StringName, size_px: float = 64.0) -> Texture2D:
	var key := "%s@%d" % [icon_name, roundi(size_px * 4.0)]
	var cached: Texture2D = _cache.get(key)
	if cached != null:
		return cached
	var path := DIR + String(icon_name) + ".svg"
	if not ResourceLoader.exists(path):
		push_warning("UIIcons: missing icon " + path)
		return null
	var base := load(path) as Texture2D
	var tex := base
	if base is DPITexture and base.get_width() > 0:
		var dpi := (base as DPITexture).duplicate() as DPITexture
		dpi.base_scale = (base as DPITexture).base_scale * size_px / float(base.get_width())
		tex = dpi
	_cache[key] = tex
	return tex


static func has_icon(icon_name: StringName) -> bool:
	return ResourceLoader.exists(DIR + String(icon_name) + ".svg")
