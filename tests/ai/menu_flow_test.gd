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
## What the freshly swapped-in scene did while the loading screen was still up
## (scene path -> {frames, started, time, music, phase}). Nothing may start then.
var _under_loading: Dictionary = {}
var _loading_target: String = ""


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
	SceneLoader.loading_started.connect(func(p: String) -> void: _loading_target = p)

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
	var ul: Dictionary = _under_loading.get(SceneLoader.CUTSCENE_LAUNCH, {})
	_check(int(ul.get("frames", 0)) >= 3, "launch cutscene was in the tree under the loading screen (%d frames)" % int(ul.get("frames", 0)))
	_check(not bool(ul.get("started", true)) and is_zero_approx(float(ul.get("time", -1.0))), "launch timeline did not start under the loading screen")
	_check(not bool(ul.get("music", true)), "no launch music / countdown under the loading screen")
	var launch: Node = get_tree().current_scene
	_check(launch.call(&"is_started"), "launch timeline started once the loading screen was gone")
	await _wait_sec(0.5)
	# The clock follows the launch music only — not the menu music still playing on frame 1.
	var lt := float(launch.get(&"time"))
	_check(lt > 0.2 and lt < 1.5 and AudioManager.get_music_id() == &"music_launch", "launch timeline running from t = 0 in real time (t = %.2f after 0.5 s)" % lt)
	_check(await _wait(func() -> bool: return float(launch.get(&"_cd_start")) >= 0.0, 6.0) and absf(float(launch.get(&"_cd_start")) - 3.0) < 0.1, "countdown «3… 2… 1… GO!» starts at t = 3 s (%.2f)" % float(launch.get(&"_cd_start")))
	var t0 := Time.get_ticks_msec()
	if _skip:
		await _wait_sec(3.0)
		get_tree().current_scene.call(&"skip")
	_check(await _wait_scene(SceneLoader.GAME, 60.0), "launch -> game.tscn (%.1f s)" % ((Time.get_ticks_msec() - t0) / 1000.0))
	_check(_n(&"finished_launch") == 1, "cutscene_finished(launch) once")
	var ug: Dictionary = _under_loading.get(SceneLoader.GAME, {})
	_check(int(ug.get("frames", 0)) >= 3 and not bool(ug.get("phase", true)), "game flow did not start under the loading screen (%d frames)" % int(ug.get("frames", 0)))
	_check(GameState.phase == GameState.Phase.CRUISE, "game flow started (CRUISE) once the loading screen was gone")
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
	var uf: Dictionary = _under_loading.get(SceneLoader.CUTSCENE_FINALE, {})
	_check(int(uf.get("frames", 0)) >= 3 and not bool(uf.get("started", true)) and not bool(uf.get("music", true)), "finale did not start under the loading screen (%d frames)" % int(uf.get("frames", 0)))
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


func _process(_delta: float) -> void:
	if not SceneLoader.is_loading or _loading_target.is_empty():
		return
	var cur := get_tree().current_scene
	if cur == null or cur.scene_file_path != _loading_target:
		return
	var rec: Dictionary = _under_loading.get(_loading_target, {"frames": 0, "started": false, "time": 0.0, "music": false, "phase": false})
	rec["frames"] = int(rec["frames"]) + 1
	if cur.has_method(&"is_started"):
		rec["started"] = bool(rec["started"]) or bool(cur.call(&"is_started"))
		rec["time"] = maxf(float(rec["time"]), float(cur.get(&"time")))
	if cur.has_method(&"is_started") and AudioManager.get_music_id() in [&"music_launch", &"music_victory"]:
		rec["music"] = true
	if _loading_target == SceneLoader.GAME and GameState.phase == GameState.Phase.CRUISE:
		rec["phase"] = true
	_under_loading[_loading_target] = rec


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
