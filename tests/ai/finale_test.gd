extends Node
## Finale flow test: seeds GameState.run_stats, plays the finale, checks the end
## screen (VICTORY phase, Events.game_won once, finished NOT emitted yet), then
## presses «В ГЛАВНОЕ МЕНЮ» and expects finished + cutscene_finished.
## Natural:  godot --headless --path . --fixed-fps 30 res://tests/ai/finale_test.tscn
## Skip:     ... res://tests/ai/finale_test.tscn -- --skip   (skip at 2 s -> end screen)
## Review:   tests/ai/render_cutscene.sh tests/ai/finale_test.tscn 19 <dir>

var cs: Node
var _won: int = 0
var _finished: int = 0
var _cs_finished: int = 0
var _t: float = 0.0
var _skip_mode: bool = false
var _skipped: bool = false
var _press_t: float = -1.0
var _check_t: float = 19.0
var _fails: int = 0
var _done: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_skip_mode = "--skip" in OS.get_cmdline_user_args()
	if _skip_mode:
		_check_t = 5.0
	GameState.run_stats = {"time_sec": 1384.0, "keys_killed": 70, "food_eaten": 9, "shots_fired": 214, "shots_hit": 151, "deaths": 1}
	Events.game_won.connect(func() -> void: _won += 1)
	Events.cutscene_finished.connect(func(_id: StringName) -> void: _cs_finished += 1)
	cs = (load("res://scenes/cutscenes/cutscene_finale.tscn") as PackedScene).instantiate()
	cs.connect(&"finished", func() -> void: _finished += 1)
	add_child(cs)


func _process(delta: float) -> void:
	if _done:
		return
	_t += delta
	if _skip_mode and not _skipped and _t > 2.0:
		_skipped = true
		cs.call(&"skip")
	if _press_t < 0.0 and _t > _check_t:
		var shown: bool = cs.get(&"_screen_shown")
		print("FINALE: t=%.2f screen=%s won=%d phase=%d finished=%d" % [float(cs.get(&"time")), str(shown), _won, GameState.phase, _finished])
		if not shown:
			_fail("end screen not shown")
		if _won != 1:
			_fail("game_won emitted %d times" % _won)
		if GameState.phase != GameState.Phase.VICTORY:
			_fail("phase is not VICTORY")
		if _finished != 0:
			_fail("finished emitted before the menu button")
		_press_t = _t
		cs.call(&"_go_menu")
	if _press_t > 0.0 and _t > _press_t + 1.5:
		_done = true
		if _finished != 1 or _cs_finished != 1:
			_fail("finished %d / cutscene_finished %d after menu button" % [_finished, _cs_finished])
		print("FINALE TEST (%s): %s" % ["skip" if _skip_mode else "natural", "PASS" if _fails == 0 else "FAIL"])
		AudioManager.stop_all()
		await get_tree().process_frame
		OS.delay_msec(300)
		await get_tree().process_frame
		get_tree().quit(0 if _fails == 0 else 1)


func _fail(msg: String) -> void:
	_fails += 1
	print("FAIL ", msg)
