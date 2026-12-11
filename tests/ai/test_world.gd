extends Node3D
## Test arena for the key AI: rooms with doorways, pillars, a baked navmesh,
## a dummy player (group "player", take_damage logging, scripted strafing) and
## a fake ship exposing get_anchors(&"enemy_spawn"). Used by key_arena_test and
## wave_timeline_test. Not shipped (tests/ is excluded from export).

signal player_hit(amount: float, from: Vector3, kind: StringName, t: float)

const SIZE := 30.0
const WALL_H := 3.0

var player: CharacterBody3D
var player_cam: Camera3D
var ship: Node3D
var nav_region: NavigationRegion3D
var damage_log: Array[Dictionary] = []
var god_mode: bool = true
var player_moves: bool = true
var _t: float = 0.0
var _mat_floor: StandardMaterial3D
var _mat_wall: StandardMaterial3D


func build(with_visuals: bool = true) -> void:
	_mat_floor = StandardMaterial3D.new()
	_mat_floor.albedo_color = Color(0.22, 0.23, 0.26)
	_mat_floor.roughness = 0.8
	_mat_wall = StandardMaterial3D.new()
	_mat_wall.albedo_color = Color(0.35, 0.37, 0.42)
	_mat_wall.metallic = 0.4
	_mat_wall.roughness = 0.6
	nav_region = NavigationRegion3D.new()
	nav_region.name = "NavRegion"
	nav_region.add_to_group(&"ship_navmesh")
	add_child(nav_region)
	# floor + ceiling-less rooms
	_box(nav_region, Vector3(0, -0.1, 0), Vector3(SIZE, 0.2, SIZE), _mat_floor)
	var h := SIZE * 0.5
	_box(nav_region, Vector3(0, WALL_H * 0.5, -h), Vector3(SIZE, WALL_H, 0.3), _mat_wall)
	_box(nav_region, Vector3(0, WALL_H * 0.5, h), Vector3(SIZE, WALL_H, 0.3), _mat_wall)
	_box(nav_region, Vector3(-h, WALL_H * 0.5, 0), Vector3(0.3, WALL_H, SIZE), _mat_wall)
	_box(nav_region, Vector3(h, WALL_H * 0.5, 0), Vector3(0.3, WALL_H, SIZE), _mat_wall)
	# interior wall with two doorways (x = 3)
	_box(nav_region, Vector3(3, WALL_H * 0.5, -10.5), Vector3(0.3, WALL_H, 9.0), _mat_wall)
	_box(nav_region, Vector3(3, WALL_H * 0.5, 1.0), Vector3(0.3, WALL_H, 10.0), _mat_wall)
	_box(nav_region, Vector3(3, WALL_H * 0.5, 12.0), Vector3(0.3, WALL_H, 6.0), _mat_wall)
	# corridor-like wall (z = 4, west part)
	_box(nav_region, Vector3(-8, WALL_H * 0.5, 4), Vector3(14.0, WALL_H, 0.3), _mat_wall)
	# pillars
	for p: Vector3 in [Vector3(-6, 0, -6), Vector3(-10, 0, -2), Vector3(9, 0, -6), Vector3(9, 0, 8)]:
		_box(nav_region, p + Vector3(0, WALL_H * 0.5, 0), Vector3(0.8, WALL_H, 0.8), _mat_wall)
	var nm := NavigationMesh.new()
	nm.agent_radius = 0.35
	nm.agent_height = 1.8
	nm.agent_max_climb = 0.3
	nm.cell_size = 0.25
	nm.cell_height = 0.25
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nav_region.navigation_mesh = nm
	nav_region.bake_navigation_mesh(false)
	# fake ship with enemy spawn anchors
	ship = Node3D.new()
	ship.name = "FakeShip"
	ship.set_script(load("res://tests/ai/fake_ship.gd"))
	add_child(ship)
	var spots := [Vector3(-13, 1.7, -13), Vector3(13, 1.7, -13), Vector3(-13, 1.7, 13), Vector3(13, 1.7, 13),
		Vector3(0, 1.8, -14), Vector3(-14, 1.6, 0), Vector3(14, 1.6, 0), Vector3(0, 1.7, 14), Vector3(7, 1.9, 2)]
	for i in spots.size():
		var m := Marker3D.new()
		m.name = "EnemySpawn_%02d" % (i + 1)
		m.add_to_group(&"enemy_spawn")
		ship.add_child(m)
		m.position = spots[i]
		var to_c: Vector3 = -spots[i]
		to_c.y = 0
		m.look_at_from_position(spots[i], spots[i] + to_c.normalized(), Vector3.UP)
	GameState.ship = ship
	# dummy player
	player = CharacterBody3D.new()
	player.name = "DummyPlayer"
	player.set_script(load("res://tests/ai/dummy_player.gd"))
	player.collision_layer = 2
	player.collision_mask = 1
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.8
	cs.shape = cap
	cs.position = Vector3(0, 0.9, 0)
	player.add_child(cs)
	player_cam = Camera3D.new()
	player_cam.name = "Camera3D"
	player_cam.position = Vector3(0, 1.65, 0)
	player_cam.fov = 75
	player_cam.near = 0.03
	player_cam.far = 200
	player.add_child(player_cam)
	add_child(player)
	player.global_position = Vector3(-6, 0, 9)
	player.call(&"setup", self)
	GameState.player = player
	if with_visuals:
		var env := WorldEnvironment.new()
		var e := Environment.new()
		e.background_mode = Environment.BG_COLOR
		e.background_color = Color(0.02, 0.02, 0.03)
		e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		e.ambient_light_color = Color(0.3, 0.32, 0.38)
		e.ambient_light_energy = 0.8
		e.tonemap_mode = Environment.TONE_MAPPER_AGX
		e.glow_enabled = true
		env.environment = e
		add_child(env)
		var sun := DirectionalLight3D.new()
		sun.rotation_degrees = Vector3(-55, 35, 0)
		sun.light_energy = 0.9
		add_child(sun)
		for p: Vector3 in [Vector3(-8, 2.6, 9), Vector3(8, 2.6, -8), Vector3(-8, 2.6, -8), Vector3(8, 2.6, 8)]:
			var o := OmniLight3D.new()
			o.position = p
			o.light_color = Color(0.85, 0.9, 1.0)
			o.light_energy = 1.4
			o.omni_range = 11
			add_child(o)


func _box(parent: Node, pos: Vector3, size: Vector3, mat: Material) -> void:
	var sb := StaticBody3D.new()
	sb.collision_layer = 1
	parent.add_child(sb)
	sb.position = pos
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	sb.add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	bm.material = mat
	mi.mesh = bm
	sb.add_child(mi)


func on_player_damaged(amount: float, from: Vector3, kind: StringName) -> void:
	var rec := {"t": _t, "amount": amount, "from": from, "kind": kind}
	damage_log.append(rec)
	player_hit.emit(amount, from, kind, _t)


func _physics_process(delta: float) -> void:
	_t += delta
