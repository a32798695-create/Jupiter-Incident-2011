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
## ============================================================================

signal touch_mode_changed(enabled: bool)

## True on touchscreen devices (or forced in settings/debug).
var touch_enabled: bool = false

var _touch_move: Vector2 = Vector2.ZERO
var _look_delta: Vector2 = Vector2.ZERO


func _ready() -> void:
	touch_enabled = DisplayServer.is_touchscreen_available() and OS.has_feature("mobile")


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
	if touch_enabled:
		return
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if captured else Input.MOUSE_MODE_VISIBLE
