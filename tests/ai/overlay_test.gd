extends Node3D
## Mimics SceneLoader.play_overlay() for a cutscene: SubViewport with its own
## World3D inside a full-rect SubViewportContainer on CanvasLayer 90, the tree
## paused and the root viewport's 3D disabled. Checks the cutscene runs while
## paused, emits cutscene_started/finished + finished, and that a pausable game
## node stays frozen. Usage (headless):
##   godot --headless --path . --fixed-fps 30 res://tests/ai/overlay_test.tscn [-- --scene=<path>]
## Rendered: tests/ai/render_cutscene.sh tests/ai/overlay_test.tscn 12 <dir>

var scene_path := "res://scenes/cutscenes/cutscene_jupiter_arrival.tscn"
var _cs: Node
var _layer: CanvasLayer
var _probe_ticks: int = 0
var _started: Array = []
var _finished_ids: Array = []
var _finished_signal: int = 0
var _t: float = 0.0


class Probe extends Node:
	var ticks: int = 0
	func _process(_d: float) -> void:
		ticks += 1


var _probe: Probe


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--scene="):
			scene_path = a.substr(8)
	# "Game" behind the overlay (pausable).
	var cam := Camera3D.new()
	cam.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(cam)
	_probe = Probe.new()
	_probe.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(_probe)
	Events.cutscene_started.connect(func(id: StringName) -> void: _started.append(id))
	Events.cutscene_finished.connect(func(id: StringName) -> void: _finished_ids.append(id))
	_layer = CanvasLayer.new()
	_layer.layer = 90
	_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_layer)
	var cont := SubViewportContainer.new()
	cont.stretch = true
	cont.set_anchors_preset(Control.PRESET_FULL_RECT)
	_layer.add_child(cont)
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.handle_input_locally = true
	cont.add_child(vp)
	_cs = (load(scene_path) as PackedScene).instantiate()
	_cs.connect(&"finished", _on_finished)
	vp.add_child(_cs)
	get_tree().paused = true
	get_viewport().disable_3d = true


func _process(delta: float) -> void:
	_t += delta
	if _t > 40.0:
		print("FAIL overlay never finished")
		_done(false)


func _on_finished() -> void:
	_finished_signal += 1
	var t: float = _cs.get(&"time")
	var ok := true
	print("OVERLAY: finished at cutscene t=%.2f, wall %.2f s; started %s finished %s; pausable probe ticks %d" % [t, _t, str(_started), str(_finished_ids), _probe.ticks])
	if t < 5.0:
		print("FAIL cutscene clock did not advance while paused")
		ok = false
	if _started.size() != 1 or _finished_ids.size() != 1 or _started[0] != _finished_ids[0]:
		print("FAIL cutscene_started/finished events")
		ok = false
	if _probe.ticks > 1:
		print("FAIL pausable game node processed during the overlay")
		ok = false
	_done.call_deferred(ok)


func _done(ok: bool) -> void:
	_layer.queue_free()
	get_tree().paused = false
	get_viewport().disable_3d = false
	print("OVERLAY TEST: %s" % ("PASS" if ok else "FAIL"))
	AudioManager.stop_all()
	await get_tree().process_frame
	OS.delay_msec(300)
	await get_tree().process_frame
	get_tree().quit(0 if ok else 1)
