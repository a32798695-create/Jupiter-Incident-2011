extends Node
## Pause menu + game over test bench (no gameplay needed).
## Headless: godot --headless --path . res://tests/ui/screens_test.tscn --quit-after 400 -- --no-save-settings
## Frames:   see tests/ui/README in capture_runner.gd; e.g.
##   --scene=res://tests/ui/screens_test.tscn --shots=1.6,4.6 --call=open_pause@1,close_pause@3,game_over@3.2
## Without capture_runner the bench drives itself (auto=true) and quits.

@export var auto: bool = true

@onready var _pause: Node = $PauseMenu
@onready var _over: Node = $GameOver


func _ready() -> void:
	var sky := Sky.new()
	sky.sky_material = load("res://resources/sky/space_sky_material.tres") as Material
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var cam := Camera3D.new()
	add_child(cam)
	GameState.set_phase(GameState.Phase.CRUISE)
	GameState.run_stats = {"time_sec": 754.0, "keys_killed": 17, "food_eaten": 3, "shots_fired": 120, "shots_hit": 77, "deaths": 0}
	Events.missions_initialized.emit([
		{"id": &"nav_check", "title": "Проверить навигацию на мостике", "description": "Подойдите к навигационному пульту на мостике и проверьте курс автопилота.", "state": 1},
		{"id": &"eat", "title": "Поесть", "description": "Найдите еду на камбузе.", "state": 0},
	])
	Events.stat_changed.emit(&"health", 64.0, 100.0)
	Events.stat_changed.emit(&"oxygen", 38.0, 100.0)
	if auto and not OS.get_cmdline_user_args().has("--bench-manual") and not _launched_by_capture_runner():
		_run_auto()


func _launched_by_capture_runner() -> bool:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--scene="):
			return true
	return false


func _run_auto() -> void:
	await get_tree().create_timer(0.5).timeout
	open_pause()
	assert(get_tree().paused, "pause menu must pause the tree")
	await get_tree().create_timer(1.0, true).timeout
	close_pause()
	assert(not get_tree().paused, "resume must unpause")
	await get_tree().create_timer(0.3, true).timeout
	game_over()
	await get_tree().create_timer(3.0, true).timeout
	assert(not _pause.call(&"can_open"), "pause must be refused after game over")
	print("screens_test: OK")
	get_tree().quit()


func open_pause() -> void:
	_pause.call(&"open")


func close_pause() -> void:
	_pause.call(&"resume")


func game_over() -> void:
	Events.game_over.emit(&"suffocation")
