extends Node3D
## Reachability check for item spots (food_spawn anchors + Anchor_WeaponPickup):
##  - food rests on an open top surface 0.7..1.2 m high with a collider right under it
##    and no collider around the item volume;
##  - a standing camera (1.65 m) 0.6..1.2 m away on the navmesh has a clear line of sight;
##  - the weapon pickup is visible from 0.9 m behind its marker (marker -Z faces the item).
## Run: godot --headless --path . res://tests/interior/food_reach_test.tscn

const SHIP := "res://scenes/ship/ship_interior.tscn"
const EYE := 1.65
const MASK_WORLD := 1

var _fails := 0


func _ready() -> void:
	var ship: Node3D = (load(SHIP) as PackedScene).instantiate()
	add_child(ship)
	var map := get_world_3d().navigation_map
	var spawn := ship.call(&"get_anchor", &"Anchor_PlayerSpawn") as Node3D
	for i in 600:
		await get_tree().physics_frame
		if i > 4 and NavigationServer3D.map_get_iteration_id(map) > 0 and spawn \
				and NavigationServer3D.map_get_closest_point(map, spawn.global_position).distance_to(spawn.global_position) < 0.2:
			break
	await get_tree().physics_frame
	var space := get_world_3d().direct_space_state
	var foods := get_tree().get_nodes_in_group(&"food_spawn")
	print("[reach] food spots: %d" % foods.size())
	for n: Node in foods:
		_check_food(space, map, n as Node3D)
	var wa := ship.call(&"get_anchor", &"Anchor_WeaponPickup") as Node3D
	if wa == null:
		_fail("Anchor_WeaponPickup missing")
	else:
		_check_weapon(space, map, wa)
	print("[reach] %s (%d failures)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	get_tree().quit(0 if _fails == 0 else 1)


func _fail(msg: String) -> void:
	_fails += 1
	print("[reach] FAIL ", msg)


func _ray(space: PhysicsDirectSpaceState3D, a: Vector3, b: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(a, b, MASK_WORLD)
	q.hit_from_inside = true
	return space.intersect_ray(q)


func _visible_from(space: PhysicsDirectSpaceState3D, feet: Vector3, target: Vector3) -> bool:
	var eye := Vector3(feet.x, EYE, feet.z)  # navmesh sits ~0.2 above the floor; feet are on y=0
	var hit := _ray(space, eye, target)
	return hit.is_empty() or (hit["position"] as Vector3).distance_to(target) < 0.06


func _on_nav(map: RID, p: Vector3) -> Vector3:
	var c := NavigationServer3D.map_get_closest_point(map, p)
	if Vector2(c.x - p.x, c.z - p.z).length() > 0.08 or absf(c.y - p.y) > 0.3:
		return Vector3.INF
	return c


func _check_food(space: PhysicsDirectSpaceState3D, map: RID, a: Node3D) -> void:
	var p := a.global_position
	var tag := "%s (%.2f, %.2f, %.2f)" % [a.name, p.x, p.y, p.z]
	var ok := true
	if p.y < 0.7 or p.y > 1.2:
		_fail("%s height %.2f outside 0.7..1.2" % [tag, p.y])
		ok = false
	var down := _ray(space, p + Vector3(0, 0.06, 0), p - Vector3(0, 0.4, 0))
	if down.is_empty() or absf((down["position"] as Vector3).y - p.y) > 0.03:
		_fail("%s no collider right under it (hit y=%s)" % [tag, "none" if down.is_empty() else "%.2f" % (down["position"] as Vector3).y])
		ok = false
	var pq := PhysicsShapeQueryParameters3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.14, 0.08, 0.14)
	pq.shape = box
	pq.collision_mask = MASK_WORLD
	pq.transform = Transform3D(Basis.IDENTITY, p + Vector3(0, 0.06, 0))
	if not space.intersect_shape(pq, 1).is_empty():
		_fail("%s item volume overlaps a collider" % tag)
		ok = false
	var target := p + Vector3(0, 0.05, 0)
	var seen := 0
	var best := Vector3.INF
	for ri in 7:
		var r := 0.6 + ri * 0.1
		for k in 36:
			var ang := TAU * k / 36.0
			var c := _on_nav(map, Vector3(p.x + cos(ang) * r, 0.0, p.z + sin(ang) * r))
			if c == Vector3.INF:
				continue
			if _visible_from(space, c, target):
				seen += 1
				if best == Vector3.INF:
					best = c
	if seen == 0:
		_fail("%s not visible from any standing spot 0.6..1.2 m away on the navmesh" % tag)
		ok = false
	if ok:
		print("[reach] ok   %s  stand spots=%d e.g. (%.2f, %.2f)" % [tag, seen, best.x, best.z])


func _check_weapon(space: PhysicsDirectSpaceState3D, map: RID, a: Node3D) -> void:
	var p := a.global_position
	var f := -a.global_basis.z
	f.y = 0.0
	f = f.normalized()
	var stand := p - f * 0.9
	stand.y = 0.0
	var c := _on_nav(map, stand)
	if c == Vector3.INF:
		_fail("weapon stand spot (%.2f, %.2f) is off the navmesh" % [stand.x, stand.z])
		return
	if not _visible_from(space, c, p):
		_fail("weapon not visible from its stand spot")
		return
	print("[reach] ok   Anchor_WeaponPickup (%.2f, %.2f, %.2f) stand (%.2f, %.2f)" % [p.x, p.y, p.z, c.x, c.z])
