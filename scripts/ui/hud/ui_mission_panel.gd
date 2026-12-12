class_name UIMissionPanel
extends PanelContainer
## Mission list (all 6): active highlighted with an animated marker and its
## description, completed with a check, locked dimmed. A locked mission that is
## about to appear (Events.mission_pending) counts down «Откроется через N с».
## Collapsible: when collapsed only the active (or upcoming) mission is listed.

const STATE_LOCKED := 0
const STATE_ACTIVE := 1
const STATE_DONE := 2
const WIDTH := 330.0

var collapsed: bool = false

var _rows: Dictionary = {}       # id -> Dictionary of row nodes/data
var _order: Array[StringName] = []
var _list: VBoxContainer
var _count: Label
var _chevron: TextureRect
var _time: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme_type_variation = &"HudPanel"
	custom_minimum_size = Vector2(WIDTH, 0)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(box)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	box.add_child(header)
	var icon := TextureRect.new()
	icon.texture = UIIcons.get_icon(&"missions", 20.0)
	icon.modulate = UIPalette.CYAN
	icon.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	header.add_child(icon)
	var title := Label.new()
	title.text = "ЗАДАНИЯ"
	title.theme_type_variation = &"HudValue"
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_color_override("font_color", UIPalette.CYAN)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	_count = Label.new()
	_count.theme_type_variation = &"HudValue"
	_count.add_theme_font_size_override("font_size", 15)
	_count.add_theme_color_override("font_color", UIPalette.TEXT_DIM)
	header.add_child(_count)
	_chevron = TextureRect.new()
	_chevron.texture = UIIcons.get_icon(&"chevron_right", 14.0)
	_chevron.modulate = UIPalette.TEXT_DIM
	_chevron.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	_chevron.pivot_offset = Vector2(7, 7)
	_chevron.rotation = PI * 0.5
	header.add_child(_chevron)
	var sep := HSeparator.new()
	sep.add_theme_constant_override("separation", 2)
	box.add_child(sep)
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 7)
	box.add_child(_list)
	for n in [header, title, icon, _count, _chevron, sep, _list]:
		(n as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	_update_count()


func set_missions(missions: Array) -> void:
	for id in _order:
		(_rows[id]["root"] as Control).queue_free()
	_rows.clear()
	_order.clear()
	for m in missions:
		if m is Dictionary:
			var d := m as Dictionary
			_ensure_row(StringName(d.get("id", &"")), String(d.get("title", "")), String(d.get("description", "")), int(d.get("state", 0)))
	_refresh_all()


func set_state(id: StringName, state: int) -> void:
	var row := _ensure_row(id, "", "", state)
	row["state"] = state
	if state != STATE_LOCKED:
		row["pending"] = 0.0
	_refresh_row(id)
	_update_visibility()
	_update_count()
	if state == STATE_DONE:
		var check := row["icon"] as TextureRect
		UIFx.punch(check, 0.6, 0.45)


## Counts down on a locked row until the mission appears (seconds <= 0 hides it).
func set_pending(id: StringName, seconds: float) -> void:
	var row := _ensure_row(id, "", "", -1)
	if int(row["state"]) != STATE_LOCKED:
		seconds = 0.0
	row["pending"] = maxf(seconds, 0.0)
	row["pending_shown"] = -1
	_refresh_row(id)
	_update_visibility()
	if seconds > 0.0:
		UIFx.punch(row["icon"] as Control, 0.5, 0.4)


## Seconds until `id` appears (0 when it is not counting down).
func get_pending(id: StringName) -> float:
	return float(_rows[id].get("pending", 0.0)) if _rows.has(id) else 0.0


func set_text(id: StringName, title: String, description: String) -> void:
	var row := _ensure_row(id, title, description, -1)
	if not title.is_empty():
		row["title"] = title
	row["description"] = description
	_refresh_row(id)


func set_title(id: StringName, title: String) -> void:
	if title.is_empty():
		return
	var row := _ensure_row(id, title, "", -1)
	row["title"] = title
	_refresh_row(id)


func toggle() -> void:
	set_collapsed(not collapsed)


func set_collapsed(on: bool) -> void:
	collapsed = on
	var tw := create_tween()
	tw.tween_property(_chevron, "rotation", 0.0 if on else PI * 0.5, 0.2)
	_update_visibility()


func get_active_title() -> String:
	for id in _order:
		if int(_rows[id]["state"]) == STATE_ACTIVE:
			return String(_rows[id]["title"])
	return ""


func _process(delta: float) -> void:
	_time += delta
	for id in _order:
		var row: Dictionary = _rows[id]
		if int(row["state"]) == STATE_ACTIVE:
			var bar := row["bar"] as ColorRect
			bar.modulate.a = 0.55 + 0.45 * sin(_time * 4.0)
			var icon := row["icon"] as TextureRect
			icon.rotation = sin(_time * 2.0) * 0.12
		elif float(row.get("pending", 0.0)) > 0.0:
			row["pending"] = maxf(float(row["pending"]) - delta, 0.0)
			if ceili(float(row["pending"])) != int(row.get("pending_shown", -1)):
				_refresh_row(id)
				if float(row["pending"]) <= 0.0:
					_update_visibility()
			var lock := row["icon"] as TextureRect
			lock.modulate.a = 0.6 + 0.4 * sin(_time * 5.0)


func _ensure_row(id: StringName, title: String, description: String, state: int) -> Dictionary:
	if _rows.has(id):
		return _rows[id]
	var root := HBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bar := ColorRect.new()
	bar.custom_minimum_size = Vector2(3, 0)
	bar.color = UIPalette.ORANGE
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bar)
	var icon := TextureRect.new()
	icon.custom_minimum_size = Vector2(18, 22)
	icon.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	icon.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	icon.pivot_offset = Vector2(9, 11)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(icon)
	var texts := VBoxContainer.new()
	texts.add_theme_constant_override("separation", 1)
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(texts)
	var t := Label.new()
	t.theme_type_variation = &"HudLabel"
	t.add_theme_font_size_override("font_size", 16)
	t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	t.custom_minimum_size = Vector2(WIDTH - 70.0, 0)
	texts.add_child(t)
	var d := Label.new()
	d.theme_type_variation = &"HudLabel"
	d.add_theme_font_size_override("font_size", 14)
	d.add_theme_color_override("font_color", UIPalette.TEXT_DIM)
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	d.custom_minimum_size = Vector2(WIDTH - 70.0, 0)
	texts.add_child(d)
	_list.add_child(root)
	var row := {"root": root, "bar": bar, "icon": icon, "title_label": t, "desc_label": d,
		"title": title, "description": description, "state": maxi(state, 0),
		"pending": 0.0, "pending_shown": -1}
	_rows[id] = row
	_order.append(id)
	_refresh_row(id)
	_update_visibility()
	_update_count()
	return row


func _refresh_all() -> void:
	for id in _order:
		_refresh_row(id)
	_update_visibility()
	_update_count()


func _refresh_row(id: StringName) -> void:
	var row: Dictionary = _rows[id]
	var state := int(row["state"])
	var t := row["title_label"] as Label
	var d := row["desc_label"] as Label
	var icon := row["icon"] as TextureRect
	var bar := row["bar"] as ColorRect
	var pending := float(row.get("pending", 0.0))
	var counting := state == STATE_LOCKED and pending > 0.0
	t.text = String(row["title"])
	if counting:
		row["pending_shown"] = ceili(pending)
		d.text = "Откроется через %d с" % ceili(pending)
		d.add_theme_color_override("font_color", UIPalette.CYAN)
	else:
		d.text = String(row["description"])
		d.add_theme_color_override("font_color", UIPalette.TEXT_DIM)
	d.visible = (state == STATE_ACTIVE or counting) and not d.text.is_empty()
	bar.visible = state == STATE_ACTIVE
	icon.rotation = 0.0
	match state:
		STATE_ACTIVE:
			icon.texture = UIIcons.get_icon(&"diamond", 14.0)
			icon.modulate = UIPalette.ORANGE
			t.add_theme_color_override("font_color", Color.WHITE)
			(row["root"] as Control).modulate.a = 1.0
		STATE_DONE:
			icon.texture = UIIcons.get_icon(&"check", 16.0)
			icon.modulate = UIPalette.GREEN
			t.add_theme_color_override("font_color", UIPalette.GREEN.lerp(UIPalette.TEXT_DIM, 0.45))
			(row["root"] as Control).modulate.a = 0.85
		_:
			icon.texture = UIIcons.get_icon(&"lock", 14.0)
			icon.modulate = UIPalette.CYAN if counting else UIPalette.TEXT_DIM
			t.add_theme_color_override("font_color", UIPalette.TEXT if counting else UIPalette.TEXT_DIM)
			(row["root"] as Control).modulate.a = 0.9 if counting else 0.5


func _update_visibility() -> void:
	var any_active := false
	var upcoming: StringName = &""
	for id in _order:
		var row: Dictionary = _rows[id]
		if int(row["state"]) == STATE_ACTIVE:
			any_active = true
		elif int(row["state"]) == STATE_LOCKED and float(row.get("pending", 0.0)) > 0.0 and upcoming == &"":
			upcoming = id
	var fallback: StringName = upcoming if upcoming != &"" else (_order.back() if not _order.is_empty() else &"")
	for id in _order:
		var row: Dictionary = _rows[id]
		var state := int(row["state"])
		(row["root"] as Control).visible = not collapsed or state == STATE_ACTIVE or (not any_active and id == fallback)
	set_process(any_active or upcoming != &"")


func _update_count() -> void:
	var done := 0
	for id in _order:
		if int(_rows[id]["state"]) == STATE_DONE:
			done += 1
	_count.text = "%d/%d" % [done, _order.size()] if _order.size() > 0 else ""
