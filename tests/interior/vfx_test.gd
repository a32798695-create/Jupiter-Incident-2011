extends Node3D
## VFX autoload check: every contract id spawns, unknown ids return null, pools recycle,
## tracers/decals run and everything is released afterwards.
##   godot --headless --path . res://tests/interior/vfx_test.tscn
## With a display, `-- --shot=/tmp/vfx.png [--shot-frames=4]` also saves a contact sheet of all
## effects, captured that many frames after spawning (use --fixed-fps 30 for repeatable timing).

const IDS := [&"sparks", &"spark_shower", &"electric_arc", &"smoke_puff", &"smoke_vent", &"steam_burst",
	&"muzzle_flash", &"laser_impact", &"key_hit", &"key_explosion", &"breach_burst", &"food_crumbs"]

var _fails := 0
var _shot := ""
var _shot_frames := 4


func _check(ok: bool, msg: String) -> void:
	print("  %s %s" % ["PASS" if ok else "FAIL", msg])
	if not ok:
		_fails += 1


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			_shot = a.substr(7)
		elif a.begins_with("--shot-frames="):
			_shot_frames = maxi(1, int(a.substr(14)))
	_run.call_deferred()


func _run() -> void:
	var vfx := get_node_or_null(^"/root/VFX")
	_check(vfx != null, "VFX autoload present")
	if vfx == null:
		get_tree().quit(1)
		return
	var cam := Camera3D.new()
	add_child(cam)
	cam.look_at_from_position(Vector3(0, 1.2, 6.2), Vector3(0, 0.9, 0))
	cam.make_current()
	var wall := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(14, 6)
	pm.orientation = PlaneMesh.FACE_Z
	wall.mesh = pm
	wall.position = Vector3(0, 1.5, -0.6)
	add_child(wall)
	var floor_mi := MeshInstance3D.new()
	var fm := PlaneMesh.new()
	fm.size = Vector2(14, 6)
	floor_mi.mesh = fm
	add_child(floor_mi)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.05, 0.055, 0.07)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.5, 0.52, 0.56)
	var key := OmniLight3D.new()
	key.position = Vector3(0, 2.5, 3.0)
	key.omni_range = 12.0
	key.light_energy = 1.2
	add_child(key)
	env.glow_enabled = true
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	await get_tree().process_frame
	if _shot != "":
		# warm-up: let the renderer compile pipelines (spawn each effect once off-screen first)
		for id: StringName in IDS:
			vfx.call(&"spawn", id, Vector3(0, -50, 0), Vector3.UP)
		for k in 45:
			await get_tree().process_frame
	_check(vfx.call(&"spawn", &"no_such_effect", Vector3.ZERO) == null, "unknown id returns null")
	_check(not bool(vfx.call(&"has_effect", &"no_such_effect")), "has_effect(unknown) is false")
	_check(bool(vfx.call(&"has_effect", &"scorch")), "has_effect(scorch)")
	var i := 0
	for id: StringName in IDS:
		var col := i % 6
		var row := i / 6
		var pos := Vector3(-3.75 + col * 1.5, 0.35 + (1 - row) * 1.45, 0.0)
		var n: Node3D = vfx.call(&"spawn", id, pos, Vector3(0, 1, 0.35))
		_check(n != null and n.is_inside_tree() and n.visible, "spawn %s" % id)
		_check(bool(vfx.call(&"has_effect", id)), "has_effect %s" % id)
		i += 1
	vfx.call(&"spawn_tracer", Vector3(-1.2, 2.6, 0.2), Vector3(60, 2.4, 0.2), Color(0.35, 0.9, 1.0))
	vfx.call(&"spawn_decal", &"scorch", Vector3(0.0, 1.5, -0.6), Vector3(0, 0, 1))
	vfx.call(&"spawn_decal", &"scorch", Vector3(1.2, 2.2, -0.6), Vector3(0, 0, 1))
	if _shot != "":
		for k in _shot_frames:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(_shot)
		print("  saved ", _shot)
	# pool recycling: spawn far more sparks than the pool holds
	for k in 20:
		vfx.call(&"spawn", &"sparks", Vector3(0, 0.2, 0), Vector3.UP)
	_check(vfx.get_node(^"Effects").get_child_count() < 80, "pools capped (%d nodes)" % vfx.get_node(^"Effects").get_child_count())
	# effect following a parent
	var mover := Node3D.new()
	add_child(mover)
	var f: Node3D = vfx.call(&"spawn", &"smoke_puff", Vector3(0, 1, 0), Vector3.UP, mover)
	mover.position = Vector3(0.5, 0, 0)
	for k in 4:
		await get_tree().process_frame
	_check(f != null and absf(f.global_position.x - 0.5) < 0.01, "effect follows its parent (x=%.2f)" % (f.global_position.x if f else -99.0))
	await get_tree().create_timer(6.0).timeout
	var active: Array = vfx.get("_active")
	_check(active.is_empty(), "all effects released after 6 s (%d active)" % active.size())
	print("[vfx_test] %s (%d failures)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	get_tree().quit(0 if _fails == 0 else 1)
