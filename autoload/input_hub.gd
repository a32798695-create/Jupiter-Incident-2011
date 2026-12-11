extends Node
## ============================================================================
##  InputHub — unified look/move input for touch, mouse and gamepad
##  (autoload "InputHub").  OWNER: Subagent_Architect_UI (implements).
##  API below is a CONTRACT: keep names & signatures; you may add more.
##
##  * Touch joystick writes set_touch_move(); swipe-look zone calls add_look_delta().
##  * On desktop, InputHub itself converts captured-mouse motion into look delta
##    (ignore emulated mouse events: event.device == InputEvent.DEVICE_ID_EMULATION).
##  * Touch buttons press/release regular InputMap actions with
##    Input.action_press()/action_release(), so gameplay code only uses Input.*.
##  * The player calls consume_look_delta() once per frame and get_move_vector().
##
##  Look unit = degrees. Touch: a horizontal swipe across the full viewport
##  width = TOUCH_DEGREES_PER_WIDTH (150) degrees of yaw at sensitivity 1.0
##  (DPI independent). Mouse: MOUSE_DEGREES_PER_PIXEL per screen pixel.
##  Gamepad right stick: GAMEPAD_LOOK_SPEED deg/s at full deflection.
##
##  Desktop testing of the touch UI: run with the user arg `--touch`
##  (`godot --path . -- --touch`); mouse clicks then emulate touches.
##  Haptics: Events.haptic_requested -> Input.vibrate_handheld() when
##  Settings.haptics_enabled (handled here so it works in every scene).
## ============================================================================

signal touch_mode_changed(enabled: bool)

const TOUCH_DEGREES_PER_WIDTH := 150.0
const MOUSE_DEGREES_PER_PIXEL := 0.085
const GAMEPAD_LOOK_SPEED := Vector2(200.0, 130.0)
const GAMEPAD_RESPONSE_EXPONENT := 1.7

## True on touchscreen devices (or forced in settings/debug).
var touch_enabled: bool = false
## True while gameplay wants a captured mouse (desktop). A click re-captures
## the mouse if the window lost it (alt-tab) while not paused.
var mouse_capture_wanted: bool = false

var _touch_move: Vector2 = Vector2.ZERO
var _look_delta: Vector2 = Vector2.ZERO


func _ready() -> void:
	var forced := "--touch" in OS.get_cmdline_user_args() or "--touch" in OS.get_cmdline_args()
	touch_enabled = forced or (DisplayServer.is_touchscreen_available() and OS.has_feature("mobile"))
	if forced and not OS.has_feature("mobile"):
		# Desktop debugging of the touch UI: mouse clicks become touch index 0.
		Input.emulate_touch_from_mouse = true
	Events.haptic_requested.connect(_on_haptic_requested)
	Events.game_paused.connect(func(_p: bool) -> void: reset_input())


func _process(delta: float) -> void:
	var stick := Input.get_vector(&"look_left", &"look_right", &"look_up", &"look_down")
	if stick != Vector2.ZERO:
		var mag := minf(stick.length(), 1.0)
		var curved := stick.normalized() * pow(mag, GAMEPAD_RESPONSE_EXPONENT)
		_look_delta += Vector2(curved.x * GAMEPAD_LOOK_SPEED.x, curved.y * GAMEPAD_LOOK_SPEED.y) * delta


func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		if event.device == InputEvent.DEVICE_ID_EMULATION:
			return
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			_look_delta += (event as InputEventMouseMotion).screen_relative * MOUSE_DEGREES_PER_PIXEL
	elif event is InputEventMouseButton and event.pressed:
		if event.device == InputEvent.DEVICE_ID_EMULATION or touch_enabled:
			return
		if mouse_capture_wanted and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and not get_tree().paused:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## Joystick vector, x = right, y = back (same convention as Input.get_vector()).
func set_touch_move(v: Vector2) -> void:
	_touch_move = v.limit_length(1.0)


## Adds look rotation in DEGREES (x = yaw to the right, y = pitch down).
## Callers pass raw degrees; sensitivity/invert are applied in consume_look_delta().
func add_look_delta(delta_degrees: Vector2) -> void:
	_look_delta += delta_degrees


## Returns accumulated look rotation in degrees (sensitivity & invert applied)
## and resets the accumulator. Call once per frame from the player.
func consume_look_delta() -> Vector2:
	var d := _look_delta * Settings.look_sensitivity
	if Settings.invert_y:
		d.y = -d.y
	_look_delta = Vector2.ZERO
	return d


## Combined keyboard/gamepad + touch joystick movement, length <= 1.
## x = strafe right, y = move back (forward is negative y).
func get_move_vector() -> Vector2:
	var v := Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_back")
	v += _touch_move
	return v.limit_length(1.0)


## Captures/releases the mouse on desktop (no-op on touch devices).
func set_mouse_captured(captured: bool) -> void:
	mouse_capture_wanted = captured
	if touch_enabled:
		return
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if captured else Input.MOUSE_MODE_VISIBLE


# ============================================================================ extra API

## Forces the touch UI on/off (debug / settings). Emits touch_mode_changed.
func set_touch_enabled(enabled: bool) -> void:
	if enabled == touch_enabled:
		return
	touch_enabled = enabled
	if enabled and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	touch_mode_changed.emit(enabled)


func is_mouse_captured() -> bool:
	return Input.mouse_mode == Input.MOUSE_MODE_CAPTURED


## Converts a touch drag (in canvas units of `viewport_width`) to degrees.
func touch_drag_to_degrees(relative: Vector2, viewport_width: float) -> Vector2:
	if viewport_width <= 0.0:
		return Vector2.ZERO
	return relative * (TOUCH_DEGREES_PER_WIDTH / viewport_width)


## Convenience for touch look zones: `relative` in root-canvas units.
func add_touch_look_drag(relative: Vector2) -> void:
	add_look_delta(touch_drag_to_degrees(relative, get_viewport().get_visible_rect().size.x))


## Clears pending look/move input (scene changes, pause, focus loss).
func reset_input() -> void:
	_look_delta = Vector2.ZERO
	_touch_move = Vector2.ZERO


## Vibrates the device if haptics are enabled in the settings.
func vibrate(duration_ms: int, amplitude: float = -1.0) -> void:
	if not Settings.haptics_enabled or duration_ms <= 0:
		return
	if OS.has_feature("mobile"):
		Input.vibrate_handheld(duration_ms, amplitude)


func _on_haptic_requested(duration_ms: int, amplitude: float) -> void:
	vibrate(duration_ms, amplitude)
