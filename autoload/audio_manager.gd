extends Node
## ============================================================================
##  AudioManager — all sound playback (autoload "AudioManager").
##  OWNER: Subagent_AI_Cutscenes_Audio (implements + generates all sounds).
##  API below is a CONTRACT: keep names & signatures; you may add more.
##  Sound ids are listed in docs/ARCHITECTURE.md ("Sound ids"). Unknown ids must
##  never crash: warn once and return null / -1.
##  Buses: "Master", "Music", "SFX", "Voice", "UI", "Ambience".
## ============================================================================

## One-shot sound effect. position == null -> non-positional (2D);
## Vector3 -> positional AudioStreamPlayer3D at that world position.
func play_sfx(_id: StringName, _position: Variant = null, _volume_db: float = 0.0, _pitch: float = 1.0) -> Node:
	return null


## UI click/hover/confirm sounds on the "UI" bus.
func play_ui(_id: StringName) -> void:
	pass


## Voice lines (countdown, ship computer announcements) on the "Voice" bus.
func play_voice(_id: StringName) -> Node:
	return null


## Cross-fades music tracks on the "Music" bus.
func play_music(_id: StringName, _fade_time: float = 1.5) -> void:
	pass


func stop_music(_fade_time: float = 1.5) -> void:
	pass


## Starts a looping sound (siren, engine hum, ambience). Returns a handle (>= 0)
## or -1 when the id is unknown. position == null -> non-positional.
func start_loop(_id: StringName, _position: Variant = null, _volume_db: float = 0.0) -> int:
	return -1


func stop_loop(_handle: int, _fade_time: float = 0.3) -> void:
	pass


func set_loop_volume(_handle: int, _volume_db: float) -> void:
	pass


## Creepy "Keys, keys, keys... o algo, o algo" chatter at a world position.
## Internally throttled (max simultaneous voices) so 70 keys never spam.
func play_key_voice(_position: Vector3) -> void:
	pass


func has_sound(_id: StringName) -> bool:
	return false
