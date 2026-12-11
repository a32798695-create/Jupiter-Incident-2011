class_name UISubtitles
extends PanelContainer
## Ship computer announcements (Events.ship_announcement) as typewriter
## subtitles at the bottom centre. Queued, never overlapping.

const CHARS_PER_SEC := 38.0

var _queue: Array[String] = []
var _busy: bool = false
var _speaker: Label
var _text: Label
var _tween: Tween


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.0, 0.02, 0.04, 0.62)
	sb.corner_detail = 1
	sb.corner_radius_top_left = 10
	sb.corner_radius_bottom_right = 10
	sb.content_margin_left = 22
	sb.content_margin_right = 22
	sb.content_margin_top = 8
	sb.content_margin_bottom = 10
	add_theme_stylebox_override("panel", sb)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(box)
	_speaker = Label.new()
	_speaker.text = "БОРТОВОЙ КОМПЬЮТЕР"
	_speaker.theme_type_variation = &"HudLabel"
	_speaker.add_theme_font_size_override("font_size", 13)
	_speaker.add_theme_color_override("font_color", UIPalette.CYAN)
	_speaker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_speaker)
	_text = Label.new()
	_text.theme_type_variation = &"HudLabel"
	_text.add_theme_font_size_override("font_size", 21)
	_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.custom_minimum_size = Vector2(600, 0)
	_text.visible_characters_behavior = TextServer.VC_CHARS_AFTER_SHAPING
	box.add_child(_text)
	modulate.a = 0.0
	visible = false


func say(text: String) -> void:
	if text.strip_edges().is_empty():
		return
	if _queue.size() > 4:
		_queue.pop_front()
	_queue.append(text)
	if not _busy:
		_next()


func clear() -> void:
	_queue.clear()
	if _tween != null:
		_tween.kill()
	_busy = false
	visible = false


func _next() -> void:
	if _queue.is_empty():
		_busy = false
		var tw := create_tween()
		tw.tween_property(self, "modulate:a", 0.0, 0.35)
		tw.tween_callback(hide)
		return
	_busy = true
	var text: String = _queue.pop_front()
	_text.text = text
	_text.visible_ratio = 0.0
	visible = true
	var type_time := text.length() / CHARS_PER_SEC
	var hold := 1.6 + text.length() * 0.035
	if _tween != null:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(self, "modulate:a", 1.0, 0.2)
	_tween.tween_property(_text, "visible_ratio", 1.0, type_time)
	_tween.tween_interval(hold)
	_tween.tween_callback(_next)
