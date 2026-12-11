class_name GPInteractable
extends Area3D
## Generic interactable (docs §4.5): Area3D on physics layer 4 ("interactable"),
## group "interactable". The player's GPInteractor focuses it through a camera
## raycast or a forgiving proximity/angle test (mobile), shows the prompt via
## Events.interaction_available and drives hold-to-interact.
##
## Subclasses override the _on_* hooks; listeners use the signals.

signal interacted(by: Node)
signal hold_started()
signal hold_canceled()
signal focus_changed(focused: bool)
## The prompt/icon/enabled state changed (the interactor refreshes the HUD).
signal presentation_changed()

const LAYER_INTERACTABLE: int = 1 << 3

## Text shown by the HUD (Russian).
@export var prompt: String = "Использовать":
	set(v):
		prompt = v
		presentation_changed.emit()
## HUD icon id: &"use", &"eat", &"pickup", &"switch", &"console".
@export var icon: StringName = &"use":
	set(v):
		icon = v
		presentation_changed.emit()
## Seconds the "interact" action must be held (0 = instant on press).
@export_range(0.0, 10.0, 0.05) var hold_duration: float = 0.0
@export var enabled: bool = true:
	set(v):
		if enabled == v:
			return
		enabled = v
		presentation_changed.emit()
## Maximum horizontal distance from the player's feet to the focus point.
@export var max_distance: float = 2.1
## Size of the box collider used by the camera raycast.
@export var shape_size: Vector3 = Vector3(0.6, 0.6, 0.6)
## Local offset of the collider / focus point.
@export var shape_offset: Vector3 = Vector3.ZERO
## Lower = preferred when several interactables are in range.
@export var priority_bias: float = 0.0

var focused: bool = false
var holding: bool = false
var _shape: CollisionShape3D


func _init() -> void:
	collision_layer = LAYER_INTERACTABLE
	collision_mask = 0
	monitoring = false
	monitorable = true
	input_ray_pickable = false


func _ready() -> void:
	add_to_group(&"interactable")
	_ensure_shape()


func _ensure_shape() -> void:
	if _shape != null:
		return
	for c in get_children():
		if c is CollisionShape3D:
			_shape = c
			return
	_shape = CollisionShape3D.new()
	_shape.name = "Shape"
	var box := BoxShape3D.new()
	box.size = shape_size
	_shape.shape = box
	_shape.position = shape_offset
	add_child(_shape)


## Resizes the auto-created box collider.
func set_shape(size: Vector3, offset: Vector3) -> void:
	shape_size = size
	shape_offset = offset
	_ensure_shape()
	var box := _shape.shape as BoxShape3D
	if box:
		box.size = size
	_shape.position = offset


## World-space point used for distance/angle checks and nav targets.
func get_focus_point() -> Vector3:
	return global_transform * shape_offset


## Text for the HUD. Hold interactions get a hint.
func get_prompt_text() -> String:
	if hold_duration > 0.05:
		return "Удерживайте: " + prompt.substr(0, 1).to_lower() + prompt.substr(1)
	return prompt


## Can `player` interact right now? Subclasses may add conditions.
func can_interact(_player: Node) -> bool:
	return enabled and is_visible_in_tree()


func set_focused(on: bool) -> void:
	if focused == on:
		return
	focused = on
	_on_focus_changed(on)
	focus_changed.emit(on)


func begin_hold(by: Node) -> void:
	holding = true
	_on_hold_started(by)
	hold_started.emit()


func update_hold(progress: float) -> void:
	_on_hold_progress(progress)


func cancel_hold() -> void:
	if not holding:
		return
	holding = false
	_on_hold_canceled()
	hold_canceled.emit()


## Completes the interaction (called by the interactor, tests or debug skip).
func complete(by: Node) -> void:
	holding = false
	_on_interacted(by)
	interacted.emit(by)


# --- hooks ---------------------------------------------------------------------
func _on_focus_changed(_on: bool) -> void:
	pass


func _on_hold_started(_by: Node) -> void:
	pass


func _on_hold_progress(_progress: float) -> void:
	pass


func _on_hold_canceled() -> void:
	pass


func _on_interacted(_by: Node) -> void:
	pass
