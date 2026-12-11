extends Node
## Generic screenshot runner for UI tests: instances a scene as the current
## scene and saves PNGs of the root viewport at given (game-time) seconds, then
## quits. Use --fixed-fps for deterministic timing. Example:
##   xvfb-run -a -s "-screen 0 2400x1080x24" godot --path . --rendering-method mobile \
##     --resolution 2400x1080 --fixed-fps 30 res://tests/ui/capture_runner.tscn -- \
##     --scene=res://scenes/main/main_menu.tscn --shots=1,3.5 --out=/tmp/shots \
##     --prefix=menu --no-save-settings [--touch]
## Optional: --call=<method>@<seconds>[,...] calls a method on the instanced
## scene at that time (e.g. --call=_on_settings@4).

var _shots: Array[float] = []
var _calls: Array = [] # [time, method]
var _out := "."
var _prefix := "shot"
var _t := 0.0
var _scene: Node
var _capturing := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var scene_path := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--scene="):
			scene_path = a.substr(8)
		elif a.begins_with("--shots="):
			for p in a.substr(8).split(",", false):
				_shots.append(float(p))
		elif a.begins_with("--out="):
			_out = a.substr(6)
		elif a.begins_with("--prefix="):
			_prefix = a.substr(9)
		elif a.begins_with("--call="):
			for c in a.substr(7).split(",", false):
				var parts := c.split("@")
				if parts.size() == 2:
					_calls.append([float(parts[1]), parts[0]])
	_shots.sort()
	DirAccess.make_dir_recursive_absolute(_out)
	if scene_path != "":
		var ps := load(scene_path) as PackedScene
		if ps == null:
			push_error("capture_runner: cannot load " + scene_path)
			get_tree().quit(1)
			return
		_scene = ps.instantiate()
		_attach.call_deferred()


func _attach() -> void:
	get_tree().root.add_child(_scene)
	get_tree().current_scene = _scene


func _process(delta: float) -> void:
	_t += delta
	for c: Array in _calls.duplicate():
		if _t >= c[0]:
			_calls.erase(c)
			if is_instance_valid(_scene) and _scene.has_method(c[1]):
				_scene.call(c[1])
	if _capturing:
		return
	if _shots.is_empty():
		get_tree().quit()
		return
	if _t >= _shots[0]:
		_capture(_shots.pop_front())


func _capture(at: float) -> void:
	_capturing = true
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var path := "%s/%s_%05.1fs.png" % [_out, _prefix, at]
	img.save_png(path)
	print("capture_runner: saved ", path, " ", img.get_size())
	_capturing = false
