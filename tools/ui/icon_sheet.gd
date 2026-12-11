extends SceneTree
## Renders a contact sheet of every icon in res://ui/icons/ (visual QA).
## Usage: xvfb-run -a godot --path . --rendering-method mobile --resolution 1600x900 \
##        --script res://tools/ui/icon_sheet.gd -- --out=/abs/path/sheet.png

func _initialize() -> void:
	var out_path := "/tmp/icon_sheet.png"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_path = a.substr(6)
	var layer := CanvasLayer.new()
	root.add_child(layer)
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.06, 0.1)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(bg)
	var files: PackedStringArray = []
	for f in DirAccess.get_files_at("res://ui/icons"):
		if f.ends_with(".svg"):
			files.append(f)
	files.sort()
	var x := 12.0
	var y := 12.0
	var cell := Vector2(118, 104)
	for f in files:
		var tex := load("res://ui/icons/" + f) as Texture2D
		var big := TextureRect.new()
		big.texture = tex
		big.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		big.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		big.size = Vector2(56, 56)
		big.position = Vector2(x, y)
		big.modulate = Color(0.85, 0.95, 1.0)
		layer.add_child(big)
		var small := TextureRect.new()
		small.texture = tex
		small.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		small.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		small.size = Vector2(26, 26)
		small.position = Vector2(x + 64, y + 15)
		small.modulate = Color(0.22, 0.84, 1.0)
		layer.add_child(small)
		var lbl := Label.new()
		lbl.text = f.get_basename()
		lbl.position = Vector2(x, y + 60)
		lbl.add_theme_font_size_override("font_size", 12)
		lbl.add_theme_color_override("font_color", Color(0.6, 0.7, 0.8))
		layer.add_child(lbl)
		x += cell.x
		if x + cell.x > root.get_visible_rect().size.x:
			x = 12.0
			y += cell.y
	for i in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out_path)
	quit()
