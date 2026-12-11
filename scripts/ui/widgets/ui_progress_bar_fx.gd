class_name UIProgressBarFx
extends Control
## Animated sci-fi progress bar: slanted segmented track, glowing fill with a
## travelling shimmer and a bright head. Value 0..1 (smoothly displayed).

@export_range(0.0, 1.0) var value: float = 0.0:
	set(v):
		value = clampf(v, 0.0, 1.0)
@export var color: Color = UIPalette.CYAN
@export var track_color: Color = Color(0.02, 0.06, 0.1, 0.85)
@export var segment_width: float = 14.0
@export var slant: float = 10.0
@export var smoothing: float = 7.0

var displayed: float = 0.0
var _time: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func snap() -> void:
	displayed = value
	queue_redraw()


func _process(delta: float) -> void:
	_time += delta
	displayed = lerpf(displayed, value, 1.0 - exp(-smoothing * delta))
	if absf(displayed - value) < 0.0005:
		displayed = value
	queue_redraw()


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	if r.size.x <= 2.0 or r.size.y <= 2.0:
		return
	var track := UIDraw.slant_rect(r, slant)
	draw_colored_polygon(track, track_color)
	draw_polyline(UIDraw.closed(track), UIPalette.with_alpha(color, 0.45), 1.5, true)
	var inner := r.grow(-3.0)
	var w := inner.size.x * displayed
	if w > 1.0:
		var fill_rect := Rect2(inner.position, Vector2(w, inner.size.y))
		var fill := UIDraw.slant_rect(fill_rect, slant * 0.75)
		var cols := PackedColorArray([
			UIPalette.with_alpha(color.darkened(0.35), 0.9),
			UIPalette.with_alpha(color, 0.95),
			UIPalette.with_alpha(color.lightened(0.25), 1.0),
			UIPalette.with_alpha(color.darkened(0.2), 0.95),
		])
		draw_polygon(fill, cols)
		# Segment gaps.
		var x := inner.position.x + segment_width
		var gap_col := UIPalette.with_alpha(track_color, 0.85)
		while x < inner.position.x + w - 2.0:
			draw_line(Vector2(x + slant * 0.75, inner.position.y), Vector2(x, inner.end.y), gap_col, 2.0, true)
			x += segment_width
		# Travelling shimmer.
		var sx := fposmod(_time * 260.0, inner.size.x + 160.0) - 80.0
		# Clamp the slanted band to the filled part; skip it when either edge
		# collapses (a degenerate quad fails triangulation and logs an error).
		var tl := clampf(sx + 18.0, 0.0, w)
		var tr := clampf(sx + 48.0, 0.0, w)
		var br := clampf(sx + 30.0, 0.0, w)
		var bl := clampf(sx, 0.0, w)
		if tr - tl >= 1.0 and br - bl >= 1.0:
			var band := PackedVector2Array([
				Vector2(inner.position.x + tl, inner.position.y),
				Vector2(inner.position.x + tr, inner.position.y),
				Vector2(inner.position.x + br, inner.end.y),
				Vector2(inner.position.x + bl, inner.end.y),
			])
			draw_colored_polygon(band, Color(1, 1, 1, 0.22))
		# Bright head.
		var hx := inner.position.x + w
		draw_line(Vector2(hx + slant * 0.4, inner.position.y - 3.0), Vector2(hx - slant * 0.4, inner.end.y + 3.0), Color(1, 1, 1, 0.95), 3.0, true)
		draw_circle(Vector2(hx, inner.get_center().y), inner.size.y * 1.4, UIPalette.with_alpha(color, 0.18))
