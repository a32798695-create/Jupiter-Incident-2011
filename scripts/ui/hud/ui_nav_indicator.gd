class_name UINavIndicator
extends Control
## Objective marker for Events.nav_target_changed: on-screen diamond with the
## label and distance in metres; when the target is off-screen or behind the
## camera, an arrow clamped to the screen edge points towards it.

const EDGE_MARGIN := Vector2(70.0, 64.0)
const TARGET_LIFT := 0.35

var target: Node3D = null
var label_text: String = ""
var margins := Rect2()   ## safe-area margins (left, top, right, bottom)
## Edge arrows on the left/right edges never go below this fraction of the
## height (touch mode keeps them above the on-screen buttons).
var edge_max_y_ratio: float = 1.0

var _font: Font
var _font_dist: Font
var _arrow: Texture2D
var _diamond_t: float = 0.0
var _appear: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_font = UIPalette.font(UIPalette.FONT_SEMIBOLD)
	_font_dist = UIPalette.font(UIPalette.FONT_TITLE)
	_arrow = UIIcons.get_icon(&"nav_arrow", 30.0)
	set_process(false)


func set_target(t: Node3D, text: String) -> void:
	target = t
	label_text = text
	_appear = 0.0
	set_process(t != null)
	queue_redraw()


func _process(delta: float) -> void:
	if target == null or not is_instance_valid(target) or not target.is_inside_tree():
		target = null
		set_process(false)
		queue_redraw()
		return
	_diamond_t += delta
	_appear = minf(_appear + delta * 3.0, 1.0)
	queue_redraw()


func _draw() -> void:
	if target == null or not is_instance_valid(target) or not target.is_inside_tree():
		return
	var cam := UIHudContext.get_camera(self)
	if cam == null:
		return
	var world := target.global_position + Vector3.UP * TARGET_LIFT
	var dist := cam.global_position.distance_to(target.global_position)
	var dist_text := "%d м" % roundi(dist)
	var view := Rect2(Vector2.ZERO, size)
	var inner := Rect2(view.position + EDGE_MARGIN + margins.position, view.size - EDGE_MARGIN * 2.0 - margins.position - margins.size)
	if inner.size.x < 2.0 or inner.size.y < 2.0:
		return # control too small (e.g. headless runs): nothing sensible to draw
	var behind := cam.is_position_behind(world)
	var sp := cam.unproject_position(world)
	var a := _appear
	var col := UIPalette.CYAN
	if not behind and inner.has_point(sp):
		var pulse := 0.5 + 0.5 * sin(_diamond_t * 4.0)
		var half := 9.0 + pulse * 1.5
		draw_colored_polygon(UIDraw.diamond(sp, half + 5.0), Color(0, 0, 0, 0.35 * a))
		draw_polyline(UIDraw.closed(UIDraw.diamond(sp, half + 4.0 + pulse * 4.0)), UIPalette.with_alpha(col, (0.6 - 0.5 * pulse) * a), 1.5, true)
		draw_colored_polygon(UIDraw.diamond(sp, half), UIPalette.with_alpha(col, 0.9 * a))
		draw_colored_polygon(UIDraw.diamond(sp, half * 0.45), Color(1, 1, 1, a))
		_text(sp + Vector2(0, -22), label_text, _font, 16, Color(1, 1, 1, a))
		_text(sp + Vector2(0, 32), dist_text, _font_dist, 15, UIPalette.with_alpha(col.lightened(0.3), a))
		return
	# Off-screen: direction from the screen centre in camera space.
	var local := cam.global_transform.affine_inverse() * world
	var dir := Vector2(local.x, -local.y)
	if dir.length_squared() < 0.0001:
		dir = Vector2(0, 1)
	dir = dir.normalized()
	if behind and absf(dir.x) < 0.2:
		dir = Vector2(signf(dir.x) if dir.x != 0.0 else 1.0, 0.35).normalized()
	var c := view.get_center()
	var half_size := inner.size * 0.5
	var kx := half_size.x / maxf(absf(dir.x), 0.0001)
	var ky := half_size.y / maxf(absf(dir.y), 0.0001)
	var p := c + dir * minf(kx, ky)
	if kx <= ky:
		p.y = minf(p.y, view.size.y * edge_max_y_ratio)
	var ang := dir.angle() + PI * 0.5
	draw_circle(p, 24.0, Color(0, 0.02, 0.05, 0.45 * a))
	draw_arc(p, 24.0, 0.0, TAU, 32, UIPalette.with_alpha(col, 0.5 * a), 1.5, true)
	draw_set_transform(p, ang, Vector2.ONE)
	if _arrow != null:
		draw_texture_rect(_arrow, Rect2(Vector2(-15, -17), Vector2(30, 30)), false, UIPalette.with_alpha(col, a))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var label_pos := p - dir * 52.0
	_text(label_pos + Vector2(0, -6), label_text, _font, 15, Color(1, 1, 1, a))
	_text(label_pos + Vector2(0, 14), dist_text, _font_dist, 14, UIPalette.with_alpha(col.lightened(0.3), a))


func _text(center: Vector2, text: String, font: Font, font_size: int, col: Color) -> void:
	if text.is_empty():
		return
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var pos := Vector2(clampf(center.x - w * 0.5, 8.0, size.x - w - 8.0), center.y)
	draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 5, Color(0, 0.02, 0.05, 0.8 * col.a))
	draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, col)
