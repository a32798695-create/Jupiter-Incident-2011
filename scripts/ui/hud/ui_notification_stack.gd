class_name UINotificationStack
extends VBoxContainer
## Events.notify stack: slides in from the left, coloured by kind
## (&"info", &"success", &"warning", &"danger"), auto-dismisses.

const MAX_ITEMS := 4
const LIFETIME := 4.5
const WIDTH := 340.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 8)


func push(text: String, kind: StringName) -> void:
	while get_child_count() >= MAX_ITEMS:
		var old := get_child(0)
		remove_child(old)
		old.queue_free()
	var col := UIPalette.kind_color(kind)
	var holder := Control.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.clip_contents = false
	var panel := PanelContainer.new()
	panel.theme_type_variation = &"HudPanel"
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := (get_theme_stylebox("panel", &"HudPanel") as StyleBoxFlat).duplicate() as StyleBoxFlat
	sb.border_color = UIPalette.with_alpha(col, 0.55)
	sb.bg_color = Color(col.r * 0.08, col.g * 0.08 + 0.02, col.b * 0.08 + 0.04, 0.78)
	panel.add_theme_stylebox_override("panel", sb)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(row)
	var accent := ColorRect.new()
	accent.color = col
	accent.custom_minimum_size = Vector2(3, 0)
	accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(accent)
	var icon := TextureRect.new()
	icon.texture = UIIcons.get_icon(UIPalette.KIND_ICONS.get(kind, &"info"), 22.0)
	icon.modulate = col
	icon.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(icon)
	var label := Label.new()
	label.theme_type_variation = &"HudLabel"
	label.add_theme_font_size_override("font_size", 17)
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size = Vector2(WIDTH - 80.0, 0)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(label)
	holder.add_child(panel)
	add_child(holder)
	# Size the holder from the panel's minimum size.
	var min_size := panel.get_combined_minimum_size()
	holder.custom_minimum_size = Vector2(WIDTH, min_size.y)
	panel.size = Vector2(WIDTH, min_size.y)
	panel.position.x = -WIDTH - 40.0
	holder.modulate.a = 0.0
	var tw := holder.create_tween()
	tw.set_parallel(true)
	tw.tween_property(panel, "position:x", 0.0, 0.4).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.tween_property(holder, "modulate:a", 1.0, 0.25)
	tw.chain().tween_interval(LIFETIME)
	tw.chain().tween_property(holder, "modulate:a", 0.0, 0.4)
	tw.chain().tween_callback(holder.queue_free)
	var sound := &"notify_warning" if kind == &"warning" or kind == &"danger" else &"notify_info"
	UIPalette.sfx(sound)
