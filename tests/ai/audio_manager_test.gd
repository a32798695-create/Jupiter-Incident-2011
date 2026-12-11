extends Node
## Headless AudioManager self-test. Prints PASS/FAIL lines, exits with code 0/1.
## Run: godot --headless --path . res://tests/ai/audio_manager_test.tscn

var _fails: int = 0


func _ready() -> void:
	await get_tree().process_frame
	_test_bank()
	await _test_playback()
	await _test_key_voice_throttle()
	await _test_loops_and_pause()
	await _test_music_and_voice()
	print("AUDIO TEST DONE: %s (%d failures)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	AudioManager.stop_all()
	await get_tree().create_timer(0.25).timeout  # let the mixer thread release the playbacks
	get_tree().quit(1 if _fails > 0 else 0)


func _check(cond: bool, what: String) -> void:
	if cond:
		print("PASS ", what)
	else:
		_fails += 1
		print("FAIL ", what)


func _test_bank() -> void:
	var bank: Dictionary = AISoundBank.SOUNDS
	var required := [&"ui_click", &"ui_hover", &"ui_back", &"ui_toggle", &"ui_open", &"mission_new", &"mission_complete",
		&"notify_info", &"notify_warning", &"footstep_metal", &"jump", &"land", &"hurt", &"death", &"heartbeat",
		&"breath_low_oxygen", &"gasp", &"food_pickup", &"eat_bite", &"eat_swallow", &"drink_sip", &"console_beep",
		&"console_confirm", &"console_progress", &"scanner_calibrate", &"airlock_hiss", &"pickup_item", &"door_open",
		&"door_close", &"power_down", &"power_up", &"lever_pull", &"breaker_click", &"electric_buzz", &"sparks", &"siren",
		&"blaster_equip", &"blaster_fire", &"blaster_reload", &"blaster_empty", &"laser_impact", &"key_voice",
		&"key_fly_loop", &"key_attack", &"key_hit", &"key_death", &"hull_breach", &"amb_ship_hum", &"amb_engine",
		&"amb_orbit", &"countdown", &"rocket_ignition", &"rocket_engine_loop", &"liftoff_roar", &"rocket_rumble",
		&"sonic_whoosh", &"ship_engine_burn", &"ship_thrusters", &"cinematic_hit", &"music_menu", &"music_launch",
		&"music_cruise", &"music_tension", &"music_combat", &"music_victory", &"vo_autopilot", &"vo_orbit",
		&"vo_power_failure", &"vo_oxygen_low", &"vo_power_restored", &"vo_intruders", &"vo_weapon", &"vo_all_clear"]
	var missing: Array = []
	var bad_files: Array = []
	var bad_loop: Array = []
	for id: StringName in required:
		if not AudioManager.has_sound(id):
			missing.append(id)
			continue
		var e: Dictionary = bank[id]
		for path: String in e["files"]:
			var s := load(path) as AudioStream
			if s == null or s.get_length() <= 0.0:
				bad_files.append(path)
				continue
			if e["loop"] and s is AudioStreamOggVorbis and not (s as AudioStreamOggVorbis).loop:
				bad_loop.append(path)
	_check(missing.is_empty(), "all %d sound ids registered %s" % [required.size(), missing])
	_check(bad_files.is_empty(), "all files load with length > 0 %s" % [bad_files])
	_check(bad_loop.is_empty(), "loop files import with loop=true %s" % [bad_loop])
	_check(AudioManager.play_sfx(&"no_such_sound") == null, "unknown id play_sfx -> null")
	_check(AudioManager.start_loop(&"no_such_sound") == -1, "unknown id start_loop -> -1")
	AudioManager.play_sfx(&"no_such_sound")  # second call: must only warn once (visual check)
	var countdown := load("res://assets/audio/voice/countdown_3_2_1_go.mp3") as AudioStream
	_check(countdown != null and absf(countdown.get_length() - 3.4) < 0.2, "countdown mp3 length ~3.4 s (%.2f)" % countdown.get_length())


func _test_playback() -> void:
	var n3 := 0
	for i in 40:
		if AudioManager.play_sfx(&"footstep_metal", Vector3(i, 0, 0)) != null:
			n3 += 1
	await get_tree().process_frame
	var playing := 0
	for c in AudioManager.get_node("Positional").get_children():
		if c is AudioStreamPlayer3D and (c as AudioStreamPlayer3D).playing:
			playing += 1
	_check(playing <= 24 + 3, "3D pool capped (%d playing)" % playing)
	var p := AudioManager.play_sfx(&"blaster_fire")
	_check(p is AudioStreamPlayer and p.process_mode == Node.PROCESS_MODE_ALWAYS, "2D one-shot ALWAYS")
	var p3 := AudioManager.play_sfx(&"key_hit", Vector3.ZERO)
	_check(p3 is AudioStreamPlayer3D and p3.process_mode == Node.PROCESS_MODE_PAUSABLE, "3D one-shot pausable")
	AudioManager.play_ui(&"ui_click")
	await get_tree().create_timer(0.2).timeout


func _test_key_voice_throttle() -> void:
	var cam := Camera3D.new()
	add_child(cam)
	cam.make_current()
	await get_tree().process_frame
	var max_playing := 0
	for frame in 90:
		for k in 20:
			AudioManager.play_key_voice(Vector3(randf_range(-10, 10), 1.5, randf_range(-10, 10)))
		await get_tree().process_frame
		var playing := 0
		for i in 3:
			var kp := AudioManager.get_node("Positional/KeyVoice_%d" % i) as AudioStreamPlayer3D
			if kp.playing:
				playing += 1
		max_playing = maxi(max_playing, playing)
	_check(max_playing <= 3 and max_playing >= 1, "key voices throttled (max %d simultaneous)" % max_playing)
	cam.queue_free()


func _test_loops_and_pause() -> void:
	var h := AudioManager.start_loop(&"siren")
	_check(h >= 0 and AudioManager.is_loop_active(h), "start_loop returns a handle")
	AudioManager.set_loop_volume(h, -6.0)
	get_tree().paused = true
	var h2 := AudioManager.start_loop(&"ship_engine_burn")
	var lp: Node = AudioManager.get_node("Loops").get_child(-1)
	_check(lp.process_mode == Node.PROCESS_MODE_ALWAYS, "loop started while paused runs ALWAYS")
	get_tree().paused = false
	AudioManager.stop_loop(h2, 0.1)
	await get_tree().create_timer(0.3).timeout
	_check(not AudioManager.is_loop_active(h2), "stop_loop fades out and frees")
	SceneLoader.scene_changed.emit("res://dummy.tscn")
	await get_tree().create_timer(0.4).timeout
	_check(not AudioManager.is_loop_active(h), "scene_changed stops loops")


func _test_music_and_voice() -> void:
	AudioManager.play_music(&"music_menu", 0.3)
	await get_tree().create_timer(0.1).timeout
	_check(AudioManager.get_music_id() == &"music_menu", "music plays")
	AudioManager.play_music(&"music_combat", 0.3)
	await get_tree().create_timer(0.6).timeout
	var m0 := AudioManager.get_node("Music_0") as AudioStreamPlayer
	var m1 := AudioManager.get_node("Music_1") as AudioStreamPlayer
	_check(AudioManager.get_music_id() == &"music_combat" and (int(m0.playing) + int(m1.playing)) == 1, "music cross-fade leaves one track")
	Events.ship_announcement.emit("Тест", &"vo_intruders")
	await get_tree().process_frame
	_check(AudioManager.is_voice_playing(), "ship_announcement plays the voice")
	var q := AudioManager.play_voice(&"vo_weapon")
	_check(q == null, "second line is queued while one plays")
	await get_tree().create_timer(0.3).timeout
	var ducked := m0.volume_db if m0.playing else m1.volume_db
	_check(ducked < -5.0, "music ducked under voice (%.1f dB)" % ducked)
	AudioManager.stop_music(0.2)
