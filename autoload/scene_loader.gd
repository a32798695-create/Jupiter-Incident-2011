extends Node
## ============================================================================
##  SceneLoader — scene transitions, loading screen, overlay cutscenes
##  (autoload "SceneLoader").  OWNER: Subagent_Architect_UI (implements).
##  API below is a CONTRACT: keep names & signatures; you may add more.
##
##  * change_scene(): fade to black -> threaded load (loading screen with
##    progress + tips) -> swap -> a few warm-up frames under black (hides
##    shader-compilation hitches) -> loading screen hidden -> fade in.
##    The tree stays paused until the loading screen is gone, and
##    transition_finished is emitted then: scenes that run while paused
##    (cutscenes) and the game flow wait for it, so nothing starts, plays or
##    counts down under the loading screen.
##  * Fallbacks: missing CUTSCENE_LAUNCH -> GAME; any other missing target ->
##    stay on the current scene and push_warning().
##  * play_overlay(): see its doc comment. `is_overlay_active` is true while an
##    overlay plays (the pause menu refuses to open then).
##  * The arrival cutscene is pre-loaded in the background when mission
##    &"scanners" becomes active (or call preload_scene() yourself).
## ============================================================================

## Emitted after a new main scene became current.
signal scene_changed(path: String)
## Emitted when an overlay started with play_overlay() is finished & freed.
signal overlay_finished(scene_path: String)
## Emitted when change_scene() starts (after validation).
signal loading_started(path: String)
## Emitted when change_scene() has hidden its loading screen and unpaused the
## tree: the new scene starts now (it fades in from black right after).
## Cutscene timelines and the game flow begin on this signal (see is_loading).
signal transition_finished(path: String)

## Well-known scene paths (use these constants, never hard-code elsewhere).
const MAIN_MENU := "res://scenes/main/main_menu.tscn"
const CUTSCENE_LAUNCH := "res://scenes/cutscenes/cutscene_launch.tscn"
const GAME := "res://scenes/game/game.tscn"
const CUTSCENE_JUPITER_ARRIVAL := "res://scenes/cutscenes/cutscene_jupiter_arrival.tscn"
const CUTSCENE_FINALE := "res://scenes/cutscenes/cutscene_finale.tscn"

const LOADING_SCREEN_SCENE := "res://scenes/ui/loading_screen.tscn"
const FADE_LAYER := 128
const OVERLAY_LAYER := 90
## Minimum time the loading screen stays up (avoids a one-frame flash).
const MIN_LOADING_TIME := 0.9
## Safety net if an overlay root never emits `finished`.
const OVERLAY_TIMEOUT := 180.0

var is_loading: bool = false
## True while an overlay started with play_overlay() is playing.
var is_overlay_active: bool = false

var _fade_layer: CanvasLayer
var _fade_rect: ColorRect
var _loading_screen: Control
var _fade_serial: int = 0
var _boot_fade_pending: bool = true

var _overlay_layer: CanvasLayer
var _overlay_container: SubViewportContainer
var _overlay_viewport: SubViewport
var _overlay_root: Node
var _overlay_path: String = ""
var _overlay_prev_paused: bool = false
var _overlay_prev_disable_3d: bool = false
var _overlay_finishing: bool = false
var _overlay_serial: int = 0
var _preloading: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_fade_layer = CanvasLayer.new()
	_fade_layer.name = "FadeLayer"
	_fade_layer.layer = FADE_LAYER
	add_child(_fade_layer)
	_fade_rect = ColorRect.new()
	_fade_rect.name = "Fade"
	_fade_rect.color = Color.BLACK
	_fade_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_STOP
	_fade_layer.add_child(_fade_rect)
	get_tree().root.size_changed.connect(_layout_overlay)
	Events.mission_activated.connect(_on_mission_activated)
	_boot_fade_in.call_deferred()


## Fade to black, (threaded) load, swap the current scene, fade in.
func change_scene(path: String, show_loading_screen: bool = true) -> void:
	if is_loading:
		push_warning("SceneLoader.change_scene: already loading, ignored " + path)
		return
	var target := _resolve_target(path)
	if target.is_empty():
		return
	is_loading = true
	_boot_fade_pending = false
	loading_started.emit(target)
	await fade_out(0.35)
	if is_overlay_active:
		_teardown_overlay()
	var tree := get_tree()
	tree.paused = true
	tree.root.disable_3d = true
	if show_loading_screen:
		_get_loading_screen().call(&"show_screen", target)
	var packed := await _load_threaded(target, show_loading_screen)
	if packed == null:
		push_warning("SceneLoader: failed to load " + target)
		await _finish_loading_ui(show_loading_screen)
		tree.root.disable_3d = false
		tree.paused = false
		is_loading = false
		await fade_in(0.35)
		return
	tree.change_scene_to_packed(packed)
	# The swap happens at the end of this frame; wait until the new scene is current.
	await tree.process_frame
	await tree.process_frame
	tree.root.disable_3d = false
	InputHub.reset_input()
	scene_changed.emit(target)
	# Warm-up frames under black (pipelines compile while hidden). The tree stays
	# paused meanwhile: the new scene must not run before the player sees it.
	for i in 3:
		await tree.process_frame
	await _finish_loading_ui(show_loading_screen)
	tree.paused = false
	InputHub.reset_input()
	is_loading = false
	transition_finished.emit(target)
	await fade_in(0.5)


func reload_current_scene() -> void:
	var cur := get_tree().current_scene
	if cur == null or cur.scene_file_path.is_empty():
		get_tree().paused = false
		get_tree().reload_current_scene()
		return
	change_scene(cur.scene_file_path)


## Fades the whole screen to black. Await it: `await SceneLoader.fade_out(0.4)`.
func fade_out(duration: float = 0.4) -> void:
	await _fade_to(1.0, duration)


func fade_in(duration: float = 0.4) -> void:
	await _fade_to(0.0, duration)


## Plays a scene (e.g. a cutscene) full-screen on top of the running game:
##  - instantiates `path` inside a SubViewport with own_world_3d = true,
##    shown by a full-rect SubViewportContainer on a CanvasLayer (layer 90);
##  - pauses the SceneTree (overlay runs with PROCESS_MODE_ALWAYS) and sets
##    the root viewport disable_3d = true while it plays;
##  - when the overlay root emits its `finished` signal, frees everything,
##    restores pause/3D state and emits overlay_finished(path).
## Returns the instantiated overlay root (or null if the scene is missing).
##
## Details: the SubViewport renders at the window's native pixel size (the
## container is inverse-scaled against the canvas_items stretch) with
## size_2d_override = the canvas size, so the overlay's 2D UI lays out exactly
## like the main UI. Quality comes from Settings.apply_viewport_quality().
## HUD and touch controls are hidden (Events.*_visibility_requested) and
## restored afterwards; the end transition goes through black so gameplay can
## switch state (overlay_finished is emitted while the screen is black).
func play_overlay(path: String) -> Node:
	if not ResourceLoader.exists(path):
		push_warning("SceneLoader.play_overlay: missing scene " + path)
		overlay_finished.emit.call_deferred(path)
		return null
	if is_overlay_active:
		push_warning("SceneLoader.play_overlay: an overlay is already playing, ignored " + path)
		return null
	var packed := _take_preloaded(path)
	if packed == null:
		packed = load(path) as PackedScene
	if packed == null:
		push_warning("SceneLoader.play_overlay: cannot load " + path)
		overlay_finished.emit.call_deferred(path)
		return null
	var root_node := packed.instantiate()
	var tree := get_tree()
	is_overlay_active = true
	_overlay_finishing = false
	_overlay_serial += 1
	_overlay_path = path
	_overlay_prev_paused = tree.paused
	_overlay_prev_disable_3d = tree.root.disable_3d
	tree.paused = true
	Events.hud_visibility_requested.emit(false)
	Events.touch_controls_visibility_requested.emit(false)
	_build_overlay_host()
	Settings.apply_viewport_quality(_overlay_viewport)
	_overlay_root = root_node
	if root_node.process_mode == Node.PROCESS_MODE_INHERIT:
		root_node.process_mode = Node.PROCESS_MODE_ALWAYS
	if root_node.has_signal(&"finished"):
		root_node.connect(&"finished", _on_overlay_root_finished, CONNECT_ONE_SHOT)
	else:
		push_warning("SceneLoader.play_overlay: %s has no `finished` signal; it ends when freed or after %d s" % [path, int(OVERLAY_TIMEOUT)])
	root_node.tree_exiting.connect(_on_overlay_root_exiting, CONNECT_ONE_SHOT)
	_overlay_viewport.add_child(root_node)
	_start_overlay_watchdog(_overlay_serial)
	# Cross-fade in over the frozen game, then stop rendering the game's 3D.
	_overlay_container.modulate.a = 0.0
	var tw := _overlay_container.create_tween()
	tw.tween_property(_overlay_container, "modulate:a", 1.0, 0.6).set_trans(Tween.TRANS_SINE)
	var serial := _overlay_serial
	tw.tween_callback(func() -> void:
		if is_overlay_active and serial == _overlay_serial:
			get_tree().root.disable_3d = true)
	return root_node


# ============================================================================ extra API

## Starts a background (threaded) load so a later change_scene()/play_overlay()
## of `path` is instant. Safe to call repeatedly.
func preload_scene(path: String) -> void:
	if _preloading.has(path) or not ResourceLoader.exists(path):
		return
	if ResourceLoader.load_threaded_request(path, "PackedScene", true) == OK:
		_preloading[path] = true


func is_busy() -> bool:
	return is_loading or is_overlay_active


## Calls `fn` once the scene transition in progress is over (transition_finished),
## or on the next idle frame when no change_scene() is running.
func when_transition_finished(fn: Callable) -> void:
	if is_loading:
		transition_finished.connect(func(_path: String) -> void:
			if fn.is_valid():
				fn.call(), CONNECT_ONE_SHOT)
	else:
		fn.call_deferred()


# ============================================================================ loading

func _resolve_target(path: String) -> String:
	if ResourceLoader.exists(path):
		return path
	if path == CUTSCENE_LAUNCH and ResourceLoader.exists(GAME):
		push_warning("SceneLoader: launch cutscene missing, starting the game directly")
		return GAME
	push_warning("SceneLoader.change_scene: missing scene %s, staying on the current scene" % path)
	return ""


func _take_preloaded(path: String) -> PackedScene:
	if not _preloading.has(path):
		return null
	_preloading.erase(path)
	return ResourceLoader.load_threaded_get(path) as PackedScene


func _load_threaded(path: String, with_ui: bool) -> PackedScene:
	var start := Time.get_ticks_msec()
	var requested := _preloading.has(path)
	_preloading.erase(path)
	if not requested and ResourceLoader.load_threaded_request(path, "PackedScene", true) != OK:
		return load(path) as PackedScene
	var progress: Array = [0.0]
	while true:
		var status := ResourceLoader.load_threaded_get_status(path, progress)
		if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			if with_ui:
				_get_loading_screen().call(&"set_progress", float(progress[0]) * 0.95)
			await get_tree().process_frame
		elif status == ResourceLoader.THREAD_LOAD_LOADED:
			break
		else:
			return null
	var packed := ResourceLoader.load_threaded_get(path) as PackedScene
	if with_ui:
		var ls := _get_loading_screen()
		ls.call(&"set_progress", 1.0)
		while (Time.get_ticks_msec() - start) < int(MIN_LOADING_TIME * 1000.0) or float(ls.call(&"get_displayed_progress")) < 0.985:
			await get_tree().process_frame
			if (Time.get_ticks_msec() - start) > 4000:
				break
	return packed


func _finish_loading_ui(with_ui: bool) -> void:
	if with_ui and _loading_screen != null:
		await _loading_screen.call(&"hide_screen")


func _get_loading_screen() -> Control:
	if _loading_screen == null:
		var packed := load(LOADING_SCREEN_SCENE) as PackedScene
		if packed != null:
			_loading_screen = packed.instantiate() as Control
		else:
			_loading_screen = Control.new()
			_loading_screen.set_script(null)
		_fade_layer.add_child(_loading_screen)
	return _loading_screen


func _on_mission_activated(mission_id: StringName, _title: String) -> void:
	if mission_id == &"scanners":
		preload_scene(CUTSCENE_JUPITER_ARRIVAL)


# ============================================================================ fades

func _boot_fade_in() -> void:
	_fade_rect.modulate.a = 1.0
	_fade_rect.visible = true
	for i in 4:
		await get_tree().process_frame
	if _boot_fade_pending and not is_loading:
		_boot_fade_pending = false
		await fade_in(0.8)


func _fade_to(target: float, duration: float) -> void:
	_fade_serial += 1
	var serial := _fade_serial
	if target <= 0.0:
		_boot_fade_pending = false
	_fade_rect.visible = true
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_STOP
	var start := _fade_rect.modulate.a
	var t := 0.0
	while t < duration:
		await get_tree().process_frame
		if serial != _fade_serial:
			return
		t += get_process_delta_time()
		var k := clampf(t / duration, 0.0, 1.0)
		_fade_rect.modulate.a = lerpf(start, target, k * k * (3.0 - 2.0 * k))
	_fade_rect.modulate.a = target
	if target <= 0.001:
		_fade_rect.visible = false
		_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE


# ============================================================================ overlay

func _build_overlay_host() -> void:
	_overlay_layer = CanvasLayer.new()
	_overlay_layer.name = "OverlayLayer"
	_overlay_layer.layer = OVERLAY_LAYER
	_overlay_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_overlay_layer)
	var backdrop := ColorRect.new()
	backdrop.color = Color.BLACK
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	backdrop.modulate.a = 0.0
	_overlay_layer.add_child(backdrop)
	_overlay_container = SubViewportContainer.new()
	_overlay_container.name = "OverlayContainer"
	_overlay_container.stretch = true
	_overlay_container.mouse_filter = Control.MOUSE_FILTER_STOP
	_overlay_layer.add_child(_overlay_container)
	_overlay_viewport = SubViewport.new()
	_overlay_viewport.name = "OverlayViewport"
	_overlay_viewport.own_world_3d = true
	_overlay_viewport.transparent_bg = false
	_overlay_viewport.handle_input_locally = true
	_overlay_viewport.audio_listener_enable_2d = true
	_overlay_viewport.audio_listener_enable_3d = true
	_overlay_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_overlay_viewport.size_2d_override_stretch = true
	_overlay_container.add_child(_overlay_viewport)
	_layout_overlay()
	# The opaque backdrop follows the container fade (covers the frozen game).
	var tw := backdrop.create_tween()
	tw.tween_interval(0.6)
	tw.tween_property(backdrop, "modulate:a", 1.0, 0.01)


## Sizes the SubViewport to the window's real pixels and inverse-scales the
## container against the canvas_items stretch (crisp native rendering).
func _layout_overlay() -> void:
	if _overlay_container == null or not is_instance_valid(_overlay_container):
		return
	var root := get_tree().root
	var win_size := Vector2(root.size)
	var canvas_size := root.get_visible_rect().size
	if win_size.x <= 0.0 or win_size.y <= 0.0:
		return
	var k := canvas_size / win_size
	_overlay_container.position = Vector2.ZERO
	_overlay_container.scale = k
	_overlay_container.size = win_size # stretch: the SubViewport follows (window pixels)
	_overlay_viewport.size_2d_override = Vector2i(canvas_size.round())


func _start_overlay_watchdog(serial: int) -> void:
	var timer := get_tree().create_timer(OVERLAY_TIMEOUT, true, false, true)
	await timer.timeout
	if is_overlay_active and serial == _overlay_serial:
		push_warning("SceneLoader: overlay %s timed out" % _overlay_path)
		_finish_overlay()


func _on_overlay_root_finished() -> void:
	_finish_overlay()


func _on_overlay_root_exiting() -> void:
	# The overlay freed itself (or the tree is being torn down).
	if is_overlay_active and not _overlay_finishing and is_inside_tree():
		_finish_overlay.call_deferred()


func _finish_overlay() -> void:
	if not is_overlay_active or _overlay_finishing:
		return
	_overlay_finishing = true
	var path := _overlay_path
	await fade_out(0.35)
	if not is_overlay_active:
		return
	_teardown_overlay()
	overlay_finished.emit(path)
	await get_tree().process_frame
	await get_tree().process_frame
	if not is_loading:
		await fade_in(0.5)


## Frees the overlay host and restores pause / 3D / HUD state.
func _teardown_overlay() -> void:
	if not is_overlay_active:
		return
	is_overlay_active = false
	_overlay_finishing = false
	var tree := get_tree()
	if _overlay_root != null and is_instance_valid(_overlay_root):
		if _overlay_root.tree_exiting.is_connected(_on_overlay_root_exiting):
			_overlay_root.tree_exiting.disconnect(_on_overlay_root_exiting)
	if _overlay_layer != null and is_instance_valid(_overlay_layer):
		_overlay_layer.queue_free()
	_overlay_layer = null
	_overlay_container = null
	_overlay_viewport = null
	_overlay_root = null
	tree.root.disable_3d = _overlay_prev_disable_3d
	tree.paused = _overlay_prev_paused
	InputHub.reset_input()
	Events.hud_visibility_requested.emit(true)
	Events.touch_controls_visibility_requested.emit(true)
