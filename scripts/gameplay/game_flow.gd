class_name GPGameFlow
extends Node
## Game flow state machine of game.tscn (docs §1.1 / §1.2):
## CRUISE (missions 1-4) -> arrival overlay -> ORBIT (~10 s) -> BLACKOUT
## (breaker mini-task, O2 drains) -> power restored -> INVASION (weapon pickup,
## waves, mission 6 counter) -> all keys dead -> finale scene.
## Each next mission appears `mission_chain_delay` (10 s) after the previous
## one is completed; 4 -> 5 is bridged by the arrival cutscene + the orbit calm.
## Supports starting at CRUISE / ORBIT / BLACKOUT / INVASION, the F8
## "debug_skip" action (debug builds) and death -> game over.

signal step_changed(step: int)
## Emitted right before the finale scene change (tests disable the change).
signal finale_requested(scene_path: String)

enum Step { NONE, NAV, EAT, AIRLOCK, SCANNERS, ARRIVAL, ORBIT, BLACKOUT, RESTORED, WEAPON, COMBAT, FINALE, DEAD }


## Seconds from completing a mission to the next one appearing (1->2->3->4, 5->6).
@export var mission_chain_delay: float = 10.0
@export var autopilot_announce_delay: float = 1.6
@export var arrival_delay: float = 1.6
@export var arrival_overlay_timeout: float = 75.0
## Calm in orbit after the arrival cutscene until the blackout (mission 5).
@export var orbit_calm_duration: float = 10.0
@export var intruder_delay: float = 1.5
@export var invasion_wave_delay: float = 2.0
## Seconds from taking the blaster (mission 5 done) to mission 6 appearing.
@export var mission6_delay: float = 10.0
@export var death_screen_delay: float = 1.4
@export var finale_delay: float = 3.4
@export var slowmo_scale: float = 0.3
@export var slowmo_duration: float = 1.3
## Tests set this to false to stay in the game scene at the finale.
@export var scene_change_enabled: bool = true
## Total keys of the wave timeline (docs §1.4) until AI reports the real total.
@export var keys_total_default: int = 70

var game: GPGame
var missions := GPMissionManager.new()
var step: int = Step.NONE
var start_phase: int = GameState.Phase.CRUISE

var _token := 0
var _loops: Dictionary = {}
var _minigame: GPBreakerMinigame
var _o2_warned := false
var _arrival_done := false
var _keys_total := 70
var _keys_remaining := 70
var _attack_started := false
var _finale_started := false
var _overlay: Node
var _slowmo_tween: Tween
## Next mission waiting out its pause (&"" = none) and what activates it.
var _pending_mission: StringName = &""
var _pending_activate := Callable()
var _pending_serial := 0


func setup(p_game: GPGame) -> void:
	game = p_game
	add_child(missions)
	_keys_total = keys_total_default
	_keys_remaining = keys_total_default
	Events.food_eaten.connect(_on_food_eaten)
	Events.weapon_equipped.connect(_on_weapon_equipped)
	Events.enemy_count_changed.connect(_on_enemy_count_changed)
	Events.all_enemies_defeated.connect(_on_all_enemies_defeated)
	Events.player_died.connect(_on_player_died)
	Events.stat_changed.connect(_on_stat_changed)
	Events.game_paused.connect(_on_game_paused)
	for id: StringName in game.devices:
		var d := game.devices[id] as GPDeviceInteractable
		d.interacted.connect(_on_device_interacted.bind(id))


func _exit_tree() -> void:
	_stop_all_loops(0.3)
	Engine.time_scale = 1.0


# --- start ------------------------------------------------------------------------

func start(phase: int) -> void:
	start_phase = phase
	missions.reset()
	_set_hud_visible(true)
	if game.player:
		game.player.survival.emit_all()
	match phase:
		GameState.Phase.ORBIT:
			_start_at_orbit()
		GameState.Phase.BLACKOUT:
			_start_at_blackout()
		GameState.Phase.INVASION:
			_start_at_invasion()
		_:
			_start_cruise()
	_capture_mouse(true)


func _start_cruise() -> void:
	GameState.set_checkpoint(GameState.Phase.CRUISE)
	GameState.set_phase(GameState.Phase.CRUISE)
	Events.lighting_mode_changed.emit(&"normal")
	Events.space_view_mode_changed.emit(&"cruise")
	Events.alarm_changed.emit(false)
	_start_loop(&"hum", &"amb_ship_hum", -6.0)
	_start_loop(&"engine", &"amb_engine", -8.0)
	AudioManager.play_music(&"music_cruise", 2.5)
	_device_screen(&"nav", &"idle")
	_device_screen(&"airlock", &"idle")
	_device_screen(&"scanner", &"idle")
	_breaker_visual(false, true)
	_publish_missions(GPMissionManager.NAV_CHECK)
	_activate_nav()
	_after(autopilot_announce_delay, _announce.bind("Автопилот активирован. Курс — Юпитер.", &"vo_autopilot"))


func _start_at_orbit() -> void:
	GameState.set_checkpoint(GameState.Phase.CRUISE)
	Events.lighting_mode_changed.emit(&"normal")
	Events.alarm_changed.emit(false)
	_start_loop(&"hum", &"amb_ship_hum", -6.0)
	_mark_devices_done()
	_breaker_visual(false, true)
	missions.preset_completed_before(GPMissionManager.POWER_WEAPON)
	missions.publish()
	_enter_orbit()


func _start_at_blackout() -> void:
	Events.lighting_mode_changed.emit(&"normal")
	Events.space_view_mode_changed.emit(&"orbit")
	_mark_devices_done()
	missions.preset_completed_before(GPMissionManager.POWER_WEAPON)
	missions.publish()
	_enter_blackout()


func _start_at_invasion() -> void:
	GameState.set_checkpoint(GameState.Phase.BLACKOUT)
	GameState.set_phase(GameState.Phase.INVASION)
	Events.lighting_mode_changed.emit(&"restored")
	Events.space_view_mode_changed.emit(&"orbit")
	Events.alarm_changed.emit(true)
	_start_loop(&"hum", &"amb_ship_hum", -8.0)
	_start_loop(&"siren", &"siren", -16.0)
	AudioManager.play_music(&"music_combat", 1.0)
	_mark_devices_done()
	_breaker_visual(false, true)
	missions.preset_completed_before(GPMissionManager.DESTROY_KEYS)
	missions.publish()
	if game.weapon_pickup:
		game.weapon_pickup.take()
	if game.player:
		game.player.equip_blaster(true)
	_set_step(Step.COMBAT)
	_activate_destroy_keys()
	_after(invasion_wave_delay, _begin_attack)


func _publish_missions(active: StringName) -> void:
	missions.preset_completed_before(active)
	missions.preset_active(active)
	missions.publish()
	missions.announce(active)


# --- missions 1-4 -------------------------------------------------------------------

func _activate_nav() -> void:
	_set_step(Step.NAV)
	missions.activate(GPMissionManager.NAV_CHECK)
	_enable_device(&"nav", true)
	_device_screen(&"nav", &"active")
	_nav_to_anchor(&"Anchor_NavConsole", "Навигационный пульт")


func _activate_eat() -> void:
	_set_step(Step.EAT)
	missions.activate(GPMissionManager.EAT)
	_update_food_target()


func _update_food_target() -> void:
	if step != Step.EAT:
		return
	var from := game.player.global_position if game.player else Vector3.ZERO
	var item := game.food.get_nearest_food(from, &"quarters") if game.food else null
	Events.nav_target_changed.emit(item, "Еда" if item else "")


func _activate_airlock() -> void:
	_set_step(Step.AIRLOCK)
	missions.activate(GPMissionManager.AIRLOCK)
	_enable_device(&"airlock", true)
	_device_screen(&"airlock", &"active")
	_nav_to_anchor(&"Anchor_AirlockPanel", "Панель шлюза")


func _activate_scanners() -> void:
	_set_step(Step.SCANNERS)
	missions.activate(GPMissionManager.SCANNERS)
	_enable_device(&"scanner", true)
	_device_screen(&"scanner", &"active")
	_nav_to_anchor(&"Anchor_ScannerConsole", "Пульт сканеров")


func _on_device_interacted(_by: Node, id: StringName) -> void:
	match id:
		&"nav":
			if step == Step.NAV:
				_enable_device(&"nav", false)
				missions.complete(GPMissionManager.NAV_CHECK)
				Events.notify.emit("Навигация в норме. Курс подтверждён.", &"success")
				_clear_nav()
				_queue_mission(GPMissionManager.EAT, mission_chain_delay, _activate_eat)
		&"airlock":
			if step == Step.AIRLOCK:
				_enable_device(&"airlock", false)
				missions.complete(GPMissionManager.AIRLOCK)
				Events.notify.emit("Давление в шлюзе в норме.", &"success")
				_clear_nav()
				_queue_mission(GPMissionManager.SCANNERS, mission_chain_delay, _activate_scanners)
		&"scanner":
			if step == Step.SCANNERS:
				_enable_device(&"scanner", false)
				missions.complete(GPMissionManager.SCANNERS)
				Events.notify.emit("Сканеры откалиброваны. Подходим к Юпитеру…", &"success")
				_clear_nav()
				_set_step(Step.ARRIVAL)
				_after(arrival_delay, _start_arrival)
		&"breaker":
			if step == Step.BLACKOUT:
				_open_breaker()


func _on_food_eaten(_food_id: StringName, _hunger: float) -> void:
	if step == Step.EAT:
		missions.complete(GPMissionManager.EAT)
		Events.notify.emit("Вы подкрепились.", &"success")
		_clear_nav()
		_queue_mission(GPMissionManager.AIRLOCK, mission_chain_delay, _activate_airlock)


# --- arrival cutscene ------------------------------------------------------------------

func _start_arrival() -> void:
	_set_step(Step.ARRIVAL)
	GameState.set_phase(GameState.Phase.CUTSCENE_ARRIVAL)
	_arrival_done = false
	_lock_player(&"cutscene", true)
	_set_hud_visible(false)
	_capture_mouse(false)
	var path := SceneLoader.CUTSCENE_JUPITER_ARRIVAL
	if GameState.skip_cutscenes or not ResourceLoader.exists(path):
		# No overlay: a short fade covers the jump to orbit.
		SceneLoader.fade_out(0.35)
		_after(0.5, _end_arrival)
		return
	if not SceneLoader.overlay_finished.is_connected(_on_overlay_finished):
		SceneLoader.overlay_finished.connect(_on_overlay_finished)
	_overlay = SceneLoader.play_overlay(path)
	# Safety net (counts while the tree is paused by the overlay).
	get_tree().create_timer(arrival_overlay_timeout, true).timeout.connect(_on_overlay_timeout.bind(_token))


func _on_overlay_finished(_path: String) -> void:
	_end_arrival()


func _on_overlay_timeout(token: int) -> void:
	if token != _token or _arrival_done:
		return
	push_warning("GPGameFlow: arrival overlay did not finish in time, continuing")
	if _overlay and is_instance_valid(_overlay):
		_overlay.queue_free()
	get_tree().paused = false
	get_tree().root.disable_3d = false
	_end_arrival()


func _end_arrival() -> void:
	if _arrival_done:
		return
	_arrival_done = true
	_overlay = null
	if SceneLoader.overlay_finished.is_connected(_on_overlay_finished):
		SceneLoader.overlay_finished.disconnect(_on_overlay_finished)
	_lock_player(&"cutscene", false)
	_set_hud_visible(true)
	_capture_mouse(true)
	SceneLoader.fade_in(0.5)
	_enter_orbit()


# --- orbit / blackout -------------------------------------------------------------------

func _enter_orbit() -> void:
	_set_step(Step.ORBIT)
	GameState.set_phase(GameState.Phase.ORBIT)
	Events.space_view_mode_changed.emit(&"orbit")
	_stop_loop(&"engine", 2.5)
	_start_loop(&"orbit", &"amb_orbit", -8.0)
	AudioManager.stop_music(3.0)
	_after(1.2, _announce.bind("Выход на орбиту Юпитера завершён.", &"vo_orbit"))
	_after(orbit_calm_duration, _enter_blackout)


func _enter_blackout() -> void:
	if step == Step.BLACKOUT or step == Step.DEAD:
		return
	_set_step(Step.BLACKOUT)
	GameState.set_phase(GameState.Phase.BLACKOUT)
	GameState.set_checkpoint(GameState.Phase.BLACKOUT)
	_o2_warned = false
	Events.alarm_changed.emit(true)
	Events.lighting_mode_changed.emit(&"blackout")
	Events.blackout_started.emit()
	AudioManager.play_sfx(&"power_down")
	_stop_loop(&"hum", 0.4)
	_stop_loop(&"engine", 0.4)
	_stop_loop(&"orbit", 0.8)
	_start_loop(&"siren", &"siren", -5.0)
	AudioManager.play_music(&"music_tension", 1.5)
	_announce("Внимание! Критический сбой энергосистемы!", &"vo_power_failure")
	Events.notify.emit("Критический сбой энергосистемы! Восстановите питание.", &"danger")
	Events.camera_shake_requested.emit(0.6, 0.9)
	Events.haptic_requested.emit(350, 1.0)
	_breaker_visual(true, false)
	for id: StringName in [&"nav", &"airlock", &"scanner"]:
		_device_screen(id, &"off")
	missions.activate(GPMissionManager.POWER_WEAPON)
	missions.set_description(GPMissionManager.POWER_WEAPON, "Доберитесь до электрощитовой")
	_enable_device(&"breaker", true)
	_nav_to_anchor(&"Anchor_Breaker", "Электрощитовая")


func _on_stat_changed(stat: StringName, value: float, max_value: float) -> void:
	if stat != &"oxygen" or step != Step.BLACKOUT or _o2_warned or max_value <= 0.0:
		return
	if value / max_value <= 0.3:
		_o2_warned = true
		_announce("Уровень кислорода критический.", &"vo_oxygen_low")
		Events.notify.emit("Кислород на исходе!", &"warning")


func _open_breaker() -> void:
	if _minigame != null and is_instance_valid(_minigame):
		return
	var scene_path := GPGame.MINIGAME_SCENE
	if ResourceLoader.exists(scene_path):
		_minigame = (load(scene_path) as PackedScene).instantiate() as GPBreakerMinigame
	if _minigame == null:
		_minigame = GPBreakerMinigame.new()
	_minigame.finished.connect(_on_minigame_finished)
	_enable_device(&"breaker", false)
	_lock_player(&"minigame", true)
	Events.touch_controls_visibility_requested.emit(false)
	_capture_mouse(false)
	missions.set_description(GPMissionManager.POWER_WEAPON, "Включите автоматы и поднимите рубильник")
	game.add_child(_minigame)


## The open breaker mini-task (or null).
func get_minigame() -> GPBreakerMinigame:
	return _minigame if _minigame != null and is_instance_valid(_minigame) else null


func _on_minigame_finished(success: bool) -> void:
	_minigame = null
	_lock_player(&"minigame", false)
	if step == Step.DEAD:
		return
	Events.touch_controls_visibility_requested.emit(true)
	_capture_mouse(true)
	if success:
		_power_restored()
	else:
		_enable_device(&"breaker", true)
		missions.set_description(GPMissionManager.POWER_WEAPON, "Восстановите питание на электрощите")


func _power_restored() -> void:
	if step != Step.BLACKOUT:
		return
	_set_step(Step.RESTORED)
	_enable_device(&"breaker", false)
	AudioManager.play_sfx(&"lever_pull")
	AudioManager.play_sfx(&"power_up")
	_breaker_visual(false, true)
	Events.lighting_mode_changed.emit(&"restored")
	Events.power_restored.emit()
	_set_loop_volume(&"siren", -16.0)
	_start_loop(&"hum", &"amb_ship_hum", -8.0)
	_announce("Питание восстановлено.", &"vo_power_restored")
	Events.notify.emit("Питание восстановлено", &"success")
	Events.camera_shake_requested.emit(0.25, 0.4)
	for id: StringName in [&"nav", &"airlock", &"scanner"]:
		_device_screen(id, &"idle")
	missions.set_description(GPMissionManager.POWER_WEAPON, "Питание восстановлено")
	_clear_nav()
	_after(intruder_delay, _start_invasion)


# --- invasion -----------------------------------------------------------------------------

func _start_invasion() -> void:
	if step != Step.RESTORED:
		return
	_set_step(Step.WEAPON)
	GameState.set_phase(GameState.Phase.INVASION)
	_announce("Внимание! Обнаружено вторжение!", &"vo_intruders")
	Events.notify.emit("Обнаружено вторжение! Заберите бластер в оружейной.", &"danger")
	_begin_attack()
	AudioManager.play_music(&"music_combat", 0.8)
	Events.camera_shake_requested.emit(0.45, 0.6)
	missions.set_description(GPMissionManager.POWER_WEAPON, "Заберите бластер в оружейной")
	if game.weapon_pickup:
		game.weapon_pickup.enabled = true
		Events.nav_target_changed.emit(game.weapon_pickup, "Оружейная")
	else:
		_nav_to_anchor(&"Anchor_WeaponPickup", "Оружейная")


func _begin_attack() -> void:
	if _attack_started or step == Step.DEAD:
		return
	_attack_started = true
	if start_phase == GameState.Phase.INVASION:
		_announce("Внимание! Обнаружено вторжение!", &"vo_intruders")
	Events.enemy_attack_started.emit()


func _on_weapon_equipped(_weapon_id: StringName) -> void:
	if step != Step.WEAPON:
		return
	missions.complete(GPMissionManager.POWER_WEAPON)
	_announce("Оружие получено.", &"vo_weapon")
	_clear_nav()
	_set_step(Step.COMBAT)
	_queue_mission(GPMissionManager.DESTROY_KEYS, mission6_delay, _activate_destroy_keys, Step.COMBAT)


func _activate_destroy_keys() -> void:
	if step == Step.DEAD or _finale_started:
		return
	missions.set_description(GPMissionManager.DESTROY_KEYS, "Осталось: %d" % _keys_remaining)
	missions.activate(GPMissionManager.DESTROY_KEYS)


func _on_enemy_count_changed(alive: int, killed: int, total: int) -> void:
	if total > 0:
		_keys_total = total
	_keys_remaining = maxi(_keys_total - killed, alive)
	if missions.get_state(GPMissionManager.DESTROY_KEYS) != GPMissionManager.COMPLETED:
		missions.set_description(GPMissionManager.DESTROY_KEYS, "Осталось: %d" % _keys_remaining)


func _on_all_enemies_defeated() -> void:
	if _finale_started or step == Step.DEAD:
		return
	_finale_started = true
	_cancel_pending_mission()
	_set_step(Step.FINALE)
	if not missions.is_completed(GPMissionManager.POWER_WEAPON):
		missions.complete(GPMissionManager.POWER_WEAPON)
	_keys_remaining = 0
	missions.set_description(GPMissionManager.DESTROY_KEYS, "Осталось: 0")
	if not missions.is_active(GPMissionManager.DESTROY_KEYS):
		missions.activate(GPMissionManager.DESTROY_KEYS)
	missions.complete(GPMissionManager.DESTROY_KEYS)
	_clear_nav()
	_announce("Угроза устранена. Курс — Земля.", &"vo_all_clear")
	Events.notify.emit("Угроза устранена!", &"success")
	Events.alarm_changed.emit(false)
	Events.lighting_mode_changed.emit(&"normal")
	_stop_loop(&"siren", 1.5)
	AudioManager.stop_music(2.5)
	_play_slowmo()
	get_tree().create_timer(finale_delay, false, false, true).timeout.connect(_finale_change.bind(_token))


func _play_slowmo() -> void:
	Engine.time_scale = slowmo_scale
	if _slowmo_tween and _slowmo_tween.is_valid():
		_slowmo_tween.kill()
	_slowmo_tween = create_tween()
	_slowmo_tween.set_ignore_time_scale(true)
	_slowmo_tween.tween_interval(slowmo_duration * 0.45)
	_slowmo_tween.tween_property(Engine, ^"time_scale", 1.0, slowmo_duration * 0.55).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	Events.camera_shake_requested.emit(0.3, 0.5)


func _finale_change(token: int) -> void:
	if token != _token or step == Step.DEAD:
		return
	Engine.time_scale = 1.0
	GameState.set_phase(GameState.Phase.CUTSCENE_FINALE)
	_stop_all_loops(0.5)
	_capture_mouse(false)
	var path := SceneLoader.CUTSCENE_FINALE
	finale_requested.emit(path)
	if not scene_change_enabled:
		return
	if ResourceLoader.exists(path):
		SceneLoader.change_scene(path)
	else:
		# Fallback when the finale cutscene is missing: victory in place.
		GameState.set_phase(GameState.Phase.VICTORY)
		Events.game_won.emit()
		Events.notify.emit("ИГРА ПРОЙДЕНА", &"success")
		if ResourceLoader.exists(SceneLoader.MAIN_MENU):
			get_tree().create_timer(5.0).timeout.connect(SceneLoader.change_scene.bind(SceneLoader.MAIN_MENU))


# --- death ------------------------------------------------------------------------------

func _on_player_died(reason: StringName) -> void:
	if step == Step.DEAD:
		return
	_token += 1 # cancels every pending flow timer
	_cancel_pending_mission()
	_set_step(Step.DEAD)
	Engine.time_scale = 1.0
	var mg := get_minigame()
	if mg:
		mg.cancel()
	_clear_nav()
	AudioManager.stop_music(2.0)
	_after(death_screen_delay, _show_game_over.bind(reason))


func _show_game_over(reason: StringName) -> void:
	_stop_all_loops(1.0)
	GameState.set_phase(GameState.Phase.GAME_OVER)
	Events.game_over.emit(reason)
	_capture_mouse(false)


# --- debug skip (F8) ----------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"debug_skip") and OS.is_debug_build():
		debug_skip()
		get_viewport().set_input_as_handled()


## Completes the current step through the same code paths as the player.
func debug_skip() -> void:
	var p := game.player
	if _pending_mission != &"":
		# Between two missions: skip the pause.
		_activate_pending(_pending_serial)
		return
	match step:
		Step.NAV:
			_complete_device(&"nav")
		Step.EAT:
			var item := game.food.get_nearest_food(p.global_position if p else Vector3.ZERO) if game.food else null
			if item and p and p.can_eat():
				item.complete(p)
			else:
				Events.food_eaten.emit(&"food_bar", 0.0)
		Step.AIRLOCK:
			_complete_device(&"airlock")
		Step.SCANNERS:
			_complete_device(&"scanner")
		Step.ARRIVAL:
			if not _arrival_done:
				_end_arrival()
		Step.ORBIT:
			_token += 1
			_enter_blackout()
		Step.BLACKOUT:
			var mg := get_minigame()
			if mg:
				for i in GPBreakerMinigame.BREAKERS:
					mg.flip_breaker(mg.get_next_breaker())
				mg.set_lever(1.0)
			else:
				_power_restored()
		Step.RESTORED:
			_token += 1
			_start_invasion()
		Step.WEAPON:
			if game.weapon_pickup and p and game.weapon_pickup.can_interact(p):
				game.weapon_pickup.complete(p)
			elif p:
				p.equip_blaster(false)
		Step.COMBAT:
			Events.debug_kill_all_enemies.emit()
			if game.wave_spawner == null:
				_on_all_enemies_defeated()
		Step.FINALE:
			_finale_change(_token)


func _complete_device(id: StringName) -> void:
	var d := game.devices.get(id) as GPDeviceInteractable
	if d and game.player:
		d.complete(game.player)


# --- helpers -----------------------------------------------------------------------------

func _set_step(s: int) -> void:
	step = s
	step_changed.emit(s)


## The next mission `id` appears after `delay` s (paused with the tree,
## cancelled on death); meanwhile the flow waits in `wait_step` and the HUD
## counts down on the mission's locked row.
func _queue_mission(id: StringName, delay: float, activate: Callable, wait_step: int = Step.NONE) -> void:
	_set_step(wait_step)
	_pending_serial += 1
	_pending_mission = id
	_pending_activate = activate
	Events.mission_pending.emit(id, maxf(delay, 0.0))
	_after(maxf(delay, 0.0), _activate_pending.bind(_pending_serial))


func _activate_pending(serial: int) -> void:
	if serial != _pending_serial or _pending_mission == &"":
		return
	var fn := _pending_activate
	_pending_serial += 1
	_pending_mission = &""
	_pending_activate = Callable()
	if fn.is_valid():
		fn.call()


func _cancel_pending_mission() -> void:
	_pending_serial += 1
	var id := _pending_mission
	_pending_mission = &""
	_pending_activate = Callable()
	if id != &"" and not missions.is_active(id):
		Events.mission_pending.emit(id, 0.0) # hides the HUD countdown


## The mission waiting out its pause before it appears (&"" = none).
func get_pending_mission() -> StringName:
	return _pending_mission


## Runs `method` after `sec` (paused with the tree; cancelled on death).
func _after(sec: float, method: Callable) -> void:
	get_tree().create_timer(sec, false).timeout.connect(_run_scheduled.bind(method, _token))


func _run_scheduled(method: Callable, token: int) -> void:
	if token != _token:
		return
	method.call()


func _announce(text: String, voice: StringName) -> void:
	Events.ship_announcement.emit(text, voice)


func _nav_to_anchor(anchor_id: StringName, label: String) -> void:
	var a := GPShipQuery.get_anchor(game.ship, anchor_id)
	Events.nav_target_changed.emit(a, label if a else "")


func _clear_nav() -> void:
	Events.nav_target_changed.emit(null, "")


func _enable_device(id: StringName, on: bool) -> void:
	var d := game.devices.get(id) as GPDeviceInteractable
	if d:
		d.enabled = on


func _device_screen(id: StringName, state: StringName) -> void:
	var d := game.devices.get(id) as GPDeviceInteractable
	if d:
		d.set_screen_state(state)


func _mark_devices_done() -> void:
	for id: StringName in [&"nav", &"airlock", &"scanner"]:
		_enable_device(id, false)
		_device_screen(id, &"success")


func _breaker_visual(fault: bool, lever_on: bool) -> void:
	var d := game.devices.get(&"breaker") as GPDeviceInteractable
	if d:
		d.call_device(&"set_fault", [fault])
		d.call_device(&"set_lever_on", [lever_on])


func _lock_player(reason: StringName, locked: bool) -> void:
	if game.player:
		game.player.set_input_locked(reason, locked)
		if locked:
			game.player.interactor.clear()


func _set_hud_visible(v: bool) -> void:
	Events.hud_visibility_requested.emit(v)
	Events.touch_controls_visibility_requested.emit(v)


func _capture_mouse(on: bool) -> void:
	if on and (step == Step.DEAD or step == Step.ARRIVAL or get_minigame() != null):
		return
	InputHub.set_mouse_captured(on)


func _on_game_paused(paused: bool) -> void:
	if not paused and GameState.is_gameplay_phase():
		_capture_mouse(true)


func _start_loop(key: StringName, id: StringName, volume_db: float) -> void:
	_stop_loop(key, 0.2)
	var h := AudioManager.start_loop(id, null, volume_db)
	if h >= 0:
		_loops[key] = h


func _stop_loop(key: StringName, fade: float) -> void:
	if _loops.has(key):
		AudioManager.stop_loop(int(_loops[key]), fade)
		_loops.erase(key)


func _set_loop_volume(key: StringName, volume_db: float) -> void:
	if _loops.has(key):
		AudioManager.set_loop_volume(int(_loops[key]), volume_db)


func _stop_all_loops(fade: float) -> void:
	for key: StringName in _loops.keys():
		AudioManager.stop_loop(int(_loops[key]), fade)
	_loops.clear()
