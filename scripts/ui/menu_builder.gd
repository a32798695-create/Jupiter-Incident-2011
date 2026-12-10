class_name UIMenuBuilder
extends RefCounted
## Small factory helpers shared by the menus (consistent look, less code).


static func label(text: String, variation: StringName = &"BodyLabel", size: int = 0) -> Label:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = variation
	if size > 0:
		l.add_theme_font_size_override("font_size", size)
	return l


static func button(text: String, icon: StringName = &"", variation: StringName = &"", min_height: float = 64.0, icon_size: float = 28.0) -> UIJuicyButton:
	var b := UIJuicyButton.new()
	b.text = text
	if variation != &"":
		b.theme_type_variation = variation
	if icon != &"":
		b.icon = UIIcons.get_icon(icon, icon_size)
	b.custom_minimum_size = Vector2(0, min_height)
	b.focus_mode = Control.FOCUS_ALL
	return b


## Dim full-screen backdrop that swallows input.
static func backdrop(alpha: float = 0.62) -> ColorRect:
	var r := ColorRect.new()
	r.color = Color(0.0, 0.01, 0.025, alpha)
	r.set_anchors_preset(Control.PRESET_FULL_RECT)
	r.mouse_filter = Control.MOUSE_FILTER_STOP
	return r


## A centred dialog panel that fits the screen (max size, margins kept).
static func dialog(max_size: Vector2, variation: StringName = &"DialogPanel") -> PanelContainer:
	var p := PanelContainer.new()
	p.theme_type_variation = variation
	p.anchor_left = 0.5
	p.anchor_right = 0.5
	p.anchor_top = 0.5
	p.anchor_bottom = 0.5
	p.offset_left = -max_size.x * 0.5
	p.offset_right = max_size.x * 0.5
	p.offset_top = -max_size.y * 0.5
	p.offset_bottom = max_size.y * 0.5
	p.grow_horizontal = Control.GROW_DIRECTION_BOTH
	p.grow_vertical = Control.GROW_DIRECTION_BOTH
	return p


static func header(text: String, icon: StringName) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	if icon != &"":
		var t := TextureRect.new()
		t.texture = UIIcons.get_icon(icon, 30.0)
		t.modulate = UIPalette.CYAN
		t.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		row.add_child(t)
	var l := label(text, &"HeaderLabel")
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(l)
	return row


## Pops a control in (scale + fade) once it has a size.
static func animate_in(c: Control, delay: float = 0.0) -> void:
	c.modulate.a = 0.0
	c.scale = Vector2(0.96, 0.96)
	var tw := c.create_tween()
	tw.tween_interval(delay)
	tw.tween_callback(func() -> void: c.pivot_offset = c.size * 0.5)
	tw.set_parallel(true)
	tw.tween_property(c, "modulate:a", 1.0, 0.25)
	tw.tween_property(c, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
