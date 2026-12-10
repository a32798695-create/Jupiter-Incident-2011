class_name GPBreakerPanel
extends Control
## Custom-drawn, touch-first panel of the breaker mini-task (dark sci-fi
## electrical cabinet). Pure view + pointer handling; the state lives in
## GPBreakerMinigame (`game`).

const PANEL_SIZE := Vector2(940.0, 572.0)
const C_BG_TOP := Color(0.075, 0.095, 0.12)
const C_BG_BOTTOM := Color(0.035, 0.045, 0.06)
const C_EDGE := Color(0.2, 0.3, 0.38)
const C_CYAN := Color(0.3, 0.86, 1.0)
const C_AMBER := Color(1.0, 0.68, 0.16)
const C_RED := Color(1.0, 0.24, 0.2)
const C_GREEN := Color(0.3, 1.0, 0.55)
const C_TEXT := Color(0.86, 0.9, 0.95)
const C_DIM := Color(0.5, 0.58, 0.66)

var game: GPBreakerMinigame

var _switch_t: Array[float] = [0.0, 0.0, 0.0]
var _switch_tweens: Array = [null, null, null]
var _time := 0.0
var _shake := 0.0
var _flash := 0.0
var _flash_color := C_RED
var _open_t := 0.0
var _sparks: Array[Dictionary] = []
var _dragging := false
var _drag_pointer := -2
var _drag_start_y := 0.0
var _drag_start_lever := 0.0
var _pressed_close := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE


func is_dragging() -> bool:
	return _dragging


func play_open() -> void:
	_open_t = 0.0
	var tw := create_tween()
	tw.tween_property(self, ^"_open_t", 1.0, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func play_close() -> void:
	var tw := create_tween()
	tw.tween_property(self, ^"_open_t", 0.0, 0.16).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)


func animate_switch(index: int, on: bool) -> void:
	var old: Variant = _switch_tweens[index]
	if old is Tween and (old as Tween).is_valid():
		(old as Tween).kill()
	var tw := create_tween()
	tw.tween_method(_set_switch.bind(index), _switch_t[index], 1.0 if on else 0.0, 0.12 if on else 0.22) \
		.set_trans(Tween.TRANS_BACK if on else Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_switch_tweens[index] = tw


func _set_switch(v: float, index: int) -> void:
	_switch_t[index] = v


func play_error(index: int) -> void:
	_shake = 1.0
	_flash = 1.0
	_flash_color = C_RED
	var r := _breaker_rect(index)
	_emit_sparks(Vector2(r.get_center().x, r.position.y + 170.0), 26)


func play_success() -> void:
	_flash = 1.0
	_flash_color = C_GREEN
	_shake = 0.35
	var r := _lever_rect()
	_emit_sparks(Vector2(r.get_center().x, r.position.y + 70.0), 18)


func _emit_sparks(at: Vector2, count: int) -> void:
	for i in count:
		var ang := randf_range(-PI, 0.0) + randf_range(-0.4, 0.4)
		var spd := randf_range(180.0, 520.0)
		_sparks.append({"p": at, "v": Vector2(cos(ang), sin(ang)) * spd, "life": randf_range(0.25, 0.6), "max": 0.6})


# --- layout ---------------------------------------------------------------------

func _panel_rect() -> Rect2:
	var s := PANEL_SIZE
	var scale_k := minf(1.0, minf((size.x - 24.0) / s.x, (size.y - 24.0) / s.y))
	s *= scale_k
	return Rect2((size - s) * 0.5, s)


func _k() -> float:
	return _panel_rect().size.x / PANEL_SIZE.x


func _breaker_rect(i: int) -> Rect2:
	var p := _panel_rect()
	var k := _k()
	return Rect2(p.position + Vector2(36.0 + i * 198.0, 132.0) * k, Vector2(176.0, 318.0) * k)


func _lever_rect() -> Rect2:
	var p := _panel_rect()
	var k := _k()
	return Rect2(p.position + Vector2(640.0, 132.0) * k, Vector2(262.0, 318.0) * k)


func _lever_travel() -> Vector2:
	# y of the handle centre at lever = 0 and lever = 1
	var r := _lever_rect()
	var k := _k()
	return Vector2(r.position.y + 268.0 * k, r.position.y + 92.0 * k)


func _close_rect() -> Rect2:
	var p := _panel_rect()
	var k := _k()
	return Rect2(p.position + Vector2(PANEL_SIZE.x - 150.0, 14.0) * k, Vector2(136.0, 50.0) * k)


# --- input ------------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if game == null or game.closed:
		return
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		_pointer(t.index, t.position, t.pressed)
		accept_event()
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		_pointer_move(d.index, d.position)
		accept_event()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.device == InputEvent.DEVICE_ID_EMULATION or mb.button_index != MOUSE_BUTTON_LEFT:
			return
		_pointer(-1, mb.position, mb.pressed)
		accept_event()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if mm.device == InputEvent.DEVICE_ID_EMULATION:
			return
		_pointer_move(-1, mm.position)


func _pointer(id: int, pos: Vector2, pressed: bool) -> void:
	if pressed:
		if _close_rect().grow(8.0).has_point(pos):
			_pressed_close = true
			return
		for i in GPBreakerMinigame.BREAKERS:
			if _breaker_rect(i).has_point(pos):
				game.flip_breaker(i)
				return
		if _lever_rect().grow(16.0).has_point(pos) and game.lever_unlocked and not _dragging:
			_dragging = true
			_drag_pointer = id
			_drag_start_y = pos.y
			_drag_start_lever = game.lever
	else:
		if _pressed_close:
			_pressed_close = false
			if _close_rect().grow(8.0).has_point(pos):
				game.cancel()
				return
		if _dragging and id == _drag_pointer:
			_dragging = false
			game.release_lever()


func _pointer_move(id: int, pos: Vector2) -> void:
	if not _dragging or id != _drag_pointer:
		return
	var tr := _lever_travel()
	var travel := maxf(tr.x - tr.y, 1.0)
	game.set_lever(_drag_start_lever + (_drag_start_y - pos.y) / travel)


# --- drawing ----------------------------------------------------------------------

func _process(delta: float) -> void:
	_time += delta
	_shake = maxf(_shake - delta * 3.2, 0.0)
	_flash = maxf(_flash - delta * 2.4, 0.0)
	for i in range(_sparks.size() - 1, -1, -1):
		var s := _sparks[i]
		s["life"] = float(s["life"]) - delta
		if float(s["life"]) <= 0.0:
			_sparks.remove_at(i)
			continue
		var v: Vector2 = s["v"]
		v.y += 900.0 * delta
		s["v"] = v
		s["p"] = (s["p"] as Vector2) + v * delta
	queue_redraw()


func _font() -> Font:
	return get_theme_default_font()


func _text(pos: Vector2, text: String, fsize: int, color: Color, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT, width: float = -1.0) -> void:
	draw_string(_font(), pos, text, align, width, int(fsize * _k()), color)


func _draw() -> void:
	if game == null:
		return
	var k := _k()
	# Dim the game behind, with a red tint when oxygen is low.
	var low_o2 := game.oxygen_ratio < 0.3
	var dim := Color(0.0, 0.0, 0.0, 0.62 * _open_t)
	draw_rect(Rect2(Vector2.ZERO, size), dim)
	if low_o2:
		var pulse := 0.5 + 0.5 * sin(_time * 6.0)
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.6, 0.0, 0.0, 0.12 * pulse * _open_t))

	var p := _panel_rect()
	var shake := Vector2(sin(_time * 90.0), cos(_time * 77.0)) * 10.0 * _shake * k
	var sc := lerpf(0.9, 1.0, _open_t)
	draw_set_transform(p.get_center() + shake, 0.0, Vector2(sc, sc))
	var local := Rect2(-p.size * 0.5, p.size)
	var a := clampf(_open_t, 0.0, 1.0)

	# Cabinet body: vertical gradient + bevel + glowing edge.
	var steps := 12
	for i in steps:
		var t0 := float(i) / steps
		var col := C_BG_TOP.lerp(C_BG_BOTTOM, t0)
		col.a = a
		draw_rect(Rect2(local.position + Vector2(0.0, local.size.y * t0), Vector2(local.size.x, local.size.y / steps + 1.0)), col)
	draw_rect(local, Color(C_EDGE, a), false, 3.0 * k)
	draw_rect(local.grow(-8.0 * k), Color(0.12, 0.16, 0.2, a), false, 1.5 * k)
	var glow := Color(C_CYAN, 0.25 * a)
	draw_rect(local.grow(3.0 * k), glow, false, 2.0 * k)
	# Rivets
	for c in [local.position, Vector2(local.end.x, local.position.y), local.end, Vector2(local.position.x, local.end.y)]:
		var cp: Vector2 = c
		var d := (local.get_center() - cp).sign() * 20.0 * k
		draw_circle(cp + d, 5.0 * k, Color(0.25, 0.3, 0.36, a))
		draw_circle(cp + d + Vector2(-1, -1) * k, 2.5 * k, Color(0.45, 0.5, 0.56, a))
	# Hazard stripe under the header
	var hy := local.position.y + 72.0 * k
	draw_rect(Rect2(local.position.x + 16.0 * k, hy, local.size.x - 32.0 * k, 6.0 * k), Color(0.12, 0.1, 0.05, a))
	var stripe_w := 22.0 * k
	var x := local.position.x + 16.0 * k
	while x < local.end.x - 16.0 * k - stripe_w:
		draw_rect(Rect2(x, hy, stripe_w * 0.5, 6.0 * k), Color(C_AMBER, 0.75 * a))
		x += stripe_w

	# Header
	_text(local.position + Vector2(34.0, 50.0) * k, "ЭЛЕКТРОЩИТ ЩР-3 · АВАРИЙНЫЙ ЗАПУСК", 27, Color(C_CYAN, a))
	_text(local.position + Vector2(34.0, 110.0) * k, "Включайте автоматы по мигающему индикатору, затем поднимите рубильник", 17, Color(C_DIM, a))
	# Close button
	var cr := _close_rect()
	var crl := Rect2(cr.position - p.get_center(), cr.size)
	draw_rect(crl, Color(0.16, 0.08, 0.08, a))
	draw_rect(crl, Color(C_RED, 0.7 * a), false, 2.0 * k)
	_text(crl.position + Vector2(0.0, 33.0 * k), "✕ ОТОЙТИ", 18, Color(C_TEXT, a), HORIZONTAL_ALIGNMENT_CENTER, crl.size.x)

	# Breakers
	var next := game.get_next_breaker()
	for i in GPBreakerMinigame.BREAKERS:
		_draw_breaker(i, p, next, a, k)
	_draw_lever(p, a, k)

	# Status bar
	var sy := local.position.y + 520.0 * k
	draw_rect(Rect2(local.position.x + 16.0 * k, sy - 34.0 * k, local.size.x - 32.0 * k, 50.0 * k), Color(0.02, 0.03, 0.04, 0.85 * a))
	var scol := C_TEXT
	match game.status_kind:
		&"success":
			scol = C_GREEN
		&"danger":
			scol = C_RED
		&"warning":
			scol = C_AMBER
	_text(Vector2(local.position.x + 34.0 * k, sy), "▶ " + game.status_text, 21, Color(scol, a))
	var o2 := game.oxygen_ratio
	var o2col := C_CYAN if o2 >= 0.3 else (C_RED if fmod(_time * 2.5, 1.0) > 0.35 else Color(0.5, 0.1, 0.1))
	_text(Vector2(local.end.x - 250.0 * k, sy), "O₂  %d%%" % roundi(o2 * 100.0), 24, Color(o2col, a), HORIZONTAL_ALIGNMENT_RIGHT, 216.0 * k)
	var bar := Rect2(local.end.x - 250.0 * k, sy + 6.0 * k, 216.0 * k, 5.0 * k)
	draw_rect(bar, Color(0.1, 0.14, 0.18, a))
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * o2, bar.size.y)), Color(o2col, a))

	# Sparks (in local panel space)
	draw_set_transform(p.get_center() + shake, 0.0, Vector2(sc, sc))
	for s in _sparks:
		var sp: Vector2 = (s["p"] as Vector2) - p.get_center()
		var sv: Vector2 = s["v"]
		var life := float(s["life"]) / float(s["max"])
		draw_line(sp, sp - sv * 0.03, Color(1.0, lerpf(0.5, 0.95, life), lerpf(0.1, 0.6, life), life), 2.5 * k)

	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if _flash > 0.0:
		draw_rect(Rect2(Vector2.ZERO, size), Color(_flash_color, 0.22 * _flash))


func _draw_breaker(i: int, p: Rect2, next: int, a: float, k: float) -> void:
	var r := _breaker_rect(i)
	var lr := Rect2(r.position - p.get_center(), r.size)
	draw_rect(lr, Color(0.055, 0.07, 0.09, a))
	draw_rect(lr, Color(0.22, 0.29, 0.35, a), false, 2.0 * k)
	var cx := lr.get_center().x
	_text(Vector2(lr.position.x, lr.position.y + 34.0 * k), "АВТОМАТ %d" % (i + 1), 19, Color(C_TEXT, a), HORIZONTAL_ALIGNMENT_CENTER, lr.size.x)
	# Indicator LED
	var led_c := Vector2(cx, lr.position.y + 66.0 * k)
	var led_col := Color(0.35, 0.06, 0.05)
	var halo := 0.0
	if game.breaker_on[i]:
		led_col = C_GREEN
		halo = 0.5
	elif i == next and not game.success:
		var blink := fmod(_time * 3.0, 1.0) < 0.55
		led_col = C_AMBER if blink else Color(0.35, 0.22, 0.05)
		halo = 0.8 if blink else 0.0
	if halo > 0.0:
		draw_circle(led_c, 26.0 * k, Color(led_col, 0.18 * halo * a))
		draw_circle(led_c, 19.0 * k, Color(led_col, 0.25 * halo * a))
	draw_circle(led_c, 13.0 * k, Color(0.02, 0.02, 0.02, a))
	draw_circle(led_c, 10.0 * k, Color(led_col, a))
	draw_circle(led_c + Vector2(-3.0, -3.0) * k, 3.0 * k, Color(1, 1, 1, 0.35 * a))
	# Switch slot + handle
	var slot := Rect2(cx - 30.0 * k, lr.position.y + 98.0 * k, 60.0 * k, 160.0 * k)
	draw_rect(slot, Color(0.01, 0.012, 0.016, a))
	draw_rect(slot, Color(0.18, 0.22, 0.27, a), false, 1.5 * k)
	var t := _switch_t[i]
	var hy := lerpf(slot.end.y - 54.0 * k, slot.position.y + 6.0 * k, t)
	var handle := Rect2(cx - 40.0 * k, hy, 80.0 * k, 48.0 * k)
	var hcol := Color(0.62, 0.66, 0.7).lerp(Color(0.85, 0.9, 0.93), t)
	draw_rect(handle, Color(hcol, a))
	draw_rect(Rect2(handle.position, Vector2(handle.size.x, 8.0 * k)), Color(1, 1, 1, 0.25 * a))
	for g in 3:
		var gy := handle.position.y + (16.0 + g * 9.0) * k
		draw_line(Vector2(handle.position.x + 14.0 * k, gy), Vector2(handle.end.x - 14.0 * k, gy), Color(0.2, 0.22, 0.25, a), 2.0 * k)
	var on := game.breaker_on[i]
	_text(Vector2(lr.position.x, lr.end.y - 22.0 * k), "ВКЛ" if on else "ВЫКЛ", 22, Color(C_GREEN if on else C_RED, a), HORIZONTAL_ALIGNMENT_CENTER, lr.size.x)


func _draw_lever(p: Rect2, a: float, k: float) -> void:
	var r := _lever_rect()
	var lr := Rect2(r.position - p.get_center(), r.size)
	var unlocked := game.lever_unlocked
	draw_rect(lr, Color(0.06, 0.075, 0.095, a))
	var edge := Color(0.22, 0.29, 0.35)
	if unlocked and not game.success:
		edge = C_CYAN.lerp(Color.WHITE, 0.3 * (0.5 + 0.5 * sin(_time * 5.0)))
	elif game.success:
		edge = C_GREEN
	draw_rect(lr, Color(edge, a), false, (3.0 if unlocked else 2.0) * k)
	_text(Vector2(lr.position.x, lr.position.y + 34.0 * k), "ГЛАВНЫЙ РУБИЛЬНИК", 19, Color(C_TEXT, a), HORIZONTAL_ALIGNMENT_CENTER, lr.size.x)
	var cx := lr.get_center().x
	var tr := _lever_travel()
	var top_y := tr.y - p.get_center().y
	var bottom_y := tr.x - p.get_center().y
	# Rail
	draw_rect(Rect2(cx - 12.0 * k, top_y - 20.0 * k, 24.0 * k, bottom_y - top_y + 40.0 * k), Color(0.01, 0.012, 0.016, a))
	# Fill showing progress
	var hy := lerpf(bottom_y, top_y, game.lever)
	var fill_col := C_GREEN if game.success else C_CYAN
	if unlocked:
		draw_rect(Rect2(cx - 6.0 * k, hy, 12.0 * k, bottom_y - hy + 20.0 * k), Color(fill_col, 0.75 * a))
	# Up arrows hint
	if unlocked and not game.success and not _dragging:
		for n in 3:
			var ph := fmod(_time * 1.4 + n * 0.33, 1.0)
			var ay := lerpf(bottom_y - 10.0 * k, top_y + 10.0 * k, ph)
			var aa := sin(ph * PI) * a
			var pts := PackedVector2Array([Vector2(cx - 50.0 * k, ay + 10.0 * k), Vector2(cx - 36.0 * k, ay), Vector2(cx - 22.0 * k, ay + 10.0 * k)])
			draw_polyline(pts, Color(C_CYAN, aa), 3.0 * k)
			pts = PackedVector2Array([Vector2(cx + 22.0 * k, ay + 10.0 * k), Vector2(cx + 36.0 * k, ay), Vector2(cx + 50.0 * k, ay + 10.0 * k)])
			draw_polyline(pts, Color(C_CYAN, aa), 3.0 * k)
	# Handle
	var handle := Rect2(cx - 78.0 * k, hy - 30.0 * k, 156.0 * k, 60.0 * k)
	var hcol := Color(0.75, 0.16, 0.12) if unlocked else Color(0.3, 0.3, 0.32)
	if game.success:
		hcol = Color(0.25, 0.75, 0.4)
	draw_rect(handle, Color(hcol, a))
	draw_rect(Rect2(handle.position, Vector2(handle.size.x, 10.0 * k)), Color(1, 1, 1, 0.22 * a))
	draw_rect(handle, Color(0, 0, 0, 0.5 * a), false, 2.0 * k)
	_text(Vector2(handle.position.x, handle.position.y + 39.0 * k), "ТЯНИТЕ ▲" if unlocked and not game.success else ("ВКЛ" if game.success else "▲"), 18, Color(C_TEXT, a), HORIZONTAL_ALIGNMENT_CENTER, handle.size.x)
	if not unlocked:
		draw_rect(lr.grow(-4.0 * k), Color(0, 0, 0, 0.45 * a))
		_text(Vector2(lr.position.x, lr.end.y - 24.0 * k), "ЗАБЛОКИРОВАН", 19, Color(C_RED, 0.9 * a), HORIZONTAL_ALIGNMENT_CENTER, lr.size.x)
	else:
		_text(Vector2(lr.position.x, lr.end.y - 24.0 * k), "%d%%" % roundi(game.lever * 100.0), 19, Color(fill_col, a), HORIZONTAL_ALIGNMENT_CENTER, lr.size.x)
