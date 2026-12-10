extends Node
## ============================================================================
##  SceneLoader — scene transitions, loading screen, overlay cutscenes
##  (autoload "SceneLoader").  OWNER: Subagent_Architect_UI (implements).
##  API below is a CONTRACT: keep names & signatures; you may add more.
## ============================================================================

## Emitted after a new main scene became current.
signal scene_changed(path: String)
## Emitted when an overlay started with play_overlay() is finished & freed.
signal overlay_finished(scene_path: String)

## Well-known scene paths (use these constants, never hard-code elsewhere).
const MAIN_MENU := "res://scenes/main/main_menu.tscn"
const CUTSCENE_LAUNCH := "res://scenes/cutscenes/cutscene_launch.tscn"
const GAME := "res://scenes/game/game.tscn"
const CUTSCENE_JUPITER_ARRIVAL := "res://scenes/cutscenes/cutscene_jupiter_arrival.tscn"
const CUTSCENE_FINALE := "res://scenes/cutscenes/cutscene_finale.tscn"

var is_loading: bool = false


## Fade to black, (threaded) load, swap the current scene, fade in.
func change_scene(path: String, _show_loading_screen: bool = true) -> void:
	get_tree().paused = false
	get_tree().change_scene_to_file(path)
	scene_changed.emit(path)


func reload_current_scene() -> void:
	get_tree().paused = false
	get_tree().reload_current_scene()


## Fades the whole screen to black. Await it: `await SceneLoader.fade_out(0.4)`.
func fade_out(duration: float = 0.4) -> void:
	await get_tree().create_timer(duration, true, false, true).timeout


func fade_in(duration: float = 0.4) -> void:
	await get_tree().create_timer(duration, true, false, true).timeout


## Plays a scene (e.g. a cutscene) full-screen on top of the running game:
##  - instantiates `path` inside a SubViewport with own_world_3d = true,
##    shown by a full-rect SubViewportContainer on a CanvasLayer (layer 90);
##  - pauses the SceneTree (overlay runs with PROCESS_MODE_ALWAYS) and sets
##    the root viewport disable_3d = true while it plays;
##  - when the overlay root emits its `finished` signal, frees everything,
##    restores pause/3D state and emits overlay_finished(path).
## Returns the instantiated overlay root (or null if the scene is missing).
func play_overlay(path: String) -> Node:
	if not ResourceLoader.exists(path):
		push_warning("SceneLoader.play_overlay: missing scene " + path)
		overlay_finished.emit.call_deferred(path)
		return null
	return null
