class_name UIWaveIndicator
extends PanelContainer
## Compact top-centre invasion status: «ВОЛНА 3/6» + remaining keys counter.

var _wave: Label
var _left: Label
var _icon: TextureRect
var _remaining: int = -1


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme_type_variation = &"HudPanel"
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(row)
	_wave = Label.new()
	_wave.theme_type_variation = &"HudValue"
	_wave.add_theme_font_size_override("font_size", 17)
	_wave.add_theme_color_override("font_color", UIPalette.RED.lightened(0.25))
	row.add_child(_wave)
	var sep := VSeparator.new()
	row.add_child(sep)
	_icon = TextureRect.new()
	_icon.texture = UIIcons.get_icon(&"key", 20.0)
	_icon.modulate = UIPalette.ORANGE
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	row.add_child(_icon)
	_left = Label.new()
	_left.theme_type_variation = &"HudValue"
	_left.add_theme_font_size_override("font_size", 17)
	row.add_child(_left)
	for n in [row, sep, _icon]:
		(n as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


func set_wave(index: int, total: int) -> void:
	_wave.text = "ВОЛНА %d/%d" % [index, total]
	_show()
	UIFx.punch(_wave, 0.25, 0.4)


func set_counts(alive: int, killed: int, total: int) -> void:
	var remaining := maxi(total - killed, 0)
	_left.text = "ОСТАЛОСЬ: %d" % remaining
	if alive > 0:
		_left.text += "  ·  РЯДОМ: %d" % alive
	if _wave.text.is_empty():
		_wave.text = "ВТОРЖЕНИЕ"
	_show()
	if remaining != _remaining and _remaining >= 0:
		UIFx.punch(_left, 0.15, 0.3)
	_remaining = remaining


func set_cleared() -> void:
	_wave.text = "УГРОЗА УСТРАНЕНА"
	_wave.add_theme_color_override("font_color", UIPalette.GREEN)
	_left.text = "ОСТАЛОСЬ: 0"


func _show() -> void:
	if not visible:
		visible = true
		modulate.a = 0.0
		create_tween().tween_property(self, "modulate:a", 1.0, 0.3)
