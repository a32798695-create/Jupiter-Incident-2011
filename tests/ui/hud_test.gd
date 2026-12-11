extends Node3D
## HUD + touch controls test bench driven only by fake Events (no gameplay).
## Headless: godot --headless --path . res://tests/ui/hud_test.tscn -- --touch --no-save-settings
## Frames (see capture_runner.gd):
##   --scene=res://tests/ui/hud_test.tscn --shots=2.2,3.8 [--touch]  at 1280x720 and 2400x1080

var _target: Node3D
var _t: float = 0.0
var _step: int = 0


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
	cam.position = Vector3(0, 1.6, 0)
	add_child(cam)
	cam.make_current()
	var player := Node3D.new()
	player.name = "DummyPlayer"
	player.position = Vector3(0, 0, 0)
	add_child(player)
	GameState.player = player
	_target = Node3D.new()
	_target.name = "NavTarget"
	_target.position = Vector3(-2.5, 1.0, -8.0)
	add_child(_target)

	GameState.set_phase(GameState.Phase.ORBIT)
	Events.missions_initialized.emit([
		{"id": &"nav_check", "title": "Проверить навигацию на мостике", "description": "Подойдите к навигационному пульту.", "state": 1},
		{"id": &"eat", "title": "Поесть на камбузе", "description": "", "state": 0},
		{"id": &"airlock", "title": "Проверить шлюз", "description": "", "state": 0},
		{"id": &"scanners", "title": "Запустить сканеры", "description": "", "state": 0},
		{"id": &"power_weapon", "title": "Восстановить питание", "description": "", "state": 0},
		{"id": &"destroy_keys", "title": "Уничтожить ключи", "description": "", "state": 0},
	])
	Events.stat_changed.emit(&"health", 82.0, 100.0)
	Events.stat_changed.emit(&"hunger", 64.0, 100.0)
	Events.stat_changed.emit(&"oxygen", 100.0, 100.0)
	Events.stat_changed.emit(&"energy", 91.0, 100.0)
	Events.weapon_equipped.emit(&"blaster")
	Events.weapon_ammo_changed.emit(18, 24, -1)
	Events.nav_target_changed.emit(_target, "Мостик")
	Events.player_room_changed.emit(&"bridge", "Мостик")


func _process(delta: float) -> void:
	_t += delta
	var steps: Array[float] = [0.3, 0.5, 0.6, 0.8, 1.0, 1.2, 1.3, 1.5, 3.0, 5.0, 6.0]
	while _step < steps.size() and _t >= steps[_step]:
		_run_step(_step)
		_step += 1


func _run_step(i: int) -> void:
	match i:
		0:
			Events.mission_activated.emit(&"nav_check", "Проверить навигацию на мостике")
		1:
			Events.notify.emit("Двери шлюза заблокированы", &"warning")
			Events.notify.emit("Найдена еда: сухпаёк", &"info")
		2:
			Events.ship_announcement.emit("Внимание экипажу: корабль вышел на расчётную орбиту Юпитера.", &"")
		3:
			Events.interaction_available.emit("Использовать навигационный пульт", &"use")
			Events.interaction_progress.emit(0.45)
		4:
			Events.wave_started.emit(3, 6, 8)
			Events.enemy_count_changed.emit(5, 12, 30)
		5:
			Events.player_damaged.emit(25.0, Vector3(-6, 1.6, 0), &"key")
			Events.player_damaged.emit(15.0, Vector3(0, 1.6, 6), &"key")
			Events.player_damaged.emit(10.0, Vector3(6, 1.6, -2), &"key")
			Events.stat_changed.emit(&"health", 32.0, 100.0)
			Events.stat_critical.emit(&"health", true)
		6:
			Events.blackout_started.emit()
			Events.alarm_changed.emit(true)
			Events.stat_changed.emit(&"oxygen", 22.0, 100.0)
			Events.stat_critical.emit(&"oxygen", true)
		7:
			var dummy := Node.new()
			add_child(dummy)
			for k in 3:
				Events.weapon_fired.emit(&"blaster")
			Events.weapon_ammo_changed.emit(15, 24, -1)
			Events.weapon_hit.emit(dummy, false)
			Events.weapon_hit.emit(dummy, true)
		8:
			Events.weapon_reload_started.emit(1.6)
			Events.interaction_unavailable.emit()
			Events.mission_completed.emit(&"nav_check", "Проверить навигацию на мостике")
			Events.mission_state_changed.emit(&"nav_check", 2)
			_target.position = Vector3(3.0, 1.0, 9.0)
		9:
			Events.game_over.emit(&"keys")
		10:
			print("hud_test: OK")
			if not _launched_by_capture_runner():
				get_tree().quit()


func _launched_by_capture_runner() -> bool:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--scene="):
			return true
	return false
