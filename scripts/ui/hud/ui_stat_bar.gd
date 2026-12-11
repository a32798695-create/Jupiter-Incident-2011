class_name UIStatBar
extends Control
## One survival stat row: icon, Russian name, value, animated bar with a
## delayed "ghost" chunk on loss, heal flash and a critical pulse.

const BAR_HEIGHT := 9.0
const ICON_SIZE := 24.0
const TEXT_X := 34.0

var stat: StringName = &"health"
var color: Color = UIPalette.CYAN
var critical: bool = false

var _value: float = 100.0
var _max: float = 100.0
var _target: float = 1.0
var _shown: float = 1.0
var _ghost: float = 1.0
var _ghost_delay: float = 0.0
var _flash: float = 0.0
var _time: float = 0.0
var _shake: float = 0.0
var _icon: Texture2D
var _font_name: Font
var _font_value: Font


func setup(stat_id: StringName) -> void:
	stat = stat_id
	color = UIPalette.stat_color(stat_id)
	_icon = UIIcons.get_icon(UIPalette.STAT_ICONS.get(stat_id, &"diamond"), ICON_SIZE)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(250, 36)
	_font_name = UIPalette.font(UIPalette.FONT_SEMIBOLD)
	_font_value = UIPalette.font(UIPalette.FONT_TITLE)


func set_value(value: float, max_value: float) -> void:
	var m := maxf(max_value, 0.001)
	var new_target := clampf(value / m, 0.0, 1.0)
	if new_target < _target - 0.001:
		_ghost = maxf(_ghost, _shown)
		_ghost_delay = 0.45
		if _target - new_target > 0.08:
			_shake = 0.3
	elif new_target > _target + 0.02:
		_flash = 1.0
	_value = value
	_max = max_value
	_target = new_target
	set_process(true)


func set_critical(on: bool) -> void:
	critical = on
	set_process(true)


func _process(delta: float) -> void:
	_time += delta
	_shown = lerpf(_shown, _target, 1.0 - exp(-10.0 * delta))
	if absf(_shown - _target) < 0.0005:
		_shown = _target
	if _ghost_delay > 0.0:
		_ghost_delay -= delta
	else:
		_ghost = move_toward(_ghost, _shown, delta * 0.6)
	_flash = maxf(_flash - delta * 2.5, 0.0)
	_shake = maxf(_shake - delta, 0.0)
	queue_redraw()
	if not critical and _shown == _target and _ghost <= _shown + 0.0005 and _flash <= 0.0 and _shake <= 0.0:
		set_process(false)


func _draw() -> void:
	var w := size.x
	var pulse := 0.5 + 0.5 * sin(_time * 7.0) if critical else 0.0
	var col := color.lerp(UIPalette.RED, pulse * 0.7) if critical else color
	var shake_off := Vector2(sin(_time * 70.0) * 2.0 * _shake / 0.3, 0.0) if _shake > 0.0 else Vector2.ZERO
	# Icon (with a soft halo when critical).
	var icon_pos := Vector2(0, 7) + shake_off
	if critical:
		draw_circle(icon_pos + Vector2(ICON_SIZE, ICON_SIZE) * 0.5, ICON_SIZE * (0.7 + 0.15 * pulse), UIPalette.with_alpha(UIPalette.RED, 0.22 * pulse))
	if _icon != null:
		draw_texture_rect(_icon, Rect2(icon_pos, Vector2(ICON_SIZE, ICON_SIZE)), false, col)
	# Name + value.
	var name_text := String(UIPalette.STAT_NAMES.get(stat, String(stat).to_upper()))
	var name_col := UIPalette.RED.lerp(Color.WHITE, 0.15) if critical else UIPalette.TEXT_DIM
	var base_y := 15.0
	draw_string_outline(_font_name, Vector2(TEXT_X, base_y), name_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, 4, UIPalette.OUTLINE)
	draw_string(_font_name, Vector2(TEXT_X, base_y), name_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, name_col)
	var val_text := str(roundi(_value))
	draw_string_outline(_font_value, Vector2(TEXT_X, base_y + 1.0), val_text, HORIZONTAL_ALIGNMENT_RIGHT, w - TEXT_X, 16, 4, UIPalette.OUTLINE)
	draw_string(_font_value, Vector2(TEXT_X, base_y + 1.0), val_text, HORIZONTAL_ALIGNMENT_RIGHT, w - TEXT_X, 16, Color.WHITE if not critical else col.lightened(0.3))
	# Bar.
	var bar := Rect2(TEXT_X, 21.0, w - TEXT_X, BAR_HEIGHT)
	draw_colored_polygon(UIDraw.slant_rect(bar, 4.0), Color(0.01, 0.03, 0.06, 0.78))
	if _ghost > _shown:
		var gr := Rect2(bar.position.x + bar.size.x * _shown, bar.position.y, bar.size.x * (_ghost - _shown), bar.size.y)
		draw_rect(gr.grow_individual(0, -1, 0, -1), Color(1.0, 0.95, 0.9, 0.55))
	if _shown > 0.002:
		var fr := Rect2(bar.position, Vector2(bar.size.x * _shown, bar.size.y))
		var top := col.lightened(0.25 + 0.4 * _flash)
		var bottom := col.darkened(0.25)
		draw_polygon(UIDraw.slant_rect(fr, minf(4.0, fr.size.x * 0.5)), PackedColorArray([top, top, bottom, bottom]))
		draw_line(Vector2(fr.end.x - 1.0, fr.position.y - 1.0), Vector2(fr.end.x - 1.0, fr.end.y + 1.0), Color(1, 1, 1, 0.8), 2.0)
	for i in range(1, 4):
		var x := bar.position.x + bar.size.x * i * 0.25
		draw_line(Vector2(x, bar.position.y + 2.0), Vector2(x, bar.end.y - 2.0), Color(0, 0, 0, 0.45), 1.0)
	var border := UIPalette.with_alpha(col, 0.35 + 0.5 * pulse)
	draw_polyline(UIDraw.closed(UIDraw.slant_rect(bar.grow(1.0), 4.0)), border, 1.0, true)
