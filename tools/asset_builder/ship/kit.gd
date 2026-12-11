extends RefCounted
## ============================================================================
##  Ship construction kit: paneled walls (doors, portholes, features),
##  corridor bays (ribs, coves with light strips, floor trench with grate,
##  pipes with flanges, sagging cable bundles), door frames, floors, ceilings.
##  All functions write into a MeshBuilder (mb) and register colliders /
##  nav obstacles / lights in the build context (ctx).
## ============================================================================

const MB := preload("res://tools/asset_builder/lib/mesh_builder.gd")
const MAT := preload("res://tools/asset_builder/lib/materials.gd")

const PAL := {
	"cream": "e3dcc6", "cream_d": "c9c0a6", "mint": "6c9a8c", "mint_d": "4f7468",
	"grey": "8c959c", "grey_l": "b9bfc3", "grey_d": "5a6167", "dark": "3a3f44", "darker": "25282b",
	"steel": "b0b4b8", "black": "1d1e20", "red": "a52420", "yellow": "d39f1c",
	"blue": "2b5aa3", "green": "3b8848", "orange": "c95e1a", "white": "efede6",
	"olive": "66704c", "olive_d": "4b5338", "copper": "c27846", "brass": "b58e3a", "navy": "27344e",
	"rubber": "2a2b2d", "floor": "a2a6aa", "teal": "3e8d93", "beige": "c6b28c", "hull": "4a4f55",
	"bluegrey": "7d8d9c", "sand": "b9a27a",
}


static func pal(n: String) -> Color:
	return Color(PAL[n]).srgb_to_linear()


## Wall frame from two points on the floor line and the interior normal.
## Returns [Transform3D, length]; local x = along wall, y = up, z = normal.
static func wall_frame(a: Vector3, b: Vector3, normal: Vector3) -> Array:
	var x := (b - a)
	x.y = 0.0
	var L := x.length()
	x = x / L
	var z := normal.normalized()
	var y := z.cross(x)
	var origin := a
	if y.y < 0.0:
		x = -x
		origin = b
		y = z.cross(x)
	return [Transform3D(Basis(x, y, z), origin), L]


## Rectangle [u0,u1]x[y0,y1] at depth z (local), minus holes (Rect2 in u/y),
## subdivided to <= cell metres for AO. normal_sign = +1 faces +z.
static func holed_rect(mb: MB, u0: float, u1: float, y0: float, y1: float, z: float, holes: Array,
		normal_sign: float = 1.0, cell: float = 1.0) -> void:
	var xs: Array[float] = [u0, u1]
	var ys: Array[float] = [y0, y1]
	for h: Rect2 in holes:
		for v in [h.position.x, h.end.x]:
			if v > u0 and v < u1:
				xs.append(v)
		for v in [h.position.y, h.end.y]:
			if v > y0 and v < y1:
				ys.append(v)
	xs.sort()
	ys.sort()
	xs = _subdivide(xs, cell)
	ys = _subdivide(ys, cell)
	var n := Vector3(0, 0, normal_sign)
	for i in xs.size() - 1:
		for j in ys.size() - 1:
			var a := xs[i]
			var b := xs[i + 1]
			var c := ys[j]
			var d := ys[j + 1]
			if b - a < 1e-4 or d - c < 1e-4:
				continue
			var mid := Vector2((a + b) * 0.5, (c + d) * 0.5)
			var inside := false
			for h: Rect2 in holes:
				if h.has_point(mid):
					inside = true
					break
			if inside:
				continue
			var p0 := Vector3(a, c, z)
			var p1 := Vector3(b, c, z)
			var p2 := Vector3(b, d, z)
			var p3 := Vector3(a, d, z)
			mb.quad(p0, p1, p2, p3, n, mb.proj_uv(p0, n), mb.proj_uv(p1, n), mb.proj_uv(p2, n), mb.proj_uv(p3, n), 0.0)


static func _subdivide(v: Array[float], cell: float) -> Array[float]:
	var out: Array[float] = []
	for i in v.size():
		if i > 0:
			var a := v[i - 1]
			var b := v[i]
			if b - a < 1e-5:
				continue
			var n := int(ceil((b - a) / cell))
			for k in range(1, n):
				out.append(a + (b - a) * k / n)
		if out.is_empty() or absf(out[out.size() - 1] - v[i]) > 1e-5:
			out.append(v[i])
	out.sort()
	return out


## Free spans of [a, b] after removing `cuts` (Array of Vector2 ranges).
static func spans(a: float, b: float, cuts: Array) -> Array:
	var out := [Vector2(a, b)]
	for c: Vector2 in cuts:
		var nxt := []
		for s: Vector2 in out:
			if c.y <= s.x or c.x >= s.y:
				nxt.append(s)
				continue
			if c.x > s.x:
				nxt.append(Vector2(s.x, c.x))
			if c.y < s.y:
				nxt.append(Vector2(c.y, s.y))
		out = nxt
	return out.filter(func(s: Vector2) -> bool: return s.y - s.x > 0.05)


## Splits a span into panel ranges of width <= pw.
static func panels(span: Vector2, pw: float) -> Array:
	var n := maxi(1, int(ceil((span.y - span.x) / pw - 0.01)))
	var out := []
	for i in n:
		out.append(Vector2(span.x + (span.y - span.x) * i / n, span.x + (span.y - span.x) * (i + 1) / n))
	return out


static func bolt(mb: MB, p: Vector3, n: Vector3, r: float = 0.012, h: float = 0.008, sides: int = 6) -> void:
	mb.cylinder(p, p + n * h, r, sides, false, true, r * 0.25)


# ============================================================================ walls
## Paneled wall. frame/L from wall_frame(). Openings/features use local u.
## style keys: lower (Color), upper (Color), panel_w, rail (bool), top (y of
##   paneling top), padded (bool), kick (bool), base (Color)
## openings: Array of Rect2(u0, y0, w, h)  (doors: cut through)
## features: Array of Dictionary {type, u, ...} built inside the upper zone.
static func wall(mb: MB, frame: Transform3D, L: float, H: float, style: Dictionary, openings: Array = [],
		features: Array = [], thickness: float = 0.24, exterior: bool = false) -> void:
	mb.push(frame)
	var lower: Color = style.get("lower", pal("mint"))
	var upper: Color = style.get("upper", pal("cream"))
	var base: Color = style.get("base", pal("darker"))
	var pw: float = style.get("panel_w", 1.2)
	var top: float = style.get("top", H)
	var rail_y: float = style.get("rail_y", 1.0)
	var holes := []
	for o: Rect2 in openings:
		holes.append(o)
	var feat_cuts := []
	for f: Dictionary in features:
		var fw: float = f.get("w", 0.8)
		feat_cuts.append(Vector2(f["u"] - fw * 0.5, f["u"] + fw * 0.5))
		if f["type"] == "porthole":
			var s: float = f.get("size", 0.62)
			var cy: float = f.get("y", 1.62)
			holes.append(Rect2(f["u"] - s * 0.5, cy - s * 0.5, s, s))
	# backing plane (seams read dark) + exterior hull face
	mb.mat(&"painted", base)
	holed_rect(mb, 0.0, L, 0.0, H, 0.0, holes, 1.0, 1.2)
	if exterior:
		mb.mat(&"painted", pal("hull"))
		holed_rect(mb, -0.2, L + 0.2, -0.35, H + 0.35, -thickness, holes, -1.0, 2.0)
	var door_cuts := []
	for o: Rect2 in openings:
		door_cuts.append(Vector2(o.position.x - 0.16, o.end.x + 0.16))
	var g := 0.006
	# kick plates + lower panels + rail
	for sp: Vector2 in spans(0.0, L, door_cuts):
		if style.get("kick", true):
			mb.mat(&"metal", pal("grey_d"))
			mb.box_from_to(Vector3(sp.x, 0.0, 0.0), Vector3(sp.y, 0.14, 0.032), 0.006)
		for p: Vector2 in panels(sp, pw):
			if style.get("padded", false):
				mb.mat(&"padded", lower)
			else:
				mb.mat(&"painted", lower)
			mb.box_from_to(Vector3(p.x + g, 0.15, 0.0), Vector3(p.y - g, rail_y - 0.01, 0.028), 0.01)
		if style.get("rail", true):
			mb.mat(&"rubber", pal("rubber"))
			mb.box_from_to(Vector3(sp.x, rail_y, 0.0), Vector3(sp.y, rail_y + 0.09, 0.03), 0.008)
			mb.mat(&"metal", pal("steel"))
			var ry := rail_y + 0.045
			mb.cylinder(Vector3(sp.x + 0.05, ry, 0.085), Vector3(sp.y - 0.05, ry, 0.085), 0.019, 10, true, true, 0.004)
			var nb := maxi(2, int(ceil((sp.y - sp.x) / 1.1)) + 1)
			for k in nb:
				var u := lerpf(sp.x + 0.15, sp.y - 0.15, float(k) / (nb - 1))
				mb.box_from_to(Vector3(u - 0.02, ry - 0.012, 0.03), Vector3(u + 0.02, ry + 0.012, 0.075), 0.004)
	# upper panels (features take their own slots)
	var up_cuts := door_cuts.duplicate()
	up_cuts.append_array(feat_cuts)
	var y_up := rail_y + (0.1 if style.get("rail", true) else 0.0)
	for sp: Vector2 in spans(0.0, L, up_cuts):
		for p: Vector2 in panels(sp, pw):
			if style.get("padded", false):
				mb.mat(&"padded", upper)
			else:
				mb.mat(&"painted", upper)
			mb.box_from_to(Vector3(p.x + g, y_up + 0.01, 0.0), Vector3(p.y - g, top - 0.01, 0.024), 0.012)
	for f: Dictionary in features:
		_feature(mb, f, y_up, top, upper, thickness, exterior)
	mb.pop()


static func _feature(mb: MB, f: Dictionary, y0: float, y1: float, upper: Color, thickness: float, exterior: bool) -> void:
	var u: float = f["u"]
	var fw: float = f.get("w", 0.8)
	var t: String = f["type"]
	var g := 0.006
	match t:
		"porthole":
			var s: float = f.get("size", 0.62)
			var cy: float = f.get("y", 1.62)
			# filler panels above/below the square hole
			mb.mat(&"painted", upper)
			mb.box_from_to(Vector3(u - fw * 0.5 + g, y0 + 0.01, 0.0), Vector3(u + fw * 0.5 - g, cy - s * 0.5, 0.024), 0.01)
			mb.box_from_to(Vector3(u - fw * 0.5 + g, cy + s * 0.5, 0.0), Vector3(u + fw * 0.5 - g, y1 - 0.01, 0.024), 0.01)
			if fw > s + 0.02:
				mb.box_from_to(Vector3(u - fw * 0.5 + g, cy - s * 0.5, 0.0), Vector3(u - s * 0.5, cy + s * 0.5, 0.024), 0.0)
				mb.box_from_to(Vector3(u + s * 0.5, cy - s * 0.5, 0.0), Vector3(u + fw * 0.5 - g, cy + s * 0.5, 0.024), 0.0)
			porthole(mb, Vector3(u, cy, 0.0), s, s * 0.36, thickness, exterior)
		"screen":
			mb.mat(&"painted", upper)
			mb.box_from_to(Vector3(u - fw * 0.5 + g, y0 + 0.01, 0.0), Vector3(u + fw * 0.5 - g, y1 - 0.01, 0.024), 0.012)
			var sw: float = f.get("sw", 0.56)
			var sh: float = f.get("sh", 0.36)
			var cy2: float = f.get("y", 1.62)
			screen_unit(mb, Vector3(u, cy2, 0.024), Vector3.RIGHT, Vector3.UP, sw, sh, f.get("slot", "data1"), f.get("tint", Color(0.35, 1.0, 0.55)))
		"vent":
			mb.mat(&"painted", upper)
			mb.box_from_to(Vector3(u - fw * 0.5 + g, y0 + 0.01, 0.0), Vector3(u + fw * 0.5 - g, y1 - 0.01, 0.024), 0.012)
			vent(mb, Vector3(u, f.get("y", 1.7), 0.024), f.get("vw", 0.5), f.get("vh", 0.3))
		"sign":
			mb.mat(&"painted", upper)
			mb.box_from_to(Vector3(u - fw * 0.5 + g, y0 + 0.01, 0.0), Vector3(u + fw * 0.5 - g, y1 - 0.01, 0.024), 0.012)
			var nm: String = f["name"]
			var hh: float = f.get("h", 0.16)
			var ww := hh * MAT.sign_aspect(nm)
			mb.mat(&"signs_lit" if f.get("lit", false) else &"signs", Color(1, 1, 1))
			mb.atlas_quad(Vector3(u, f.get("y", 1.75), 0.027), Vector3.RIGHT, Vector3.UP, ww, hh, MAT.sign_rect(nm))
		"blank":
			mb.mat(&"painted", upper)
			mb.box_from_to(Vector3(u - fw * 0.5 + g, y0 + 0.01, 0.0), Vector3(u + fw * 0.5 - g, y1 - 0.01, 0.024), 0.012)


## Round porthole in a wall (local frame, axis +z into the room).
static func porthole(mb: MB, c: Vector3, s: float, r: float, thickness: float, exterior: bool) -> void:
	# square-to-circle plate (fills the square hole down to the round opening)
	var n := 32
	var ring: Array[Vector3] = []
	var sq: Array[Vector3] = []
	for k in n + 1:
		var a := TAU * k / n + PI * 0.25
		var d := Vector2(cos(a), sin(a))
		ring.append(c + Vector3(d.x * r, d.y * r, 0.026))
		var m := maxf(absf(d.x), absf(d.y))
		sq.append(c + Vector3(d.x / m * s * 0.5, d.y / m * s * 0.5, 0.026))
	mb.mat(&"painted", pal("grey_l"))
	var nz := Vector3(0, 0, 1)
	for k in n:
		mb.quad(ring[k], ring[k + 1], sq[k + 1], sq[k], nz, mb.proj_uv(ring[k], nz), mb.proj_uv(ring[k + 1], nz),
				mb.proj_uv(sq[k + 1], nz), mb.proj_uv(sq[k], nz))
	# heavy round frame with bolts
	mb.mat(&"metal", pal("grey"))
	mb.push(mb.frame_y(c, Vector3(0, 0, 1)))
	var prof := PackedVector2Array([Vector2(r - 0.004, -thickness - 0.02), Vector2(r - 0.004, 0.03), Vector2(r + 0.02, 0.07),
			Vector2(r + 0.085, 0.07), Vector2(r + 0.105, 0.05), Vector2(r + 0.105, 0.026)])
	# inner tunnel faces inward: reverse first segment by building the ring separately
	var tunnel := PackedVector2Array([Vector2(r, 0.03), Vector2(r, -thickness - 0.02)])
	mb.lathe(tunnel, 28, 10.0)
	mb.lathe(prof.slice(1), 28, 35.0)
	for k in 10:
		var a := TAU * k / 10.0
		bolt(mb, Vector3(cos(a) * (r + 0.06), 0.07, sin(a) * (r + 0.06)), Vector3.UP, 0.011, 0.01)
	mb.pop()
	# glass (two panes) + outer ring when exterior
	mb.mat(&"glass", Color(1, 1, 1))
	mb.push(mb.frame_y(c + Vector3(0, 0, -0.05), Vector3(0, 0, 1)))
	_disc(mb, r, 24)
	mb.pop()
	if exterior:
		mb.mat(&"metal", pal("grey_d"))
		mb.push(mb.frame_y(c + Vector3(0, 0, -thickness), Vector3(0, 0, -1)))
		mb.lathe(PackedVector2Array([Vector2(r + 0.08, 0.0), Vector2(r + 0.08, 0.04), Vector2(r, 0.05)]), 24, 40.0)
		mb.pop()


static func _disc(mb: MB, r: float, seg: int) -> void:
	var n := Vector3.UP
	for k in seg:
		var a0 := TAU * k / seg
		var a1 := TAU * (k + 1) / seg
		var p0 := Vector3(cos(a0) * r, 0, sin(a0) * r)
		var p1 := Vector3(cos(a1) * r, 0, sin(a1) * r)
		mb.tri(Vector3.ZERO, p0, p1, n, n, n, Vector2.ZERO, Vector2(p0.x, p0.z), Vector2(p1.x, p1.z))


## Wall/console mounted screen: bezel box + emissive screen quad (screens atlas slot).
static func screen_unit(mb: MB, c: Vector3, right: Vector3, up: Vector3, w: float, h: float, slot_name: String,
		tint: Color, depth: float = 0.05) -> void:
	var n := right.cross(up).normalized()
	var basis := Basis(right.normalized(), up.normalized(), n)
	mb.push(Transform3D(basis, c))
	mb.mat(&"painted", pal("darker"))
	mb.box(Vector3(0, 0, depth * 0.5), Vector3(w + 0.07, h + 0.07, depth), 0.012)
	mb.mat(&"rubber", pal("black"))
	mb.box(Vector3(0, 0, depth + 0.003), Vector3(w + 0.014, h + 0.014, 0.006), 0.002)
	# small status LEDs on the bezel
	mb.mat(&"led", Color(0.2, 1.0, 0.3))
	mb.uv2_state = Vector2(randf(), 0.0)
	mb.box(Vector3(w * 0.5 + 0.018, -h * 0.5 + 0.01, depth + 0.002), Vector3(0.008, 0.008, 0.004))
	mb.mat(&"led", Color(1.0, 0.55, 0.1))
	mb.uv2_state = Vector2(randf(), 0.7 + randf())
	mb.box(Vector3(w * 0.5 + 0.018, -h * 0.5 + 0.03, depth + 0.002), Vector3(0.008, 0.008, 0.004))
	mb.uv2_state = Vector2(1, 0)
	mb.mat(&"screen", Color(tint.r, tint.g, tint.b, randf()))
	mb.screen_quad(Vector3(0, 0, depth + 0.0065), Vector3.RIGHT, Vector3.UP, w, h, MAT.screen_rect(slot_name))
	mb.pop()


## Slotted vent grille (local frame on a wall, facing +z).
static func vent(mb: MB, c: Vector3, w: float, h: float) -> void:
	mb.mat(&"metal", pal("grey"))
	mb.box(c + Vector3(0, 0, 0.012), Vector3(w + 0.05, h + 0.05, 0.024), 0.008)
	mb.mat(&"painted", pal("black"))
	mb.box(c + Vector3(0, 0, 0.02), Vector3(w, h, 0.012))
	mb.mat(&"metal", pal("grey_l"))
	var n := int(h / 0.035)
	for k in n:
		var y := c.y - h * 0.5 + (k + 0.5) * h / n
		mb.push(Transform3D(Basis(Vector3.RIGHT, deg_to_rad(35.0)), Vector3(c.x, y, c.z + 0.03)))
		mb.box(Vector3.ZERO, Vector3(w - 0.01, 0.026, 0.004))
		mb.pop()
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			bolt(mb, c + Vector3(sx * (w * 0.5 + 0.012), sy * (h * 0.5 + 0.012), 0.024), Vector3(0, 0, 1), 0.007, 0.005)


## Door / bulkhead frame around an opening in a wall frame (local u, y; z into room).
## Protrudes `front` into the room side and `back` out of the other side.
static func door_frame(mb: MB, frame: Transform3D, u0: float, u1: float, h: float, thickness: float,
		sign_front: String = "", sign_back: String = "") -> void:
	mb.push(frame)
	var fw := 0.16
	var zf := 0.1
	var zb := -thickness - 0.1
	mb.mat(&"painted", pal("grey_d"))
	# jambs + header (chamfered heavy frame)
	mb.box_from_to(Vector3(u0 - fw, 0.0, zb), Vector3(u0, h + fw, zf), 0.025)
	mb.box_from_to(Vector3(u1, 0.0, zb), Vector3(u1 + fw, h + fw, zf), 0.025)
	mb.box_from_to(Vector3(u0, h, zb), Vector3(u1, h + fw, zf), 0.025)
	# inner reveal lining (dark metal) so the wall thickness reads solid
	mb.mat(&"metal", pal("dark"))
	mb.box_from_to(Vector3(u0 - 0.002, 0.0, -thickness), Vector3(u0 + 0.01, h, 0.0))
	mb.box_from_to(Vector3(u1 - 0.01, 0.0, -thickness), Vector3(u1 + 0.002, h, 0.0))
	# hazard stripes on both jamb faces (front + back)
	var hz := MAT.sign_rect("trim_hazard")
	mb.mat(&"signs", Color(1, 1, 1))
	for side in [[u0 - fw * 0.5, 1.0, zf + 0.002], [u1 + fw * 0.5, 1.0, zf + 0.002], [u0 - fw * 0.5, -1.0, zb - 0.002], [u1 + fw * 0.5, -1.0, zb - 0.002]]:
		var u: float = side[0]
		var nz: float = side[1]
		var z: float = side[2]
		var p0 := Vector3(u, 0.05, z)
		var p1 := Vector3(u, h + fw - 0.05, z)
		# vertical trim: right axis = up, quad facing +-z
		mb.trim_quad(p0 + Vector3(fw * 0.32 * nz, 0, 0), p1 + Vector3(fw * 0.32 * nz, 0, 0), Vector3(-nz, 0, 0), fw * 0.64, hz, 0.9)
	# threshold plate
	mb.mat(&"metal", pal("steel"))
	mb.box_from_to(Vector3(u0, 0.0, zb + 0.02), Vector3(u1, 0.018, zf - 0.02), 0.006)
	# bolts on the frame faces
	for u in [u0 - fw * 0.5, u1 + fw * 0.5]:
		for k in 5:
			var y := 0.25 + k * (h - 0.3) / 4.0
			bolt(mb, Vector3(u + 0.05, y, zf), Vector3(0, 0, 1), 0.01, 0.007)
	# door pocket slides (rails on the header)
	mb.mat(&"metal", pal("grey_l"))
	mb.box_from_to(Vector3(u0 - 0.05, h + fw, zf - 0.06), Vector3(u1 + 0.05, h + fw + 0.04, zf - 0.02), 0.006)
	# lightbox signs over the door
	if sign_front != "":
		lightbox(mb, Vector3((u0 + u1) * 0.5, h + fw + 0.2, zf), Vector3.RIGHT, Vector3(0, 0, 1), sign_front, 0.2)
	if sign_back != "":
		lightbox(mb, Vector3((u0 + u1) * 0.5, h + fw + 0.2, zb), Vector3.LEFT, Vector3(0, 0, -1), sign_back, 0.2)
	mb.pop()


## Lightbox sign: housing + emissive (signs_lit) face.
static func lightbox(mb: MB, c: Vector3, right: Vector3, normal: Vector3, sign_name: String, h: float) -> void:
	var w := h * MAT.sign_aspect(sign_name)
	var up := normal.cross(right).normalized()
	var basis := Basis(right.normalized(), up, normal.normalized())
	mb.push(Transform3D(basis, c))
	mb.mat(&"painted", pal("darker"))
	mb.box(Vector3(0, 0, 0.035), Vector3(w + 0.04, h + 0.04, 0.07), 0.008)
	mb.mat(&"signs_lit", Color(1, 1, 1))
	mb.atlas_quad(Vector3(0, 0, 0.0705), Vector3.RIGHT, Vector3.UP, w, h, MAT.sign_rect(sign_name))
	mb.pop()


## Flat sign plate (non-emissive) on a surface.
static func sign(mb: MB, c: Vector3, right: Vector3, normal: Vector3, sign_name: String, h: float, plate: bool = true) -> void:
	var w := h * MAT.sign_aspect(sign_name)
	var up := normal.cross(right).normalized()
	var basis := Basis(right.normalized(), up, normal.normalized())
	mb.push(Transform3D(basis, c))
	if plate:
		mb.mat(&"metal", pal("grey"))
		mb.box(Vector3(0, 0, 0.003), Vector3(w + 0.012, h + 0.012, 0.006), 0.002)
	mb.mat(&"signs", Color(1, 1, 1))
	mb.atlas_quad(Vector3(0, 0, 0.0065 if plate else 0.002), Vector3.RIGHT, Vector3.UP, w, h, MAT.sign_rect(sign_name))
	mb.pop()


# ============================================================================ floors / ceilings
## Floor of bevelled plates over [x0,x1]x[z0,z1] at y=0.
static func floor_plates(mb: MB, x0: float, x1: float, z0: float, z1: float, slot: StringName, tint: Color,
		plate: float = 1.2) -> void:
	var nx := maxi(1, int(ceil((x1 - x0) / plate)))
	var nz := maxi(1, int(ceil((z1 - z0) / plate)))
	mb.mat(&"painted", pal("darker"))
	mb.plane(Vector3(x0, -0.03, z0), Vector3(x1 - x0, 0, 0), Vector3(0, 0, z1 - z0), nx, nz, Vector3.UP)
	mb.mat(slot, tint)
	for i in nx:
		for j in nz:
			var a := x0 + (x1 - x0) * i / nx
			var b := x0 + (x1 - x0) * (i + 1) / nx
			var c := z0 + (z1 - z0) * j / nz
			var d := z0 + (z1 - z0) * (j + 1) / nz
			mb.box_from_to(Vector3(a + 0.004, -0.03, c + 0.004), Vector3(b - 0.004, 0.0, d - 0.004), 0.006, 8)


## Ceiling with a panel grid and recessed light panels (positions in XZ).
static func ceiling(mb: MB, x0: float, x1: float, z0: float, z1: float, h: float, lights: Array,
		tint: Color, panel: float = 1.2) -> void:
	mb.mat(&"painted", pal("darker"))
	mb.plane(Vector3(x0, h + 0.03, z0), Vector3(0, 0, z1 - z0), Vector3(x1 - x0, 0, 0), maxi(1, int((z1 - z0) / 1.5)), maxi(1, int((x1 - x0) / 1.5)), Vector3.DOWN)
	var nx := maxi(1, int(ceil((x1 - x0) / panel)))
	var nz := maxi(1, int(ceil((z1 - z0) / panel)))
	for i in nx:
		for j in nz:
			var a := x0 + (x1 - x0) * i / nx
			var b := x0 + (x1 - x0) * (i + 1) / nx
			var c := z0 + (z1 - z0) * j / nz
			var d := z0 + (z1 - z0) * (j + 1) / nz
			var ctr := Vector2((a + b) * 0.5, (c + d) * 0.5)
			var lit := false
			for l: Vector2 in lights:
				if absf(l.x - ctr.x) < (b - a) * 0.5 and absf(l.y - ctr.y) < (d - c) * 0.5:
					lit = true
			mb.mat(&"painted", tint)
			if lit:
				# frame ring + recessed diffuser
				var fw := 0.12
				mb.box_from_to(Vector3(a + 0.005, h, c + 0.005), Vector3(b - 0.005, h + 0.03, c + fw), 0.008)
				mb.box_from_to(Vector3(a + 0.005, h, d - fw), Vector3(b - 0.005, h + 0.03, d - 0.005), 0.008)
				mb.box_from_to(Vector3(a + 0.005, h, c + fw), Vector3(a + fw, h + 0.03, d - fw), 0.008)
				mb.box_from_to(Vector3(b - fw, h, c + fw), Vector3(b - 0.005, h + 0.03, d - fw), 0.008)
				mb.mat(&"light", Color(1, 1, 1))
				mb.box_from_to(Vector3(a + fw, h + 0.012, c + fw), Vector3(b - fw, h + 0.03, d - fw), 0.0, 8)
				mb.mat(&"metal", pal("grey_l"))
				for k in 3:
					var z := lerpf(c + fw, d - fw, (k + 1) / 4.0)
					mb.box_from_to(Vector3(a + fw, h + 0.005, z - 0.006), Vector3(b - fw, h + 0.012, z + 0.006))
			else:
				mb.box_from_to(Vector3(a + 0.005, h, c + 0.005), Vector3(b - 0.005, h + 0.03, d - 0.005), 0.01, 4)
				for sx in [a + 0.05, b - 0.05]:
					for sz in [c + 0.05, d - 0.05]:
						bolt(mb, Vector3(sx, h, sz), Vector3.DOWN, 0.008, 0.004)


# ============================================================================ pipes & cables
## Straight pipe run with flanges at given positions and wall brackets.
static func pipe_run(mb: MB, p0: Vector3, p1: Vector3, r: float, tint: Color, flanges: Array = [],
		brackets: Array = [], bracket_dir: Vector3 = Vector3.ZERO, label: String = "") -> void:
	mb.mat(&"painted", tint)
	mb.cylinder(p0, p1, r, 12, true, true, 0.0)
	var d := (p1 - p0).normalized()
	mb.mat(&"metal", pal("steel"))
	for t in flanges:
		var c := p0.lerp(p1, t)
		mb.cylinder(c - d * 0.018, c + d * 0.018, r * 1.55, 12, true, true, 0.004)
		var bas := mb.frame_y(c, d)
		for k in 6:
			var a := TAU * k / 6.0
			var off := bas.basis * Vector3(cos(a) * r * 1.3, 0, sin(a) * r * 1.3)
			mb.cylinder(c + off - d * 0.028, c + off + d * 0.028, 0.006, 6, true, true)
	if bracket_dir != Vector3.ZERO:
		mb.mat(&"metal", pal("grey_d"))
		for t in brackets:
			var c := p0.lerp(p1, t)
			mb.torus_xf(mb.frame_y(c, d), r + 0.008, 0.007, 12, 6)
			mb.beam(c, c + bracket_dir, 0.03, 0.012, 0.003)
	if label != "":
		var rect := MAT.sign_rect(label)
		mb.mat(&"signs", Color(1, 1, 1))
		for t in [0.33, 0.66]:
			var c := p0.lerp(p1, t)
			# band wrapped around the pipe: lathe with atlas UV (u around = trim repeats)
			mb.push(mb.frame_y(c - d * 0.09, d))
			mb.lathe(PackedVector2Array([Vector2(r + 0.0015, 0.0), Vector2(r + 0.0015, 0.18)]), 12, 10.0,
					Rect2(rect.position.x, rect.position.y, 0.25, rect.size.y))
			mb.pop()


## Bundle of sagging cables between two anchor points (with clamps).
static func cable_bundle(mb: MB, p0: Vector3, p1: Vector3, count: int, sag: float, spread: float, seed: int,
		colors: Array = []) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var d := (p1 - p0).normalized()
	var side := d.cross(Vector3.UP).normalized()
	if side.length() < 0.1:
		side = Vector3.RIGHT
	var cols := colors if not colors.is_empty() else [pal("black"), pal("rubber"), pal("darker"), pal("grey_d"), pal("red"), pal("yellow")]
	for i in count:
		var off := side * (rng.randf_range(-1, 1) * spread) + Vector3.UP * rng.randf_range(-1, 1) * spread * 0.6
		var s := sag * rng.randf_range(0.7, 1.35)
		var pts := MB.catenary(p0 + off, p1 + off, s, 14)
		mb.mat(&"rubber", cols[rng.randi() % cols.size()])
		mb.tube(pts, rng.randf_range(0.007, 0.016), 6, false)
	mb.mat(&"metal", pal("grey_d"))
	for p in [p0, p1]:
		mb.box(p, Vector3(spread * 2.6 + 0.04, spread * 1.8 + 0.03, 0.03) if absf(d.z) > 0.5 else Vector3(0.03, spread * 1.8 + 0.03, spread * 2.6 + 0.04), 0.004)


# ============================================================================ corridor
## One corridor along Z (x in [-hw, hw]) from z0 to z1. opts:
##   doors_left/doors_right: Array of Vector2(z0, z1) openings
##   feats_left/feats_right: Array of Dictionary features (with key "z")
##   lamp_every: float, rib_every: float
static func corridor(mb: MB, ctx: Object, zone: String, z0: float, z1: float, hw: float, h: float, opts: Dictionary) -> void:
	var cove_d := 0.34
	var cove_h := 0.38
	var wall_top := h - cove_h
	var trench := 0.42
	var doors_l: Array = opts.get("doors_left", [])
	var doors_r: Array = opts.get("doors_right", [])
	var all_doors := doors_l + doors_r
	# ---- floor: side plates + trench with grate, light strip and cables
	for sx in [-1.0, 1.0]:
		var xa: float = sx * trench
		var xb: float = sx * hw
		floor_plates(mb, minf(xa, xb), maxf(xa, xb), z0, z1, &"floor", pal("floor"), 1.0)
	mb.mat(&"painted", pal("darker"))
	mb.plane(Vector3(-trench, -0.3, z0), Vector3(2 * trench, 0, 0), Vector3(0, 0, z1 - z0), 2, maxi(1, int((z1 - z0) / 1.0)), Vector3.UP)
	for sx in [-1.0, 1.0]:
		mb.mat(&"painted", pal("dark"))
		var xw: float = sx * trench
		mb.plane(Vector3(xw, -0.3, z0), Vector3(0, 0.3, 0), Vector3(0, 0, z1 - z0), 1, maxi(1, int((z1 - z0) / 1.0)), Vector3(-sx, 0, 0))
		mb.mat(&"metal", pal("grey_d"))
		mb.box_from_to(Vector3(xw - 0.025 * sx, -0.035, z0), Vector3(xw + 0.01 * sx, 0.0, z1), 0.004)
	mb.mat(&"grate", pal("grey"))
	mb.plane(Vector3(-trench, -0.01, z0), Vector3(2 * trench, 0, 0), Vector3(0, 0, z1 - z0), 1, maxi(1, int((z1 - z0) / 2.0)), Vector3.UP)
	mb.mat(&"metal", pal("grey_d"))
	var nbar := int((z1 - z0) / 1.0)
	for k in nbar + 1:
		var z := lerpf(z0 + 0.02, z1 - 0.02, float(k) / maxi(nbar, 1))
		mb.box_from_to(Vector3(-trench, -0.05, z - 0.02), Vector3(trench, -0.012, z + 0.02))
	# under-floor light strip + cables
	mb.mat(&"light", Color(0.55, 0.8, 1.0))
	mb.box_from_to(Vector3(-trench + 0.03, -0.29, z0 + 0.1), Vector3(-trench + 0.07, -0.27, z1 - 0.1))
	for i in 4:
		var x := -0.18 + i * 0.12
		var y := -0.27 + (i % 2) * 0.02
		mb.mat(&"rubber", [pal("black"), pal("red"), pal("rubber"), pal("yellow")][i])
		var pts := PackedVector3Array()
		var n := int((z1 - z0) / 0.6) + 1
		for k in n + 1:
			var z := lerpf(z0, z1, float(k) / n)
			pts.append(Vector3(x + sin(z * 1.7 + i) * 0.02, y + 0.01 * sin(z * 2.3 + i * 2.0), z))
		mb.tube(pts, 0.018 + 0.006 * (i % 2), 6, false)
	# ---- walls
	var feats_l: Array = opts.get("feats_left", [])
	var feats_r: Array = opts.get("feats_right", [])
	var style := {"lower": pal("mint"), "upper": pal("cream"), "top": wall_top, "panel_w": 1.0}
	for sx in [-1.0, 1.0]:
		var fr: Array = wall_frame(Vector3(sx * hw, 0, z0), Vector3(sx * hw, 0, z1), Vector3(-sx, 0, 0))
		var xf: Transform3D = fr[0]
		var L: float = fr[1]
		var openings := []
		for dz: Vector2 in (doors_l if sx < 0 else doors_r):
			var ua := (Vector3(sx * hw, 0, dz.x) - xf.origin).dot(xf.basis.x)
			var ub := (Vector3(sx * hw, 0, dz.y) - xf.origin).dot(xf.basis.x)
			openings.append(Rect2(minf(ua, ub), 0, absf(ub - ua), 2.35))
		var feats := []
		for f: Dictionary in (feats_l if sx < 0 else feats_r):
			var ff := f.duplicate()
			ff["u"] = (Vector3(sx * hw, 0, f["z"]) - xf.origin).dot(xf.basis.x)
			feats.append(ff)
		wall(mb, xf, L, wall_top, style, openings, feats, 0.24, opts.get("exterior", false))
		var dsigns: Array = opts.get("door_signs_left" if sx < 0 else "door_signs_right", [])
		for i in openings.size():
			var o: Rect2 = openings[i]
			var sg: Array = dsigns[i] if i < dsigns.size() else ["", ""]
			door_frame(mb, xf, o.position.x, o.end.x, o.size.y, 0.24, sg[0], sg[1])
	# ---- coves (slanted) with light strips, ceiling with cable tray
	var bay: float = opts.get("rib_every", 1.9)
	var nb := maxi(1, int(round((z1 - z0) / bay)))
	var bays := []
	for k in nb:
		bays.append(Vector2(lerpf(z0, z1, float(k) / nb), lerpf(z0, z1, float(k + 1) / nb)))
	for sx in [-1.0, 1.0]:
		var a := Vector3(sx * hw, wall_top, 0)
		var b := Vector3(sx * (hw - cove_d), h, 0)
		var n := Vector3(-sx * cove_h, -cove_d, 0).normalized()
		for k in bays.size():
			var bz: Vector2 = bays[k]
			var lit := (k + (0 if sx < 0 else 1)) % 2 == 0
			mb.mat(&"painted", pal("cream_d"))
			var g := 0.008
			var pa := Vector3(a.x, a.y, bz.x + g)
			var pb := Vector3(a.x, a.y, bz.y - g)
			var pc := Vector3(b.x, b.y, bz.y - g)
			var pd := Vector3(b.x, b.y, bz.x + g)
			if lit:
				# diffuser strip in the middle of the cove panel
				var m0 := pa.lerp(pd, 0.3)
				var m1 := pa.lerp(pd, 0.7)
				var m0b := pb.lerp(pc, 0.3)
				var m1b := pb.lerp(pc, 0.7)
				mb.quad(pa, pb, m0b, m0, n, mb.proj_uv(pa, n), mb.proj_uv(pb, n), mb.proj_uv(m0b, n), mb.proj_uv(m0, n))
				mb.quad(m1, m1b, pc, pd, n, mb.proj_uv(m1, n), mb.proj_uv(m1b, n), mb.proj_uv(pc, n), mb.proj_uv(pd, n))
				mb.mat(&"light", Color(1, 1, 1))
				var inset := -n * 0.012
				mb.quad(m0 + inset + Vector3(0, 0, 0.05), m0b + inset - Vector3(0, 0, 0.05), m1b + inset - Vector3(0, 0, 0.05), m1 + inset + Vector3(0, 0, 0.05), n,
						Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1))
				mb.mat(&"metal", pal("grey"))
				mb.beam(m0 + Vector3(0, 0, 0.03), m0b - Vector3(0, 0, 0.03), 0.02, 0.02, 0.004)
				mb.beam(m1 + Vector3(0, 0, 0.03), m1b - Vector3(0, 0, 0.03), 0.02, 0.02, 0.004)
			else:
				mb.quad(pa, pb, pc, pd, n, mb.proj_uv(pa, n), mb.proj_uv(pb, n), mb.proj_uv(pc, n), mb.proj_uv(pd, n))
			mb.mat(&"painted", pal("darker"))
			mb.quad(Vector3(a.x, a.y, bz.x) - n * 0.02, Vector3(a.x, a.y, bz.y) - n * 0.02, Vector3(b.x, b.y, bz.y) - n * 0.02, Vector3(b.x, b.y, bz.x) - n * 0.02, n,
					Vector2.ZERO, Vector2(1, 0), Vector2(1, 1), Vector2(0, 1))
	# ceiling panels + central cable tray channel
	var ch := 0.3
	for k in bays.size():
		var bz: Vector2 = bays[k]
		mb.mat(&"painted", pal("cream"))
		for sx in [-1.0, 1.0]:
			var xa: float = sx * ch
			var xb: float = sx * (hw - cove_d)
			mb.box_from_to(Vector3(minf(xa, xb) + 0.006, h, bz.x + 0.008), Vector3(maxf(xa, xb) - 0.006, h + 0.03, bz.y - 0.008), 0.01, 4)
	mb.mat(&"painted", pal("dark"))
	mb.plane(Vector3(-ch, h + 0.22, z0), Vector3(0, 0, z1 - z0), Vector3(2 * ch, 0, 0), maxi(1, int((z1 - z0) / 1.5)), 1, Vector3.DOWN)
	for sx in [-1.0, 1.0]:
		mb.plane(Vector3(sx * ch, h, z0), Vector3(0, 0.22, 0), Vector3(0, 0, z1 - z0), 1, maxi(1, int((z1 - z0) / 1.5)), Vector3(-sx, 0, 0))
	mb.mat(&"grate", pal("grey_l"))
	mb.plane(Vector3(-ch + 0.03, h + 0.12, z0), Vector3(0, 0, z1 - z0), Vector3(2 * ch - 0.06, 0, 0), maxi(1, int((z1 - z0) / 2.0)), 1, Vector3.DOWN)
	for i in 5:
		var x := -0.2 + i * 0.1
		mb.mat(&"rubber", [pal("black"), pal("grey_d"), pal("orange"), pal("black"), pal("blue")][i])
		var pts := PackedVector3Array()
		var n := int((z1 - z0) / 0.5) + 1
		for k in n + 1:
			var z := lerpf(z0, z1, float(k) / n)
			pts.append(Vector3(x + 0.015 * sin(z * 2.1 + i), h + 0.15 + 0.012 * (i % 2), z))
		mb.tube(pts, 0.014 + 0.004 * (i % 3), 6, false)
	# ---- ribs at bay boundaries (skip inside door openings)
	for k in bays.size() + 1:
		var z := lerpf(z0, z1, float(k) / nb)
		var blocked := false
		for dz: Vector2 in all_doors:
			if z > dz.x - 0.35 and z < dz.y + 0.35:
				blocked = true
		if k == 0 or k == bays.size():
			continue
		rib(mb, z, hw, h, wall_top, cove_d, blocked, doors_l, doors_r)
	# ---- pipes along the left cove corner, cable bundle on the right
	var py := wall_top - 0.16
	var fl := []
	var br := []
	for k in bays.size() + 1:
		fl.append(float(k) / nb)
		if k < bays.size():
			br.append((k + 0.5) / nb)
	pipe_run(mb, Vector3(-hw + 0.075, py, z0), Vector3(-hw + 0.075, py, z1), 0.045, pal("blue"), fl, br, Vector3(-0.07, 0, 0), "trim_pipe_o2")
	pipe_run(mb, Vector3(-hw + 0.075, py - 0.13, z0), Vector3(-hw + 0.075, py - 0.13, z1), 0.032, pal("green"), fl, br, Vector3(-0.07, 0, 0), "trim_pipe_water")
	for k in bays.size():
		var bz: Vector2 = bays[k]
		var y := wall_top - 0.12
		cable_bundle(mb, Vector3(hw - 0.08, y, bz.x + 0.1), Vector3(hw - 0.08, y, bz.y - 0.1), 4, 0.07, 0.035, k * 13 + int(z0 * 7))
	# ---- lights
	var lamp_every: float = opts.get("lamp_every", 4.0)
	var nl := maxi(1, int(round((z1 - z0) / lamp_every)))
	for k in nl:
		var z := lerpf(z0, z1, (k + 0.5) / nl)
		ctx.add_light(zone, "main", Vector3(0, h - 0.45, z), {"range": 5.6, "energy": 1.25})
	ctx.add_light(zone, "emergency", Vector3(0, h - 0.3, (z0 + z1) * 0.5), {"range": maxf(5.0, (z1 - z0) * 0.6), "energy": 0.9})


## U-shaped structural rib (walls + coves + ceiling) at z.
static func rib(mb: MB, z: float, hw: float, h: float, wall_top: float, cove_d: float, skip_walls: bool,
		doors_l: Array, doors_r: Array) -> void:
	var t := 0.17
	var dpt := 0.11
	mb.mat(&"metal", pal("dark"))
	for sx in [-1.0, 1.0]:
		var blocked := false
		for dz: Vector2 in (doors_l if sx < 0 else doors_r):
			if z > dz.x - 0.4 and z < dz.y + 0.4:
				blocked = true
		if not blocked:
			var xa: float = sx * hw
			var xb: float = sx * (hw - dpt)
			mb.box_from_to(Vector3(minf(xa, xb), 0.0, z - t * 0.5), Vector3(maxf(xa, xb), wall_top, z + t * 0.5), 0.018)
			# bolts on the rib face
			for k in 6:
				var y := 0.3 + k * (wall_top - 0.5) / 5.0
				bolt(mb, Vector3(xb, y, z - 0.045), Vector3(-sx, 0, 0), 0.011, 0.008)
				bolt(mb, Vector3(xb, y, z + 0.045), Vector3(-sx, 0, 0), 0.011, 0.008)
			# foot plate
			mb.box_from_to(Vector3(minf(xa, xb + -sx * 0.05), 0.0, z - t * 0.7), Vector3(maxf(xa, xb + -sx * 0.05), 0.03, z + t * 0.7), 0.006)
		# cove diagonal
		var a := Vector3(sx * (hw - dpt * 0.5), wall_top, z)
		var b := Vector3(sx * (hw - cove_d - dpt * 0.2), h - dpt * 0.5, z)
		mb.beam(a, b, t, dpt, 0.015, Vector3(0, 0, 1))
	mb.box_from_to(Vector3(-(hw - cove_d), h - dpt, z - t * 0.5), Vector3(hw - cove_d, h, z + t * 0.5), 0.018)
	# small rib lamp (amber marker light) on top beam
	mb.mat(&"led", Color(1.0, 0.6, 0.25))
	mb.box(Vector3(0, h - dpt - 0.008, z), Vector3(0.12, 0.016, 0.05), 0.004)
