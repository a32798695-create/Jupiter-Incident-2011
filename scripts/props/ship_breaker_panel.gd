class_name ShipBreakerPanel
extends Node3D
## ============================================================================
##  Main breaker panel in the electrical room (contract §4.4, group
##  "breaker_panel").
##    set_lever_on(on)       — animated knife switch (overshoot + settle)
##    set_fault(active)      — blinking red fault LEDs + periodic sparks
##    set_breakers(states)   — Array of bool for the 8 small breakers
##  Gauges follow the lever (voltage/current needles with a little jitter).
## ============================================================================

const LEVER_OFF_DEG := 72.0      ## blades swung out towards the player
const LEVER_ON_DEG := 0.0        ## blades engaged in the jaws
const BREAKER_ON_DEG := -28.0
const BREAKER_OFF_DEG := 28.0

@export var lever_on := false
@export var fault := false

var _lever: Node3D
var _breakers: Array[Node3D] = []
var _breaker_states: Array[bool] = []
var _needles: Array[Node3D] = []
var _fault_mat: ShaderMaterial
var _ok_mat: ShaderMaterial
var _tween: Tween
var _spark_t := 1.0
var _time := 0.0
var _rng := RandomNumberGenerator.new()
var _needle_value := 0.0


func _ready() -> void:
	_rng.randomize()
	_lever = get_node_or_null(^"Lever") as Node3D
	var br := get_node_or_null(^"Breakers")
	if br:
		for c in br.get_children():
			_breakers.append(c as Node3D)
			_breaker_states.append(true)
	for n in [^"NeedleVolt", ^"NeedleAmp"]:
		var nd := get_node_or_null(n) as Node3D
		if nd:
			_needles.append(nd)
	_fault_mat = _dup_mat(^"FaultLeds")
	_ok_mat = _dup_mat(^"OkLeds")
	if _lever:
		_lever.rotation_degrees.x = LEVER_ON_DEG if lever_on else LEVER_OFF_DEG
	_needle_value = 1.0 if lever_on else 0.0
	set_fault(fault)


func _dup_mat(path: NodePath) -> ShaderMaterial:
	var mi := get_node_or_null(path) as MeshInstance3D
	if mi == null or mi.mesh == null:
		return null
	var src := mi.mesh.surface_get_material(0) as ShaderMaterial
	if src == null:
		return null
	var m := src.duplicate() as ShaderMaterial
	mi.set_surface_override_material(0, m)
	return m


## Animated knife switch. Safe to call repeatedly.
func set_lever_on(on: bool) -> void:
	lever_on = on
	if _lever == null:
		return
	if _tween:
		_tween.kill()
	_tween = create_tween()
	var target := LEVER_ON_DEG if on else LEVER_OFF_DEG
	var over := target - 6.0 if on else target + 6.0
	_tween.tween_property(_lever, ^"rotation_degrees:x", over, 0.32).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_tween.tween_property(_lever, ^"rotation_degrees:x", target, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if on:
		_tween.tween_callback(_spark.bind(0.6))


func set_fault(active: bool) -> void:
	fault = active
	_spark_t = _rng.randf_range(0.3, 1.0)
	if _fault_mat:
		_fault_mat.set_shader_parameter(&"power", 1.0 if active else 0.0)
	if _ok_mat:
		_ok_mat.set_shader_parameter(&"power", 0.0 if active else 1.0)


## states: Array of bool (true = on), applied to the small breakers in order.
func set_breakers(states: Array) -> void:
	for i in _breakers.size():
		var on: bool = bool(states[i]) if i < states.size() else _breaker_states[i]
		_breaker_states[i] = on
		var b := _breakers[i]
		if b == null:
			continue
		var tw := create_tween()
		tw.tween_property(b, ^"rotation_degrees:x", BREAKER_ON_DEG if on else BREAKER_OFF_DEG, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _process(delta: float) -> void:
	_time += delta
	if fault:
		if _fault_mat:
			_fault_mat.set_shader_parameter(&"power", 1.0 if fmod(_time, 0.5) < 0.28 else 0.1)
		_spark_t -= delta
		if _spark_t <= 0.0:
			_spark_t = _rng.randf_range(1.4, 3.2)
			_spark(1.0)
	var target := 1.0 if lever_on and not fault else (0.08 if fault else 0.0)
	_needle_value = lerpf(_needle_value, target, 1.0 - exp(-delta * 3.0))
	for i in _needles.size():
		var jitter := (sin(_time * (13.0 + i * 4.0)) * 0.015 + sin(_time * 31.0 + i) * 0.008) * _needle_value
		_needles[i].rotation.z = deg_to_rad(60.0) - deg_to_rad(120.0) * clampf(_needle_value * (0.78 - i * 0.12) + jitter, 0.0, 1.0)


func _spark(strength: float) -> void:
	var sp := get_node_or_null(^"SparkPoint") as Node3D
	if sp == null or not sp.is_inside_tree():
		return
	var pos := sp.global_position
	var nrm := sp.global_transform.basis.z.normalized()
	var vfx := get_node_or_null(^"/root/VFX")
	if vfx:
		vfx.call(&"spawn", &"sparks" if strength < 0.9 else &"spark_shower", pos, nrm)
	var audio := get_node_or_null(^"/root/AudioManager")
	if audio:
		audio.call(&"play_sfx", &"sparks", pos, -4.0 if strength < 0.9 else 0.0)
