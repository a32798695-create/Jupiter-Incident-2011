class_name ShipConsole
extends Node3D
## ============================================================================
##  Console / panel with an animated emissive screen (contract §4.4).
##  Used by console_nav.tscn ("console_nav"), console_scanner.tscn
##  ("console_scanner") and panel_airlock.tscn ("panel_airlock").
##    set_screen_state(&"idle" | &"active" | &"progress" | &"success" | &"alarm" | &"off")
##    set_progress(t)  — 0..1, shown as a bar + percent on the screen
##  Dims itself during a blackout (Events.lighting_mode_changed).
## ============================================================================

const STATE_ID := {&"off": 0, &"idle": 1, &"active": 2, &"progress": 3, &"success": 4, &"alarm": 5}
const STATE_WORD := {&"idle": "ОЖИДАНИЕ", &"active": "АКТИВНО", &"progress": "ВЫПОЛНЯЕТСЯ", &"success": "ГОТОВО",
	&"alarm": "АВАРИЯ", &"off": ""}
const LED_COLOR := {&"off": Color(0.05, 0.05, 0.05), &"idle": Color(0.2, 1.0, 0.35), &"active": Color(0.3, 0.8, 1.0),
	&"progress": Color(1.0, 0.65, 0.1), &"success": Color(0.2, 1.0, 0.3), &"alarm": Color(1.0, 0.08, 0.04)}

@export var screen_state: StringName = &"idle"
## Word shown while in &"progress" (e.g. «КАЛИБРОВКА» on the scanner).
@export var progress_word := "ВЫПОЛНЯЕТСЯ"
## Word rects (Vector4 atlas UV) filled in by the asset builder.
@export var word_rects: Dictionary = {}

var _screen_mat: ShaderMaterial
var _led_mat: ShaderMaterial
var _progress := 0.0
var _shown := 0.0
var _age := 10.0
var _power := 1.0
var _power_target := 1.0


func _ready() -> void:
	var screen := get_node_or_null(^"Screen") as MeshInstance3D
	if screen and screen.mesh:
		var src := screen.mesh.surface_get_material(0) as ShaderMaterial
		if src:
			_screen_mat = src.duplicate() as ShaderMaterial
			screen.set_surface_override_material(0, _screen_mat)
	var led := get_node_or_null(^"StatusLed") as MeshInstance3D
	if led and led.mesh:
		var lsrc := led.mesh.surface_get_material(0) as ShaderMaterial
		if lsrc:
			_led_mat = lsrc.duplicate() as ShaderMaterial
			led.set_surface_override_material(0, _led_mat)
	var ev := get_node_or_null(^"/root/Events")
	if ev:
		ev.connect(&"lighting_mode_changed", _on_lighting_mode_changed)
	set_screen_state(screen_state)
	set_progress(_progress)


## &"idle", &"active", &"progress", &"success", &"alarm", &"off"
func set_screen_state(state: StringName) -> void:
	if not STATE_ID.has(state):
		push_warning("ShipConsole: unknown screen state %s" % state)
		return
	if state != screen_state:
		_age = 0.0
	screen_state = state
	if _screen_mat:
		_screen_mat.set_shader_parameter(&"state", STATE_ID[state])
		var word: String = progress_word if state == &"progress" else STATE_WORD[state]
		_screen_mat.set_shader_parameter(&"word_rect", word_rects.get(word, Vector4.ZERO))
	if _led_mat:
		_led_mat.set_shader_parameter(&"light_color", LED_COLOR[state])
		_led_mat.set_shader_parameter(&"beacon_speed", 0.0)
	if state == &"success":
		_shown = 1.0


func set_progress(t: float) -> void:
	_progress = clampf(t, 0.0, 1.0)
	if _progress < _shown:
		_shown = _progress


func get_screen_state() -> StringName:
	return screen_state


func _process(delta: float) -> void:
	_age += delta
	_shown = move_toward(_shown, _progress, delta * 1.5)
	_power = move_toward(_power, 1.0 if screen_state == &"alarm" else _power_target, delta * 2.0)
	if _screen_mat:
		_screen_mat.set_shader_parameter(&"progress", _shown)
		_screen_mat.set_shader_parameter(&"state_age", _age)
		_screen_mat.set_shader_parameter(&"power", _power)
	if _led_mat:
		var blink := 1.0
		if screen_state == &"alarm" or screen_state == &"progress":
			blink = 1.0 if fmod(_age, 0.6) < 0.35 else 0.15
		_led_mat.set_shader_parameter(&"power", blink * maxf(_power, 0.3))


func _on_lighting_mode_changed(mode: StringName) -> void:
	_power_target = 0.15 if mode == &"blackout" else 1.0
