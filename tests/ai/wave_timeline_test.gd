extends Node3D
## Wave spawner timeline test (ARCHITECTURE §1.4): t=0 -> 5, t=5 -> +5,
## t=15 -> +10, t=25 -> +15, t=30 -> +15, t=40 -> +20 (70 keys).
## Logs exact wave/spawn times, measures the per-physics-tick cost with all 70
## keys alive, then fires Events.debug_kill_all_enemies.
## godot --headless --path . --fixed-fps 60 res://tests/ai/wave_timeline_test.tscn
## Engine.time_scale is raised ONLY inside this test (restored before quitting).

const EXPECT_T: Array[float] = [0.0, 5.0, 15.0, 25.0, 30.0, 40.0]
const EXPECT_N: Array[int] = [5, 5, 10, 15, 15, 20]
const FAST_SCALE := 3.0

var world: Node3D
var spawner: Node
var _wave_t: Array[float] = []
var _wave_n: Array[int] = []
var _wave_idx: int = -1
var _spawns: Array = []            # [wave, elapsed, distance_to_player]
var _all_spawned: int = 0
var _defeated: int = 0
var _last_count: Array = []
var _phase: int = 0
var _perf_frames: int = 0
var _perf_usec: int = 0
var _perf_max: int = 0
var _perf_alive: int = 0
var _last_tick: int = 0
var _perf_t: float = 0.0
var _t: float = 0.0


func _ready() -> void:
	world = Node3D.new()
	world.set_script(load("res://tests/ai/test_world.gd"))
	add_child(world)
	world.call(&"build", false)
	if "--no-anchors" in OS.get_cmdline_user_args():
		# Fallback path: no ship anchors, no "enemy_spawn" group -> ring around the player.
		GameState.ship = null
		for m in get_tree().get_nodes_in_group(&"enemy_spawn"):
			m.remove_from_group(&"enemy_spawn")
		print("WAVE TEST: anchors removed (fallback spawn ring)")
	spawner = (load("res://scenes/enemies/wave_spawner.tscn") as PackedScene).instantiate()
	add_child(spawner)
	Events.wave_started.connect(_on_wave_started)
	Events.enemy_spawned.connect(_on_enemy_spawned)
	Events.enemy_count_changed.connect(func(a: int, k: int, t: int) -> void: _last_count = [a, k, t])
	Events.all_waves_spawned.connect(func() -> void: _all_spawned += 1)
	Events.all_enemies_defeated.connect(func() -> void: _defeated += 1)
	if GameState.get(&"run_stats") is Dictionary:
		GameState.run_stats["keys_killed"] = 0
	# Let the navigation map finish its first (async) sync in real time.
	var map := get_world_3d().navigation_map
	for i in 300:
		if NavigationServer3D.map_get_iteration_id(map) > 0:
			break
		OS.delay_msec(5)
		await get_tree().physics_frame
	Engine.time_scale = FAST_SCALE
	Events.enemy_attack_started.emit()
	_phase = 1


func _on_wave_started(wave_index: int, wave_total: int, spawn_count: int) -> void:
	var t: float = spawner.get(&"elapsed")
	_wave_idx = wave_index - 1
	_wave_t.append(t)
	_wave_n.append(spawn_count)
	print("WAVE %d/%d at t=%.3f s: %d keys" % [wave_index, wave_total, t, spawn_count])


func _on_enemy_spawned(enemy: Node3D) -> void:
	var t: float = spawner.get(&"elapsed")
	var pl: Node3D = world.get(&"player")
	_spawns.append([_wave_idx, t, enemy.global_position.distance_to(pl.global_position)])


func _physics_process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	if _phase >= 1:
		_t += _delta
		if _t > 90.0 and _phase < 3:
			print("FAIL watchdog: timeline did not complete")
			_phase = 3
			_finish.call_deferred()
			return
	match _phase:
		1:
			if _all_spawned > 0 and _t >= 44.0:
				Engine.time_scale = 1.0
				_phase = 2
				_last_tick = now
		2:
			# Per-tick wall time with every key alive (headless: no rendering).
			var dt := now - _last_tick
			_last_tick = now
			_perf_frames += 1
			_perf_usec += dt
			_perf_max = maxi(_perf_max, dt)
			_perf_t += _delta
			if _perf_t >= 3.0:
				_perf_alive = int(spawner.call(&"get_alive_count"))
				_phase = 3
				Events.debug_kill_all_enemies.emit()
				_finish.call_deferred()


func _finish() -> void:
	await get_tree().create_timer(0.5).timeout
	var fails := 0
	var waves_ok := _wave_t.size() == 6
	for i in mini(6, _wave_t.size()):
		var dt := absf(_wave_t[i] - EXPECT_T[i])
		if dt > FAST_SCALE / 60.0 + 0.001 or _wave_n[i] != EXPECT_N[i]:
			waves_ok = false
			print("FAIL wave %d at %.3f (expected %.1f), count %d (expected %d)" % [i + 1, _wave_t[i], EXPECT_T[i], _wave_n[i], EXPECT_N[i]])
	if not waves_ok:
		fails += 1
	var per_wave: Array[int] = [0, 0, 0, 0, 0, 0]
	var stagger_ok := true
	var near := 0
	var min_d := 999.0
	for s: Array in _spawns:
		var w: int = s[0]
		per_wave[w] += 1
		var lag: float = float(s[1]) - _wave_t[w]
		if lag < -0.001 or lag > 2.0 + FAST_SCALE / 60.0 + 0.001:
			stagger_ok = false
		min_d = minf(min_d, float(s[2]))
		if float(s[2]) < 8.0:
			near += 1
	for i in 6:
		var first := 999.0
		var last := 0.0
		for s: Array in _spawns:
			if s[0] == i:
				first = minf(first, float(s[1]) - _wave_t[i])
				last = maxf(last, float(s[1]) - _wave_t[i])
		print("  wave %d: spawned %d, first +%.2f s, last +%.2f s" % [i + 1, per_wave[i], first, last])
	if per_wave != EXPECT_N or _spawns.size() != 70:
		print("FAIL per-wave spawn counts ", per_wave, " total ", _spawns.size())
		fails += 1
	if not stagger_ok:
		print("FAIL a spawn lagged its wave by more than 2 s")
		fails += 1
	print("SPAWN distance to player: min %.1f m, %d of %d closer than 8 m" % [min_d, near, _spawns.size()])
	if _all_spawned != 1:
		print("FAIL all_waves_spawned emitted %d times" % _all_spawned)
		fails += 1
	if _defeated != 1:
		print("FAIL all_enemies_defeated emitted %d times" % _defeated)
		fails += 1
	var stat := -1
	if GameState.get(&"run_stats") is Dictionary:
		stat = int(GameState.run_stats.get("keys_killed", -1))
	print("KILL-ALL: alive before %d, enemy_count_changed last %s, run_stats.keys_killed %d" % [_perf_alive, str(_last_count), stat])
	if _last_count != [0, 70, 70] or stat != 70 or _perf_alive != 70:
		print("FAIL kill-all bookkeeping")
		fails += 1
	if _perf_frames > 0:
		print("PERF (70 keys, headless, no render): avg %.2f ms / physics tick, worst %.2f ms over %d ticks" % [
			_perf_usec / 1000.0 / _perf_frames, _perf_max / 1000.0, _perf_frames])
	print("WAVE TEST: %s (%d failures)" % ["PASS" if fails == 0 else "FAIL", fails])
	Engine.time_scale = 1.0
	AudioManager.stop_all()
	await get_tree().process_frame
	OS.delay_msec(300)
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().quit(1 if fails > 0 else 0)
