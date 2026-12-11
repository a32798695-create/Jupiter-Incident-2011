extends Node3D
## Contact sheet of the prop scenes (needs a display, e.g. xvfb-run):
##   godot --path . --rendering-method mobile --resolution 960x540 res://tests/interior/props_preview.tscn -- --out=/tmp/props.png
## Row 1: the four foods intact (held pose, label +Z to the camera); row 2: bites 1/2/3/3;
## row 3: the blaster (glow 1, heat 0.7, muzzle flash) and the foods in their resting pose.

const FOODS := ["food_tube", "food_ration", "food_bar", "food_juice"]

var _out := "/tmp/props.png"


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.11, 0.12, 0.14)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.5, 0.55, 0.6)
	env.ambient_light_energy = 0.5
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.glow_enabled = true
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-38, 28, 0)
	key.light_energy = 1.6
	add_child(key)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-10, -140, 0)
	fill.light_energy = 0.45
	fill.light_color = Color(0.7, 0.8, 1.0)
	add_child(fill)
	var cam := Camera3D.new()
	cam.fov = 40.0
	add_child(cam)
	cam.look_at_from_position(Vector3(0.0, 0.02, 0.92), Vector3(0.0, -0.01, 0.0))
	cam.make_current()
	for i in FOODS.size():
		var id: String = FOODS[i]
		var path := "res://scenes/props/food/%s.tscn" % id
		for row in 2:
			var f: Node3D = (load(path) as PackedScene).instantiate()
			add_child(f)
			f.position = Vector3(-0.3 + i * 0.2, 0.17 - row * 0.17, 0.0)
			f.rotation_degrees = Vector3(12, -18, 0)
			if row == 1:
				f.call(&"set_bites", [1, 2, 3, 3][i])
	# resting poses (as a pickup would show them): simulate the "Model" rest transform
	for i in FOODS.size():
		var f: Node3D = (load("res://scenes/props/food/%s.tscn" % FOODS[i]) as PackedScene).instantiate()
		add_child(f)
		var m := f.get_node_or_null(^"Model") as Node3D
		if m and m.has_meta(&"rest_xf"):
			m.transform = m.get_meta(&"rest_xf")
		f.position = Vector3(0.12 + i * 0.065, -0.19, 0.1)
		f.rotation_degrees = Vector3(30, -25, 0)
		f.scale = Vector3.ONE * 0.6
	var b: Node3D = (load("res://scenes/props/weapons/blaster.tscn") as PackedScene).instantiate()
	add_child(b)
	b.position = Vector3(-0.17, -0.17, 0.05)
	b.rotation_degrees = Vector3(8, -72, 0)
	b.scale = Vector3.ONE * 0.62
	b.call(&"set_glow", 1.0)
	b.call(&"set_heat", 0.7)
	for i in 10:
		await RenderingServer.frame_post_draw
	b.call(&"play_muzzle_flash")
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_out)
	print("[props_preview] saved ", _out)
	get_tree().quit()
