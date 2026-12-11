class_name UICrosshair
extends Control
## Centre crosshair: dynamic spread lines when a weapon is equipped (kicks on
## weapon_fired), a small dot otherwise; hit / kill markers on weapon_hit.
## Full-rect, non-interactive; draws around the viewport centre.

const BASE_GAP := 9.0
const LINE_LEN := 11.0
const MAX_SPREAD := 26.0

var weapon_mode: bool = false
var _spread: float = 0.0
var _hit: float = 0.0
var _kill: float = 0.0
var _mode_blend: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func set_weapon_mode(on: bool) -> void:
	weapon_mode = on
	set_process(true)


func kick(amount: float = 7.0) -> void:
	_spread = minf(_spread + amount, MAX_SPREAD)
	set_process(true)


func show_hit(killed: bool) -> void:
	if killed:
		_kill = 1.0
	else:
		_hit = 1.0
	set_process(true)


func _process(delta: float) -> void:
	_spread = move_toward(_spread, 0.0, delta * (18.0 + _spread * 4.0))
	_hit = maxf(_hit - delta * 4.0, 0.0)
	_kill = maxf(_kill - delta * 2.2, 0.0)
	_mode_blend = move_toward(_mode_blend, 1.0 if weapon_mode else 0.0, delta * 5.0)
	queue_redraw()
	if _spread <= 0.0 and _hit <= 0.0 and _kill <= 0.0 and _mode_blend == (1.0 if weapon_mode else 0.0):
		set_process(false)


func _draw() -> void:
	var c := (size * 0.5).round()
	var shadow := Color(0, 0, 0, 0.55)
	if _mode_blend < 1.0:
		var a := 1.0 - _mode_blend
		draw_circle(c, 3.2, UIPalette.with_alpha(shadow, shadow.a * a))
		draw_circle(c, 2.0, Color(1, 1, 1, 0.9 * a))
	if _mode_blend > 0.0:
		var a := _mode_blend
		var gap := BASE_GAP + _spread
		var col := Color(1, 1, 1, 0.92 * a)
		for d: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
			var p0 := c + d * gap
			var p1 := c + d * (gap + LINE_LEN)
			draw_line(p0, p1, UIPalette.with_alpha(shadow, shadow.a * a), 4.0, true)
			draw_line(p0, p1, col, 2.0, true)
		draw_circle(c, 2.4, UIPalette.with_alpha(shadow, shadow.a * a))
		draw_circle(c, 1.5, UIPalette.with_alpha(UIPalette.CYAN.lightened(0.4), a))
	if _hit > 0.0:
		_draw_marker(c, 8.0 + (1.0 - _hit) * 4.0, 9.0, Color(1, 1, 1, _hit), 2.2)
	if _kill > 0.0:
		var k := _kill
		_draw_marker(c, 9.0 + (1.0 - k) * 9.0, 13.0, UIPalette.with_alpha(UIPalette.RED.lightened(0.15), minf(k * 1.4, 1.0)), 3.2)


func _draw_marker(c: Vector2, inner: float, length: float, col: Color, width: float) -> void:
	for d: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
		var n := d.normalized()
		draw_line(c + n * inner, c + n * (inner + length), Color(0, 0, 0, col.a * 0.5), width + 2.0, true)
		draw_line(c + n * inner, c + n * (inner + length), col, width, true)
