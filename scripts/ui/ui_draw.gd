class_name UIDraw
extends RefCounted
## Vector drawing helpers for custom-drawn widgets (crisp at any resolution).


## Rectangle with 45 degree cuts on the top-left and bottom-right corners
## (the house style of the theme's StyleBoxFlat panels).
static func chamfer_rect(r: Rect2, cut: float) -> PackedVector2Array:
	var c := minf(cut, minf(r.size.x, r.size.y) * 0.5)
	return PackedVector2Array([
		Vector2(r.position.x + c, r.position.y),
		Vector2(r.end.x, r.position.y),
		Vector2(r.end.x, r.end.y - c),
		Vector2(r.end.x - c, r.end.y),
		Vector2(r.position.x, r.end.y),
		Vector2(r.position.x, r.position.y + c),
	])


## Parallelogram slanted to the right by `slant` (used by progress bars).
static func slant_rect(r: Rect2, slant: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(r.position.x + slant, r.position.y),
		Vector2(r.end.x, r.position.y),
		Vector2(r.end.x - slant, r.end.y),
		Vector2(r.position.x, r.end.y),
	])


static func closed(points: PackedVector2Array) -> PackedVector2Array:
	var out := points.duplicate()
	if out.size() > 0:
		out.append(out[0])
	return out


## Filled ring sector (thick arc) as a polygon. Angles in radians, 0 = right,
## growing clockwise on screen (y down).
static func ring_sector(center: Vector2, r_in: float, r_out: float, a0: float, a1: float, segments: int = 24) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var n := maxi(segments, 2)
	for i in n + 1:
		var a := lerpf(a0, a1, float(i) / n)
		pts.append(center + Vector2(cos(a), sin(a)) * r_out)
	for i in range(n, -1, -1):
		var a := lerpf(a0, a1, float(i) / n)
		pts.append(center + Vector2(cos(a), sin(a)) * r_in)
	return pts


## Draws a progress ring starting at 12 o'clock, clockwise.
static func progress_ring(ci: CanvasItem, center: Vector2, radius: float, width: float, t: float, color: Color, bg: Color = Color(0, 0, 0, 0)) -> void:
	if bg.a > 0.0:
		ci.draw_arc(center, radius, 0.0, TAU, 64, bg, width, true)
	var tt := clampf(t, 0.0, 1.0)
	if tt <= 0.0:
		return
	var start := -PI * 0.5
	ci.draw_arc(center, radius, start, start + TAU * tt, maxi(8, int(64.0 * tt)), color, width, true)


## Diamond (rotated square) polygon.
static func diamond(center: Vector2, half: float) -> PackedVector2Array:
	return PackedVector2Array([
		center + Vector2(0, -half), center + Vector2(half, 0),
		center + Vector2(0, half), center + Vector2(-half, 0),
	])
