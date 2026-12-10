class_name GPFallbackBlaster
extends Node3D
## Procedural stand-in for res://scenes/props/weapons/blaster.tscn (used only
## when the Interior prop is missing). Same contract: barrel along -Z, grip
## down, children Muzzle / Grip / EnergyCell, methods set_glow(),
## play_muzzle_flash(), set_heat().

var _coil_mat: StandardMaterial3D
var _cell_mat: StandardMaterial3D
var _barrel_mat: StandardMaterial3D
var _flash_light: OmniLight3D
var _flash_quads: Node3D
var _flash_mat: StandardMaterial3D
var _flash_time := 0.0
var _glow := 1.0
var _heat := 0.0


func _ready() -> void:
	if get_child_count() == 0:
		_build()
	set_process(false)


func set_glow(intensity: float) -> void:
	_glow = clampf(intensity, 0.0, 1.0)
	if _coil_mat:
		_coil_mat.emission_energy_multiplier = 0.15 + 4.0 * _glow
		_cell_mat.emission_energy_multiplier = 0.1 + 2.5 * _glow


func set_heat(t: float) -> void:
	_heat = clampf(t, 0.0, 1.0)
	if _barrel_mat:
		_barrel_mat.emission = Color(1.0, 0.32, 0.08) * _heat
		_barrel_mat.emission_energy_multiplier = 0.2 + 2.6 * _heat


func play_muzzle_flash() -> void:
	if _flash_light == null:
		return
	_flash_time = 0.06
	_flash_light.visible = true
	_flash_light.light_energy = 2.4
	_flash_quads.visible = true
	_flash_quads.rotation.z = randf() * TAU
	_flash_quads.scale = Vector3.ONE * randf_range(0.8, 1.25)
	set_process(true)


func _process(delta: float) -> void:
	_flash_time -= delta
	if _flash_time <= 0.0:
		_flash_light.visible = false
		_flash_quads.visible = false
		set_process(false)
	else:
		var k := _flash_time / 0.06
		_flash_light.light_energy = 2.4 * k
		_flash_mat.albedo_color.a = k


func _mat(color: Color, metallic: float, roughness: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.metallic = metallic
	m.roughness = roughness
	return m


func _box(size: Vector3, pos: Vector3, mat: Material, parent: Node3D = null, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	(parent if parent else self).add_child(mi)
	return mi


func _cyl(r_top: float, r_bottom: float, length: float, pos: Vector3, mat: Material, segments: int = 16) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r_top
	cm.bottom_radius = r_bottom
	cm.height = length
	cm.radial_segments = segments
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = Vector3(90.0, 0.0, 0.0) # cylinder Y -> -Z/+Z
	add_child(mi)
	return mi


func _build() -> void:
	var white := _mat(Color(0.8, 0.82, 0.85), 0.35, 0.32)
	var dark := _mat(Color(0.07, 0.075, 0.085), 0.75, 0.38)
	var accent := _mat(Color(0.95, 0.42, 0.08), 0.1, 0.4)
	_barrel_mat = _mat(Color(0.12, 0.12, 0.13), 0.85, 0.3)
	_barrel_mat.emission_enabled = true
	_coil_mat = _mat(Color(0.15, 0.55, 0.75), 0.2, 0.3)
	_coil_mat.emission_enabled = true
	_coil_mat.emission = Color(0.3, 0.85, 1.0)
	_cell_mat = _mat(Color(0.1, 0.3, 0.4), 0.2, 0.3)
	_cell_mat.emission_enabled = true
	_cell_mat.emission = Color(0.3, 0.9, 1.0)

	# Receiver & shroud
	_box(Vector3(0.058, 0.08, 0.25), Vector3(0, 0.02, -0.01), white)
	_box(Vector3(0.062, 0.022, 0.21), Vector3(0, 0.07, -0.03), dark)
	_box(Vector3(0.064, 0.012, 0.16), Vector3(0, -0.006, -0.03), accent)
	_box(Vector3(0.05, 0.05, 0.04), Vector3(0, 0.03, 0.125), dark)
	_box(Vector3(0.018, 0.022, 0.03), Vector3(0, 0.09, 0.06), dark)
	_box(Vector3(0.018, 0.018, 0.02), Vector3(0, 0.088, -0.1), dark)
	# Barrel, coils, muzzle brake
	_cyl(0.015, 0.015, 0.17, Vector3(0, 0.03, -0.2), _barrel_mat)
	for i in 3:
		var t := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.017
		tm.outer_radius = 0.029
		tm.rings = 16
		tm.ring_segments = 8
		t.mesh = tm
		t.material_override = _coil_mat
		t.position = Vector3(0, 0.03, -0.155 - 0.038 * i)
		t.rotation_degrees = Vector3(90, 0, 0)
		add_child(t)
	_cyl(0.022, 0.02, 0.045, Vector3(0, 0.03, -0.285), dark)
	# Grip & trigger guard
	_box(Vector3(0.04, 0.125, 0.052), Vector3(0, -0.07, 0.075), dark, null, Vector3(-16, 0, 0))
	_box(Vector3(0.012, 0.012, 0.07), Vector3(0, -0.055, 0.015), dark)
	_box(Vector3(0.008, 0.03, 0.012), Vector3(0, -0.035, 0.02), accent)
	# Energy cell (removable, rest transform = inserted)
	var cell := Node3D.new()
	cell.name = "EnergyCell"
	cell.position = Vector3(0, -0.045, -0.065)
	add_child(cell)
	_box(Vector3(0.036, 0.05, 0.075), Vector3.ZERO, dark, cell)
	_box(Vector3(0.038, 0.012, 0.06), Vector3(0, -0.005, 0), _cell_mat, cell)

	var muzzle := Marker3D.new()
	muzzle.name = "Muzzle"
	muzzle.position = Vector3(0, 0.03, -0.31)
	add_child(muzzle)
	var grip := Marker3D.new()
	grip.name = "Grip"
	grip.position = Vector3(0, -0.07, 0.075)
	add_child(grip)

	# Muzzle flash: short-lived light + two crossed additive quads.
	_flash_light = OmniLight3D.new()
	_flash_light.light_color = Color(0.45, 0.9, 1.0)
	_flash_light.omni_range = 3.5
	_flash_light.light_energy = 0.0
	_flash_light.visible = false
	_flash_light.shadow_enabled = false
	muzzle.add_child(_flash_light)
	_flash_mat = StandardMaterial3D.new()
	_flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_flash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_flash_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_flash_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_flash_mat.no_depth_test = false
	_flash_mat.albedo_color = Color(0.6, 0.95, 1.0, 1.0)
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 1))
	grad.set_color(1, Color(0.2, 0.7, 1.0, 0))
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(0.5, 0.0)
	tex.width = 64
	tex.height = 64
	_flash_mat.albedo_texture = tex
	_flash_quads = Node3D.new()
	_flash_quads.visible = false
	muzzle.add_child(_flash_quads)
	for k in 3:
		var q := MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(0.12, 0.12) if k == 0 else Vector2(0.06, 0.2)
		q.mesh = qm
		q.material_override = _flash_mat
		q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if k == 1:
			q.rotation_degrees = Vector3(0, 90, 0)
			q.position = Vector3(0, 0, -0.06)
		elif k == 2:
			q.rotation_degrees = Vector3(90, 0, 0)
			q.position = Vector3(0, 0, -0.06)
		_flash_quads.add_child(q)
	set_glow(_glow)
	set_heat(0.0)
