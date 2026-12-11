class_name GPShipQuery
extends RefCounted
## Helpers to query the ship level through its contract (docs §4.3) only:
## get_anchor()/get_anchors() by duck typing, with name/group search fallbacks,
## room zones ("room_zone" Area3D + room_id metadata) and floor probing.


## Marker by exact name (ship.get_anchor() or a recursive name search).
static func get_anchor(ship: Node, id: StringName) -> Node3D:
	if ship == null:
		return null
	if ship.has_method(&"get_anchor"):
		var a := ship.call(&"get_anchor", id) as Node3D
		if a:
			return a
	return ship.find_child(String(id), true, false) as Node3D


## Markers of a group (ship.get_anchors() or the scene tree group).
static func get_anchors(ship: Node, group: StringName) -> Array[Node3D]:
	var out: Array[Node3D] = []
	if ship and ship.has_method(&"get_anchors"):
		var arr: Variant = ship.call(&"get_anchors", group)
		if arr is Array:
			for n: Variant in arr:
				if n is Node3D:
					out.append(n)
	if out.is_empty() and ship and ship.is_inside_tree():
		for n in ship.get_tree().get_nodes_in_group(group):
			if n is Node3D and (n == ship or ship.is_ancestor_of(n)):
				out.append(n)
	return out


## room_id of the room zone containing `point` (&"" when outside every zone).
static func room_at(tree: SceneTree, point: Vector3) -> StringName:
	if tree == null:
		return &""
	for z in tree.get_nodes_in_group(&"room_zone"):
		var area := z as Node3D
		if area == null:
			continue
		for c in area.get_children():
			var cs := c as CollisionShape3D
			if cs == null or cs.shape == null or cs.disabled:
				continue
			var local := cs.global_transform.affine_inverse() * point
			if _shape_contains(cs.shape, local):
				return StringName(area.get_meta(&"room_id", &""))
	return &""


static func _shape_contains(shape: Shape3D, p: Vector3) -> bool:
	if shape is BoxShape3D:
		var h := (shape as BoxShape3D).size * 0.5
		return absf(p.x) <= h.x and absf(p.y) <= h.y and absf(p.z) <= h.z
	if shape is SphereShape3D:
		return p.length() <= (shape as SphereShape3D).radius
	if shape is CylinderShape3D:
		var cy := shape as CylinderShape3D
		return Vector2(p.x, p.z).length() <= cy.radius and absf(p.y) <= cy.height * 0.5
	if shape is CapsuleShape3D:
		var cp := shape as CapsuleShape3D
		return Vector2(p.x, p.z).length() <= cp.radius and absf(p.y) <= cp.height * 0.5
	var aabb := shape.get_debug_mesh().get_aabb() if shape.get_debug_mesh() else AABB()
	return aabb.has_point(p)


## Floor height below `pos` (ray down up to `max_down` m); returns pos.y when nothing is hit.
static func floor_below(world: World3D, pos: Vector3, max_down: float = 3.0, exclude: Array[RID] = []) -> Vector3:
	if world == null:
		return pos
	var q := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 0.3, pos + Vector3.DOWN * max_down, 1)
	q.exclude = exclude
	var hit: Dictionary = world.direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return pos
	return hit.get("position", pos)


## Flat (XZ) forward of a marker (its -Z), never zero.
static func flat_forward(node: Node3D) -> Vector3:
	var f := -node.global_basis.z
	f.y = 0.0
	if f.length_squared() < 0.0001:
		return Vector3.FORWARD
	return f.normalized()
