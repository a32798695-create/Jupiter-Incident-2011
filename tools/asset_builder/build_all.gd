extends SceneTree
## ============================================================================
##  Procedural asset pipeline entry point (Interior domain).
##    python3 tools/asset_builder/textures/build_textures.py    (textures, once)
##    godot --headless --path . --import
##    godot --headless --path . --script res://tools/asset_builder/build_all.gd -- [--no-ao] [--only=devices,props,ship]
##  Exit code 0 = everything built and the navmesh path tests passed.
## ============================================================================

const SHIP_PATH := "res://tools/asset_builder/ship/build_ship.gd"
const WATCHDOG_SEC := 1800.0
const DEVICES_PATH := "res://tools/asset_builder/props/build_devices.gd"
const PROPS_PATH := "res://tools/asset_builder/props/build_props.gd"


func _initialize() -> void:
	# scripts are loaded lazily so a compile error can't leave the process hanging
	create_timer(WATCHDOG_SEC).timeout.connect(func() -> void:
		push_error("[build_all] watchdog timeout")
		quit(2))
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var opts := {"ao": not args.has("--no-ao")}
	var only := ""
	for a in args:
		if a.begins_with("--only="):
			only = a.substr(7)
	seed(20111)   # deterministic builds (randf() in the kit)
	var ok := true
	for step in [["devices", DEVICES_PATH], ["props", PROPS_PATH], ["ship", SHIP_PATH]]:
		if only == "" or only.contains(step[0]):
			if ResourceLoader.exists(step[1]):
				var s: GDScript = load(step[1])
				var r: Variant = await s.call(&"build", self, opts)
				ok = ok and r is bool and bool(r)
	print("[build_all] %s" % ("OK" if ok else "FAILED"))
	quit(0 if ok else 1)
