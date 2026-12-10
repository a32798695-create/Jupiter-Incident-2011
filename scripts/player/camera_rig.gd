class_name GPCameraRig
extends Node3D
## Procedural first-person camera motion, composed every frame into this node's
## local transform (child of the player's interpolated Head):
##   head-bob synced to footsteps, strafe roll, sprint FOV kick, landing dip,
##   trauma-based shake (Events.camera_shake_requested + own calls), damage
##   flinch away from the source, recoil punch, chewing bob and the death fall.

@export_group("Field of view")
@export var base_fov: float = 75.0
@export var sprint_fov_kick: float = 7.0
@export var fov_smoothing: float = 7.0

@export_group("Head bob")
@export var bob_vertical: float = 0.032
@export var bob_horizontal: float = 0.02
@export var bob_roll_deg: float = 0.35
@export var strafe_roll_deg: float = 1.3

@export_group("Shake")
@export var shake_max_angles_deg: Vector3 = Vector3(2.6, 3.0, 4.2)
@export var shake_max_offset: float = 0.03
@export var shake_frequency: float = 22.0
@export var trauma_decay: float = 1.35

@export_group("Death")
@export var death_fall_height: float = 1.32
@export var death_duration: float = 1.15

var _camera: Camera3D
var _noise := FastNoiseLite.new()
var _time := 0.0
var _trauma := 0.0
var _trauma_hold := 0.0

## Rotation springs in radians (x pitch, y yaw, z roll).
var _flinch := GPSpring.new(140.0, 13.0, 0.35)
var _punch := GPSpring.new(260.0, 22.0, 0.2)
## Position spring (y = landing dip, z = small push).
var _land := GPSpring.new(150.0, 17.0, 0.25)

var _bob_phase := 0.0
var _bob_amount := 0.0
var _sprint_t := 0.0
var _strafe := 0.0
var _strafe_smoothed := 0.0

var _chew_time := 0.0
var _chew_duration := 0.0

var _death_t := 0.0
var _dead := false
var _death_roll_sign := 1.0
var _fov_extra := 0.0


func _ready() -> void:
	_camera = get_node_or_null(^"Camera3D") as Camera3D
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 1.0
	_noise.seed = randi()
	if _camera:
		_camera.fov = base_fov
	Events.camera_shake_requested.connect(_on_camera_shake_requested)


func get_camera() -> Camera3D:
	return _camera


## Called by the player every frame with its movement state.
## bob_phase advances by PI per footstep; bob_amount 0..~1.5; strafe -1..1.
func set_motion_state(bob_phase: float, bob_amount: float, sprint_t: float, strafe: float) -> void:
	_bob_phase = bob_phase
	_bob_amount = bob_amount
	_sprint_t = sprint_t
	_strafe = strafe


## Adds shake trauma (0..1). `hold` keeps it from decaying for that long.
func add_trauma(amount: float, hold: float = 0.0) -> void:
	_trauma = clampf(_trauma + maxf(amount, 0.0), 0.0, 1.0)
	_trauma_hold = maxf(_trauma_hold, hold)


func get_trauma() -> float:
	return _trauma


## Damage flinch: the view is knocked away from `source_position`
## (Vector3.INF = random direction).
func flinch(source_position: Vector3, strength: float = 1.0) -> void:
	var dir_local := Vector3.ZERO
	if source_position.is_finite() and is_inside_tree():
		var to_src := source_position - global_position
		if to_src.length_squared() > 0.0001:
			dir_local = global_basis.inverse() * to_src.normalized()
	if dir_local == Vector3.ZERO:
		dir_local = Vector3(randf_range(-1.0, 1.0), randf_range(-0.3, 0.3), -1.0).normalized()
	var s := 5.2 * strength
	# Hit from the right (+x) -> yaw left (+yaw) and roll left; from the front (-z) -> pitch up.
	var imp := Vector3(
		clampf(-dir_local.z, -1.0, 1.0) * 0.9 + randf_range(-0.2, 0.2),
		clampf(dir_local.x, -1.0, 1.0),
		clampf(dir_local.x, -1.0, 1.0) * 1.3
	)
	_flinch.impulse(imp * s)


## Recoil camera punch in degrees (pitch up positive).
func punch(pitch_deg: float, yaw_deg: float = 0.0, roll_deg: float = 0.0) -> void:
	_punch.impulse(Vector3(deg_to_rad(pitch_deg), deg_to_rad(yaw_deg), deg_to_rad(roll_deg)) * 22.0)


## Landing dip. impact 0..1 (1 = hard landing).
func land(impact: float) -> void:
	var i := clampf(impact, 0.0, 1.0)
	_land.impulse(Vector3(0.0, -1.25 * i - 0.25, 0.0))
	_flinch.impulse(Vector3(-0.35 * i, 0.0, randf_range(-0.12, 0.12) * i))


## Short chewing bob (eating).
func chew(duration: float = 0.38) -> void:
	_chew_time = 0.0
	_chew_duration = duration


## Temporary FOV offset (e.g. equip zoom); smoothed.
func set_fov_offset(deg: float) -> void:
	_fov_extra = deg


func play_death() -> void:
	if _dead:
		return
	_dead = true
	_death_roll_sign = -1.0 if randf() < 0.5 else 1.0
	add_trauma(0.5)
	var tw := create_tween()
	tw.tween_method(_set_death_t, 0.0, 1.0, death_duration).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)


func reset_death() -> void:
	_dead = false
	_death_t = 0.0


func _set_death_t(t: float) -> void:
	_death_t = t


func _on_camera_shake_requested(strength: float, duration: float) -> void:
	add_trauma(clampf(strength, 0.0, 1.0), maxf(duration - 0.25, 0.0))


func _process(delta: float) -> void:
	_time += delta
	# --- trauma decay ---
	if _trauma_hold > 0.0:
		_trauma_hold -= delta
	else:
		_trauma = maxf(_trauma - trauma_decay * delta, 0.0)
	var shake := _trauma * _trauma
	var f := _time * shake_frequency
	var shake_rot := Vector3(
		_noise.get_noise_2d(f, 11.0) * deg_to_rad(shake_max_angles_deg.x),
		_noise.get_noise_2d(f, 37.0) * deg_to_rad(shake_max_angles_deg.y),
		_noise.get_noise_2d(f, 73.0) * deg_to_rad(shake_max_angles_deg.z)
	) * shake
	var shake_pos := Vector3(
		_noise.get_noise_2d(f, 101.0),
		_noise.get_noise_2d(f, 131.0),
		0.0
	) * shake_max_offset * shake

	# --- springs ---
	var flinch_rot := _flinch.step(delta)
	var punch_rot := _punch.step(delta)
	var land_pos := _land.step(delta)

	# --- head bob (footstep at phase = k*PI: head lowest at heel strike) ---
	var amt := _bob_amount
	var bob_pos := Vector3(
		sin(_bob_phase) * bob_horizontal * amt,
		-cos(_bob_phase * 2.0) * bob_vertical * amt * 0.5 - bob_vertical * amt * 0.5,
		0.0
	)
	var bob_rot := Vector3(0.0, 0.0, sin(_bob_phase) * deg_to_rad(bob_roll_deg) * amt)
	_strafe_smoothed = lerpf(_strafe_smoothed, _strafe, 1.0 - exp(-8.0 * delta))
	bob_rot.z += -_strafe_smoothed * deg_to_rad(strafe_roll_deg)

	# --- chewing ---
	var chew_pos := Vector3.ZERO
	if _chew_duration > 0.0:
		_chew_time += delta
		if _chew_time >= _chew_duration:
			_chew_duration = 0.0
		else:
			var k := 1.0 - _chew_time / _chew_duration
			chew_pos.y = sin(_chew_time * TAU * 7.5) * 0.0055 * k
			bob_rot.x += sin(_chew_time * TAU * 7.5 + 0.6) * deg_to_rad(0.45) * k

	# --- death fall ---
	var death_pos := Vector3.ZERO
	var death_rot := Vector3.ZERO
	if _dead:
		death_pos = Vector3(0.12 * _death_t * _death_roll_sign, -death_fall_height * _death_t, 0.1 * _death_t)
		death_rot = Vector3(deg_to_rad(18.0) * _death_t, deg_to_rad(10.0) * _death_t * _death_roll_sign, deg_to_rad(72.0) * _death_t * _death_roll_sign)

	var rot := shake_rot + flinch_rot + punch_rot + bob_rot + death_rot
	var pos := shake_pos + land_pos + bob_pos + chew_pos + death_pos
	transform = Transform3D(Basis.from_euler(rot), pos)

	# --- FOV ---
	if _camera:
		var target_fov := base_fov + sprint_fov_kick * _sprint_t + _fov_extra
		_camera.fov = lerpf(_camera.fov, target_fov, 1.0 - exp(-fov_smoothing * delta))
