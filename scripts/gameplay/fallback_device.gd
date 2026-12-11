class_name GPFallbackDevice
extends Node3D
## Stand-in device prop for the fallback test ship (consoles, airlock panel,
## breaker panel). Implements the Interior duck-typed API (docs §4.4):
## set_screen_state(), set_progress(), set_lever_on(), set_fault().
## Local +Z faces the player.

@export var kind: StringName = &"console" # &"console" | &"panel" | &"breaker"

var _screen_mat: StandardMaterial3D
var _bar_root: Node3D
var _bar_mat: StandardMaterial3D
var _state: StringName = &"idle"
var _progress := 0.0
var _lever_pivot: Node3D
var _led_mats: Array[StandardMaterial3D] = []
var _fault := false
var _lever_on := false
var _time := 0.0
var _spark_timer := 0.0


func _ready() -> void:
	if kind == &"breaker":
		_build_breaker()
	else:
		_build_console()
	set_screen_state(_state)


func set_screen_state(state: StringName) -> void:
	_state = state
	_apply_screen()


func set_progress(t: float) -> void:
	_progress = clampf(t, 0.0, 1.0)
	if _bar_root:
		_bar_root.visible = _state == &"progress" or _state == &"success"
		_bar_root.scale = Vector3(maxf(_progress, 0.001), 1.0, 1.0)


func set_lever_on(on: bool) -> void:
	_lever_on = on
	if _lever_pivot:
		var tw := create_tween()
		tw.tween_property(_lever_pivot, ^"rotation:x", deg_to_rad(-55.0) if on else deg_to_rad(55.0), 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_apply_leds()


func set_fault(active: bool) -> void:
	_fault = active
	_apply_leds()


func _process(delta: float) -> void:
	_time += delta
	if _screen_mat and (_state == &"active" or _state == &"alarm"):
		var p := 0.5 + 0.5 * sin(_time * (6.0 if _state == &"alarm" else 3.0))
		_screen_mat.emission_energy_multiplier = lerpf(0.6, 2.2, p)
	if _fault and not _led_mats.is_empty():
		var on := fmod(_time * 2.6, 1.0) < 0.5
		for m in _led_mats:
			m.emission_energy_multiplier = 3.0 if on else 0.2
		_spark_timer -= delta
		if _spark_timer <= 0.0:
			_spark_timer = randf_range(1.2, 2.6)
			VFX.spawn(&"sparks", global_transform * Vector3(0.0, 1.5, 0.2), global_basis.z)


func _apply_screen() -> void:
	if _screen_mat == null:
		return
	var col := Color(0.12, 0.35, 0.6)
	var energy := 0.8
	match _state:
		&"active":
			col = Color(0.25, 0.85, 1.0)
			energy = 1.6
		&"progress":
			col = Color(1.0, 0.65, 0.15)
			energy = 1.4
		&"success":
			col = Color(0.3, 1.0, 0.5)
			energy = 1.6
		&"alarm":
			col = Color(1.0, 0.15, 0.1)
			energy = 1.8
		&"off":
			col = Color(0.0, 0.0, 0.0)
			energy = 0.0
	_screen_mat.emission = col
	_screen_mat.emission_energy_multiplier = energy
	_screen_mat.albedo_color = col * 0.3
	set_progress(_progress)


func _apply_leds() -> void:
	for m in _led_mats:
		if _fault:
			m.emission = Color(1.0, 0.1, 0.05)
		elif _lever_on:
			m.emission = Color(0.2, 1.0, 0.4)
			m.emission_energy_multiplier = 2.5
		else:
			m.emission = Color(0.5, 0.3, 0.05)
			m.emission_energy_multiplier = 0.8


func _mat(c: Color, metallic: float = 0.4, rough: float = 0.5) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.metallic = metallic
	m.roughness = rough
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


func _collider(size: Vector3, pos: Vector3) -> void:
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	body.add_child(cs)
	body.position = pos
	add_child(body)


func _build_console() -> void:
	var body := _mat(Color(0.22, 0.24, 0.27), 0.6, 0.45)
	var dark := _mat(Color(0.06, 0.07, 0.08), 0.5, 0.5)
	var w := 0.95 if kind == &"console" else 0.7
	var h := 1.0 if kind == &"console" else 1.55
	_box(Vector3(w, h, 0.5), Vector3(0, h * 0.5, 0), body)
	_collider(Vector3(w, h, 0.5), Vector3(0, h * 0.5, 0))
	_screen_mat = StandardMaterial3D.new()
	_screen_mat.emission_enabled = true
	_screen_mat.roughness = 0.2
	var screen_pivot := Node3D.new()
	add_child(screen_pivot)
	if kind == &"console":
		screen_pivot.position = Vector3(0, h + 0.02, 0.05)
		screen_pivot.rotation_degrees = Vector3(-55, 0, 0)
		_box(Vector3(w - 0.05, 0.5, 0.06), Vector3(0, 0.22, 0), dark, screen_pivot)
		_box(Vector3(w - 0.17, 0.38, 0.01), Vector3(0, 0.22, 0.035), _screen_mat, screen_pivot)
	else:
		screen_pivot.position = Vector3(0, 1.2, 0.26)
		_box(Vector3(0.5, 0.36, 0.01), Vector3.ZERO, _screen_mat, screen_pivot)
	_bar_mat = StandardMaterial3D.new()
	_bar_mat.emission_enabled = true
	_bar_mat.emission = Color(1.0, 0.85, 0.3)
	_bar_mat.emission_energy_multiplier = 2.5
	_bar_mat.albedo_color = Color(1, 0.8, 0.3)
	_bar_root = Node3D.new()
	screen_pivot.add_child(_bar_root)
	var bw := w - 0.27
	_bar_root.position = Vector3(-bw * 0.5, 0.08 if kind == &"console" else -0.12, 0.045 if kind == &"console" else 0.012)
	_box(Vector3(bw, 0.04, 0.01), Vector3(bw * 0.5, 0, 0), _bar_mat, _bar_root)


func _build_breaker() -> void:
	var body := _mat(Color(0.3, 0.32, 0.33), 0.55, 0.5)
	var dark := _mat(Color(0.05, 0.05, 0.06), 0.4, 0.6)
	var yellow := _mat(Color(0.9, 0.7, 0.1), 0.1, 0.5)
	_box(Vector3(1.3, 1.9, 0.3), Vector3(0, 0.95 + 0.1, 0), body)
	_collider(Vector3(1.3, 1.9, 0.3), Vector3(0, 1.05, 0))
	_box(Vector3(1.32, 0.06, 0.31), Vector3(0, 1.92, 0), yellow)
	for i in 3:
		_box(Vector3(0.16, 0.34, 0.06), Vector3(-0.42 + i * 0.22, 1.35, 0.17), dark)
		var led := StandardMaterial3D.new()
		led.emission_enabled = true
		led.albedo_color = Color(0.2, 0.05, 0.05)
		_led_mats.append(led)
		_box(Vector3(0.06, 0.06, 0.03), Vector3(-0.42 + i * 0.22, 1.6, 0.17), led)
	_box(Vector3(0.36, 0.6, 0.06), Vector3(0.34, 1.0, 0.17), dark)
	_lever_pivot = Node3D.new()
	_lever_pivot.position = Vector3(0.34, 1.0, 0.22)
	_lever_pivot.rotation.x = deg_to_rad(55.0)
	add_child(_lever_pivot)
	_box(Vector3(0.05, 0.05, 0.36), Vector3(0, 0, 0.16), _mat(Color(0.7, 0.7, 0.72), 0.8, 0.3), _lever_pivot)
	_box(Vector3(0.22, 0.07, 0.07), Vector3(0, 0, 0.34), _mat(Color(0.8, 0.12, 0.08), 0.1, 0.4), _lever_pivot)
	_apply_leds()
