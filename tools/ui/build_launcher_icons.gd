extends SceneTree
## Renders the Android launcher icons from the SVG sources in assets/icons/:
##   icon_foreground_432.png, icon_background_432.png (adaptive layers) and
##   icon_192.png (legacy: composite, centre crop, rounded corners).
## Run: godot --headless --path . --script res://tools/ui/build_launcher_icons.gd

const DIR := "res://assets/icons/"


func _init() -> void:
	var fg := _render("icon_foreground.svg", 432)
	var bg := _render("icon_background.svg", 432)
	fg.save_png(DIR + "icon_foreground_432.png")
	bg.save_png(DIR + "icon_background_432.png")

	var comp := bg.duplicate() as Image
	comp.convert(Image.FORMAT_RGBA8)
	comp.blend_rect(fg, Rect2i(0, 0, 432, 432), Vector2i.ZERO)
	var margin := 66
	var crop := comp.get_region(Rect2i(margin, margin, 432 - margin * 2, 432 - margin * 2))
	crop.resize(192, 192, Image.INTERPOLATE_LANCZOS)
	_round_corners(crop, 40.0)
	crop.save_png(DIR + "icon_192.png")
	print("launcher icons written")
	quit()


func _render(file: String, size: int) -> Image:
	var svg := FileAccess.get_file_as_string(DIR + file)
	var img := Image.new()
	var err := img.load_svg_from_string(svg, 1.0)
	if err != OK:
		push_error("cannot render " + file)
		quit(1)
	if img.get_width() != size:
		img.resize(size, size, Image.INTERPOLATE_LANCZOS)
	img.convert(Image.FORMAT_RGBA8)
	return img


static func _round_corners(img: Image, radius: float) -> void:
	var w := img.get_width()
	var h := img.get_height()
	for y in h:
		for x in w:
			var cx := clampf(x + 0.5, radius, w - radius)
			var cy := clampf(y + 0.5, radius, h - radius)
			var d := Vector2(x + 0.5 - cx, y + 0.5 - cy).length()
			var cover := clampf(radius - d + 0.5, 0.0, 1.0)
			if cover < 1.0:
				var c := img.get_pixel(x, y)
				c.a *= cover
				img.set_pixel(x, y, c)
