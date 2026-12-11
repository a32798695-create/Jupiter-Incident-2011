extends RefCounted
## ============================================================================
##  Structural shell helpers: room boxes (floor, ceiling, 4 walls), bulkheads,
##  exterior hull patches, and the matching colliders / nav data / occluders.
##  Walls are axis aligned; a wall's interior face sits on the room rect and its
##  thickness T extends away from the room.
## ============================================================================

const MB := preload("res://tools/asset_builder/lib/mesh_builder.gd")
const KIT := preload("res://tools/asset_builder/ship/kit.gd")

const T := 0.24
const DOOR_H := 2.35


static func pal(n: String) -> Color:
	return KIT.pal(n)


## side: "n" (z = z0, faces +Z), "s" (z = z1, faces -Z), "w" (x = x0, faces +X), "e" (x = x1, faces -X)
static func side_frame(side: String, x0: float, x1: float, z0: float, z1: float) -> Array:
	match side:
		"n":
			return KIT.wall_frame(Vector3(x0, 0, z0), Vector3(x1, 0, z0), Vector3(0, 0, 1))
		"s":
			return KIT.wall_frame(Vector3(x0, 0, z1), Vector3(x1, 0, z1), Vector3(0, 0, -1))
		"w":
			return KIT.wall_frame(Vector3(x0, 0, z0), Vector3(x0, 0, z1), Vector3(1, 0, 0))
		_:
			return KIT.wall_frame(Vector3(x1, 0, z0), Vector3(x1, 0, z1), Vector3(-1, 0, 0))


## Wall-local u of a world coordinate measured along the wall axis.
static func u_at(xf: Transform3D, along: float) -> float:
	var axis_z := absf(xf.basis.x.z) > 0.5
	var p := Vector3(xf.origin.x, 0.0, along) if axis_z else Vector3(along, 0.0, xf.origin.z)
	return (p - xf.origin).dot(xf.basis.x)


## Transform for an object standing against a wall of the room rect: +Z points
## into the room, origin on the wall face (+ `off` into the room) at `along`.
static func against(side: String, x0: float, x1: float, z0: float, z1: float, along: float, off: float, y: float = 0.0) -> Transform3D:
	match side:
		"n":
			return Transform3D(Basis.IDENTITY, Vector3(along, y, z0 + off))
		"s":
			return Transform3D(Basis(Vector3.UP, PI), Vector3(along, y, z1 - off))
		"w":
			return Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(x0 + off, y, along))
		_:
			return Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(x1 - off, y, along))


## Solid slabs for a wall (with door gaps + lintels).
static func wall_solids(ctx: Object, xf: Transform3D, L: float, h: float, openings: Array, occlude: bool) -> void:
	var cuts := []
	for o: Rect2 in openings:
		cuts.append(Vector2(o.position.x, o.end.x))
	for sp: Vector2 in KIT.spans(0.0, L, cuts):
		if sp.y - sp.x < 0.01:
			continue
		ctx.wall_solid(xf * Vector3(sp.x, 0.0, 0.0), xf * Vector3(sp.y, h, -T), occlude)
	for o: Rect2 in openings:
		ctx.box_collider(xf * Vector3(o.position.x, o.end.y, 0.0), xf * Vector3(o.end.x, h, -T))


## Builds one room box. `sides` maps "n"/"s"/"w"/"e" to a Dictionary:
##   doors: [Vector2] world ranges along the wall, frames: bool (build door frames),
##   signs: [[front, back]], feats: [Dictionary with "at" = world coordinate],
##   exterior: bool, solid: bool (default true), occlude: bool (default !exterior),
##   skip: bool (no geometry, e.g. a custom wall).
## opts: floor (slot), floor_tint, ceiling_tint, lights [Vector2 xz], style, panel
static func room(mb: MB, ctx: Object, zone: String, x0: float, x1: float, z0: float, z1: float, h: float,
		sides: Dictionary, opts: Dictionary) -> void:
	var style: Dictionary = opts.get("style", {})
	# floor
	var fslot: StringName = opts.get("floor", &"floor")
	KIT.floor_plates(mb, x0, x1, z0, z1, fslot, opts.get("floor_tint", pal("floor")), opts.get("plate", 1.2))
	# ceiling + light fixtures
	KIT.ceiling(mb, x0, x1, z0, z1, h, opts.get("lights", []), opts.get("ceiling_tint", pal("grey_l")), opts.get("panel", 1.2))
	# cornice where walls meet the ceiling
	mb.mat(&"painted", opts.get("cornice", pal("grey_d")))
	mb.box_from_to(Vector3(x0, h - 0.1, z0), Vector3(x1, h, z0 + 0.06), 0.012)
	mb.box_from_to(Vector3(x0, h - 0.1, z1 - 0.06), Vector3(x1, h, z1), 0.012)
	mb.box_from_to(Vector3(x0, h - 0.1, z0 + 0.06), Vector3(x0 + 0.06, h, z1 - 0.06), 0.012)
	mb.box_from_to(Vector3(x1 - 0.06, h - 0.1, z0 + 0.06), Vector3(x1, h, z1 - 0.06), 0.012)
	for side in ["n", "s", "w", "e"]:
		var spec: Dictionary = sides.get(side, {})
		var fr: Array = side_frame(side, x0, x1, z0, z1)
		var xf: Transform3D = fr[0]
		var L: float = fr[1]
		var openings := []
		for d: Vector2 in spec.get("doors", []):
			var ua := u_at(xf, d.x)
			var ub := u_at(xf, d.y)
			openings.append(Rect2(minf(ua, ub), 0.0, absf(ub - ua), spec.get("door_h", DOOR_H)))
		var feats := []
		for f: Dictionary in spec.get("feats", []):
			var ff := f.duplicate()
			ff["u"] = u_at(xf, f["at"])
			feats.append(ff)
		var st := style.duplicate()
		st["top"] = h - 0.1
		for k in spec.get("style", {}):
			st[k] = spec["style"][k]
		if not spec.get("skip", false):
			KIT.wall(mb, xf, L, h, st, openings, feats, T, spec.get("exterior", false))
			if spec.get("frames", false):
				var signs: Array = spec.get("signs", [])
				for i in openings.size():
					var o: Rect2 = openings[i]
					var sg: Array = signs[i] if i < signs.size() else ["", ""]
					KIT.door_frame(mb, xf, o.position.x, o.end.x, o.size.y, T, sg[0], sg[1])
		if spec.get("solid", true):
			wall_solids(ctx, xf, L, h, openings, spec.get("occlude", not spec.get("exterior", false)))
	# ceiling slab + nav floor
	ctx.box_collider(Vector3(x0 - T, h, z0 - T), Vector3(x1 + T, h + 0.25, z1 + T))
	ctx.nav_floor(x0, x1, z0, z1)


## Bulkhead wall between two spaces along X at z (front face at z_front facing
## `front_dir`, back face at z_front + front_dir... ) with a door opening.
## front: {x0, x1, h, zone_mb, style}, back: same; door: Vector2 x range.
static func bulkhead(ctx: Object, z_face_a: float, a: Dictionary, b: Dictionary, door: Vector2,
		sign_a: String, sign_b: String) -> void:
	# side A faces -Z at z_face_a (space A lies at z < z_face_a), side B faces +Z at z_face_a + T.
	var mba: MB = a["mb"]
	var mbb: MB = b["mb"]
	var fa: Array = KIT.wall_frame(Vector3(a["x0"], 0, z_face_a), Vector3(a["x1"], 0, z_face_a), Vector3(0, 0, -1))
	var fb: Array = KIT.wall_frame(Vector3(b["x0"], 0, z_face_a + T), Vector3(b["x1"], 0, z_face_a + T), Vector3(0, 0, 1))
	for pair in [[fa, a, mba], [fb, b, mbb]]:
		var xf: Transform3D = pair[0][0]
		var L: float = pair[0][1]
		var spec: Dictionary = pair[1]
		var ua := u_at(xf, door.x)
		var ub := u_at(xf, door.y)
		var op := Rect2(minf(ua, ub), 0.0, absf(ub - ua), DOOR_H)
		var st: Dictionary = spec.get("style", {}).duplicate()
		st["top"] = spec["h"]
		var feats := []
		for f: Dictionary in spec.get("feats", []):
			var ff := f.duplicate()
			ff["u"] = u_at(xf, f["at"])
			feats.append(ff)
		KIT.wall(pair[2], xf, L, spec["h"], st, [op], feats, T, false)
		wall_solids(ctx, xf, L, spec["h"], [op], true)
	# one heavy frame, built into side B's mesh (front = B side)
	var xfb: Transform3D = fb[0]
	var u0 := u_at(xfb, door.x)
	var u1 := u_at(xfb, door.y)
	KIT.door_frame(mbb, xfb, minf(u0, u1), maxf(u0, u1), DOOR_H, T, sign_b, sign_a)
	ctx.nav_floor(door.x, door.y, z_face_a - 0.05, z_face_a + T + 0.05)


## Exterior hull plane (outside faces visible through portholes).
static func hull(mb: MB, origin: Vector3, u_vec: Vector3, v_vec: Vector3, normal: Vector3) -> void:
	mb.mat(&"painted", pal("hull"))
	var nu := maxi(1, int(u_vec.length() / 1.5))
	var nv := maxi(1, int(v_vec.length() / 1.5))
	mb.plane(origin, u_vec, v_vec, nu, nv, normal)


## Hull panel lines + rivets on an exterior plane (cheap detail).
static func hull_ribs(mb: MB, origin: Vector3, u_vec: Vector3, v_vec: Vector3, normal: Vector3, every: float = 1.6) -> void:
	mb.mat(&"metal", pal("grey"))
	var n := int(u_vec.length() / every)
	var ud := u_vec.normalized()
	for k in range(1, n + 1):
		var p := origin + ud * (k * every)
		var c := p + v_vec * 0.5 + normal * 0.02
		mb.push(Transform3D(Basis(ud, v_vec.normalized(), normal.normalized()).orthonormalized(), c))
		mb.box(Vector3.ZERO, Vector3(0.1, v_vec.length(), 0.04), 0.012)
		mb.pop()
