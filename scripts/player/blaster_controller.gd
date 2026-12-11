class_name GPBlasterController
extends Node
## Blaster logic + viewmodel animations (docs §1.1 INVASION, task §8).
##  * Hold "fire": automatic ~6 shots/s, hitscan from the camera centre
##    (mask world + enemy), damage 18 via enemy.take_damage(amount, pos, normal).
##  * Visible bolt VFX.spawn_tracer(muzzle, hit); impacts laser_impact + scorch
##    decal on the world, key_hit on enemies; Events.weapon_* signals; run stats.
##  * Touch aim assist (Settings.aim_assist && InputHub.touch_enabled): the shot
##    snaps to the enemy nearest the crosshair within ~6°, plus gentle camera
##    magnetism while firing.
##  * Magazine 24, reload 1.6 s (action "reload" or empty), infinite reserve.
##  * Equip (~1.2 s) / reload / lower animations through GPViewmodel channels.

signal equipped()
signal shot_fired(hit_position: Vector3, hit_enemy: Node)
signal reload_finished()

enum State { NONE, EQUIPPING, READY, RELOADING, LOWERED }

const WEAPON_ID := &"blaster"
const MASK_WORLD: int = 1
const MASK_ENEMY: int = 1 << 2

@export var damage: float = 18.0
@export var fire_rate: float = 6.0
@export var magazine_size: int = 24
@export var reload_time: float = 1.6
@export var equip_time: float = 1.2
@export var max_range: float = 150.0
@export var aim_assist_angle_deg: float = 6.0
@export var magnet_angle_deg: float = 10.0
@export var magnet_speed_dps: float = 26.0
@export var heat_per_shot: float = 0.045
@export var heat_cool_rate: float = 0.42
@export var tracer_color: Color = Color(0.35, 0.9, 1.0)
## Enables aim assist even without a touch screen (tests / gamepad).
@export var force_aim_assist: bool = false

var state: int = State.NONE
var ammo: int = 24
var heat: float = 0.0

var _player: Node3D
var _viewmodel: GPViewmodel
var _visual: Node3D
var _cell: Node3D
var _cell_rest := Transform3D.IDENTITY
var _cooldown := 0.0
var _firing := false
var _empty_cd := 0.0
var _glow := 0.0
var _anim: Tween
var _lower_tween: Tween
var _lower_reasons: Dictionary = {}
var _ray := PhysicsRayQueryParameters3D.new()
var _los := PhysicsRayQueryParameters3D.new()
var _magnet_target: Node3D = null
var _magnet_scan := 0.0


func _ready() -> void:
	_player = get_parent() as Node3D
	_ray.collision_mask = MASK_WORLD | MASK_ENEMY
	_ray.collide_with_areas = false
	_los.collision_mask = MASK_WORLD
	_los.collide_with_areas = false


func setup(viewmodel: GPViewmodel) -> void:
	_viewmodel = viewmodel
	if _player is CollisionObject3D:
		var rid := (_player as CollisionObject3D).get_rid()
		_ray.exclude = [rid]
		_los.exclude = [rid]


func has_weapon() -> bool:
	return state != State.NONE


func is_busy() -> bool:
	return state == State.EQUIPPING or state == State.RELOADING


func is_firing() -> bool:
	return _firing


func get_visual() -> Node3D:
	return _visual


## Equips the blaster. animated = false snaps it into the hands.
func equip(animated: bool = true) -> void:
	if state != State.NONE or _viewmodel == null:
		return
	_visual = GPWeaponPickup.instantiate_blaster()
	_visual.name = "Blaster"
	_viewmodel.attach_weapon(_visual)
	_cell = _visual.get_node_or_null(^"EnergyCell") as Node3D
	if _cell:
		_cell_rest = _cell.transform
	ammo = magazine_size
	heat = 0.0
	state = State.EQUIPPING
	Events.weapon_equipped.emit(WEAPON_ID)
	Events.weapon_ammo_changed.emit(ammo, magazine_size, -1)
	AudioManager.play_sfx(&"blaster_equip")
	_kill_anim()
	if not animated:
		_set_glow(1.0)
		_viewmodel.equip_pos = Vector3.ZERO
		_viewmodel.equip_rot_deg = Vector3.ZERO
		_finish_equip()
		return
	var k := equip_time / 1.2
	_viewmodel.equip_pos = Vector3(0.07, -0.42, 0.16)
	_viewmodel.equip_rot_deg = Vector3(-62.0, 42.0, 48.0)
	_set_glow(0.0)
	_anim = create_tween()
	_anim.tween_property(_viewmodel, ^"equip_pos", Vector3.ZERO, 0.8 * k).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_anim.parallel().tween_property(_viewmodel, ^"equip_rot_deg", Vector3.ZERO, 0.85 * k).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_anim.parallel().tween_method(_set_glow, 0.0, 1.0, 0.6 * k).set_delay(0.25 * k).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_anim.tween_callback(_equip_rack_fx)
	_anim.tween_property(_viewmodel, ^"equip_rot_deg", Vector3(-8.0, -3.0, 5.0), 0.1 * k).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_anim.parallel().tween_property(_viewmodel, ^"equip_pos", Vector3(0.0, 0.0, 0.025), 0.1 * k)
	_anim.tween_property(_viewmodel, ^"equip_rot_deg", Vector3.ZERO, 0.25 * k).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_anim.parallel().tween_property(_viewmodel, ^"equip_pos", Vector3.ZERO, 0.25 * k).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_anim.tween_callback(_finish_equip)


func _equip_rack_fx() -> void:
	var rig := _get_rig()
	if rig:
		rig.punch(-0.8, 0.0, 1.2)
	Events.haptic_requested.emit(25, 0.35)


func _finish_equip() -> void:
	state = State.READY
	_cooldown = 0.0
	_apply_lower_state()
	equipped.emit()


## Lowers the weapon while `reason` is active (eating, mini-game, death...).
func set_lowered(reason: StringName, lowered: bool) -> void:
	if lowered:
		_lower_reasons[reason] = true
	else:
		_lower_reasons.erase(reason)
	_apply_lower_state()


func is_lowered() -> bool:
	return not _lower_reasons.is_empty()


func _apply_lower_state() -> void:
	if _viewmodel == null:
		return
	var want := 1.0 if is_lowered() else 0.0
	if _lower_tween and _lower_tween.is_valid():
		_lower_tween.kill()
	_lower_tween = create_tween()
	_lower_tween.tween_property(_viewmodel, ^"lower", want, 0.22 if want > 0.5 else 0.32).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	if state == State.READY and want > 0.5:
		state = State.LOWERED
	elif state == State.LOWERED and want < 0.5:
		state = State.READY


func start_reload() -> void:
	if state != State.READY or ammo >= magazine_size:
		return
	state = State.RELOADING
	Events.weapon_reload_started.emit(reload_time)
	AudioManager.play_sfx(&"blaster_reload")
	_kill_anim()
	var k := reload_time / 1.6
	var vm := _viewmodel
	_anim = create_tween()
	# 1) tilt the weapon to expose the cell
	_anim.tween_property(vm, ^"reload_rot_deg", Vector3(-6.0, -14.0, 32.0), 0.24 * k).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_anim.parallel().tween_property(vm, ^"reload_pos", Vector3(-0.025, -0.02, 0.015), 0.24 * k).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_anim.parallel().tween_method(_set_glow, _glow, 0.12, 0.2 * k)
	# 2) eject the spent cell downwards
	if _cell:
		_anim.tween_method(_set_cell_offset, 0.0, 1.0, 0.26 * k).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		_anim.tween_callback(_cell_hide)
	else:
		_anim.tween_interval(0.26 * k)
	# 3) small shake while the hand grabs a new cell
	_anim.tween_property(vm, ^"reload_rot_deg", Vector3(-3.0, -12.0, 28.0), 0.2 * k).set_trans(Tween.TRANS_SINE)
	# 4) insert the new cell
	if _cell:
		_anim.tween_callback(_cell_show)
		_anim.tween_method(_set_cell_offset, 1.0, 0.0, 0.3 * k).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	else:
		_anim.tween_interval(0.3 * k)
	_anim.tween_callback(_reload_insert_fx)
	_anim.tween_property(vm, ^"reload_rot_deg", Vector3(-9.0, -10.0, 26.0), 0.08 * k).set_trans(Tween.TRANS_SINE)
	# 5) back to the ready pose, coils re-energize
	_anim.tween_property(vm, ^"reload_rot_deg", Vector3.ZERO, 0.42 * k).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_anim.parallel().tween_property(vm, ^"reload_pos", Vector3.ZERO, 0.42 * k).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_anim.parallel().tween_method(_set_glow, 0.12, 1.0, 0.36 * k).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_IN)
	_anim.tween_callback(_finish_reload)


func _set_cell_offset(t: float) -> void:
	if _cell:
		_cell.transform = _cell_rest.translated_local(Vector3(0.0, -0.15 * t, 0.012 * t)).rotated_local(Vector3.RIGHT, -0.5 * t)


func _cell_hide() -> void:
	if _cell:
		_cell.visible = false


func _cell_show() -> void:
	if _cell:
		_cell.visible = true


func _reload_insert_fx() -> void:
	if _viewmodel:
		_viewmodel.kick(0.35)
	Events.haptic_requested.emit(20, 0.3)


func _finish_reload() -> void:
	ammo = magazine_size
	heat = maxf(heat - 0.3, 0.0)
	state = State.READY
	_apply_lower_state()
	Events.weapon_reload_finished.emit()
	Events.weapon_ammo_changed.emit(ammo, magazine_size, -1)
	reload_finished.emit()


func _kill_anim() -> void:
	if _anim and _anim.is_valid():
		_anim.kill()
	_anim = null


func _set_glow(v: float) -> void:
	_glow = v
	if _visual and _visual.has_method(&"set_glow"):
		_visual.call(&"set_glow", v)


func _get_rig() -> GPCameraRig:
	if _player and _player.has_method(&"get_camera_rig"):
		return _player.call(&"get_camera_rig") as GPCameraRig
	return null


func _input_ok() -> bool:
	if _player == null:
		return false
	if _player.has_method(&"is_input_enabled") and not bool(_player.call(&"is_input_enabled")):
		return false
	if _player.has_method(&"is_dead") and bool(_player.call(&"is_dead")):
		return false
	return true


func _physics_process(delta: float) -> void:
	_firing = false
	_empty_cd -= delta
	if state == State.NONE:
		return
	var input_ok := _input_ok()
	var want_fire := input_ok and Input.is_action_pressed(&"fire")
	if state == State.READY and want_fire:
		if ammo <= 0:
			if _empty_cd <= 0.0:
				_empty_cd = 0.4
				AudioManager.play_sfx(&"blaster_empty")
				start_reload()
		else:
			_firing = true
			_cooldown -= delta
			while _cooldown <= 0.0 and ammo > 0:
				_shoot()
				_cooldown += 1.0 / fire_rate
			if ammo <= 0:
				_empty_cd = 0.25
				AudioManager.play_sfx(&"blaster_empty", null, -6.0)
				get_tree().create_timer(0.22, false).timeout.connect(start_reload)
	else:
		# Trigger released: the next shot fires as soon as the cadence allows.
		_cooldown = maxf(_cooldown - delta, 0.0)
	if input_ok and state == State.READY and Input.is_action_just_pressed(&"reload") and ammo < magazine_size:
		start_reload()


func _process(delta: float) -> void:
	if state == State.NONE:
		return
	if not _firing:
		heat = maxf(heat - heat_cool_rate * delta, 0.0)
	if _visual and _visual.has_method(&"set_heat"):
		_visual.call(&"set_heat", heat)
	if state == State.READY and not _firing:
		# Gentle idle pulse of the coils.
		_set_glow(0.88 + 0.12 * sin(Time.get_ticks_msec() * 0.004) - heat * 0.1)
	_update_magnetism(delta)


func _aim_assist_active() -> bool:
	return force_aim_assist or (Settings.aim_assist and InputHub.touch_enabled)


## Enemy nearest to the crosshair within max_angle_deg (with line of sight).
func find_assist_target(cam: Camera3D, max_angle_deg: float) -> Node3D:
	var from := cam.global_position
	var fwd := -cam.global_basis.z
	var best: Node3D = null
	var best_angle := max_angle_deg
	var space := cam.get_world_3d().direct_space_state
	for e in get_tree().get_nodes_in_group(&"enemy"):
		var n := e as Node3D
		if n == null or not n.is_inside_tree():
			continue
		if n.has_method(&"is_dead") and bool(n.call(&"is_dead")):
			continue
		var to := n.global_position - from
		var d := to.length()
		if d < 0.3 or d > max_range:
			continue
		var ang := rad_to_deg(fwd.angle_to(to / d))
		if ang >= best_angle:
			continue
		_los.from = from
		_los.to = n.global_position
		var block: Dictionary = space.intersect_ray(_los)
		if not block.is_empty():
			continue
		best_angle = ang
		best = n
	return best


func _update_magnetism(delta: float) -> void:
	if not _firing or not _aim_assist_active():
		_magnet_target = null
		return
	var cam: Camera3D = _player.call(&"get_camera") as Camera3D
	if cam == null:
		return
	_magnet_scan -= delta
	if _magnet_scan <= 0.0 or _magnet_target == null or not is_instance_valid(_magnet_target):
		_magnet_scan = 0.1
		_magnet_target = find_assist_target(cam, magnet_angle_deg)
	if _magnet_target == null or not is_instance_valid(_magnet_target):
		return
	var local := cam.global_basis.inverse() * (_magnet_target.global_position - cam.global_position)
	if local.z >= -0.05:
		return
	var yaw_err := rad_to_deg(atan2(local.x, -local.z))
	var pitch_err := rad_to_deg(atan2(local.y, Vector2(local.x, local.z).length()))
	var err := Vector2(yaw_err, pitch_err).length()
	if err < 0.15 or err > magnet_angle_deg:
		return
	var step := magnet_speed_dps * delta * (1.0 - err / magnet_angle_deg * 0.6)
	var f := minf(step / err, 1.0)
	# Look-delta convention: x = yaw right, y = pitch down (degrees).
	if _player.has_method(&"add_aim_nudge"):
		_player.call(&"add_aim_nudge", Vector2(yaw_err * f, -pitch_err * f))


func _shoot() -> void:
	var cam: Camera3D = _player.call(&"get_camera") as Camera3D
	if cam == null:
		return
	ammo -= 1
	var from := cam.global_position
	var dir := -cam.global_basis.z
	if _aim_assist_active():
		var t := find_assist_target(cam, aim_assist_angle_deg)
		if t:
			dir = (t.global_position - from).normalized()
	_ray.from = from
	_ray.to = from + dir * max_range
	var hit: Dictionary = cam.get_world_3d().direct_space_state.intersect_ray(_ray)
	var muzzle := _viewmodel.get_muzzle_position() if _viewmodel else from + dir * 0.4
	if _viewmodel and _viewmodel.get_retract() > 0.55:
		muzzle = from + dir * 0.25 - cam.global_basis.y * 0.06
	var end: Vector3 = _ray.to
	var enemy: Node = null
	if not hit.is_empty():
		end = hit.get("position", end)
		var normal: Vector3 = hit.get("normal", -dir)
		enemy = _enemy_from_collider(hit.get("collider") as Object)
		if enemy:
			enemy.call(&"take_damage", damage, end, normal)
			var killed := enemy.has_method(&"is_dead") and bool(enemy.call(&"is_dead"))
			GameState.add_stat("shots_hit")
			VFX.spawn(&"key_hit", end, normal)
			Events.weapon_hit.emit(enemy, killed)
		else:
			VFX.spawn(&"laser_impact", end, normal)
			VFX.spawn_decal(&"scorch", end, normal)
			AudioManager.play_sfx(&"laser_impact", end, -5.0, randf_range(0.9, 1.12))
	VFX.spawn_tracer(muzzle, end, tracer_color)
	AudioManager.play_sfx(&"blaster_fire", null, -1.5, randf_range(0.95, 1.07))
	if _visual and _visual.has_method(&"play_muzzle_flash"):
		_visual.call(&"play_muzzle_flash")
	if _viewmodel:
		_viewmodel.kick(1.0)
	var rig := _get_rig()
	if rig:
		rig.punch(0.85, randf_range(-0.25, 0.25), randf_range(-0.5, 0.5))
		rig.add_trauma(0.05)
	heat = minf(heat + heat_per_shot, 1.0)
	_set_glow(1.0)
	GameState.add_stat("shots_fired")
	Events.weapon_fired.emit(WEAPON_ID)
	Events.weapon_ammo_changed.emit(ammo, magazine_size, -1)
	shot_fired.emit(end, enemy)


## Finds the enemy node for a hit collider (the body itself or a parent in group "enemy").
static func _enemy_from_collider(col: Object) -> Node:
	var n := col as Node
	var depth := 0
	while n != null and depth < 5:
		if n.is_in_group(&"enemy") and n.has_method(&"take_damage"):
			return n
		n = n.get_parent()
		depth += 1
	return null


func on_player_died() -> void:
	_kill_anim()
	set_lowered(&"dead", true)
