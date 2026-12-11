class_name UIBannerQueue
extends Control
## Centre-screen banner queue (mission toasts, wave banners, all-clear).
## Banners never overlap: they play one after another.
##   enqueue(kicker, title, subtitle, color, icon, duration)

var _queue: Array[Dictionary] = []
var _busy: bool = false
var _box: VBoxContainer
var _kicker: Label
var _title: Label
var _subtitle: Label
var _icon: TextureRect
var _lines: Array[ColorRect] = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box = VBoxContainer.new()
	_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_box.add_theme_constant_override("separation", 2)
	_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_box)
	var top := HBoxContainer.new()
	top.alignment = BoxContainer.ALIGNMENT_CENTER
	top.add_theme_constant_override("separation", 12)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.add_child(top)
	_lines.append(_make_line(top))
	_icon = TextureRect.new()
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(_icon)
	_kicker = Label.new()
	_kicker.theme_type_variation = &"HudValue"
	_kicker.add_theme_font_size_override("font_size", 17)
	_kicker.add_theme_font_override("font", UIPalette.font(UIPalette.FONT_TITLE_WIDE))
	top.add_child(_kicker)
	_lines.append(_make_line(top))
	_title = Label.new()
	_title.theme_type_variation = &"HudTitle"
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_box.add_child(_title)
	_subtitle = Label.new()
	_subtitle.theme_type_variation = &"HudLabel"
	_subtitle.add_theme_font_size_override("font_size", 18)
	_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_box.add_child(_subtitle)
	modulate.a = 0.0
	visible = false


func enqueue(kicker: String, title: String, subtitle: String = "", color: Color = UIPalette.CYAN, icon: StringName = &"", duration: float = 2.4) -> void:
	if _queue.size() > 5:
		_queue.pop_front()
	_queue.append({"kicker": kicker, "title": title, "subtitle": subtitle, "color": color, "icon": icon, "duration": duration})
	if not _busy:
		_play_next()


func clear() -> void:
	_queue.clear()


func _make_line(parent: Control) -> ColorRect:
	var line := ColorRect.new()
	line.custom_minimum_size = Vector2(70, 2)
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(line)
	return line


func _play_next() -> void:
	if _queue.is_empty():
		_busy = false
		visible = false
		return
	_busy = true
	var b: Dictionary = _queue.pop_front()
	var col: Color = b["color"]
	_kicker.text = String(b["kicker"])
	_kicker.add_theme_color_override("font_color", col)
	_title.text = String(b["title"])
	_fit_title()
	_title.add_theme_color_override("font_shadow_color", UIPalette.with_alpha(col, 0.5))
	_subtitle.text = String(b["subtitle"])
	_subtitle.visible = not _subtitle.text.is_empty()
	var icon_id: StringName = b["icon"]
	_icon.visible = icon_id != &""
	if _icon.visible:
		_icon.texture = UIIcons.get_icon(icon_id, 20.0)
		_icon.modulate = col
	for line in _lines:
		line.color = UIPalette.with_alpha(col, 0.8)
		line.custom_minimum_size.x = 0.0
	visible = true
	modulate.a = 0.0
	_title.pivot_offset = Vector2(_title.size.x * 0.5, _title.size.y * 0.5)
	_title.scale = Vector2(1.25, 1.25)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(self, "modulate:a", 1.0, 0.18)
	tw.tween_property(_title, "scale", Vector2.ONE, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	for line in _lines:
		tw.tween_property(line, "custom_minimum_size:x", 90.0, 0.5).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.chain().tween_interval(float(b["duration"]))
	tw.chain().tween_property(self, "modulate:a", 0.0, 0.35)
	tw.chain().tween_callback(_play_next)


## Shrinks the title font until the text fits the band on one line (min 22 px);
## longer texts still wrap instead of overflowing.
func _fit_title() -> void:
	_title.remove_theme_font_size_override("font_size")
	var font := _title.get_theme_font("font")
	var fs := _title.get_theme_font_size("font_size")
	var avail := maxf(size.x - 12.0, 120.0)
	while fs > 22 and font.get_string_size(_title.text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, fs).x > avail:
		fs -= 2
	_title.add_theme_font_size_override("font_size", fs)
