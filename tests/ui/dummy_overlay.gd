extends Node3D
## Stand-in cutscene for overlay tests: own camera + sky, emits `finished`
## after `duration` seconds (works while the main tree is paused).

signal finished

@export var duration: float = 2.0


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
	add_child(cam)
	cam.make_current()
	Events.cutscene_started.emit(&"test_overlay")
	await get_tree().create_timer(duration, true).timeout
	Events.cutscene_finished.emit(&"test_overlay")
	finished.emit()
