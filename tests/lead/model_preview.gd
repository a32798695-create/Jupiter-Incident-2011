extends Node3D
## Lead test: renders each external model via ModelUtil and saves screenshots.
## Run: xvfb-run -a godot --path . --rendering-method mobile res://tests/lead/model_preview.tscn
const OUT := "user://previews/"
var models := [

	[ModelUtil.JUPITER, 10.0, ModelUtil.Align.CENTER],


]

func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky.sky_material = load("res://resources/sky/space_sky_material.tres")
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.25, 0.27, 0.32)
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.glow_enabled = true
	env.environment = e
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, 40, 0)
	sun.light_energy = 1.6
	add_child(sun)
	var cam := Camera3D.new()
	cam.far = 500
	add_child(cam)
	for m in models:
		var w := ModelUtil.instance_model(m[0], m[1], m[2])
		add_child(w)
		var sz: Vector3 = w.get_meta(&"model_aabb_size", Vector3.ONE)
		print(m[0], " fitted size ", sz)
		var center := Vector3(0, sz.y * 0.5, 0) if m[2] == ModelUtil.Align.BOTTOM else Vector3.ZERO
		for ang in [90]:
			cam.position = center + Vector3(sin(deg_to_rad(ang)), 0.25, cos(deg_to_rad(ang))).normalized() * 17.0
			cam.look_at(center)
			await get_tree().process_frame
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(OUT + "%s_%d.png" % [m[0].get_file().get_basename(), ang])
		w.queue_free()
		await get_tree().process_frame
	print("PREVIEWS DONE")
	get_tree().quit()
