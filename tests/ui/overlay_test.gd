extends Node
## SceneLoader.play_overlay() test: pauses the tree, disables the root's 3D,
## emits overlay_finished after the dummy cutscene's `finished`, restores all.
## Headless: godot --headless --path . res://tests/ui/overlay_test.tscn -- --no-save-settings


func _ready() -> void:
	await get_tree().create_timer(0.3).timeout
	var root := get_tree().root
	var was_3d_disabled := root.disable_3d
	var finished := [false]
	SceneLoader.overlay_finished.connect(func(_p: String) -> void: finished[0] = true)
	SceneLoader.play_overlay("res://tests/ui/dummy_overlay.tscn")
	await get_tree().create_timer(1.2, true).timeout
	var during_ok := SceneLoader.is_overlay_active and get_tree().paused and root.disable_3d
	print("overlay_test: during overlay active=%s paused=%s disable_3d=%s" % [SceneLoader.is_overlay_active, get_tree().paused, root.disable_3d])
	while not finished[0]:
		await get_tree().create_timer(0.1, true).timeout
	await get_tree().create_timer(0.3, true).timeout
	var after_ok := not SceneLoader.is_overlay_active and not get_tree().paused and root.disable_3d == was_3d_disabled
	print("overlay_test: after overlay active=%s paused=%s disable_3d=%s" % [SceneLoader.is_overlay_active, get_tree().paused, root.disable_3d])
	print("overlay_test: ", "OK" if during_ok and after_ok else "FAILED")
	get_tree().quit(0 if during_ok and after_ok else 1)
