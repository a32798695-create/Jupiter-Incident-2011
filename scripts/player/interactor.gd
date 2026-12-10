class_name GPInteractor
extends Node
## Chooses the interactable the player means and drives hold-to-interact.
##  1. Camera-centre raycast (world + layer 4 areas) — precise aiming.
##  2. Forgiving fallback for touch screens: nearest enabled interactable within
##     its max_distance and a wide view cone, with a line-of-sight check.
## While holding, the target is "sticky" (small camera moves don't cancel).
## HUD feedback: Events.interaction_available / interaction_unavailable /
## interaction_progress.

signal focus_changed(target: GPInteractable)
signal interaction_completed(target: GPInteractable)

const MASK_WORLD: int = 1
const MASK_INTERACTABLE: int = 1 << 3

@export var ray_length: float = 2.9
@export var proximity_angle_deg: float = 46.0
@export var close_angle_deg: float = 75.0
@export var close_distance: float = 0.9
@export var sticky_angle_deg: float = 80.0
@export var scan_interval: float = 0.07

var focused: GPInteractable = null
var progress: float = 0.0

var _player: Node3D
var _holding := false
var _await_release := false
var _scan_timer := 0.0
var _prox_candidate: GPInteractable = null
var _ray := PhysicsRayQueryParameters3D.new()
var _los := PhysicsRayQueryParameters3D.new()
var _shown := false


func _ready() -> void:
	_player = get_parent() as Node3D
	_ray.collide_with_areas = true
	_ray.collide_with_bodies = true
	_ray.collision_mask = MASK_WORLD | MASK_INTERACTABLE
	_los.collide_with_areas = false
	_los.collide_with_bodies = true
	_los.collision_mask = MASK_WORLD
	if _player is CollisionObject3D:
		var rid := (_player as CollisionObject3D).get_rid()
		_ray.exclude = [rid]
		_los.exclude = [rid]


func is_holding() -> bool:
	return _holding


## Drops the focus (and cancels a hold). Used on death / mini-game / cutscenes.
func clear() -> void:
	_set_focus(null)


func _physics_process(delta: float) -> void:
	if _player == null:
		return
	var allowed := bool(_player.call(&"can_interact")) if _player.has_method(&"can_interact") else true
	var cam: Camera3D = null
	if _player.has_method(&"get_camera"):
		cam = _player.call(&"get_camera") as Camera3D
	if not allowed or cam == null:
		if focused != null:
			_set_focus(null)
		if not Input.is_action_pressed(&"interact"):
			_await_release = false
		return
	var candidate := _pick(cam, delta)
	if candidate != focused:
		_set_focus(candidate)
	_update_hold(delta)


func _pick(cam: Camera3D, delta: float) -> GPInteractable:
	if _holding and focused != null and is_instance_valid(focused) and _is_sticky_valid(focused, cam):
		return focused
	var from := cam.global_position
	var fwd := -cam.global_basis.z
	_ray.from = from
	_ray.to = from + fwd * ray_length
	var space := cam.get_world_3d().direct_space_state
	var hit: Dictionary = space.intersect_ray(_ray)
	if not hit.is_empty():
		var col: Object = hit.get("collider")
		if col is GPInteractable:
			var it := col as GPInteractable
			if it.can_interact(_player) and _within_range(it, it.max_distance + 0.35):
				return it
	_scan_timer -= delta
	if _scan_timer <= 0.0:
		_scan_timer = scan_interval
		_prox_candidate = _proximity_pick(cam, space)
	if _prox_candidate != null and is_instance_valid(_prox_candidate) and _prox_candidate.can_interact(_player):
		return _prox_candidate
	return null


func _within_range(it: GPInteractable, dist: float) -> bool:
	var p := it.get_focus_point()
	var feet := _player.global_position
	var flat := Vector2(p.x - feet.x, p.z - feet.z).length()
	return flat <= dist and absf(p.y - feet.y) < 2.4


func _proximity_pick(cam: Camera3D, space: PhysicsDirectSpaceState3D) -> GPInteractable:
	var best: GPInteractable = null
	var best_score := INF
	var cam_pos := cam.global_position
	var fwd := -cam.global_basis.z
	var fwd_flat := Vector2(fwd.x, fwd.z)
	if fwd_flat.length_squared() < 0.0001:
		fwd_flat = Vector2(-sin(cam.global_rotation.y), -cos(cam.global_rotation.y))
	fwd_flat = fwd_flat.normalized()
	var feet := _player.global_position
	for n in get_tree().get_nodes_in_group(&"interactable"):
		var it := n as GPInteractable
		if it == null or not it.can_interact(_player):
			continue
		var p := it.get_focus_point()
		var to_flat := Vector2(p.x - feet.x, p.z - feet.z)
		var dist := to_flat.length()
		if dist > it.max_distance or absf(p.y - feet.y) > 2.4:
			continue
		var angle := 0.0
		if dist > 0.05:
			angle = rad_to_deg(fwd_flat.angle_to(to_flat.normalized()))
			angle = absf(angle)
		var max_angle := close_angle_deg if dist < close_distance else proximity_angle_deg
		if angle > max_angle:
			continue
		# Looking far up/down away from it -> ignore.
		var to3 := (p - cam_pos)
		if to3.length() > 0.05 and rad_to_deg(fwd.angle_to(to3.normalized())) > max_angle + 35.0:
			continue
		# Line of sight (walls).
		_los.from = cam_pos
		_los.to = p
		var block: Dictionary = space.intersect_ray(_los)
		if not block.is_empty():
			var bp: Vector3 = block.get("position", p)
			if bp.distance_to(p) > 0.25:
				continue
		var score := angle / 45.0 + dist / maxf(it.max_distance, 0.1) + it.priority_bias
		if score < best_score:
			best_score = score
			best = it
	return best


func _is_sticky_valid(it: GPInteractable, cam: Camera3D) -> bool:
	if not it.can_interact(_player):
		return false
	if not _within_range(it, it.max_distance * 1.35 + 0.3):
		return false
	var to := it.get_focus_point() - cam.global_position
	if to.length() < 0.05:
		return true
	return rad_to_deg((-cam.global_basis.z).angle_to(to.normalized())) <= sticky_angle_deg


func _set_focus(target: GPInteractable) -> void:
	if target == focused:
		return
	if focused != null and is_instance_valid(focused):
		if _holding:
			focused.cancel_hold()
		focused.set_focused(false)
		if focused.presentation_changed.is_connected(_on_presentation_changed):
			focused.presentation_changed.disconnect(_on_presentation_changed)
	if _holding:
		_holding = false
		progress = 0.0
		Events.interaction_progress.emit(-1.0)
	focused = target
	if focused != null:
		focused.set_focused(true)
		focused.presentation_changed.connect(_on_presentation_changed)
		_show_prompt()
	elif _shown:
		_shown = false
		Events.interaction_unavailable.emit()
	focus_changed.emit(focused)


func _show_prompt() -> void:
	if focused == null:
		return
	_shown = true
	Events.interaction_available.emit(focused.get_prompt_text(), focused.icon)


func _on_presentation_changed() -> void:
	if focused == null or not is_instance_valid(focused):
		return
	if not focused.can_interact(_player):
		_set_focus(null)
	else:
		_show_prompt()


func _update_hold(delta: float) -> void:
	var pressed := Input.is_action_pressed(&"interact")
	if not pressed:
		_await_release = false
		if _holding:
			_cancel_hold()
		return
	if _await_release or focused == null:
		return
	if focused.hold_duration <= 0.0:
		_complete()
		return
	if not _holding:
		_holding = true
		progress = 0.0
		focused.begin_hold(_player)
	progress = minf(progress + delta / focused.hold_duration, 1.0)
	Events.interaction_progress.emit(progress)
	focused.update_hold(progress)
	if progress >= 1.0:
		_complete()


func _cancel_hold() -> void:
	_holding = false
	progress = 0.0
	Events.interaction_progress.emit(-1.0)
	if focused != null and is_instance_valid(focused):
		focused.cancel_hold()


func _complete() -> void:
	var target := focused
	_holding = false
	progress = 0.0
	_await_release = true
	Events.interaction_progress.emit(-1.0)
	target.complete(_player)
	interaction_completed.emit(target)
	# The target may have disabled itself -> refresh prompt/focus.
	if focused == target and is_instance_valid(target):
		if not target.can_interact(_player):
			_set_focus(null)
		else:
			_show_prompt()
