extends Node
## Countdown sync test helper: plays the launch cutscene with every bus except
## "Voice" muted so the movie-maker WAV contains only the user's countdown.
## Render: tests/ai/render_cutscene.sh tests/ai/countdown_sync_test.tscn 7 <dir> 24 320x180 1
## Check:  python3 tests/ai/countdown_sync.py <dir>

func _ready() -> void:
	for bus in [&"Music", &"SFX", &"UI", &"Ambience"]:
		var i := AudioServer.get_bus_index(bus)
		if i >= 0:
			AudioServer.set_bus_mute(i, true)
	var cs: Node = (load("res://scenes/cutscenes/cutscene_launch.tscn") as PackedScene).instantiate()
	cs.set(&"next_scene", "")
	add_child(cs)
