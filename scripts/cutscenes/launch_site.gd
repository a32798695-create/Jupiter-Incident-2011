class_name AILaunchSite
extends Node3D
## Procedural cosmodrome for the launch cutscene: elevated pad with a flame
## trench and deflector, launch mount, lattice umbilical tower with swinging
## service arms, floodlight masts with flares/spots, fuel farm, buildings,
## textured ground and a ring of hill silhouettes. Rocket stands at the origin,
## its base at ROCKET_BASE_Y.

const PAD_TOP := 6.0
const ROCKET_BASE_Y := 7.6
const TOWER_X := -13.5
const TOWER_HALF := 3.5
const TOWER_TOP := 64.0
const GROUND_SHADER := preload("res://shaders/cutscenes/ground.gdshader")

var arms: Array[Node3D] = []
var _arm_open: Array[float] = []
var _beacons: Array[MeshInstance3D] = []
var _lamp_flares: Array[MeshInstance3D] = []
var _ground_mat: ShaderMaterial
var trench_light: OmniLight3D
var _t: float = 0.0


func build() -> void:
	_build_ground()
	_build_hills()
	_build_pad()
	_build_tower()
	_build_floodlights()
	_build_fuel_farm()
	_build_buildings()


func _process(delta: float) -> void:
	_t += delta
	var blink := 1.0 if fmod(_t, 1.6) < 0.18 else 0.0
	for b in _beacons:
		AICineUtil.set_flare(b, blink * 1.6)


## Swing the service arms away (k: 0 = attached, 1 = fully retracted).
func set_arms(k_per_arm: Array[float]) -> void:
	for i in arms.size():
		var k := AICineUtil.smoother(k_per_arm[i] if i < k_per_arm.size() else 0.0)
		arms[i].rotation_degrees.y = -78.0 * k


## Ignition scorch + trench glow (0..1).
func set_burn(v: float) -> void:
	_ground_mat.set_shader_parameter(&"scorch", clampf(v, 0.0, 1.0))
	trench_light.light_energy = 14.0 * v
	trench_light.visible = v > 0.01


func _build_ground() -> void:
	var pm := PlaneMesh.new()
	pm.size = Vector2(9000, 9000)
	_ground_mat = ShaderMaterial.new()
	_ground_mat.shader = GROUND_SHADER
	_ground_mat.set_shader_parameter(&"noise_tex", AICineUtil.noise())
	var g := AICineUtil.add_mesh(self, pm, Vector3.ZERO, _ground_mat)
	g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	g.name = "Ground"


func _build_hills() -> void:
	var noise := FastNoiseLite.new()
	noise.seed = 77
	noise.frequency = 2.2
	noise.fractal_octaves = 4
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var seg := 160
	for ring in 2:
		var radius := 2300.0 + ring * 900.0
		var hmul := 1.0 + ring * 1.6
		for i in seg:
			var a0 := TAU * i / seg
			var a1 := TAU * (i + 1) / seg
			var h0 := (60.0 + 200.0 * maxf(0.0, noise.get_noise_2d(cos(a0) + ring * 7.0, sin(a0)) + 0.35)) * hmul
			var h1 := (60.0 + 200.0 * maxf(0.0, noise.get_noise_2d(cos(a1) + ring * 7.0, sin(a1)) + 0.35)) * hmul
			var p0 := Vector3(cos(a0) * radius, -5.0, sin(a0) * radius)
			var p1 := Vector3(cos(a1) * radius, -5.0, sin(a1) * radius)
			var q0 := Vector3(cos(a0) * (radius + 300.0), h0, sin(a0) * (radius + 300.0))
			var q1 := Vector3(cos(a1) * (radius + 300.0), h1, sin(a1) * (radius + 300.0))
			st.add_vertex(p0)
			st.add_vertex(q0)
			st.add_vertex(p1)
			st.add_vertex(p1)
			st.add_vertex(q0)
			st.add_vertex(q1)
	st.generate_normals()
	var mesh := st.commit()
	var m := AICineUtil.mat(Color(0.11, 0.105, 0.12), 1.0)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	var hills := AICineUtil.add_mesh(self, mesh, Vector3.ZERO, m, Vector3.ZERO, false)
	hills.name = "Hills"


func _build_pad() -> void:
	var concrete := AICineUtil.mat(Color(0.48, 0.47, 0.45), 0.92)
	var dark := AICineUtil.mat(Color(0.16, 0.15, 0.15), 0.95)
	var steel := AICineUtil.mat(Color(0.3, 0.3, 0.32), 0.55, 0.6)
	# Two deck blocks flank the flame trench (trench runs along Z).
	AICineUtil.box(self, Vector3(16, PAD_TOP, 46), Vector3(-14, PAD_TOP * 0.5, 0), concrete)
	AICineUtil.box(self, Vector3(16, PAD_TOP, 46), Vector3(14, PAD_TOP * 0.5, 0), concrete)
	# Sloped aprons.
	AICineUtil.box(self, Vector3(16, 0.8, 22), Vector3(-14, 2.6, 30.5), concrete, Vector3(-16, 0, 0))
	AICineUtil.box(self, Vector3(16, 0.8, 22), Vector3(14, 2.6, -30.5), concrete, Vector3(16, 0, 0))
	# Trench floor + deflector ridge.
	AICineUtil.box(self, Vector3(12, 0.4, 62), Vector3(0, 0.2, 0), dark)
	AICineUtil.box(self, Vector3(11.6, 4.2, 4.2), Vector3(0, 1.2, 0), steel, Vector3(45, 0, 0))
	# Launch mount: two girders across the trench + hold-down posts.
	AICineUtil.box(self, Vector3(14, 1.6, 1.8), Vector3(0, ROCKET_BASE_Y - 0.8, 3.6), steel)
	AICineUtil.box(self, Vector3(14, 1.6, 1.8), Vector3(0, ROCKET_BASE_Y - 0.8, -3.6), steel)
	for x in [-3.2, 3.2]:
		for z in [-3.6, 3.6]:
			AICineUtil.box(self, Vector3(0.9, 1.4, 0.9), Vector3(x, ROCKET_BASE_Y + 0.1, z), dark)
	# Railings along the trench edges.
	var rail := PackedVector3Array()
	for side in [-6.2, 6.2]:
		rail.append(Vector3(side, PAD_TOP + 1.1, -22.0))
		rail.append(Vector3(side, PAD_TOP + 1.1, 22.0))
		for i in 12:
			var z := -22.0 + i * 4.0
			rail.append(Vector3(side, PAD_TOP, z))
			rail.append(Vector3(side, PAD_TOP + 1.1, z))
	AICineUtil.beams(self, rail, 0.08, AICineUtil.mat(Color(0.85, 0.7, 0.1), 0.6))
	trench_light = OmniLight3D.new()
	trench_light.light_color = Color(1.0, 0.55, 0.22)
	trench_light.omni_range = 70.0
	trench_light.position = Vector3(0, 2.5, 0)
	trench_light.visible = false
	add_child(trench_light)


func _build_tower() -> void:
	var red := AICineUtil.mat(Color(0.52, 0.17, 0.09), 0.62, 0.35)
	var grey := AICineUtil.mat(Color(0.42, 0.42, 0.44), 0.7, 0.3)
	var segs := PackedVector3Array()
	var widths := PackedFloat32Array()
	var x0 := TOWER_X - TOWER_HALF
	var x1 := TOWER_X + TOWER_HALF
	var z0 := -TOWER_HALF
	var z1 := TOWER_HALF
	var corners: Array[Vector2] = [Vector2(x0, z0), Vector2(x1, z0), Vector2(x1, z1), Vector2(x0, z1)]
	for c in corners:
		segs.append(Vector3(c.x, PAD_TOP, c.y))
		segs.append(Vector3(c.x, TOWER_TOP, c.y))
		widths.append(0.6)
	var level := 4.0
	var y := PAD_TOP
	while y < TOWER_TOP - 0.1:
		var y2 := minf(y + level, TOWER_TOP)
		for i in 4:
			var a := corners[i]
			var b := corners[(i + 1) % 4]
			segs.append(Vector3(a.x, y2, a.y))
			segs.append(Vector3(b.x, y2, b.y))
			widths.append(0.32)
			segs.append(Vector3(a.x, y, a.y))
			segs.append(Vector3(b.x, y2, b.y))
			widths.append(0.2)
			segs.append(Vector3(b.x, y, b.y))
			segs.append(Vector3(a.x, y2, a.y))
			widths.append(0.2)
		y = y2
	AICineUtil.beams(self, segs, 0.3, red, widths)
	# Decks every 8 m and the cap.
	var deck_y := PAD_TOP + 8.0
	while deck_y < TOWER_TOP:
		AICineUtil.box(self, Vector3(TOWER_HALF * 2.0 + 0.6, 0.22, TOWER_HALF * 2.0 + 0.6), Vector3(TOWER_X, deck_y, 0), grey)
		deck_y += 8.0
	AICineUtil.box(self, Vector3(8.4, 1.2, 8.4), Vector3(TOWER_X, TOWER_TOP + 0.6, 0), grey)
	AICineUtil.cylinder(self, 0.22, 12.0, Vector3(TOWER_X, TOWER_TOP + 7.2, 0), grey, Vector3.ZERO, 8)
	var beacon := AICineUtil.flare(self, Vector3(TOWER_X, TOWER_TOP + 13.4, 0), 5.0, Color(1.0, 0.12, 0.08), 0.0)
	_beacons.append(beacon)
	# Elevator shaft (solid box inside the lattice for silhouette mass).
	AICineUtil.box(self, Vector3(2.6, TOWER_TOP - PAD_TOP, 2.6), Vector3(TOWER_X - 0.8, (TOWER_TOP + PAD_TOP) * 0.5, -0.6), AICineUtil.mat(Color(0.33, 0.32, 0.33), 0.8))
	# Service arms: pivot on the tower face, truss toward the rocket (+X).
	var arm_mat := AICineUtil.mat(Color(0.5, 0.5, 0.52), 0.55, 0.45)
	for spec: Array in [[21.0, 8.4, false], [33.0, 9.3, false], [43.5, 10.1, true]]:
		var pivot := Node3D.new()
		pivot.position = Vector3(x1, float(spec[0]), z1 - 0.4)
		add_child(pivot)
		var length: float = spec[1]
		var tr := PackedVector3Array()
		var w := 1.7
		for side in [0.0, -w]:
			tr.append(Vector3(0, 0, side))
			tr.append(Vector3(length, 0, side))
			tr.append(Vector3(0, 1.4, side))
			tr.append(Vector3(length - 0.4, 1.4, side))
			var n := int(length / 1.4)
			for i in n:
				var xa := i * length / n
				var xb := (i + 1) * length / n
				tr.append(Vector3(xa, 0, side))
				tr.append(Vector3(xb, 1.4, side))
		for i in int(length / 2.0) + 1:
			var xx := minf(i * 2.0, length)
			tr.append(Vector3(xx, 0, 0))
			tr.append(Vector3(xx, 0, -w))
		AICineUtil.beams(pivot, tr, 0.16, arm_mat)
		AICineUtil.box(pivot, Vector3(length, 0.12, w), Vector3(length * 0.5, 0.05, -w * 0.5), AICineUtil.mat(Color(0.25, 0.25, 0.27), 0.8))
		if bool(spec[2]):
			AICineUtil.box(pivot, Vector3(2.4, 2.6, 2.6), Vector3(length - 0.6, 1.3, -w * 0.5), AICineUtil.mat(Color(0.86, 0.86, 0.84), 0.6))
		arms.append(pivot)
		_arm_open.append(0.0)


func _build_floodlights() -> void:
	var pole := AICineUtil.mat(Color(0.35, 0.35, 0.37), 0.7, 0.4)
	var lamp := AICineUtil.glow_mat(Color(1.0, 0.93, 0.8), 6.0)
	var masts: Array[Vector3] = [Vector3(62, 0, 26), Vector3(-58, 0, 34), Vector3(-36, 0, -56), Vector3(54, 0, -40)]
	var target := Vector3(0, 24, 0)
	var first := true
	for m in masts:
		var h := 34.0
		AICineUtil.cylinder(self, 0.4, h, m + Vector3(0, h * 0.5, 0), pole, Vector3.ZERO, 10)
		var head := Node3D.new()
		head.position = m + Vector3(0, h + 1.2, 0)
		add_child(head)
		head.look_at(target)
		AICineUtil.box(head, Vector3(5.0, 2.8, 0.5), Vector3(0, 0, 0.1), pole)
		for ix in 4:
			for iy in 2:
				AICineUtil.box(head, Vector3(1.0, 1.0, 0.12), Vector3(-1.8 + ix * 1.2, -0.6 + iy * 1.2, -0.22), lamp)
		_lamp_flares.append(AICineUtil.flare(head, Vector3(0, 0, -1.0), 16.0, Color(1.0, 0.9, 0.74), 1.1))
		var spot := SpotLight3D.new()
		spot.light_color = Color(1.0, 0.9, 0.78)
		spot.light_energy = 7.0
		spot.spot_range = 140.0
		spot.spot_angle = 16.0
		spot.spot_attenuation = 0.6
		spot.position = Vector3(0, 0, -0.6)
		head.add_child(spot)
		if first:
			spot.add_to_group(&"quality_shadow_ultra")
			first = false
	# Distant facility lights and red aviation beacons on the horizon.
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	for i in 26:
		var a := rng.randf() * TAU
		var d := rng.randf_range(300.0, 1500.0)
		var p := Vector3(cos(a) * d, rng.randf_range(2.0, 14.0), sin(a) * d)
		var warm := Color(1.0, 0.78, 0.5) if rng.randf() < 0.7 else Color(0.75, 0.85, 1.0)
		AICineUtil.flare(self, p, rng.randf_range(6.0, 14.0), warm, rng.randf_range(0.5, 1.1))
	for i in 5:
		var a := rng.randf() * TAU
		var d := rng.randf_range(500.0, 1200.0)
		_beacons.append(AICineUtil.flare(self, Vector3(cos(a) * d, rng.randf_range(40.0, 90.0), sin(a) * d), 12.0, Color(1.0, 0.1, 0.06), 0.0))


func _build_fuel_farm() -> void:
	var white := AICineUtil.mat(Color(0.82, 0.83, 0.84), 0.45, 0.2)
	var leg := AICineUtil.mat(Color(0.3, 0.3, 0.32), 0.7, 0.4)
	for p: Vector3 in [Vector3(84, 0, -4), Vector3(84, 0, -22)]:
		AICineUtil.sphere(self, 6.5, p + Vector3(0, 9.5, 0), white, 32)
		for k in 6:
			var a := TAU * k / 6.0
			AICineUtil.cylinder(self, 0.35, 6.0, p + Vector3(cos(a) * 5.0, 3.0, sin(a) * 5.0), leg, Vector3.ZERO, 8)
	for i in 3:
		var z := 24.0 + i * 7.0
		AICineUtil.cylinder(self, 2.6, 20.0, Vector3(-66, 3.4, z), white, Vector3(0, 0, 90), 24)
		AICineUtil.box(self, Vector3(1.0, 1.0, 4.0), Vector3(-72, 0.5, z), leg)
		AICineUtil.box(self, Vector3(1.0, 1.0, 4.0), Vector3(-60, 0.5, z), leg)
	var pipe := AICineUtil.mat(Color(0.55, 0.55, 0.56), 0.4, 0.6)
	for z in [24.0, 26.0]:
		AICineUtil.cylinder(self, 0.32, 48.0, Vector3(44, 0.6, z), pipe, Vector3(0, 0, 90), 8)
		AICineUtil.cylinder(self, 0.32, 40.0, Vector3(-40, 0.6, z + 2.0), pipe, Vector3(0, 0, 90), 8)


func _build_buildings() -> void:
	var wall := AICineUtil.mat(Color(0.5, 0.49, 0.47), 0.85)
	var win := AICineUtil.glow_mat(Color(1.0, 0.82, 0.55), 2.2)
	AICineUtil.box(self, Vector3(22, 7, 12), Vector3(-90, 3.5, -70), wall)
	AICineUtil.box(self, Vector3(44, 26, 60), Vector3(190, 13, -210), wall)
	AICineUtil.box(self, Vector3(30, 12, 18), Vector3(-160, 6, 140), wall)
	for i in 6:
		AICineUtil.box(self, Vector3(2.0, 1.1, 0.1), Vector3(-98 + i * 3.2, 4.2, -63.9), win)
	for i in 8:
		AICineUtil.box(self, Vector3(2.4, 1.2, 0.1), Vector3(-172 + i * 3.4, 7.5, 149.1), win)
