extends Node
## Integration with the real SceneLoader and the real game:
##   main menu -> «ИГРАТЬ» -> launch cutscene -> game.tscn,
##   arrival overlay inside game.tscn (SceneLoader.play_overlay, natural end),
##   finale -> end screen «ИГРА ПРОЙДЕНА» -> «В ГЛАВНОЕ МЕНЮ» -> main menu.
## Run:  godot --headless --path . res://tests/ai/menu_flow_test.tscn
##       ... -- --skip   (press Skip in the launch and finale cutscenes)
## The node detaches itself from current_scene so scene changes don't free it.

var _skip: bool = false
var _fails: int = 0
var _passes: int = 0
var _count: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_skip = "--skip" in OS.get_cmdline_user_args()
	_run.call_deferred()


func _run() -> void:
	get_tree().current_scene = null
	Events.cutscene_started.connect(func(id: StringName) -> void: _inc(StringName("started_" + id)))
	Events.cutscene_finished.connect(func(id: StringName) -> void: _inc(StringName("finished_" + id)))
	Events.game_won.connect(func() -> void: _inc(&"game_won"))
	SceneLoader.overlay_finished.connect(func(_p: String) -> void: _inc(&"overlay_finished"))

	# --- main menu -> ИГРАТЬ -> launch -> game ---------------------------------
	SceneLoader.change_scene(SceneLoader.MAIN_MENU)
	_check(await _wait_scene(SceneLoader.MAIN_MENU, 30.0), "main menu loaded")
	var play := await _wait_button("ИГРАТЬ", 15.0)
	_check(play != null, "button «ИГРАТЬ» enabled")
	if play == null:
		_end()
		return
	play.pressed.emit()
	_check(await _wait_scene(SceneLoader.CUTSCENE_LAUNCH, 30.0), "launch cutscene loaded via SceneLoader")
	_check(GameState.phase == GameState.Phase.CUTSCENE_LAUNCH, "phase CUTSCENE_LAUNCH")
	_check(await _wait(func() -> bool: return _n(&"started_launch") == 1, 5.0), "cutscene_started(launch) once")
	var t0 := Time.get_ticks_msec()
	if _skip:
		await _wait_sec(3.0)
		get_tree().current_scene.call(&"skip")
	_check(await _wait_scene(SceneLoader.GAME, 60.0), "launch -> game.tscn (%.1f s)" % ((Time.get_ticks_msec() - t0) / 1000.0))
	_check(_n(&"finished_launch") == 1, "cutscene_finished(launch) once")
	await _wait_sec(2.0)
	_check(not get_tree().paused, "game running (tree not paused)")

	# --- arrival overlay inside the game ------------------------------------
	var ov: Node = SceneLoader.play_overlay(SceneLoader.CUTSCENE_JUPITER_ARRIVAL)
	_check(ov != null and SceneLoader.is_overlay_active, "arrival overlay started")
	await _wait_sec(0.5)
	_check(get_tree().paused, "tree paused under the overlay")
	t0 = Time.get_ticks_msec()
	_check(await _wait(func() -> bool: return _n(&"overlay_finished") == 1, 30.0), "overlay_finished (%.1f s)" % ((Time.get_ticks_msec() - t0) / 1000.0))
	_check(_n(&"started_jupiter_arrival") == 1 and _n(&"finished_jupiter_arrival") == 1, "arrival cutscene_started/finished once")
	await _wait_sec(0.5)
	_check(not get_tree().paused and not get_tree().root.disable_3d, "game resumed after the overlay")
	_check(_scene_path() == SceneLoader.GAME, "still in game.tscn")

	# --- finale -> main menu ----------------------------------------------
	SceneLoader.change_scene(SceneLoader.CUTSCENE_FINALE)
	_check(await _wait_scene(SceneLoader.CUTSCENE_FINALE, 30.0), "finale loaded via SceneLoader")
	if _skip:
		await _wait_sec(3.0)
		get_tree().current_scene.call(&"skip")
	var menu_btn := await _wait_button("В ГЛАВНОЕ МЕНЮ", 30.0)
	_check(menu_btn != null, "end screen button «В ГЛАВНОЕ МЕНЮ»")
	_check(_has_label("ИГРА ПРОЙДЕНА"), "end screen title «ИГРА ПРОЙДЕНА»")
	_check(_n(&"game_won") == 1 and GameState.phase == GameState.Phase.VICTORY, "game_won once + phase VICTORY")
	if menu_btn != null:
		await _wait_sec(1.0)
		menu_btn.pressed.emit()
		_check(await _wait_scene(SceneLoader.MAIN_MENU, 30.0), "finale -> main menu")
		_check(_n(&"finished_finale") == 1, "cutscene_finished(finale) once")
	_end()


func _end() -> void:
	print("MENU FLOW RESULT: %s (%d passed, %d failed)" % ["PASS" if _fails == 0 else "FAIL", _passes, _fails])
	AudioManager.stop_all()
	await get_tree().process_frame
	OS.delay_msec(300)
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().quit(1 if _fails > 0 else 0)


func _inc(key: StringName) -> void:
	_count[key] = int(_count.get(key, 0)) + 1


func _n(key: StringName) -> int:
	return int(_count.get(key, 0))


func _check(ok: bool, what: String) -> void:
	if ok:
		_passes += 1
	else:
		_fails += 1
	print("%s  %s" % ["PASS" if ok else "FAIL", what])


func _scene_path() -> String:
	var cur := get_tree().current_scene
	return cur.scene_file_path if cur != null else ""


func _wait(cond: Callable, timeout: float) -> bool:
	var end := Time.get_ticks_msec() + int(timeout * 1000.0)
	while Time.get_ticks_msec() < end:
		if cond.call():
			return true
		await get_tree().process_frame
	return bool(cond.call())


func _wait_sec(sec: float) -> void:
	var end := Time.get_ticks_msec() + int(sec * 1000.0)
	while Time.get_ticks_msec() < end:
		await get_tree().process_frame


func _wait_scene(path: String, timeout: float) -> bool:
	return await _wait(func() -> bool: return _scene_path() == path and not SceneLoader.is_loading, timeout)


func _wait_button(text: String, timeout: float) -> BaseButton:
	var found: Array[BaseButton] = []
	var ok := await _wait(func() -> bool:
		var cur := get_tree().current_scene
		if cur == null:
			return false
		for b: Node in cur.find_children("*", "BaseButton", true, false):
			var bb := b as BaseButton
			if str(bb.get(&"text")).strip_edges() == text and bb.is_visible_in_tree() and not bb.disabled:
				found.append(bb)
				return true
		return false, timeout)
	return found[0] if ok and not found.is_empty() else null


func _has_label(text: String) -> bool:
	var cur := get_tree().current_scene
	if cur == null:
		return false
	for l: Node in cur.find_children("*", "Label", true, false):
		if (l as Label).text == text and (l as Label).is_visible_in_tree():
			return true
	return false
