class_name GPBreakerMinigame
extends CanvasLayer
## Breaker mini-task (res://scenes/minigames/breaker_minigame.tscn).
## Three circuit breakers must be switched on in the order shown by the
## blinking indicators, then the big main lever is dragged up. A wrong breaker
## -> sparks, buzz, shake and the sequence resets. The game keeps running
## (oxygen keeps dropping); the panel shows the live O2 level.
## Touch-first (large targets, drag), mouse works too; keys 1/2/3 and holding
## "interact"/"jump" raise the lever on desktop/gamepad.
## Emits Events.breaker_minigame_opened / breaker_minigame_closed(success).

signal finished(success: bool)
signal step_changed(step: int)
signal wrong_order()

const THEME_PATH := "res://ui/theme/main_theme.tres"
const BREAKERS: int = 3

@export var lever_success_threshold: float = 0.9
@export var close_delay_after_success: float = 0.85

## Order of breaker indices to switch on (e.g. [1, 0, 2]).
var sequence: Array[int] = []
## Number of breakers already switched on in the right order.
var step: int = 0
var breaker_on: Array[bool] = [false, false, false]
## 0 (down) .. 1 (up).
var lever: float = 0.0
var lever_unlocked: bool = false
var success: bool = false
var closed: bool = false
var oxygen_ratio: float = 1.0
var status_text: String = ""
var status_kind: StringName = &"info"

var panel: GPBreakerPanel
var _lever_tween: Tween
var _rng := RandomNumberGenerator.new()
var _key_raise := false


func _ready() -> void:
	layer = 25
	_rng.randomize()
	_make_sequence()
	var root := Control.new()
	root.name = "Root"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	if ResourceLoader.exists(THEME_PATH):
		var th := load(THEME_PATH) as Theme
		if th:
			root.theme = th
	add_child(root)
	panel = GPBreakerPanel.new()
	panel.name = "Panel"
	panel.game = self
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(panel)
	_set_status("Включите автомат с мигающим индикатором", &"info")
	if GameState.player and GameState.player.has_method(&"get_survival"):
		var s := GameState.player.call(&"get_survival") as GPSurvival
		if s:
			oxygen_ratio = s.get_ratio(&"oxygen")
	Events.stat_changed.connect(_on_stat_changed)
	Events.breaker_minigame_opened.emit()
	AudioManager.play_ui(&"ui_open")
	panel.play_open()


func _make_sequence() -> void:
	sequence.clear()
	var idx: Array[int] = [0, 1, 2]
	for i in range(idx.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var t := idx[i]
		idx[i] = idx[j]
		idx[j] = t
	# Never the trivial 1-2-3 order.
	if idx == [0, 1, 2]:
		idx = [1, 0, 2]
	sequence = idx


## Index of the breaker whose indicator blinks now (-1 when all are on).
func get_next_breaker() -> int:
	return sequence[step] if step < sequence.size() else -1


## Player flips breaker `index` (UI tap, keys, tests).
func flip_breaker(index: int) -> void:
	if closed or success or index < 0 or index >= BREAKERS or breaker_on[index]:
		return
	if index == get_next_breaker():
		breaker_on[index] = true
		step += 1
		panel.animate_switch(index, true)
		AudioManager.play_sfx(&"breaker_click", null, 0.0, _rng.randf_range(0.95, 1.05))
		Events.haptic_requested.emit(25, 0.35)
		step_changed.emit(step)
		if step >= BREAKERS:
			lever_unlocked = true
			AudioManager.play_sfx(&"console_confirm", null, -4.0)
			_set_status("Цепь собрана! Поднимите главный рубильник", &"success")
		else:
			_set_status("Верно! Следующий автомат: %d из %d" % [step + 1, BREAKERS], &"info")
	else:
		_wrong(index)


func _wrong(index: int) -> void:
	panel.animate_switch(index, true)
	panel.play_error(index)
	AudioManager.play_sfx(&"sparks", null, 0.0)
	AudioManager.play_sfx(&"breaker_click", null, -2.0, 0.8)
	Events.camera_shake_requested.emit(0.35, 0.35)
	Events.haptic_requested.emit(160, 0.9)
	wrong_order.emit()
	_set_status("Неверный порядок! Схема сброшена", &"danger")
	step = 0
	for i in BREAKERS:
		breaker_on[i] = false
	# Everything snaps back down after the spark burst.
	get_tree().create_timer(0.28, false).timeout.connect(_reset_switches)


func _reset_switches() -> void:
	if closed or success:
		return
	for i in BREAKERS:
		panel.animate_switch(i, false)
	_set_status("Включите автомат с мигающим индикатором", &"warning")


## Drag of the main lever (0..1). Releasing above the threshold succeeds.
func set_lever(value: float) -> void:
	if closed or success or not lever_unlocked:
		return
	if _lever_tween and _lever_tween.is_valid():
		_lever_tween.kill()
	lever = clampf(value, 0.0, 1.0)
	if lever >= 0.999:
		_complete()


func release_lever() -> void:
	if closed or success or not lever_unlocked:
		return
	if lever >= lever_success_threshold:
		_complete()
		return
	if _lever_tween and _lever_tween.is_valid():
		_lever_tween.kill()
	_lever_tween = create_tween()
	_lever_tween.tween_property(self, ^"lever", 0.0, 0.25 + lever * 0.2).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	if lever > 0.25:
		AudioManager.play_sfx(&"breaker_click", null, -8.0, 0.7)


func _complete() -> void:
	if success:
		return
	success = true
	if _lever_tween and _lever_tween.is_valid():
		_lever_tween.kill()
	_lever_tween = create_tween()
	_lever_tween.tween_property(self, ^"lever", 1.0, 0.08)
	_set_status("ПИТАНИЕ ВОССТАНОВЛЕНО", &"success")
	Events.haptic_requested.emit(220, 1.0)
	panel.play_success()
	get_tree().create_timer(close_delay_after_success, false).timeout.connect(_close.bind(true))


## Leaves the panel without restoring power (the breaker can be reopened).
func cancel() -> void:
	if success:
		return
	_close(false)


func _close(ok: bool) -> void:
	if closed:
		return
	closed = true
	AudioManager.play_ui(&"ui_back")
	Events.breaker_minigame_closed.emit(ok)
	finished.emit(ok)
	panel.play_close()
	get_tree().create_timer(0.2, false).timeout.connect(queue_free)


func _set_status(text: String, kind: StringName) -> void:
	status_text = text
	status_kind = kind
	if panel:
		panel.queue_redraw()


func _on_stat_changed(stat: StringName, value: float, max_value: float) -> void:
	if stat == &"oxygen" and max_value > 0.0:
		oxygen_ratio = clampf(value / max_value, 0.0, 1.0)


func _unhandled_input(event: InputEvent) -> void:
	if closed or success:
		return
	var k := event as InputEventKey
	if k and k.pressed and not k.echo:
		match k.physical_keycode:
			KEY_1, KEY_KP_1:
				flip_breaker(0)
			KEY_2, KEY_KP_2:
				flip_breaker(1)
			KEY_3, KEY_KP_3:
				flip_breaker(2)


func _process(delta: float) -> void:
	if closed or success or not lever_unlocked or panel.is_dragging():
		return
	# Desktop / gamepad: hold interact (or jump) to raise the lever.
	var raise := Input.is_action_pressed(&"interact") or Input.is_action_pressed(&"jump")
	if raise:
		_key_raise = true
		set_lever(lever + delta * 1.8)
	elif _key_raise:
		_key_raise = false
		release_lever()
