extends RefCounted
## ============================================================================
##  Device scenes placed in the ship (contract §4.4):
##    scenes/props/consoles/console_nav.tscn      group "console_nav"
##    scenes/props/consoles/console_scanner.tscn  group "console_scanner"
##    scenes/props/consoles/panel_airlock.tscn    group "panel_airlock"
##    scenes/props/breaker/breaker_panel.tscn     group "breaker_panel"
##  Local frame: origin on the floor (wall devices: on the wall face), the
##  operator side / screen faces +Z.
## ============================================================================

const MB := preload("res://tools/asset_builder/lib/mesh_builder.gd")
const MAT := preload("res://tools/asset_builder/lib/materials.gd")
const KIT := preload("res://tools/asset_builder/ship/kit.gd")
const F := preload("res://tools/asset_builder/ship/furniture.gd")
const AO := preload("res://tools/asset_builder/lib/ao_baker.gd")

const OUT_MESH := "res://assets/models/generated/devices/"
const OUT_MAT := "res://materials/props/"
const SCREEN_SHADER := "res://shaders/props/console_screen.gdshader"
const CONSOLE_SCRIPT := "res://scripts/props/ship_console.gd"
const BREAKER_SCRIPT := "res://scripts/props/ship_breaker_panel.gd"
const SCREEN_ASPECT := 1.28


static func pal(n: String) -> Color:
	return KIT.pal(n)


static func build(tree: SceneTree, opts: Dictionary) -> bool:
	var mats := MAT.ship()
	for d in [OUT_MESH, OUT_MAT, "res://scenes/props/consoles", "res://scenes/props/breaker"]:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(d))
	var ok := true
	ok = await _console(tree, opts, mats, "console_nav", "nav", "ВЫПОЛНЯЕТСЯ", Color(0.4, 1.0, 0.65), false) and ok
	ok = await _console(tree, opts, mats, "console_scanner", "scanner", "КАЛИБРОВКА", Color(0.45, 0.9, 1.0), true) and ok
	ok = await _console(tree, opts, mats, "panel_airlock", "airlock", "ПРОВЕРКА", Color(0.5, 1.0, 0.75), false) and ok
	ok = await _breaker(tree, opts, mats) and ok
	print("[devices] %s" % ("OK" if ok else "FAILED"))
	return ok


# ---------------------------------------------------------------------------- shared
static func _save_mesh(mb: MB, mats: Dictionary, name: String) -> ArrayMesh:
	var mesh := mb.commit(mats)
	mesh.resource_name = name
	var path := OUT_MESH + name + ".res"
	ResourceSaver.save(mesh, path, ResourceSaver.FLAG_COMPRESS)
	return ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE)


static func _save_res(r: Resource, path: String) -> Resource:
	ResourceSaver.save(r, path)
	return ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE)


static func _mi(root: Node, parent: Node, name: String, mesh: Mesh, xf: Transform3D = Transform3D.IDENTITY) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = name
	mi.mesh = mesh
	mi.transform = xf
	parent.add_child(mi)
	mi.owner = root
	return mi


static func _save_scene(root: Node, path: String) -> bool:
	var ps := PackedScene.new()
	var err := ps.pack(root)
	root.free()
	if err != OK or ResourceSaver.save(ps, path) != OK:
		push_error("[devices] cannot save " + path)
		return false
	print("  saved " + path)
	return true


static func _screen_material(name: String, slot: String, tint: Color, sweep: bool) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(SCREEN_SHADER)
	m.set_shader_parameter(&"screen_tex", load(MAT.PTEX + "screens_atlas.png"))
	var r := MAT.screen_rect(slot)
	m.set_shader_parameter(&"slot_rect", Vector4(r.position.x, r.position.y, r.end.x, r.end.y))
	var dg: Array = MAT.screens_json()["digits"]["rect"]
	m.set_shader_parameter(&"digits_rect", Vector4(dg[0], dg[1], dg[2], dg[3]))
	m.set_shader_parameter(&"tint", tint)
	m.set_shader_parameter(&"sweep", 1.0 if sweep else 0.0)
	m.set_shader_parameter(&"screen_aspect", SCREEN_ASPECT)
	return _save_res(m, OUT_MAT + "screen_" + name + ".tres") as ShaderMaterial


static func _word_rects() -> Dictionary:
	var out := {}
	var words: Dictionary = MAT.screens_json()["words"]
	for w: String in words:
		var a: Array = words[w]
		out[w] = Vector4(a[0], a[1], a[2], a[3])
	return out


static func _led_mesh(mats: Dictionary, name: String, pts: Array, size: Vector3, color: Color) -> ArrayMesh:
	var mb := MB.new()
	mb.mat(&"led", color)
	for p: Vector3 in pts:
		mb.box(p, size, minf(size.x, size.y) * 0.25)
	return _save_mesh(mb, mats, name)


static func _bake(tree: SceneTree, opts: Dictionary, mb: MB) -> void:
	if opts.get("ao", true):
		await AO.bake(tree, mb, {"rays": 12, "max_dist": 0.35, "skip_slots": MAT.EMISSIVE_SLOTS, "non_occluders": MAT.NON_OCCLUDERS})


## Side profile (z, y) extruded across the width (x in [-w/2, w/2]).
static func _profile_body(mb: MB, prof: PackedVector2Array, w: float, bevel: float) -> void:
	mb.push(Transform3D(Basis(Vector3(0, 0, 1), Vector3.UP, Vector3(-1, 0, 0)), Vector3(w * 0.5, 0, 0)))
	mb.extrude(prof, 0.0, w, bevel, 25.0)
	mb.pop()


# ---------------------------------------------------------------------------- consoles
static func _console(tree: SceneTree, opts: Dictionary, mats: Dictionary, name: String, slot: String, progress_word: String,
		tint: Color, sweep: bool) -> bool:
	var mb := MB.new()
	var screen_c: Vector3
	var screen_up: Vector3
	var screen_w: float
	var led_pos: Vector3
	if name == "console_nav":
		var w := 0.86
		mb.mat(&"painted", pal("darker"))
		mb.box(Vector3(0, 0.04, -0.02), Vector3(w + 0.1, 0.08, 0.66), 0.015)
		mb.mat(&"painted", pal("grey_l"))
		_profile_body(mb, PackedVector2Array([Vector2(0.22, 0.08), Vector2(0.27, 0.84), Vector2(0.4, 0.92), Vector2(0.4, 0.97),
			Vector2(0.06, 1.04), Vector2(-0.06, 1.05), Vector2(-0.3, 1.05), Vector2(-0.3, 0.08)]), w, 0.012)
		mb.mat(&"painted", pal("navy"))
		mb.box(Vector3(0, 0.5, 0.245), Vector3(w - 0.12, 0.5, 0.02), 0.01)
		KIT.sign(mb, Vector3(0, 0.72, 0.258), Vector3.RIGHT, Vector3(0, 0, 1), "lbl_nav", 0.07)
		# sloped keyboard shelf
		var a := Vector3(0, 0.97, 0.4)
		var b := Vector3(0, 1.04, 0.06)
		var up := (b - a).normalized()
		var n := Vector3.RIGHT.cross(up).normalized()
		if n.y < 0.0:
			n = -n
		F.keyboard(mb, Transform3D(Basis(Vector3.RIGHT, -n.cross(Vector3.RIGHT).normalized(), n), (a + b) * 0.5 + n * 0.004 + Vector3(-0.08, 0, 0)), 0.46, 0.17)
		mb.push(Transform3D(Basis(Vector3.RIGHT, up, n), (a + b) * 0.5 + Vector3(0.33, 0, 0) + n * 0.004))
		F.controls(mb, 0.14, 0.26, 7, 1.1)
		mb.pop()
		mb.mat(&"rubber", pal("black"))
		mb.sphere(Vector3(0.3, 1.01, 0.33), 0.025, 10, 6)
		# screen housing tilted back
		var hc := Vector3(0, 1.36, -0.13)
		var tilt := Basis(Vector3.RIGHT, deg_to_rad(-14.0))
		mb.push(Transform3D(tilt, hc))
		mb.mat(&"painted", pal("grey_l"))
		mb.box(Vector3(0, 0, -0.04), Vector3(0.7, 0.54, 0.14), 0.03)
		mb.mat(&"painted", pal("darker"))
		mb.box(Vector3(0, 0, 0.035), Vector3(0.6, 0.47, 0.012), 0.008)
		mb.mat(&"metal", pal("steel"))
		for sx in [-1.0, 1.0]:
			mb.cylinder(Vector3(sx * 0.36, -0.2, -0.02), Vector3(sx * 0.36, 0.2, -0.02), 0.016, 8, true, true)
			for sy in [-0.2, 0.2]:
				mb.box(Vector3(sx * 0.35, sy, -0.02), Vector3(0.03, 0.03, 0.05), 0.006)
		mb.pop()
		mb.mat(&"metal", pal("grey"))
		mb.box(Vector3(0, 1.07, -0.16), Vector3(0.16, 0.1, 0.1), 0.02)
		screen_c = hc + tilt * Vector3(0, 0, 0.042)
		screen_up = tilt * Vector3.UP
		screen_w = 0.56
		led_pos = hc + tilt * Vector3(0.3, 0.24, 0.035)
	elif name == "console_scanner":
		var w := 1.1
		mb.mat(&"painted", pal("darker"))
		mb.box(Vector3(0, 0.04, -0.02), Vector3(w + 0.08, 0.08, 0.8), 0.015)
		mb.mat(&"painted", pal("bluegrey"))
		_profile_body(mb, PackedVector2Array([Vector2(0.25, 0.08), Vector2(0.29, 0.82), Vector2(0.42, 0.9), Vector2(0.42, 0.95),
			Vector2(0.1, 1.02), Vector2(-0.05, 1.04), Vector2(-0.38, 1.04), Vector2(-0.38, 0.08)]), w, 0.012)
		var a := Vector3(0, 0.95, 0.42)
		var b := Vector3(0, 1.02, 0.1)
		var up := (b - a).normalized()
		var n := Vector3.RIGHT.cross(up).normalized()
		if n.y < 0.0:
			n = -n
		mb.push(Transform3D(Basis(Vector3.RIGHT, up, n), (a + b) * 0.5 + n * 0.004))
		mb.mat(&"painted", pal("dark"))
		mb.box(Vector3(0, 0, 0.004), Vector3(w - 0.1, (b - a).length() - 0.04, 0.008), 0.004)
		mb.push(Transform3D(Basis.IDENTITY, Vector3(-0.28, 0, 0.008)))
		F.controls(mb, 0.4, 0.22, 17, 1.1)
		mb.pop()
		# calibration knobs
		for k in 3:
			var kx := 0.12 + k * 0.13
			mb.mat(&"metal", pal("steel"))
			mb.cylinder(Vector3(kx, 0.0, 0.008), Vector3(kx, 0.0, 0.03), 0.032, 14, false, true, 0.004)
			mb.mat(&"rubber", pal("black"))
			mb.cylinder(Vector3(kx, 0.0, 0.03), Vector3(kx, 0.0, 0.06), 0.026, 12, false, true, 0.006)
			mb.mat(&"painted", pal("white"))
			mb.box(Vector3(kx, 0.018, 0.061), Vector3(0.005, 0.016, 0.002))
		mb.pop()
		KIT.sign(mb, Vector3(0, 0.62, 0.274), Vector3.RIGHT, Vector3(0, 0, 1), "lbl_scanner", 0.07)
		mb.mat(&"painted", pal("navy"))
		mb.box(Vector3(0, 0.36, 0.262), Vector3(w - 0.2, 0.3, 0.02), 0.01)
		# tall rear unit with the radar screen and a secondary data screen
		var hc := Vector3(0, 1.42, -0.2)
		var tilt := Basis(Vector3.RIGHT, deg_to_rad(-10.0))
		mb.push(Transform3D(tilt, hc))
		mb.mat(&"painted", pal("bluegrey"))
		mb.box(Vector3(0, 0, -0.06), Vector3(w, 0.76, 0.2), 0.03)
		mb.mat(&"painted", pal("darker"))
		mb.box(Vector3(-0.16, 0, 0.045), Vector3(0.68, 0.53, 0.012), 0.008)
		mb.pop()
		KIT.screen_unit(mb, hc + tilt * Vector3(0.38, 0.12, 0.04), tilt * Vector3.RIGHT, tilt * Vector3.UP, 0.24, 0.15, "data2", Color(0.45, 0.9, 1.0), 0.02)
		mb.push(Transform3D(tilt, hc + tilt * Vector3(0.38, -0.16, 0.04)))
		F.controls(mb, 0.22, 0.2, 23, 1.0)
		mb.pop()
		# sensor head on top
		mb.mat(&"metal", pal("steel"))
		mb.cylinder(Vector3(0.3, 1.8, -0.25), Vector3(0.3, 1.98, -0.25), 0.02, 8, false, true)
		mb.mat(&"painted", pal("white"))
		mb.sphere(Vector3(0.3, 2.02, -0.25), 0.06, 12, 8)
		screen_c = hc + tilt * Vector3(-0.16, 0, 0.052)
		screen_up = tilt * Vector3.UP
		screen_w = 0.6
		led_pos = hc + tilt * Vector3(-0.5, 0.33, 0.05)
	else:
		# wall-mounted airlock pressure panel (origin on the wall face, at floor level)
		mb.mat(&"painted", pal("grey_l"))
		mb.box(Vector3(0, 1.3, 0.055), Vector3(0.62, 0.84, 0.11), 0.03)
		mb.mat(&"signs", Color(1, 1, 1))
		var hz := MAT.sign_rect("trim_hazard")
		mb.trim_quad(Vector3(-0.31, 1.735, 0.111), Vector3(0.31, 1.735, 0.111), Vector3.UP, 0.03, hz, 0.5)
		mb.trim_quad(Vector3(-0.31, 0.865, 0.111), Vector3(0.31, 0.865, 0.111), Vector3.UP, 0.03, hz, 0.5)
		mb.mat(&"painted", pal("darker"))
		mb.box(Vector3(0, 1.45, 0.112), Vector3(0.44, 0.36, 0.008), 0.005)
		KIT.sign(mb, Vector3(0, 1.68, 0.111), Vector3.RIGHT, Vector3(0, 0, 1), "lbl_pressure", 0.045, false)
		# big buttons + pressure dial
		for bt in [[-0.15, pal("green")], [0.0, pal("red")]]:
			mb.mat(&"metal", pal("steel"))
			mb.cylinder(Vector3(bt[0], 1.08, 0.11), Vector3(bt[0], 1.08, 0.125), 0.05, 16, false, true, 0.004)
			mb.mat(&"painted", bt[1])
			mb.cylinder(Vector3(bt[0], 1.08, 0.125), Vector3(bt[0], 1.08, 0.16), 0.036, 16, false, true, 0.01)
		mb.mat(&"metal", pal("steel"))
		mb.cylinder(Vector3(0.18, 1.08, 0.11), Vector3(0.18, 1.08, 0.13), 0.075, 20, false, true, 0.006)
		mb.mat(&"signs", Color(1, 1, 1))
		mb.atlas_quad(Vector3(0.18, 1.08, 0.1305), Vector3.RIGHT, Vector3.UP, 0.13, 0.13, MAT.sign_rect("gauge_pressure"))
		mb.mat(&"painted", pal("red"))
		mb.beam(Vector3(0.18, 1.08, 0.133), Vector3(0.21, 1.13, 0.133), 0.006, 0.002)
		# conduit to the ceiling
		mb.mat(&"metal", pal("grey"))
		mb.cylinder(Vector3(0.22, 1.72, 0.05), Vector3(0.22, 2.75, 0.05), 0.022, 10, false, false)
		for y in [1.95, 2.4]:
			mb.box(Vector3(0.22, y, 0.03), Vector3(0.07, 0.025, 0.06), 0.004)
		screen_c = Vector3(0, 1.45, 0.1165)
		screen_up = Vector3.UP
		screen_w = 0.38
		led_pos = Vector3(-0.24, 1.66, 0.112)
	await _bake(tree, opts, mb)
	var body := _save_mesh(mb, mats, name + "_body")
	# screen quad (own material so every instance can animate it)
	var smat := _screen_material(name, slot, tint, sweep)
	var smb := MB.new()
	smb.mat(&"screen_dev", Color(1, 1, 1))
	smb.screen_quad(screen_c, Vector3.RIGHT, screen_up, screen_w, screen_w / SCREEN_ASPECT, Rect2(0, 0, 1, 1))
	var screen := _save_mesh(smb, {&"screen_dev": smat}, name + "_screen")
	var led := _led_mesh(mats, name + "_led", [led_pos], Vector3(0.022, 0.022, 0.012), Color(0.2, 1.0, 0.35))
	var root := Node3D.new()
	root.name = name.to_pascal_case()
	root.set_script(load(CONSOLE_SCRIPT))
	root.add_to_group(StringName(name), true)
	root.set(&"progress_word", progress_word)
	root.set(&"word_rects", _word_rects())
	_mi(root, root, "Body", body)
	_mi(root, root, "Screen", screen)
	_mi(root, root, "StatusLed", led)
	var lp := Marker3D.new()
	lp.name = "ScreenCenter"
	lp.position = screen_c
	root.add_child(lp)
	lp.owner = root
	return _save_scene(root, "res://scenes/props/consoles/" + name + ".tscn")


# ---------------------------------------------------------------------------- breaker panel
static func _breaker(tree: SceneTree, opts: Dictionary, mats: Dictionary) -> bool:
	var mb := MB.new()
	var w := 1.3
	var y0 := 0.35
	var y1 := 2.05
	var d := 0.28
	# cabinet shell (open front)
	mb.mat(&"painted", pal("grey"))
	mb.box_from_to(Vector3(-w * 0.5, y0, 0.0), Vector3(w * 0.5, y0 + 0.04, d), 0.01)
	mb.box_from_to(Vector3(-w * 0.5, y1 - 0.04, 0.0), Vector3(w * 0.5, y1, d), 0.01)
	mb.box_from_to(Vector3(-w * 0.5, y0, 0.0), Vector3(-w * 0.5 + 0.04, y1, d), 0.01)
	mb.box_from_to(Vector3(w * 0.5 - 0.04, y0, 0.0), Vector3(w * 0.5, y1, d), 0.01)
	mb.mat(&"painted", pal("grey_d"))
	mb.box_from_to(Vector3(-w * 0.5 + 0.04, y0 + 0.04, 0.0), Vector3(w * 0.5 - 0.04, y1 - 0.04, 0.03))
	# front lip frame with hazard stripes
	mb.mat(&"painted", pal("grey_l"))
	mb.box_from_to(Vector3(-w * 0.5 - 0.02, y0 - 0.02, d), Vector3(w * 0.5 + 0.02, y0 + 0.05, d + 0.025), 0.008)
	mb.box_from_to(Vector3(-w * 0.5 - 0.02, y1 - 0.05, d), Vector3(w * 0.5 + 0.02, y1 + 0.02, d + 0.025), 0.008)
	mb.box_from_to(Vector3(-w * 0.5 - 0.02, y0 + 0.05, d), Vector3(-w * 0.5 + 0.05, y1 - 0.05, d + 0.025), 0.008)
	mb.box_from_to(Vector3(w * 0.5 - 0.05, y0 + 0.05, d), Vector3(w * 0.5 + 0.02, y1 - 0.05, d + 0.025), 0.008)
	mb.mat(&"signs", Color(1, 1, 1))
	var hz := MAT.sign_rect("trim_hazard")
	mb.trim_quad(Vector3(-w * 0.5, y1 - 0.015, d + 0.026), Vector3(w * 0.5, y1 - 0.015, d + 0.026), Vector3.UP, 0.05, hz, 0.6)
	mb.trim_quad(Vector3(-w * 0.5, y0 + 0.015, d + 0.026), Vector3(w * 0.5, y0 + 0.015, d + 0.026), Vector3.UP, 0.05, hz, 0.6)
	# open door hinged on the left, swung out 110 deg
	mb.push(Transform3D(Basis(Vector3.UP, deg_to_rad(-110.0)), Vector3(-w * 0.5 - 0.02, 0, d + 0.02)))
	mb.mat(&"painted", pal("grey"))
	mb.box_from_to(Vector3(0.0, y0, -0.02), Vector3(w * 0.5, y1, 0.0), 0.01)
	KIT.sign(mb, Vector3(w * 0.25, 1.55, 0.001), Vector3.RIGHT, Vector3(0, 0, 1), "warn_voltage", 0.3)
	KIT.sign(mb, Vector3(w * 0.25, 1.1, 0.001), Vector3.RIGHT, Vector3(0, 0, 1), "lbl_panel", 0.07)
	mb.mat(&"metal", pal("steel"))
	mb.box(Vector3(w * 0.45, 1.2, 0.02), Vector3(0.025, 0.18, 0.03), 0.006)
	mb.pop()
	KIT.sign(mb, Vector3(0, y1 + 0.12, 0.003), Vector3.RIGHT, Vector3(0, 0, 1), "lbl_main_switch", 0.09)
	# gauges (needles are separate nodes)
	var gauges := [[Vector3(-0.42, 1.8, 0.04), "gauge_volt"], [Vector3(-0.13, 1.8, 0.04), "gauge_amp"]]
	for g: Array in gauges:
		var c: Vector3 = g[0]
		mb.mat(&"metal", pal("steel"))
		mb.cylinder(c, c + Vector3(0, 0, 0.03), 0.115, 24, false, true, 0.006)
		mb.mat(&"signs", Color(1, 1, 1))
		mb.atlas_quad(c + Vector3(0, 0, 0.0305), Vector3.RIGHT, Vector3.UP, 0.19, 0.19, MAT.sign_rect(g[1]))
		mb.mat(&"glass", Color(1, 1, 1))
		mb.cylinder(c + Vector3(0, 0, 0.03), c + Vector3(0, 0, 0.045), 0.1, 24, false, true)
	# small breakers: bases + labels (toggles are separate nodes)
	var bpos := []
	for row in 2:
		for i in 4:
			bpos.append(Vector3(-0.5 + i * 0.12, 1.38 - row * 0.3, 0.03))
	for p: Vector3 in bpos:
		mb.mat(&"painted", pal("darker"))
		mb.box(p + Vector3(0, 0, 0.03), Vector3(0.09, 0.16, 0.06), 0.008)
		mb.mat(&"painted", pal("white"))
		mb.box(p + Vector3(0, 0.1, 0.004), Vector3(0.08, 0.03, 0.008), 0.003)
	mb.mat(&"metal", pal("copper"))
	mb.box(Vector3(-0.32, 1.6, 0.04), Vector3(0.5, 0.025, 0.02), 0.004)
	mb.box(Vector3(-0.32, 0.92, 0.04), Vector3(0.5, 0.025, 0.02), 0.004)
	# knife switch base: insulating slate with copper jaws (top) and hinge (bottom)
	var kx := 0.36
	mb.mat(&"painted", pal("sand"))
	mb.box(Vector3(kx, 1.27, 0.05), Vector3(0.34, 0.86, 0.04), 0.01)
	mb.mat(&"metal", pal("copper"))
	for sx in [-0.06, 0.06]:
		for jx in [-0.016, 0.016]:
			mb.box(Vector3(kx + sx + jx, 1.56, 0.11), Vector3(0.008, 0.1, 0.07), 0.002)
		mb.box(Vector3(kx + sx, 1.52, 0.09), Vector3(0.05, 0.03, 0.04), 0.004)
		mb.box(Vector3(kx + sx, 1.02, 0.1), Vector3(0.05, 0.06, 0.06), 0.006)
		mb.cylinder(Vector3(kx + sx, 1.68, 0.07), Vector3(kx + sx, 2.0, 0.07), 0.012, 8, false, false)
	mb.mat(&"metal", pal("steel"))
	mb.cylinder(Vector3(kx - 0.1, 1.02, 0.11), Vector3(kx + 0.1, 1.02, 0.11), 0.01, 8, true, true)
	KIT.sign(mb, Vector3(kx, 1.75, 0.071), Vector3.RIGHT, Vector3(0, 0, 1), "lbl_on", 0.05, false)
	KIT.sign(mb, Vector3(kx, 0.9, 0.071), Vector3.RIGHT, Vector3(0, 0, 1), "lbl_off", 0.05, false)
	# cable conduits from the top + heavy cables
	mb.mat(&"metal", pal("grey"))
	for cx in [-0.4, -0.1, 0.36]:
		mb.cylinder(Vector3(cx, y1, 0.12), Vector3(cx, 2.9, 0.12), 0.03, 10, false, false)
	KIT.cable_bundle(mb, Vector3(-0.5, 0.45, 0.06), Vector3(0.0, 0.45, 0.06), 4, 0.04, 0.02, 5, [pal("black"), pal("red"), pal("blue")])
	await _bake(tree, opts, mb)
	var body := _save_mesh(mb, mats, "breaker_body")
	# lever (pivot at the hinge, blades point +Y when ON)
	var lb := MB.new()
	lb.mat(&"metal", pal("copper"))
	for sx in [-0.06, 0.06]:
		lb.box(Vector3(sx, 0.27, 0.0), Vector3(0.012, 0.56, 0.035), 0.003)
	lb.mat(&"metal", pal("steel"))
	lb.box(Vector3(0, 0.48, 0.0), Vector3(0.16, 0.03, 0.03), 0.006)
	lb.cylinder(Vector3(0, 0.48, 0.0), Vector3(0, 0.48, 0.09), 0.012, 8, false, false)
	lb.mat(&"painted", pal("red"))
	lb.cylinder(Vector3(0, 0.48, 0.09), Vector3(0, 0.48, 0.2), 0.024, 12, true, true, 0.008)
	lb.mat(&"rubber", pal("black"))
	lb.cylinder(Vector3(0, 0.48, 0.2), Vector3(0, 0.48, 0.215), 0.026, 12, false, true, 0.006)
	var lever_mesh := _save_mesh(lb, mats, "breaker_lever")
	# small breaker toggle
	var tb := MB.new()
	tb.mat(&"painted", pal("black"))
	tb.box(Vector3(0, 0.0, 0.03), Vector3(0.03, 0.025, 0.06), 0.006)
	tb.mat(&"painted", pal("white"))
	tb.box(Vector3(0, 0.0, 0.061), Vector3(0.026, 0.02, 0.004), 0.002)
	var toggle_mesh := _save_mesh(tb, mats, "breaker_toggle")
	var nb := MB.new()
	nb.mat(&"painted", pal("red"))
	nb.box(Vector3(0, 0.04, 0.0), Vector3(0.005, 0.085, 0.002))
	nb.mat(&"metal", pal("dark"))
	nb.cylinder(Vector3(0, 0, -0.002), Vector3(0, 0, 0.004), 0.008, 10, false, true)
	var needle_mesh := _save_mesh(nb, mats, "breaker_needle")
	var fault := _led_mesh(mats, "breaker_fault_leds", [Vector3(0.12, 1.92, 0.035), Vector3(0.17, 1.92, 0.035), Vector3(0.22, 1.92, 0.035), Vector3(0.27, 1.92, 0.035)],
		Vector3(0.026, 0.026, 0.014), Color(1.0, 0.08, 0.04))
	var okl := _led_mesh(mats, "breaker_ok_leds", [Vector3(0.12, 1.72, 0.035), Vector3(0.17, 1.72, 0.035)], Vector3(0.026, 0.026, 0.014), Color(0.2, 1.0, 0.3))
	var root := Node3D.new()
	root.name = "BreakerPanel"
	root.set_script(load(BREAKER_SCRIPT))
	root.add_to_group(&"breaker_panel", true)
	_mi(root, root, "Body", body)
	var lever := Node3D.new()
	lever.name = "Lever"
	lever.position = Vector3(kx, 1.02, 0.11)
	lever.rotation_degrees = Vector3(72.0, 0, 0)
	root.add_child(lever)
	lever.owner = root
	_mi(root, lever, "LeverMesh", lever_mesh)
	var brs := Node3D.new()
	brs.name = "Breakers"
	root.add_child(brs)
	brs.owner = root
	for i in bpos.size():
		var piv := Node3D.new()
		piv.name = "B%d" % i
		piv.position = bpos[i] + Vector3(0, 0, 0.06)
		piv.rotation_degrees = Vector3(-28.0, 0, 0)
		brs.add_child(piv)
		piv.owner = root
		_mi(root, piv, "Toggle", toggle_mesh)
	var names := ["NeedleVolt", "NeedleAmp"]
	for i in 2:
		var nd := Node3D.new()
		nd.name = names[i]
		nd.position = (gauges[i][0] as Vector3) + Vector3(0, -0.02, 0.034)
		nd.rotation_degrees = Vector3(0, 0, 60.0)
		root.add_child(nd)
		nd.owner = root
		_mi(root, nd, "Mesh", needle_mesh)
	_mi(root, root, "FaultLeds", fault)
	_mi(root, root, "OkLeds", okl)
	var sp := Marker3D.new()
	sp.name = "SparkPoint"
	sp.position = Vector3(kx, 1.56, 0.16)
	root.add_child(sp)
	sp.owner = root
	return _save_scene(root, "res://scenes/props/breaker/breaker_panel.tscn")
