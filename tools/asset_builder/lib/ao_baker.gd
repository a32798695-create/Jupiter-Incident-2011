extends RefCounted
## ============================================================================
##  AO baker: hemisphere ray sampling against the builder's own geometry
##  (physics trimesh, offline only). Writes UV2 = (ao, dirt) per vertex.
##  Must be awaited:  await AOBaker.bake(tree, mb, {...})
##  Options:
##    rays (int, 12)          samples per unique vertex
##    max_dist (float, 1.0)   occlusion radius (metres)
##    strength (float, 1.0)
##    skip_slots (Dict)       slots whose UV2 is preserved (emissive data)
##    non_occluders (Dict)    slots not used as occluders (glass, decals...)
##    extra_faces (PackedVector3Array)  additional occluder triangles
##    floor_y (float, NAN)    dirt grows near this height (NAN = off)
## ============================================================================

const BAKE_LAYER := 1 << 29


static func _dirs(count: int) -> PackedVector3Array:
	# cosine-weighted hemisphere (z up), golden-angle spiral
	var out := PackedVector3Array()
	var ga := PI * (3.0 - sqrt(5.0))
	for i in count:
		var u := (float(i) + 0.5) / count
		var r := sqrt(u)
		var a := ga * i
		out.append(Vector3(cos(a) * r, sin(a) * r, sqrt(maxf(0.0, 1.0 - u))))
	return out


static func bake(tree: SceneTree, mb: RefCounted, opts: Dictionary = {}) -> void:
	var rays: int = opts.get("rays", 12)
	var max_dist: float = opts.get("max_dist", 1.0)
	var strength: float = opts.get("strength", 1.0)
	var skip: Dictionary = opts.get("skip_slots", {})
	var non_occ: Dictionary = opts.get("non_occluders", {})
	var floor_y: float = opts.get("floor_y", NAN)
	var faces := PackedVector3Array()
	for k in mb.surfs:
		if non_occ.has(k):
			continue
		faces.append_array(mb.surfs[k].verts)
	var extra: PackedVector3Array = opts.get("extra_faces", PackedVector3Array())
	faces.append_array(extra)
	if faces.is_empty():
		return
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	var body := StaticBody3D.new()
	body.collision_layer = BAKE_LAYER
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	tree.root.add_child(body)
	await tree.physics_frame
	await tree.physics_frame
	var space := tree.root.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.new()
	q.collision_mask = BAKE_LAYER
	q.hit_back_faces = true
	q.hit_from_inside = false
	var dirs := _dirs(rays)
	var cache := {}
	var eps := maxf(max_dist * 0.004, 0.0015)
	for k in mb.surfs:
		if skip.has(k):
			continue
		var s = mb.surfs[k]
		var n_verts: int = s.verts.size()
		for i in n_verts:
			var p: Vector3 = s.verts[i]
			var n: Vector3 = s.norms[i]
			var key := hash(Vector3i((p * 512.0).round())) ^ (hash(Vector3i((n * 6.0).round())) * 31)
			var res: Variant = cache.get(key)
			if res == null:
				var t := (Vector3.UP if absf(n.y) < 0.9 else Vector3.RIGHT).cross(n).normalized()
				var b := n.cross(t)
				# per-vertex pattern rotation to trade banding for noise
				var rot := fmod(absf(p.x * 12.9898 + p.y * 78.233 + p.z * 37.719) * 43.7585, TAU)
				var cr := cos(rot)
				var sr := sin(rot)
				var occ := 0.0
				var origin := p + n * eps
				for d in dirs:
					var dx := d.x * cr - d.y * sr
					var dy := d.x * sr + d.y * cr
					var w := t * dx + b * dy + n * d.z
					q.from = origin
					q.to = origin + w * max_dist
					var hit := space.intersect_ray(q)
					if not hit.is_empty():
						var dist: float = origin.distance_to(hit.position)
						occ += 1.0 - dist / max_dist
				var ao := clampf(1.0 - occ / rays * strength * 1.35, 0.08, 1.0)
				var dirt := clampf((1.0 - ao) * 1.4, 0.0, 1.0)
				if not is_nan(floor_y):
					dirt = maxf(dirt, smoothstep(0.35, 0.0, p.y - floor_y) * 0.55 * (1.0 - absf(n.y)))
					if n.y > 0.75 and p.y - floor_y > 0.2:
						dirt = maxf(dirt, 0.3)
				res = Vector2(ao, dirt)
				cache[key] = res
			s.uv2s[i] = res
	body.queue_free()
	await tree.process_frame
