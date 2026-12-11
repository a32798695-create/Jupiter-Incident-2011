extends RefCounted
## ============================================================================
##  Furniture & equipment for the ship rooms. Every function models in a local
##  frame `xf` (x right, y up, -z = front/"facing" side unless noted) and
##  optionally registers a collider + nav obstacle in ctx.
## ============================================================================

const MB := preload("res://tools/asset_builder/lib/mesh_builder.gd")
const KIT := preload("res://tools/asset_builder/ship/kit.gd")
const MAT := preload("res://tools/asset_builder/lib/materials.gd")


static func pal(n: String) -> Color:
	return KIT.pal(n)


## Registers the world AABB of a local box as furniture collider/obstacle.
static func reg(ctx: Object, xf: Transform3D, mn: Vector3, mx: Vector3, collide: bool = true) -> void:
	var pts := []
	for x in [mn.x, mx.x]:
		for y in [mn.y, mx.y]:
			for z in [mn.z, mx.z]:
				pts.append(xf * Vector3(x, y, z))
	var a: Vector3 = pts[0]
	var b: Vector3 = pts[0]
	for p: Vector3 in pts:
		a = Vector3(minf(a.x, p.x), minf(a.y, p.y), minf(a.z, p.z))
		b = Vector3(maxf(b.x, p.x), maxf(b.y, p.y), maxf(b.z, p.z))
	ctx.furniture(a, b, collide)


## Collider only (no nav obstacle): local box -> world AABB.
static func col(ctx: Object, xf: Transform3D, mn: Vector3, mx: Vector3) -> void:
	var a := Vector3(INF, INF, INF)
	var b := -a
	for x in [mn.x, mx.x]:
		for y in [mn.y, mx.y]:
			for z in [mn.z, mx.z]:
				var p: Vector3 = xf * Vector3(x, y, z)
				a = Vector3(minf(a.x, p.x), minf(a.y, p.y), minf(a.z, p.z))
				b = Vector3(maxf(b.x, p.x), maxf(b.y, p.y), maxf(b.z, p.z))
	ctx.box_collider(a, b)


static func yaw(pos: Vector3, deg: float) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, deg_to_rad(deg)), pos)


# ============================================================================ controls
## Grid of buttons / toggles / LEDs on a panel face (local: panel plane z=0, +z out).
static func controls(mb: MB, w: float, h: float, seed: int, density: float = 1.0) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var cols := maxi(2, int(w / 0.07 * density))
	var rows := maxi(1, int(h / 0.08 * density))
	var btn_cols := [pal("red"), pal("yellow"), pal("white"), pal("green"), pal("black"), pal("blue")]
	for j in rows:
		for i in cols:
			if rng.randf() < 0.25:
				continue
			var x := -w * 0.5 + (i + 0.5) * w / cols
			var y := -h * 0.5 + (j + 0.5) * h / rows
			var kind := rng.randi() % 5
			match kind:
				0, 1:
					mb.mat(&"painted", btn_cols[rng.randi() % btn_cols.size()])
					mb.box(Vector3(x, y, 0.008), Vector3(0.034, 0.028, 0.016), 0.004)
				2:
					mb.mat(&"metal", pal("steel"))
					mb.cylinder(Vector3(x, y, 0.0), Vector3(x, y, 0.006), 0.012, 8, false, true)
					mb.cylinder(Vector3(x, y, 0.006), Vector3(x, y + 0.012, 0.03), 0.004, 6, false, true)
				3:
					mb.mat(&"rubber", pal("black"))
					mb.cylinder(Vector3(x, y, 0.0), Vector3(x, y, 0.018), 0.014, 10, false, true, 0.003)
					mb.mat(&"metal", pal("steel"))
					mb.box(Vector3(x, y + 0.008, 0.019), Vector3(0.003, 0.01, 0.002))
				_:
					mb.mat(&"led", [Color(0.2, 1, 0.3), Color(1, 0.6, 0.1), Color(1, 0.1, 0.05), Color(0.3, 0.7, 1.0)][rng.randi() % 4])
					mb.uv2_state = Vector2(rng.randf(), 0.0 if rng.randf() < 0.6 else rng.randf_range(0.5, 2.0))
					mb.box(Vector3(x, y, 0.004), Vector3(0.012, 0.012, 0.008), 0.002)
					mb.uv2_state = Vector2(1, 0)


## Keyboard slab with modelled keys (keycap legends from the signs atlas).
static func keyboard(mb: MB, xf: Transform3D, w: float = 0.42, d: float = 0.15) -> void:
	mb.push(xf)
	mb.mat(&"painted", pal("dark"))
	mb.box(Vector3(0, 0.012, 0), Vector3(w, 0.024, d), 0.006)
	var rect := MAT.sign_rect("keyboard")
	var kw := (w - 0.02) / 12.0
	var kd := (d - 0.02) / 4.0
	mb.mat(&"signs", Color(1, 1, 1))
	for j in 4:
		for i in 12:
			var x := -w * 0.5 + 0.01 + (i + 0.5) * kw
			var z := -d * 0.5 + 0.01 + (j + 0.5) * kd
			var uv := Rect2(rect.position.x + rect.size.x * i / 12.0, rect.position.y + rect.size.y * j / 4.0, rect.size.x / 12.0, rect.size.y / 4.0)
			mb.atlas_quad(Vector3(x, 0.034, z), Vector3.RIGHT, Vector3(0, 0, -1), kw * 0.86, kd * 0.86, uv)
	mb.mat(&"painted", pal("cream_d"))
	for j in 4:
		for i in 12:
			var x := -w * 0.5 + 0.01 + (i + 0.5) * kw
			var z := -d * 0.5 + 0.01 + (j + 0.5) * kd
			mb.box(Vector3(x, 0.028, z), Vector3(kw * 0.88, 0.011, kd * 0.88), 0.002, 4)
	mb.pop()


## Sloped desk console. Origin = front-bottom centre, facing -z (operator stands at -z... no:
## operator stands at +z side looking -z). Screens: Array of [slot, tint].
static func desk_console(mb: MB, ctx: Object, xf: Transform3D, w: float, d: float, h: float, screens: Array,
		seed: int, body: Color = Color()) -> void:
	if body == Color():
		body = pal("grey_l")
	mb.push(xf)
	# side profile: front at z=+d/2 (operator side), back at -d/2
	var prof := PackedVector2Array([Vector2(d * 0.5 - 0.08, 0.0), Vector2(d * 0.5 - 0.02, h - 0.12), Vector2(d * 0.5 + 0.03, h - 0.07),
			Vector2(d * 0.5 + 0.03, h), Vector2(-d * 0.1, h + 0.22), Vector2(-d * 0.5, h + 0.42), Vector2(-d * 0.5, 0.0)])
	# extrude profile (in ZY) along x: build in a frame where local x of extrude = z
	mb.mat(&"painted", body)
	var pts := PackedVector2Array()
	for p in prof:
		pts.append(Vector2(p.x, p.y))
	mb.push(Transform3D(Basis(Vector3(0, 0, 1), Vector3.UP, Vector3(-1, 0, 0)), Vector3(w * 0.5, 0, 0)))
	mb.extrude(pts, 0.0, w, 0.012, 20.0)
	mb.pop()
	# kick recess
	mb.mat(&"painted", pal("darker"))
	mb.box(Vector3(0, 0.05, d * 0.5 - 0.07), Vector3(w - 0.02, 0.1, 0.02))
	# sloped control surface: from (z=d/2+0.03, y=h) to (z=-d*0.1, y=h+0.22)
	var a := Vector3(0, h, d * 0.5 + 0.03)
	var b := Vector3(0, h + 0.22, -d * 0.1)
	var slope_up := (b - a).normalized()
	var slope_n := Vector3.RIGHT.cross(slope_up).normalized()
	if slope_n.y < 0:
		slope_n = -slope_n
	var mid := (a + b) * 0.5 + slope_n * 0.003
	mb.mat(&"painted", pal("dark"))
	mb.push(Transform3D(Basis(Vector3.RIGHT, slope_up, slope_n), mid))
	mb.box(Vector3(0, 0, 0.005), Vector3(w - 0.08, (b - a).length() - 0.04, 0.01), 0.004)
	mb.push(Transform3D(Basis.IDENTITY, Vector3(0, 0, 0.01)))
	controls(mb, w - 0.2, (b - a).length() - 0.1, seed)
	mb.pop()
	mb.pop()
	# upper screen face: from (z=-d*0.1, y=h+0.22) to (z=-d/2, y=h+0.42)
	var c := Vector3(0, h + 0.42, -d * 0.5)
	var up2 := (c - b).normalized()
	var n2 := Vector3.RIGHT.cross(up2).normalized()
	if n2.z < 0:
		n2 = -n2
	var ns := screens.size()
	for i in ns:
		var sw := (w - 0.12) / ns - 0.06
		var cx := -w * 0.5 + 0.06 + (i + 0.5) * (w - 0.12) / ns
		var sc: Array = screens[i]
		var center := (b + c) * 0.5 + Vector3(cx, 0, 0) + n2 * 0.004
		var sh := minf((c - b).length() - 0.06, sw * 0.62)
		KIT.screen_unit(mb, center, Vector3.RIGHT, up2, sw, sh, sc[0], sc[1], 0.03)
	# top cap trim + edge rail
	mb.mat(&"metal", pal("steel"))
	mb.box(Vector3(0, h + 0.43, -d * 0.5 + 0.03), Vector3(w + 0.01, 0.025, 0.08), 0.006)
	mb.mat(&"rubber", pal("rubber"))
	mb.box(Vector3(0, h - 0.01, d * 0.5 + 0.03), Vector3(w + 0.01, 0.04, 0.05), 0.012)
	mb.pop()
	if ctx:
		reg(ctx, xf, Vector3(-w * 0.5, 0, -d * 0.5), Vector3(w * 0.5, h + 0.42, d * 0.5 + 0.04))


# ============================================================================ seats
static func pilot_seat(mb: MB, ctx: Object, xf: Transform3D, fabric: Color) -> void:
	mb.push(xf)
	mb.mat(&"metal", pal("grey_d"))
	mb.cylinder(Vector3(0, 0, 0), Vector3(0, 0.03, 0), 0.26, 16, false, true, 0.006)
	mb.cylinder(Vector3(0, 0.03, 0), Vector3(0, 0.34, 0), 0.06, 12, false, true)
	mb.mat(&"metal", pal("steel"))
	mb.cylinder(Vector3(0, 0.12, 0), Vector3(0, 0.3, 0), 0.075, 12, true, true, 0.006)
	mb.mat(&"painted", pal("dark"))
	mb.box(Vector3(0, 0.37, 0.02), Vector3(0.56, 0.06, 0.56), 0.02)
	# seat cushion (fabric) + backrest + headrest
	mb.mat(&"fabric", fabric)
	mb.box(Vector3(0, 0.45, 0.02), Vector3(0.5, 0.12, 0.52), 0.045)
	mb.push(Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-12.0)), Vector3(0, 0.42, 0.29)))
	mb.mat(&"painted", pal("dark"))
	mb.box(Vector3(0, 0.42, 0.04), Vector3(0.54, 0.82, 0.06), 0.02)
	mb.mat(&"fabric", fabric)
	mb.box(Vector3(0, 0.4, -0.02), Vector3(0.48, 0.7, 0.1), 0.045)
	mb.box(Vector3(0, 0.92, 0.0), Vector3(0.3, 0.2, 0.12), 0.05)
	# harness straps
	mb.mat(&"rubber", pal("orange"))
	for sx in [-0.12, 0.12]:
		mb.box(Vector3(sx, 0.45, -0.075), Vector3(0.05, 0.62, 0.012), 0.003)
	mb.mat(&"metal", pal("steel"))
	mb.box(Vector3(0, 0.16, -0.085), Vector3(0.09, 0.07, 0.02), 0.006)
	mb.pop()
	# armrests with small controls
	for sx in [-1.0, 1.0]:
		mb.mat(&"painted", pal("dark"))
		mb.box(Vector3(sx * 0.29, 0.52, 0.05), Vector3(0.07, 0.24, 0.07), 0.01)
		mb.mat(&"rubber", pal("rubber"))
		mb.box(Vector3(sx * 0.29, 0.66, -0.02), Vector3(0.085, 0.05, 0.42), 0.02)
	mb.mat(&"rubber", pal("black"))
	mb.cylinder(Vector3(0.29, 0.69, -0.18), Vector3(0.29, 0.79, -0.2), 0.016, 8, true, true, 0.004)
	mb.pop()
	reg(ctx, xf, Vector3(-0.34, 0, -0.3), Vector3(0.34, 1.3, 0.42))


static func chair(mb: MB, ctx: Object, xf: Transform3D, fabric: Color) -> void:
	mb.push(xf)
	mb.mat(&"metal", pal("steel"))
	for sx in [-0.18, 0.18]:
		for sz in [-0.18, 0.18]:
			mb.cylinder(Vector3(sx, 0, sz), Vector3(sx, 0.44, sz), 0.014, 8, true, true)
	mb.box(Vector3(0, 0.44, 0), Vector3(0.42, 0.025, 0.42), 0.006)
	mb.mat(&"fabric", fabric)
	mb.box(Vector3(0, 0.48, 0), Vector3(0.4, 0.06, 0.4), 0.025)
	mb.mat(&"metal", pal("steel"))
	for sx in [-0.18, 0.18]:
		mb.cylinder(Vector3(sx, 0.44, 0.19), Vector3(sx, 0.9, 0.22), 0.012, 8, true, true)
	mb.mat(&"fabric", fabric)
	mb.box(Vector3(0, 0.76, 0.215), Vector3(0.4, 0.24, 0.05), 0.02)
	mb.pop()
	reg(ctx, xf, Vector3(-0.22, 0, -0.22), Vector3(0.22, 0.9, 0.25))


# ============================================================================ quarters
## Bunk bed: length along local x, width along z. Two berths.
static func bunk(mb: MB, ctx: Object, xf: Transform3D, L: float, W: float, seed: int, blanket: Color, label_top: String, label_bottom: String) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	mb.push(xf)
	mb.mat(&"metal", pal("grey"))
	for sx in [-L * 0.5, L * 0.5]:
		for sz in [-W * 0.5, W * 0.5]:
			mb.box(Vector3(sx, 1.0, sz), Vector3(0.05, 2.0, 0.05), 0.008)
	for y in [0.32, 1.32]:
		mb.mat(&"metal", pal("grey"))
		mb.box(Vector3(0, y, -W * 0.5), Vector3(L, 0.08, 0.04), 0.008)
		mb.box(Vector3(0, y, W * 0.5), Vector3(L, 0.08, 0.04), 0.008)
		mb.box(Vector3(-L * 0.5, y, 0), Vector3(0.04, 0.08, W), 0.008)
		mb.box(Vector3(L * 0.5, y, 0), Vector3(0.04, 0.08, W), 0.008)
		mb.mat(&"painted", pal("grey_d"))
		mb.box(Vector3(0, y - 0.03, 0), Vector3(L - 0.04, 0.02, W - 0.04))
		# mattress + blanket + pillow
		mb.mat(&"fabric", pal("white"))
		mb.box(Vector3(0, y + 0.1, 0), Vector3(L - 0.08, 0.14, W - 0.08), 0.05)
		mb.mat(&"fabric", blanket)
		var bl := L * rng.randf_range(0.55, 0.7)
		mb.box(Vector3(L * 0.5 - 0.04 - bl * 0.5, y + 0.185, 0), Vector3(bl, 0.04, W - 0.04), 0.018)
		mb.box(Vector3(L * 0.5 - 0.04 - bl * 0.5, y + 0.11, W * 0.5 - 0.035), Vector3(bl, 0.14, 0.02), 0.008)
		mb.mat(&"fabric", pal("white"))
		mb.push(Transform3D(Basis(Vector3.UP, rng.randf_range(-0.1, 0.1)), Vector3(-L * 0.5 + 0.28, y + 0.22, 0)))
		mb.box(Vector3.ZERO, Vector3(0.34, 0.09, W - 0.22), 0.04)
		mb.pop()
		# safety strap / net on the open side
		mb.mat(&"rubber", pal("orange"))
		mb.box(Vector3(0.1, y + 0.3, W * 0.5 - 0.01), Vector3(L * 0.6, 0.04, 0.008), 0.002)
	# top rail + ladder
	mb.mat(&"metal", pal("steel"))
	mb.box(Vector3(0, 2.0, -W * 0.5), Vector3(L, 0.04, 0.04), 0.006)
	for k in 4:
		var y := 0.55 + k * 0.28
		mb.cylinder(Vector3(L * 0.5 - 0.3, y, W * 0.5 + 0.02), Vector3(L * 0.5 - 0.02, y, W * 0.5 + 0.02), 0.012, 8, true, true)
	# reading lamps + labels
	for y in [0.32, 1.32]:
		mb.mat(&"metal", pal("grey_d"))
		mb.box(Vector3(-L * 0.5 + 0.08, y + 0.55, -W * 0.5 + 0.06), Vector3(0.1, 0.05, 0.06), 0.008)
		mb.mat(&"led", Color(1.0, 0.85, 0.6))
		mb.box(Vector3(-L * 0.5 + 0.08, y + 0.522, -W * 0.5 + 0.06), Vector3(0.07, 0.004, 0.04))
	KIT.sign(mb, Vector3(L * 0.5 + 0.026, 1.5, 0), Vector3(0, 0, -1), Vector3(1, 0, 0), label_top, 0.06)
	KIT.sign(mb, Vector3(L * 0.5 + 0.026, 0.5, 0), Vector3(0, 0, -1), Vector3(1, 0, 0), label_bottom, 0.06)
	mb.pop()
	reg(ctx, xf, Vector3(-L * 0.5 - 0.03, 0, -W * 0.5 - 0.03), Vector3(L * 0.5 + 0.03, 2.02, W * 0.5 + 0.05))


## Row of lockers (front = +z). n doors of width w.
static func lockers(mb: MB, ctx: Object, xf: Transform3D, n: int, w: float, h: float, d: float, tint: Color, labels: Array = []) -> void:
	mb.push(xf)
	var total := n * w
	mb.mat(&"painted", pal("darker"))
	mb.box(Vector3(0, h * 0.5, -d * 0.5), Vector3(total, h, d * 0.9))
	for i in n:
		var x := -total * 0.5 + (i + 0.5) * w
		mb.mat(&"painted", tint)
		mb.box(Vector3(x, h * 0.5 + 0.03, 0.0), Vector3(w - 0.012, h - 0.06, 0.03), 0.012)
		# vent slots
		mb.mat(&"painted", pal("darker"))
		for k in 5:
			mb.box(Vector3(x, h - 0.25 - k * 0.035, 0.016), Vector3(w * 0.5, 0.012, 0.004))
		# handle + lock
		mb.mat(&"metal", pal("steel"))
		mb.box(Vector3(x + w * 0.32, h * 0.5, 0.03), Vector3(0.022, 0.16, 0.02), 0.006)
		mb.cylinder(Vector3(x + w * 0.32, h * 0.5 + 0.13, 0.015), Vector3(x + w * 0.32, h * 0.5 + 0.13, 0.025), 0.012, 8)
		if i < labels.size() and labels[i] != "":
			KIT.sign(mb, Vector3(x, h - 0.12, 0.016), Vector3.RIGHT, Vector3(0, 0, 1), labels[i], 0.05)
	mb.mat(&"metal", pal("grey_d"))
	mb.box(Vector3(0, h + 0.02, -d * 0.45), Vector3(total + 0.02, 0.04, d), 0.008)
	mb.box(Vector3(0, 0.03, -d * 0.45), Vector3(total + 0.02, 0.06, d), 0.008)
	mb.pop()
	reg(ctx, xf, Vector3(-total * 0.5, 0, -d), Vector3(total * 0.5, h + 0.04, 0.04))


static func table(mb: MB, ctx: Object, xf: Transform3D, w: float, d: float, h: float) -> void:
	mb.push(xf)
	mb.mat(&"metal", pal("grey"))
	mb.cylinder(Vector3(0, 0, 0), Vector3(0, 0.02, 0), 0.25, 16, false, true, 0.005)
	mb.cylinder(Vector3(0, 0.02, 0), Vector3(0, h - 0.04, 0), 0.05, 12, false, false)
	mb.mat(&"painted", pal("cream"))
	mb.box(Vector3(0, h - 0.02, 0), Vector3(w, 0.04, d), 0.012)
	mb.mat(&"rubber", pal("rubber"))
	mb.box(Vector3(0, h - 0.02, 0), Vector3(w + 0.02, 0.03, d + 0.02), 0.012, 4 | 8)
	# velcro strips (fix items in zero-g)
	mb.mat(&"fabric", pal("grey_d"))
	mb.box(Vector3(-w * 0.25, h + 0.0015, 0), Vector3(0.18, 0.003, 0.05))
	mb.box(Vector3(w * 0.25, h + 0.0015, 0), Vector3(0.18, 0.003, 0.05))
	mb.pop()
	reg(ctx, xf, Vector3(-w * 0.5, 0, -d * 0.5), Vector3(w * 0.5, h, d * 0.5))


## Wall food dispenser (front +z), origin at wall bottom centre.
static func dispenser(mb: MB, ctx: Object, xf: Transform3D) -> void:
	mb.push(xf)
	mb.mat(&"painted", pal("grey_l"))
	mb.box(Vector3(0, 1.2, 0.2), Vector3(0.7, 1.3, 0.4), 0.02)
	mb.mat(&"painted", pal("red"))
	mb.box(Vector3(0, 1.82, 0.4), Vector3(0.7, 0.1, 0.02), 0.006)
	KIT.screen_unit(mb, Vector3(0, 1.55, 0.4), Vector3.RIGHT, Vector3.UP, 0.32, 0.2, "life", Color(0.4, 1.0, 0.6), 0.02)
	KIT.sign(mb, Vector3(0, 1.74, 0.401), Vector3.RIGHT, Vector3(0, 0, 1), "lbl_dispenser", 0.06)
	# alcove + nozzle + drip tray
	mb.mat(&"painted", pal("darker"))
	mb.box(Vector3(0, 1.05, 0.395), Vector3(0.4, 0.34, 0.01))
	mb.mat(&"metal", pal("steel"))
	mb.box(Vector3(0, 1.2, 0.38), Vector3(0.12, 0.05, 0.05), 0.01)
	mb.cylinder(Vector3(0, 1.175, 0.37), Vector3(0, 1.14, 0.37), 0.01, 8, true, true)
	mb.box(Vector3(0, 0.9, 0.53), Vector3(0.46, 0.03, 0.28), 0.006)
	mb.box(Vector3(0, 0.86, 0.41), Vector3(0.3, 0.06, 0.04), 0.006)
	mb.mat(&"grate", pal("grey"))
	mb.box(Vector3(0, 0.917, 0.53), Vector3(0.42, 0.004, 0.25))
	mb.push(Transform3D(Basis.IDENTITY, Vector3(0.0, 0.72, 0.401)))
	controls(mb, 0.5, 0.12, 4242, 0.8)
	mb.pop()
	mb.pop()
	reg(ctx, xf, Vector3(-0.35, 0.5, 0), Vector3(0.35, 1.85, 0.41))
	reg(ctx, xf, Vector3(-0.23, 0.885, 0.4), Vector3(0.23, 0.92, 0.67))


# ============================================================================ storage
static func crate(mb: MB, c: Vector3, size: Vector3, tint: Color, label: String, rot: float = 0.0) -> void:
	mb.push(Transform3D(Basis(Vector3.UP, rot), c))
	mb.mat(&"painted", tint)
	mb.box(Vector3(0, size.y * 0.5, 0), size, 0.02)
	mb.mat(&"metal", pal("grey_d"))
	for sy in [0.08, size.y - 0.08]:
		mb.box(Vector3(0, sy, 0), Vector3(size.x + 0.012, 0.04, size.z + 0.012), 0.006)
	for sx in [-1.0, 1.0]:
		mb.box(Vector3(sx * (size.x * 0.5 + 0.008), size.y * 0.55, 0), Vector3(0.02, 0.04, size.z * 0.4), 0.006)
	if label != "":
		var lh := minf(size.y * 0.5, size.x * 0.5 / MAT.sign_aspect(label))
		KIT.sign(mb, Vector3(0, size.y * 0.5, size.z * 0.5 + 0.0005), Vector3.RIGHT, Vector3(0, 0, 1), label, lh, false)
	mb.pop()


static func shelf_rack(mb: MB, ctx: Object, xf: Transform3D, w: float, d: float, h: float, levels: int, seed: int,
		labels: Array, tints: Array) -> Array:
	## Returns local resting points (top of each shelf, front-ish) for item spawns.
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var spots := []
	var runs := []
	mb.push(xf)
	mb.mat(&"metal", pal("grey"))
	for sx in [-w * 0.5, w * 0.5]:
		for sz in [-d * 0.5, d * 0.5]:
			mb.box(Vector3(sx, h * 0.5, sz), Vector3(0.04, h, 0.04), 0.006)
	for k in levels:
		var y := 0.12 + k * (h - 0.2) / maxf(levels - 1, 1)
		mb.mat(&"metal", pal("grey_l"))
		mb.box(Vector3(0, y, 0), Vector3(w + 0.03, 0.03, d + 0.02), 0.006)
		mb.mat(&"metal", pal("yellow"))
		mb.box(Vector3(0, y + 0.03, d * 0.5 + 0.005), Vector3(w, 0.03, 0.01), 0.003)
		if k == levels - 1:
			continue
		# crates on the shelf
		var x := -w * 0.5 + 0.05
		var space := (h - 0.2) / maxf(levels - 1, 1) - 0.08
		var run := Vector3(INF, -INF, 0.0)  # x0, x1, max height of a contiguous crate run
		while x < w * 0.5 - 0.25:
			var cw := rng.randf_range(0.3, 0.5)
			if x + cw > w * 0.5 - 0.03:
				break
			if rng.randf() < 0.22 or (x < -w * 0.5 + 0.06 and (k == 1 or k == 2)):
				spots.append(Vector3(x + cw * 0.5, y + 0.015, d * 0.18))
				if run.x < INF:
					runs.append([run, y])
				run = Vector3(INF, -INF, 0.0)
				x += cw + 0.05
				continue
			var ch := minf(space, rng.randf_range(0.22, 0.36))
			var cd := d - rng.randf_range(0.05, 0.15)
			crate(mb, Vector3(x + cw * 0.5, y + 0.015, 0), Vector3(cw, ch, cd), tints[rng.randi() % tints.size()],
					labels[rng.randi() % labels.size()] if rng.randf() < 0.85 else "", rng.randf_range(-0.04, 0.04))
			run = Vector3(minf(run.x, x), maxf(run.y, x + cw), maxf(run.z, ch))
			x += cw + rng.randf_range(0.02, 0.06)
		if run.x < INF:
			runs.append([run, y])
	# cross bracing at the back
	mb.mat(&"metal", pal("grey_d"))
	mb.beam(Vector3(-w * 0.5, 0.1, -d * 0.5), Vector3(w * 0.5, h - 0.1, -d * 0.5), 0.02, 0.01, 0.0, Vector3(0, 0, 1))
	mb.beam(Vector3(w * 0.5, 0.1, -d * 0.5), Vector3(-w * 0.5, h - 0.1, -d * 0.5), 0.02, 0.01, 0.0, Vector3(0, 0, 1))
	mb.pop()
	# nav obstacle for the footprint; colliders per shelf board, crate run and side frame
	reg(ctx, xf, Vector3(-w * 0.5 - 0.02, 0, -d * 0.5 - 0.02), Vector3(w * 0.5 + 0.02, h, d * 0.5 + 0.02), false)
	for k in levels:
		var y := 0.12 + k * (h - 0.2) / maxf(levels - 1, 1)
		col(ctx, xf, Vector3(-w * 0.5 - 0.015, y - 0.015, -d * 0.5 - 0.01), Vector3(w * 0.5 + 0.015, y + 0.015, d * 0.5 + 0.01))
	for r: Array in runs:
		var rr: Vector3 = r[0]
		var ry: float = r[1]
		col(ctx, xf, Vector3(rr.x, ry + 0.015, -d * 0.5 + 0.02), Vector3(rr.y, ry + 0.015 + rr.z, d * 0.5 - 0.03))
	for sx in [-w * 0.5, w * 0.5]:
		col(ctx, xf, Vector3(sx - 0.025, 0, -d * 0.5 - 0.02), Vector3(sx + 0.025, h, d * 0.5 + 0.02))
	var out := []
	for s: Vector3 in spots:
		out.append(xf * s)
	return out


## Chest freezer (front +z) with frosty lid.
static func freezer(mb: MB, ctx: Object, xf: Transform3D, w: float) -> void:
	var d := 0.75
	var h := 0.88
	mb.push(xf)
	mb.mat(&"painted", pal("white"))
	mb.box(Vector3(0, h * 0.5, 0), Vector3(w, h - 0.02, d), 0.03)
	mb.mat(&"painted", pal("bluegrey"))
	mb.box(Vector3(0, h - 0.0, 0), Vector3(w + 0.02, 0.06, d + 0.02), 0.02)
	# frost layer on the lid (rough white) + rubber seal
	mb.mat(&"fabric", Color(0.9, 0.95, 1.0))
	mb.box(Vector3(0, h + 0.035, 0), Vector3(w - 0.1, 0.012, d - 0.12), 0.006)
	mb.mat(&"rubber", pal("black"))
	mb.box(Vector3(0, h - 0.035, 0), Vector3(w + 0.004, 0.012, d + 0.004))
	mb.mat(&"metal", pal("steel"))
	mb.box(Vector3(0, h - 0.06, d * 0.5 + 0.03), Vector3(w * 0.5, 0.04, 0.04), 0.01)
	mb.mat(&"painted", pal("grey_d"))
	mb.box(Vector3(w * 0.32, 0.22, d * 0.5 + 0.005), Vector3(w * 0.25, 0.25, 0.012), 0.006)
	for k in 6:
		mb.mat(&"painted", pal("darker"))
		mb.box(Vector3(w * 0.32, 0.13 + k * 0.035, d * 0.5 + 0.012), Vector3(w * 0.2, 0.012, 0.004))
	mb.mat(&"led", Color(0.3, 0.75, 1.0))
	mb.box(Vector3(-w * 0.35, h - 0.12, d * 0.5 + 0.003), Vector3(0.03, 0.015, 0.006))
	KIT.sign(mb, Vector3(-w * 0.1, h - 0.15, d * 0.5 + 0.002), Vector3.RIGHT, Vector3(0, 0, 1), "lbl_freezer", 0.06)
	mb.pop()
	reg(ctx, xf, Vector3(-w * 0.5, 0, -d * 0.5), Vector3(w * 0.5, h + 0.04, d * 0.5 + 0.05))


## Vertical gas tank (O2 / water). Origin bottom centre.
static func tank(mb: MB, xf: Transform3D, r: float, h: float, tint: Color, label: String) -> void:
	mb.push(xf)
	var prof := PackedVector2Array()
	prof.append(Vector2(0, 0))
	prof.append(Vector2(r * 0.9, 0))
	for k in 5:
		var a := -PI * 0.5 + PI * 0.5 * k / 4.0
		prof.append(Vector2(r * cos(a), r * 0.6 + r * 0.6 * sin(a)))
	for k in 6:
		var a := PI * 0.5 * k / 5.0
		prof.append(Vector2(r * cos(a), h - r * 0.8 + r * 0.8 * sin(a)))
	prof[prof.size() - 1].x = 0.0
	mb.mat(&"painted", tint)
	mb.lathe(prof, 18, 30.0)
	mb.mat(&"metal", pal("steel"))
	mb.cylinder(Vector3(0, h - 0.02, 0), Vector3(0, h + 0.06, 0), r * 0.22, 10, false, true, 0.004)
	mb.cylinder(Vector3(0, h + 0.06, 0), Vector3(0, h + 0.09, 0), r * 0.35, 12, true, true, 0.004)
	mb.cylinder(Vector3(-r * 0.4, h + 0.03, 0), Vector3(r * 0.4, h + 0.03, 0), 0.012, 8, true, true)
	mb.mat(&"metal", pal("grey_d"))
	for y in [h * 0.3, h * 0.75]:
		mb.torus(Vector3(0, y, 0), r + 0.006, 0.008, 18, 5)
	if label != "":
		var rect := MAT.sign_rect(label)
		mb.mat(&"signs", Color(1, 1, 1))
		mb.push(Transform3D(Basis.IDENTITY, Vector3(0, h * 0.42, 0)))
		mb.lathe(PackedVector2Array([Vector2(r + 0.002, 0.0), Vector2(r + 0.002, r * 0.7)]), 18, 10.0, rect, PI * 0.25, PI * 0.75)
		mb.pop()
	mb.pop()


# ============================================================================ electrical
static func transformer(mb: MB, ctx: Object, xf: Transform3D, label: String) -> void:
	mb.push(xf)
	mb.mat(&"painted", pal("bluegrey"))
	mb.box(Vector3(0, 0.75, 0), Vector3(1.1, 1.3, 0.7), 0.03)
	mb.mat(&"painted", pal("grey_d"))
	mb.box(Vector3(0, 0.05, 0), Vector3(1.2, 0.1, 0.8), 0.01)
	# cooling fins on the front and sides
	mb.mat(&"painted", pal("bluegrey"))
	for k in 14:
		var x := -0.45 + k * 0.9 / 13.0
		mb.box(Vector3(x, 0.72, 0.38), Vector3(0.012, 1.0, 0.08), 0.003)
	for sx in [-1.0, 1.0]:
		for k in 8:
			var z := -0.28 + k * 0.56 / 7.0
			mb.box(Vector3(sx * 0.58, 0.72, z), Vector3(0.08, 1.0, 0.012), 0.003)
	# insulators on top
	mb.mat(&"painted", pal("sand"))
	for k in 3:
		var x := -0.3 + k * 0.3
		var prof := PackedVector2Array()
		for j in 7:
			var y := j * 0.035
			prof.append(Vector2(0.045 if j % 2 == 0 else 0.03, y))
		prof.append(Vector2(0.0, 0.21))
		mb.push(Transform3D(Basis.IDENTITY, Vector3(x, 1.4, 0)))
		mb.lathe(prof, 12, 60.0)
		mb.pop()
		mb.mat(&"metal", pal("copper"))
		mb.cylinder(Vector3(x, 1.61, 0), Vector3(x, 1.68, 0), 0.016, 8, true, true)
		mb.mat(&"painted", pal("sand"))
	KIT.sign(mb, Vector3(0, 1.2, 0.351), Vector3.RIGHT, Vector3(0, 0, 1), label, 0.07)
	KIT.sign(mb, Vector3(0.34, 1.05, 0.352), Vector3.RIGHT, Vector3(0, 0, 1), "warn_tri_bolt", 0.14, false)
	mb.pop()
	reg(ctx, xf, Vector3(-0.62, 0, -0.42), Vector3(0.62, 1.68, 0.44))


static func junction_box(mb: MB, xf: Transform3D, w: float, h: float, d: float, label: String = "") -> void:
	mb.push(xf)
	mb.mat(&"painted", pal("grey"))
	mb.box(Vector3(0, 0, d * 0.5), Vector3(w, h, d), 0.012)
	mb.mat(&"painted", pal("grey_l"))
	mb.box(Vector3(0, 0, d + 0.006), Vector3(w - 0.04, h - 0.04, 0.012), 0.006)
	mb.mat(&"metal", pal("steel"))
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			KIT.bolt(mb, Vector3(sx * (w * 0.5 - 0.035), sy * (h * 0.5 - 0.035), d + 0.012), Vector3(0, 0, 1), 0.008, 0.005)
	if label != "":
		KIT.sign(mb, Vector3(0, h * 0.18, d + 0.0125), Vector3.RIGHT, Vector3(0, 0, 1), label, minf(h * 0.32, w * 0.5), false)
	# conduit stubs top/bottom
	mb.mat(&"metal", pal("yellow"))
	mb.cylinder(Vector3(-w * 0.25, h * 0.5, d * 0.5), Vector3(-w * 0.25, h * 0.5 + 0.06, d * 0.5), 0.022, 10, false, true)
	mb.cylinder(Vector3(w * 0.25, -h * 0.5 - 0.06, d * 0.5), Vector3(w * 0.25, -h * 0.5, d * 0.5), 0.022, 10, true, false)
	mb.pop()


static func extinguisher(mb: MB, xf: Transform3D) -> void:
	mb.push(xf)
	mb.mat(&"metal", pal("grey_d"))
	mb.box(Vector3(0, 0.0, 0.01), Vector3(0.18, 0.08, 0.02), 0.004)
	mb.mat(&"painted", pal("red"))
	tank(mb, Transform3D(Basis.IDENTITY, Vector3(0, -0.28, 0.09)), 0.07, 0.48, pal("red"), "")
	mb.mat(&"rubber", pal("black"))
	mb.tube(MB.spline(PackedVector3Array([Vector3(0.02, 0.29, 0.09), Vector3(0.1, 0.28, 0.12), Vector3(0.12, 0.0, 0.13), Vector3(0.1, -0.2, 0.12)]), 4), 0.012, 6)
	mb.pop()


# ============================================================================ airlock
static func suit(mb: MB, ctx: Object, xf: Transform3D, accent: Color) -> void:
	mb.push(xf)
	# hanging frame
	mb.mat(&"metal", pal("grey"))
	mb.box(Vector3(0, 2.05, -0.1), Vector3(0.7, 0.05, 0.05), 0.008)
	mb.box(Vector3(0, 1.85, -0.22), Vector3(0.05, 0.45, 0.05), 0.008)
	var white := pal("white")
	# torso (rounded) + hard upper torso ring
	mb.mat(&"fabric", white)
	mb.push(Transform3D(Basis.from_scale(Vector3(1.0, 1.25, 0.8)), Vector3(0, 1.38, 0)))
	mb.sphere(Vector3.ZERO, 0.24, 14, 10)
	mb.pop()
	mb.mat(&"painted", pal("grey_l"))
	mb.torus_xf(Transform3D(Basis.IDENTITY, Vector3(0, 1.66, 0)), 0.15, 0.03, 16, 6)
	# helmet with gold visor
	mb.mat(&"painted", white)
	mb.sphere(Vector3(0, 1.86, 0.01), 0.17, 16, 12)
	mb.mat(&"metal", pal("brass"))
	mb.push(Transform3D(Basis(Vector3.RIGHT, deg_to_rad(90.0)), Vector3(0, 1.85, 0.06)))
	mb.lathe(PackedVector2Array([Vector2(0.0, 0.135), Vector2(0.09, 0.115), Vector2(0.125, 0.06), Vector2(0.135, 0.0)]), 16, 60.0)
	mb.pop()
	# arms and legs (tubes with joint rings)
	for sx in [-1.0, 1.0]:
		mb.mat(&"fabric", white)
		var arm := MB.spline(PackedVector3Array([Vector3(sx * 0.22, 1.55, 0), Vector3(sx * 0.33, 1.3, 0.02), Vector3(sx * 0.34, 1.05, 0.06), Vector3(sx * 0.3, 0.9, 0.1)]), 4)
		mb.tube(arm, 0.075, 10, true)
		mb.mat(&"painted", accent)
		mb.torus_xf(mb.frame_y(Vector3(sx * 0.33, 1.25, 0.03), Vector3(0, 1, 0)), 0.078, 0.014, 12, 5)
		mb.mat(&"rubber", pal("grey_l"))
		mb.sphere(Vector3(sx * 0.3, 0.86, 0.11), 0.06, 10, 6)
		mb.mat(&"fabric", white)
		var leg := MB.spline(PackedVector3Array([Vector3(sx * 0.11, 1.12, 0), Vector3(sx * 0.13, 0.75, 0.02), Vector3(sx * 0.13, 0.35, 0.0), Vector3(sx * 0.13, 0.12, 0.02)]), 4)
		mb.tube(leg, 0.09, 10, true)
		mb.mat(&"painted", accent)
		mb.torus_xf(mb.frame_y(Vector3(sx * 0.13, 0.7, 0.02), Vector3(0, 1, 0)), 0.092, 0.014, 12, 5)
		mb.mat(&"rubber", pal("darker"))
		mb.box(Vector3(sx * 0.13, 0.06, 0.06), Vector3(0.14, 0.12, 0.3), 0.04)
	# chest control box + backpack
	mb.mat(&"painted", pal("grey_l"))
	mb.box(Vector3(0, 1.32, 0.22), Vector3(0.24, 0.16, 0.08), 0.02)
	mb.push(Transform3D(Basis.IDENTITY, Vector3(0, 1.32, 0.262)))
	controls(mb, 0.18, 0.1, 31, 1.2)
	mb.pop()
	mb.mat(&"painted", pal("grey_l"))
	mb.box(Vector3(0, 1.4, -0.27), Vector3(0.5, 0.7, 0.22), 0.05)
	mb.mat(&"painted", accent)
	mb.box(Vector3(0, 1.66, -0.27), Vector3(0.52, 0.06, 0.23), 0.015)
	mb.mat(&"rubber", pal("rubber"))
	mb.tube(MB.spline(PackedVector3Array([Vector3(0.2, 1.2, -0.17), Vector3(0.26, 1.15, 0.05), Vector3(0.12, 1.25, 0.22)]), 5), 0.018, 6)
	mb.pop()
	reg(ctx, xf, Vector3(-0.42, 0, -0.4), Vector3(0.42, 2.1, 0.3))


## Round outer hatch on a wall (local: wall plane z=0, +z into the room).
static func hatch(mb: MB, c: Vector3, r: float) -> void:
	mb.push(Transform3D(Basis.IDENTITY, c))
	# frame ring with hazard trim
	mb.mat(&"painted", pal("grey_d"))
	mb.push(mb.frame_y(Vector3.ZERO, Vector3(0, 0, 1)))
	mb.lathe(PackedVector2Array([Vector2(r + 0.28, 0.0), Vector2(r + 0.28, 0.06), Vector2(r + 0.22, 0.12), Vector2(r + 0.04, 0.12), Vector2(r, 0.08), Vector2(r, 0.0)]), 40, 30.0)
	mb.mat(&"signs", Color(1, 1, 1))
	var hz := MAT.sign_rect("trim_hazard")
	mb.lathe(PackedVector2Array([Vector2(r + 0.215, 0.1215), Vector2(r + 0.06, 0.1215)]), 40, 10.0, Rect2(0, hz.position.y, 6.0, hz.size.y))
	# door leaf (domed) + wheel
	mb.mat(&"painted", pal("grey_l"))
	mb.lathe(PackedVector2Array([Vector2(0.0, 0.1), Vector2(r * 0.6, 0.085), Vector2(r - 0.02, 0.05), Vector2(r - 0.02, 0.0)]), 40, 25.0)
	mb.mat(&"metal", pal("steel"))
	mb.torus(Vector3(0, 0.2, 0), r * 0.45, 0.022, 28, 8)
	for k in 4:
		var a := TAU * k / 4.0 + 0.4
		mb.cylinder(Vector3(0, 0.2, 0), Vector3(cos(a) * r * 0.45, 0.2, sin(a) * r * 0.45), 0.014, 8, false, false)
	mb.cylinder(Vector3(0, 0.08, 0), Vector3(0, 0.24, 0), 0.05, 12, false, true, 0.008)
	# locking dogs around the rim
	mb.mat(&"metal", pal("dark"))
	for k in 8:
		var a := TAU * k / 8.0
		mb.push(Transform3D(Basis(Vector3.UP, -a), Vector3(cos(a) * (r - 0.03), 0.08, sin(a) * (r - 0.03))))
		mb.box(Vector3(0.0, 0.0, 0.0), Vector3(0.12, 0.05, 0.07), 0.01)
		mb.pop()
	mb.pop()
	# small porthole in the hatch is handled by the caller (window)
	mb.pop()


# ============================================================================ armory
static func weapon_locker(mb: MB, ctx: Object, xf: Transform3D, w: float, seed: int) -> void:
	var h := 2.0
	var d := 0.5
	mb.push(xf)
	mb.mat(&"painted", pal("olive_d"))
	mb.box(Vector3(0, h * 0.5, -d * 0.5), Vector3(w, h, d), 0.02, 16)
	mb.mat(&"painted", pal("darker"))
	mb.box(Vector3(0, h * 0.5, -d * 0.5 + 0.01), Vector3(w - 0.06, h - 0.06, d - 0.04), 0.0, 16)
	# rifles silhouettes inside (dark metal)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var n := int(w / 0.22)
	for i in n:
		var x := -w * 0.5 + (i + 0.5) * w / n
		mb.mat(&"metal", pal("darker"))
		mb.box(Vector3(x, 1.0, -d * 0.55), Vector3(0.05, 1.1, 0.09), 0.01)
		mb.box(Vector3(x, 0.6, -d * 0.48), Vector3(0.06, 0.22, 0.05), 0.01)
		mb.mat(&"painted", pal("olive"))
		mb.box(Vector3(x, 1.25, -d * 0.5), Vector3(0.07, 0.35, 0.07), 0.012)
	# grate doors (cut-out) + frame + handle
	mb.mat(&"grate", pal("grey_d"))
	mb.box(Vector3(0, h * 0.5, 0.0), Vector3(w - 0.04, h - 0.08, 0.006))
	mb.mat(&"painted", pal("olive"))
	mb.box(Vector3(0, h - 0.03, 0.0), Vector3(w, 0.06, 0.04), 0.008)
	mb.box(Vector3(0, 0.03, 0.0), Vector3(w, 0.06, 0.04), 0.008)
	mb.box(Vector3(-w * 0.5 + 0.02, h * 0.5, 0.0), Vector3(0.04, h, 0.04), 0.008)
	mb.box(Vector3(w * 0.5 - 0.02, h * 0.5, 0.0), Vector3(0.04, h, 0.04), 0.008)
	mb.box(Vector3(0, h * 0.5, 0.0), Vector3(0.04, h, 0.04), 0.008)
	mb.mat(&"metal", pal("steel"))
	mb.box(Vector3(0.06, 1.05, 0.03), Vector3(0.025, 0.2, 0.03), 0.006)
	mb.mat(&"led", Color(1, 0.1, 0.05))
	mb.box(Vector3(-0.06, 1.15, 0.025), Vector3(0.02, 0.02, 0.01), 0.003)
	mb.pop()
	reg(ctx, xf, Vector3(-w * 0.5, 0, -d), Vector3(w * 0.5, h, 0.04))


## Weapon pedestal / cradle. Top cradle at local y ~ 1.08 (blaster centre ~1.12).
static func pedestal(mb: MB, ctx: Object, xf: Transform3D) -> void:
	mb.push(xf)
	mb.mat(&"painted", pal("dark"))
	mb.box(Vector3(0, 0.04, 0), Vector3(0.7, 0.08, 0.6), 0.02)
	var prof := PackedVector2Array([Vector2(0.0, 0.08), Vector2(0.2, 0.08), Vector2(0.16, 0.2), Vector2(0.11, 0.9), Vector2(0.2, 1.0), Vector2(0.2, 1.04), Vector2(0.0, 1.04)])
	mb.mat(&"painted", pal("grey_l"))
	mb.lathe(prof, 6, 25.0, Rect2(), 0.0, TAU, PI / 6.0)
	# cradle arms
	mb.mat(&"metal", pal("steel"))
	for sz in [-0.12, 0.12]:
		mb.box(Vector3(0, 1.07, sz), Vector3(0.1, 0.05, 0.03), 0.008)
	mb.mat(&"rubber", pal("black"))
	for sz in [-0.12, 0.12]:
		mb.box(Vector3(0, 1.1, sz), Vector3(0.08, 0.012, 0.034), 0.004)
	# glowing ring + labels
	mb.mat(&"led", Color(0.3, 0.85, 1.0))
	mb.torus(Vector3(0, 1.02, 0), 0.19, 0.008, 24, 5)
	mb.mat(&"led", Color(0.3, 0.85, 1.0))
	mb.torus(Vector3(0, 0.085, 0), 0.24, 0.008, 24, 5)
	KIT.sign(mb, Vector3(0, 0.6, 0.142), Vector3.RIGHT, Vector3(0, 0, 1), "lbl_blaster", 0.05)
	mb.pop()
	reg(ctx, xf, Vector3(-0.35, 0, -0.3), Vector3(0.35, 1.04, 0.3))


static func workbench(mb: MB, ctx: Object, xf: Transform3D, w: float) -> void:
	var d := 0.7
	var h := 0.92
	mb.push(xf)
	mb.mat(&"metal", pal("grey"))
	for sx in [-w * 0.5 + 0.05, w * 0.5 - 0.05]:
		for sz in [-d * 0.5 + 0.05, d * 0.5 - 0.05]:
			mb.box(Vector3(sx, h * 0.5, sz), Vector3(0.05, h, 0.05), 0.006)
	mb.mat(&"metal", pal("grey_d"))
	mb.box(Vector3(0, h - 0.02, 0), Vector3(w, 0.05, d), 0.01)
	mb.box(Vector3(0, 0.25, 0), Vector3(w - 0.1, 0.03, d - 0.1), 0.006)
	mb.mat(&"painted", pal("olive"))
	mb.box(Vector3(-w * 0.3, h + 0.08, -d * 0.2), Vector3(0.4, 0.16, 0.25), 0.015)
	mb.mat(&"metal", pal("steel"))
	mb.box(Vector3(w * 0.2, h + 0.03, 0.05), Vector3(0.3, 0.02, 0.06), 0.004)
	mb.cylinder(Vector3(w * 0.1, h + 0.012, 0.15), Vector3(w * 0.3, h + 0.012, 0.18), 0.01, 8, true, true)
	# pegboard behind
	mb.mat(&"painted", pal("olive_d"))
	mb.box(Vector3(0, h + 0.55, -d * 0.5 + 0.01), Vector3(w, 0.9, 0.02), 0.006)
	mb.mat(&"metal", pal("steel"))
	for k in 5:
		mb.box(Vector3(-w * 0.4 + k * w * 0.2, h + 0.6, -d * 0.5 + 0.04), Vector3(0.03, 0.22, 0.02), 0.005)
	mb.pop()
	reg(ctx, xf, Vector3(-w * 0.5, 0, -d * 0.5), Vector3(w * 0.5, h, d * 0.5))


# ============================================================================ lights
## Rotating beacon fixture (dome on a base) mounted under the ceiling at pos.
static func beacon_fixture(mb: MB, ctx: Object, zone: String, pos: Vector3) -> void:
	mb.mat(&"metal", pal("grey_d"))
	mb.cylinder(pos + Vector3(0, 0.0, 0), pos + Vector3(0, -0.06, 0), 0.085, 12, true, true, 0.006)
	mb.mat(&"beacon", Color(1, 1, 1))
	mb.push(Transform3D(Basis(Vector3.RIGHT, PI), pos + Vector3(0, -0.06, 0)))
	mb.lathe(PackedVector2Array([Vector2(0.07, 0.0), Vector2(0.07, 0.07), Vector2(0.05, 0.12), Vector2(0.0, 0.135)]), 14, 50.0)
	mb.pop()
	mb.mat(&"metal", pal("grey"))
	for k in 4:
		var a := TAU * k / 4.0
		mb.beam(pos + Vector3(cos(a) * 0.07, -0.06, sin(a) * 0.07), pos + Vector3(cos(a) * 0.04, -0.18, sin(a) * 0.04), 0.008, 0.008)
	ctx.add_beacon(zone, pos + Vector3(0, -0.13, 0))
