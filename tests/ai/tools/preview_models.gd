extends Node3D
## Dev tool: renders preview shots of the user models into an absolute folder.
## Run: xvfb-run -a -s "-screen 0 1280x720x24" godot --path . --rendering-method mobile \
##      --resolution 960x540 res://tests/ai/tools/preview_models.tscn -- --out=/abs/dir

var _out := "/tmp/ai_previews/"
var shots: Array = [
	# [path, size, align, camera offset dir, look target y factor, name]
	[ModelUtil.KEY, 0.7, ModelUtil.Align.CENTER, Vector3(0, 0, 1), 0.0, 1.2, "key_front"],
	[ModelUtil.KEY, 0.7, ModelUtil.Align.CENTER, Vector3(1, 0, 0.2), 0.0, 1.2, "key_side"],
	[ModelUtil.KEY, 0.7, ModelUtil.Align.CENTER, Vector3(0, 0.15, 1), 0.25, 0.55, "key_face"],
	[ModelUtil.ROCKET, 40.0, ModelUtil.Align.BOTTOM, Vector3(1, 0.1, 1), 0.5, 55.0, "rocket"],
	[ModelUtil.ROCKET, 40.0, ModelUtil.Align.BOTTOM, Vector3(0.3, -0.4, 1), 0.04, 14.0, "rocket_base"],
]


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
			if not _out.ends_with("/"):
				_out += "/"
	DirAccess.make_dir_recursive_absolute(_out)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.12, 0.13, 0.16)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.35, 0.37, 0.42)
	e.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.environment = e
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, 30, 0)
	sun.light_energy = 1.5
	add_child(sun)
	var cam := Camera3D.new()
	cam.far = 2000
	cam.near = 0.02
	add_child(cam)
	cam.make_current()
	for s: Array in shots:
		var w := ModelUtil.instance_model(s[0], s[1], s[2])
		add_child(w)
		var sz: Vector3 = w.get_meta(&"model_aabb_size", Vector3.ONE)
		var base_y := 0.0 if s[2] == ModelUtil.Align.CENTER else 0.0
		var target := Vector3(0, base_y + sz.y * float(s[4]), 0)
		var dir: Vector3 = (s[3] as Vector3).normalized()
		cam.position = target + dir * float(s[5])
		cam.look_at(target)
		for i in 3:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(_out + String(s[6]) + ".png")
		w.queue_free()
		await get_tree().process_frame
	print("PREVIEWS DONE -> ", _out)
	get_tree().quit()
