extends Node
## Automated full-run test of res://scenes/game/game.tscn (Gameplay domain).
## Drives the game through the same code paths as the player (teleport + aim +
## Input.action_press for interact/fire/reload, breaker mini-task API), fakes
## the AI side (dummy enemy, enemy_count_changed, all_enemies_defeated) and
## asserts the phase sequence up to the finale scene-change request.
## Scenarios: full run · death by suffocation · start at INVASION · F8 skips.
## Run: godot --headless --path . --fixed-fps 60 res://tests/gameplay/flow_autotest.tscn
## Prints PASS/FAIL lines and "AUTOTEST RESULT: PASS|FAIL"; exit code 0/1.

const GAME_SCENE := "res://scenes/game/game.tscn"

var game: GPGame
var flow: GPGameFlow
var player: GPPlayer
var passes := 0
var failures := 0
var phases: Array[int] = []
var counters: Dictionary = {}
var last_mission_desc: Dictionary = {}
var missions_init_size := -1
var missions_init_active: StringName = &""
var finale_path := ""
var game_over_reason: StringName = &""
var lighting_modes: Array[StringName] = []
var attack_time := -1.0
var game_time := 0.0
## game_time of each mission's mission_completed / mission_activated.
var completed_at: Dictionary = {}
var activated_at: Dictionary = {}


class DummyEnemy:
	extends CharacterBody3D
	var hp := 30.0
	var hits := 0
	var dead := false

	func _init() -> void:
		collision_layer = 1 << 2
		collision_mask = 0
		var cs := CollisionShape3D.new()
		var sh := SphereShape3D.new()
		sh.radius = 0.4
		cs.shape = sh
		add_child(cs)

	func _ready() -> void:
		add_to_group(&"enemy")

	func take_damage(amount: float, _pos: Vector3, _normal: Vector3) -> void:
		hits += 1
		hp -= amount
		if hp <= 0.0:
			dead = true

	func is_dead() -> bool:
		return dead


func _ready() -> void:
	Events.game_phase_changed.connect(func(p: int) -> void: phases.append(p))
	Events.missions_initialized.connect(_on_missions_initialized)
	Events.mission_text_changed.connect(func(id: StringName, _t: String, d: String) -> void: last_mission_desc[id] = d)
	Events.lighting_mode_changed.connect(func(m: StringName) -> void: lighting_modes.append(m))
	Events.game_over.connect(func(r: StringName) -> void: game_over_reason = r)
	Events.enemy_attack_started.connect(func() -> void:
		_count(&"enemy_attack_started")
		attack_time = game_time)
	Events.mission_completed.connect(func(id: StringName, _t: String) -> void: completed_at[id] = game_time)
	Events.mission_activated.connect(func(id: StringName, _t: String) -> void: activated_at[id] = game_time)
	Events.mission_pending.connect(func(_id: StringName, sec: float) -> void:
		if sec > 0.0:
			_count(&"mission_pending")
			counters[&"mission_pending_sec"] = sec)
	var arity: Dictionary = {}
	for info: Dictionary in Events.get_signal_list():
		arity[String(info["name"])] = (info["args"] as Array).size()
	for sig: String in ["food_eaten", "eating_started", "eating_finished", "weapon_equipped", "weapon_fired", "weapon_hit",
			"weapon_reload_started", "weapon_reload_finished", "breaker_minigame_opened", "breaker_minigame_closed",
			"power_restored", "blackout_started", "interaction_available", "mission_completed", "mission_activated",
			"all_missions_completed", "player_died", "ship_announcement", "nav_target_changed", "stat_critical"]:
		var c := _count.bind(StringName(sig))
		Events.connect(sig, c.unbind(int(arity[sig])) if int(arity[sig]) > 0 else c)
	_run.call_deferred()


func _process(delta: float) -> void:
	game_time += delta


func _on_missions_initialized(list: Array) -> void:
	missions_init_size = list.size()
	for m: Dictionary in list:
		if int(m["state"]) == 1:
			missions_init_active = m["id"]
			break


func _count(key: StringName) -> void:
	counters[key] = int(counters.get(key, 0)) + 1


func check(cond: bool, what: String) -> void:
	if cond:
		passes += 1
		print("PASS  ", what)
	else:
		failures += 1
		print("FAIL  ", what)


func frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func wait_sec(sec: float) -> void:
	var t := 0.0
	while t < sec:
		await get_tree().process_frame
		t += get_process_delta_time()


func wait_until(cond: Callable, timeout: float) -> bool:
	var t := 0.0
	while t < timeout:
		if cond.call():
			return true
		await get_tree().process_frame
		t += get_process_delta_time()
	return bool(cond.call())


## Mission `id` must stay locked for the whole pause after `prev` was
## completed, then appear (HUD countdown via Events.mission_pending).
func expect_mission_after_pause(id: StringName, prev: StringName, label: String, delay: float = -1.0) -> void:
	if delay < 0.0:
		delay = flow.mission_chain_delay
	check(flow.get_pending_mission() == id and not flow.missions.is_active(id), "%s waits out its pause (still locked)" % label)
	check(int(counters.get(&"mission_pending", 0)) >= 1 and is_equal_approx(float(counters.get(&"mission_pending_sec", 0.0)), delay), "Events.mission_pending(%s, %.0f s) for the HUD countdown" % [id, delay])
	var t_done: float = completed_at.get(prev, game_time)
	await wait_sec(maxf(delay * 0.5 - (game_time - t_done), 0.0))
	check(not flow.missions.is_active(id), "%s still locked halfway through the pause" % label)
	check(await wait_until(func() -> bool: return flow.missions.is_active(id), delay + 1.0), "%s activated" % label)
	var gap: float = float(activated_at.get(id, game_time)) - t_done
	check(absf(gap - delay) <= 0.1, "%s appears %.0f s after %s is done (%.2f s)" % [label, delay, prev, gap])


func start_game(phase_override: int) -> void:
	if game and is_instance_valid(game):
		game.queue_free()
		await frames(3)
	Engine.time_scale = 1.0
	phases.clear()
	counters.clear()
	lighting_modes.clear()
	finale_path = ""
	game_over_reason = &""
	attack_time = -1.0
	missions_init_size = -1
	missions_init_active = &""
	GameState.start_phase_override = phase_override
	game = (load(GAME_SCENE) as PackedScene).instantiate() as GPGame
	game.food_seed = 1234
	add_child(game)
	flow = game.flow
	flow.scene_change_enabled = false
	flow.finale_requested.connect(func(path: String) -> void: finale_path = path)
	player = game.player
	await frames(4)


## Ship-agnostic standing spot near a world point: the closest navmesh point on
## the floor (real ship), else `target + fallback_offset` (navmesh-less fallback ship).
func stand_near(target: Vector3, fallback_offset: Vector3) -> Vector3:
	var map := player.get_world_3d().navigation_map
	if NavigationServer3D.map_get_regions(map).size() > 0:
		var p := NavigationServer3D.map_get_closest_point(map, target)
		if Vector2(p.x - target.x, p.z - target.z).length() < 1.6:
			return Vector3(p.x, floor_y(p), p.z)
	return target + fallback_offset


func floor_y(p: Vector3) -> float:
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 0.6, p + Vector3.DOWN * 2.0, 1)
	var hit := player.get_world_3d().direct_space_state.intersect_ray(q)
	return float(hit.position.y) if hit else p.y


func yaw_towards(from: Vector3, to: Vector3) -> float:
	var d := to - from
	return atan2(-d.x, -d.z)


## Horizontal direction with the longest free line of sight at eye height (world layer).
func clear_direction(from: Vector3) -> Dictionary:
	var best := {"dir": Vector3.FORWARD, "dist": 0.0}
	var space := player.get_world_3d().direct_space_state
	var eye := from + Vector3.UP * 1.6
	for i in 24:
		var a := TAU * float(i) / 24.0
		var dir := Vector3(sin(a), 0.0, -cos(a))
		var q := PhysicsRayQueryParameters3D.create(eye, eye + dir * 12.0, 1)
		var hit := space.intersect_ray(q)
		var dist := eye.distance_to(hit.position) if hit else 12.0
		if dist > float(best.dist):
			best = {"dir": dir, "dist": dist}
	return best


## Teleports to an anchor's standing spot, faces the device and holds interact.
func use_device(anchor_id: StringName, device_id: StringName, hold: float) -> void:
	var a := GPShipQuery.get_anchor(game.ship, anchor_id)
	var f := GPShipQuery.flat_forward(a)
	player.teleport_to(a.global_position, atan2(-f.x, -f.z))
	var d := game.devices[device_id] as GPDeviceInteractable
	player.look_at_point(d.get_focus_point())
	await frames(6)
	check(player.interactor.focused == d, "focus on %s" % device_id)
	Input.action_press(&"interact")
	await wait_sec(hold + 0.35)
	Input.action_release(&"interact")
	await frames(2)


func _run() -> void:
	print("=== AUTOTEST: full run ===")
	GameState.reset_run()
	await start_game(-1)
	check(GameState.phase == GameState.Phase.CRUISE, "starts in CRUISE")
	check(missions_init_size == 6 and missions_init_active == &"nav_check", "missions_initialized: 6 missions, nav_check active")
	check(lighting_modes.has(&"normal"), "lighting normal at cruise")
	check(int(counters.get(&"nav_target_changed", 0)) >= 1, "nav target set for mission 1")

	# Mission 1 — navigation console (hold 2 s)
	await use_device(&"Anchor_NavConsole", &"nav", 2.0)
	check(flow.missions.is_completed(&"nav_check"), "mission 1 nav_check completed by hold-interact")
	await expect_mission_after_pause(&"eat", &"nav_check", "mission 2 eat")

	# Mission 2 — eat (nearest food in the living quarters)
	var item := game.food.get_nearest_food(player.global_position, &"quarters")
	check(item != null and GPShipQuery.room_at(get_tree(), item.global_position) == &"quarters", "nav food target is in the quarters")
	var hunger_before := player.survival.get_value(&"hunger")
	var fstand := stand_near(item.global_position, Vector3(0.0, -item.global_position.y, -0.95))
	player.teleport_to(fstand, yaw_towards(fstand, item.global_position))
	player.look_at_point(item.get_focus_point())
	await frames(6)
	check(player.interactor.focused is GPFoodItem, "food focused")
	Input.action_press(&"interact")
	await frames(3)
	Input.action_release(&"interact")
	check(await wait_until(func() -> bool: return player.is_eating(), 0.5), "eating animation started")
	check(await wait_until(func() -> bool: return int(counters.get(&"food_eaten", 0)) >= 1, 3.5), "food_eaten emitted after the eating animation")
	check(int(counters.get(&"eating_started", 0)) == 1 and int(counters.get(&"eating_finished", 0)) == 1, "eating_started / eating_finished")
	check(player.survival.get_value(&"hunger") > hunger_before, "hunger restored")
	check(flow.missions.is_completed(&"eat"), "mission 2 eat completed")
	check(int(GameState.run_stats["food_eaten"]) == 1, "run_stats food_eaten == 1")
	await expect_mission_after_pause(&"airlock", &"eat", "mission 3 airlock")

	# Mission 3 — airlock (hold 2 s)
	await use_device(&"Anchor_AirlockPanel", &"airlock", 2.0)
	check(flow.missions.is_completed(&"airlock"), "mission 3 airlock completed")
	await expect_mission_after_pause(&"scanners", &"airlock", "mission 4 scanners")

	# Mission 4 — scanners (hold 3 s) -> arrival overlay -> orbit -> blackout
	await use_device(&"Anchor_ScannerConsole", &"scanner", 3.0)
	check(flow.missions.is_completed(&"scanners"), "mission 4 scanners completed")
	check(await wait_until(func() -> bool: return GameState.phase == GameState.Phase.CUTSCENE_ARRIVAL, 3.0), "phase CUTSCENE_ARRIVAL")
	# When the real arrival cutscene exists it plays as an overlay: skip it like a player would.
	await frames(10)
	var arrival_overlay: Variant = flow.get(&"_overlay")
	if arrival_overlay is Node and is_instance_valid(arrival_overlay) and (arrival_overlay as Node).has_method(&"skip"):
		(arrival_overlay as Node).call(&"skip")
	check(await wait_until(func() -> bool: return GameState.phase == GameState.Phase.ORBIT, 6.0), "phase ORBIT after the arrival (overlay skipped, or missing -> fallback)")
	var orbit_t0 := game_time
	check(await wait_until(func() -> bool: return GameState.phase == GameState.Phase.BLACKOUT, 12.0), "phase BLACKOUT after ~10 s of orbit")
	check(game_time - orbit_t0 >= flow.orbit_calm_duration - 1.5, "the blackout (mission 5) comes ~10 s after the arrival (%.1f s)" % (game_time - orbit_t0))
	check(GameState.checkpoint_phase == GameState.Phase.BLACKOUT, "checkpoint = BLACKOUT")
	check(lighting_modes.has(&"blackout") and int(counters.get(&"blackout_started", 0)) == 1, "blackout lighting + blackout_started")
	check(flow.missions.is_active(&"power_weapon") and flow.missions.get_description(&"power_weapon") == "Доберитесь до электрощитовой", "mission 5 active: «Доберитесь до электрощитовой»")
	check(player.flashlight.is_on(), "flashlight auto-on in blackout")
	var o2_a := player.survival.get_value(&"oxygen")
	var hunger_a := player.survival.get_value(&"hunger")
	await wait_sec(6.0)
	var o2_b := player.survival.get_value(&"oxygen")
	check(o2_b < o2_a - 7.0, "oxygen drains in blackout (%.1f -> %.1f)" % [o2_a, o2_b])
	check(is_equal_approx(hunger_a - player.survival.get_value(&"hunger"), 2.0), "hunger -1 every 3 s (exactly 2 in 6 s)")

	# Breaker mini-task
	await use_device(&"Anchor_Breaker", &"breaker", 0.0)
	var mg := flow.get_minigame()
	check(mg != null and int(counters.get(&"breaker_minigame_opened", 0)) == 1, "breaker mini-task opened")
	check(not player.is_input_enabled(), "player input locked while the mini-task is open")
	if mg:
		var wrong := -1
		for i in 3:
			if i != mg.get_next_breaker():
				wrong = i
				break
		mg.flip_breaker(wrong)
		check(mg.step == 0, "wrong breaker resets the sequence")
		await wait_sec(0.4)
		for i in 3:
			mg.flip_breaker(mg.get_next_breaker())
			await wait_sec(0.15)
		check(mg.lever_unlocked, "lever unlocked after the right order")
		mg.set_lever(0.5)
		mg.release_lever()
		await wait_sec(0.6)
		check(mg.lever < 0.05 and not mg.success, "lever falls back when released early")
		mg.set_lever(0.95)
		mg.release_lever()
	check(await wait_until(func() -> bool: return int(counters.get(&"power_restored", 0)) == 1, 2.0), "power restored")
	var o2_c := player.survival.get_value(&"oxygen")
	check(player.is_input_enabled(), "player input unlocked after the mini-task")
	check(await wait_until(func() -> bool: return GameState.phase == GameState.Phase.INVASION, 2.5), "phase INVASION ~1.5 s after power")
	check(int(counters.get(&"enemy_attack_started", 0)) == 1, "enemy_attack_started emitted once")
	check(last_mission_desc.get(&"power_weapon", "") == "Заберите бластер в оружейной", "mission 5 text: «Заберите бластер в оружейной»")
	check(player.survival.get_value(&"oxygen") > o2_c + 5.0, "oxygen regenerates after power restore (%.1f -> %.1f)" % [o2_c, player.survival.get_value(&"oxygen")])

	# Weapon pickup
	var wp := game.weapon_pickup
	var wa := GPShipQuery.get_anchor(game.ship, &"Anchor_WeaponPickup")
	var wf := GPShipQuery.flat_forward(wa)
	var stand := wa.global_position - wf * 0.9
	stand.y = 0.0
	stand = stand_near(stand, Vector3.ZERO)
	player.teleport_to(stand, atan2(-wf.x, -wf.z))
	player.look_at_point(wp.get_focus_point())
	await frames(6)
	check(player.interactor.focused == wp, "weapon pickup focused")
	Input.action_press(&"interact")
	await frames(3)
	Input.action_release(&"interact")
	check(await wait_until(func() -> bool: return int(counters.get(&"weapon_equipped", 0)) == 1, 1.0), "weapon_equipped")
	check(flow.missions.is_completed(&"power_weapon"), "mission 5 completed on pickup")
	check(flow.get_pending_mission() == &"destroy_keys" and not flow.missions.is_active(&"destroy_keys"), "mission 6 waits out its pause (still locked)")
	check(await wait_until(func() -> bool: return player.blaster.state == GPBlasterController.State.READY, 2.0), "equip animation finished (~1.2 s)")

	# Shooting at a dummy key
	# Shoot along the longest free line of sight from where the player stands.
	var origin := player.global_position
	var lane := clear_direction(origin)
	var lane_dir: Vector3 = lane.dir
	var lane_len: float = lane.dist
	player.teleport_to(origin, yaw_towards(origin, origin + lane_dir))
	var dummy := DummyEnemy.new()
	game.add_child(dummy)
	dummy.global_position = origin + lane_dir * clampf(lane_len - 1.0, 2.5, 6.0) + Vector3.UP * 1.6
	await frames(3)
	player.look_at_point(dummy.global_position)
	await frames(2)
	Input.action_press(&"fire")
	await wait_sec(0.75)
	Input.action_release(&"fire")
	await frames(2)
	var fired := int(GameState.run_stats["shots_fired"])
	check(fired >= 4 and fired <= 6, "auto fire ~6 shots/s (%d shots in 0.75 s)" % fired)
	check(dummy.hits >= 2 and dummy.dead, "dummy key took hits and died (%d hits)" % dummy.hits)
	check(int(GameState.run_stats["shots_hit"]) == dummy.hits and int(counters.get(&"weapon_hit", 0)) == dummy.hits, "shots_hit / weapon_hit match")
	check(player.blaster.ammo == 24 - fired, "ammo decreased")
	Input.action_press(&"reload")
	await frames(2)
	Input.action_release(&"reload")
	check(player.blaster.state == GPBlasterController.State.RELOADING, "reload started")
	check(await wait_until(func() -> bool: return player.blaster.ammo == 24 and player.blaster.state == GPBlasterController.State.READY, 2.2), "reload finished (1.6 s), magazine full")
	# Aim assist snaps to an enemy ~3° off the crosshair.
	dummy.queue_free()
	var dummy2 := DummyEnemy.new()
	game.add_child(dummy2)
	var d2 := clampf(lane_len - 0.6, 3.0, 8.0)
	dummy2.global_position = origin + lane_dir * d2 + Vector3.UP * 1.6
	await frames(2)
	player.look_at_point(dummy2.global_position + lane_dir.cross(Vector3.UP).normalized() * d2 * tan(deg_to_rad(3.0)))
	player.blaster.force_aim_assist = true
	await frames(2)
	Input.action_press(&"fire")
	await wait_sec(0.2)
	Input.action_release(&"fire")
	await frames(2)
	check(dummy2.hits >= 1, "aim assist hits an enemy 3° off the crosshair")
	player.blaster.force_aim_assist = false
	# Mission 6 appears 10 s after the blaster was taken (keys attack meanwhile).
	await expect_mission_after_pause(&"destroy_keys", &"power_weapon", "mission 6 destroy_keys", flow.mission6_delay)

	# Fake the AI wave spawner.
	Events.enemy_count_changed.emit(12, 58, 70)
	await frames(2)
	check(last_mission_desc.get(&"destroy_keys", "") == "Осталось: 12", "mission 6 text «Осталось: 12»")
	Events.debug_kill_all_enemies.emit()
	Events.enemy_count_changed.emit(0, 70, 70)
	Events.all_enemies_defeated.emit()
	await frames(2)
	check(flow.missions.is_completed(&"destroy_keys") and int(counters.get(&"all_missions_completed", 0)) == 1, "mission 6 completed, all_missions_completed")
	check(Engine.time_scale < 0.9, "slow-motion beat")
	check(await wait_until(func() -> bool: return finale_path != "", 8.0), "finale scene change requested")
	check(finale_path == SceneLoader.CUTSCENE_FINALE, "finale path = SceneLoader.CUTSCENE_FINALE")
	check(GameState.phase == GameState.Phase.CUTSCENE_FINALE, "phase CUTSCENE_FINALE")
	check(is_equal_approx(Engine.time_scale, 1.0), "time scale restored")
	var expected: Array[int] = [GameState.Phase.CRUISE, GameState.Phase.CUTSCENE_ARRIVAL, GameState.Phase.ORBIT, GameState.Phase.BLACKOUT, GameState.Phase.INVASION, GameState.Phase.CUTSCENE_FINALE]
	check(phases == expected, "phase sequence %s" % str(phases.map(func(p: int) -> String: return GameState.get_phase_name(p))))
	check(float(GameState.run_stats["time_sec"]) > 20.0, "run time accumulated (%.1f s)" % float(GameState.run_stats["time_sec"]))

	print("=== AUTOTEST: death by suffocation (start at BLACKOUT) ===")
	GameState.reset_run()
	await start_game(GameState.Phase.BLACKOUT)
	check(GameState.phase == GameState.Phase.BLACKOUT and GameState.checkpoint_phase == GameState.Phase.BLACKOUT, "start-phase BLACKOUT + checkpoint")
	check(flow.missions.is_completed(&"scanners") and flow.missions.is_active(&"power_weapon"), "missions 1-4 auto-completed, 5 active")
	player.survival.set_value(&"oxygen", 4.0)
	check(await wait_until(func() -> bool: return int(counters.get(&"player_died", 0)) == 1, 9.0), "player dies of suffocation")
	check(player.get_death_reason() == &"suffocation", "death reason suffocation")
	check(await wait_until(func() -> bool: return GameState.phase == GameState.Phase.GAME_OVER, 3.0), "phase GAME_OVER")
	check(game_over_reason == &"suffocation", "Events.game_over(&\"suffocation\")")
	check(int(GameState.run_stats["deaths"]) == 1, "deaths == 1")

	print("=== AUTOTEST: start at INVASION ===")
	GameState.reset_run()
	await start_game(GameState.Phase.INVASION)
	check(GameState.phase == GameState.Phase.INVASION, "start-phase INVASION")
	check(player.has_weapon(), "blaster equipped at once")
	check(flow.missions.is_active(&"destroy_keys"), "mission 6 active")
	check(await wait_until(func() -> bool: return attack_time >= 0.0, 3.0), "enemy_attack_started fired")
	# Key hit: 4 HP, i-frames + reason keys
	var key_damage := 4.0
	var hp0 := player.survival.get_value(&"health")
	player.take_damage(key_damage, player.global_position + Vector3(2, 1, 0), &"key")
	player.take_damage(key_damage, player.global_position + Vector3(2, 1, 0), &"key")
	check(is_equal_approx(player.survival.get_value(&"health"), hp0 - 4.0), "a key hit costs 4 HP, then 0.8 s invulnerability")
	# 25 spaced hits kill from full health: skip ahead to 2 hits left.
	player.survival.set_value(&"health", 2.0 * key_damage)
	for i in 2:
		await wait_sec(0.85)
		player.take_damage(key_damage, Vector3.INF, &"key")
	check(player.is_dead() and player.get_death_reason() == &"keys", "key hits kill the player (reason keys)")

	print("=== AUTOTEST: F8 debug skip through the whole game ===")
	GameState.reset_run()
	await start_game(-1)
	var guard := 0
	while finale_path == "" and guard < 40:
		guard += 1
		flow.debug_skip()
		await wait_sec(2.2 if flow.step == GPGameFlow.Step.EAT else 0.6)
		if flow.step == GPGameFlow.Step.ORBIT or flow.step == GPGameFlow.Step.ARRIVAL:
			await wait_sec(0.3)
	check(finale_path == SceneLoader.CUTSCENE_FINALE, "debug_skip reaches the finale (%d skips)" % guard)

	Engine.time_scale = 1.0
	print("AUTOTEST RESULT: %s (%d passed, %d failed)" % ["PASS" if failures == 0 else "FAIL", passes, failures])
	get_tree().quit(0 if failures == 0 else 1)
