extends RefCounted
## ============================================================================
##  Ship layout + room dressing. Coordinates: X right, Y up, -Z = bow (towards
##  Jupiter), floor at y = 0. Interior rects (x0, x1, z0, z1, h):
##    bridge      [-5, 5]        [-18, -8.12]   3.4
##    neck        [-1.4, 1.4]    [-7.88, -2.12] 2.75  (corridor, portholes)
##    spine       [-1.4, 1.4]    [-1.88, 13.88] 2.75  (corridor)
##    quarters    [-7.4, -1.64]  [-1.88, 5.48]  2.9
##    electrical  [-7.4, -1.64]  [5.72, 13.88]  2.9
##    food        [1.64, 7.4]    [-1.88, 4.28]  2.9
##    armory      [1.64, 7.4]    [4.52, 13.88]  2.9
##    airlock     [-2.6, 2.6]    [14.12, 19.6]  2.75
## ============================================================================

const MB := preload("res://tools/asset_builder/lib/mesh_builder.gd")
const KIT := preload("res://tools/asset_builder/ship/kit.gd")
const SH := preload("res://tools/asset_builder/ship/shell.gd")
const F := preload("res://tools/asset_builder/ship/furniture.gd")
const MAT := preload("res://tools/asset_builder/lib/materials.gd")

const BRIDGE := [-5.0, 5.0, -18.0, -8.12, 3.4]
const NECK := [-1.4, 1.4, -7.88, -2.12, 2.75]
const SPINE := [-1.4, 1.4, -1.88, 13.88, 2.75]
const QUARTERS := [-7.4, -1.64, -1.88, 5.48, 2.9]
const ELECTRICAL := [-7.4, -1.64, 5.72, 13.88, 2.9]
const FOOD := [1.64, 7.4, -1.88, 4.28, 2.9]
const ARMORY := [1.64, 7.4, 4.52, 13.88, 2.9]
const AIRLOCK := [-2.6, 2.6, 14.12, 19.6, 2.75]
const SPINE_SPLIT := 6.0

const DOOR_QUARTERS := Vector2(0.6, 2.2)
const DOOR_FOOD := Vector2(0.4, 2.0)
const DOOR_ELECTRICAL := Vector2(8.2, 9.8)
const DOOR_ARMORY := Vector2(8.2, 9.8)
const DOOR_MAIN := Vector2(-1.1, 1.1)

const CORRIDOR_STYLE := {"lower": Color(0.36, 0.55, 0.49), "upper": Color(0.83, 0.8, 0.7), "panel_w": 1.0}

## Device scenes placed by the builder (built by props/build_devices.gd).
const DEV_NAV := "res://scenes/props/consoles/console_nav.tscn"
const DEV_SCANNER := "res://scenes/props/consoles/console_scanner.tscn"
const DEV_AIRLOCK := "res://scenes/props/consoles/panel_airlock.tscn"
const DEV_BREAKER := "res://scenes/props/breaker/breaker_panel.tscn"


static func pal(n: String) -> Color:
	return KIT.pal(n)


static func build(ctx: Object) -> void:
	bridge(ctx)
	neck(ctx)
	spine(ctx)
	quarters(ctx)
	electrical(ctx)
	food(ctx)
	armory(ctx)
	airlock(ctx)
	bulkheads(ctx)
	exterior(ctx)


# ---------------------------------------------------------------------------- helpers
static func lights_for(ctx: Object, zone: String, r: Array, pts: Array, energy: float, rng: float, color: Color) -> Array:
	var out := []
	for p: Vector2 in pts:
		out.append(p)
		ctx.add_light(zone, "main", Vector3(p.x, r[4] - 0.35, p.y), {"range": rng * 1.3, "energy": energy * 1.2, "color": color})
	return out


static func emergency(ctx: Object, zone: String, pos: Vector3, rng: float) -> void:
	ctx.add_light(zone, "emergency", pos, {"range": rng, "energy": 1.0})


## Red emergency lamp fixture on a wall (emissive) + its light.
static func emergency_lamp(mb: MB, ctx: Object, zone: String, pos: Vector3, normal: Vector3, rng: float) -> void:
	var right := Vector3.UP.cross(normal).normalized()
	mb.push(Transform3D(Basis(right, Vector3.UP, normal), pos))
	mb.mat(&"metal", pal("grey_d"))
	mb.box(Vector3(0, 0, 0.03), Vector3(0.3, 0.12, 0.06), 0.01)
	mb.mat(&"light_emergency", Color(1, 1, 1))
	mb.box(Vector3(0, 0, 0.065), Vector3(0.24, 0.07, 0.02), 0.008)
	mb.mat(&"metal", pal("grey"))
	for k in 4:
		mb.box(Vector3(-0.09 + k * 0.06, 0, 0.077), Vector3(0.008, 0.08, 0.008))
	mb.pop()
	emergency(ctx, zone, pos + normal * 0.35, rng)


static func shelf_ledge(mb: MB, xf: Transform3D, w: float, ctx: Object = null) -> void:
	if ctx:
		F.reg(ctx, xf, Vector3(-w * 0.5, -0.0125, 0.0), Vector3(w * 0.5, 0.0125, 0.225))
	mb.push(xf)
	mb.mat(&"metal", pal("grey_l"))
	mb.box(Vector3(0, 0, 0.11), Vector3(w, 0.025, 0.22), 0.006)
	mb.mat(&"painted", pal("grey_d"))
	for sx in [-w * 0.4, w * 0.4]:
		mb.beam(Vector3(sx, -0.012, 0.01), Vector3(sx, -0.16, 0.01), 0.025, 0.02, 0.0, Vector3(0, 0, 1))
		mb.beam(Vector3(sx, -0.012, 0.2), Vector3(sx, -0.16, 0.01), 0.02, 0.015, 0.0, Vector3(1, 0, 0))
	mb.mat(&"rubber", pal("orange"))
	mb.box(Vector3(0, 0.025, 0.215), Vector3(w, 0.03, 0.008), 0.002)
	mb.pop()


# ---------------------------------------------------------------------------- bridge
static func bridge(ctx: Object) -> void:
	var r := BRIDGE
	var mb: MB = ctx.mb("bridge")
	var x0: float = r[0]
	var x1: float = r[1]
	var z0: float = r[2]
	var z1: float = r[3]
	var h: float = r[4]
	var lights := lights_for(ctx, "bridge", r, [Vector2(-2.8, -10.5), Vector2(2.8, -10.5), Vector2(-2.8, -14.6), Vector2(2.8, -14.6)],
			1.25, 6.2, Color(1.0, 0.95, 0.88))
	lights.append(Vector2(0.0, -12.6))
	SH.room(mb, ctx, "bridge", x0, x1, z0, z1, h, {
		"n": {"skip": true, "occlude": false},
		"s": {"skip": true, "solid": false},
		"w": {"exterior": true, "feats": [
			{"type": "porthole", "at": -14.6, "w": 1.0},
			{"type": "vent", "at": -9.3, "y": 2.15, "w": 0.7},
			{"type": "sign", "at": -12.9, "name": "st_galileo", "h": 0.22, "y": 2.2, "w": 1.6}]},
		"e": {"exterior": true, "feats": [
			{"type": "porthole", "at": -15.4, "w": 1.0},
			{"type": "vent", "at": -9.3, "y": 2.15, "w": 0.7},
			{"type": "sign", "at": -11.0, "name": "warn_tri_excl", "h": 0.2, "y": 1.9, "w": 0.5}]},
	}, {"floor": &"floor", "lights": lights, "style": {"lower": pal("grey"), "upper": pal("cream"), "padded": true},
		"ceiling_tint": pal("grey_l")})
	emergency_lamp(mb, ctx, "bridge", Vector3(x0 + 0.01, 2.6, -12.0), Vector3(1, 0, 0), 7.0)
	emergency_lamp(mb, ctx, "bridge", Vector3(x1 - 0.01, 2.6, -12.0), Vector3(-1, 0, 0), 7.0)
	_bridge_window(mb, ctx)
	# rubber runner from the door to the nav console
	mb.mat(&"floor_rubber", pal("rubber"))
	mb.box_from_to(Vector3(-0.7, 0.0, -15.2), Vector3(0.7, 0.008, z1 - 0.02), 0.003)
	# pilot desks + seats, nav console (device) between them
	for sx in [-1.0, 1.0]:
		F.desk_console(mb, ctx, F.yaw(Vector3(sx * 2.15, 0, -16.85), 0.0), 1.35, 0.8, 0.72,
				[["nav" if sx < 0 else "data1", Color(0.4, 1.0, 0.65)], ["schematic" if sx < 0 else "data2", Color(0.45, 0.85, 1.0)]], 11 + int(sx))
		F.pilot_seat(mb, ctx, F.yaw(Vector3(sx * 2.15, 0, -15.75), 0.0), pal("navy"))
		ctx.spark(Vector3(sx * 2.15, 1.05, -17.15), Vector3(0, 0.85, 0.53))
	ctx.device("ConsoleNav", DEV_NAV, Vector3(0, 0, -16.55), 0.0)
	ctx.furniture(Vector3(-0.55, 0, -16.95), Vector3(0.55, 1.3, -16.15))
	ctx.anchor("Anchor_NavConsole", "anchor", Vector3(0, 0, -15.45), 0.0)
	ctx.anchor("Anchor_PlayerSpawn", "anchor", Vector3(0, 0, -11.6), 0.0)
	# comms station on the west wall
	F.desk_console(mb, ctx, F.yaw(Vector3(x0 + 0.42, 0, -11.2), 90.0), 1.8, 0.8, 0.74,
			[["comms", Color(0.45, 1.0, 0.7)], ["words_a", Color(1.0, 0.75, 0.3)]], 21)
	F.chair(mb, ctx, F.yaw(Vector3(x0 + 1.45, 0, -11.2), 90.0), pal("navy"))
	ctx.spark(Vector3(x0 + 0.62, 1.1, -11.6), Vector3(0.85, 0.53, 0))
	# scanner console (device) on the east wall
	ctx.device("ConsoleScanner", DEV_SCANNER, Vector3(x1 - 0.45, 0, -12.6), -90.0)
	ctx.furniture(Vector3(x1 - 0.85, 0, -13.25), Vector3(x1, 1.4, -11.95))
	ctx.anchor("Anchor_ScannerConsole", "anchor", Vector3(x1 - 1.5, 0, -12.6), -90.0)
	# sensor rack + lockers along the rear wall
	F.lockers(mb, ctx, SH.against("s", x0, x1, z0, z1, 3.45, 0.51), 4, 0.6, 2.0, 0.5, pal("grey_l"), ["", "lbl_comms", "", "lbl_first_aid"])
	F.lockers(mb, ctx, SH.against("e", x0, x1, z0, z1, -9.75, 0.46), 2, 0.6, 1.9, 0.45, pal("bluegrey"), ["lbl_scanner", "lbl_engine"])
	# chart table with a food spot
	F.table(mb, ctx, F.yaw(Vector3(-2.7, 0, -9.7), 0.0), 1.1, 0.75, 0.78)
	F.chair(mb, ctx, F.yaw(Vector3(-2.7, 0, -10.45), 180.0), pal("navy"))
	ctx.food(Vector3(-2.95, 0.785, -9.65), 0.0)
	ctx.food(Vector3(-2.35, 0.785, -9.75), 0.0)
	# overhead cable trays + pipes along the side walls
	for sx in [-1.0, 1.0]:
		KIT.pipe_run(mb, Vector3(sx * (x1 - 0.22), h - 0.25, z0 + 0.3), Vector3(sx * (x1 - 0.22), h - 0.25, z1 - 0.3), 0.045,
				pal("blue") if sx < 0 else pal("green"), [0.2, 0.6], [0.1, 0.4, 0.7, 0.95], Vector3(sx * 0.2, 0, 0), "trim_pipe_o2" if sx < 0 else "trim_pipe_water")
		KIT.cable_bundle(mb, Vector3(sx * (x1 - 0.5), h - 0.12, z0 + 1.0), Vector3(sx * (x1 - 0.5), h - 0.12, -13.0), 5, 0.22, 0.05, 31 + int(sx))
		KIT.cable_bundle(mb, Vector3(sx * (x1 - 0.5), h - 0.12, -13.0), Vector3(sx * (x1 - 0.5), h - 0.12, z1 - 0.8), 5, 0.18, 0.05, 41 + int(sx))
	F.beacon_fixture(mb, ctx, "bridge", Vector3(0, h, -12.6))
	F.extinguisher(mb, SH.against("w", x0, x1, z0, z1, -8.9, 0.0, 1.0))
	KIT.sign(mb, Vector3(x0 + 0.03, 1.55, -8.9), Vector3(0, 0, 1), Vector3(1, 0, 0), "sign_extinguisher", 0.14)
	ctx.enemy_spawn(Vector3(x0 + 0.8, 1.8, -9.3))
	ctx.enemy_spawn(Vector3(x1 - 0.8, 1.8, -10.6))
	ctx.room("bridge", "Мостик", Vector3(x0, 0, z0), Vector3(x1, h, z1))


static func _bridge_window(mb: MB, ctx: Object) -> void:
	var r := BRIDGE
	var x0: float = r[0]
	var z0: float = r[2]
	var h: float = r[4]
	var T := SH.T
	var fr: Array = KIT.wall_frame(Vector3(x0, 0, z0), Vector3(r[1], 0, z0), Vector3(0, 0, 1))
	var xf: Transform3D = fr[0]
	var L: float = fr[1]
	var wu0 := 0.8
	var wu1 := L - 0.8
	var wy0 := 0.95
	var wy1 := 2.95
	var hole := Rect2(wu0, wy0, wu1 - wu0, wy1 - wy0)
	mb.push(xf)
	mb.mat(&"painted", pal("darker"))
	KIT.holed_rect(mb, 0.0, L, 0.0, h, 0.0, [hole], 1.0, 1.2)
	mb.mat(&"painted", pal("hull"))
	KIT.holed_rect(mb, -0.2, L + 0.2, -0.35, h + 0.35, -T, [hole], -1.0, 2.0)
	# upper wall: padded panels above the window, corner pillars
	mb.mat(&"padded", pal("cream"))
	var n := 6
	for k in n:
		var a := L * k / n + 0.006
		var b := L * (k + 1) / n - 0.006
		mb.box_from_to(Vector3(a, wy1 + 0.16, 0.0), Vector3(b, h - 0.12, 0.05), 0.02)
	mb.mat(&"painted", pal("grey"))
	mb.box_from_to(Vector3(0.0, 0.0, 0.0), Vector3(wu0 - 0.12, wy1 + 0.16, 0.06), 0.02)
	mb.box_from_to(Vector3(wu1 + 0.12, 0.0, 0.0), Vector3(L, wy1 + 0.16, 0.06), 0.02)
	# window reveal (tunnel through the hull)
	mb.mat(&"metal", pal("dark"))
	mb.box_from_to(Vector3(wu0, wy0 - 0.05, -T - 0.02), Vector3(wu1, wy0, 0.0))
	mb.box_from_to(Vector3(wu0, wy1, -T - 0.02), Vector3(wu1, wy1 + 0.05, 0.0))
	mb.box_from_to(Vector3(wu0 - 0.05, wy0 - 0.05, -T - 0.02), Vector3(wu0, wy1 + 0.05, 0.0))
	mb.box_from_to(Vector3(wu1, wy0 - 0.05, -T - 0.02), Vector3(wu1 + 0.05, wy1 + 0.05, 0.0))
	# heavy inner frame
	mb.mat(&"painted", pal("grey_d"))
	mb.box_from_to(Vector3(wu0 - 0.14, wy1, 0.0), Vector3(wu1 + 0.14, wy1 + 0.16, 0.12), 0.03)
	mb.box_from_to(Vector3(wu0 - 0.14, wy0 - 0.12, 0.0), Vector3(wu1 + 0.14, wy0, 0.1), 0.03)
	mb.box_from_to(Vector3(wu0 - 0.14, wy0, 0.0), Vector3(wu0, wy1, 0.12), 0.03)
	mb.box_from_to(Vector3(wu1, wy0, 0.0), Vector3(wu1 + 0.14, wy1, 0.12), 0.03)
	# mullions + glass panes
	var panes := 5
	for k in range(1, panes):
		var u := lerpf(wu0, wu1, float(k) / panes)
		mb.mat(&"painted", pal("grey_d"))
		mb.box_from_to(Vector3(u - 0.06, wy0, -T + 0.02), Vector3(u + 0.06, wy1, 0.1), 0.02)
		mb.mat(&"metal", pal("steel"))
		for y in [wy0 + 0.25, (wy0 + wy1) * 0.5, wy1 - 0.25]:
			KIT.bolt(mb, Vector3(u, y, 0.1), Vector3(0, 0, 1), 0.012, 0.008)
	mb.mat(&"glass", Color(1, 1, 1))
	mb.plane(Vector3(wu0, wy0, -0.13), Vector3(wu1 - wu0, 0, 0), Vector3(0, wy1 - wy0, 0), panes, 1, Vector3(0, 0, 1))
	# hazard trim on the sill
	mb.mat(&"signs", Color(1, 1, 1))
	mb.trim_quad(Vector3(wu0 - 0.14, wy0 - 0.06, 0.1005), Vector3(wu1 + 0.14, wy0 - 0.06, 0.1005), Vector3.UP, 0.05, MAT.sign_rect("trim_hazard"), 0.6)
	mb.pop()
	# dashboard under the window
	var dz0 := z0
	var dz1 := z0 + 0.62
	mb.mat(&"painted", pal("grey_l"))
	mb.box_from_to(Vector3(-4.6, 0.0, dz0), Vector3(4.6, 0.74, dz1), 0.02)
	mb.mat(&"painted", pal("darker"))
	mb.box_from_to(Vector3(-4.55, 0.0, dz1 - 0.06), Vector3(4.55, 0.09, dz1 + 0.002))
	var a := Vector3(0, 0.74, dz1)
	var b := Vector3(0, 0.9, dz0 + 0.08)
	var up := (b - a).normalized()
	var nrm := Vector3.RIGHT.cross(up).normalized()
	if nrm.y < 0.0:
		nrm = -nrm
	for k in 4:
		var cx := -3.45 + k * 2.3
		mb.mat(&"painted", pal("dark"))
		mb.push(Transform3D(Basis(Vector3.RIGHT, up, nrm), (a + b) * 0.5 + Vector3(cx, 0, 0)))
		mb.box(Vector3(0, 0, 0.005), Vector3(2.2, (b - a).length(), 0.012), 0.006)
		if k == 1 or k == 2:
			KIT.screen_unit(mb, Vector3(0, 0.0, 0.012), Vector3.RIGHT, Vector3.UP, 0.62, 0.34, "nav" if k == 1 else "scanner", Color(0.4, 1.0, 0.7), 0.025)
			mb.push(Transform3D(Basis.IDENTITY, Vector3(0, 0, 0.012)))
			for sx in [-0.75, 0.75]:
				mb.push(Transform3D(Basis.IDENTITY, Vector3(sx, 0, 0)))
				F.controls(mb, 0.55, 0.38, 50 + k * 7 + int(sx * 4))
				mb.pop()
			mb.pop()
		else:
			mb.push(Transform3D(Basis.IDENTITY, Vector3(0, 0, 0.012)))
			F.controls(mb, 2.0, 0.4, 70 + k)
			mb.pop()
		mb.pop()
	mb.mat(&"rubber", pal("rubber"))
	mb.box_from_to(Vector3(-4.62, 0.72, dz1 - 0.02), Vector3(4.62, 0.77, dz1 + 0.03), 0.015)
	ctx.furniture(Vector3(-4.6, 0, dz0), Vector3(4.6, 0.95, dz1 + 0.03))


# ---------------------------------------------------------------------------- corridors
static func _corridor_solids(ctx: Object, r: Array, z0: float, z1: float, doors_l: Array, doors_r: Array, occlude: bool) -> void:
	var h: float = r[4]
	for sx in [-1.0, 1.0]:
		var x: float = sx * r[1]
		var cuts := []
		for d: Vector2 in (doors_l if sx < 0 else doors_r):
			cuts.append(d)
		for sp: Vector2 in KIT.spans(z0, z1, cuts):
			ctx.wall_solid(Vector3(x, 0, sp.x), Vector3(x + sx * SH.T, h, sp.y), occlude)
		for d: Vector2 in cuts:
			ctx.box_collider(Vector3(x, SH.DOOR_H, d.x), Vector3(x + sx * SH.T, h, d.y))
			# walkable threshold through the wall (connects room and corridor navmesh)
			ctx.nav_floor(x - sx * 0.05, x + sx * (SH.T + 0.05), d.x, d.y)
	ctx.box_collider(Vector3(-r[1] - SH.T, h, z0), Vector3(r[1] + SH.T, h + 0.25, z1))
	ctx.nav_floor(-r[1], r[1], z0, z1)


static func neck(ctx: Object) -> void:
	var r := NECK
	var mb: MB = ctx.mb("neck")
	KIT.corridor(mb, ctx, "neck", r[2], r[3], r[1], r[4], {
		"exterior": true,
		"feats_left": [{"type": "porthole", "z": -5.0, "w": 1.0}, {"type": "sign", "z": -3.3, "name": "dir_bridge_u", "h": 0.16, "y": 1.75, "w": 0.9}],
		"feats_right": [{"type": "porthole", "z": -5.0, "w": 1.0}, {"type": "vent", "z": -3.3, "y": 1.95, "w": 0.7}],
		"lamp_every": 5.0})
	_corridor_solids(ctx, r, r[2], r[3], [], [], false)
	ctx.enemy_spawn(Vector3(0.75, 1.7, -3.3))
	ctx.room("corridor", "Коридор", Vector3(r[0], 0, r[2]), Vector3(r[1], r[4], r[3]))


static func spine(ctx: Object) -> void:
	var r := SPINE
	var a: MB = ctx.mb("spine_a")
	KIT.corridor(a, ctx, "spine_a", r[2], SPINE_SPLIT, r[1], r[4], {
		"doors_left": [DOOR_QUARTERS], "doors_right": [DOOR_FOOD],
		"door_signs_left": [["room_quarters", "sign_exit"]], "door_signs_right": [["room_food", "sign_exit"]],
		"feats_left": [{"type": "screen", "z": -0.75, "slot": "data1", "w": 0.9},
			{"type": "sign", "z": 3.6, "name": "dir_electrical_r", "h": 0.16, "y": 1.75, "w": 0.9},
			{"type": "sign", "z": 4.9, "name": "warn_people", "h": 0.2, "y": 1.6, "w": 0.7}],
		"feats_right": [{"type": "sign", "z": -0.9, "name": "dir_armory_r", "h": 0.16, "y": 1.75, "w": 0.9},
			{"type": "screen", "z": 3.3, "slot": "life", "w": 0.9, "tint": Color(0.5, 1.0, 0.8)},
			{"type": "vent", "z": 4.8, "y": 1.95, "w": 0.7}],
		"lamp_every": 4.0})
	var b: MB = ctx.mb("spine_b")
	KIT.corridor(b, ctx, "spine_b", SPINE_SPLIT, r[3], r[1], r[4], {
		"doors_left": [DOOR_ELECTRICAL], "doors_right": [DOOR_ARMORY],
		"door_signs_left": [["room_electrical", "sign_exit"]], "door_signs_right": [["room_armory", "sign_exit"]],
		"feats_left": [{"type": "screen", "z": 6.95, "slot": "power", "w": 0.9, "tint": Color(1.0, 0.8, 0.35)},
			{"type": "vent", "z": 12.3, "y": 1.95, "w": 0.7}],
		"feats_right": [{"type": "sign", "z": 6.9, "name": "dir_airlock_r", "h": 0.16, "y": 1.75, "w": 0.9},
			{"type": "screen", "z": 11.6, "slot": "data2", "w": 0.9}],
		"lamp_every": 4.0})
	_corridor_solids(ctx, r, r[2], r[3], [DOOR_QUARTERS, DOOR_ELECTRICAL], [DOOR_FOOD, DOOR_ARMORY], false)
	# small wall ledge with a food spot near the quarters door
	shelf_ledge(a, Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(r[1], 1.05, -0.2)), 0.5, ctx)
	ctx.food(Vector3(r[1] - 0.12, 1.065, -0.2), -90.0)
	ctx.spark(Vector3(-r[1] + 0.04, 1.62, -0.75), Vector3(1, 0, 0))
	ctx.spark(Vector3(-r[1] + 0.04, 1.62, 6.95), Vector3(1, 0, 0))
	ctx.enemy_spawn(Vector3(0.7, 1.7, 4.8))
	ctx.enemy_spawn(Vector3(-0.7, 1.7, 12.3))
	F.beacon_fixture(a, ctx, "spine_a", Vector3(0, r[4], 1.3))
	F.beacon_fixture(b, ctx, "spine_b", Vector3(0, r[4], 9.0))
	ctx.room("corridor", "Коридор", Vector3(r[0], 0, r[2]), Vector3(r[1], r[4], r[3]))


# ---------------------------------------------------------------------------- quarters
static func quarters(ctx: Object) -> void:
	var r := QUARTERS
	var mb: MB = ctx.mb("quarters")
	var x0: float = r[0]
	var x1: float = r[1]
	var z0: float = r[2]
	var z1: float = r[3]
	var h: float = r[4]
	var lights := lights_for(ctx, "quarters", r, [Vector2(-4.5, -0.2), Vector2(-4.5, 3.6)], 1.05, 5.4, Color(1.0, 0.9, 0.78))
	SH.room(mb, ctx, "quarters", x0, x1, z0, z1, h, {
		"n": {"exterior": true, "feats": [{"type": "porthole", "at": -3.1, "w": 1.0}, {"type": "vent", "at": -2.3, "y": 2.3, "w": 0.6, "vw": 0.42, "vh": 0.26}]},
		"w": {"exterior": true, "feats": [{"type": "porthole", "at": 4.3, "w": 1.0}]},
		"e": {"doors": [DOOR_QUARTERS], "feats": [{"type": "screen", "at": -0.9, "slot": "life", "w": 0.9, "tint": Color(0.5, 1.0, 0.75)},
			{"type": "sign", "at": 3.6, "name": "schedule", "h": 0.42, "y": 1.6, "w": 0.8}]},
		"s": {"feats": [{"type": "sign", "at": -3.4, "name": "poster_jupiter", "h": 0.62, "y": 1.55, "w": 0.8},
			{"type": "sign", "at": -2.4, "name": "calendar", "h": 0.42, "y": 1.6, "w": 0.6}]},
	}, {"floor": &"floor_rubber", "floor_tint": pal("rubber"), "lights": lights,
		"style": {"lower": pal("teal"), "upper": pal("beige"), "padded": true}, "ceiling_tint": pal("cream")})
	emergency_lamp(mb, ctx, "quarters", Vector3(-4.5, 2.55, z0 + 0.01), Vector3(0, 0, 1), 6.5)
	# bunks along the west wall
	F.bunk(mb, ctx, F.yaw(Vector3(x0 + 0.51, 0, -0.7), 90.0), 2.0, 0.9, 5, pal("red"), "lbl_bunk1", "lbl_bunk2")
	F.bunk(mb, ctx, F.yaw(Vector3(x0 + 0.51, 0, 1.75), 90.0), 2.0, 0.9, 6, pal("blue"), "lbl_bunk3", "lbl_bunk4")
	# sill ledge under the north porthole (Jupiter view) with a food spot
	shelf_ledge(mb, SH.against("n", x0, x1, z0, z1, -3.1, 0.0, 0.98), 0.7, ctx)
	ctx.food(Vector3(-3.1, 0.995, z0 + 0.12), 0.0)
	# lockers on the north wall
	F.lockers(mb, ctx, SH.against("n", x0, x1, z0, z1, -5.2, 0.51), 4, 0.55, 2.0, 0.5, pal("cream_d"), ["lbl_suit1", "", "", "lbl_suit2"])
	# table + chairs
	F.table(mb, ctx, F.yaw(Vector3(-4.3, 0, 3.4), 0.0), 1.3, 0.8, 0.76)
	F.chair(mb, ctx, F.yaw(Vector3(-4.6, 0, 2.62), 180.0), pal("orange"))
	F.chair(mb, ctx, F.yaw(Vector3(-4.0, 0, 4.18), 0.0), pal("orange"))
	ctx.food(Vector3(-3.85, 0.765, 3.15), 0.0)
	ctx.food(Vector3(-4.7, 0.765, 3.55), 180.0)
	# food dispenser on the south wall + its tray spot
	F.dispenser(mb, ctx, SH.against("s", x0, x1, z0, z1, -6.3, 0.0))
	ctx.food(Vector3(-6.3, 0.925, z1 - 0.54), 180.0)
	# wall shelf near the door
	shelf_ledge(mb, SH.against("s", x0, x1, z0, z1, -2.45, 0.0, 1.05), 0.7, ctx)
	ctx.food(Vector3(-2.45, 1.065, z1 - 0.12), 180.0)
	F.junction_box(mb, SH.against("e", x0, x1, z0, z1, 4.6, 0.0, 1.45), 0.3, 0.36, 0.12, "lbl_power")
	ctx.spark(Vector3(x1 - 0.14, 1.45, 4.6), Vector3(-1, 0, 0))
	F.beacon_fixture(mb, ctx, "quarters", Vector3(-4.5, h, 1.7))
	ctx.enemy_spawn(Vector3(-2.3, 1.8, z0 + 0.7))
	ctx.room("quarters", "Жилой отсек", Vector3(x0, 0, z0), Vector3(x1, h, z1))


# ---------------------------------------------------------------------------- electrical
static func electrical(ctx: Object) -> void:
	var r := ELECTRICAL
	var mb: MB = ctx.mb("electrical")
	var x0: float = r[0]
	var x1: float = r[1]
	var z0: float = r[2]
	var z1: float = r[3]
	var h: float = r[4]
	var lights := lights_for(ctx, "electrical", r, [Vector2(-4.5, 7.6), Vector2(-4.5, 11.8)], 1.0, 5.6, Color(0.85, 0.93, 1.0))
	SH.room(mb, ctx, "electrical", x0, x1, z0, z1, h, {
		"n": {"feats": [{"type": "sign", "at": -5.4, "name": "warn_voltage_wide", "h": 0.3, "y": 1.9, "w": 1.0},
			{"type": "sign", "at": -2.4, "name": "warn_people", "h": 0.26, "y": 1.7, "w": 0.8}]},
		"w": {"exterior": true, "feats": [{"type": "sign", "at": 9.7, "name": "lbl_reactor", "h": 0.16, "y": 2.3, "w": 0.9}]},
		"e": {"doors": [DOOR_ELECTRICAL], "feats": [{"type": "sign", "at": 6.6, "name": "warn_tri_bolt", "h": 0.3, "y": 1.6, "w": 0.6}]},
		"s": {"exterior": false, "feats": [{"type": "vent", "at": -6.1, "y": 2.2, "w": 0.7}]},
	}, {"floor": &"floor", "lights": lights, "style": {"lower": pal("grey_d"), "upper": pal("grey_l")}, "ceiling_tint": pal("grey")})
	emergency_lamp(mb, ctx, "electrical", Vector3(x1 - 0.01, 2.55, 11.8), Vector3(-1, 0, 0), 6.5)
	# breaker panel (device) on the north wall, anchor in front
	ctx.device("BreakerPanel", DEV_BREAKER, Vector3(-3.8, 0, z0), 0.0)
	ctx.furniture(Vector3(-4.45, 0.3, z0), Vector3(-3.15, 2.1, z0 + 0.3))
	ctx.furniture(Vector3(-4.75, 0.35, z0 + 0.25), Vector3(-4.42, 2.05, z0 + 0.95))   # open cabinet door
	ctx.anchor("Anchor_Breaker", "anchor", Vector3(-3.8, 0, z0 + 0.95), 0.0)
	# transformers on the west wall + feeder cables up to the ceiling tray
	for i in 2:
		var z := 7.9 + i * 3.6
		F.transformer(mb, ctx, SH.against("w", x0, x1, z0, z1, z, 0.45), "lbl_transformer" if i == 0 else "lbl_transformer2")
		KIT.cable_bundle(mb, Vector3(x0 + 0.45, 1.68, z), Vector3(x0 + 0.35, h - 0.15, z + 0.6), 4, 0.12, 0.04, 90 + i,
				[pal("black"), pal("rubber"), pal("darker")])
		ctx.spark(Vector3(x0 + 0.45, 1.66, z - 0.3), Vector3(0, 1, 0))
	# cable tray along the ceiling + heavy conduits
	mb.mat(&"metal", pal("grey"))
	mb.box_from_to(Vector3(x0 + 0.2, h - 0.2, z0 + 0.3), Vector3(x0 + 0.7, h - 0.17, z1 - 0.3), 0.004)
	KIT.cable_bundle(mb, Vector3(x0 + 0.45, h - 0.12, z0 + 0.4), Vector3(x0 + 0.45, h - 0.12, z1 - 0.4), 7, 0.06, 0.08, 97)
	KIT.pipe_run(mb, Vector3(x1 - 0.2, h - 0.28, z0 + 0.2), Vector3(x1 - 0.2, h - 0.28, z1 - 0.2), 0.05, pal("yellow"), [0.3, 0.7], [0.15, 0.5, 0.85], Vector3(0.2, 0, 0), "trim_pipe_cool")
	# junction boxes
	for jb in [[-6.4, 1.55, "lbl_volt"], [-5.6, 1.15, "lbl_grounded"], [-2.4, 2.2, ""]]:
		F.junction_box(mb, SH.against("n", x0, x1, z0, z1, jb[0], 0.0, jb[1]), 0.42, 0.5, 0.16, jb[2])
	ctx.spark(Vector3(-6.4, 1.55, z0 + 0.18), Vector3(0, 0, 1))
	F.junction_box(mb, SH.against("e", x0, x1, z0, z1, 12.3, 0.0, 1.5), 0.5, 0.7, 0.18, "lbl_emergency_power")
	ctx.spark(Vector3(x1 - 0.2, 1.5, 12.3), Vector3(-1, 0, 0))
	# control desk + cabinets along the south wall
	F.lockers(mb, ctx, SH.against("s", x0, x1, z0, z1, -5.0, 0.46), 3, 0.62, 2.0, 0.45, pal("grey"), ["lbl_panel", "lbl_volt", "lbl_power"])
	F.desk_console(mb, ctx, F.yaw(Vector3(-4.9, 0, 10.0), 180.0), 1.3, 0.75, 0.74, [["power", Color(1.0, 0.82, 0.35)], ["schematic", Color(0.45, 0.9, 1.0)]], 61)
	F.workbench(mb, ctx, SH.against("s", x0, x1, z0, z1, -2.65, 0.36), 1.4)
	F.extinguisher(mb, SH.against("e", x0, x1, z0, z1, 6.3, 0.0, 1.0))
	# floor hazard trims around the transformers
	mb.mat(&"signs", Color(1, 1, 1))
	mb.trim_quad(Vector3(x0 + 1.05, 0.004, z0 + 0.6), Vector3(x0 + 1.05, 0.004, z1 - 0.6), Vector3(1, 0, 0), 0.1, MAT.sign_rect("trim_hazard"), 0.6)
	F.beacon_fixture(mb, ctx, "electrical", Vector3(-4.5, h, 9.7))
	ctx.enemy_spawn(Vector3(-6.1, 1.8, z1 - 0.7))
	ctx.room("electrical", "Электрощитовая", Vector3(x0, 0, z0), Vector3(x1, h, z1))


# ---------------------------------------------------------------------------- food storage
static func food(ctx: Object) -> void:
	var r := FOOD
	var mb: MB = ctx.mb("food")
	var x0: float = r[0]
	var x1: float = r[1]
	var z0: float = r[2]
	var z1: float = r[3]
	var h: float = r[4]
	var lights := lights_for(ctx, "food", r, [Vector2(4.5, -0.2), Vector2(4.5, 2.7)], 1.0, 5.2, Color(0.95, 1.0, 0.95))
	SH.room(mb, ctx, "food", x0, x1, z0, z1, h, {
		"n": {"exterior": true, "feats": [{"type": "porthole", "at": 4.1, "w": 1.0}]},
		"e": {"exterior": true, "feats": [{"type": "sign", "at": 1.2, "name": "st_o2", "h": 0.2, "y": 2.4, "w": 0.6}]},
		"w": {"doors": [DOOR_FOOD], "feats": [{"type": "sign", "at": 3.3, "name": "sign_no_smoking", "h": 0.26, "y": 1.6, "w": 0.6}]},
		"s": {"feats": [{"type": "vent", "at": 2.6, "y": 2.2, "w": 0.7}, {"type": "sign", "at": 5.6, "name": "label_oxygen", "h": 0.2, "y": 1.75, "w": 0.8}]},
	}, {"floor": &"floor", "lights": lights, "style": {"lower": pal("mint_d"), "upper": pal("cream")}, "ceiling_tint": pal("grey_l")})
	emergency_lamp(mb, ctx, "food", Vector3(x0 + 0.01, 2.55, -1.0), Vector3(1, 0, 0), 6.0)
	var crate_labels := ["crate_food", "crate_food2", "crate_food3", "crate_water", "crate_frozen"]
	var crate_tints := [pal("olive"), pal("cream_d"), pal("bluegrey"), pal("sand"), pal("grey_l")]
	var spots: Array = []
	spots += F.shelf_rack(mb, ctx, SH.against("e", x0, x1, z0, z1, -0.55, 0.3), 2.1, 0.55, 2.3, 4, 7, crate_labels, crate_tints)
	spots += F.shelf_rack(mb, ctx, SH.against("e", x0, x1, z0, z1, 1.95, 0.3), 2.1, 0.55, 2.3, 4, 8, crate_labels, crate_tints)
	var used := 0
	for s: Vector3 in spots:
		if used >= 2:
			break
		if s.y > 0.7 and s.y < 1.2:
			ctx.food(s + Vector3(0, 0.005, 0), -90.0)
			used += 1
	if used < 2:
		push_warning("rooms: shelf spots missing (%d)" % used)
	F.freezer(mb, ctx, SH.against("n", x0, x1, z0, z1, 2.75, 0.4), 1.4)
	F.freezer(mb, ctx, SH.against("n", x0, x1, z0, z1, 5.4, 0.4), 1.4)
	ctx.food(Vector3(2.45, 0.93, z0 + 0.4), 0.0)
	# crate pile in the south-east corner + water tank
	F.crate(mb, Vector3(4.6, 0, 3.55), Vector3(0.8, 0.55, 0.6), pal("olive"), "crate_food")
	F.crate(mb, Vector3(5.45, 0, 3.6), Vector3(0.7, 0.5, 0.55), pal("sand"), "crate_water", 0.05)
	F.crate(mb, Vector3(4.65, 0.55, 3.55), Vector3(0.6, 0.4, 0.5), pal("cream_d"), "crate_food2", -0.06)
	ctx.furniture(Vector3(4.15, 0, 3.2), Vector3(5.05, 0.95, z1))
	ctx.furniture(Vector3(5.05, 0, 3.25), Vector3(5.85, 0.5, z1))
	ctx.food(Vector3(4.65, 0.955, 3.5), 180.0)
	F.tank(mb, Transform3D(Basis.IDENTITY, Vector3(6.85, 0, 3.75)), 0.3, 1.9, pal("blue"), "lbl_water")
	ctx.furniture(Vector3(6.5, 0, 3.4), Vector3(x1, 2.0, z1))
	F.junction_box(mb, SH.against("w", x0, x1, z0, z1, -1.0, 0.0, 1.5), 0.3, 0.36, 0.12, "lbl_freezer")
	ctx.spark(Vector3(x0 + 0.14, 1.5, -1.0), Vector3(1, 0, 0))
	KIT.pipe_run(mb, Vector3(x0 + 0.25, h - 0.25, z0 + 0.2), Vector3(x1 - 0.25, h - 0.25, z0 + 0.2), 0.045, pal("blue"), [0.5], [0.2, 0.8], Vector3(0, 0, -0.2), "trim_pipe_water")
	F.beacon_fixture(mb, ctx, "food", Vector3(4.5, h, 1.2))
	ctx.enemy_spawn(Vector3(2.6, 1.8, z1 - 0.7))
	ctx.room("food_storage", "Склад еды", Vector3(x0, 0, z0), Vector3(x1, h, z1))


# ---------------------------------------------------------------------------- armory
static func armory(ctx: Object) -> void:
	var r := ARMORY
	var mb: MB = ctx.mb("armory")
	var x0: float = r[0]
	var x1: float = r[1]
	var z0: float = r[2]
	var z1: float = r[3]
	var h: float = r[4]
	var lights := lights_for(ctx, "armory", r, [Vector2(4.5, 6.5), Vector2(4.5, 11.6)], 0.95, 5.4, Color(1.0, 0.94, 0.85))
	SH.room(mb, ctx, "armory", x0, x1, z0, z1, h, {
		"n": {"feats": [{"type": "sign", "at": 2.4, "name": "sign_restricted", "h": 0.3, "y": 2.2, "w": 0.7}]},
		"e": {"exterior": true, "feats": [{"type": "porthole", "at": 8.8, "w": 1.0}]},
		"w": {"doors": [DOOR_ARMORY], "feats": [{"type": "sign", "at": 6.0, "name": "lbl_ammo", "h": 0.14, "y": 1.75, "w": 0.6}]},
		"s": {"exterior": false, "feats": [{"type": "vent", "at": 6.3, "y": 2.2, "w": 0.7}, {"type": "sign", "at": 3.4, "name": "st_kk11", "h": 0.3, "y": 1.7, "w": 0.9}]},
	}, {"floor": &"floor", "lights": lights, "style": {"lower": pal("olive"), "upper": pal("sand")}, "ceiling_tint": pal("grey_l")})
	emergency_lamp(mb, ctx, "armory", Vector3(x0 + 0.01, 2.55, 12.0), Vector3(1, 0, 0), 6.0)
	F.weapon_locker(mb, ctx, SH.against("e", x0, x1, z0, z1, 6.3, 0.51), 1.6, 3)
	F.weapon_locker(mb, ctx, SH.against("e", x0, x1, z0, z1, 11.3, 0.51), 1.6, 4)
	# blaster pedestal under a dedicated spotlight
	F.pedestal(mb, ctx, F.yaw(Vector3(3.35, 0, 9.0), -90.0))
	ctx.anchor("Anchor_WeaponPickup", "anchor", Vector3(3.35, 1.2, 9.0), -90.0)
	ctx.add_light("armory", "main", Vector3(3.35, h - 0.25, 9.0), {"range": 3.6, "energy": 2.2, "spot": Vector3.DOWN, "angle": 24.0,
			"color": Color(0.75, 0.9, 1.0)})
	F.workbench(mb, ctx, SH.against("n", x0, x1, z0, z1, 4.3, 0.36), 1.8)
	F.lockers(mb, ctx, SH.against("n", x0, x1, z0, z1, 6.35, 0.46), 2, 0.6, 2.0, 0.45, pal("olive_d"), ["lbl_cells", "lbl_blaster"])
	F.junction_box(mb, SH.against("n", x0, x1, z0, z1, 2.4, 0.0, 1.55), 0.3, 0.36, 0.12, "")
	ctx.spark(Vector3(2.4, 1.55, z0 + 0.14), Vector3(0, 0, 1))
	F.crate(mb, Vector3(2.5, 0, 13.4), Vector3(0.7, 0.45, 0.6), pal("olive_d"), "crate_ammo")
	F.crate(mb, Vector3(3.3, 0, 13.45), Vector3(0.6, 0.4, 0.5), pal("olive"), "crate_cells", 0.08)
	F.crate(mb, Vector3(2.55, 0.45, 13.4), Vector3(0.55, 0.35, 0.5), pal("olive"), "crate_ammo", -0.05)
	ctx.furniture(Vector3(2.1, 0, 13.0), Vector3(3.7, 0.85, z1))
	F.beacon_fixture(mb, ctx, "armory", Vector3(5.2, h, 9.0))
	ctx.enemy_spawn(Vector3(6.3, 1.8, z1 - 0.7))
	ctx.room("armory", "Оружейная", Vector3(x0, 0, z0), Vector3(x1, h, z1))


# ---------------------------------------------------------------------------- airlock
static func airlock(ctx: Object) -> void:
	var r := AIRLOCK
	var mb: MB = ctx.mb("airlock")
	var x0: float = r[0]
	var x1: float = r[1]
	var z0: float = r[2]
	var z1: float = r[3]
	var h: float = r[4]
	var lights := lights_for(ctx, "airlock", r, [Vector2(0.0, 15.3), Vector2(0.0, 18.3)], 1.0, 5.0, Color(0.9, 0.95, 1.0))
	SH.room(mb, ctx, "airlock", x0, x1, z0, z1, h, {
		"n": {"skip": true, "solid": false},
		"w": {"exterior": true, "feats": [{"type": "sign", "at": 16.5, "name": "st_zone_airlock", "h": 0.2, "y": 2.35, "w": 1.2}]},
		"e": {"exterior": true, "feats": [{"type": "porthole", "at": 15.4, "w": 1.0}, {"type": "vent", "at": 19.05, "y": 2.15, "w": 0.6, "vw": 0.4, "vh": 0.26}]},
		"s": {"exterior": true, "feats": [{"type": "sign", "at": -1.75, "name": "warn_decompression", "h": 0.36, "y": 1.5, "w": 0.6},
			{"type": "sign", "at": 1.75, "name": "lbl_outer_hatch", "h": 0.12, "y": 1.9, "w": 0.6}]},
	}, {"floor": &"floor", "lights": lights, "style": {"lower": pal("grey"), "upper": pal("white")}, "ceiling_tint": pal("grey_l")})
	emergency_lamp(mb, ctx, "airlock", Vector3(-1.6, 2.45, z1 - 0.01), Vector3(0, 0, -1), 6.0)
	# outer hatch with hazard floor trims
	mb.push(SH.against("s", x0, x1, z0, z1, 0.0, 0.0))
	F.hatch(mb, Vector3(0, 1.22, 0), 0.72)
	mb.pop()
	mb.mat(&"signs", Color(1, 1, 1))
	mb.trim_quad(Vector3(-1.3, 0.004, z1 - 0.7), Vector3(1.3, 0.004, z1 - 0.7), Vector3(0, 0, 1), 0.12, MAT.sign_rect("trim_hazard"), 0.6)
	ctx.furniture(Vector3(-1.05, 0, z1 - 0.32), Vector3(1.05, 2.3, z1))
	# suits on the west wall
	F.suit(mb, ctx, SH.against("w", x0, x1, z0, z1, 15.5, 0.42), pal("orange"))
	F.suit(mb, ctx, SH.against("w", x0, x1, z0, z1, 17.4, 0.42), pal("blue"))
	KIT.sign(mb, Vector3(x0 + 0.03, 2.3, 15.5), Vector3(0, 0, -1), Vector3(1, 0, 0), "lbl_suit1", 0.07)
	KIT.sign(mb, Vector3(x0 + 0.03, 2.3, 17.4), Vector3(0, 0, -1), Vector3(1, 0, 0), "lbl_suit2", 0.07)
	# bench + pressure panel (device) on the east wall
	mb.mat(&"metal", pal("grey"))
	mb.box_from_to(Vector3(x1 - 0.45, 0.42, 16.2), Vector3(x1, 0.47, 17.4), 0.01)
	mb.mat(&"padded", pal("navy"))
	mb.box_from_to(Vector3(x1 - 0.43, 0.47, 16.22), Vector3(x1 - 0.02, 0.53, 17.38), 0.02)
	mb.mat(&"metal", pal("grey_d"))
	for z in [16.3, 17.3]:
		mb.beam(Vector3(x1 - 0.4, 0.42, z), Vector3(x1 - 0.02, 0.1, z), 0.03, 0.02, 0.0, Vector3(0, 0, 1))
	ctx.furniture(Vector3(x1 - 0.47, 0, 16.2), Vector3(x1, 0.55, 17.4))
	shelf_ledge(mb, SH.against("e", x0, x1, z0, z1, 15.4, 0.0, 0.98), 0.7, ctx)
	ctx.food(Vector3(x1 - 0.12, 0.995, 15.4), -90.0)
	ctx.device("PanelAirlock", DEV_AIRLOCK, Vector3(x1, 0, 18.15), -90.0)
	ctx.anchor("Anchor_AirlockPanel", "anchor", Vector3(x1 - 0.85, 0, 18.15), -90.0)
	ctx.spark(Vector3(x1 - 0.1, 1.0, 18.75), Vector3(-1, 0, 0))
	F.extinguisher(mb, SH.against("w", x0, x1, z0, z1, 18.9, 0.0, 1.0))
	F.beacon_fixture(mb, ctx, "airlock", Vector3(0, h, 16.9))
	ctx.enemy_spawn(Vector3(x1 - 0.75, 1.8, 19.05))
	ctx.room("airlock", "Шлюз", Vector3(x0, 0, z0), Vector3(x1, h, z1))


# ---------------------------------------------------------------------------- bulkheads
static func bulkheads(ctx: Object) -> void:
	var cs := CORRIDOR_STYLE
	# bridge (z < -8.12) | neck
	SH.bulkhead(ctx, BRIDGE[3],
		{"mb": ctx.mb("bridge"), "x0": BRIDGE[0], "x1": BRIDGE[1], "h": BRIDGE[4], "style": {"lower": pal("grey"), "upper": pal("cream"), "padded": true},
			"feats": [{"type": "screen", "at": -3.0, "slot": "boot", "w": 1.0, "sw": 0.7, "sh": 0.44, "y": 1.75}, {"type": "sign", "at": 3.4, "name": "st_deck2", "h": 0.22, "y": 2.55, "w": 1.0}]},
		{"mb": ctx.mb("neck"), "x0": NECK[0], "x1": NECK[1], "h": NECK[4], "style": cs},
		DOOR_MAIN, "sign_exit", "room_bridge")
	# neck | spine
	SH.bulkhead(ctx, NECK[3],
		{"mb": ctx.mb("neck"), "x0": NECK[0], "x1": NECK[1], "h": NECK[4], "style": cs},
		{"mb": ctx.mb("spine_a"), "x0": SPINE[0], "x1": SPINE[1], "h": SPINE[4], "style": cs},
		DOOR_MAIN, "st_section2", "st_section1")
	# spine | airlock
	SH.bulkhead(ctx, SPINE[3],
		{"mb": ctx.mb("spine_b"), "x0": SPINE[0], "x1": SPINE[1], "h": SPINE[4], "style": cs},
		{"mb": ctx.mb("airlock"), "x0": AIRLOCK[0], "x1": AIRLOCK[1], "h": AIRLOCK[4], "style": {"lower": pal("grey"), "upper": pal("white")},
			"feats": [{"type": "sign", "at": -1.85, "name": "lbl_airlock1", "h": 0.12, "y": 1.9, "w": 0.6}]},
		DOOR_MAIN, "room_airlock", "sign_exit")


# ---------------------------------------------------------------------------- exterior hull (visible through portholes)
static func exterior(ctx: Object) -> void:
	var mb: MB = ctx.mb("hull")
	var T := SH.T
	# bridge rear hull outside the neck (faces +Z)
	for sx in [-1.0, 1.0]:
		var xa: float = sx * 1.64
		var xb: float = sx * (BRIDGE[1] + T)
		SH.hull(mb, Vector3(minf(xa, xb), -0.35, BRIDGE[3] + T), Vector3(absf(xb - xa), 0, 0), Vector3(0, BRIDGE[4] + 0.7, 0), Vector3(0, 0, 1))
		SH.hull_ribs(mb, Vector3(minf(xa, xb), -0.35, BRIDGE[3] + T), Vector3(absf(xb - xa), 0, 0), Vector3(0, BRIDGE[4] + 0.7, 0), Vector3(0, 0, 1))
		# deck of the notch between the bridge and the rooms
		var xr: float = sx * (QUARTERS[0] if sx < 0 else FOOD[1])
		var xo: float = sx * 1.64
		var xe: float = xr + sx * T
		SH.hull(mb, Vector3(minf(xo, xe), -0.35, BRIDGE[3] + T), Vector3(0, 0, NECK[3] - NECK[2]), Vector3(absf(xe - xo), 0, 0), Vector3.UP)
		# navigation lights on the bridge rear corners (red port / green starboard)
		mb.mat(&"led", Color(1.0, 0.1, 0.05) if sx < 0 else Color(0.1, 1.0, 0.3))
		mb.uv2_state = Vector2(0.0 if sx < 0 else 0.5, 0.8)
		mb.sphere(Vector3(sx * (BRIDGE[1] + T - 0.15), BRIDGE[4] + 0.2, BRIDGE[3] + T + 0.12), 0.07, 10, 6)
		mb.uv2_state = Vector2(1, 0)
	# room roofs + bridge roof (faces up)
	for rr in [BRIDGE, QUARTERS, ELECTRICAL, FOOD, ARMORY, AIRLOCK, NECK, SPINE]:
		SH.hull(mb, Vector3(rr[0] - T, rr[4] + 0.3, rr[2] - T), Vector3(0, 0, rr[3] - rr[2] + 2 * T), Vector3(rr[1] - rr[0] + 2 * T, 0, 0), Vector3.UP)
	# south hull of electrical/armory outside the airlock (faces +Z)
	SH.hull(mb, Vector3(ELECTRICAL[0] - T, -0.35, ELECTRICAL[3] + T), Vector3(AIRLOCK[0] - ELECTRICAL[0], 0, 0), Vector3(0, ELECTRICAL[4] + 0.65, 0), Vector3(0, 0, 1))
	SH.hull(mb, Vector3(AIRLOCK[1] + T, -0.35, ARMORY[3] + T), Vector3(ARMORY[1] + T - AIRLOCK[1] - T, 0, 0), Vector3(0, ARMORY[4] + 0.65, 0), Vector3(0, 0, 1))
	# antenna mast on the bridge roof
	mb.mat(&"metal", KIT.pal("steel"))
	mb.cylinder(Vector3(3.2, BRIDGE[4] + 0.3, -10.0), Vector3(3.2, BRIDGE[4] + 2.6, -10.0), 0.04, 8, false, true)
	mb.mat(&"painted", KIT.pal("white"))
	mb.push(Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-55.0)), Vector3(3.2, BRIDGE[4] + 2.3, -10.0)))
	mb.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(0.45, 0.18), Vector2(0.5, 0.22), Vector2(0.0, 0.12)]), 16, 40.0)
	mb.pop()
