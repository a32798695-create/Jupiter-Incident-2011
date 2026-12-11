extends Node3D
## NavGuide test: runtime-baked navmesh (floor + wall), dummy player and
## target behind the wall. Checks the path routes around the wall.
## Headless: godot --headless --path . res://tests/ui/nav_guide_test.tscn -- --no-save-settings
## Frame:    capture_runner with --scene=res://tests/ui/nav_guide_test.tscn --shots=2.5

var _guide: Node
var _player: Node3D


func _ready() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.01, 0.012, 0.02)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.25, 0.27, 0.32)
	env.glow_enabled = true
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-60, 30, 0)
	sun.light_energy = 0.25
	add_child(sun)

	var region := NavigationRegion3D.new()
	var nm := NavigationMesh.new()
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.agent_radius = 0.5
	nm.agent_height = 2.0
	nm.cell_size = 0.25
	nm.cell_height = 0.25
	region.navigation_mesh = nm
	add_child(region)
	_box(region, Vector3(0, -0.1, 0), Vector3(20, 0.2, 16), Color(0.09, 0.1, 0.12))
	_box(region, Vector3(3, 1.2, 1.0), Vector3(0.4, 2.4, 9.0), Color(0.16, 0.17, 0.2))
	region.bake_navigation_mesh(false)

	_player = Node3D.new()
	_player.name = "DummyPlayer"
	_player.position = Vector3(-3, 0.9, 2)
	add_child(_player)
	GameState.player = _player
	var target := Node3D.new()
	target.name = "Target"
	target.position = Vector3(7, 0.0, 1.5)
	add_child(target)

	var cam := Camera3D.new()
	cam.fov = 60
	add_child(cam)
	cam.look_at_from_position(Vector3(-6.5, 6.5, 9.5), Vector3(2.5, 0, 1.5))

	_guide = (load("res://scenes/ui/nav_guide.tscn") as PackedScene).instantiate()
	add_child(_guide)
	Events.nav_target_changed.emit(target, "Мостик")

	await get_tree().create_timer(1.6).timeout
	var path: PackedVector3Array = _guide.call(&"get_current_path")
	if path.size() > 2:
		print("nav_guide_test: OK (", path.size(), " points around the wall)")
	else:
		push_error("nav_guide_test: path does not route around the wall: %s" % [path])
	if not _launched_by_capture_runner():
		get_tree().quit()


func _box(parent: Node, pos: Vector3, size: Vector3, col: Color) -> void:
	var body := StaticBody3D.new()
	body.position = pos
	var shape := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	shape.shape = bs
	body.add_child(shape)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = 0.8
	bm.material = mat
	mi.mesh = bm
	body.add_child(mi)
	parent.add_child(body)


func _launched_by_capture_runner() -> bool:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--scene="):
			return true
	return false
