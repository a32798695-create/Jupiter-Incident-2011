extends Node
## Rendered showcase of the gameplay feel (not part of the game). Plays scripted
## moments (walk, hold-interact, eating, blackout + breaker mini-task, equip,
## fire, reload, sprint, wall-clip, hit, death) and saves screenshots.
## Run (needs a display, e.g. xvfb-run):
##   godot --path . --resolution 960x540 --fixed-fps 30 res://tests/gameplay/showcase.tscn -- --showcase-out=/tmp/shots [--showcase=cruise|blackout|invasion]

const GAME_SCENE := "res://scenes/game/game.tscn"

var out_dir := "user://showcase/"
var only := ""
var game: GPGame
var player: GPPlayer


func _ready() -> void:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--showcase-out="):
			out_dir = a.get_slice("=", 1).trim_suffix("/") + "/"
		elif a.begins_with("--showcase="):
			only = a.get_slice("=", 1)
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run.call_deferred()


func wait_sec(sec: float) -> void:
	var t := 0.0
	while t < sec:
		await get_tree().process_frame
		t += get_process_delta_time()


func shot(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(out_dir + shot_name + ".png")


func start_game(phase: int) -> void:
	if game and is_instance_valid(game):
		game.queue_free()
		await wait_sec(0.1)
	Engine.time_scale = 1.0
	GameState.reset_run()
	GameState.start_phase_override = phase
	GameState.skip_cutscenes = true
	game = (load(GAME_SCENE) as PackedScene).instantiate() as GPGame
	game.food_seed = 7
	add_child(game)
	game.flow.scene_change_enabled = false
	player = game.player
	await wait_sec(0.2)


func face_device(anchor_id: StringName, device_id: StringName) -> void:
	var a := GPShipQuery.get_anchor(game.ship, anchor_id)
	var f := GPShipQuery.flat_forward(a)
	player.teleport_to(a.global_position - f * 0.75, atan2(-f.x, -f.z))
	player.look_at_point((game.devices[device_id] as GPInteractable).get_focus_point())
	await wait_sec(0.35)


## Ship-agnostic standing spot near a world point: the closest navmesh point on
## the floor (real ship), else `target + fallback_offset` (navmesh-less fallback ship).
func stand_near(target: Vector3, fallback_offset: Vector3) -> Vector3:
	var map := player.get_world_3d().navigation_map
	if NavigationServer3D.map_get_regions(map).size() > 0:
		var p := NavigationServer3D.map_get_closest_point(map, target)
		if Vector2(p.x - target.x, p.z - target.z).length() < 1.6:
			var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 0.6, p + Vector3.DOWN * 2.0, 1)
			var hit := player.get_world_3d().direct_space_state.intersect_ray(q)
			return Vector3(p.x, float(hit.position.y) if hit else p.y, p.z)
	return target + fallback_offset


func yaw_towards(from: Vector3, to: Vector3) -> float:
	var d := to - from
	return atan2(-d.x, -d.z)


## Horizontal direction with the longest free line of sight at eye height.
func clear_direction(from: Vector3) -> Dictionary:
	var best := {"dir": Vector3.FORWARD, "dist": 0.0}
	var space := player.get_world_3d().direct_space_state
	var eye := from + Vector3.UP * 1.6
	for i in 24:
		var a := TAU * float(i) / 24.0
		var dir := Vector3(sin(a), 0.0, -cos(a))
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(eye, eye + dir * 12.0, 1))
		var dist := eye.distance_to(hit.position) if hit else 12.0
		if dist > float(best.dist):
			best = {"dir": dir, "dist": dist}
	return best


## Nearest live enemy within 10 m that the player can see (world layer only).
func wait_for_visible_enemy(timeout: float) -> Node3D:
	var t := 0.0
	while t <= timeout:
		var eye := player.get_eye_position()
		var best: Node3D = null
		var best_d := 10.0
		for n in get_tree().get_nodes_in_group(&"enemy"):
			var e := n as Node3D
			if e == null or (e.has_method(&"is_dead") and e.call(&"is_dead")):
				continue
			var d := eye.distance_to(e.global_position)
			if d >= best_d:
				continue
			var q := PhysicsRayQueryParameters3D.create(eye, e.global_position, 1)
			if player.get_world_3d().direct_space_state.intersect_ray(q).is_empty():
				best = e
				best_d = d
		if best:
			return best
		await wait_sec(0.2)
		t += 0.2
	return null


func tap(action: StringName) -> void:
	Input.action_press(action)
	await get_tree().process_frame
	await get_tree().process_frame
	Input.action_release(action)


func _run() -> void:
	if only == "" or only == "cruise":
		await _cruise()
	if only == "" or only == "blackout":
		await _blackout()
	if only == "" or only == "invasion":
		await _invasion()
	print("SHOWCASE DONE -> ", out_dir)
	get_tree().quit()


func _cruise() -> void:
	await start_game(GameState.Phase.CRUISE)
	await wait_sec(1.2)
	await shot("a1_spawn")
	Input.action_press(&"move_forward")
	await wait_sec(1.1)
	await shot("a2_walk")
	Input.action_release(&"move_forward")
	await face_device(&"Anchor_NavConsole", &"nav")
	await shot("a3_nav_prompt")
	Input.action_press(&"interact")
	await wait_sec(1.0)
	await shot("a4_nav_hold")
	await wait_sec(1.3)
	Input.action_release(&"interact")
	await wait_sec(1.4)
	var item := game.food.get_nearest_food(player.global_position, &"quarters")
	var stand := stand_near(item.global_position, Vector3(0.0, -item.global_position.y, -0.9))
	player.teleport_to(stand, yaw_towards(stand, item.global_position))
	player.look_at_point(item.get_focus_point())
	await wait_sec(0.4)
	await shot("a5_food_focus")
	await tap(&"interact")
	for t: float in [0.25, 0.35, 0.4, 0.4, 0.4]:
		await wait_sec(t)
		await shot("a6_eat_%.2f" % (Time.get_ticks_msec() / 1000.0))
	await wait_sec(0.6)


func _blackout() -> void:
	await start_game(GameState.Phase.BLACKOUT)
	await wait_sec(1.6)
	await shot("b1_blackout")
	player.look_at_point(player.get_eye_position() + Vector3(1.0, -0.15, -1.0))
	await wait_sec(0.3)
	await shot("b2_flashlight")
	await face_device(&"Anchor_Breaker", &"breaker")
	await shot("b3_breaker_prompt")
	await tap(&"interact")
	await wait_sec(0.7)
	await shot("b4_minigame")
	var mg := game.flow.get_minigame()
	if mg == null:
		return
	mg.flip_breaker(mg.get_next_breaker())
	await wait_sec(0.25)
	var wrong := 0
	while wrong == mg.get_next_breaker() or mg.sequence.slice(0, mg.step).has(wrong):
		wrong += 1
	mg.flip_breaker(wrong)
	await wait_sec(0.08)
	await shot("b5_wrong")
	await wait_sec(0.5)
	for i in 3:
		mg.flip_breaker(mg.get_next_breaker())
		await wait_sec(0.2)
	mg.set_lever(0.55)
	await wait_sec(0.1)
	await shot("b6_lever")
	mg.set_lever(0.97)
	mg.release_lever()
	await wait_sec(0.5)
	await shot("b7_restored")
	await wait_sec(1.6)
	await shot("b8_invasion")


func _invasion() -> void:
	await start_game(GameState.Phase.INVASION)
	for i in 4:
		await wait_sec(0.28)
		await shot("c1_equip_%d" % i)
	await wait_sec(0.8)
	# Face the nearest visible key (the waves are already flying in); otherwise
	# aim down the longest free line of sight.
	var key := await wait_for_visible_enemy(4.0)
	if key:
		player.look_at_point(key.global_position)
	else:
		var lane := clear_direction(player.global_position)
		player.look_at_point(player.get_eye_position() + (lane.dir as Vector3) * 6.0)
	await wait_sec(0.3)
	await shot("c2_ready")
	Input.action_press(&"fire")
	for i in 3:
		if key and is_instance_valid(key) and not key.call(&"is_dead"):
			player.look_at_point(key.global_position)
		await get_tree().process_frame
		await shot("c3_fire_%d" % i)
		await wait_sec(0.1)
	await wait_sec(0.4)
	Input.action_release(&"fire")
	key = await wait_for_visible_enemy(2.0)
	if key:
		player.look_at_point(key.global_position)
		await wait_sec(0.2)
		await shot("c3b_keys")
	await tap(&"reload")
	for i in 4:
		await wait_sec(0.35)
		await shot("c4_reload_%d" % i)
	await wait_sec(0.6)
	Input.action_press(&"sprint")
	Input.action_press(&"move_forward")
	await wait_sec(0.9)
	await shot("c5_sprint")
	Input.action_release(&"sprint")
	Input.action_release(&"move_forward")
	await wait_sec(0.4)
	var space := player.get_world_3d().direct_space_state
	for z: float in [-0.4, 2.0, 4.5, 6.0, -3.0, 9.0]:
		var q := PhysicsRayQueryParameters3D.create(Vector3(0.0, 1.5, z), Vector3(-2.0, 1.5, z), 1)
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			player.teleport_to(Vector3((hit["position"] as Vector3).x + 0.5, 0.0, z), PI * 0.5)
			break
	player.set_look(PI * 0.5, 0.0)
	await wait_sec(0.6)
	await shot("c6_wall")
	player.take_damage(25.0, player.global_position + Vector3(2.0, 1.0, 0.0), &"key")
	await wait_sec(0.12)
	await shot("c7_hit")
	player.kill(&"keys")
	await wait_sec(1.2)
	await shot("c8_death")
	await wait_sec(1.5)
	await shot("c9_gameover")
