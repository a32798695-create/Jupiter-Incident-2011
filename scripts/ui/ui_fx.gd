class_name UIFx
extends RefCounted
## Small reusable tween helpers for juicy UI motion.


## Fades + scales a control in from `from_scale` (pivot = centre).
static func pop_in(c: Control, duration: float = 0.35, from_scale: float = 0.85) -> Tween:
	c.pivot_offset = c.size * 0.5
	c.scale = Vector2.ONE * from_scale
	c.modulate.a = 0.0
	c.visible = true
	var tw := c.create_tween().set_parallel(true)
	tw.tween_property(c, "scale", Vector2.ONE, duration).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(c, "modulate:a", 1.0, duration * 0.6)
	return tw


static func fade(c: CanvasItem, to_alpha: float, duration: float = 0.25, hide_at_end: bool = false) -> Tween:
	if to_alpha > 0.0:
		c.visible = true
	var tw := c.create_tween()
	tw.tween_property(c, "modulate:a", to_alpha, duration).set_trans(Tween.TRANS_SINE)
	if hide_at_end and to_alpha <= 0.0:
		tw.tween_callback(c.hide)
	return tw


## Quick scale "punch" (e.g. a number that changed).
static func punch(c: Control, amount: float = 0.18, duration: float = 0.25) -> Tween:
	c.pivot_offset = c.size * 0.5
	var tw := c.create_tween()
	tw.tween_property(c, "scale", Vector2.ONE * (1.0 + amount), duration * 0.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(c, "scale", Vector2.ONE, duration * 0.7).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	return tw


## Returns a uniform value that eases in and out (0..1..0) over a duration.
static func pulse01(t: float, period: float) -> float:
	return 0.5 - 0.5 * cos(TAU * t / maxf(period, 0.001))


## Converts DisplayServer's safe area (screen pixels) to margins in the canvas
## units of `vp` (canvas_items stretch). Returns Rect2(left, top, right, bottom).
static func safe_margins(vp: Viewport) -> Rect2:
	var win := vp.get_window()
	if win == null:
		return Rect2()
	var win_size := Vector2(win.size)
	if win_size.x <= 0.0 or win_size.y <= 0.0:
		return Rect2()
	var safe := Rect2(DisplayServer.get_display_safe_area())
	var screen_pos := Vector2(DisplayServer.window_get_position(win.get_window_id()))
	# Safe area is in screen space; convert to window space.
	var local := Rect2(safe.position - screen_pos, safe.size)
	if local.size.x <= 0.0 or local.size.y <= 0.0:
		return Rect2()
	var k := vp.get_visible_rect().size / win_size
	var left := maxf(local.position.x, 0.0) * k.x
	var top := maxf(local.position.y, 0.0) * k.y
	var right := maxf(win_size.x - local.end.x, 0.0) * k.x
	var bottom := maxf(win_size.y - local.end.y, 0.0) * k.y
	# Ignore absurd values (desktop multi-monitor setups).
	if left > 200.0 or right > 200.0 or top > 120.0 or bottom > 120.0:
		return Rect2()
	return Rect2(left, top, right, bottom)
