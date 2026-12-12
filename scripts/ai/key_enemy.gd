class_name AIKeyEnemy
extends CharacterBody3D
## ============================================================================
##  Flying cursed key with a human face (contract: docs/ARCHITECTURE.md §4.6).
##  OWNER: Subagent_AI_Cutscenes_Audio.
##
##  States: SPAWN (burst out of a breach) -> CHASE (navmesh / direct) ->
##  CIRCLE (orbit + strafe around the player) -> WINDUP (shake + red glow +
##  voice, ~0.45 s) -> LUNGE (dash at the player's head) -> RECOIL (+ cooldown)
##  STAGGER on hit (knockback + white flash), DEATH (VFX + sfx + signals).
##
##  Performance (70 alive keys on mobile):
##   * swarm coordinator (static, once per physics frame) assigns LOD tiers by
##     distance/visibility and the fly-loop sound to the nearest 4 keys;
##   * AI "think" runs every 1/2/4 physics frames by tier, far keys move_and_slide
##     every 3rd frame, visual animation only for on-screen near keys;
##   * NavigationAgent3D RVO avoidance (3D) separates the swarm;
##   * shared overlay material (instance uniforms) only while glowing/flashing,
##     LOD bias, no shadows below ULTRA, no per-frame allocations in hot paths.
## ============================================================================

## Emitted once when the key dies (before it is freed).
signal died

enum State { SPAWN, CHASE, CIRCLE, WINDUP, LUNGE, RECOIL, STAGGER, DEATH }

const OVERLAY_SHADER := preload("res://scenes/enemies/key_overlay.gdshader")
## Max keys winding up / lunging at the same time (fairness).
const MAX_ATTACKERS := 3
## Keys that get the looping fly sound.
const FLY_LOOP_VOICES := 4
const STATE_NAMES := ["SPAWN", "CHASE", "CIRCLE", "WINDUP", "LUNGE", "RECOIL", "STAGGER", "DEATH"]

@export_group("Stats")
@export var max_hp: float = 30.0
## HP a key takes off the player per hit (with ~0.8 s i-frames: 25 hits to die).
@export var attack_damage: float = 4.0
## Minimum time between two attacks of this key (contract: >= 1.5 s).
@export var attack_cooldown: float = 1.6
@export_group("Movement")
@export var chase_speed: float = 4.6
@export var circle_speed: float = 3.3
@export var lunge_speed: float = 11.5
@export var acceleration: float = 10.0
@export var fly_height_min: float = 1.2
@export var fly_height_max: float = 2.0
## Distance (with line of sight) at which the key starts circling.
@export var engage_distance: float = 7.0
@export var attack_range: float = 5.5
@export var circle_radius_min: float = 2.4
@export var circle_radius_max: float = 4.0
@export_group("Attack")
@export var windup_time: float = 0.45
@export var lunge_max_time: float = 0.55
@export var recoil_time: float = 0.5
@export var stagger_time: float = 0.32
@export var contact_radius: float = 0.62
@export_group("Visual")
@export var model_size: float = 0.7
## Lower = switch to the simpler import LODs sooner.
@export var lod_bias: float = 0.55
@export var debug_log: bool = false

# ----------------------------------------------------------------- swarm (static)
static var alive_keys: Array[AIKeyEnemy] = []
static var _attackers: int = 0
static var _overlay_mat: ShaderMaterial = null
## Shared readable body materials (per source material): the glb's fully
## metallic/rough brass reads black under dim interior light without
## reflections, so keys use a less metallic copy with a faint rim light.
static var _body_mats: Dictionary = {}
static var _swarm_frame: int = -1
static var _swarm_timer: float = 0.0
static var _ray: PhysicsRayQueryParameters3D = null
static var _listener: Vector3 = Vector3.ZERO

var hp: float = 30.0
var state: int = State.CHASE

var _state_t: float = 0.0
var _cooldown: float = 0.8
var _think_acc: float = 0.0
var _frame: int = 0
var _stagger_offset: int = 0
var _tier: int = 0
var _onscreen: bool = true
var _has_token: bool = false
var _dead: bool = false

var _player: Node3D = null
var _cam: Node3D = null
var _player_check_t: float = 0.0
var _head: Vector3 = Vector3.ZERO
var _feet_y: float = 0.0
var _dist: float = 99.0
var _has_los: bool = false
var _no_los_t: float = 0.0
var _los_t: float = 0.0
var _repath_t: float = 0.0
var _nav_ok: bool = false

var _desired_vel: Vector3 = Vector3.ZERO
var _safe_vel: Vector3 = Vector3.ZERO
var _safe_valid: bool = false
var _knock: Vector3 = Vector3.ZERO
var _lunge_dir: Vector3 = Vector3.FORWARD
var _circle_angle: float = 0.0
var _circle_dir: float = 1.0
var _circle_radius: float = 3.0
var _circle_radius_eff: float = 3.0
var _circle_time: float = 1.5
var _circle_check_t: float = 0.0
var _phase: float = 0.0
var _height_freq: Vector2 = Vector2(0.5, 0.83)
var _voice_t: float = 3.0
var _twitch_t: float = 1.5
var _twitch: Vector3 = Vector3.ZERO
var _spin_axis: Vector3 = Vector3.RIGHT
var _spin_speed: float = 0.0
var _glow: float = 0.0
var _flash: float = 0.0
var _overlay_on: bool = false
var _fly_loop: int = -1
var _time: float = 0.0

@onready var _visual: Node3D = $Visual
@onready var _agent: NavigationAgent3D = $NavigationAgent3D
@onready var _light: OmniLight3D = $Visual/WindupLight
@onready var _notifier: VisibleOnScreenNotifier3D = $ScreenNotifier
var _meshes: Array[MeshInstance3D] = []


func _ready() -> void:
	add_to_group(&"enemy")
	hp = max_hp
	_phase = randf() * TAU
	_height_freq = Vector2(randf_range(0.35, 0.6), randf_range(0.7, 1.1))
	_stagger_offset = randi() % 4
	_circle_dir = 1.0 if randf() < 0.5 else -1.0
	_circle_radius = randf_range(circle_radius_min, circle_radius_max)
	_circle_radius_eff = _circle_radius
	_voice_t = randf_range(1.5, 6.0)
	_twitch_t = randf_range(0.8, 2.5)
	_build_model()
	_agent.velocity_computed.connect(_on_velocity_computed)
	_agent.path_height_offset = -0.5 * (fly_height_min + fly_height_max)
	_notifier.screen_entered.connect(func() -> void: _onscreen = true)
	_notifier.screen_exited.connect(func() -> void: _onscreen = false)
	if Events.quality_changed.is_connected(_on_quality_changed) == false:
		Events.quality_changed.connect(_on_quality_changed)
	alive_keys.append(self)
	if _ray == null:
		_ray = PhysicsRayQueryParameters3D.new()
		_ray.collision_mask = 1
		_ray.hit_from_inside = false
	_find_player()


func _exit_tree() -> void:
	_release_token()
	alive_keys.erase(self)
	if _fly_loop >= 0:
		AudioManager.stop_loop(_fly_loop, 0.2)
		_fly_loop = -1


# ============================================================================
#  Public API (contract)
# ============================================================================

## Damage from the player's weapon. hit_normal points out of the key surface.
func take_damage(amount: float, hit_position: Vector3, hit_normal: Vector3) -> void:
	if _dead:
		return
	hp -= amount
	VFX.spawn(&"key_hit", hit_position, hit_normal if hit_normal.length_squared() > 0.001 else Vector3.UP)
	AudioManager.play_sfx(&"key_hit", hit_position)
	if hp <= 0.0:
		_die()
		return
	var away := -hit_normal
	if away.length_squared() < 0.001:
		away = global_position - hit_position
	away.y = maxf(away.y, -0.2)
	_knock = away.normalized() * 4.8 + Vector3.UP * 0.6
	_flash = 1.0
	_spin_axis = Vector3(randf() - 0.5, randf() - 0.5, randf() - 0.5).normalized()
	_spin_speed = 9.0
	_enter(State.STAGGER)


func is_dead() -> bool:
	return _dead


## Called by the wave spawner right after placing the key at a breach.
func spawn_burst(direction: Vector3) -> void:
	var d := direction
	if d.length_squared() < 0.001:
		d = Vector3.FORWARD
	velocity = d.normalized() * randf_range(6.5, 8.5) + Vector3.UP * randf_range(0.2, 1.0)
	_spin_axis = Vector3(randf() - 0.5, randf() - 0.5, randf() - 0.5).normalized()
	_spin_speed = randf_range(10.0, 16.0)
	_enter(State.SPAWN)
	if randf() < 0.35:
		_voice_t = randf_range(0.2, 0.8)


func get_state_name() -> String:
	return STATE_NAMES[state]


# ============================================================================
#  Swarm coordinator (static, once per physics frame)
# ============================================================================
static func _swarm_update(delta: float, any_key: AIKeyEnemy) -> void:
	_swarm_timer -= delta
	if _swarm_timer > 0.0:
		return
	_swarm_timer = 0.25
	var cam := any_key.get_viewport().get_camera_3d()
	if cam != null:
		_listener = cam.global_position
	elif any_key._player != null and is_instance_valid(any_key._player):
		_listener = any_key._player.global_position
	# tiers + nearest keys for the fly loops (partial selection, no allocations beyond 4 slots)
	var best: Array[AIKeyEnemy] = [null, null, null, null]
	var best_d := PackedFloat32Array([INF, INF, INF, INF])
	for k in alive_keys:
		if k._dead:
			continue
		var d := k.global_position.distance_to(_listener)
		k._dist_listener_update(d)
		var slot := -1
		for i in FLY_LOOP_VOICES:
			if d < best_d[i]:
				slot = i
				break
		if slot >= 0:
			for j in range(FLY_LOOP_VOICES - 1, slot, -1):
				best_d[j] = best_d[j - 1]
				best[j] = best[j - 1]
			best_d[slot] = d
			best[slot] = k
	for k in alive_keys:
		var want := best.has(k) and k.global_position.distance_to(_listener) < 16.0
		if want and k._fly_loop < 0:
			k._fly_loop = AudioManager.start_loop(&"key_fly_loop", k.global_position, -2.0)
		elif not want and k._fly_loop >= 0:
			AudioManager.stop_loop(k._fly_loop, 0.35)
			k._fly_loop = -1


func _dist_listener_update(d: float) -> void:
	if d < 13.0:
		_tier = 0
	elif d < 24.0:
		_tier = 1
	else:
		_tier = 2
	if not _onscreen and _tier == 0 and d > 6.0:
		_tier = 1


# ============================================================================
#  Physics / AI
# ============================================================================
func _physics_process(delta: float) -> void:
	if _dead:
		return
	var pf := Engine.get_physics_frames()
	if pf != _swarm_frame:
		_swarm_frame = pf
		_swarm_update(delta, self)
	_time += delta
	_frame += 1
	_think_acc += delta
	var interval := 1 if _tier == 0 else (2 if _tier == 1 else 4)
	var urgent := state == State.WINDUP or state == State.LUNGE or state == State.RECOIL or state == State.STAGGER or state == State.SPAWN
	if urgent or (_frame + _stagger_offset) % interval == 0:
		_think(_think_acc)
		_think_acc = 0.0
	_move(delta)


func _find_player() -> void:
	var p: Node3D = GameState.player
	if p == null or not is_instance_valid(p):
		var arr := get_tree().get_nodes_in_group(&"player")
		p = arr[0] as Node3D if arr.size() > 0 else null
	_player = p
	_cam = null
	if _player != null and _player.has_method(&"get_camera"):
		_cam = _player.call(&"get_camera") as Node3D


func _update_target(dt: float) -> bool:
	_player_check_t -= dt
	if _player == null or not is_instance_valid(_player) or _player_check_t <= 0.0:
		_player_check_t = 0.5
		_find_player()
	if _player == null:
		return false
	if _cam != null and is_instance_valid(_cam):
		_head = _cam.global_position
	else:
		_head = _player.global_position + Vector3(0, 1.6, 0)
	_feet_y = _player.global_position.y
	_dist = global_position.distance_to(_head)
	return true


func _check_los(dt: float) -> void:
	_los_t -= dt
	if _los_t > 0.0:
		return
	_los_t = randf_range(0.22, 0.4) * (1.0 if _tier == 0 else 2.0)
	_ray.from = global_position
	_ray.to = _head
	var hit := get_world_3d().direct_space_state.intersect_ray(_ray)
	_has_los = hit.is_empty()


func _desired_height() -> float:
	var u := 0.5 + 0.32 * sin(_time * _height_freq.x + _phase) + 0.18 * sin(_time * _height_freq.y * 1.7 + _phase * 2.3)
	return _feet_y + lerpf(fly_height_min, fly_height_max, clampf(u, 0.0, 1.0))


func _think(dt: float) -> void:
	_state_t += dt
	_cooldown -= dt
	_flash = maxf(0.0, _flash - dt * 6.0)
	if not _update_target(dt):
		_desired_vel = Vector3.ZERO
		return
	_check_los(dt)
	_no_los_t = 0.0 if _has_los else _no_los_t + dt
	_update_voice(dt)
	match state:
		State.SPAWN:
			_desired_vel = velocity * maxf(0.0, 1.0 - dt * 3.0)
			_spin_speed = maxf(0.0, _spin_speed - dt * 18.0)
			if _state_t > 0.75:
				_enter(State.CHASE)
		State.CHASE:
			_think_chase(dt)
		State.CIRCLE:
			_think_circle(dt)
		State.WINDUP:
			var away := global_position - _head
			away.y = 0.0
			_desired_vel = away.normalized() * 0.7 + Vector3(0, (_desired_height() + 0.15 - global_position.y) * 2.0, 0)
			_glow = clampf(_state_t / windup_time, 0.0, 1.0)
			if _state_t >= windup_time:
				_lunge_dir = (_head - global_position).normalized()
				_enter(State.LUNGE)
		State.LUNGE:
			_glow = 1.0
			_desired_vel = _lunge_dir * lunge_speed
			if _contact():
				_hit_player()
				_enter(State.RECOIL)
			elif _state_t > lunge_max_time or (_head - global_position).dot(_lunge_dir) < -0.6:
				_enter(State.RECOIL)
		State.RECOIL:
			_glow = maxf(0.0, _glow - dt * 3.0)
			_desired_vel = _desired_vel.move_toward(Vector3.ZERO, dt * 9.0)
			if _state_t >= recoil_time:
				_enter(State.CIRCLE if _has_los else State.CHASE)
		State.STAGGER:
			_glow = maxf(0.0, _glow - dt * 5.0)
			_desired_vel = Vector3.ZERO
			_spin_speed = maxf(0.0, _spin_speed - dt * 25.0)
			if _state_t >= stagger_time:
				_enter(State.CIRCLE if _has_los and _dist < engage_distance + 2.0 else State.CHASE)


func _think_chase(dt: float) -> void:
	_glow = maxf(0.0, _glow - dt * 3.0)
	var dir := Vector3.ZERO
	var to_p := _head - global_position
	if _has_los and _dist < 14.0:
		dir = Vector3(to_p.x, 0.0, to_p.z).normalized()
	else:
		_repath_t -= dt
		if _repath_t <= 0.0:
			_repath_t = randf_range(0.3, 0.6)
			_agent.target_position = Vector3(_player.global_position.x, _feet_y, _player.global_position.z)
			_nav_ok = NavigationServer3D.map_get_iteration_id(_agent.get_navigation_map()) > 0
		if _nav_ok and not _agent.is_navigation_finished():
			var nxt := _agent.get_next_path_position()
			var d := nxt - global_position
			d.y = 0.0
			dir = d.normalized() if d.length_squared() > 0.0004 else Vector3(to_p.x, 0, to_p.z).normalized()
		else:
			dir = Vector3(to_p.x, 0.0, to_p.z).normalized()
	var wobble := Vector3(sin(_time * 1.9 + _phase), 0.0, cos(_time * 1.6 + _phase * 1.3)) * 0.6
	_desired_vel = (dir * chase_speed + wobble)
	_desired_vel.y = clampf((_desired_height() - global_position.y) * 2.5, -2.5, 2.5)
	if _has_los and _dist < engage_distance:
		_enter(State.CIRCLE)


func _think_circle(dt: float) -> void:
	_glow = maxf(0.0, _glow - dt * 3.0)
	var center := Vector3(_head.x, _feet_y, _head.z)
	_circle_angle += _circle_dir * circle_speed / maxf(1.0, _circle_radius_eff) * dt
	_circle_check_t -= dt
	if _circle_check_t <= 0.0:
		_circle_check_t = randf_range(0.3, 0.5)
		# shrink the orbit when a wall is in the way (narrow corridors)
		var goal_far := center + Vector3(cos(_circle_angle), 0.0, sin(_circle_angle)) * _circle_radius + Vector3.UP * 1.6
		_ray.from = Vector3(center.x, center.y + 1.6, center.z)
		_ray.to = goal_far
		var hit := get_world_3d().direct_space_state.intersect_ray(_ray)
		if hit.is_empty():
			_circle_radius_eff = lerpf(_circle_radius_eff, _circle_radius, 0.5)
		else:
			_circle_radius_eff = maxf(1.3, (hit["position"] as Vector3).distance_to(_ray.from) - 0.45)
		if randf() < 0.12:
			_circle_dir = -_circle_dir
	var goal := center + Vector3(cos(_circle_angle), 0.0, sin(_circle_angle)) * _circle_radius_eff
	goal.y = _desired_height()
	var to_goal := goal - global_position
	var strafe := Vector3(-sin(_circle_angle), 0.0, cos(_circle_angle)) * _circle_dir * circle_speed * 0.5
	_desired_vel = to_goal.limit_length(1.4) * circle_speed + strafe
	_desired_vel.y = clampf(to_goal.y * 2.5, -2.5, 2.5)
	_circle_time -= dt
	if _no_los_t > 1.0 or _dist > engage_distance + 3.0:
		_enter(State.CHASE)
		return
	if _circle_time <= 0.0 and _cooldown <= 0.0 and _has_los and _dist < attack_range and _try_take_token():
		_enter(State.WINDUP)


func _enter(s: int) -> void:
	var prev := state
	state = s
	_state_t = 0.0
	if prev == State.WINDUP or prev == State.LUNGE:
		if s != State.LUNGE:
			_release_token()
	match s:
		State.CIRCLE:
			var off := global_position - _head
			_circle_angle = atan2(off.z, off.x)
			_circle_time = randf_range(0.7, 2.4)
		State.WINDUP:
			AudioManager.play_sfx(&"key_attack", global_position)
			AudioManager.play_key_voice_attached(self)
		State.LUNGE:
			_desired_vel = _lunge_dir * lunge_speed
		State.RECOIL:
			_release_token()
			_cooldown = attack_cooldown + randf() * 0.8
			_circle_time = randf_range(0.6, 1.6)
			var back := -_lunge_dir
			_desired_vel = back * 5.5 + Vector3.UP * 1.2
			velocity = _desired_vel
		State.STAGGER:
			_cooldown = maxf(_cooldown, 0.6)
	if debug_log:
		print("[key %d] %s -> %s (d=%.1f)" % [get_instance_id() % 10000, STATE_NAMES[prev], STATE_NAMES[s], _dist])


func _try_take_token() -> bool:
	if _has_token:
		return true
	if _attackers >= MAX_ATTACKERS:
		return false
	_attackers += 1
	_has_token = true
	return true


func _release_token() -> void:
	if _has_token:
		_has_token = false
		_attackers = maxi(0, _attackers - 1)


func _contact() -> bool:
	if _dist < contact_radius:
		return true
	# body segment (chest .. head)
	var a := Vector3(_head.x, _feet_y + 0.5, _head.z)
	var p := global_position
	var ab := _head - a
	var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
	return p.distance_to(a + ab * t) < contact_radius * 0.85


func _hit_player() -> void:
	if _player == null or not is_instance_valid(_player):
		return
	if _player.has_method(&"is_dead") and bool(_player.call(&"is_dead")):
		return
	if _player.has_method(&"take_damage"):
		_player.call(&"take_damage", attack_damage, global_position, &"key")
	AudioManager.play_sfx(&"key_hit", global_position, -4.0, 0.8)


func _update_voice(dt: float) -> void:
	_voice_t -= dt
	if _voice_t > 0.0:
		return
	if _dist < 8.0:
		_voice_t = randf_range(2.5, 6.0)
	else:
		_voice_t = randf_range(5.0, 11.0)
	if _dist < 22.0:
		AudioManager.play_key_voice_attached(self)


func _move(delta: float) -> void:
	var target_v := _desired_vel
	if state == State.LUNGE:
		velocity = target_v
	elif state == State.SPAWN or state == State.RECOIL:
		velocity = velocity.move_toward(target_v, acceleration * 1.2 * delta)
	else:
		if _agent.avoidance_enabled:
			_agent.velocity = target_v
			if _safe_valid:
				target_v = Vector3(_safe_vel.x, target_v.y * 0.6 + _safe_vel.y * 0.4, _safe_vel.z)
		velocity = velocity.move_toward(target_v + _knock, acceleration * delta)
	_knock = _knock.move_toward(Vector3.ZERO, 12.0 * delta)
	# far keys collide less often (velocity scaled to cover the skipped frames)
	if _tier == 2 and state != State.LUNGE:
		if (_frame + _stagger_offset) % 3 != 0:
			return
		velocity *= 3.0
		move_and_slide()
		velocity /= 3.0
	else:
		move_and_slide()
	if state == State.LUNGE and get_slide_collision_count() > 0:
		_enter(State.RECOIL)


func _on_velocity_computed(safe_velocity: Vector3) -> void:
	_safe_vel = safe_velocity
	_safe_valid = true


# ============================================================================
#  Visuals
# ============================================================================
func _build_model() -> void:
	var model := ModelUtil.instance_model(ModelUtil.KEY, model_size)
	model.name = "KeyModel"
	_visual.add_child(model)
	_meshes = ModelUtil.get_mesh_instances(model)
	for mi in _meshes:
		mi.lod_bias = lod_bias
		mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		if mi.mesh == null:
			continue
		for si in mi.mesh.get_surface_count():
			var src := mi.get_active_material(si) as StandardMaterial3D
			if src == null:
				continue
			if not _body_mats.has(src):
				var m := src.duplicate() as StandardMaterial3D
				m.metallic = minf(m.metallic, 0.55)
				m.roughness = clampf(m.roughness * 0.6, 0.35, 0.7)
				m.rim_enabled = true
				m.rim = 0.35
				m.rim_tint = 0.6
				_body_mats[src] = m
			mi.set_surface_override_material(si, _body_mats[src])
	_apply_shadow_quality()


func _apply_shadow_quality() -> void:
	var on := Settings.quality >= 2
	for mi in _meshes:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if on else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _on_quality_changed(_level: int) -> void:
	_apply_shadow_quality()


func _process(delta: float) -> void:
	if _dead:
		return
	if _fly_loop >= 0:
		AudioManager.set_loop_position(_fly_loop, global_position)
	_update_overlay()
	if not _onscreen and state != State.WINDUP:
		return
	if _tier == 2 and state != State.SPAWN:
		return
	_animate(delta)


func _animate(delta: float) -> void:
	var to_cam := _head - _visual.global_position
	if to_cam.length_squared() < 0.0001:
		return
	var look := Basis.looking_at(to_cam.normalized(), Vector3.UP, true)
	# creepy sway + occasional twitch
	_twitch_t -= delta
	if _twitch_t <= 0.0:
		_twitch_t = randf_range(0.7, 2.6)
		_twitch = Vector3(randf_range(-0.35, 0.35), randf_range(-0.5, 0.5), randf_range(-0.45, 0.45))
	_twitch = _twitch.move_toward(Vector3.ZERO, delta * 2.2)
	var sway := Vector3(sin(_time * 1.1 + _phase) * 0.1, sin(_time * 0.7 + _phase * 2.0) * 0.08, sin(_time * 1.35 + _phase) * 0.17)
	var shake := Vector3.ZERO
	if state == State.WINDUP:
		var k := clampf(_state_t / windup_time, 0.0, 1.0)
		shake = Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * (0.06 + 0.16 * k)
	elif state == State.LUNGE:
		sway.x -= 0.35
	var rot := Basis.from_euler(sway + _twitch + shake)
	var target := Quaternion(look * rot)
	if _spin_speed > 0.01:
		target = Quaternion(_spin_axis, _time * _spin_speed) * target
	var cur := _visual.quaternion
	_visual.quaternion = cur.slerp(target, 1.0 - exp(-12.0 * delta)).normalized()
	var bob := sin(_time * 2.2 + _phase) * 0.05
	var jitter := Vector3.ZERO
	if state == State.WINDUP:
		jitter = Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * 0.02
	_visual.position = Vector3(0.0, bob, 0.0) + jitter


func _update_overlay() -> void:
	var g := _glow
	var f := _flash
	var want := g > 0.01 or f > 0.01
	if want != _overlay_on:
		_overlay_on = want
		if _overlay_mat == null:
			_overlay_mat = ShaderMaterial.new()
			_overlay_mat.shader = OVERLAY_SHADER
		for mi in _meshes:
			mi.material_overlay = _overlay_mat if want else null
	if want:
		for mi in _meshes:
			mi.set_instance_shader_parameter(&"glow", g)
			mi.set_instance_shader_parameter(&"flash", f)
	var light_on := g > 0.05 and Settings.quality >= 1
	if _light.visible != light_on:
		_light.visible = light_on
	if light_on:
		_light.light_energy = g * (1.6 + 0.6 * sin(_time * 30.0))


# ============================================================================
#  Death
# ============================================================================
func _die() -> void:
	_dead = true
	state = State.DEATH
	_release_token()
	alive_keys.erase(self)
	if _fly_loop >= 0:
		AudioManager.stop_loop(_fly_loop, 0.15)
		_fly_loop = -1
	collision_layer = 0
	collision_mask = 0
	_agent.avoidance_enabled = false
	var pos := global_position
	VFX.spawn(&"key_explosion", pos)
	AudioManager.play_sfx(&"key_death", pos)
	Events.enemy_killed.emit(self, pos)
	died.emit()
	set_physics_process(false)
	_flash = 1.0
	_glow = 0.6
	_update_overlay()
	_light.visible = false
	var tw := create_tween()
	tw.set_parallel(true)
	var axis := Vector3(randf() - 0.5, 1.0, randf() - 0.5).normalized()
	tw.tween_property(_visual, "quaternion", Quaternion(axis, PI * 1.5) * _visual.quaternion, 0.22)
	tw.tween_property(_visual, "scale", Vector3.ONE * 0.05, 0.22).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_BACK)
	tw.chain().tween_callback(queue_free)
