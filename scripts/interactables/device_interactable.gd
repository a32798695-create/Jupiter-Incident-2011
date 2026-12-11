class_name GPDeviceInteractable
extends GPInteractable
## Interactable for ship devices (nav console, scanner console, airlock panel,
## breaker). Visual feedback goes to the Interior prop found through its group
## (duck typing: set_screen_state / set_progress / set_lever_on / set_fault),
## sounds through AudioManager.

## Group of the visual device prop: &"console_nav", &"console_scanner", &"panel_airlock", &"breaker_panel".
@export var device_group: StringName = &""
## Short id used by the game flow (&"nav", &"scanner", &"airlock", &"breaker").
@export var device_id: StringName = &""
@export var focus_sfx: StringName = &""
@export var start_sfx: StringName = &"console_beep"
@export var progress_loop_sfx: StringName = &"console_progress"
@export var complete_sfx: StringName = &"console_confirm"
@export var extra_complete_sfx: StringName = &""
@export var cancel_sfx: StringName = &"console_beep"

var _device: Node
var _loop := -1
var _screen_state: StringName = &""


func _init() -> void:
	super._init()
	icon = &"console"
	max_distance = 2.3


func _ready() -> void:
	super._ready()
	_find_device.call_deferred()


func _exit_tree() -> void:
	_stop_loop()


## The visual prop (nearest node of device_group), may be null.
func get_device() -> Node:
	if _device != null and is_instance_valid(_device):
		return _device
	_find_device()
	return _device


func _find_device() -> void:
	if device_group == &"" or not is_inside_tree():
		return
	var best: Node = null
	var best_d := INF
	for n in get_tree().get_nodes_in_group(device_group):
		var d := 0.0
		if n is Node3D:
			d = (n as Node3D).global_position.distance_squared_to(global_position)
		if d < best_d:
			best_d = d
			best = n
	_device = best


## Duck-typed call on the device prop (ignored when missing).
func call_device(method: StringName, args: Array = []) -> void:
	var dev := get_device()
	if dev and dev.has_method(method):
		dev.callv(method, args)


func set_screen_state(state: StringName) -> void:
	_screen_state = state
	call_device(&"set_screen_state", [state])


func get_screen_state() -> StringName:
	return _screen_state


func _on_focus_changed(on: bool) -> void:
	if on and enabled and focus_sfx != &"":
		AudioManager.play_sfx(focus_sfx, global_position, -8.0)


func _on_hold_started(_by: Node) -> void:
	if start_sfx != &"":
		AudioManager.play_sfx(start_sfx, global_position, -4.0)
	set_screen_state(&"progress")
	call_device(&"set_progress", [0.0])
	_stop_loop()
	if progress_loop_sfx != &"":
		_loop = AudioManager.start_loop(progress_loop_sfx, global_position, -6.0)


func _on_hold_progress(progress: float) -> void:
	call_device(&"set_progress", [clampf(progress, 0.0, 1.0)])


func _on_hold_canceled() -> void:
	_stop_loop()
	if cancel_sfx != &"":
		AudioManager.play_sfx(cancel_sfx, global_position, -10.0, 0.7)
	set_screen_state(&"active")
	call_device(&"set_progress", [0.0])


func _on_interacted(_by: Node) -> void:
	_stop_loop()
	if hold_duration > 0.0:
		call_device(&"set_progress", [1.0])
		set_screen_state(&"success")
	if complete_sfx != &"":
		AudioManager.play_sfx(complete_sfx, global_position)
	if extra_complete_sfx != &"":
		AudioManager.play_sfx(extra_complete_sfx, global_position)


func _stop_loop() -> void:
	if _loop >= 0:
		AudioManager.stop_loop(_loop, 0.15)
	_loop = -1
