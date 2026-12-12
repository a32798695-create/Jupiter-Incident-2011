class_name GPPlayer
extends CharacterBody3D
## First-person player (docs §4.5). Root of res://scenes/player/player.tscn,
## group "player", physics layer 2 / mask 1, sets GameState.player.
##
## Public API (contract):
##   take_damage(amount, source_position = Vector3.INF, kind = &"generic")
##   heal(amount) · get_camera() -> Camera3D · is_dead() -> bool
## Extra (Gameplay): set_input_locked(), teleport_to(), look_at_point(),
##   start_eating(), pickup_blaster(), equip_blaster(), get_survival() ...
##
## Movement runs at the physics rate; the camera Head is top_level and
## interpolated between physics ticks in _process, so the view is smooth on
## 90/120 Hz screens. Look input comes from InputHub.consume_look_delta().

signal died(reason: StringName)
signal landed(impact: float)
signal footstep_played(sprinting: bool)

const LAYER_PLAYER: int = 1 << 1
const MASK_WORLD: int = 1
## Minimum feedback strength of a key hit (see hit_impact()).
const KEY_HIT_IMPACT := 0.75

@export_group("Movement")
@export var walk_speed: float = 3.6
@export var sprint_speed: float = 6.0
@export var ground_acceleration: float = 30.0
@export var ground_deceleration: float = 38.0
@export var air_acceleration: float = 6.5
@export var gravity: float = 15.0
@export var jump_velocity: float = 4.9
@export var coyote_time: float = 0.12
@export var jump_buffer_time: float = 0.13
@export var step_height: float = 0.32
@export var eye_height: float = 1.65
@export_group("Look")
@export var pitch_limit_deg: float = 85.0
@export_group("Footsteps")
@export var walk_stride: float = 1.25
@export var sprint_stride: float = 1.8
@export var footstep_volume_db: float = -9.0
@export_group("Damage")
@export var invulnerability_time: float = 0.8

@onready var head: Node3D = $Head
@onready var camera_rig: GPCameraRig = $Head/CameraRig
@onready var camera: Camera3D = $Head/CameraRig/Camera3D
@onready var flashlight: GPFlashlight = $Head/CameraRig/Camera3D/Flashlight
@onready var viewmodel: GPViewmodel = $Head/CameraRig/Camera3D/Viewmodel
@onready var survival: GPSurvival = $Survival
@onready var interactor: GPInteractor = $Interactor
@onready var blaster: GPBlasterController = $BlasterController
@onready var eater: GPEatController = $EatController

## Movement state read by the viewmodel / camera rig.
var bob_phase: float = 0.0
var bob_amount: float = 0.0
var sprint_t: float = 0.0

var _yaw := 0.0
var _pitch := 0.0
var _input_locks: Dictionary = {}
var _speed_mults: Dictionary = {}
var _dead := false
var _death_reason: StringName = &""
var _invuln := 0.0
var _prev_pos := Vector3.ZERO
var _curr_pos := Vector3.ZERO
var _coyote := 0.0
var _jump_buffer := 0.0
var _was_on_floor := true
var _air_min_vy := 0.0
var _step_index := 0
var _step_smooth := 0.0
var _last_look := Vector2.ZERO
var _aim_nudge := Vector2.ZERO
var _sprinting := false
var _strafe := 0.0
var _heartbeat_loop := -1
var _breath_loop := -1
var _no_snap_ticks := 0
var _floor_snap := 0.35
var _capsule_radius := 0.35
var _step_ray := PhysicsRayQueryParameters3D.new()


func _ready() -> void:
	add_to_group(&"player")
	collision_layer = LAYER_PLAYER
	collision_mask = MASK_WORLD
	floor_max_angle = deg_to_rad(46.0)
	floor_snap_length = _floor_snap
	floor_constant_speed = true
	var cs := get_node_or_null(^"CollisionShape3D") as CollisionShape3D
	if cs and cs.shape is CapsuleShape3D:
		_capsule_radius = (cs.shape as CapsuleShape3D).radius
	_step_ray.collision_mask = MASK_WORLD
	_step_ray.exclude = [get_rid()]
	_yaw = global_rotation.y
	_pitch = 0.0
	rotation = Vector3(0.0, _yaw, 0.0)
	_reset_interpolation()
	blaster.setup(viewmodel)
	eater.setup(self, viewmodel)
	survival.depleted.connect(_on_survival_depleted)
	survival.drain_damage_tick.connect(_on_drain_damage_tick)
	Events.stat_critical.connect(_on_stat_critical)
	GameState.player = self
	_update_head(0.0)
	Events.player_spawned.emit(self)


func _exit_tree() -> void:
	_stop_loops()
	if GameState.player == self:
		GameState.player = null


# --- contract API ----------------------------------------------------------------

func take_damage(amount: float, source_position: Vector3 = Vector3.INF, kind: StringName = &"generic") -> void:
	if _dead or amount <= 0.0:
		return
	if _invuln > 0.0:
		return
	_invuln = invulnerability_time
	Events.player_damaged.emit(amount, source_position, kind)
	var impact := hit_impact(amount, kind)
	camera_rig.add_trauma(clampf(0.32 + impact * 0.3125, 0.0, 0.85))
	camera_rig.flinch(source_position, clampf(impact, 0.4, 1.4))
	viewmodel.kick(0.6)
	Events.haptic_requested.emit(90, clampf(impact * 0.625, 0.35, 1.0))
	AudioManager.play_sfx(&"hurt", null, 0.0, randf_range(0.92, 1.08))
	survival.apply_damage(amount, kind) # may emit depleted -> _die()


## Feedback strength of a hit (1.0 = a 25 HP blow). A key ram is a physical
## impact, so it keeps its punch although it only costs a few HP.
static func hit_impact(amount: float, kind: StringName) -> float:
	var k := amount / 25.0
	if kind == &"key":
		k = maxf(k, KEY_HIT_IMPACT)
	return k


func heal(amount: float) -> void:
	if _dead or amount <= 0.0:
		return
	survival.heal(amount)
	Events.player_healed.emit(amount)


func get_camera() -> Camera3D:
	return camera


func is_dead() -> bool:
	return _dead


# --- extra API --------------------------------------------------------------------

func get_camera_rig() -> GPCameraRig:
	return camera_rig


func get_survival() -> GPSurvival:
	return survival


func get_death_reason() -> StringName:
	return _death_reason


## Look delta (degrees) applied this frame; used by the viewmodel sway.
func get_last_look_delta() -> Vector2:
	return _last_look


## Aim-assist magnetism (degrees, x = yaw right, y = pitch down).
func add_aim_nudge(delta_deg: Vector2) -> void:
	_aim_nudge += delta_deg


## Locks movement/look/actions while any reason is active (&"minigame", &"cutscene"...).
func set_input_locked(reason: StringName, locked: bool) -> void:
	if locked:
		_input_locks[reason] = true
	else:
		_input_locks.erase(reason)


func is_input_enabled() -> bool:
	return _input_locks.is_empty()


## Movement speed multiplier per reason (1.0 removes it).
func set_speed_multiplier(reason: StringName, mult: float) -> void:
	if is_equal_approx(mult, 1.0):
		_speed_mults.erase(reason)
	else:
		_speed_mults[reason] = mult


func is_sprinting() -> bool:
	return _sprinting


func get_yaw() -> float:
	return _yaw


func get_pitch() -> float:
	return _pitch


## Sets the view angles (radians).
func set_look(yaw: float, pitch: float) -> void:
	_yaw = wrapf(yaw, -PI, PI)
	_pitch = clampf(pitch, -deg_to_rad(pitch_limit_deg), deg_to_rad(pitch_limit_deg))
	rotation = Vector3(0.0, _yaw, 0.0)
	_update_head(0.0)


## Turns the view towards a world point.
func look_at_point(p: Vector3) -> void:
	var eye := global_position + Vector3(0.0, eye_height, 0.0)
	var d := p - eye
	if d.length_squared() < 0.0001:
		return
	set_look(atan2(-d.x, -d.z), atan2(d.y, Vector2(d.x, d.z).length()))


## Instantly moves the player (feet position) and resets interpolation.
func teleport_to(feet_position: Vector3, yaw: float = NAN) -> void:
	global_position = feet_position
	velocity = Vector3.ZERO
	if not is_nan(yaw):
		_yaw = wrapf(yaw, -PI, PI)
		rotation = Vector3(0.0, _yaw, 0.0)
	_reset_interpolation()
	_update_head(0.0)


func get_eye_position() -> Vector3:
	return camera.global_position


func can_interact() -> bool:
	return not _dead and is_input_enabled() and not eater.is_eating() and not blaster.is_busy()


func can_eat() -> bool:
	return can_interact()


func can_pickup_weapon() -> bool:
	return not blaster.has_weapon()


func has_weapon() -> bool:
	return blaster.has_weapon()


func is_eating() -> bool:
	return eater.is_eating()


func start_eating(item: GPFoodItem) -> bool:
	if not can_eat():
		return false
	return eater.start(item)


## Called by GPWeaponPickup.
func pickup_blaster(pickup: Node) -> void:
	if blaster.has_weapon():
		return
	if pickup and pickup.has_method(&"take"):
		pickup.call(&"take")
	AudioManager.play_sfx(&"pickup_item", null, -4.0)
	equip_blaster(true)


func equip_blaster(animated: bool = true) -> void:
	blaster.equip(animated)


## Debug / tests: instant death with a reason.
func kill(reason: StringName = &"generic") -> void:
	_die(reason)


# --- frame update ------------------------------------------------------------------

func _process(delta: float) -> void:
	var look := InputHub.consume_look_delta()
	if not is_input_enabled() or _dead:
		look = Vector2.ZERO
	_last_look = look
	var nudge := _aim_nudge
	_aim_nudge = Vector2.ZERO
	_yaw = wrapf(_yaw - deg_to_rad(look.x + nudge.x), -PI, PI)
	var lim := deg_to_rad(pitch_limit_deg)
	_pitch = clampf(_pitch - deg_to_rad(look.y + nudge.y), -lim, lim)
	_step_smooth = lerpf(_step_smooth, 0.0, 1.0 - exp(-16.0 * delta))
	_update_head(Engine.get_physics_interpolation_fraction())
	camera_rig.set_motion_state(bob_phase, bob_amount, sprint_t, _strafe)
	if _invuln > 0.0:
		_invuln -= delta
	if is_input_enabled() and not _dead and Input.is_action_just_pressed(&"flashlight"):
		flashlight.toggle()


func _update_head(frac: float) -> void:
	if head == null:
		return
	var p := _prev_pos.lerp(_curr_pos, clampf(frac, 0.0, 1.0))
	head.global_transform = Transform3D(Basis.from_euler(Vector3(_pitch, _yaw, 0.0)), p + Vector3(0.0, eye_height + _step_smooth, 0.0))


func _reset_interpolation() -> void:
	_prev_pos = global_position
	_curr_pos = global_position


func _physics_process(delta: float) -> void:
	if _dead:
		velocity.x = move_toward(velocity.x, 0.0, 12.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 12.0 * delta)
		velocity.y -= gravity * delta
		move_and_slide()
		_prev_pos = _curr_pos
		_curr_pos = global_position
		return

	var enabled := is_input_enabled()
	var input := InputHub.get_move_vector() if enabled else Vector2.ZERO
	var wish := Basis(Vector3.UP, _yaw) * Vector3(input.x, 0.0, input.y)
	var forward_amount := -input.y
	_sprinting = enabled and Input.is_action_pressed(&"sprint") and forward_amount > 0.35 \
		and not blaster.is_firing() and not eater.is_eating()
	var mult := 1.0
	for m: float in _speed_mults.values():
		mult *= m
	var speed := (sprint_speed if _sprinting else walk_speed) * mult
	var target := wish * speed
	var on_floor := is_on_floor()
	var accel := air_acceleration
	if on_floor:
		accel = ground_acceleration if target.length_squared() > 0.01 else ground_deceleration
	var hv := Vector3(velocity.x, 0.0, velocity.z).move_toward(target, accel * delta)
	velocity.x = hv.x
	velocity.z = hv.z

	if on_floor:
		_coyote = coyote_time
	else:
		_coyote -= delta
		velocity.y -= gravity * delta
		_air_min_vy = minf(_air_min_vy, velocity.y)
	_jump_buffer -= delta
	if enabled and Input.is_action_just_pressed(&"jump"):
		_jump_buffer = jump_buffer_time
	if _jump_buffer > 0.0 and _coyote > 0.0 and not eater.is_eating():
		velocity.y = jump_velocity
		_jump_buffer = 0.0
		_coyote = 0.0
		on_floor = false
		AudioManager.play_sfx(&"jump", global_position, -8.0)
		camera_rig.punch(-0.6)

	if on_floor:
		_try_step_up(delta)
	if _no_snap_ticks > 0:
		_no_snap_ticks -= 1
		floor_snap_length = 0.0
		move_and_slide()
		floor_snap_length = _floor_snap
		if is_on_floor():
			_no_snap_ticks = 0
	else:
		move_and_slide()

	var now_floor := is_on_floor()
	if now_floor and not _was_on_floor:
		_on_landed(-_air_min_vy)
	if now_floor:
		_air_min_vy = 0.0
	_was_on_floor = now_floor
	rotation = Vector3(0.0, _yaw, 0.0)

	# Head-bob phase & footsteps (one step every PI of phase).
	var real := get_real_velocity()
	var hs := Vector2(real.x, real.z).length()
	var sprint_target := 1.0 if (_sprinting and hs > walk_speed * 0.8) else 0.0
	sprint_t = move_toward(sprint_t, sprint_target, delta * 4.0)
	var bob_target := clampf(hs / walk_speed, 0.0, 1.45) if now_floor else 0.0
	bob_amount = lerpf(bob_amount, bob_target, 1.0 - exp(-9.0 * delta))
	if now_floor and hs > 0.35:
		var stride := lerpf(walk_stride, sprint_stride, sprint_t)
		bob_phase += hs * delta * PI / stride
		var idx := floori(bob_phase / PI)
		if idx != _step_index:
			_step_index = idx
			_footstep()
	_strafe = input.x if now_floor else 0.0

	_prev_pos = _curr_pos
	_curr_pos = global_position


## Climbs small steps (<= step_height) the capsule would otherwise stop at:
## when blocked, a ray ahead finds the step top; the body is lifted just above
## it (camera smoothed) and floor snapping is suspended for a few ticks so the
## regular move_and_slide carries it onto the step.
func _try_step_up(delta: float) -> void:
	var motion := Vector3(velocity.x, 0.0, velocity.z) * delta
	if motion.length_squared() < 0.000001 or velocity.y > 0.1:
		return
	var xf := global_transform
	if not test_move(xf, motion):
		return
	var dir := motion.normalized()
	var ahead := xf.origin + dir * (_capsule_radius + 0.1)
	_step_ray.from = ahead + Vector3.UP * (step_height + 0.05)
	_step_ray.to = ahead + Vector3.UP * 0.01
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(_step_ray)
	if hit.is_empty():
		return
	var top: Vector3 = hit.get("position", xf.origin)
	var n: Vector3 = hit.get("normal", Vector3.UP)
	var h := top.y - xf.origin.y
	if h < 0.03 or h > step_height or n.angle_to(Vector3.UP) > floor_max_angle:
		return
	var lift := Vector3(0.0, h + 0.015, 0.0)
	if test_move(xf, lift):
		return
	var lifted := xf.translated(lift)
	if test_move(lifted, dir * 0.12):
		return
	global_position = lifted.origin
	_step_smooth -= lift.y
	velocity.y = 0.0
	_no_snap_ticks = 8


func _footstep() -> void:
	var vol := footstep_volume_db + (4.0 if sprint_t > 0.5 else 0.0)
	AudioManager.play_sfx(&"footstep_metal", global_position, vol, randf_range(0.9, 1.1))
	footstep_played.emit(sprint_t > 0.5)


func _on_landed(fall_speed: float) -> void:
	_step_index = floori(bob_phase / PI)
	if fall_speed < 1.5:
		return
	var impact := clampf((fall_speed - 1.5) / 7.0, 0.0, 1.0)
	camera_rig.land(impact)
	viewmodel.on_landed(impact)
	AudioManager.play_sfx(&"land", global_position, lerpf(-12.0, -2.0, impact))
	if impact > 0.3:
		Events.haptic_requested.emit(30, 0.4 * impact)
	landed.emit(impact)


# --- survival / death ------------------------------------------------------------------

func _on_drain_damage_tick(amount: float, kind: StringName) -> void:
	if _dead:
		return
	Events.player_damaged.emit(amount, Vector3.INF, kind)
	camera_rig.add_trauma(0.12 if kind == &"starvation" else 0.22)
	if kind == &"suffocation":
		AudioManager.play_sfx(&"gasp", null, -2.0, randf_range(0.95, 1.05))
		Events.haptic_requested.emit(60, 0.5)


func _on_survival_depleted(reason: StringName) -> void:
	_die(reason)


func _on_stat_critical(stat: StringName, critical: bool) -> void:
	if _dead:
		return
	if stat == &"health":
		if critical and _heartbeat_loop < 0:
			_heartbeat_loop = AudioManager.start_loop(&"heartbeat", null, -4.0)
		elif not critical and _heartbeat_loop >= 0:
			AudioManager.stop_loop(_heartbeat_loop, 0.8)
			_heartbeat_loop = -1
	elif stat == &"oxygen":
		if critical and _breath_loop < 0:
			_breath_loop = AudioManager.start_loop(&"breath_low_oxygen", null, -3.0)
		elif not critical and _breath_loop >= 0:
			AudioManager.stop_loop(_breath_loop, 1.0)
			_breath_loop = -1


func _stop_loops() -> void:
	if _heartbeat_loop >= 0:
		AudioManager.stop_loop(_heartbeat_loop, 0.5)
		_heartbeat_loop = -1
	if _breath_loop >= 0:
		AudioManager.stop_loop(_breath_loop, 0.5)
		_breath_loop = -1


func _die(reason: StringName) -> void:
	if _dead:
		return
	_dead = true
	_death_reason = reason
	set_input_locked(&"dead", true)
	interactor.clear()
	eater.abort()
	blaster.on_player_died()
	survival.simulate = false
	camera_rig.play_death()
	_stop_loops()
	AudioManager.play_sfx(&"death")
	Events.haptic_requested.emit(400, 1.0)
	GameState.add_stat("deaths")
	InputHub.set_mouse_captured(false)
	died.emit(reason)
	Events.player_died.emit(reason)
