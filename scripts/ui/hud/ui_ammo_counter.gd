class_name UIAmmoCounter
extends Control
## Blaster ammo: big magazine count, reserve («∞» when infinite), energy-cell
## segments, low/empty colours and a reload progress bar. Right-aligned.

var in_mag: int = 0
var mag_size: int = 0
var reserve: int = -1
var show_key_hint: bool = true

var _reload_time: float = 0.0
var _reload_total: float = 0.0
var _flash: float = 0.0
var _time: float = 0.0
var _font_big: Font
var _font_small: Font
var _font_label: Font
var _icon: Texture2D


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(250, 92)
	_font_big = UIPalette.font(UIPalette.FONT_TITLE)
	_font_small = UIPalette.font(UIPalette.FONT_TITLE)
	_font_label = UIPalette.font(UIPalette.FONT_SEMIBOLD)
	_icon = UIIcons.get_icon(&"energy", 22.0)


func set_ammo(mag: int, size_: int, res: int) -> void:
	if mag < in_mag:
		_flash = 1.0
	in_mag = mag
	mag_size = size_
	reserve = res
	set_process(true)


func start_reload(duration: float) -> void:
	_reload_total = maxf(duration, 0.05)
	_reload_time = 0.0
	set_process(true)


func finish_reload() -> void:
	_reload_total = 0.0
	set_process(true)


func is_reloading() -> bool:
	return _reload_total > 0.0


func _process(delta: float) -> void:
	_time += delta
	_flash = maxf(_flash - delta * 6.0, 0.0)
	if _reload_total > 0.0:
		_reload_time += delta
		if _reload_time >= _reload_total + 0.5:
			_reload_total = 0.0
	queue_redraw()
	var low := mag_size > 0 and in_mag <= int(mag_size * 0.25)
	if _flash <= 0.0 and _reload_total <= 0.0 and not low:
		set_process(false)


func _draw() -> void:
	var w := size.x
	var empty := in_mag <= 0
	var low := mag_size > 0 and float(in_mag) <= mag_size * 0.25
	var col := Color.WHITE
	if empty:
		col = UIPalette.RED
	elif low:
		col = UIPalette.ORANGE.lerp(Color.WHITE, 0.25 * (0.5 + 0.5 * sin(_time * 8.0)))
	col = col.lerp(UIPalette.CYAN.lightened(0.5), _flash * 0.6)
	var res_text := "∞" if reserve < 0 else str(reserve)
	var res_w := _font_small.get_string_size(res_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x
	var x_res := w - res_w
	var slash := "/"
	var slash_w := _font_small.get_string_size(slash, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x
	var x_slash := x_res - slash_w - 6.0
	var mag_text := str(in_mag)
	var mag_w := _font_big.get_string_size(mag_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 44).x
	var x_mag := x_slash - mag_w - 6.0
	var base := 46.0
	var out := Color(0, 0.02, 0.05, 0.8)
	draw_string_outline(_font_big, Vector2(x_mag, base), mag_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 44, 6, out)
	draw_string(_font_big, Vector2(x_mag, base), mag_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 44, col)
	draw_string_outline(_font_small, Vector2(x_slash, base), slash, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, 4, out)
	draw_string(_font_small, Vector2(x_slash, base), slash, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, UIPalette.TEXT_DIM)
	draw_string_outline(_font_small, Vector2(x_res, base), res_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, 4, out)
	draw_string(_font_small, Vector2(x_res, base), res_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, UIPalette.TEXT_DIM)
	if _icon != null:
		draw_texture_rect(_icon, Rect2(Vector2(x_mag - 30.0, base - 30.0), Vector2(22, 22)), false, UIPalette.with_alpha(UIPalette.CYAN, 0.9))
	# Cell segments.
	var y := 58.0
	if mag_size > 0:
		var n := mini(mag_size, 30)
		var gap := 2.0
		var seg_w := clampf((w - gap * (n - 1)) / n, 3.0, 12.0)
		var total := seg_w * n + gap * (n - 1)
		var x := w - total
		var filled := int(ceil(float(in_mag) / mag_size * n))
		for i in n:
			var on := i < filled
			var c := UIPalette.CYAN if on else Color(0.1, 0.18, 0.26, 0.7)
			if on and low:
				c = UIPalette.ORANGE
			draw_rect(Rect2(x, y, seg_w, 8.0), c)
			x += seg_w + gap
	# Reload bar or hint.
	var hy := 72.0
	if _reload_total > 0.0:
		var t := clampf(_reload_time / _reload_total, 0.0, 1.0)
		var bw := 170.0
		var br := Rect2(w - bw, hy + 8.0, bw, 6.0)
		draw_rect(br, Color(0, 0, 0, 0.5))
		draw_rect(Rect2(br.position, Vector2(bw * t, br.size.y)), UIPalette.CYAN if t < 1.0 else UIPalette.GREEN)
		var txt := "ПЕРЕЗАРЯДКА" if t < 1.0 else "ГОТОВО"
		draw_string_outline(_font_label, Vector2(w - bw, hy + 2.0), txt, HORIZONTAL_ALIGNMENT_RIGHT, bw, 13, 4, out)
		draw_string(_font_label, Vector2(w - bw, hy + 2.0), txt, HORIZONTAL_ALIGNMENT_RIGHT, bw, 13, UIPalette.TEXT)
	elif empty or low:
		var hint := ("ПУСТО — НАЖМИТЕ R" if show_key_hint else "ПУСТО — ПЕРЕЗАРЯДИТЕ") if empty else "МАЛО ЗАРЯДОВ"
		var hc := UIPalette.RED if empty else UIPalette.ORANGE
		draw_string_outline(_font_label, Vector2(0, hy + 10.0), hint, HORIZONTAL_ALIGNMENT_RIGHT, w, 14, 4, out)
		draw_string(_font_label, Vector2(0, hy + 10.0), hint, HORIZONTAL_ALIGNMENT_RIGHT, w, 14, hc)
