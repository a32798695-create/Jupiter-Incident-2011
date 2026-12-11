class_name UIJuicyButton
extends Button
## Button with juicy feedback: hover/focus grow + light sweep, press squash,
## UI sounds through AudioManager. Works with every theme variation.

@export var hover_scale: float = 1.03
@export var press_scale: float = 0.96
## Scale pivot: 0 = left edge (left-aligned menus), 0.5 = centre.
@export_range(0.0, 1.0) var pivot_x: float = 0.5
@export var sound_press: StringName = &"ui_click"
@export var sound_hover: StringName = &"ui_hover"

var _shine: float = -1.0
var _tween: Tween
var _hovered: bool = false


func _ready() -> void:
	mouse_entered.connect(_set_hover.bind(true))
	mouse_exited.connect(_set_hover.bind(false))
	focus_entered.connect(_set_hover.bind(true))
	focus_exited.connect(_set_hover.bind(false))
	button_down.connect(_on_down)
	button_up.connect(_on_up)
	pressed.connect(_on_pressed)
	resized.connect(_update_pivot)
	_update_pivot()
	set_process(false)


func _update_pivot() -> void:
	pivot_offset = Vector2(size.x * pivot_x, size.y * 0.5)


func _set_hover(on: bool) -> void:
	if disabled or on == _hovered:
		return
	_hovered = on
	_scale_to(hover_scale if on else 1.0, 0.18)
	if on:
		_shine = 0.0
		set_process(true)
		if sound_hover != &"" and is_visible_in_tree():
			UIPalette.sfx(sound_hover)


func _on_down() -> void:
	_scale_to(press_scale, 0.07)


func _on_up() -> void:
	_scale_to(hover_scale if _hovered else 1.0, 0.25, true)


func _on_pressed() -> void:
	if sound_press != &"":
		UIPalette.sfx(sound_press)
	_shine = 0.0
	set_process(true)


func _scale_to(s: float, d: float, bounce: bool = false) -> void:
	if _tween != null:
		_tween.kill()
	_tween = create_tween()
	var tw := _tween.tween_property(self, "scale", Vector2.ONE * s, d)
	if bounce:
		tw.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	else:
		tw.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _process(delta: float) -> void:
	_shine += delta * 1.8
	queue_redraw()
	if _shine >= 1.0:
		_shine = -1.0
		set_process(false)


func _draw() -> void:
	if _shine < 0.0 or _shine > 1.0:
		return
	var w := size.x
	var h := size.y
	var x := lerpf(-h, w + h, _shine)
	var band := PackedVector2Array([
		Vector2(x, 0), Vector2(x + 26.0, 0), Vector2(x + 26.0 - h * 0.6, h), Vector2(x - h * 0.6, h),
	])
	var clipped := Geometry2D.intersect_polygons(band, PackedVector2Array([Vector2(0, 0), Vector2(w, 0), Vector2(w, h), Vector2(0, h)]))
	for poly in clipped:
		draw_colored_polygon(poly, Color(1, 1, 1, 0.12 * sin(_shine * PI)))
