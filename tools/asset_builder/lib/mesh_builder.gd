extends RefCounted
## ============================================================================
##  MeshBuilder — procedural modelling library for the offline asset builder.
##  Accumulates triangles per material slot (StringName) with:
##    COLOR.rgb = linear paint tint, COLOR.a = edge-wear potential (1 on bevels)
##    UV        = metres (tiling materials) or atlas coords (signs/labels)
##    UV2       = (baked AO, dirt)  -> filled by ao_baker.gd (default (1, 0))
##  Primitives: chamfered boxes, extruded 2D profiles with bevels, lathes,
##  cylinders, tubes along paths / catenary cables, tori, spheres, quads,
##  atlas quads, subdivided planes. Winding is auto-fixed against the normal.
##  Usage: var mb := MB.new(); mb.mat(&"painted", Color(...)); mb.box(...);
##         var mesh := mb.commit(materials_by_slot)
## ============================================================================

## Godot front faces are clockwise.
const FRONT_CW := true

class Surf:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var cols := PackedColorArray()


var surfs: Dictionary = {}
var xf: Transform3D = Transform3D.IDENTITY
var _nb: Basis = Basis.IDENTITY
var _stack: Array[Transform3D] = []
var _slot: StringName = &"painted"
var _tint: Color = Color(1, 1, 1)
var uv_offset: Vector2 = Vector2.ZERO
## When > 0, every quad/box face is UV-mapped in metres * this factor.
var uv_mul: float = 1.0
## Default edge-wear value written for flat faces (0) — chamfers always use 1.
var flat_wear: float = 0.0
## UV2 written by primitives (x = AO, y = dirt by default; emissive slots use
## it for blink phase/rate or local screen coords — the AO bake skips those).
var uv2_state: Vector2 = Vector2(1, 0)
const _NO_UV2 := Vector2(-9, -9)


# ---------------------------------------------------------------------------- state
func mat(slot: StringName, tint: Color = Color(1, 1, 1)) -> void:
	_slot = slot
	_tint = tint


func tint(c: Color) -> void:
	_tint = c


func slot() -> StringName:
	return _slot


func push(t: Transform3D) -> void:
	_stack.append(xf)
	xf = xf * t
	_nb = xf.basis.inverse().transposed()


func pop() -> void:
	xf = _stack.pop_back()
	_nb = xf.basis.inverse().transposed()


func reset_xf() -> void:
	_stack.clear()
	xf = Transform3D.IDENTITY
	_nb = Basis.IDENTITY


func _surf() -> Surf:
	var s: Surf = surfs.get(_slot)
	if s == null:
		s = Surf.new()
		surfs[_slot] = s
	return s


func tri_count() -> int:
	var n := 0
	for k in surfs:
		n += (surfs[k] as Surf).verts.size() / 3
	return n


# ---------------------------------------------------------------------------- low level
## Adds one triangle in LOCAL space (current transform applied).
func tri(a: Vector3, b: Vector3, c: Vector3, na: Vector3, nb: Vector3, nc: Vector3,
		ua: Vector2, ub: Vector2, uc: Vector2, wa: float = 0.0, wb: float = 0.0, wc: float = 0.0,
		u2a: Vector2 = _NO_UV2, u2b: Vector2 = _NO_UV2, u2c: Vector2 = _NO_UV2) -> void:
	if u2a == _NO_UV2:
		u2a = uv2_state
		u2b = uv2_state
		u2c = uv2_state
	var A := xf * a
	var B := xf * b
	var C := xf * c
	var NA := (_nb * na).normalized()
	var NB := (_nb * nb).normalized()
	var NC := (_nb * nc).normalized()
	var g := (B - A).cross(C - A)
	var flip := g.dot(NA + NB + NC) > 0.0
	if not FRONT_CW:
		flip = not flip
	var s := _surf()
	var col_a := Color(_tint.r, _tint.g, _tint.b, wa)
	var col_b := Color(_tint.r, _tint.g, _tint.b, wb)
	var col_c := Color(_tint.r, _tint.g, _tint.b, wc)
	if flip:
		s.verts.append_array([A, C, B])
		s.norms.append_array([NA, NC, NB])
		s.uvs.append_array([ua + uv_offset, uc + uv_offset, ub + uv_offset])
		s.cols.append_array([col_a, col_c, col_b])
		s.uv2s.append_array([u2a, u2c, u2b])
	else:
		s.verts.append_array([A, B, C])
		s.norms.append_array([NA, NB, NC])
		s.uvs.append_array([ua + uv_offset, ub + uv_offset, uc + uv_offset])
		s.cols.append_array([col_a, col_b, col_c])
		s.uv2s.append_array([u2a, u2b, u2c])


## Quad a-b-c-d (in order around the perimeter) with one normal.
func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3,
		ua: Vector2, ub: Vector2, uc: Vector2, ud: Vector2, w: float = 0.0) -> void:
	tri(a, b, c, n, n, n, ua, ub, uc, w, w, w)
	tri(a, c, d, n, n, n, ua, uc, ud, w, w, w)


## Box-projected UV (metres) for a point with a given normal.
func proj_uv(p: Vector3, n: Vector3) -> Vector2:
	var an := n.abs()
	var uv: Vector2
	if an.x >= an.y and an.x >= an.z:
		uv = Vector2(p.z * (-1.0 if n.x > 0 else 1.0), -p.y)
	elif an.y >= an.z:
		uv = Vector2(p.x, p.z * (1.0 if n.y > 0 else -1.0))
	else:
		uv = Vector2(p.x * (1.0 if n.z > 0 else -1.0), -p.y)
	return uv * uv_mul


## Flat polygon face (convex or simple), auto projected UV.
func face(points: PackedVector3Array, n: Vector3, w: float = 0.0) -> void:
	for i in range(1, points.size() - 1):
		var a := points[0]
		var b := points[i]
		var c := points[i + 1]
		tri(a, b, c, n, n, n, proj_uv(a, n), proj_uv(b, n), proj_uv(c, n), w, w, w)


# ---------------------------------------------------------------------------- boxes
## Axis-aligned chamfered box (local space). bevel 0 -> plain box.
## skip: bitmask of faces to omit: 1 +X, 2 -X, 4 +Y, 8 -Y, 16 +Z, 32 -Z.
func box(center: Vector3, size: Vector3, bevel: float = 0.0, skip: int = 0) -> void:
	var h := size * 0.5
	var b := minf(bevel, minf(h.x, minf(h.y, h.z)) * 0.9)
	if b <= 0.0005:
		_plain_box(center, h, skip)
		return
	# corner point helpers: P(corner, axis)
	var corners: Array = []
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				corners.append(Vector3(sx, sy, sz))

	var pt := func(s: Vector3, axis: int) -> Vector3:
		var p := Vector3(s.x * (h.x - b), s.y * (h.y - b), s.z * (h.z - b))
		p[axis] = s[axis] * h[axis]
		return center + p

	# main faces
	for axis in 3:
		for sgn in [-1.0, 1.0]:
			var bit := 1 << (axis * 2 + (0 if sgn > 0 else 1))
			if skip & bit:
				continue
			var n := Vector3.ZERO
			n[axis] = sgn
			var u_ax := (axis + 1) % 3
			var v_ax := (axis + 2) % 3
			var pts: Array[Vector3] = []
			for su in [-1.0, 1.0]:
				for sv in [-1.0, 1.0]:
					var s := Vector3.ZERO
					s[axis] = sgn
					s[u_ax] = su
					s[v_ax] = sv
					pts.append(pt.call(s, axis))
			# order around perimeter: (-,-) (+,-) (+,+) (-,+)
			var a: Vector3 = pts[0]
			var bb: Vector3 = pts[2]
			var c: Vector3 = pts[3]
			var d: Vector3 = pts[1]
			quad(a, bb, c, d, n, proj_uv(a - center, n), proj_uv(bb - center, n), proj_uv(c - center, n), proj_uv(d - center, n), flat_wear)
	# edge chamfers
	for axis in 3:
		var a1 := (axis + 1) % 3
		var a2 := (axis + 2) % 3
		for s1 in [-1.0, 1.0]:
			for s2 in [-1.0, 1.0]:
				var e0 := Vector3.ZERO
				e0[a1] = s1
				e0[a2] = s2
				e0[axis] = -1.0
				var e1 := e0
				e1[axis] = 1.0
				var p0: Vector3 = pt.call(e0, a1)
				var p1: Vector3 = pt.call(e1, a1)
				var p2: Vector3 = pt.call(e1, a2)
				var p3: Vector3 = pt.call(e0, a2)
				var n := Vector3.ZERO
				n[a1] = s1
				n[a2] = s2
				n = n.normalized()
				quad(p0, p1, p2, p3, n, proj_uv(p0 - center, n), proj_uv(p1 - center, n), proj_uv(p2 - center, n), proj_uv(p3 - center, n), 1.0)
	# corner triangles
	for s in corners:
		var px: Vector3 = pt.call(s, 0)
		var py: Vector3 = pt.call(s, 1)
		var pz: Vector3 = pt.call(s, 2)
		var n: Vector3 = (s as Vector3).normalized()
		tri(px, py, pz, n, n, n, proj_uv(px - center, n), proj_uv(py - center, n), proj_uv(pz - center, n), 1.0, 1.0, 1.0)


func _plain_box(c: Vector3, h: Vector3, skip: int) -> void:
	for axis in 3:
		for sgn in [-1.0, 1.0]:
			var bit := 1 << (axis * 2 + (0 if sgn > 0 else 1))
			if skip & bit:
				continue
			var n := Vector3.ZERO
			n[axis] = sgn
			var u_ax := (axis + 1) % 3
			var v_ax := (axis + 2) % 3
			var p := []
			for k in [[-1, -1], [1, -1], [1, 1], [-1, 1]]:
				var v := Vector3.ZERO
				v[axis] = sgn * h[axis]
				v[u_ax] = k[0] * h[u_ax]
				v[v_ax] = k[1] * h[v_ax]
				p.append(c + v)
			quad(p[0], p[1], p[2], p[3], n, proj_uv(p[0] - c, n), proj_uv(p[1] - c, n), proj_uv(p[2] - c, n), proj_uv(p[3] - c, n), flat_wear)


## Box with arbitrary transform (local to current xf).
func box_xf(t: Transform3D, size: Vector3, bevel: float = 0.0, skip: int = 0) -> void:
	push(t)
	box(Vector3.ZERO, size, bevel, skip)
	pop()


## Box spanning two corner points (axis aligned).
func box_from_to(p0: Vector3, p1: Vector3, bevel: float = 0.0, skip: int = 0) -> void:
	var mn := Vector3(minf(p0.x, p1.x), minf(p0.y, p1.y), minf(p0.z, p1.z))
	var mx := Vector3(maxf(p0.x, p1.x), maxf(p0.y, p1.y), maxf(p0.z, p1.z))
	box((mn + mx) * 0.5, mx - mn, bevel, skip)


## Oriented beam between two points with a rectangular cross-section.
func beam(p0: Vector3, p1: Vector3, w: float, h: float, bevel: float = 0.0, up: Vector3 = Vector3.UP) -> void:
	var d := p1 - p0
	var L := d.length()
	if L < 1e-5:
		return
	var z := d / L
	var upv := up if absf(z.dot(up)) < 0.99 else Vector3.RIGHT
	var x := upv.cross(z).normalized()
	var y := z.cross(x).normalized()
	push(Transform3D(Basis(x, y, z), (p0 + p1) * 0.5))
	box(Vector3.ZERO, Vector3(w, h, L), bevel)
	pop()


## Subdivided plane (for AO resolution). origin = corner, spans u_vec x v_vec.
func plane(origin: Vector3, u_vec: Vector3, v_vec: Vector3, nu: int, nv: int, n: Vector3 = Vector3.ZERO) -> void:
	if n == Vector3.ZERO:
		n = u_vec.cross(v_vec).normalized()
	for j in nv:
		for i in nu:
			var a := origin + u_vec * (float(i) / nu) + v_vec * (float(j) / nv)
			var b := origin + u_vec * (float(i + 1) / nu) + v_vec * (float(j) / nv)
			var c := origin + u_vec * (float(i + 1) / nu) + v_vec * (float(j + 1) / nv)
			var d := origin + u_vec * (float(i) / nu) + v_vec * (float(j + 1) / nv)
			quad(a, b, c, d, n, proj_uv(a, n), proj_uv(b, n), proj_uv(c, n), proj_uv(d, n), flat_wear)


## Quad mapped to an atlas rect (uv: x0, y0, x1, y1). center/right/up in local space.
func atlas_quad(center: Vector3, right: Vector3, up: Vector3, w: float, h: float, uv: Rect2,
		flip_u: bool = false) -> void:
	var r := right.normalized() * w * 0.5
	var u := up.normalized() * h * 0.5
	var n := right.cross(up).normalized()
	var u0 := uv.position.x
	var u1 := uv.end.x
	if flip_u:
		var t := u0
		u0 = u1
		u1 = t
	var saved := uv_offset
	uv_offset = Vector2.ZERO
	quad(center - r - u, center + r - u, center + r + u, center - r + u, n,
			Vector2(u0, uv.end.y), Vector2(u1, uv.end.y), Vector2(u1, uv.position.y), Vector2(u0, uv.position.y), 0.0)
	uv_offset = saved


## Screen quad: UV = atlas rect, UV2 = local 0..1 coords (for screen shaders).
func screen_quad(center: Vector3, right: Vector3, up: Vector3, w: float, h: float, uv: Rect2) -> void:
	var r := right.normalized() * w * 0.5
	var u := up.normalized() * h * 0.5
	var n := right.cross(up).normalized()
	var a := center - r - u
	var b := center + r - u
	var c := center + r + u
	var d := center - r + u
	var ua := Vector2(uv.position.x, uv.end.y)
	var ub := Vector2(uv.end.x, uv.end.y)
	var uc := Vector2(uv.end.x, uv.position.y)
	var ud := Vector2(uv.position.x, uv.position.y)
	var saved := uv_offset
	uv_offset = Vector2.ZERO
	tri(a, b, c, n, n, n, ua, ub, uc, 0.0, 0.0, 0.0, Vector2(0, 1), Vector2(1, 1), Vector2(1, 0))
	tri(a, c, d, n, n, n, ua, uc, ud, 0.0, 0.0, 0.0, Vector2(0, 1), Vector2(1, 0), Vector2(0, 0))
	uv_offset = saved


## Trim strip mapped along a full-width atlas trim (tiles in U). length in metres,
## period_m = metres per full texture width.
func trim_quad(p0: Vector3, p1: Vector3, up: Vector3, h: float, uv: Rect2, period_m: float) -> void:
	var d := p1 - p0
	var L := d.length()
	var n := d.normalized().cross(up.normalized()).normalized()
	var u := up.normalized() * h
	var saved := uv_offset
	uv_offset = Vector2.ZERO
	var uend := L / period_m
	quad(p0, p1, p1 + u, p0 + u, n, Vector2(0, uv.end.y), Vector2(uend, uv.end.y), Vector2(uend, uv.position.y), Vector2(0, uv.position.y), 0.0)
	uv_offset = saved


# ---------------------------------------------------------------------------- revolve
## Lathe around local +Y. profile: Array[Vector2] of (radius, y) from bottom to top.
## hard_deg: angle above which profile corners get split normals.
## uv_rect (optional): maps around/along to an atlas rect instead of metres.
func lathe(profile: PackedVector2Array, sides: int, hard_deg: float = 40.0, uv_rect: Rect2 = Rect2(),
		a0: float = 0.0, a1: float = TAU, phase: float = 0.0) -> void:
	var n := profile.size()
	if n < 2:
		return
	# segment normals (2D: x = radial, y = up)
	var seg_n: Array[Vector2] = []
	var seg_len: Array[float] = []
	var total := 0.0
	for i in n - 1:
		var d := profile[i + 1] - profile[i]
		var l := d.length()
		seg_len.append(l)
		total += l
		seg_n.append(Vector2(d.y, -d.x).normalized() if l > 1e-7 else Vector2(1, 0))
	var cos_hard := cos(deg_to_rad(hard_deg))
	var vacc := 0.0
	var max_r := 0.0
	for p in profile:
		max_r = maxf(max_r, p.x)
	for i in n - 1:
		if seg_len[i] < 1e-7:
			continue
		var p0 := profile[i]
		var p1 := profile[i + 1]
		var n0 := seg_n[i]
		var n1 := seg_n[i]
		if i > 0 and seg_n[i - 1].dot(seg_n[i]) > cos_hard and seg_len[i - 1] > 1e-7:
			n0 = (seg_n[i - 1] + seg_n[i]).normalized()
		if i < n - 2 and seg_n[i + 1].dot(seg_n[i]) > cos_hard and seg_len[i + 1] > 1e-7:
			n1 = (seg_n[i + 1] + seg_n[i]).normalized()
		var v0 := vacc
		var v1 := vacc + seg_len[i]
		vacc = v1
		var hard_edge_wear := 1.0 if (i > 0 and seg_n[i - 1].dot(seg_n[i]) <= cos_hard) else 0.0
		for k in sides:
			var t0 := float(k) / sides
			var t1 := float(k + 1) / sides
			var ang0 := a0 + (a1 - a0) * t0 + phase
			var ang1 := a0 + (a1 - a0) * t1 + phase
			var c0 := Vector3(cos(ang0), 0, sin(ang0))
			var c1 := Vector3(cos(ang1), 0, sin(ang1))
			var A := c0 * p0.x + Vector3(0, p0.y, 0)
			var B := c1 * p0.x + Vector3(0, p0.y, 0)
			var C := c1 * p1.x + Vector3(0, p1.y, 0)
			var D := c0 * p1.x + Vector3(0, p1.y, 0)
			var NA := (c0 * n0.x + Vector3(0, n0.y, 0)).normalized()
			var NB := (c1 * n0.x + Vector3(0, n0.y, 0)).normalized()
			var NC := (c1 * n1.x + Vector3(0, n1.y, 0)).normalized()
			var ND := (c0 * n1.x + Vector3(0, n1.y, 0)).normalized()
			var UA: Vector2
			var UB: Vector2
			var UC: Vector2
			var UD: Vector2
			if uv_rect.size != Vector2.ZERO:
				var su := uv_rect.size.x
				var sv := uv_rect.size.y
				UA = uv_rect.position + Vector2(t0 * su, (1.0 - v0 / total) * sv)
				UB = uv_rect.position + Vector2(t1 * su, (1.0 - v0 / total) * sv)
				UC = uv_rect.position + Vector2(t1 * su, (1.0 - v1 / total) * sv)
				UD = uv_rect.position + Vector2(t0 * su, (1.0 - v1 / total) * sv)
			else:
				var circ := (a1 - a0) * max_r
				UA = Vector2(t0 * circ, -v0) * uv_mul
				UB = Vector2(t1 * circ, -v0) * uv_mul
				UC = Vector2(t1 * circ, -v1) * uv_mul
				UD = Vector2(t0 * circ, -v1) * uv_mul
			if p0.x < 1e-6:
				tri(A, C, D, NA, NC, ND, UA, UC, UD, hard_edge_wear, 0.0, 0.0)
			elif p1.x < 1e-6:
				tri(A, B, C, NA, NB, NC, UA, UB, UC, hard_edge_wear, hard_edge_wear, 0.0)
			else:
				tri(A, B, C, NA, NB, NC, UA, UB, UC, hard_edge_wear, hard_edge_wear, 0.0)
				tri(A, C, D, NA, NC, ND, UA, UC, UD, hard_edge_wear, 0.0, 0.0)


## Cylinder between two points. bevel adds small chamfers at both ends.
func cylinder(p0: Vector3, p1: Vector3, r: float, sides: int = 12, cap0: bool = true, cap1: bool = true,
		bevel: float = 0.0, r1: float = -1.0) -> void:
	if r1 < 0.0:
		r1 = r
	var d := p1 - p0
	var L := d.length()
	if L < 1e-6:
		return
	var prof := PackedVector2Array()
	var b := minf(bevel, minf(r, r1) * 0.5)
	b = minf(b, L * 0.3)
	if cap0:
		prof.append(Vector2(0, 0))
		if b > 0.0:
			prof.append(Vector2(r - b, 0))
			prof.append(Vector2(r, b))
		else:
			prof.append(Vector2(r, 0))
	else:
		prof.append(Vector2(r, 0))
	if cap1:
		if b > 0.0:
			prof.append(Vector2(r1, L - b))
			prof.append(Vector2(r1 - b, L))
		else:
			prof.append(Vector2(r1, L))
		prof.append(Vector2(0, L))
	else:
		prof.append(Vector2(r1, L))
	push(_frame_y(p0, d / L))
	lathe(prof, sides, 40.0)
	pop()


## Transform whose +Y axis points along dir, origin at p.
func _frame_y(p: Vector3, dir: Vector3) -> Transform3D:
	var y := dir.normalized()
	var ref := Vector3.FORWARD if absf(y.dot(Vector3.FORWARD)) < 0.95 else Vector3.RIGHT
	var x := ref.cross(y).normalized()
	var z := x.cross(y).normalized()
	return Transform3D(Basis(x, y, z), p)


func frame_y(p: Vector3, dir: Vector3) -> Transform3D:
	return _frame_y(p, dir)


func sphere(c: Vector3, r: float, segs: int = 12, rings: int = 8, y_scale: float = 1.0) -> void:
	var prof := PackedVector2Array()
	for i in rings + 1:
		var a := -PI * 0.5 + PI * float(i) / rings
		prof.append(Vector2(cos(a) * r, sin(a) * r * y_scale))
	prof[0].x = 0.0
	prof[rings].x = 0.0
	push(Transform3D(Basis.IDENTITY, c))
	lathe(prof, segs, 80.0)
	pop()


## Torus in the local XZ plane around Y.
func torus(c: Vector3, R: float, r: float, sides: int = 16, ring_sides: int = 8) -> void:
	var prof := PackedVector2Array()
	for i in ring_sides + 1:
		var a := -PI + TAU * float(i) / ring_sides
		prof.append(Vector2(R + cos(a) * r, sin(a) * r))
	push(Transform3D(Basis.IDENTITY, c))
	lathe(prof, sides, 80.0)
	pop()


func torus_xf(t: Transform3D, R: float, r: float, sides: int = 16, ring_sides: int = 8) -> void:
	push(t)
	torus(Vector3.ZERO, R, r, sides, ring_sides)
	pop()


# ---------------------------------------------------------------------------- tubes
## Tube along a polyline with parallel-transport frames. radii optional per point.
func tube(points: PackedVector3Array, r: float, sides: int = 8, caps: bool = true,
		radii: PackedFloat32Array = PackedFloat32Array()) -> void:
	var n := points.size()
	if n < 2:
		return
	var tangents: Array[Vector3] = []
	for i in n:
		var t: Vector3
		if i == 0:
			t = points[1] - points[0]
		elif i == n - 1:
			t = points[n - 1] - points[n - 2]
		else:
			t = (points[i + 1] - points[i - 1])
		tangents.append(t.normalized())
	var ref := Vector3.UP if absf(tangents[0].dot(Vector3.UP)) < 0.9 else Vector3.RIGHT
	var nrm := ref.cross(tangents[0]).normalized()
	var frames_n: Array[Vector3] = [nrm]
	for i in range(1, n):
		var b := tangents[i - 1].cross(tangents[i])
		var nn := frames_n[i - 1]
		if b.length() > 1e-6:
			var ang := acos(clampf(tangents[i - 1].dot(tangents[i]), -1.0, 1.0))
			nn = nn.rotated(b.normalized(), ang)
		frames_n.append(nn.normalized())
	var vacc := 0.0
	var ring_prev: Array[Vector3] = []
	var nrm_prev: Array[Vector3] = []
	for i in n:
		var t := tangents[i]
		var nn := frames_n[i]
		var bb := t.cross(nn).normalized()
		var rr := radii[i] if radii.size() == n else r
		var ring: Array[Vector3] = []
		var nr: Array[Vector3] = []
		for k in sides + 1:
			var a := TAU * float(k) / sides
			var dirv := nn * cos(a) + bb * sin(a)
			ring.append(points[i] + dirv * rr)
			nr.append(dirv)
		if i > 0:
			vacc += points[i].distance_to(points[i - 1])
			var v0 := vacc - points[i].distance_to(points[i - 1])
			for k in sides:
				var u0 := float(k) / sides * TAU * r
				var u1 := float(k + 1) / sides * TAU * r
				tri(ring_prev[k], ring_prev[k + 1], ring[k + 1], nrm_prev[k], nrm_prev[k + 1], nr[k + 1],
						Vector2(u0, v0) * uv_mul, Vector2(u1, v0) * uv_mul, Vector2(u1, vacc) * uv_mul)
				tri(ring_prev[k], ring[k + 1], ring[k], nrm_prev[k], nr[k + 1], nr[k],
						Vector2(u0, v0) * uv_mul, Vector2(u1, vacc) * uv_mul, Vector2(u0, vacc) * uv_mul)
		ring_prev = ring
		nrm_prev = nr
		if caps and (i == 0 or i == n - 1):
			var cn := -t if i == 0 else t
			for k in sides:
				tri(points[i], ring[k], ring[k + 1], cn, cn, cn,
						Vector2.ZERO, Vector2(cos(TAU * k / sides), sin(TAU * k / sides)) * rr * uv_mul,
						Vector2(cos(TAU * (k + 1) / sides), sin(TAU * (k + 1) / sides)) * rr * uv_mul)


## Points of a sagging cable between p0 and p1 (parabolic approximation).
static func catenary(p0: Vector3, p1: Vector3, sag: float, segments: int = 12) -> PackedVector3Array:
	var out := PackedVector3Array()
	for i in segments + 1:
		var t := float(i) / segments
		out.append(p0.lerp(p1, t) + Vector3.DOWN * sag * 4.0 * t * (1.0 - t))
	return out


## Smooth polyline through control points (Catmull-Rom), `per_seg` samples per span.
static func spline(ctrl: PackedVector3Array, per_seg: int = 6) -> PackedVector3Array:
	var out := PackedVector3Array()
	var n := ctrl.size()
	for i in n - 1:
		var p0 := ctrl[maxi(i - 1, 0)]
		var p1 := ctrl[i]
		var p2 := ctrl[i + 1]
		var p3 := ctrl[mini(i + 2, n - 1)]
		for k in per_seg:
			var t := float(k) / per_seg
			var t2 := t * t
			var t3 := t2 * t
			out.append(0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3))
	out.append(ctrl[n - 1])
	return out


## Polyline with rounded corners (pipe bends): corner radius rad, arc samples.
static func rounded_path(ctrl: PackedVector3Array, rad: float, arc_steps: int = 5) -> PackedVector3Array:
	var out := PackedVector3Array()
	var n := ctrl.size()
	out.append(ctrl[0])
	for i in range(1, n - 1):
		var p := ctrl[i]
		var a := (ctrl[i - 1] - p).normalized()
		var b := (ctrl[i + 1] - p).normalized()
		var r := minf(rad, minf(ctrl[i - 1].distance_to(p), ctrl[i + 1].distance_to(p)) * 0.45)
		var s := p + a * r
		var e := p + b * r
		for k in arc_steps + 1:
			var t := float(k) / arc_steps
			# quadratic bezier s -> p -> e
			out.append(s.lerp(p, t).lerp(p.lerp(e, t), t))
	out.append(ctrl[n - 1])
	return out


# ---------------------------------------------------------------------------- extrusion
static func _signed_area(poly: PackedVector2Array) -> float:
	var a := 0.0
	for i in poly.size():
		var p := poly[i]
		var q := poly[(i + 1) % poly.size()]
		a += p.x * q.y - q.x * p.y
	return a * 0.5


## Miter-inset polygon (positive d shrinks).
static func inset_polygon(poly: PackedVector2Array, d: float) -> PackedVector2Array:
	var n := poly.size()
	var ccw := _signed_area(poly) > 0.0
	var out := PackedVector2Array()
	for i in n:
		var p0 := poly[(i - 1 + n) % n]
		var p1 := poly[i]
		var p2 := poly[(i + 1) % n]
		var e0 := (p1 - p0).normalized()
		var e1 := (p2 - p1).normalized()
		var n0 := Vector2(-e0.y, e0.x) if ccw else Vector2(e0.y, -e0.x)
		var n1 := Vector2(-e1.y, e1.x) if ccw else Vector2(e1.y, -e1.x)
		var m := (n0 + n1)
		if m.length() < 1e-6:
			m = n0
		m = m.normalized()
		var k := maxf(m.dot(n0), 0.35)
		out.append(p1 + m * d / k)
	return out


## Extrude a 2D polygon (local XY) along +Z from z0 to z1, with optional bevel
## on both caps. smooth_deg: side-wall edges below this angle are smoothed.
func extrude(poly: PackedVector2Array, z0: float, z1: float, bevel: float = 0.0,
		smooth_deg: float = 30.0, cap_front: bool = true, cap_back: bool = true) -> void:
	var n := poly.size()
	if n < 3:
		return
	var b := minf(bevel, (z1 - z0) * 0.45)
	var inner := inset_polygon(poly, b) if b > 0.0 else poly
	var tris := Geometry2D.triangulate_polygon(inner)
	var ccw := _signed_area(poly) > 0.0
	# caps
	if cap_front:
		var nf := Vector3(0, 0, 1)
		for i in range(0, tris.size(), 3):
			var a := inner[tris[i]]
			var bb := inner[tris[i + 1]]
			var c := inner[tris[i + 2]]
			var A := Vector3(a.x, a.y, z1)
			var B := Vector3(bb.x, bb.y, z1)
			var C := Vector3(c.x, c.y, z1)
			tri(A, B, C, nf, nf, nf, proj_uv(A, nf), proj_uv(B, nf), proj_uv(C, nf), flat_wear, flat_wear, flat_wear)
	if cap_back:
		var nb := Vector3(0, 0, -1)
		for i in range(0, tris.size(), 3):
			var a := inner[tris[i]]
			var bb := inner[tris[i + 1]]
			var c := inner[tris[i + 2]]
			var A := Vector3(a.x, a.y, z0)
			var B := Vector3(bb.x, bb.y, z0)
			var C := Vector3(c.x, c.y, z0)
			tri(A, B, C, nb, nb, nb, proj_uv(A, nb), proj_uv(B, nb), proj_uv(C, nb), flat_wear, flat_wear, flat_wear)
	# outward edge normals
	var edge_n: Array[Vector2] = []
	for i in n:
		var e := (poly[(i + 1) % n] - poly[i]).normalized()
		edge_n.append(Vector2(e.y, -e.x) if ccw else Vector2(-e.y, e.x))
	var cos_s := cos(deg_to_rad(smooth_deg))
	var vn: Array[Vector2] = []  # per-vertex smoothed normal (or zero = hard)
	for i in n:
		var prev := edge_n[(i - 1 + n) % n]
		var cur := edge_n[i]
		vn.append((prev + cur).normalized() if prev.dot(cur) > cos_s else Vector2.ZERO)
	var perim := 0.0
	for i in n:
		var p := poly[i]
		var q := poly[(i + 1) % n]
		var L := p.distance_to(q)
		var na := vn[i] if vn[i] != Vector2.ZERO else edge_n[i]
		var nb2 := vn[(i + 1) % n] if vn[(i + 1) % n] != Vector2.ZERO else edge_n[i]
		var NA := Vector3(na.x, na.y, 0)
		var NB := Vector3(nb2.x, nb2.y, 0)
		var za := z0 + b
		var zb := z1 - b
		var u0 := perim * uv_mul
		var u1 := (perim + L) * uv_mul
		tri(Vector3(p.x, p.y, za), Vector3(q.x, q.y, za), Vector3(q.x, q.y, zb), NA, NB, NB,
				Vector2(u0, -za * uv_mul), Vector2(u1, -za * uv_mul), Vector2(u1, -zb * uv_mul), 0.0, 0.0, 0.0)
		tri(Vector3(p.x, p.y, za), Vector3(q.x, q.y, zb), Vector3(p.x, p.y, zb), NA, NB, NA,
				Vector2(u0, -za * uv_mul), Vector2(u1, -zb * uv_mul), Vector2(u0, -zb * uv_mul), 0.0, 0.0, 0.0)
		if b > 0.0:
			var pi := inner[i]
			var qi := inner[(i + 1) % n]
			var CA := (NA + Vector3(0, 0, 1)).normalized()
			var CB := (NB + Vector3(0, 0, 1)).normalized()
			if cap_front:
				tri(Vector3(p.x, p.y, zb), Vector3(q.x, q.y, zb), Vector3(qi.x, qi.y, z1), CA, CB, CB,
						Vector2(u0, -zb * uv_mul), Vector2(u1, -zb * uv_mul), Vector2(u1, -z1 * uv_mul), 1.0, 1.0, 1.0)
				tri(Vector3(p.x, p.y, zb), Vector3(qi.x, qi.y, z1), Vector3(pi.x, pi.y, z1), CA, CB, CA,
						Vector2(u0, -zb * uv_mul), Vector2(u1, -z1 * uv_mul), Vector2(u0, -z1 * uv_mul), 1.0, 1.0, 1.0)
			var DA := (NA + Vector3(0, 0, -1)).normalized()
			var DB := (NB + Vector3(0, 0, -1)).normalized()
			if cap_back:
				tri(Vector3(pi.x, pi.y, z0), Vector3(qi.x, qi.y, z0), Vector3(q.x, q.y, za), DA, DB, DB,
						Vector2(u0, -z0 * uv_mul), Vector2(u1, -z0 * uv_mul), Vector2(u1, -za * uv_mul), 1.0, 1.0, 1.0)
				tri(Vector3(pi.x, pi.y, z0), Vector3(q.x, q.y, za), Vector3(p.x, p.y, za), DA, DB, DA,
						Vector2(u0, -z0 * uv_mul), Vector2(u1, -za * uv_mul), Vector2(u0, -za * uv_mul), 1.0, 1.0, 1.0)
		perim += L


## Rounded rectangle polygon centred at origin.
static func rrect(w: float, h: float, r: float, seg: int = 4) -> PackedVector2Array:
	var out := PackedVector2Array()
	r = minf(r, minf(w, h) * 0.5 - 1e-4)
	var hw := w * 0.5
	var hh := h * 0.5
	var centers := [Vector2(hw - r, hh - r), Vector2(-hw + r, hh - r), Vector2(-hw + r, -hh + r), Vector2(hw - r, -hh + r)]
	for c in 4:
		for k in seg + 1:
			var a := PI * 0.5 * c + PI * 0.5 * float(k) / seg
			out.append(centers[c] + Vector2(cos(a), sin(a)) * r)
	return out


static func circle_poly(r: float, seg: int = 16, phase: float = 0.0) -> PackedVector2Array:
	var out := PackedVector2Array()
	for k in seg:
		var a := phase + TAU * float(k) / seg
		out.append(Vector2(cos(a), sin(a)) * r)
	return out


# ---------------------------------------------------------------------------- merge
## Appends another builder's geometry (already in its own space) transformed by t.
func append_builder(other: RefCounted, t: Transform3D = Transform3D.IDENTITY) -> void:
	var nbm := t.basis.inverse().transposed()
	for k in other.surfs:
		var src: Surf = other.surfs[k]
		var dst: Surf = surfs.get(k)
		if dst == null:
			dst = Surf.new()
			surfs[k] = dst
		var full := xf * t
		var fnb := xf.basis.inverse().transposed() * nbm
		for i in src.verts.size():
			dst.verts.append(full * src.verts[i])
			dst.norms.append((fnb * src.norms[i]).normalized())
		dst.uvs.append_array(src.uvs)
		dst.cols.append_array(src.cols)
		dst.uv2s.append_array(src.uv2s)


# ---------------------------------------------------------------------------- commit
## Builds an ArrayMesh. materials: slot -> Material. Surfaces sorted by slot name
## (stable order); each surface is named after its slot.
func commit(materials: Dictionary = {}, with_tangents: bool = true) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var keys := surfs.keys()
	keys.sort_custom(func(a, b): return String(a) < String(b))
	for k in keys:
		var s: Surf = surfs[k]
		if s.verts.is_empty():
			continue
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for i in s.verts.size():
			st.set_color(s.cols[i])
			st.set_normal(s.norms[i])
			st.set_uv(s.uvs[i])
			st.set_uv2(s.uv2s[i])
			st.add_vertex(s.verts[i])
		st.index()
		if with_tangents:
			st.generate_tangents()
		st.commit(mesh)
		var idx := mesh.get_surface_count() - 1
		mesh.surface_set_name(idx, String(k))
		if materials.has(k):
			mesh.surface_set_material(idx, materials[k])
	return mesh


func clear() -> void:
	surfs.clear()
	reset_xf()
