class_name GPEatController
extends Node
## Eating animation (~2 s): the item rises into view, its MouthPoint is brought
## to the mouth, 3 bites (set_bites 1..3) with chewing bob, crumbs VFX and
## eat_bite / drink_sip / eat_swallow sounds, then hunger/energy are restored.
## Emits Events.eating_started / eating_finished / food_eaten. The weapon is
## lowered and movement slowed while eating; shooting is impossible.

signal started(food_id: StringName)
signal finished(food_id: StringName)

## Mouth position in camera space.
@export var mouth_offset: Vector3 = Vector3(0.0, -0.075, -0.1)
## "Looking at it" position in camera space.
@export var hold_offset: Vector3 = Vector3(0.06, -0.145, -0.29)
@export var start_offset: Vector3 = Vector3(0.16, -0.5, -0.3)
@export var move_speed_multiplier: float = 0.55
@export var duration_scale: float = 1.0

var _player: Node3D
var _viewmodel: GPViewmodel
var _visual: Node3D
var _food_id: StringName = &""
var _hunger := 0.0
var _energy := 0.0
var _drink := false
var _anim: Tween
var _active := false
var _hold_xf := Transform3D.IDENTITY
var _mouth_xf := Transform3D.IDENTITY
var _bite_dir := Vector3.BACK


func setup(player: Node3D, viewmodel: GPViewmodel) -> void:
	_player = player
	_viewmodel = viewmodel


func is_eating() -> bool:
	return _active


func get_food_id() -> StringName:
	return _food_id


## Starts eating `item` (a GPFoodItem). Returns false if busy.
func start(item: GPFoodItem) -> bool:
	if _active or item == null or _viewmodel == null:
		return false
	_active = true
	_food_id = item.food_id
	_hunger = item.get_hunger_restore()
	_energy = item.get_energy_restore()
	_drink = GPFoodCatalog.is_drink(_food_id)
	item.consume()

	_visual = GPFoodCatalog.instantiate_visual(_food_id)
	_visual.name = "EatenFood"
	_viewmodel.add_child(_visual)
	GPViewmodel.prepare_view_node(_visual)
	if _visual.has_method(&"set_bites"):
		_visual.call(&"set_bites", 0)
	_compute_poses()
	var start_xf := Transform3D(_hold_xf.basis * Basis.from_euler(Vector3(-0.9, 0.5, 0.6)), start_offset)
	_visual.transform = start_xf

	_set_player_state(true)
	AudioManager.play_sfx(&"food_pickup", null, -3.0)
	Events.eating_started.emit(_food_id)
	started.emit(_food_id)

	var k := duration_scale
	_anim = create_tween()
	_anim.tween_method(_lerp_xf.bind(start_xf, _hold_xf), 0.0, 1.0, 0.32 * k).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_anim.tween_interval(0.06 * k)
	_anim.tween_method(_lerp_xf.bind(_hold_xf, _mouth_xf), 0.0, 1.0, 0.24 * k).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	for i in 3:
		var pushed := _mouth_xf.translated(_bite_dir * 0.02)
		_anim.tween_method(_lerp_xf.bind(_mouth_xf, pushed), 0.0, 1.0, 0.07 * k).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		_anim.tween_callback(_bite.bind(i + 1))
		var pulled := _mouth_xf.translated(-_bite_dir * 0.03).rotated_local(Vector3.RIGHT, 0.12)
		_anim.tween_method(_lerp_xf.bind(pushed, pulled), 0.0, 1.0, 0.15 * k).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		_anim.tween_method(_lerp_xf.bind(pulled, _mouth_xf), 0.0, 1.0, 0.2 * k).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_anim.tween_callback(_swallow)
	var gone := Transform3D(_mouth_xf.basis * Basis.from_euler(Vector3(0.8, -0.3, 0.0)), Vector3(0.18, -0.55, -0.32))
	_anim.tween_method(_lerp_xf.bind(_mouth_xf, gone), 0.0, 1.0, 0.28 * k).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_anim.tween_callback(_finish)
	return true


## Cancels without restoring anything (death).
func abort() -> void:
	if not _active:
		return
	if _anim and _anim.is_valid():
		_anim.kill()
	_cleanup()
	_set_player_state(false)


func _compute_poses() -> void:
	var mp := _visual.get_node_or_null(^"MouthPoint") as Node3D
	var mouth_local := Vector3.ZERO
	if mp:
		mouth_local = GPViewmodel._relative_xf(_visual, mp).origin
	else:
		var aabb := ModelUtil.get_merged_aabb(_visual)
		mouth_local = Vector3(aabb.end.x, aabb.get_center().y, aabb.get_center().z)
	# Hold: label (+Z) towards the camera, slightly tilted.
	var hold_basis := Basis.from_euler(Vector3(deg_to_rad(16.0), deg_to_rad(-22.0), deg_to_rad(10.0)))
	_hold_xf = Transform3D(hold_basis, hold_offset)
	# Mouth: the centre->MouthPoint direction points at the camera (+Z) and a bit up.
	var d := mouth_local.normalized() if mouth_local.length() > 0.001 else Vector3.RIGHT
	var target := Vector3(0.0, 0.3, 1.0).normalized()
	var mouth_basis := Basis(Quaternion(d, target))
	# Keep the label roughly upright/visible: roll around the bite axis.
	mouth_basis = Basis(target, deg_to_rad(-15.0)) * mouth_basis
	_mouth_xf = Transform3D(mouth_basis, mouth_offset - mouth_basis * mouth_local)
	_bite_dir = target


func _lerp_xf(t: float, a: Transform3D, b: Transform3D) -> void:
	if _visual and is_instance_valid(_visual):
		_visual.transform = a.interpolate_with(b, t)


func _bite(n: int) -> void:
	if _visual and _visual.has_method(&"set_bites"):
		_visual.call(&"set_bites", n)
	AudioManager.play_sfx(&"drink_sip" if _drink else &"eat_bite", null, -2.0, randf_range(0.93, 1.08))
	var rig := _get_rig()
	if rig:
		rig.chew(0.36)
	var cam := _get_camera()
	if cam and not _drink:
		var mouth_world := cam.global_transform * (mouth_offset + Vector3(0.0, -0.025, -0.05))
		VFX.spawn(&"food_crumbs", mouth_world, cam.global_basis.z)


func _swallow() -> void:
	AudioManager.play_sfx(&"eat_swallow", null, -3.0)


func _finish() -> void:
	var id := _food_id
	_cleanup()
	_set_player_state(false)
	if _player and _player.has_method(&"get_survival"):
		var s := _player.call(&"get_survival") as GPSurvival
		if s:
			s.add(&"hunger", _hunger)
			if _energy > 0.0:
				s.add(&"energy", _energy)
	GameState.add_stat("food_eaten")
	Events.food_eaten.emit(id, _hunger)
	Events.eating_finished.emit(id)
	finished.emit(id)


func _cleanup() -> void:
	_active = false
	if _visual and is_instance_valid(_visual):
		_visual.queue_free()
	_visual = null


func _set_player_state(eating: bool) -> void:
	if _player == null:
		return
	if _player.has_method(&"set_speed_multiplier"):
		_player.call(&"set_speed_multiplier", &"eating", move_speed_multiplier if eating else 1.0)
	var blaster := _player.get_node_or_null(^"BlasterController") as GPBlasterController
	if blaster:
		blaster.set_lowered(&"eating", eating)


func _get_rig() -> GPCameraRig:
	if _player and _player.has_method(&"get_camera_rig"):
		return _player.call(&"get_camera_rig") as GPCameraRig
	return null


func _get_camera() -> Camera3D:
	if _player and _player.has_method(&"get_camera"):
		return _player.call(&"get_camera") as Camera3D
	return null
