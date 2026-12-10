class_name GPFallbackShip
extends Node3D
## Test ship built in code, used by game.tscn ONLY when
## res://scenes/ship/ship_interior.tscn is missing (standalone Gameplay tests).
## Mirrors the Interior contract (docs §4.3): group "ship_interior",
## GameState.ship, get_anchor()/get_anchors(), every required anchor, room
## zones with room_id/room_name metadata, lighting & space-view modes, its own
## WorldEnvironment. Compact layout: bridge -> corridor with 5 side rooms;
## breaker -> armory ≈ 10 m.

const H: float = 2.8
const T: float = 0.2

const ROOMS: Dictionary = {
	&"bridge": ["Мостик", Rect2(-5.0, -16.0, 10.0, 8.0)],
	&"corridor": ["Коридор", Rect2(-1.3, -8.0, 2.6, 24.0)],
	&"quarters": ["Жилой отсек", Rect2(-9.0, -6.0, 7.7, 8.0)],
	&"food_storage": ["Склад еды", Rect2(1.3, -6.0, 6.7, 6.0)],
	&"airlock": ["Шлюз", Rect2(1.3, 1.0, 5.7, 6.0)],
	&"electrical": ["Электрощитовая", Rect2(-6.0, 6.0, 4.7, 7.0)],
	&"armory": ["Оружейная", Rect2(1.3, 9.0, 4.7, 6.0)],
}

var _mat_floor: StandardMaterial3D
var _mat_wall: StandardMaterial3D
var _mat_ceiling: StandardMaterial3D
var _mat_furniture: StandardMaterial3D
var _mat_strip: StandardMaterial3D
var _mat_panel_light: StandardMaterial3D
var _mat_emergency: StandardMaterial3D
var _main_lights: Array[OmniLight3D] = []
var _red_lights: Array[OmniLight3D] = []
var _env: Environment
var _mode: StringName = &"normal"
var _time := 0.0
var _anchors: Dictionary = {}
var _current_room: StringName = &""


func _ready() -> void:
	name = "FallbackShip"
	add_to_group(&"ship_interior")
	GameState.ship = self
	_make_materials()
	_build_environment()
	_build_geometry()
	_build_lights()
	_build_anchors()
	_build_zones()
	Events.lighting_mode_changed.connect(_on_lighting_mode_changed)
	Events.space_view_mode_changed.connect(_on_space_view_mode_changed)
	_apply_mode(&"normal")


func _exit_tree() -> void:
	if GameState.ship == self:
		GameState.ship = null


# --- contract API ---------------------------------------------------------------

func get_anchor(id: StringName) -> Node3D:
	return _anchors.get(id) as Node3D


func get_anchors(group: StringName) -> Array[Node3D]:
	var out: Array[Node3D] = []
	for n: Node3D in _anchors.values():
		if n.is_in_group(group):
			out.append(n)
	return out


# --- lighting --------------------------------------------------------------------

func _on_lighting_mode_changed(mode: StringName) -> void:
	_apply_mode(mode)
	if mode == &"blackout":
		for sp in get_anchors(&"spark_point"):
			VFX.spawn(&"spark_shower", sp.global_position, -sp.global_basis.z)


func _on_space_view_mode_changed(mode: StringName) -> void:
	if _env:
		_env.sky_rotation = Vector3(0.0, 0.6 if mode == &"orbit" else 0.0, 0.0)


func _apply_mode(mode: StringName) -> void:
	_mode = mode
	var main_energy := 1.0
	var strip := 1.6
	var panel := 2.2
	match mode:
		&"alarm":
			main_energy = 0.55
			strip = 0.8
			panel = 1.0
		&"blackout":
			main_energy = 0.0
			strip = 0.0
			panel = 0.0
		&"restored":
			main_energy = 0.8
			strip = 1.2
			panel = 1.7
	for l in _main_lights:
		l.visible = main_energy > 0.0
		l.light_energy = 1.15 * main_energy
	_mat_strip.emission_energy_multiplier = strip
	_mat_panel_light.emission_energy_multiplier = panel
	if _env:
		_env.ambient_light_energy = 0.04 if mode == &"blackout" else 0.35
	set_process(mode != &"normal")
	if mode == &"normal":
		for r in _red_lights:
			r.visible = false
		_mat_emergency.emission_energy_multiplier = 0.15


func _process(delta: float) -> void:
	_time += delta
	var pulse := 0.5 + 0.5 * sin(_time * (3.2 if _mode == &"blackout" else 1.6))
	var strength := 1.0
	match _mode:
		&"restored":
			strength = 0.35
		&"alarm":
			strength = 0.8
	for r in _red_lights:
		r.visible = true
		r.light_energy = (0.35 + 1.1 * pulse) * strength
	_mat_emergency.emission_energy_multiplier = (0.5 + 3.5 * pulse) * strength


# --- building ----------------------------------------------------------------------

func _make_materials() -> void:
	var tex := _panel_texture()
	_mat_floor = _tri_mat(Color(0.2, 0.21, 0.23), 0.55, 0.5, tex, 0.7)
	_mat_wall = _tri_mat(Color(0.62, 0.65, 0.7), 0.15, 0.62, tex, 0.55)
	_mat_ceiling = _tri_mat(Color(0.25, 0.26, 0.28), 0.3, 0.7, tex, 0.8)
	_mat_furniture = _tri_mat(Color(0.33, 0.36, 0.4), 0.5, 0.45, tex, 1.6)
	_mat_strip = StandardMaterial3D.new()
	_mat_strip.albedo_color = Color(0.1, 0.4, 0.6)
	_mat_strip.emission_enabled = true
	_mat_strip.emission = Color(0.25, 0.75, 1.0)
	_mat_panel_light = StandardMaterial3D.new()
	_mat_panel_light.albedo_color = Color(0.9, 0.95, 1.0)
	_mat_panel_light.emission_enabled = true
	_mat_panel_light.emission = Color(0.85, 0.92, 1.0)
	_mat_emergency = StandardMaterial3D.new()
	_mat_emergency.albedo_color = Color(0.4, 0.02, 0.02)
	_mat_emergency.emission_enabled = true
	_mat_emergency.emission = Color(1.0, 0.08, 0.05)


func _tri_mat(c: Color, metallic: float, rough: float, tex: Texture2D, scale_k: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.metallic = metallic
	m.roughness = rough
	m.albedo_texture = tex
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE * scale_k
	return m


## Light panel texture with seams and rivets (generated, 128²).
func _panel_texture() -> Texture2D:
	var img := Image.create(128, 128, true, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for y in 128:
		for x in 128:
			var v := 0.9 + rng.randf() * 0.06
			if x < 2 or y < 2:
				v = 0.45
			elif x < 4 or y < 4:
				v = 1.0
			elif (x - 10) * (x - 10) + (y - 10) * (y - 10) < 5 or (x - 118) * (x - 118) + (y - 10) * (y - 10) < 5:
				v = 0.6
			img.set_pixel(x, y, Color(v, v, v))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _box(size: Vector3, pos: Vector3, mat: Material, collide: bool = true, parent: Node3D = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	(parent if parent else self).add_child(mi)
	if collide:
		var body := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = size
		cs.shape = bs
		body.add_child(cs)
		mi.add_child(body)
	return mi


## Wall along X (z fixed) from x0 to x1, optionally with gaps [[a, b], ...].
func _wall_x(z: float, x0: float, x1: float, gaps: Array = [], h: float = H) -> void:
	var cuts: Array[float] = [x0]
	for g: Array in gaps:
		cuts.append(float(g[0]))
		cuts.append(float(g[1]))
	cuts.append(x1)
	for i in range(0, cuts.size(), 2):
		var a := cuts[i]
		var b := cuts[i + 1]
		if b - a > 0.01:
			_box(Vector3(b - a, h, T), Vector3((a + b) * 0.5, h * 0.5, z), _mat_wall)
	# Lintels above gaps (doors 2.3 m high).
	for g: Array in gaps:
		var a2 := float(g[0])
		var b2 := float(g[1])
		_box(Vector3(b2 - a2, h - 2.3, T), Vector3((a2 + b2) * 0.5, 2.3 + (h - 2.3) * 0.5, z), _mat_wall)


func _wall_z(x: float, z0: float, z1: float, gaps: Array = [], h: float = H) -> void:
	var cuts: Array[float] = [z0]
	for g: Array in gaps:
		cuts.append(float(g[0]))
		cuts.append(float(g[1]))
	cuts.append(z1)
	for i in range(0, cuts.size(), 2):
		var a := cuts[i]
		var b := cuts[i + 1]
		if b - a > 0.01:
			_box(Vector3(T, h, b - a), Vector3(x, h * 0.5, (a + b) * 0.5), _mat_wall)
	for g: Array in gaps:
		var a2 := float(g[0])
		var b2 := float(g[1])
		_box(Vector3(T, h - 2.3, b2 - a2), Vector3(x, 2.3 + (h - 2.3) * 0.5, (a2 + b2) * 0.5), _mat_wall)


func _build_geometry() -> void:
	for id: StringName in ROOMS:
		var r: Rect2 = ROOMS[id][1]
		var c := r.get_center()
		_box(Vector3(r.size.x, T, r.size.y), Vector3(c.x, -T * 0.5, c.y), _mat_floor)
		_box(Vector3(r.size.x, T, r.size.y), Vector3(c.x, H + T * 0.5, c.y), _mat_ceiling)
		# Ceiling light panels
		var n := maxi(1, int(r.size.y / 4.0)) if id == &"corridor" else 1
		for k in n:
			var z := r.position.y + (k + 0.5) * r.size.y / n
			_box(Vector3(minf(r.size.x * 0.5, 1.6), 0.04, 0.5), Vector3(c.x, H - 0.02, z), _mat_panel_light, false)
	# Bridge: big window in the front wall.
	_box(Vector3(10.0, 0.9, T), Vector3(0.0, 0.45, -16.0), _mat_wall)
	_box(Vector3(10.0, 0.4, T), Vector3(0.0, 2.6, -16.0), _mat_wall)
	_box(Vector3(1.5, 1.5, T), Vector3(-4.25, 1.65, -16.0), _mat_wall)
	_box(Vector3(1.5, 1.5, T), Vector3(4.25, 1.65, -16.0), _mat_wall)
	var glass := StaticBody3D.new()
	var gcs := CollisionShape3D.new()
	var gbs := BoxShape3D.new()
	gbs.size = Vector3(7.0, 1.5, T)
	gcs.shape = gbs
	glass.add_child(gcs)
	glass.position = Vector3(0.0, 1.65, -16.0)
	add_child(glass)
	_wall_z(-5.0, -16.0, -8.0)
	_wall_z(5.0, -16.0, -8.0)
	_wall_x(-8.0, -5.0, 5.0, [[-1.3, 1.3]])
	# Corridor with doorways.
	_wall_z(-1.3, -8.0, 16.0, [[-3.0, -1.0], [8.5, 10.5]])
	_wall_z(1.3, -8.0, 16.0, [[-4.0, -2.0], [3.0, 5.0], [11.0, 13.0]])
	_wall_x(16.0, -1.3, 1.3)
	# Side rooms.
	_wall_x(-6.0, -9.0, -1.3)
	_wall_x(2.0, -9.0, -1.3)
	_wall_z(-9.0, -6.0, 2.0)
	_wall_x(-6.0, 1.3, 8.0)
	_wall_x(0.0, 1.3, 8.0)
	_wall_z(8.0, -6.0, 0.0)
	_wall_x(1.0, 1.3, 7.0)
	_wall_x(7.0, 1.3, 7.0)
	_wall_z(7.0, 1.0, 7.0)
	_wall_x(6.0, -6.0, -1.3)
	_wall_x(13.0, -6.0, -1.3)
	_wall_z(-6.0, 6.0, 13.0)
	_wall_x(9.0, 1.3, 6.0)
	_wall_x(15.0, 1.3, 6.0)
	_wall_z(6.0, 9.0, 15.0)
	# Glowing floor strips along the corridor.
	_box(Vector3(0.05, 0.03, 24.0), Vector3(-1.17, 0.015, 4.0), _mat_strip, false)
	_box(Vector3(0.05, 0.03, 24.0), Vector3(1.17, 0.015, 4.0), _mat_strip, false)
	# Furniture: quarters table + bunks, storage shelves, bridge side table,
	# corridor wall shelves, armory pedestal, electrical bench.
	_box(Vector3(2.2, 0.75, 1.3), Vector3(-5.4, 0.375, -1.95), _mat_furniture)
	_box(Vector3(2.0, 0.5, 0.9), Vector3(-7.9, 0.25, -4.9), _mat_furniture)
	_box(Vector3(2.0, 0.5, 0.9), Vector3(-7.9, 0.25, 0.9), _mat_furniture)
	_box(Vector3(0.7, 0.9, 3.6), Vector3(7.35, 0.45, -3.2), _mat_furniture)
	_box(Vector3(0.7, 0.06, 3.6), Vector3(7.35, 1.8, -3.2), _mat_furniture)
	_box(Vector3(1.0, 0.75, 0.6), Vector3(-4.2, 0.375, -9.0), _mat_furniture)
	_box(Vector3(0.3, 0.06, 0.8), Vector3(-1.05, 0.97, 4.0), _mat_furniture)
	_box(Vector3(0.3, 0.06, 0.8), Vector3(1.05, 0.97, 7.5), _mat_furniture)
	_box(Vector3(0.8, 0.98, 0.8), Vector3(5.3, 0.49, 12.0), _mat_furniture)
	_box(Vector3(1.6, 0.06, 0.5), Vector3(5.6, 1.5, 10.2), _mat_furniture)
	_box(Vector3(1.4, 0.78, 0.6), Vector3(2.2, 0.39, 14.3), _mat_furniture)
	_box(Vector3(1.4, 0.78, 0.6), Vector3(-2.2, 0.39, 12.3), _mat_furniture)
	# A low step in the corridor (tests step climbing).
	_box(Vector3(2.6, 0.18, 1.2), Vector3(0.0, 0.09, 14.8), _mat_floor)
	# Devices (front = +Z of the device node faces the player).
	_device(&"console", &"console_nav", Vector3(-2.4, 0.0, -14.5), 0.0)
	_device(&"console", &"console_scanner", Vector3(2.4, 0.0, -14.5), 0.0)
	_device(&"panel", &"panel_airlock", Vector3(6.75, 0.0, 4.0), -90.0)
	_device(&"breaker", &"breaker_panel", Vector3(-5.75, 0.0, 9.5), 90.0)


func _device(kind: StringName, group: StringName, pos: Vector3, yaw_deg: float) -> void:
	var d := GPFallbackDevice.new()
	d.kind = kind
	d.name = String(group).to_pascal_case()
	d.position = pos
	d.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
	add_child(d)
	d.add_to_group(group)


func _build_lights() -> void:
	for id: StringName in ROOMS:
		var r: Rect2 = ROOMS[id][1]
		var c := r.get_center()
		var count := 3 if id == &"corridor" else 1
		for k in count:
			var z := r.position.y + (k + 0.5) * r.size.y / count
			var l := OmniLight3D.new()
			l.position = Vector3(c.x, H - 0.35, z)
			l.light_color = Color(0.86, 0.92, 1.0)
			l.omni_range = maxf(r.size.x, r.size.y / count) * 0.95 + 2.0
			l.omni_attenuation = 0.9
			l.light_energy = 1.15
			l.shadow_enabled = false
			add_child(l)
			_main_lights.append(l)
		var red := OmniLight3D.new()
		red.position = Vector3(r.position.x + 0.4, H - 0.3, r.position.y + 0.4)
		red.light_color = Color(1.0, 0.12, 0.08)
		red.omni_range = maxf(r.size.x, r.size.y) * 0.9
		red.light_energy = 0.0
		red.visible = false
		add_child(red)
		_red_lights.append(red)
		_box(Vector3(0.25, 0.12, 0.12), red.position + Vector3(0.0, 0.1, 0.0), _mat_emergency, false)


func _build_environment() -> void:
	var we := WorldEnvironment.new()
	we.name = "FallbackEnvironment"
	_env = Environment.new()
	_env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_mat := load("res://resources/sky/space_sky_material.tres") as Material
	if sky_mat:
		sky.sky_material = sky_mat
	_env.sky = sky
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.ambient_light_color = Color(0.42, 0.46, 0.55)
	_env.ambient_light_energy = 0.35
	_env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	_env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	_env.tonemap_white = 6.0
	_env.glow_enabled = true
	_env.glow_intensity = 0.7
	_env.glow_bloom = 0.05
	_env.glow_hdr_threshold = 1.1
	we.environment = _env
	we.add_to_group(&"quality_environment")
	add_child(we)


func _marker(id: String, pos: Vector3, yaw_deg: float, groups: Array[StringName]) -> Marker3D:
	var m := Marker3D.new()
	m.name = id
	m.position = pos
	m.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
	add_child(m)
	for g in groups:
		m.add_to_group(g)
	_anchors[StringName(id)] = m
	return m


func _build_anchors() -> void:
	var a: Array[StringName] = [&"anchor"]
	_marker("Anchor_PlayerSpawn", Vector3(0.0, 0.0, -10.5), 0.0, a)
	_marker("Anchor_NavConsole", Vector3(-2.4, 0.0, -13.6), 0.0, a)
	_marker("Anchor_ScannerConsole", Vector3(2.4, 0.0, -13.6), 0.0, a)
	_marker("Anchor_AirlockPanel", Vector3(6.0, 0.0, 4.0), -90.0, a)
	_marker("Anchor_Breaker", Vector3(-5.0, 0.0, 9.5), 90.0, a)
	_marker("Anchor_WeaponPickup", Vector3(5.3, 1.06, 12.0), -90.0, a)
	var food: Array[Vector3] = [
		Vector3(-6.0, 0.75, -2.3), Vector3(-5.0, 0.75, -2.3), Vector3(-5.7, 0.75, -1.55), Vector3(-4.7, 0.75, -1.6),
		Vector3(7.35, 0.9, -4.4), Vector3(7.35, 0.9, -3.2), Vector3(7.35, 0.9, -2.0),
		Vector3(-4.2, 0.75, -9.0), Vector3(-1.05, 1.0, 4.0), Vector3(1.05, 1.0, 7.5),
		Vector3(2.2, 0.78, 14.3), Vector3(-2.2, 0.78, 12.3),
	]
	var fg: Array[StringName] = [&"food_spawn"]
	for i in food.size():
		_marker("Anchor_Food_%02d" % (i + 1), food[i], 0.0, fg)
	var eg: Array[StringName] = [&"enemy_spawn"]
	var enemy: Array[Vector3] = [
		Vector3(0.0, 1.7, 15.0), Vector3(0.0, 1.8, -2.0), Vector3(-8.0, 1.6, -3.0), Vector3(7.0, 1.6, -5.0),
		Vector3(6.0, 1.7, 2.0), Vector3(-5.0, 1.6, 12.0), Vector3(5.0, 1.8, 14.0), Vector3(4.0, 1.9, -15.0),
		Vector3(-4.0, 1.9, -15.0), Vector3(0.0, 1.7, 7.0),
	]
	for i in enemy.size():
		_marker("EnemySpawn_%02d" % (i + 1), enemy[i], 0.0, eg)
	var sg: Array[StringName] = [&"spark_point"]
	var sparks: Array[Vector3] = [
		Vector3(-4.8, 2.4, -12.0), Vector3(4.8, 2.4, -12.0), Vector3(-1.2, 2.5, 2.0),
		Vector3(1.2, 2.5, 9.0), Vector3(-5.8, 2.0, 8.0), Vector3(6.8, 2.2, 3.0),
	]
	for i in sparks.size():
		_marker("SparkPoint_%02d" % (i + 1), sparks[i], 0.0, sg)


func _build_zones() -> void:
	for id: StringName in ROOMS:
		var r: Rect2 = ROOMS[id][1]
		var area := Area3D.new()
		area.name = "Zone_" + String(id)
		area.collision_layer = 1 << 6
		area.collision_mask = 1 << 1
		area.monitorable = false
		area.set_meta(&"room_id", id)
		area.set_meta(&"room_name", String(ROOMS[id][0]))
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		var shrink := 0.0 if id == &"corridor" else 0.05
		bs.size = Vector3(r.size.x - shrink, H, r.size.y - shrink)
		cs.shape = bs
		area.add_child(cs)
		var c := r.get_center()
		area.position = Vector3(c.x, H * 0.5, c.y)
		add_child(area)
		area.add_to_group(&"room_zone")
		area.body_entered.connect(_on_zone_body_entered.bind(id))


func _on_zone_body_entered(body: Node3D, id: StringName) -> void:
	if body.is_in_group(&"player") and id != _current_room:
		_current_room = id
		Events.player_room_changed.emit(id, String(ROOMS[id][0]))
