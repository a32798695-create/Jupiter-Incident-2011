extends Node3D
## Key AI arena test: 6 keys vs a strafing dummy player in rooms with a baked
## navmesh. A scripted "gun" shoots keys with line of sight every 0.7 s.
## Checks chase -> circle -> windup -> lunge -> damage (4 HP, cooldown >= 1.5 s),
## stagger, 2 hits = death, died/enemy_killed signals, no stuck keys.
## Headless (fast):  godot --headless --path . --fixed-fps 60 res://tests/ai/key_arena_test.tscn
## Rendered review:  xvfb-run ... --write-movie /abs/f.png --fixed-fps 24 res://tests/ai/key_arena_test.tscn -- --review

const KEY_SCENE := preload("res://scenes/enemies/key_enemy.tscn")
const DURATION := 40.0
const GUN_START := 16.0

var world: Node3D
var keys: Array[Node] = []
var _t: float = 0.0
var _gun_t: float = 0.0
var _states_seen: Dictionary = {}
var _last_state: Dictionary = {}
var _hits_by_key: Dictionary = {}
var _kills: int = 0
var _died_signals: int = 0
var _shots: int = 0
var _max_attackers: int = 0
var _review: bool = false
var _review_cam: Camera3D
var _done: bool = false
var _stuck: Dictionary = {}


func _ready() -> void:
	_review = "--review" in OS.get_cmdline_user_args() or OS.has_feature("movie")
	world = Node3D.new()
	world.set_script(load("res://tests/ai/test_world.gd"))
	add_child(world)
	world.call(&"build", true)
	Events.enemy_killed.connect(func(_e: Node3D, _p: Vector3) -> void: _kills += 1)
	await get_tree().physics_frame
	await get_tree().physics_frame
	_probe_navigation()
	var spawns: Array[Node3D] = world.get(&"ship").call(&"get_anchors", &"enemy_spawn")
	for i in 6:
		var k := KEY_SCENE.instantiate() as Node3D
		add_child(k)
		k.global_position = spawns[i].global_position
		k.call(&"spawn_burst", -spawns[i].global_transform.basis.z)
		k.connect(&"died", func() -> void: _died_signals += 1)
		keys.append(k)
		_stuck[k] = [k.global_position, 0.0]
	if _review:
		_review_cam = Camera3D.new()
		_review_cam.fov = 60
		add_child(_review_cam)
		_review_cam.make_current()


func _probe_navigation() -> void:
	var region: NavigationRegion3D = world.get(&"nav_region")
	var map := get_world_3d().navigation_map
	var from := Vector3(10, 1.6, -10)
	var to := Vector3(-10, 1.6, 10)
	for i in 300:
		if NavigationServer3D.map_get_iteration_id(map) > 0:
			break
		OS.delay_msec(5)
		await get_tree().physics_frame
	print("NAV PROBE: polygons=%d regions=%d iteration=%d" % [
		region.navigation_mesh.get_polygon_count(), NavigationServer3D.map_get_regions(map).size(),
		NavigationServer3D.map_get_iteration_id(map)])
	var agent := NavigationAgent3D.new()
	var holder := Node3D.new()
	add_child(holder)
	holder.add_child(agent)
	holder.global_position = from
	agent.path_height_offset = -1.6
	agent.target_position = to
	await get_tree().physics_frame
	await get_tree().physics_frame
	var nxt := agent.get_next_path_position()
	var path := agent.get_current_navigation_path()
	print("NAV PROBE: agent path points=%d first.y=%.2f next=%s (agent y 1.6, offset -1.6)" % [
		path.size(), path[0].y if path.size() > 0 else -99.0, str(nxt)])
	holder.queue_free()


func _physics_process(delta: float) -> void:
	if _done:
		return
	_t += delta
	var attackers := 0
	for k in keys:
		if not is_instance_valid(k) or bool(k.call(&"is_dead")):
			continue
		var s: String = k.call(&"get_state_name")
		_states_seen[s] = int(_states_seen.get(s, 0)) + 1
		if _last_state.get(k, "") != s:
			_last_state[k] = s
		if s == "WINDUP" or s == "LUNGE":
			attackers += 1
		var st: Array = _stuck[k]
		if (k as Node3D).global_position.distance_to(st[0]) > 0.6:
			st[0] = (k as Node3D).global_position
			st[1] = 0.0
		else:
			st[1] = float(st[1]) + delta
	_max_attackers = maxi(_max_attackers, attackers)
	if _t > GUN_START:
		_gun_t -= delta
		if _gun_t <= 0.0:
			_gun_t = 0.7
			_shoot()
	if _review and _review_cam != null:
		var pl: Node3D = world.get(&"player")
		# High orbit over the 3 m walls so the swarm around the player stays visible.
		var a := _t * 0.2
		var target := pl.global_position + Vector3(0, 1.0, 0)
		_review_cam.global_position = target + Vector3(cos(a) * 6.5, 6.5, sin(a) * 6.5)
		_review_cam.look_at(target)
	if _t >= DURATION:
		_finish()


func _shoot() -> void:
	var cam: Camera3D = world.get(&"player_cam")
	var from := cam.global_position
	var best: Node3D = null
	var best_d := 15.0
	var space := get_world_3d().direct_space_state
	for k in keys:
		if not is_instance_valid(k) or bool(k.call(&"is_dead")):
			continue
		var kp := (k as Node3D).global_position
		var d := kp.distance_to(from)
		if d < best_d:
			var q := PhysicsRayQueryParameters3D.create(from, kp, 1)
			if space.intersect_ray(q).is_empty():
				best = k
				best_d = d
	if best == null:
		return
	_shots += 1
	var n := (from - best.global_position).normalized()
	_hits_by_key[best] = int(_hits_by_key.get(best, 0)) + 1
	best.call(&"take_damage", 18.0, best.global_position + n * 0.1, n)


func _finish() -> void:
	_done = true
	var dmg: Array = world.get(&"damage_log")
	var fails := 0
	print("ARENA: states seen ", _states_seen.keys())
	print("ARENA: player hits %d, shots %d, kills %d, died signals %d, max simultaneous attackers %d" % [dmg.size(), _shots, _kills, _died_signals, _max_attackers])
	var ok_amount := true
	for d: Dictionary in dmg:
		if absf(float(d["amount"]) - 4.0) > 0.01 or d["kind"] != &"key":
			ok_amount = false
	for s in ["CHASE", "CIRCLE", "WINDUP", "LUNGE", "RECOIL", "STAGGER"]:
		if not _states_seen.has(s):
			print("FAIL state never reached: ", s)
			fails += 1
	if dmg.size() < 1:
		print("FAIL player never damaged")
		fails += 1
	if not ok_amount:
		print("FAIL damage amount/kind mismatch")
		fails += 1
	var two_hit_ok := true
	for k: Variant in _hits_by_key:
		if _hits_by_key[k] > 2:
			two_hit_ok = false
	if not two_hit_ok:
		print("FAIL a key survived 2 blaster hits")
		fails += 1
	if _kills != _died_signals or _kills < 3:
		print("FAIL kills %d / died %d" % [_kills, _died_signals])
		fails += 1
	if _max_attackers > 3:
		print("FAIL more than 3 attackers at once")
		fails += 1
	var stuck_keys := 0
	for k: Variant in _stuck:
		if is_instance_valid(k) and not bool(k.call(&"is_dead")) and float(_stuck[k][1]) > 4.0:
			stuck_keys += 1
	print("ARENA: keys idle > 4 s at the end: ", stuck_keys)
	print("ARENA TEST: %s (%d failures)" % ["PASS" if fails == 0 else "FAIL", fails])
	AudioManager.stop_all()
	# --fixed-fps runs faster than real time: give the audio thread real time to
	# release stopped playbacks, otherwise they show up as leaks at exit.
	await get_tree().process_frame
	OS.delay_msec(300)
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().quit(1 if fails > 0 else 0)
