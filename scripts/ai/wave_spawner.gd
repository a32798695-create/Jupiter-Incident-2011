class_name AIWaveSpawner
extends Node
## ============================================================================
##  Key invasion wave spawner (contract: docs/ARCHITECTURE.md §1.4 / §4.6).
##  OWNER: Subagent_AI_Cutscenes_Audio.
##
##  Waits for Events.enemy_attack_started, then runs the STRICT timeline
##  (seconds from the signal -> keys spawned):
##      t=0 -> 5, t=5 -> 5, t=15 -> 10, t=25 -> 15, t=30 -> 15, t=40 -> 20 (70 total)
##  Waves are time based (never wait for kills). Each wave is staggered over
##  ~1-2 s from 1-4 hull breaches (enemy_spawn anchors >= 8 m from the player,
##  fallback: points around the player), with breach_burst VFX + hull_breach sfx.
##  Emits wave_started, enemy_spawned, enemy_count_changed, all_waves_spawned and
##  (once) all_enemies_defeated; updates GameState.run_stats["keys_killed"].
## ============================================================================

## Local signal (Events carries the global ones).
signal wave_spawned_complete(wave_index: int)

## [t_seconds, count]
const WAVES: Array = [[0.0, 5], [5.0, 5], [15.0, 10], [25.0, 15], [30.0, 15], [40.0, 20]]
const KEY_SCENE_PATH := "res://scenes/enemies/key_enemy.tscn"

@export var min_spawn_distance: float = 8.0
## Stagger window for the smallest / largest wave (seconds).
@export var stagger_small: float = 1.0
@export var stagger_large: float = 2.0
## Height of fallback spawn points above the player's feet.
@export var fallback_height: float = 1.6
@export var log_spawns: bool = false

var running: bool = false
var elapsed: float = 0.0
var total: int = 0
var spawned: int = 0
var killed: int = 0
var alive: int = 0

var _next_wave: int = 0
var _jobs: Array[Dictionary] = []      # {t, wave, pos, dir, breach_fx}
var _all_spawned_emitted: bool = false
var _defeated_emitted: bool = false
var _skipped: int = 0
var _key_scene: PackedScene
var _container: Node3D
var _keys: Array[Node] = []


func _ready() -> void:
	for w: Array in WAVES:
		total += int(w[1])
	if ResourceLoader.exists(KEY_SCENE_PATH):
		_key_scene = load(KEY_SCENE_PATH)
	_container = Node3D.new()
	_container.name = "Keys"
	add_child(_container)
	Events.enemy_attack_started.connect(start)
	Events.debug_kill_all_enemies.connect(debug_kill_all)


## Starts the timeline now (t = 0). Called on Events.enemy_attack_started.
func start() -> void:
	if running or _next_wave > 0:
		return
	running = true
	elapsed = 0.0
	_process_timeline()


func is_running() -> bool:
	return running


func get_alive_count() -> int:
	return alive


func get_killed_count() -> int:
	return killed


func _physics_process(delta: float) -> void:
	if not running:
		return
	elapsed += delta
	_process_timeline()


func _process_timeline() -> void:
	while _next_wave < WAVES.size() and elapsed >= float(WAVES[_next_wave][0]) - 0.0001:
		_begin_wave(_next_wave)
		_next_wave += 1
	var i := 0
	while i < _jobs.size():
		var j: Dictionary = _jobs[i]
		if elapsed >= float(j["t"]):
			_jobs.remove_at(i)
			_spawn(j)
		else:
			i += 1
	if _next_wave >= WAVES.size() and _jobs.is_empty():
		running = false


func _begin_wave(index: int) -> void:
	var count: int = WAVES[index][1]
	var t0: float = WAVES[index][0]
	Events.wave_started.emit(index + 1, WAVES.size(), count)
	var points := _pick_breaches(count)
	var window := lerpf(stagger_small, stagger_large, clampf((count - 5) / 15.0, 0.0, 1.0))
	var step := window / maxf(1.0, count - 1.0) if count > 1 else 0.0
	for k in count:
		var b: Dictionary = points[k % points.size()]
		var first_from_breach := k < points.size()
		var off := Vector3(randf_range(-0.35, 0.35), randf_range(-0.2, 0.2), randf_range(-0.35, 0.35))
		_jobs.append({"t": t0 + k * step, "wave": index, "pos": (b["pos"] as Vector3) + (Vector3.ZERO if first_from_breach else off),
			"dir": b["dir"], "normal": b["normal"], "fx": first_from_breach, "last": k == count - 1})
	if log_spawns:
		print("[waves] wave %d start t=%.3f count=%d breaches=%d" % [index + 1, elapsed, count, points.size()])


func _player_pos() -> Vector3:
	var p: Node3D = GameState.player
	if p == null or not is_instance_valid(p):
		var arr := get_tree().get_nodes_in_group(&"player")
		p = arr[0] as Node3D if arr.size() > 0 else null
	return p.global_position if p != null else Vector3.ZERO


func _get_anchors() -> Array[Node3D]:
	var out: Array[Node3D] = []
	var ship: Node = GameState.ship
	if ship != null and is_instance_valid(ship) and ship.has_method(&"get_anchors"):
		var arr: Variant = ship.call(&"get_anchors", &"enemy_spawn")
		if arr is Array:
			for n: Variant in arr:
				if n is Node3D and is_instance_valid(n):
					out.append(n)
	if out.is_empty():
		for n in get_tree().get_nodes_in_group(&"enemy_spawn"):
			if n is Node3D:
				out.append(n)
	return out


## Returns 1..4 breach descriptors {pos, dir, normal} for a wave.
func _pick_breaches(count: int) -> Array[Dictionary]:
	var want := clampi(int(ceil(count / 5.0)), 1, 4)
	var player := _player_pos()
	var anchors := _get_anchors()
	var res: Array[Dictionary] = []
	if not anchors.is_empty():
		var far: Array[Node3D] = []
		for a in anchors:
			if a.global_position.distance_to(player) >= min_spawn_distance:
				far.append(a)
		if far.is_empty():
			# nothing far enough: use the farthest ones
			far = anchors.duplicate()
			far.sort_custom(func(x: Node3D, y: Node3D) -> bool: return x.global_position.distance_to(player) > y.global_position.distance_to(player))
			far.resize(mini(far.size(), want))
		far.shuffle()
		for i in mini(want, far.size()):
			var a := far[i]
			var to_p := player - a.global_position
			to_p.y = 0.0
			var fwd := -a.global_transform.basis.z
			var dir := (to_p.normalized() * 0.7 + fwd * 0.3).normalized() if to_p.length_squared() > 0.01 else fwd
			res.append({"pos": a.global_position, "dir": dir, "normal": fwd})
		return res
	# fallback: points around the player (snapped to the navmesh when available)
	var map := get_viewport().find_world_3d().navigation_map if get_viewport() != null else RID()
	var nav_ready := map.is_valid() and NavigationServer3D.map_get_iteration_id(map) > 0
	for i in want:
		# Several tries per breach: navmesh snapping can pull a ring point inward
		# (walls), so keep the first snapped point >= min distance (+ margin for
		# the player's movement during the stagger), else the farthest one.
		var best := Vector3.ZERO
		var best_d := -1.0
		for attempt in 10:
			var ang := randf() * TAU
			var r := randf_range(min_spawn_distance + 3.0, min_spawn_distance + 7.0)
			var p := player + Vector3(cos(ang), 0.0, sin(ang)) * r
			if nav_ready:
				p = NavigationServer3D.map_get_closest_point(map, p)
			var d := Vector2(p.x - player.x, p.z - player.z).length()
			if d > best_d:
				best_d = d
				best = p
			if d >= min_spawn_distance + 2.5:
				break
		best.y = player.y + fallback_height
		var dir := (player - best)
		dir.y = 0.0
		res.append({"pos": best, "dir": dir.normalized(), "normal": dir.normalized()})
	return res


func _spawn(j: Dictionary) -> void:
	var pos: Vector3 = j["pos"]
	if bool(j["fx"]):
		VFX.spawn(&"breach_burst", pos, j["normal"])
		AudioManager.play_sfx(&"hull_breach", pos)
		Events.camera_shake_requested.emit(0.25, 0.35)
	if _key_scene == null:
		push_warning("AIWaveSpawner: key scene missing")
		_skipped += 1
		_after_spawn(j)
		return
	var key := _key_scene.instantiate() as Node3D
	_container.add_child(key)
	key.global_position = pos
	if key.has_method(&"spawn_burst"):
		key.call(&"spawn_burst", j["dir"])
	if key.has_signal(&"died"):
		key.connect(&"died", _on_key_died.bind(key), CONNECT_ONE_SHOT)
	_keys.append(key)
	spawned += 1
	alive += 1
	if log_spawns:
		print("[waves] spawn #%d wave %d t=%.3f" % [spawned, int(j["wave"]) + 1, elapsed])
	Events.enemy_spawned.emit(key)
	Events.enemy_count_changed.emit(alive, killed, total)
	_after_spawn(j)


func _after_spawn(j: Dictionary) -> void:
	if bool(j["last"]):
		wave_spawned_complete.emit(int(j["wave"]) + 1)
	if spawned + _skipped >= total and not _all_spawned_emitted:
		_all_spawned_emitted = true
		Events.all_waves_spawned.emit()
		_check_defeated()


func _on_key_died(key: Node) -> void:
	_keys.erase(key)
	alive = maxi(0, alive - 1)
	killed += 1
	GameState.run_stats["keys_killed"] = int(GameState.run_stats.get("keys_killed", 0)) + 1
	Events.enemy_count_changed.emit(alive, killed, total)
	_check_defeated()


func _check_defeated() -> void:
	if _defeated_emitted:
		return
	if _all_spawned_emitted and alive <= 0:
		_defeated_emitted = true
		running = false
		Events.all_enemies_defeated.emit()


## Debug: kills every alive key and skips the remaining waves (-> finale).
func debug_kill_all() -> void:
	for w in range(_next_wave, WAVES.size()):
		_skipped += int(WAVES[w][1])
	_next_wave = WAVES.size()
	for j in _jobs:
		_skipped += 1
	_jobs.clear()
	running = false
	for k in _keys.duplicate():
		if is_instance_valid(k) and k.has_method(&"take_damage") and not bool(k.call(&"is_dead")):
			var kp := (k as Node3D).global_position
			k.call(&"take_damage", 9999.0, kp, Vector3.UP)
	if not _all_spawned_emitted:
		_all_spawned_emitted = true
		Events.all_waves_spawned.emit()
	_check_defeated()
