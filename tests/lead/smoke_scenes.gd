extends SceneTree
## Lead integration smoke test: instantiates every scene under res://scenes
## (or the paths given after `--`), runs it for a number of frames, frees it.
## Usage:
##   godot --headless --path . --script res://tests/lead/smoke_scenes.gd [-- --frames=90 res://a.tscn ...]
## Errors are printed by Godot itself; grep the output for "SCRIPT ERROR"/"ERROR".

var frames_per_scene := 90


func _initialize() -> void:
	var paths: Array[String] = []
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--frames="):
			frames_per_scene = int(a.get_slice("=", 1))
		elif a.ends_with(".tscn"):
			paths.append(a)
	if paths.is_empty():
		_collect("res://scenes", paths)
	paths.sort()
	_run(paths)


func _collect(dir_path: String, out: Array[String]) -> void:
	var d := DirAccess.open(dir_path)
	if d == null:
		return
	for f in d.get_files():
		if f.ends_with(".tscn"):
			out.append(dir_path.path_join(f))
	for sub in d.get_directories():
		_collect(dir_path.path_join(sub), out)


func _run(paths: Array[String]) -> void:
	await process_frame
	var ok := 0
	for p in paths:
		print("[smoke] >>> ", p)
		var packed := load(p) as PackedScene
		if packed == null:
			print("[smoke] FAIL load ", p)
			continue
		var inst := packed.instantiate()
		if inst == null:
			print("[smoke] FAIL instantiate ", p)
			continue
		root.add_child(inst)
		for i in frames_per_scene:
			await process_frame
		if is_instance_valid(inst):
			inst.queue_free()
		paused = false
		await process_frame
		await process_frame
		ok += 1
		print("[smoke] <<< ok ", p)
	print("[smoke] DONE %d/%d scenes ran" % [ok, paths.size()])
	quit()
