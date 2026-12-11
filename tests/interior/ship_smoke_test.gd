extends Node
## ============================================================================
##  Headless smoke test of the ship interior contract (§4.3) + lighting/space
##  modes. Run:  godot --headless --path . res://tests/interior/ship_smoke_test.tscn
##  Prints PASS/FAIL per check, exit code 0 = all passed.
## ============================================================================

const SHIP := "res://scenes/ship/ship_interior.tscn"
const REQUIRED := [&"Anchor_PlayerSpawn", &"Anchor_NavConsole", &"Anchor_ScannerConsole", &"Anchor_AirlockPanel",
	&"Anchor_Breaker", &"Anchor_WeaponPickup"]
const ROOMS := {&"bridge": "Мостик", &"quarters": "Жилой отсек", &"food_storage": "Склад еды", &"airlock": "Шлюз",
	&"armory": "Оружейная", &"electrical": "Электрощитовая", &"corridor": "Коридор"}

var _fails := 0


func _check(cond: bool, what: String) -> void:
	print("  %s %s" % ["PASS" if cond else "FAIL", what])
	if not cond:
		_fails += 1


func _ready() -> void:
	print("[ship_smoke_test]")
	var ship: Node3D = (load(SHIP) as PackedScene).instantiate()
	add_child(ship)
	await get_tree().process_frame
	_check(ship.is_in_group(&"ship_interior"), "root in group ship_interior")
	var gs := get_node_or_null(^"/root/GameState")
	_check(gs != null and gs.get(&"ship") == ship, "GameState.ship = ship")
	for id: StringName in REQUIRED:
		var a: Node3D = ship.call(&"get_anchor", id)
		_check(a is Marker3D and a.is_in_group(&"anchor"), "anchor %s" % id)
	var food: Array = ship.call(&"get_anchors", &"food_spawn")
	var enemies: Array = ship.call(&"get_anchors", &"enemy_spawn")
	var sparks: Array = ship.call(&"get_anchors", &"spark_point")
	_check(food.size() >= 10, "food_spawn >= 10 (%d)" % food.size())
	_check(enemies.size() >= 8, "enemy_spawn >= 8 (%d)" % enemies.size())
	_check(sparks.size() >= 6, "spark_point >= 6 (%d)" % sparks.size())
	for e: Node3D in enemies:
		_check(e.global_position.y >= 1.2 and e.global_position.y <= 2.2, "%s height %.2f" % [e.name, e.global_position.y])
	# room zones + food distribution
	var zones := get_tree().get_nodes_in_group(&"room_zone")
	var seen := {}
	var per_room := {}
	for z: Node in zones:
		var area := z as Area3D
		_check(area != null and area.collision_mask == 2, "%s is Area3D with mask = layer 2" % z.name)
		var rid: StringName = area.get_meta(&"room_id")
		seen[rid] = area.get_meta(&"room_name")
		var shape := (area.get_child(0) as CollisionShape3D).shape as BoxShape3D
		var box := AABB(area.global_position - shape.size * 0.5, shape.size)
		for f: Node3D in food:
			if box.has_point(f.global_position):
				per_room[rid] = per_room.get(rid, 0) + 1
	for rid: StringName in ROOMS:
		_check(seen.get(rid, "") == ROOMS[rid], "room zone %s «%s»" % [rid, ROOMS[rid]])
	_check(per_room.get(&"quarters", 0) >= 4, "food in quarters >= 4 (%d)" % per_room.get(&"quarters", 0))
	_check(per_room.get(&"food_storage", 0) >= 3, "food in food storage >= 3 (%d)" % per_room.get(&"food_storage", 0))
	var nav := ship.get_node_or_null(^"NavRegion") as NavigationRegion3D
	_check(nav != null and nav.is_in_group(&"ship_navmesh") and nav.navigation_mesh.get_polygon_count() > 0, "NavRegion baked")
	_check(is_equal_approx(nav.navigation_mesh.cell_size, 0.1) and is_equal_approx(nav.navigation_mesh.agent_radius, 0.35), "navmesh cell 0.1 / radius 0.35")
	var env := ship.get_node_or_null(^"WorldEnvironment")
	_check(env != null and env.is_in_group(&"quality_environment"), "WorldEnvironment in quality_environment")
	var sun := ship.get_node_or_null(^"SpaceView/Sun") as DirectionalLight3D
	_check(sun != null and sun.light_cull_mask == 1 << 19, "sun cull mask = layer 20 only")
	var bad_lights := 0
	for l: Node in ship.get_node(^"Lights").find_children("*", "Light3D", true, false):
		if ((l as Light3D).light_cull_mask & (1 << 19)) != 0:
			bad_lights += 1
	_check(bad_lights == 0, "interior lights exclude layer 20")
	for g: StringName in [&"breaker_panel", &"console_nav", &"console_scanner", &"panel_airlock"]:
		var n := get_tree().get_first_node_in_group(g)
		_check(n != null, "device group %s present" % g)
	# modes (through the Events bus like Gameplay does)
	var ev := get_node_or_null(^"/root/Events")
	if ev:
		ev.emit_signal(&"space_view_mode_changed", &"orbit")
		ev.emit_signal(&"lighting_mode_changed", &"blackout")
		await get_tree().create_timer(2.0).timeout
		_check(ship.call(&"get_lighting_mode") == &"blackout", "blackout mode applied")
		var main_on := 0
		for l: Node in get_tree().get_nodes_in_group(&"ship_light_main"):
			if (l as Light3D).visible:
				main_on += 1
		_check(main_on == 0, "main lights off in blackout (%d on)" % main_on)
		ev.emit_signal(&"lighting_mode_changed", &"restored")
		await get_tree().create_timer(5.0).timeout
		main_on = 0
		for l: Node in get_tree().get_nodes_in_group(&"ship_light_main"):
			if (l as Light3D).visible:
				main_on += 1
		_check(main_on == get_tree().get_nodes_in_group(&"ship_light_main").size(), "all main lights back after restore (%d on)" % main_on)
		ev.emit_signal(&"lighting_mode_changed", &"alarm")
		ev.emit_signal(&"lighting_mode_changed", &"normal")
		ev.emit_signal(&"space_view_mode_changed", &"cruise")
		await get_tree().create_timer(0.5).timeout
	print("[ship_smoke_test] %s (%d failures)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	get_tree().quit(0 if _fails == 0 else 1)
