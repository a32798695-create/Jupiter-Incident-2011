class_name GPFlashlight
extends SpotLight3D
## Player flashlight (on the camera, slightly offset for visible shadows).
##  * group "quality_shadow_ultra" (shadows only on ULTRA), never lights the
##    space layer 20 (Jupiter/sky objects).
##  * auto-on with a power-up flicker when the blackout starts, auto-off when
##    power is restored (unless the player toggled it meanwhile).
##  * brightness follows the Energy stat; subtle flicker in the blackout.
##  * action "flashlight" toggles it (handled by the player).

signal toggled_on(on: bool)

@export var base_energy: float = 6.0
@export var min_energy_factor: float = 0.28
@export var flicker_strength: float = 0.07
@export var use_projector: bool = false # the cookie dimmed the beam to near-invisible on Mobile

var _on := false
var _on_t := 0.0
var _energy_ratio := 1.0
var _flicker_noise := FastNoiseLite.new()
var _time := 0.0
var _dropout := 0.0
var _manual_override := false
var _auto_on := false
var _startup_t := 1.0


func _ready() -> void:
	add_to_group(&"quality_shadow_ultra")
	light_cull_mask = 0xFFFFF & ~(1 << 19)
	light_color = Color(1.0, 0.94, 0.84)
	spot_range = 19.0
	spot_angle = 31.0
	spot_attenuation = 1.1
	spot_angle_attenuation = 1.6
	light_specular = 0.35
	shadow_bias = 0.06
	shadow_normal_bias = 1.5
	light_energy = 0.0
	visible = false
	_flicker_noise.frequency = 1.0
	_flicker_noise.seed = 1234
	if use_projector:
		light_projector = _make_cookie()
	Events.stat_changed.connect(_on_stat_changed)
	Events.blackout_started.connect(_on_blackout_started)
	Events.power_restored.connect(_on_power_restored)


func is_on() -> bool:
	return _on


## Player toggle (action "flashlight").
func toggle() -> void:
	_manual_override = true
	set_on(not _on)
	AudioManager.play_ui(&"ui_toggle")


func set_on(on: bool, startup_flicker: bool = false) -> void:
	if _on == on:
		return
	_on = on
	if on:
		visible = true
		_startup_t = 0.0 if startup_flicker else 1.0
	toggled_on.emit(on)


func _on_blackout_started() -> void:
	_manual_override = false
	_auto_on = true
	set_on(true, true)


func _on_power_restored() -> void:
	if _auto_on and not _manual_override:
		get_tree().create_timer(1.2, false).timeout.connect(_auto_off)
	_auto_on = false


func _auto_off() -> void:
	if not _manual_override:
		set_on(false)


func _on_stat_changed(stat: StringName, value: float, max_value: float) -> void:
	if stat == &"energy" and max_value > 0.0:
		_energy_ratio = clampf(value / max_value, 0.0, 1.0)


func _process(delta: float) -> void:
	_time += delta
	_on_t = move_toward(_on_t, 1.0 if _on else 0.0, delta * (7.0 if _on else 10.0))
	if _on_t <= 0.0 and not _on:
		visible = false
		return
	var energy_factor := lerpf(min_energy_factor, 1.0, smoothstep(0.0, 0.65, _energy_ratio))
	var flicker := 1.0
	var in_blackout := GameState.phase == GameState.Phase.BLACKOUT
	if in_blackout:
		flicker += _flicker_noise.get_noise_1d(_time * 9.0) * flicker_strength
		# Occasional dropouts, more frequent when the energy is low.
		if _dropout <= 0.0 and randf() < delta * lerpf(0.05, 0.9, 1.0 - _energy_ratio):
			_dropout = randf_range(0.04, 0.16)
		if _dropout > 0.0:
			_dropout -= delta
			flicker *= 0.35
	if _startup_t < 1.0:
		# Power-on stutter: on/off blinks for ~0.6 s.
		_startup_t = minf(_startup_t + delta / 0.6, 1.0)
		var blink := 1.0 if fmod(_startup_t * 7.3, 1.0) > 0.35 else 0.15
		flicker *= lerpf(blink, 1.0, _startup_t * _startup_t)
	light_energy = base_energy * _on_t * energy_factor * flicker


func _make_cookie() -> Texture2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.35, 0.62, 0.8, 1.0])
	g.colors = PackedColorArray([
		Color(1, 1, 1, 1),
		Color(0.92, 0.92, 0.92, 1),
		Color(0.62, 0.62, 0.62, 1),
		Color(0.72, 0.72, 0.72, 1),
		Color(0, 0, 0, 1),
	])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(0.5, 0.0)
	t.width = 128
	t.height = 128
	return t
