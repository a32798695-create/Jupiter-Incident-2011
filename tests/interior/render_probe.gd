extends Node3D
## Renders the ship from a few viewpoints and saves PNGs (needs a display, e.g. xvfb-run).
##   godot --path . --rendering-method mobile --resolution 640x360 res://tests/interior/render_probe.tscn -- \
##       --out=/tmp/shots --mode=normal --views=spawn,quarters [--space=orbit] [--strip=Probes,SpaceView]
##       [--fx=spark_shower,smoke_vent --fx-at=Anchors/SparkPoint_01 --fx-frames=18]  (VFX in context)
## Prints per-frame CPU timings so slow parts can be found by stripping nodes.

const SHIP := "res://scenes/ship/ship_interior.tscn"
const VIEWS := {
	"spawn": [Vector3(0.0, 1.65, -11.6), Vector3(0.0, 1.5, -17.0)],
	"bridge_back": [Vector3(3.6, 1.7, -17.2), Vector3(-2.0, 1.2, -9.0)],
	"neck": [Vector3(0.0, 1.65, -7.4), Vector3(0.0, 1.4, 4.0)],
	"spine": [Vector3(0.6, 1.65, 13.0), Vector3(-0.3, 1.3, -1.0)],
	"quarters": [Vector3(-2.2, 1.65, -1.2), Vector3(-5.6, 0.9, 3.5)],
	"food": [Vector3(2.2, 1.65, 3.7), Vector3(6.4, 1.0, -1.0)],
	"electrical": [Vector3(-2.2, 1.65, 13.2), Vector3(-4.4, 1.1, 6.0)],
	"armory": [Vector3(2.2, 1.65, 9.0), Vector3(6.5, 1.0, 9.0)],
	"airlock": [Vector3(-1.8, 1.65, 14.6), Vector3(1.6, 1.0, 19.4)],
}

var _out := "/tmp"
var _mode := &"normal"
var _views: Array = ["spawn"]
var _strip: Array = []
var _space := &""
var _fx: Array = []
var _fx_at := "Anchors/SparkPoint_01"
var _fx_frames := 18
var _ship: Node3D
var _cam: Camera3D


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
		elif a.begins_with("--mode="):
			_mode = StringName(a.substr(7))
		elif a.begins_with("--views="):
			_views = a.substr(8).split(",")
		elif a.begins_with("--strip="):
			_strip = a.substr(8).split(",")
		elif a.begins_with("--space="):
			_space = StringName(a.substr(8))
		elif a.begins_with("--fx="):
			_fx = a.substr(5).split(",")
		elif a.begins_with("--fx-at="):
			_fx_at = a.substr(8)
		elif a.begins_with("--fx-frames="):
			_fx_frames = maxi(1, int(a.substr(12)))
	DirAccess.make_dir_recursive_absolute(_out)
	var t0 := Time.get_ticks_msec()
	var ship: Node3D = (load(SHIP) as PackedScene).instantiate()
	for s: String in _strip:
		var n := ship.get_node_or_null(NodePath(s))
		if n:
			ship.remove_child(n)
			n.free()
			print("[probe] stripped ", s)
	add_child(ship)
	_ship = ship
	print("[probe] ship ready in %d ms" % (Time.get_ticks_msec() - t0))
	_cam = Camera3D.new()
	_cam.fov = 75.0
	_cam.near = 0.05
	_cam.far = 4500.0
	_cam.cull_mask = 0xFFFFF
	add_child(_cam)
	_cam.make_current()
	if VIEWS.has(String(_views[0])):  # place the camera first: blackout sparks pick points near it
		_cam.look_at_from_position(VIEWS[_views[0]][0], VIEWS[_views[0]][1])
	if _mode != &"normal" and ship.has_method(&"set_lighting_mode"):
		ship.call(&"set_lighting_mode", _mode)
	var sv := ship.find_child("SpaceView", true, false)
	if _space != &"" and sv and sv.has_method(&"set_mode"):
		sv.call(&"set_mode", _space, true)
	_run.call_deferred()


func _run() -> void:
	var vfx := get_node_or_null(^"/root/VFX")
	if vfx and not _fx.is_empty():
		for id: String in _fx:  # warm-up: compile the effect pipelines off-screen
			vfx.call(&"spawn", StringName(id), Vector3(0, -60, 0), Vector3.UP)
	for v: String in _views:
		if not VIEWS.has(v):
			continue
		var p: Array = VIEWS[v]
		_cam.look_at_from_position(p[0], p[1])
		var t0 := Time.get_ticks_msec()
		for i in 12:
			await RenderingServer.frame_post_draw
		var dc := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
		var prims := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
		var objs := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME)
		print("[probe] %s: 12 frames in %d ms | draw calls %d, primitives %d, objects %d" % [v, Time.get_ticks_msec() - t0, dc, prims, objs])
		var img := get_viewport().get_texture().get_image()
		img.save_png("%s/%s%s_%s.png" % [_out, _mode, ("_" + String(_space)) if _space != &"" else "", v])
		if not _fx.is_empty():
			await _shoot_fx(v)
	get_tree().quit()


func _shoot_fx(view: String) -> void:
	var vfx := get_node_or_null(^"/root/VFX")
	var at := _ship.get_node_or_null(NodePath(_fx_at)) as Node3D
	if vfx == null or at == null:
		push_warning("[probe] no VFX autoload or fx anchor " + _fx_at)
		return
	for id: String in _fx:
		vfx.call(&"spawn", StringName(id), at.global_position, at.global_basis.y)
	for i in _fx_frames:
		await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png("%s/%s_fx_%s.png" % [_out, _mode, view])
	var fxs := vfx.get_node_or_null(^"Effects")
	for e: Node in (fxs.get_children() if fxs else []):
		if e is Node3D and (e as Node3D).visible:
			print("[probe] active effect %s at %s" % [e.name, (e as Node3D).global_position.snappedf(0.01)])
