extends RefCounted
## ============================================================================
##  Builds res://scenes/ship/ship_interior.tscn:
##    zone meshes (AO baked into UV2) -> assets/models/generated/ship/*.res
##    navmesh (baked from floor rects + projected obstructions) -> .res
##    scene: environment, geometry, collision, NavRegion, occluders, lights,
##    beacons, devices, anchors, room zones, reflection probes, space view.
##  Usage: await BuildShip.build(tree, {"ao": true})   (see build_all.gd)
## ============================================================================

const MB := preload("res://tools/asset_builder/lib/mesh_builder.gd")
const MAT := preload("res://tools/asset_builder/lib/materials.gd")
const AO := preload("res://tools/asset_builder/lib/ao_baker.gd")
const CTX := preload("res://tools/asset_builder/ship/ctx.gd")
const ROOMS := preload("res://tools/asset_builder/ship/rooms.gd")

const OUT_MESH := "res://assets/models/generated/ship/"
const OUT_NAV := "res://assets/models/generated/ship/ship_navmesh.res"
const OUT_ENV := "res://materials/ship/ship_environment.tres"
const OUT_SCENE := "res://scenes/ship/ship_interior.tscn"
const SKY_MAT := "res://resources/sky/space_sky_material.tres"
const SHIP_SCRIPT := "res://scripts/ship/ship_interior.gd"
const LIGHTING_SCRIPT := "res://scripts/ship/ship_lighting.gd"
const SPACE_SCRIPT := "res://scripts/ship/ship_space_view.gd"

const SPACE_LAYER := 1 << 19
const INTERIOR_LIGHT_MASK := 0xFFFFF & ~(1 << 19)
## Ship geometry is split per zone onto visual layers 11..19 so every light only
## touches the zone meshes it should (Mobile: <= 8 omni + 8 spot per mesh).
## Dynamic objects (layers 1-10: world props, viewmodel, vfx, ...) get every light.
const DYNAMIC_LAYERS := 0x3FF
const ZONE_BIT := {"bridge": 10, "neck": 11, "spine_a": 12, "spine_b": 13, "quarters": 14, "electrical": 15,
	"food": 16, "armory": 17, "airlock": 18}
const ZONE_NEIGHBORS := {"neck": ["spine_a"], "spine_a": ["neck", "spine_b"], "spine_b": ["spine_a"]}
const MAIN_COLOR := Color(1.0, 0.95, 0.88)
const EMERGENCY_COLOR := Color(1.0, 0.1, 0.05)


static func build(tree: SceneTree, opts: Dictionary) -> bool:
	var t0 := Time.get_ticks_msec()
	print("[ship] building layout ...")
	var mats := MAT.ship()
	var ctx = CTX.new()
	ROOMS.build(ctx)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_MESH))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://scenes/ship"))
	var meshes := {}
	var total := 0
	for zone: String in ctx.zones:
		var mb: MB = ctx.zones[zone]
		if opts.get("ao", true) and zone != "hull":
			var ta := Time.get_ticks_msec()
			await AO.bake(tree, mb, {"rays": opts.get("ao_rays", 10), "max_dist": 0.9, "strength": 1.0,
				"skip_slots": MAT.EMISSIVE_SLOTS, "non_occluders": MAT.NON_OCCLUDERS, "floor_y": 0.0})
			print("  ao %-11s %5d ms" % [zone, Time.get_ticks_msec() - ta])
		var tris := mb.tri_count()
		total += tris
		var mesh := mb.commit(mats)
		mesh.resource_name = "ship_" + zone
		var path := OUT_MESH + zone + ".res"
		var err := ResourceSaver.save(mesh, path, ResourceSaver.FLAG_COMPRESS | ResourceSaver.FLAG_CHANGE_PATH)
		if err != OK:
			push_error("[ship] cannot save " + path)
			return false
		# reload so the scene references the saved file instead of embedding the mesh
		meshes[zone] = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE)
		print("  zone %-11s tris %6d  surfaces %2d" % [zone, tris, mesh.get_surface_count()])
	print("  total tris %d" % total)
	var navmesh := bake_navmesh(ctx)
	if navmesh == null:
		return false
	var nav_ok: bool = await nav_test(tree, navmesh, ctx)
	_light_report(ctx, meshes)
	var root := assemble(ctx, meshes, navmesh)
	var ps := PackedScene.new()
	var perr := ps.pack(root)
	root.free()
	if perr != OK:
		push_error("[ship] pack failed %d" % perr)
		return false
	if ResourceSaver.save(ps, OUT_SCENE) != OK:
		push_error("[ship] cannot save scene")
		return false
	print("[ship] saved %s  anchors %d  colliders %d  lights %d  (%d ms)  nav %s" % [OUT_SCENE, ctx.anchors.size(),
		ctx.colliders.size(), ctx.lights.size(), Time.get_ticks_msec() - t0, "PASS" if nav_ok else "FAIL"])
	return nav_ok


# ---------------------------------------------------------------------------- navmesh
static func _nav_settings() -> NavigationMesh:
	var nm := NavigationMesh.new()
	nm.cell_size = 0.1
	nm.cell_height = 0.1
	nm.agent_radius = 0.35
	nm.agent_height = 1.8
	nm.agent_max_climb = 0.3
	nm.agent_max_slope = 45.0
	nm.region_min_size = 8.0
	nm.region_merge_size = 20.0
	nm.edge_max_length = 6.0
	nm.edge_max_error = 1.3
	nm.detail_sample_distance = 6.0
	nm.detail_sample_max_error = 1.0
	nm.filter_low_hanging_obstacles = true
	nm.filter_ledge_spans = true
	nm.filter_walkable_low_height_spans = true
	return nm


static func bake_navmesh(ctx: Object) -> NavigationMesh:
	for flip in [false, true]:
		var nm := _nav_settings()
		var src := NavigationMeshSourceGeometryData3D.new()
		var faces := PackedVector3Array()
		for a: AABB in ctx.nav_floors:
			var y := a.position.y
			var p00 := Vector3(a.position.x, y, a.position.z)
			var p10 := Vector3(a.end.x, y, a.position.z)
			var p01 := Vector3(a.position.x, y, a.end.z)
			var p11 := Vector3(a.end.x, y, a.end.z)
			if flip:
				faces.append_array(PackedVector3Array([p00, p01, p10, p10, p01, p11]))
			else:
				faces.append_array(PackedVector3Array([p00, p10, p01, p10, p11, p01]))
		src.add_faces(faces, Transform3D.IDENTITY)
		for o: AABB in ctx.nav_obstacles:
			var outline := PackedVector3Array([Vector3(o.position.x, 0, o.position.z), Vector3(o.end.x, 0, o.position.z),
				Vector3(o.end.x, 0, o.end.z), Vector3(o.position.x, 0, o.end.z)])
			src.add_projected_obstruction(outline, -0.2, 2.6, false)
		NavigationServer3D.bake_from_source_geometry_data(nm, src)
		if nm.get_polygon_count() > 0:
			nm.resource_name = "ship_navmesh"
			ResourceSaver.save(nm, OUT_NAV, ResourceSaver.FLAG_COMPRESS)
			print("  navmesh polys %d verts %d (flip %s)" % [nm.get_polygon_count(), nm.get_vertices().size(), flip])
			return ResourceLoader.load(OUT_NAV, "", ResourceLoader.CACHE_MODE_REPLACE)
	push_error("[ship] navmesh bake produced no polygons")
	return null


static func _path_len(p: PackedVector3Array) -> float:
	var d := 0.0
	for i in range(1, p.size()):
		d += p[i - 1].distance_to(p[i])
	return d


## Path tests between contract anchors (PASS/FAIL printed per check).
static func nav_test(tree: SceneTree, nm: NavigationMesh, ctx: Object) -> bool:
	var map := NavigationServer3D.map_create()
	NavigationServer3D.map_set_cell_size(map, 0.1)
	NavigationServer3D.map_set_cell_height(map, 0.1)
	NavigationServer3D.map_set_active(map, true)
	var reg := NavigationServer3D.region_create()
	NavigationServer3D.region_set_map(reg, map)
	NavigationServer3D.region_set_navigation_mesh(reg, nm)
	# the navigation server syncs maps asynchronously: wait until the region is live
	var probe: Vector3 = Vector3.ZERO
	for a: Dictionary in ctx.anchors:
		if a["name"] == "Anchor_PlayerSpawn":
			probe = (a["xf"] as Transform3D).origin
	for i in 600:
		await tree.physics_frame
		if NavigationServer3D.map_get_iteration_id(map) > 0 and NavigationServer3D.map_get_closest_point(map, probe).distance_to(probe) < 1.0:
			break
	var pos := {}
	for a: Dictionary in ctx.anchors:
		pos[a["name"]] = (a["xf"] as Transform3D).origin
	var ok := true
	var checks := [["Anchor_PlayerSpawn", "Anchor_NavConsole", 12.0], ["Anchor_PlayerSpawn", "Anchor_ScannerConsole", 12.0],
		["Anchor_PlayerSpawn", "Anchor_AirlockPanel", 45.0], ["Anchor_PlayerSpawn", "Anchor_Breaker", 40.0],
		["Anchor_Breaker", "Anchor_WeaponPickup", 10.5], ["Anchor_PlayerSpawn", "Anchor_WeaponPickup", 40.0]]
	for c: Array in checks:
		var a: Vector3 = NavigationServer3D.map_get_closest_point(map, pos[c[0]])
		var b: Vector3 = NavigationServer3D.map_get_closest_point(map, pos[c[1]])
		var path := NavigationServer3D.map_get_path(map, a, b, true)
		var reach := path.size() > 0 and path[path.size() - 1].distance_to(b) < 0.3
		var L := _path_len(path)
		var good: bool = reach and L <= c[2]
		ok = ok and good
		print("  nav %-4s %s -> %s  %.1f m (max %.1f)" % ["PASS" if good else "FAIL", c[0], c[1], L, c[2]])
	var far_a := NavigationServer3D.map_get_closest_point(map, Vector3(0, 0, -17.0))
	var far_b := NavigationServer3D.map_get_closest_point(map, Vector3(0, 0, 19.2))
	var fl := _path_len(NavigationServer3D.map_get_path(map, far_a, far_b, true))
	print("  nav %-4s bridge window -> airlock hatch %.1f m (max 45)" % ["PASS" if fl > 30.0 and fl <= 45.0 else "FAIL", fl])
	ok = ok and fl > 30.0 and fl <= 45.0
	var spawn := NavigationServer3D.map_get_closest_point(map, pos["Anchor_PlayerSpawn"])
	for n: String in pos:
		var p: Vector3 = pos[n]
		var limit := 0.0
		if n.begins_with("EnemySpawn"):
			limit = 0.75
		elif n.begins_with("Anchor_Food"):
			limit = 1.3
		elif n.begins_with("Anchor_") and n != "Anchor_WeaponPickup":
			limit = 0.6
		else:
			continue
		var cp := NavigationServer3D.map_get_closest_point(map, p)
		var hd := Vector2(cp.x - p.x, cp.z - p.z).length()
		var path := NavigationServer3D.map_get_path(map, spawn, cp, true)
		var reach := path.size() > 0 and path[path.size() - 1].distance_to(cp) < 0.3
		if hd > limit or not reach:
			ok = false
			print("  nav FAIL %s off-mesh %.2f m reach %s" % [n, hd, reach])
	print("  nav anchors checked: %d -> %s" % [pos.size(), "PASS" if ok else "FAIL"])
	NavigationServer3D.free_rid(reg)
	NavigationServer3D.free_rid(map)
	return ok


# ---------------------------------------------------------------------------- report
static func light_mask(zone: String) -> int:
	var m := DYNAMIC_LAYERS
	if ZONE_BIT.has(zone):
		m |= 1 << int(ZONE_BIT[zone])
	for n: String in ZONE_NEIGHBORS.get(zone, []):
		m |= 1 << int(ZONE_BIT[n])
	return m


static func zone_layers(zone: String) -> int:
	return (1 << int(ZONE_BIT[zone])) if ZONE_BIT.has(zone) else 1


static func _light_report(ctx: Object, meshes: Dictionary) -> void:
	for zone: String in meshes:
		if zone == "hull":
			continue
		var aabb: AABB = (meshes[zone] as ArrayMesh).get_aabb()
		var zl := zone_layers(zone)
		var counts := {"main": 0, "emergency": 0, "spot": 0}
		for d: Dictionary in ctx.lights:
			var p: Vector3 = d["pos"]
			var r: float = d.get("range", 5.0)
			if (light_mask(d["zone"]) & zl) == 0:
				continue
			if _sphere_aabb(p, r, aabb):
				if d.has("spot"):
					counts["spot"] += 1
				else:
					counts[d["role"]] += 1
		for b: Dictionary in ctx.beacons:
			if (light_mask(b["zone"]) & zl) != 0 and _sphere_aabb(b["pos"], 7.0, aabb):
				counts["spot"] += 2
		var warn: bool = counts["main"] > 8 or counts["emergency"] > 8 or counts["spot"] > 8
		print("  lights %-11s main %d emergency %d spot %d %s" % [zone, counts["main"], counts["emergency"], counts["spot"], "WARN" if warn else ""])


static func _sphere_aabb(c: Vector3, r: float, a: AABB) -> bool:
	var q := Vector3(clampf(c.x, a.position.x, a.end.x), clampf(c.y, a.position.y, a.end.y), clampf(c.z, a.position.z, a.end.z))
	return q.distance_to(c) <= r


# ---------------------------------------------------------------------------- scene
static func _add(root: Node, parent: Node, n: Node) -> Node:
	parent.add_child(n)
	n.owner = root
	return n


static func _group(root: Node, parent: Node, nm: String) -> Node3D:
	var n := Node3D.new()
	n.name = nm
	_add(root, parent, n)
	return n


static func make_environment() -> Environment:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky.sky_material = load(SKY_MAT)
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	sky.process_mode = Sky.PROCESS_MODE_QUALITY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.32, 0.35, 0.42)
	env.ambient_light_energy = 0.38
	env.set_meta(&"ambient_base_energy", env.ambient_light_energy)
	env.set_meta(&"ambient_base_color", env.ambient_light_color)
	env.reflected_light_source = Environment.REFLECTION_SOURCE_BG
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.05
	env.glow_enabled = true
	env.glow_intensity = 0.6
	env.glow_strength = 1.0
	env.glow_bloom = 0.03
	env.glow_hdr_threshold = 1.15
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	for i in 7:
		env.set_glow_level(i, 1.0 if i >= 1 and i <= 4 else 0.0)
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_light_color = Color(0.07, 0.08, 0.1)
	env.fog_density = 0.006
	env.fog_sky_affect = 0.0
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.06
	env.adjustment_saturation = 1.08
	env.resource_name = "ship_environment"
	ResourceSaver.save(env, OUT_ENV)
	return ResourceLoader.load(OUT_ENV, "", ResourceLoader.CACHE_MODE_REPLACE)


static func assemble(ctx: Object, meshes: Dictionary, navmesh: NavigationMesh) -> Node3D:
	var root := Node3D.new()
	root.name = "ShipInterior"
	root.set_script(load(SHIP_SCRIPT))
	root.add_to_group(&"ship_interior", true)
	# --- environment
	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment"
	we.environment = make_environment()
	we.add_to_group(&"quality_environment", true)
	_add(root, root, we)
	# --- geometry
	var geo := _group(root, root, "Geometry")
	for zone: String in meshes:
		var mi := MeshInstance3D.new()
		mi.name = zone.to_pascal_case()
		mi.mesh = meshes[zone]
		mi.set_meta(&"zone", zone)
		if zone == "hull":
			mi.layers = SPACE_LAYER
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		else:
			mi.layers = zone_layers(zone)
		_add(root, geo, mi)
	# --- collision (layer 1 world)
	var body := StaticBody3D.new()
	body.name = "Collision"
	body.collision_layer = 1
	body.collision_mask = 0
	_add(root, root, body)
	var boxes: Array = ctx.colliders.duplicate()
	boxes.append(AABB(Vector3(-8.2, -0.3, -18.6), Vector3(16.4, 0.3, 38.6)))   # one floor slab
	var bi := 0
	for a: AABB in boxes:
		var cs := CollisionShape3D.new()
		cs.name = "Box%03d" % bi
		var bs := BoxShape3D.new()
		bs.size = Vector3(maxf(a.size.x, 0.02), maxf(a.size.y, 0.02), maxf(a.size.z, 0.02))
		cs.shape = bs
		cs.position = a.get_center()
		_add(root, body, cs)
		bi += 1
	# --- navigation
	var nr := NavigationRegion3D.new()
	nr.name = "NavRegion"
	nr.navigation_mesh = navmesh
	nr.add_to_group(&"ship_navmesh", true)
	_add(root, root, nr)
	# --- occluders
	var occ := _group(root, root, "Occluders")
	var oi := 0
	for a: AABB in ctx.occluders:
		if a.size.x < 0.05 and a.size.z < 0.05:
			continue
		var oc := OccluderInstance3D.new()
		oc.name = "Occ%03d" % oi
		var bo := BoxOccluder3D.new()
		bo.size = Vector3(maxf(a.size.x - 0.04, 0.05), maxf(a.size.y - 0.04, 0.05), maxf(a.size.z - 0.04, 0.05))
		oc.occluder = bo
		oc.position = a.get_center()
		_add(root, occ, oc)
		oi += 1
	# --- lights
	var lroot := _group(root, root, "Lights")
	var counters := {}
	for d: Dictionary in ctx.lights:
		var role: String = d["role"]
		var zone: String = d["zone"]
		var key := role + zone
		counters[key] = counters.get(key, 0) + 1
		var l: Light3D
		var rng: float = d.get("range", 5.0)
		if d.has("spot"):
			var s := SpotLight3D.new()
			s.spot_range = rng
			s.spot_angle = d.get("angle", 30.0)
			s.spot_angle_attenuation = 0.8
			s.position = d["pos"]
			var dir: Vector3 = d["spot"]
			s.basis = Basis.looking_at(dir, Vector3.FORWARD if absf(dir.y) > 0.9 else Vector3.UP)
			l = s
		else:
			var o := OmniLight3D.new()
			o.omni_range = rng
			o.omni_attenuation = 0.9
			o.position = d["pos"]
			l = o
		l.name = "%s_%s_%02d" % [role.capitalize(), zone.to_pascal_case(), counters[key]]
		var energy: float = d.get("energy", 1.0)
		l.light_energy = energy
		l.light_color = d.get("color", EMERGENCY_COLOR if role == "emergency" else MAIN_COLOR)
		l.light_specular = 0.7
		l.light_cull_mask = light_mask(zone)
		l.shadow_enabled = false
		l.distance_fade_enabled = true
		l.distance_fade_begin = 22.0
		l.distance_fade_length = 6.0
		l.set_meta(&"zone", zone)
		l.set_meta(&"base_energy", energy)
		if role == "emergency":
			l.add_to_group(&"ship_light_emergency", true)
			l.visible = false
		else:
			l.add_to_group(&"ship_light_main", true)
		_add(root, lroot, l)
	var bcount := 0
	for b: Dictionary in ctx.beacons:
		bcount += 1
		var pivot := Node3D.new()
		pivot.name = "Beacon_%s_%02d" % [String(b["zone"]).to_pascal_case(), bcount]
		pivot.position = b["pos"]
		pivot.set_meta(&"zone", b["zone"])
		pivot.add_to_group(&"ship_beacon", true)
		pivot.visible = false
		_add(root, lroot, pivot)
		for k in 2:
			var s := SpotLight3D.new()
			s.name = "Spot%d" % k
			s.rotation_degrees = Vector3(-14.0, 180.0 * k, 0.0)
			s.spot_range = 7.0
			s.spot_angle = 22.0
			s.spot_angle_attenuation = 0.6
			s.light_energy = 5.0
			s.light_color = Color(1.0, 0.12, 0.04)
			s.light_cull_mask = light_mask(b["zone"])
			s.shadow_enabled = false
			s.distance_fade_enabled = true
			s.distance_fade_begin = 20.0
			s.distance_fade_length = 5.0
			_add(root, pivot, s)
	# --- devices
	var droot := _group(root, root, "Devices")
	for d: Dictionary in ctx.devices:
		var path: String = d["scene"]
		if not ResourceLoader.exists(path):
			print("  device missing (skipped): " + path)
			continue
		var inst: Node3D = (load(path) as PackedScene).instantiate()
		inst.name = d["name"]
		inst.transform = d["xf"]
		_add(root, droot, inst)
	# --- anchors
	var aroot := _group(root, root, "Anchors")
	for a: Dictionary in ctx.anchors:
		var m := Marker3D.new()
		m.name = a["name"]
		m.transform = a["xf"]
		m.gizmo_extents = 0.2
		m.add_to_group(StringName(a["group"]), true)
		_add(root, aroot, m)
	# --- room zones (Area3D, layer 7 trigger, mask 2 player) + reflection probes
	var zroot := _group(root, root, "RoomZones")
	var proot := _group(root, root, "Probes")
	var zi := 0
	for rz: Dictionary in ctx.room_zones:
		zi += 1
		var aabb: AABB = rz["aabb"]
		var area := Area3D.new()
		area.name = "Zone_%s_%d" % [rz["room_id"], zi]
		area.collision_layer = 1 << 6
		area.collision_mask = 1 << 1
		area.monitorable = false
		area.set_meta(&"room_id", StringName(rz["room_id"]))
		area.set_meta(&"room_name", String(rz["room_name"]))
		area.add_to_group(&"room_zone", true)
		area.position = aabb.get_center()
		_add(root, zroot, area)
		var cs := CollisionShape3D.new()
		cs.name = "Shape"
		var bs := BoxShape3D.new()
		bs.size = aabb.size + Vector3(0.0, 0.6, 0.0)
		cs.shape = bs
		_add(root, area, cs)
		var pr := ReflectionProbe.new()
		pr.name = "Probe_%s_%d" % [rz["room_id"], zi]
		pr.position = aabb.get_center()
		pr.size = aabb.size + Vector3(0.3, 0.3, 0.3)
		pr.box_projection = true
		pr.interior = true
		pr.update_mode = ReflectionProbe.UPDATE_ONCE
		pr.blend_distance = 0.6
		pr.cull_mask = INTERIOR_LIGHT_MASK
		pr.mesh_lod_threshold = 4.0
		pr.add_to_group(&"quality_hide_on_low", true)
		_add(root, proot, pr)
	# --- space view (layer 20)
	var sv := Node3D.new()
	sv.name = "SpaceView"
	sv.set_script(load(SPACE_SCRIPT))
	_add(root, root, sv)
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.light_cull_mask = SPACE_LAYER
	sun.light_energy = 1.7
	sun.light_color = Color(1.0, 0.96, 0.9)
	sun.shadow_enabled = false
	sun.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_AND_SKY
	sun.basis = Basis.looking_at(-Vector3(0.55, 0.32, 0.75).normalized(), Vector3.UP)
	_add(root, sv, sun)
	# --- lighting controller (last, so every node above exists when it binds)
	var ln := Node.new()
	ln.name = "Lighting"
	ln.set_script(load(LIGHTING_SCRIPT))
	_add(root, root, ln)
	return root
