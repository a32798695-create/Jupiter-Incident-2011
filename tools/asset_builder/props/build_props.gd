## Props builder: space food (tube, ration tray, energy bar, juice pouch) and the blaster.
## Run through build_all.gd (--only=props). Outputs:
##   assets/models/generated/props/*.res, materials/props/*.tres,
##   scenes/props/food/{food_tube,food_ration,food_bar,food_juice}.tscn,
##   scenes/props/weapons/blaster.tscn
## Contract: docs §4.4 (origin = centre, label faces +Z, MouthPoint, set_bites 0..3;
## blaster ~0.5 m, barrel -Z, Muzzle / Grip / EnergyCell, set_glow / set_heat / play_muzzle_flash).

const MB := preload("res://tools/asset_builder/lib/mesh_builder.gd")
const MAT := preload("res://tools/asset_builder/lib/materials.gd")
const AO := preload("res://tools/asset_builder/lib/ao_baker.gd")

const OUT_MESH := "res://assets/models/generated/props/"
const OUT_MAT := "res://materials/props/"
const PTEX := "res://assets/textures/props/"
const VTEX := "res://assets/textures/vfx/"
const FOOD_SCRIPT := "res://scripts/props/ship_food.gd"
const BLASTER_SCRIPT := "res://scripts/props/ship_blaster.gd"
const FX_SHADER := "res://shaders/props/blaster_fx.gdshader"

const ALU := Color(0.8, 0.81, 0.83)
const FOIL := Color(0.78, 0.72, 0.52)
## Rest pose (pickup on a surface): label (+Z) up.
const REST_LABEL_UP := Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0))
## Rest pose for the tube: axis (+Y) -> +X, label (+Z) -> up.
const REST_TUBE := Basis(Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0))


static func build(tree: SceneTree, opts: Dictionary) -> bool:
	for d in [OUT_MESH, OUT_MAT, "res://scenes/props/food", "res://scenes/props/weapons"]:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(d))
	var mats := _materials()
	var ok := true
	ok = _food_tube(mats) and ok
	ok = _food_ration(mats) and ok
	ok = _food_bar(mats) and ok
	ok = _food_juice(mats) and ok
	ok = await _blaster(tree, opts, mats) and ok
	print("[props] %s" % ("OK" if ok else "FAILED"))
	return ok


# ---------------------------------------------------------------------------- shared
static func _materials() -> Dictionary:
	var d: Dictionary = MAT.ship().duplicate()
	var atlas := ORMMaterial3D.new()
	atlas.albedo_texture = load(PTEX + "props_atlas_albedo.png")
	atlas.orm_texture = load(PTEX + "props_atlas_orm.png")
	atlas.normal_enabled = true
	atlas.normal_texture = load(PTEX + "props_atlas_normal.png")
	atlas.vertex_color_use_as_albedo = true
	atlas.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	d[&"prop_atlas"] = _save_res(atlas, OUT_MAT + "prop_atlas.tres")
	var dec := ORMMaterial3D.new()
	dec.albedo_texture = atlas.albedo_texture
	dec.orm_texture = atlas.orm_texture
	dec.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	dec.alpha_scissor_threshold = 0.4
	dec.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	d[&"prop_decal"] = _save_res(dec, OUT_MAT + "prop_decal.tres")
	var coil := ShaderMaterial.new()
	coil.shader = load(FX_SHADER)
	coil.set_shader_parameter(&"mode", 0)
	d[&"blaster_coil"] = _save_res(coil, OUT_MAT + "blaster_coil.tres")
	var heat := ShaderMaterial.new()
	heat.shader = load(FX_SHADER)
	heat.set_shader_parameter(&"mode", 1)
	heat.set_shader_parameter(&"base_color", Color(0.42, 0.43, 0.46))
	d[&"blaster_heat"] = _save_res(heat, OUT_MAT + "blaster_heat.tres")
	var flash := StandardMaterial3D.new()
	flash.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flash.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flash.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	flash.cull_mode = BaseMaterial3D.CULL_DISABLED
	flash.albedo_texture = load(VTEX + "flare.png")
	flash.albedo_color = Color(1.1, 2.0, 2.6)
	flash.disable_receive_shadows = true
	d[&"muzzle_flash"] = _save_res(flash, OUT_MAT + "muzzle_flash.tres")
	return d


static func _save_res(r: Resource, path: String) -> Resource:
	ResourceSaver.save(r, path)
	return ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE)


static func _save_mesh(mb: MB, mats: Dictionary, name: String) -> ArrayMesh:
	var mesh := mb.commit(mats)
	mesh.resource_name = name
	var path := OUT_MESH + name + ".res"
	ResourceSaver.save(mesh, path, ResourceSaver.FLAG_COMPRESS)
	return ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE)


static func _node(root: Node, parent: Node, n: Node, name: String, xf: Transform3D = Transform3D.IDENTITY) -> Node:
	n.name = name
	if n is Node3D:
		(n as Node3D).transform = xf
	parent.add_child(n)
	n.owner = root
	return n


static func _mi(root: Node, parent: Node, name: String, mesh: Mesh, xf: Transform3D = Transform3D.IDENTITY) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return _node(root, parent, mi, name, xf) as MeshInstance3D


static func _save_scene(root: Node, path: String) -> bool:
	var ps := PackedScene.new()
	var err := ps.pack(root)
	root.free()
	if err != OK or ResourceSaver.save(ps, path) != OK:
		push_error("[props] cannot save " + path)
		return false
	print("  saved " + path)
	return true


static func _food_root(id: String) -> Node3D:
	var root := Node3D.new()
	root.name = id.to_pascal_case()
	root.set_script(load(FOOD_SCRIPT))
	root.set("food_id", StringName(id))
	return root


static func _scale_about(pivot: Vector3, s: Vector3) -> Transform3D:
	return Transform3D(Basis.from_scale(s), pivot - pivot * s)


static func _tris(meshes: Array) -> int:
	var n := 0
	for m: Mesh in meshes:
		for s in m.get_surface_count():
			var a := m.surface_get_arrays(s)
			var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX] if a[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
			n += idx.size() / 3 if idx.size() > 0 else (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
	return n


## Loft of elliptical rings along Y (bottom -> top): rings = [[y, rx, rz], ...]; UV in metres.
static func _loft(mb: MB, rings: Array, sides: int) -> void:
	var pts: Array = []
	for r: Array in rings:
		var ring := PackedVector3Array()
		for k in sides:
			var a := TAU * k / sides
			ring.append(Vector3(cos(a) * float(r[1]), float(r[0]), sin(a) * float(r[2])))
		pts.append(ring)
	var last := rings.size() - 1
	var norms: Array = []
	for i in rings.size():
		var nr := PackedVector3Array()
		var ring: PackedVector3Array = pts[i]
		var up_a: PackedVector3Array = pts[mini(i + 1, last)]
		var up_b: PackedVector3Array = pts[maxi(i - 1, 0)]
		for k in sides:
			var t_around := ring[(k + 1) % sides] - ring[(k - 1 + sides) % sides]
			var t_up := up_a[k] - up_b[k]
			var n := t_up.cross(t_around).normalized()
			var radial := Vector3(ring[k].x, 0.0, ring[k].z)
			if n.dot(radial) < 0.0:
				n = -n
			nr.append(n)
		norms.append(nr)
	for i in last:
		var r0: PackedVector3Array = pts[i]
		var r1: PackedVector3Array = pts[i + 1]
		var n0: PackedVector3Array = norms[i]
		var n1: PackedVector3Array = norms[i + 1]
		for k in sides:
			var k1 := (k + 1) % sides
			var u0 := float(k) / sides * 0.13
			var u1 := float(k + 1) / sides * 0.13
			mb.tri(r0[k], r0[k1], r1[k1], n0[k], n0[k1], n1[k1], Vector2(u0, -r0[k].y), Vector2(u1, -r0[k1].y), Vector2(u1, -r1[k1].y))
			mb.tri(r0[k], r1[k1], r1[k], n0[k], n1[k1], n1[k], Vector2(u0, -r0[k].y), Vector2(u1, -r1[k1].y), Vector2(u0, -r1[k].y))


## Quad with UVs mapped to a sub-rectangle of an atlas region (fx/fy in 0..1 of the region).
static func _atlas_sub(mb: MB, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3, rect: Rect2, fx0: float, fx1: float, fy0: float, fy1: float) -> void:
	var u0 := rect.position.x + rect.size.x * fx0
	var u1 := rect.position.x + rect.size.x * fx1
	var v0 := rect.position.y + rect.size.y * fy0
	var v1 := rect.position.y + rect.size.y * fy1
	# a = bottom-left, b = bottom-right, c = top-right, d = top-left (as seen from the normal side)
	mb.quad(a, b, c, d, n, Vector2(u0, v1), Vector2(u1, v1), Vector2(u1, v0), Vector2(u0, v0), 0.0)


## Box whose six faces sample one atlas region (food contents).
static func _atlas_box(mb: MB, p0: Vector3, p1: Vector3, rect: Rect2) -> void:
	var x0 := p0.x
	var x1 := p1.x
	var y0 := p0.y
	var y1 := p1.y
	var z0 := p0.z
	var z1 := p1.z
	var fx := clampf((x1 - x0) / 0.12, 0.15, 1.0)
	var fy := clampf((y1 - y0) / 0.12, 0.15, 1.0)
	var fz := clampf((z1 - z0) / 0.12, 0.08, 1.0)
	_atlas_sub(mb, Vector3(x0, y0, z1), Vector3(x1, y0, z1), Vector3(x1, y1, z1), Vector3(x0, y1, z1), Vector3(0, 0, 1), rect, 0.0, fx, 0.0, fy)
	_atlas_sub(mb, Vector3(x1, y0, z0), Vector3(x0, y0, z0), Vector3(x0, y1, z0), Vector3(x1, y1, z0), Vector3(0, 0, -1), rect, 0.0, fx, 0.0, fy)
	_atlas_sub(mb, Vector3(x0, y1, z1), Vector3(x1, y1, z1), Vector3(x1, y1, z0), Vector3(x0, y1, z0), Vector3(0, 1, 0), rect, 0.0, fx, 0.0, fz)
	_atlas_sub(mb, Vector3(x0, y0, z0), Vector3(x1, y0, z0), Vector3(x1, y0, z1), Vector3(x0, y0, z1), Vector3(0, -1, 0), rect, 0.0, fx, 0.0, fz)
	_atlas_sub(mb, Vector3(x1, y0, z1), Vector3(x1, y0, z0), Vector3(x1, y1, z0), Vector3(x1, y1, z1), Vector3(1, 0, 0), rect, 0.0, fz, 0.0, fy)
	_atlas_sub(mb, Vector3(x0, y0, z0), Vector3(x0, y0, z1), Vector3(x0, y1, z1), Vector3(x0, y1, z0), Vector3(-1, 0, 0), rect, 0.0, fz, 0.0, fy)


# ---------------------------------------------------------------------------- food: tube
## Soviet aluminium space-food tube «БОРЩ». Axis +Y (cap / mouth up), label centre faces +Z.
static func _food_tube(mats: Dictionary) -> bool:
	var R := 0.0205
	var label := MAT.props_rect("tube_label")
	var body := MB.new()
	body.mat(&"metal", ALU)
	_loft(body, [[-0.0725, 0.0246, 0.0014], [-0.066, 0.0246, 0.0021], [-0.058, 0.0239, 0.0068], [-0.049, 0.0224, 0.0132],
			[-0.040, 0.0209, 0.0188], [-0.032, R, R - 0.0003], [-0.027, R, R]], 28)
	# crimped seal with pressed ridges
	body.box(Vector3(0, -0.0785, 0), Vector3(0.0492, 0.012, 0.0028), 0.0005)
	for k in 4:
		body.box(Vector3(0, -0.0832 + k * 0.0031, 0), Vector3(0.0494, 0.0008, 0.0034))
	body.lathe(PackedVector2Array([Vector2(R, -0.027), Vector2(R, -0.0255)]), 32)
	body.mat(&"prop_atlas", Color(1, 1, 1))
	var half := PI * 0.7
	body.lathe(PackedVector2Array([Vector2(R + 0.0001, -0.0255), Vector2(R + 0.0001, 0.0355)]), 24, 40.0, label, PI * 0.5 + half, PI * 0.5 - half)
	body.mat(&"metal", ALU)
	body.lathe(PackedVector2Array([Vector2(R + 0.0001, -0.0255), Vector2(R + 0.0001, 0.0355)]), 10, 40.0, Rect2(), PI * 0.5 + half - TAU, PI * 0.5 - half)
	body.mat(&"metal", ALU)
	body.lathe(PackedVector2Array([Vector2(R, 0.0355), Vector2(R, 0.04)]), 32)
	var head := MB.new()
	head.mat(&"metal", ALU)
	head.lathe(PackedVector2Array([Vector2(R, 0.04), Vector2(R * 0.97, 0.0442), Vector2(R * 0.84, 0.0482), Vector2(0.0118, 0.0512),
			Vector2(0.0086, 0.0528)]), 32, 55.0)
	head.lathe(PackedVector2Array([Vector2(0.0086, 0.0528), Vector2(0.0078, 0.0536), Vector2(0.0083, 0.0548), Vector2(0.0077, 0.056),
			Vector2(0.0083, 0.0572)]), 24, 80.0)
	head.mat(&"painted", Color(0.6, 0.07, 0.06))
	head.lathe(PackedVector2Array([Vector2(0.0084, 0.0566), Vector2(0.0099, 0.0566), Vector2(0.0109, 0.0574), Vector2(0.0109, 0.0742),
			Vector2(0.0101, 0.0754), Vector2(0.0, 0.0756)]), 28, 50.0)
	for k in 20:
		var a := TAU * k / 20.0
		var c := Vector3(cos(a) * 0.0109, 0.0658, sin(a) * 0.0109)
		head.push(Transform3D(Basis(Vector3.UP, -a), c))
		head.box(Vector3.ZERO, Vector3(0.0012, 0.0145, 0.0012), 0.0003)
		head.pop()
	var root := _food_root("food_tube")
	var model := _node(root, root, Node3D.new(), "Model") as Node3D
	model.set_meta(&"rest_xf", Transform3D(REST_TUBE, Vector3.ZERO))
	var m_body := _save_mesh(body, mats, "food_tube_body")
	var m_head := _save_mesh(head, mats, "food_tube_head")
	var b := _mi(root, model, "Body", m_body)
	var pivot := Vector3(0, 0.04, 0)
	b.set_meta(&"bite_xf", [Transform3D.IDENTITY, _scale_about(pivot, Vector3(1.04, 0.86, 0.74)),
			_scale_about(pivot, Vector3(1.09, 0.71, 0.5)), _scale_about(pivot, Vector3(1.14, 0.56, 0.3))])
	_mi(root, model, "Head", m_head)
	_node(root, root, Marker3D.new(), "MouthPoint", Transform3D(Basis.IDENTITY, Vector3(0, 0.0765, 0)))
	print("  food_tube tris %d" % _tris([m_body, m_head]))
	return _save_scene(root, "res://scenes/props/food/food_tube.tscn")


# ---------------------------------------------------------------------------- food: ration tray
## Vacuum-sealed ration tray «Союз»: lid faces +Z, tray depth along -Z, eaten from the +X edge.
static func _food_ration(mats: Dictionary) -> bool:
	var W := 0.15
	var H := 0.104
	var lid_rect := MAT.props_rect("ration_lid")
	var kasha := MAT.props_rect("food_kasha")
	var tray := MB.new()
	tray.mat(&"metal", Color(0.74, 0.76, 0.79))
	tray.push(Transform3D(Basis.IDENTITY, Vector3.ZERO))
	tray.extrude(MB.rrect(W - 0.012, H - 0.012, 0.012, 5), -0.017, -0.006, 0.003)
	tray.extrude(MB.rrect(W - 0.004, H - 0.004, 0.015, 5), -0.0062, 0.0062, 0.0015)
	tray.pop()
	# flange rim (frame) around the opening
	tray.mat(&"metal", Color(0.82, 0.83, 0.85))
	var rw := 0.0075
	tray.box_from_to(Vector3(-W * 0.5, -H * 0.5, 0.0062), Vector3(W * 0.5, -H * 0.5 + rw, 0.0084), 0.0008)
	tray.box_from_to(Vector3(-W * 0.5, H * 0.5 - rw, 0.0062), Vector3(W * 0.5, H * 0.5, 0.0084), 0.0008)
	tray.box_from_to(Vector3(-W * 0.5, -H * 0.5 + rw, 0.0062), Vector3(-W * 0.5 + rw, H * 0.5 - rw, 0.0084), 0.0008)
	tray.box_from_to(Vector3(W * 0.5 - rw, -H * 0.5 + rw, 0.0062), Vector3(W * 0.5, H * 0.5 - rw, 0.0084), 0.0008)
	# pressed stiffening ribs on the bottom
	for k in 3:
		tray.box(Vector3(-0.04 + k * 0.04, 0, -0.0172), Vector3(0.006, H - 0.04, 0.0016), 0.0006)
	# lid film with the printed label + pull tab
	var lid := MB.new()
	lid.mat(&"prop_atlas", Color(1, 1, 1))
	_atlas_sub(lid, Vector3(-W * 0.5, -H * 0.5, 0.0087), Vector3(W * 0.5, -H * 0.5, 0.0087), Vector3(W * 0.5, H * 0.5, 0.0087),
			Vector3(-W * 0.5, H * 0.5, 0.0087), Vector3(0, 0, 1), lid_rect, 0.0, 1.0, 0.0, 1.0)
	lid.mat(&"metal", FOIL)
	lid.box(Vector3(W * 0.5 + 0.004, -H * 0.5 + 0.006, 0.0087), Vector3(0.012, 0.014, 0.0006), 0.0002)
	# peeled lid: curled film at the -X end
	var peel := MB.new()
	peel.mat(&"prop_atlas", Color(0.95, 0.95, 0.95))
	var seg := 7
	var rad := 0.018
	for i in seg:
		var a0 := PI * 0.05 + PI * 0.9 * i / seg
		var a1 := PI * 0.05 + PI * 0.9 * (i + 1) / seg
		var p0 := Vector3(-W * 0.5 + 0.004 + rad * sin(a0), 0, 0.0087 + rad * (1.0 - cos(a0)))
		var p1 := Vector3(-W * 0.5 + 0.004 + rad * sin(a1), 0, 0.0087 + rad * (1.0 - cos(a1)))
		var n := Vector3(-sin((a0 + a1) * 0.5), 0, cos((a0 + a1) * 0.5))
		_atlas_sub(peel, Vector3(p0.x, -H * 0.5, p0.z), Vector3(p1.x, -H * 0.5, p1.z), Vector3(p1.x, H * 0.5, p1.z), Vector3(p0.x, H * 0.5, p0.z),
				-n, lid_rect, float(i) / seg * 0.3, float(i + 1) / seg * 0.3, 0.0, 1.0)
		_atlas_sub(peel, Vector3(p1.x, -H * 0.5, p1.z), Vector3(p0.x, -H * 0.5, p0.z), Vector3(p0.x, H * 0.5, p0.z), Vector3(p1.x, H * 0.5, p1.z),
				n, MAT.props_rect("ration_lid"), 0.95, 1.0, 0.0, 1.0)
	# contents: three slices of buckwheat kasha (eaten from +X)
	var slices: Array[ArrayMesh] = []
	var xs := [-W * 0.5 + rw, -0.022, 0.022, W * 0.5 - rw]
	for i in 3:
		var c := MB.new()
		c.mat(&"prop_atlas", Color(1, 1, 1))
		var x0: float = xs[i] + (0.0 if i == 0 else 0.001)
		var x1: float = xs[i + 1] - (0.0 if i == 2 else 0.001)
		_atlas_box(c, Vector3(x0, -H * 0.5 + rw, 0.0048), Vector3(x1, H * 0.5 - rw, 0.0074 + 0.0006 * (1 - absi(i - 1))), kasha)
		slices.append(_save_mesh(c, mats, "food_ration_slice%d" % i))
	var crumbs := MB.new()
	crumbs.mat(&"prop_atlas", Color(1, 1, 1))
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	for k in 14:
		var p := Vector3(rng.randf_range(-0.06, 0.06), rng.randf_range(-0.04, 0.04), 0.0063)
		var s := rng.randf_range(0.002, 0.005)
		_atlas_box(crumbs, p - Vector3(s, s, 0), p + Vector3(s, s, s * 0.7), kasha)
	var root := _food_root("food_ration")
	var model := _node(root, root, Node3D.new(), "Model") as Node3D
	model.set_meta(&"rest_xf", Transform3D(REST_LABEL_UP, Vector3.ZERO))
	var meshes: Array = [_save_mesh(tray, mats, "food_ration_tray"), _save_mesh(lid, mats, "food_ration_lid"),
			_save_mesh(peel, mats, "food_ration_peel"), _save_mesh(crumbs, mats, "food_ration_crumbs")]
	_mi(root, model, "Tray", meshes[0])
	_mi(root, model, "Lid", meshes[1]).set_meta(&"bite_vis", 0b0001)
	_mi(root, model, "LidPeeled", meshes[2]).set_meta(&"bite_vis", 0b1110)
	_mi(root, model, "Slice3", slices[2]).set_meta(&"bite_vis", 0b0001)
	_mi(root, model, "Slice2", slices[1]).set_meta(&"bite_vis", 0b0011)
	_mi(root, model, "Slice1", slices[0]).set_meta(&"bite_vis", 0b0111)
	_mi(root, model, "Crumbs", meshes[3]).set_meta(&"bite_vis", 0b1100)
	_node(root, root, Marker3D.new(), "MouthPoint", Transform3D(Basis.IDENTITY, Vector3(W * 0.5, 0, 0.008)))
	print("  food_ration tris %d" % _tris(meshes + slices))
	return _save_scene(root, "res://scenes/props/food/food_ration.tscn")


# ---------------------------------------------------------------------------- food: energy bar
## Energy bar in foil «КОСМОС»: label faces +Z, wrapper torn open at +X showing chocolate.
static func _food_bar(mats: Dictionary) -> bool:
	var L := 0.118
	var H := 0.044
	var T := 0.0165
	var x_tear := 0.016
	var front := MAT.props_rect("bar_front")
	var back := MAT.props_rect("bar_back")
	var choco := MAT.props_rect("food_choco")
	var wrap := MB.new()
	wrap.mat(&"metal", FOIL)
	wrap.box_from_to(Vector3(-L * 0.5 + 0.006, -H * 0.5, -T * 0.5), Vector3(x_tear, H * 0.5, T * 0.5), 0.0022)
	# crimped end seal at -X
	wrap.box_from_to(Vector3(-L * 0.5, -H * 0.5 - 0.0015, -0.0012), Vector3(-L * 0.5 + 0.0075, H * 0.5 + 0.0015, 0.0012), 0.0004)
	for k in 5:
		wrap.box(Vector3(-L * 0.5 + 0.0012 + k * 0.0013, 0, 0), Vector3(0.0005, H + 0.003, 0.0029))
	# torn foil fringe around the opening
	var teeth := 9
	for side: float in [-1.0, 1.0]:
		for k in teeth:
			var y0 := -H * 0.5 + H * k / teeth
			var y1 := -H * 0.5 + H * (k + 1) / teeth
			var tip := x_tear + 0.0035 + 0.0025 * float((k * 7) % 3) / 2.0
			var z := side * T * 0.5
			var n := Vector3(0, 0, side)
			wrap.tri(Vector3(x_tear - 0.001, y0, z), Vector3(x_tear - 0.001, y1, z), Vector3(tip, (y0 + y1) * 0.5, z * 0.97),
					n, n, n, Vector2(0, y0), Vector2(0, y1), Vector2(0.003, (y0 + y1) * 0.5), 1.0, 1.0, 1.0)
	for side: float in [-1.0, 1.0]:
		for k in 4:
			var z0 := -T * 0.5 + T * k / 4.0
			var z1 := -T * 0.5 + T * (k + 1) / 4.0
			var y := side * H * 0.5
			var n := Vector3(0, side, 0)
			wrap.tri(Vector3(x_tear - 0.001, y, z0), Vector3(x_tear - 0.001, y, z1), Vector3(x_tear + 0.003, y * 0.97, (z0 + z1) * 0.5),
					n, n, n, Vector2(0, z0), Vector2(0, z1), Vector2(0.003, (z0 + z1) * 0.5), 1.0, 1.0, 1.0)
	# printed label on both faces (the part still wrapped)
	wrap.mat(&"prop_atlas", Color(1, 1, 1))
	var fx := (x_tear - (-L * 0.5)) / L
	var lx0 := -L * 0.5 + 0.006
	_atlas_sub(wrap, Vector3(lx0, -H * 0.5 + 0.0015, T * 0.5 + 0.0002), Vector3(x_tear, -H * 0.5 + 0.0015, T * 0.5 + 0.0002),
			Vector3(x_tear, H * 0.5 - 0.0015, T * 0.5 + 0.0002), Vector3(lx0, H * 0.5 - 0.0015, T * 0.5 + 0.0002), Vector3(0, 0, 1), front, 0.05, fx, 0.0, 1.0)
	_atlas_sub(wrap, Vector3(x_tear, -H * 0.5 + 0.0015, -T * 0.5 - 0.0002), Vector3(lx0, -H * 0.5 + 0.0015, -T * 0.5 - 0.0002),
			Vector3(lx0, H * 0.5 - 0.0015, -T * 0.5 - 0.0002), Vector3(x_tear, H * 0.5 - 0.0015, -T * 0.5 - 0.0002), Vector3(0, 0, -1), back, 1.0 - fx, 0.95, 0.0, 1.0)
	# chocolate bar: three exposed segments with grooves
	var segs: Array[ArrayMesh] = []
	var sx := [x_tear - 0.004, 0.0305, 0.0445, L * 0.5 - 0.001]
	for i in 3:
		var c := MB.new()
		c.mat(&"prop_atlas", Color(1, 1, 1))
		var x0: float = sx[i] + (0.0 if i == 0 else 0.0008)
		var x1: float = sx[i + 1] - 0.0008
		_atlas_box(c, Vector3(x0, -H * 0.5 + 0.0028, -T * 0.5 + 0.0022), Vector3(x1, H * 0.5 - 0.0028, T * 0.5 - 0.0022), choco)
		segs.append(_save_mesh(c, mats, "food_bar_seg%d" % i))
	var root := _food_root("food_bar")
	var model := _node(root, root, Node3D.new(), "Model") as Node3D
	model.set_meta(&"rest_xf", Transform3D(REST_LABEL_UP, Vector3.ZERO))
	var m_wrap := _save_mesh(wrap, mats, "food_bar_wrapper")
	var w := _mi(root, model, "Wrapper", m_wrap)
	w.set_meta(&"bite_xf", [Transform3D.IDENTITY, Transform3D.IDENTITY, _scale_about(Vector3(-L * 0.5, 0, 0), Vector3(0.98, 0.96, 0.9)),
			_scale_about(Vector3(-L * 0.5, 0, 0), Vector3(0.9, 0.82, 0.5))])
	_mi(root, model, "Segment3", segs[2]).set_meta(&"bite_vis", 0b0001)
	_mi(root, model, "Segment2", segs[1]).set_meta(&"bite_vis", 0b0011)
	_mi(root, model, "Segment1", segs[0]).set_meta(&"bite_vis", 0b0111)
	_node(root, root, Marker3D.new(), "MouthPoint", Transform3D(Basis.IDENTITY, Vector3(L * 0.5, 0, 0)))
	print("  food_bar tris %d" % _tris([m_wrap] + segs))
	return _save_scene(root, "res://scenes/props/food/food_bar.tscn")


# ---------------------------------------------------------------------------- food: juice pouch
## Juice pouch «ЯБЛОЧНЫЙ» with a bendy straw: upright, label faces +Z, mouth = straw tip.
static func _food_juice(mats: Dictionary) -> bool:
	var W := 0.096
	var H := 0.112
	var T := 0.03
	var front := MAT.props_rect("juice_front")
	var back := MAT.props_rect("juice_back")
	var pouch := MB.new()
	pouch.mat(&"prop_atlas", Color(1, 1, 1))
	_pouch_face(pouch, W, H, T, 12, 14, front, false)
	_pouch_face(pouch, W, H, T, 12, 14, back, true)
	pouch.mat(&"metal", Color(0.85, 0.86, 0.88))
	# heat-sealed seams: top band with tear notch, bottom band, side seams
	pouch.box_from_to(Vector3(-W * 0.5, H * 0.5 - 0.001, -0.0009), Vector3(W * 0.5, H * 0.5 + 0.009, 0.0009), 0.0003)
	pouch.box_from_to(Vector3(-W * 0.5, -H * 0.5 - 0.005, -0.0009), Vector3(W * 0.5, -H * 0.5 + 0.001, 0.0009), 0.0003)
	for sx in [-1.0, 1.0]:
		pouch.box_from_to(Vector3(sx * W * 0.5 - 0.0025, -H * 0.5, -0.0008), Vector3(sx * W * 0.5 + 0.0025, H * 0.5, 0.0008), 0.0003)
	for k in 6:
		pouch.box(Vector3(-W * 0.5 + 0.012 + k * 0.012, H * 0.5 + 0.004, 0), Vector3(0.0045, 0.0065, 0.0021), 0.0004)
	# straw spout fitment
	var straw := MB.new()
	straw.mat(&"painted", Color(0.85, 0.86, 0.84))
	straw.cylinder(Vector3(0.026, H * 0.5 - 0.002, 0), Vector3(0.026, H * 0.5 + 0.012, 0), 0.0052, 16, true, true, 0.001)
	straw.cylinder(Vector3(0.026, H * 0.5 + 0.012, 0), Vector3(0.026, H * 0.5 + 0.016, 0), 0.0068, 16, true, true, 0.0008)
	# bendy straw (white with a red spiral stripe)
	var pts := MB.rounded_path(PackedVector3Array([Vector3(0.026, H * 0.5 + 0.012, 0), Vector3(0.026, H * 0.5 + 0.044, 0),
			Vector3(0.012, H * 0.5 + 0.058, 0), Vector3(0.002, H * 0.5 + 0.06, 0)]), 0.008, 6)
	straw.mat(&"painted", Color(0.92, 0.92, 0.9))
	straw.tube(pts, 0.0024, 10, true)
	straw.mat(&"painted", Color(0.75, 0.08, 0.06))
	for k in 5:
		straw.torus_xf(Transform3D(Basis.IDENTITY, Vector3(0.026, H * 0.5 + 0.02 + k * 0.0045, 0)), 0.0024, 0.0006, 10, 4)
	var root := _food_root("food_juice")
	var model := _node(root, root, Node3D.new(), "Model") as Node3D
	var m_pouch := _save_mesh(pouch, mats, "food_juice_pouch")
	var m_straw := _save_mesh(straw, mats, "food_juice_straw")
	var p := _mi(root, model, "Pouch", m_pouch)
	p.set_meta(&"bite_xf", [Transform3D.IDENTITY, Transform3D(Basis.from_scale(Vector3(1.0, 1.0, 0.78)), Vector3.ZERO),
			Transform3D(Basis.from_scale(Vector3(1.01, 0.995, 0.55)), Vector3.ZERO), Transform3D(Basis.from_scale(Vector3(1.02, 0.985, 0.3)), Vector3.ZERO)])
	_mi(root, model, "Straw", m_straw)
	_node(root, root, Marker3D.new(), "MouthPoint", Transform3D(Basis.IDENTITY, Vector3(0.0, H * 0.5 + 0.06, 0)))
	print("  food_juice tris %d" % _tris([m_pouch, m_straw]))
	return _save_scene(root, "res://scenes/props/food/food_juice.tscn")


## Pillow-shaped pouch face (z = ±T/2 · f(u) · g(v)); the back face is mirrored so its print reads from behind.
static func _pouch_face(mb: MB, W: float, H: float, T: float, nu: int, nv: int, rect: Rect2, is_back: bool) -> void:
	var s := -1.0 if is_back else 1.0
	var pos := func(u: float, v: float) -> Vector3:
		var f := sqrt(maxf(0.0, 1.0 - pow(absf(u), 4.0)))
		var g := sqrt(maxf(0.0, 1.0 - pow(absf(v), 6.0)))
		return Vector3(u * W * 0.5, v * H * 0.5, s * T * 0.5 * f * g)
	var nrm := func(u: float, v: float) -> Vector3:
		var e := 0.01
		var du: Vector3 = pos.call(clampf(u + e, -1.0, 1.0), v) - pos.call(clampf(u - e, -1.0, 1.0), v)
		var dv: Vector3 = pos.call(u, clampf(v + e, -1.0, 1.0)) - pos.call(u, clampf(v - e, -1.0, 1.0))
		var n := du.cross(dv).normalized() * s
		return n if n.length() > 0.5 else Vector3(0, 0, s)
	var uv := func(u: float, v: float) -> Vector2:
		var fu := (u + 1.0) * 0.5
		if is_back:
			fu = 1.0 - fu
		return Vector2(rect.position.x + rect.size.x * fu, rect.position.y + rect.size.y * (1.0 - (v + 1.0) * 0.5))
	for i in nu:
		for j in nv:
			var u0 := -1.0 + 2.0 * i / nu
			var u1 := -1.0 + 2.0 * (i + 1) / nu
			var v0 := -1.0 + 2.0 * j / nv
			var v1 := -1.0 + 2.0 * (j + 1) / nv
			var a: Vector3 = pos.call(u0, v0)
			var b: Vector3 = pos.call(u1, v0)
			var c: Vector3 = pos.call(u1, v1)
			var d: Vector3 = pos.call(u0, v1)
			mb.tri(a, b, c, nrm.call(u0, v0), nrm.call(u1, v0), nrm.call(u1, v1), uv.call(u0, v0), uv.call(u1, v0), uv.call(u1, v1))
			mb.tri(a, c, d, nrm.call(u0, v0), nrm.call(u1, v1), nrm.call(u0, v1), uv.call(u0, v0), uv.call(u1, v1), uv.call(u0, v1))


# ---------------------------------------------------------------------------- blaster
## Side profile (z, y) extruded across the width (x in [-w/2, w/2]).
static func _profile_body(mb: MB, prof: PackedVector2Array, w: float, bevel: float) -> void:
	mb.push(Transform3D(Basis(Vector3(0, 0, 1), Vector3.UP, Vector3(-1, 0, 0)), Vector3(w * 0.5, 0, 0)))
	mb.extrude(prof, 0.0, w, bevel, 25.0)
	mb.pop()


## Frame for lathes along the barrel: local +Y -> world -Z, centred at `c`.
static func _barrel_xf(c: Vector3) -> Transform3D:
	return Transform3D(Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0)), c)


## Decal on a side face: side = -1 (left, -X) or +1 (right, +X); text reads front -> back on the left side.
static func _decal(mb: MB, name: String, side: float, z: float, y: float, w: float, x_face: float) -> void:
	var rect := MAT.props_rect(name)
	var h := w * (rect.size.y * 1024.0) / (rect.size.x * 2048.0)
	var right := Vector3(0, 0, 1) if side < 0.0 else Vector3(0, 0, -1)
	mb.atlas_quad(Vector3(side * x_face, y, z), right, Vector3.UP, w, h, rect)


static func _blaster(tree: SceneTree, opts: Dictionary, mats: Dictionary) -> bool:
	var white := Color(0.8, 0.8, 0.78)
	var dark := Color(0.13, 0.135, 0.145)
	var accent := Color(0.78, 0.24, 0.07)
	var steel := Color(0.52, 0.54, 0.57)
	var dsteel := Color(0.2, 0.21, 0.23)
	var by := 0.03  # barrel axis height
	var mb := MB.new()
	mb.uv_mul = 3.0
	# --- receiver (white ceramic shell)
	mb.mat(&"painted", white)
	_profile_body(mb, PackedVector2Array([Vector2(-0.062, 0.004), Vector2(-0.062, 0.047), Vector2(-0.048, 0.059), Vector2(0.135, 0.059),
			Vector2(0.185, 0.051), Vector2(0.212, 0.036), Vector2(0.212, 0.002), Vector2(0.172, -0.012), Vector2(0.088, -0.0165),
			Vector2(-0.002, -0.0165), Vector2(-0.046, -0.006)]), 0.05, 0.0042)
	# dark side panels + orange accent stripe
	for sx in [-1.0, 1.0]:
		mb.mat(&"painted", dark)
		mb.box_from_to(Vector3(sx * 0.0236, 0.012, -0.006), Vector3(sx * 0.0262, 0.046, 0.118), 0.0012)
		mb.mat(&"painted", accent)
		mb.box_from_to(Vector3(sx * 0.0238, 0.0035, -0.058), Vector3(sx * 0.0258, 0.0075, 0.2), 0.0008)
		# screws
		mb.mat(&"metal", steel)
		for p in [Vector2(0.002, 0.018), Vector2(0.002, 0.04), Vector2(0.11, 0.018), Vector2(0.11, 0.04), Vector2(0.16, 0.026)]:
			mb.cylinder(Vector3(sx * 0.0258, p.y, p.x), Vector3(sx * 0.0272, p.y, p.x), 0.0019, 8, false, true, 0.0004)
	# top spine with rail notches
	mb.mat(&"painted", dark)
	mb.box_from_to(Vector3(-0.0125, 0.058, -0.045), Vector3(0.0125, 0.065, 0.132), 0.0018)
	for k in 9:
		mb.box(Vector3(0, 0.0668, -0.036 + k * 0.0115), Vector3(0.0215, 0.0036, 0.0062), 0.0008)
	# charge display (left side) - glows with set_glow
	mb.mat(&"metal", dsteel)
	mb.box_from_to(Vector3(-0.0275, 0.026, 0.018), Vector3(-0.0258, 0.044, 0.094), 0.0008)
	mb.mat(&"blaster_coil", Color(1, 1, 1))
	for k in 8:
		mb.box_from_to(Vector3(-0.0281, 0.029, 0.022 + k * 0.0088), Vector3(-0.0274, 0.041, 0.0285 + k * 0.0088))
	# energy conduit lines along the upper edges
	for sx in [-1.0, 1.0]:
		mb.box_from_to(Vector3(sx * 0.0192 - 0.0011, 0.0575, -0.044), Vector3(sx * 0.0192 + 0.0011, 0.0602, 0.128))
	# --- holo sight
	mb.mat(&"painted", dark)
	mb.box_from_to(Vector3(-0.0115, 0.0685, 0.064), Vector3(0.0115, 0.0735, 0.116), 0.0012)
	for sx in [-1.0, 1.0]:
		mb.box_from_to(Vector3(sx * 0.0115 - 0.002, 0.072, 0.082), Vector3(sx * 0.0115 + 0.002, 0.097, 0.098), 0.0008)
	mb.box_from_to(Vector3(-0.0135, 0.0945, 0.082), Vector3(0.0135, 0.0985, 0.098), 0.0008)
	mb.mat(&"glass", Color(1, 1, 1))
	mb.box_from_to(Vector3(-0.0096, 0.0735, 0.0895), Vector3(0.0096, 0.0945, 0.0905))
	mb.mat(&"blaster_coil", Color(1.6, 0.35, 0.2))
	mb.box(Vector3(0, 0.084, 0.0889), Vector3(0.0016, 0.0016, 0.0004))
	# --- rear cap with vents
	mb.mat(&"painted", dark)
	mb.box_from_to(Vector3(-0.022, 0.004, 0.206), Vector3(0.022, 0.043, 0.236), 0.004)
	mb.mat(&"rubber", Color(0.05, 0.05, 0.055))
	for k in 4:
		mb.box_from_to(Vector3(-0.0165, 0.01 + k * 0.0078, 0.2355), Vector3(0.0165, 0.0135 + k * 0.0078, 0.2375))
	mb.mat(&"painted", accent)
	mb.box_from_to(Vector3(-0.0225, 0.0, 0.2), Vector3(0.0225, 0.0045, 0.232), 0.001)
	# --- barrel assembly (axis y = by, along -Z)
	mb.mat(&"painted", dark)
	mb.push(_barrel_xf(Vector3(0, by, -0.058)))
	mb.lathe(PackedVector2Array([Vector2(0.0255, 0.0), Vector2(0.027, 0.006), Vector2(0.027, 0.02), Vector2(0.0235, 0.026)]), 24, 40.0)
	mb.pop()
	mb.mat(&"metal", dsteel)
	mb.cylinder(Vector3(0, by, -0.08), Vector3(0, by, -0.238), 0.0102, 18, false, false)
	# coils (glow) and heat-sink fins (heat)
	for z in [-0.097, -0.125, -0.153]:
		mb.mat(&"blaster_coil", Color(1, 1, 1))
		mb.torus_xf(_barrel_xf(Vector3(0, by, z)), 0.0158, 0.0049, 24, 8)
	for z in [-0.084, -0.111, -0.139, -0.167]:
		mb.mat(&"blaster_heat", Color(1, 1, 1))
		mb.push(_barrel_xf(Vector3(0, by, z)))
		mb.lathe(PackedVector2Array([Vector2(0.0108, -0.0016), Vector2(0.0232, -0.0014), Vector2(0.0238, 0.0), Vector2(0.0232, 0.0014),
				Vector2(0.0108, 0.0016)]), 24, 50.0)
		mb.pop()
	# longitudinal shroud rails holding the fins
	mb.mat(&"painted", white)
	for a in [PI * 0.5, PI * 0.5 + TAU / 3.0, PI * 0.5 - TAU / 3.0]:
		var dir := Vector3(cos(a), sin(a), 0)
		var c := Vector3(0, by, 0) + dir * 0.0232
		mb.beam(c + Vector3(0, 0, -0.078), c + Vector3(0, 0, -0.182), 0.0085, 0.0062, 0.0015, dir)
	# front shroud block + muzzle emitter
	mb.push(_barrel_xf(Vector3(0, by, -0.178)))
	mb.lathe(PackedVector2Array([Vector2(0.0108, 0.0), Vector2(0.0236, 0.0), Vector2(0.0252, 0.003), Vector2(0.0252, 0.021),
			Vector2(0.0222, 0.027), Vector2(0.0145, 0.027)]), 24, 40.0)
	mb.pop()
	mb.mat(&"metal", dsteel)
	mb.push(_barrel_xf(Vector3(0, by, -0.205)))
	mb.lathe(PackedVector2Array([Vector2(0.0145, 0.0), Vector2(0.0158, 0.004), Vector2(0.0136, 0.03), Vector2(0.0152, 0.036),
			Vector2(0.0152, 0.046), Vector2(0.0125, 0.05), Vector2(0.0085, 0.05)]), 24, 40.0)
	mb.pop()
	for k in 6:
		var a := TAU * k / 6.0 + 0.3
		var dir := Vector3(cos(a), sin(a), 0)
		mb.box_xf(Transform3D(Basis(dir.cross(Vector3(0, 0, 1)), dir, Vector3(0, 0, 1)), Vector3(0, by, -0.244) + dir * 0.0152), Vector3(0.0035, 0.0018, 0.008), 0.0004)
	mb.mat(&"rubber", Color(0.02, 0.02, 0.02))
	mb.push(_barrel_xf(Vector3(0, by, -0.2535)))
	mb.lathe(PackedVector2Array([Vector2(0.0086, 0.0), Vector2(0.0, 0.0)]), 16)
	mb.pop()
	mb.mat(&"blaster_coil", Color(1, 1, 1))
	mb.torus_xf(_barrel_xf(Vector3(0, by, -0.2545)), 0.0098, 0.0019, 20, 6)
	# front sight + under-barrel spine with accent tip
	mb.mat(&"painted", dark)
	mb.box_from_to(Vector3(-0.0028, by + 0.024, -0.178), Vector3(0.0028, by + 0.034, -0.17), 0.0008)
	mb.box_from_to(Vector3(-0.011, -0.003, -0.176), Vector3(0.011, 0.012, -0.055), 0.003)
	mb.mat(&"painted", accent)
	mb.box_from_to(Vector3(-0.0112, -0.003, -0.184), Vector3(0.0112, 0.012, -0.175), 0.003)
	# --- cell well collar + release button
	mb.mat(&"painted", dark)
	mb.box_from_to(Vector3(-0.0225, -0.031, -0.044), Vector3(0.0225, -0.012, 0.014), 0.003)
	mb.mat(&"painted", accent)
	mb.box_from_to(Vector3(-0.0242, -0.026, -0.006), Vector3(-0.0222, -0.019, 0.006), 0.0008)
	# flexible conduits from the collar to the barrel collar
	mb.mat(&"rubber", Color(0.06, 0.06, 0.065))
	for sx in [-1.0, 1.0]:
		mb.tube(MB.spline(PackedVector3Array([Vector3(sx * 0.0215, -0.02, -0.04), Vector3(sx * 0.0262, -0.006, -0.058),
				Vector3(sx * 0.0255, 0.01, -0.07), Vector3(sx * 0.02, 0.018, -0.079)]), 5), 0.0032, 8, true)
	# --- grip (rubber) with knurled side panels
	mb.mat(&"rubber", Color(0.075, 0.075, 0.08))
	_profile_body(mb, PackedVector2Array([Vector2(0.084, -0.008), Vector2(0.088, -0.036), Vector2(0.0845, -0.047), Vector2(0.0905, -0.061),
			Vector2(0.0875, -0.072), Vector2(0.0945, -0.087), Vector2(0.097, -0.117), Vector2(0.104, -0.124), Vector2(0.151, -0.124),
			Vector2(0.157, -0.116), Vector2(0.151, -0.072), Vector2(0.144, -0.036), Vector2(0.145, -0.012), Vector2(0.15, -0.008)]), 0.032, 0.0055)
	mb.mat(&"prop_atlas", Color(0.55, 0.55, 0.58))
	var grip_rect := MAT.props_rect("grip")
	for sx in [-1.0, 1.0]:
		var c := Vector3(sx * 0.0166, -0.066, 0.122)
		var up := Vector3(0, 1, -0.12).normalized()
		var right := Vector3(0, 0, 1) if sx < 0.0 else Vector3(0, 0, -1)
		mb.atlas_quad(c, right, up, 0.04, 0.072, grip_rect)
	mb.mat(&"painted", dark)
	mb.box_from_to(Vector3(-0.0168, -0.131, 0.101), Vector3(0.0168, -0.122, 0.158), 0.003)
	# --- trigger guard + trigger
	mb.mat(&"metal", dsteel)
	mb.tube(MB.rounded_path(PackedVector3Array([Vector3(0, -0.015, 0.024), Vector3(0, -0.05, 0.026), Vector3(0, -0.054, 0.062),
			Vector3(0, -0.046, 0.089)]), 0.012, 4), 0.0032, 10, true)
	mb.mat(&"metal", steel)
	mb.push(Transform3D(Basis(Vector3.RIGHT, 0.25), Vector3(0, -0.016, 0.063)))
	mb.box_from_to(Vector3(-0.0035, -0.026, -0.003), Vector3(0.0035, 0.0, 0.003), 0.0012)
	mb.pop()
	# selector lever (left)
	mb.mat(&"metal", steel)
	mb.cylinder(Vector3(-0.0262, 0.022, 0.133), Vector3(-0.0292, 0.022, 0.133), 0.0042, 12, false, true, 0.0006)
	mb.box_from_to(Vector3(-0.0302, 0.0205, 0.133), Vector3(-0.0292, 0.0235, 0.146), 0.0004)
	# --- decals
	mb.mat(&"prop_decal", Color(1, 1, 1))
	_decal(mb, "dec_model", -1.0, -0.03, 0.03, 0.044, 0.0253)
	_decal(mb, "dec_charge", -1.0, 0.056, 0.0215, 0.034, 0.0283)
	_decal(mb, "dec_safe", -1.0, 0.124, 0.031, 0.013, 0.0265)
	_decal(mb, "dec_fire", -1.0, 0.146, 0.031, 0.012, 0.0265)
	_decal(mb, "dec_galileo", 1.0, -0.028, 0.03, 0.05, 0.0253)
	_decal(mb, "dec_serial", 1.0, 0.152, 0.0155, 0.04, 0.0253)
	_decal(mb, "dec_maker", 1.0, 0.165, 0.039, 0.045, 0.0253)
	_decal(mb, "dec_warn", -1.0, -0.015, -0.0215, 0.012, 0.0227)
	_decal(mb, "dec_cell", 1.0, -0.015, -0.0215, 0.03, 0.0227)
	await _bake_ao(tree, opts, mb)
	var m_body := _save_mesh(mb, mats, "blaster_body")
	# --- energy cell (origin = top centre; slides out along -Y)
	var cell := MB.new()
	cell.uv_mul = 3.0
	cell.mat(&"metal", dsteel)
	cell.lathe(PackedVector2Array([Vector2(0.0155, -0.0145), Vector2(0.0155, -0.002), Vector2(0.0145, 0.0), Vector2(0.0, 0.0)]), 20)
	cell.mat(&"metal", steel)
	cell.lathe(PackedVector2Array([Vector2(0.0168, -0.0145), Vector2(0.0168, -0.022)]), 24)
	cell.mat(&"blaster_coil", Color(1, 1, 1))
	cell.cylinder(Vector3(0, -0.022, 0), Vector3(0, -0.0525, 0), 0.0128, 20, false, false)
	cell.mat(&"glass", Color(1, 1, 1))
	cell.cylinder(Vector3(0, -0.022, 0), Vector3(0, -0.0525, 0), 0.0154, 20, false, false)
	cell.mat(&"metal", steel)
	for k in 4:
		var a := TAU * k / 4.0 + PI * 0.25
		cell.box(Vector3(cos(a) * 0.0158, -0.037, sin(a) * 0.0158), Vector3(0.003, 0.031, 0.003), 0.0006)
	cell.lathe(PackedVector2Array([Vector2(0.0168, -0.0525), Vector2(0.0168, -0.056)]), 24)
	cell.mat(&"painted", white)
	cell.lathe(PackedVector2Array([Vector2(0.0168, -0.0782), Vector2(0.0168, -0.056)]), 24, 40.0, Rect2(), -PI * 0.5, PI * 0.5)
	cell.mat(&"prop_atlas", Color(1, 1, 1))
	cell.lathe(PackedVector2Array([Vector2(0.01682, -0.0782), Vector2(0.01682, -0.056)]), 24, 40.0, MAT.props_rect("cell_label"), PI * 1.5, PI * 0.5, 0.0)
	cell.mat(&"metal", dsteel)
	cell.lathe(PackedVector2Array([Vector2(0.0168, -0.0782), Vector2(0.0162, -0.0835), Vector2(0.0118, -0.0862), Vector2(0.0, -0.0862)]), 24, 40.0)
	cell.torus_xf(Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, -0.0905, 0)), 0.0068, 0.0013, 14, 6)
	var m_cell := _save_mesh(cell, mats, "blaster_cell")
	# --- muzzle flash sprite (star facing the camera + two crossed streaks)
	var fl := MB.new()
	fl.mat(&"muzzle_flash", Color(1, 1, 1))
	var n := Vector3(0, 0, 1)
	fl.quad(Vector3(-0.045, -0.045, -0.004), Vector3(0.045, -0.045, -0.004), Vector3(0.045, 0.045, -0.004), Vector3(-0.045, 0.045, -0.004), n,
			Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0), 1.0)
	for side in [Vector3(1, 0, 0), Vector3(0, 1, 0)]:
		var s: Vector3 = side * 0.028
		var nn: Vector3 = side.cross(Vector3(0, 0, 1))
		fl.quad(-s, s, s + Vector3(0, 0, -0.13), -s + Vector3(0, 0, -0.13), nn, Vector2(0, 0.5), Vector2(1, 0.5), Vector2(1, 0.0), Vector2(0, 0.0), 1.0)
	var m_flash := _save_mesh(fl, mats, "blaster_flash")
	# --- scene
	var root := Node3D.new()
	root.name = "Blaster"
	root.set_script(load(BLASTER_SCRIPT))
	_mi(root, root, "Body", m_body)
	var cell_node := _node(root, root, Node3D.new(), "EnergyCell", Transform3D(Basis.IDENTITY, Vector3(0, -0.0165, -0.015))) as Node3D
	_mi(root, cell_node, "Cell", m_cell)
	var muzzle := _node(root, root, Marker3D.new(), "Muzzle", Transform3D(Basis.IDENTITY, Vector3(0, by, -0.258))) as Node3D
	var flash := _mi(root, muzzle, "Flash", m_flash)
	flash.visible = false
	var fl_light := OmniLight3D.new()
	fl_light.light_color = Color(0.45, 0.88, 1.0)
	fl_light.omni_range = 2.6
	fl_light.omni_attenuation = 1.4
	fl_light.light_energy = 0.0
	fl_light.visible = false
	fl_light.shadow_enabled = false
	_node(root, muzzle, fl_light, "FlashLight", Transform3D(Basis.IDENTITY, Vector3(0, 0, -0.04)))
	_node(root, root, Marker3D.new(), "Grip", Transform3D(Basis.IDENTITY, Vector3(0, -0.062, 0.121)))
	var coil_light := OmniLight3D.new()
	coil_light.light_color = Color(0.35, 0.85, 1.0)
	coil_light.omni_range = 0.32
	coil_light.light_energy = 0.0
	coil_light.visible = false
	coil_light.shadow_enabled = false
	_node(root, root, coil_light, "CoilLight", Transform3D(Basis.IDENTITY, Vector3(0, by + 0.035, -0.125)))
	print("  blaster tris body %d cell %d" % [_tris([m_body]), _tris([m_cell])])
	return _save_scene(root, "res://scenes/props/weapons/blaster.tscn")


static func _bake_ao(tree: SceneTree, opts: Dictionary, mb: MB) -> void:
	if opts.get("ao", true):
		await AO.bake(tree, mb, {"rays": 16, "max_dist": 0.045, "skip_slots": MAT.EMISSIVE_SLOTS.merged({&"blaster_coil": true, &"muzzle_flash": true}),
				"non_occluders": MAT.NON_OCCLUDERS.merged({&"prop_decal": true, &"glass": true})})
