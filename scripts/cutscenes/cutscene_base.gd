class_name AICutsceneBase
extends Node3D
## Shared cutscene driver (ARCHITECTURE §4.7).
## Subclasses override:
##   _setup()                build the set, schedule cues with at(t, callable)
##   _update(delta)          per-frame animation; write cam_xform / cam_fov
##   _layout_content(size)   position their own UI (in ui_content)
##   _on_skip()              what «ПРОПУСТИТЬ ›» does (default: fade out + end())
## Timeline clock `time` starts at 0; with sync_to_music it slews to the music's
## audio clock so picture and score stay locked.
## Loaded through SceneLoader.change_scene() the cutscene is built at once (its
## pipelines compile under the loading screen) but its timeline — cues, audio,
## fade-in — only starts on SceneLoader.transition_finished, i.e. when the
## loading screen is gone. One frame never advances the clock by more than
## MAX_FRAME_STEP, so a hitch (shader compile, GC) cannot skip cues.
## Works as a normal scene and as a SceneLoader.play_overlay() overlay (paused
## tree, SubViewport): root runs PROCESS_MODE_ALWAYS, UI is sized from
## get_viewport().get_visible_rect(), only non-positional audio is used.

signal finished

## Longest timeline step of one frame (s).
const MAX_FRAME_STEP := 0.1

@export var cutscene_id: StringName = &""
@export var next_scene: String = ""
@export var skip_delay: float = 1.0
@export var letterbox: bool = true
@export var fade_in_time: float = 1.0

var time: float = 0.0
var cam: Camera3D
var cam_xform: Transform3D = Transform3D.IDENTITY
var cam_fov: float = 50.0
var sync_to_music: bool = false
## The cutscene's own music track: the clock only syncs to it, never to music
## that is still playing from the previous scene (e.g. the main menu's).
var sync_music_id: StringName = &""
## Cutscene time at which the synced music track started (position 0).
var music_start_time: float = 0.0
var log_enabled: bool = false

var ui_layer: CanvasLayer
var ui_root: Control
var ui_content: Control
var ui_scale: float = 1.0

var _bar_top: ColorRect
var _bar_bottom: ColorRect
var _fade_rect: ColorRect
var _subtitle: Label
var _caption: Label
var _skip: Button
var _cues: Array = []
var _cue_i: int = 0
var _setup_done: bool = false
var _ended: bool = false
var _skipping: bool = false
var _shake_amp: float = 0.0
var _shake_left: float = 0.0
var _shake_total: float = 1.0
var _loops: Array[int] = []
var _letterbox_k: float = 0.0
var _letterbox_target: float = 1.0
var _tw_sub: Tween
var _tw_cap: Tween
var _skip_shown: bool = false
## False until the timeline runs (waits for the loading screen to go away).
var _started: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	log_enabled = "--cutscene-log" in OS.get_cmdline_user_args()
	cam = Camera3D.new()
	cam.name = "CutsceneCamera"
	cam.near = 0.15
	cam.far = 30000.0
	add_child(cam)
	cam.make_current()
	_build_ui()
	if not letterbox:
		_letterbox_target = 0.0
	Events.cutscene_started.emit(cutscene_id)
	_setup()
	_cues.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	_setup_done = true
	_apply_camera(0.0)
	_fade_rect.color.a = 1.0
	# Nothing may start under the loading screen (countdown voice, music, cues).
	SceneLoader.when_transition_finished(_begin)


## Starts the timeline: fade-in, then cues from t = 0.
func _begin() -> void:
	if _started or _ended or not is_inside_tree():
		return
	_started = true
	if log_enabled:
		print("CUTSCENE %s started" % cutscene_id)
	fade_to(0.0, fade_in_time)


## True once the timeline runs (false while waiting for the loading screen).
func is_started() -> bool:
	return _started


# --- virtuals ---------------------------------------------------------------

func _setup() -> void:
	pass


func _update(_delta: float) -> void:
	pass


func _layout_content(_size: Vector2) -> void:
	pass


func _on_skip() -> void:
	var tw := fade_to(1.0, 0.4)
	tw.finished.connect(end)


# --- timeline ---------------------------------------------------------------

## Schedule `fn` at cutscene time `t` (seconds). Safe to call at any time.
func at(t: float, fn: Callable) -> void:
	if not _setup_done:
		_cues.append([t, fn])
		return
	var i := _cue_i
	while i < _cues.size() and float(_cues[i][0]) <= t:
		i += 1
	_cues.insert(i, [t, fn])


func _process(delta: float) -> void:
	if _ended or not _started:
		return
	delta = minf(delta, MAX_FRAME_STEP)
	_advance_clock(delta)
	while _cue_i < _cues.size() and time >= float(_cues[_cue_i][0]):
		var fn: Callable = _cues[_cue_i][1]
		_cue_i += 1
		fn.call()
		if _ended:
			return
	_update(delta)
	_apply_camera(delta)
	if not _skip_shown and time >= skip_delay and not _skipping:
		_show_skip()
	if absf(_letterbox_k - _letterbox_target) > 0.001:
		_letterbox_k = move_toward(_letterbox_k, _letterbox_target, delta / 0.7)
		_layout_bars()


func _advance_clock(delta: float) -> void:
	var nt := time + delta
	if sync_to_music and AudioManager.is_music_playing() and (sync_music_id == &"" or AudioManager.get_music_id() == sync_music_id):
		var mp := music_start_time + AudioManager.get_music_position()
		var err := mp - nt
		if absf(err) > 0.25:
			nt = maxf(time, mp)
		else:
			nt += err * 0.15
	time = maxf(time, nt)


## Jump the timeline forward to t WITHOUT firing the cues in between.
func jump_to(t: float) -> void:
	time = maxf(time, t)
	while _cue_i < _cues.size() and float(_cues[_cue_i][0]) < time:
		_cue_i += 1


## Hide «ПРОПУСТИТЬ ›» for good (e.g. once an end screen is up).
func hide_skip() -> void:
	_skipping = true
	if _skip != null and _skip.visible:
		var tw := create_tween()
		tw.tween_property(_skip, "modulate:a", 0.0, 0.3)
		tw.tween_callback(_skip.hide)


# --- camera -----------------------------------------------------------------

func shake(strength: float, duration: float) -> void:
	if strength >= _shake_amp * clampf(_shake_left / _shake_total, 0.0, 1.0):
		_shake_amp = strength
		_shake_left = duration
		_shake_total = maxf(duration, 0.01)


func _apply_camera(delta: float) -> void:
	var xf := cam_xform
	if _shake_left > 0.0:
		_shake_left -= delta
		var k := _shake_amp * clampf(_shake_left / _shake_total, 0.0, 1.0)
		var t := time
		var rx := (sin(t * 37.0) * 0.6 + sin(t * 61.0 + 1.3) * 0.4) * k * 0.010
		var ry := (sin(t * 43.0 + 2.1) * 0.6 + sin(t * 53.0 + 0.7) * 0.4) * k * 0.010
		var rz := sin(t * 29.0 + 0.4) * k * 0.005
		xf.basis = xf.basis * Basis.from_euler(Vector3(rx, ry, rz))
	cam.global_transform = xf
	cam.fov = cam_fov


# --- audio (non-positional only: overlay safe) -------------------------------

func sfx(id: StringName, volume_db: float = 0.0, pitch: float = 1.0) -> Node:
	return AudioManager.play_sfx(id, null, volume_db, pitch)


func loop(id: StringName, volume_db: float = 0.0) -> int:
	var h: int = AudioManager.start_loop_ex(id, null, volume_db, false)
	if h >= 0:
		_loops.append(h)
	return h


func stop_loop(handle: int, fade: float = 0.4) -> void:
	if handle >= 0:
		AudioManager.stop_loop(handle, fade)
		_loops.erase(handle)


func _stop_own_loops(fade: float) -> void:
	for h in _loops:
		AudioManager.stop_loop(h, fade)
	_loops.clear()


# --- end / skip -------------------------------------------------------------

func end() -> void:
	if _ended:
		return
	_ended = true
	_stop_own_loops(0.3)
	if log_enabled:
		print("CUTSCENE %s finished at t=%.3f" % [cutscene_id, time])
	Events.cutscene_finished.emit(cutscene_id)
	finished.emit()
	if next_scene != "":
		if ResourceLoader.exists(next_scene):
			SceneLoader.change_scene(next_scene)
		else:
			push_warning("Cutscene '%s': next scene '%s' not found" % [cutscene_id, next_scene])


func skip() -> void:
	if _skipping or _ended:
		return
	_begin()
	_skipping = true
	if _skip != null:
		_skip.disabled = true
		var tw := create_tween()
		tw.tween_property(_skip, "modulate:a", 0.0, 0.2)
	AudioManager.play_ui(&"ui_click")
	_on_skip()


func _unhandled_input(event: InputEvent) -> void:
	if _skip_shown and not _skipping and event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		skip()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and _skip_shown and not _skipping:
		skip()


func _exit_tree() -> void:
	_stop_own_loops(0.2)


# --- UI ---------------------------------------------------------------------

func fade_to(alpha: float, duration: float) -> Tween:
	var tw := create_tween()
	tw.tween_property(_fade_rect, "color:a", alpha, maxf(duration, 0.01))
	return tw


func set_letterbox(on: bool) -> void:
	_letterbox_target = 1.0 if on else 0.0


func show_subtitle(text: String, duration: float = 3.0) -> void:
	_subtitle.text = text
	if _tw_sub != null:
		_tw_sub.kill()
	_subtitle.modulate.a = 0.0
	_tw_sub = create_tween()
	_tw_sub.tween_property(_subtitle, "modulate:a", 1.0, 0.25)
	_tw_sub.tween_interval(maxf(duration - 0.6, 0.1))
	_tw_sub.tween_property(_subtitle, "modulate:a", 0.0, 0.35)


## Small letter-spaced caption (top-left) with a typewriter reveal.
func show_caption(text: String, duration: float = 4.0) -> void:
	_caption.text = text
	_caption.visible_ratio = 0.0
	_caption.modulate.a = 1.0
	if _tw_cap != null:
		_tw_cap.kill()
	_tw_cap = create_tween()
	_tw_cap.tween_property(_caption, "visible_ratio", 1.0, 0.035 * text.length())
	_tw_cap.tween_interval(maxf(duration - 0.035 * text.length() - 0.6, 0.2))
	_tw_cap.tween_property(_caption, "modulate:a", 0.0, 0.6)


func _build_ui() -> void:
	ui_layer = CanvasLayer.new()
	ui_layer.name = "CutsceneUI"
	ui_layer.layer = 40
	add_child(ui_layer)
	ui_root = Control.new()
	ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_layer.add_child(ui_root)
	_bar_top = _rect(Color.BLACK)
	_bar_bottom = _rect(Color.BLACK)
	ui_content = Control.new()
	ui_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_root.add_child(ui_content)
	_caption = AICineUtil.label(ui_root, "", 18, AICineUtil.font(500, 3), Color(1, 1, 1, 0.88), 4, Color(0, 0, 0, 0.7))
	_subtitle = AICineUtil.label(ui_root, "", 28, AICineUtil.font(500), Color(1.0, 0.97, 0.92), 7, Color(0, 0, 0, 0.85))
	_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_subtitle.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_subtitle.modulate.a = 0.0
	_fade_rect = _rect(Color(0, 0, 0, 1))
	_skip = Button.new()
	_skip.text = "ПРОПУСТИТЬ ›"
	_skip.focus_mode = Control.FOCUS_NONE
	_skip.visible = false
	_skip.add_theme_font_override(&"font", AICineUtil.font(600, 1))
	_skip.add_theme_color_override(&"font_color", Color(1, 1, 1, 0.86))
	_skip.add_theme_color_override(&"font_hover_color", Color(1, 1, 1, 1))
	_skip.add_theme_color_override(&"font_pressed_color", Color(1, 0.8, 0.55, 1))
	for st in [&"normal", &"hover", &"pressed", &"disabled", &"focus"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0, 0, 0, 0.42 if st != &"hover" else 0.6)
		if st == &"pressed":
			sb.bg_color = Color(0.25, 0.12, 0.04, 0.7)
		sb.border_color = Color(1, 1, 1, 0.32)
		sb.set_border_width_all(1 if st != &"focus" else 0)
		if st == &"focus":
			sb.draw_center = false
		sb.set_corner_radius_all(8)
		sb.content_margin_left = 18
		sb.content_margin_right = 18
		_skip.add_theme_stylebox_override(st, sb)
	_skip.pressed.connect(skip)
	ui_root.add_child(_skip)
	get_viewport().size_changed.connect(_layout_ui)
	_layout_ui()


func _rect(c: Color) -> ColorRect:
	var r := ColorRect.new()
	r.color = c
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_root.add_child(r)
	return r


func _layout_ui() -> void:
	var r := get_viewport().get_visible_rect()
	var s := r.size
	ui_scale = s.y / 720.0
	ui_root.position = r.position
	ui_root.size = s
	ui_content.position = Vector2.ZERO
	ui_content.size = s
	_fade_rect.position = Vector2.ZERO
	_fade_rect.size = s
	var bar := s.y * 0.1
	_subtitle.add_theme_font_size_override(&"font_size", int(28 * ui_scale))
	_subtitle.add_theme_constant_override(&"outline_size", int(7 * ui_scale))
	_subtitle.position = Vector2(s.x * 0.1, s.y - bar - 92.0 * ui_scale)
	_subtitle.size = Vector2(s.x * 0.8, 76.0 * ui_scale)
	_caption.add_theme_font_size_override(&"font_size", int(18 * ui_scale))
	_caption.position = Vector2(44.0 * ui_scale, bar + 22.0 * ui_scale)
	_skip.add_theme_font_size_override(&"font_size", int(20 * ui_scale))
	_skip.custom_minimum_size = Vector2(196, 52) * ui_scale
	_skip.size = _skip.custom_minimum_size
	_skip.position = Vector2(s.x - _skip.size.x - 26.0 * ui_scale, 14.0 * ui_scale)
	_layout_bars()
	_layout_content(s)


func _layout_bars() -> void:
	var s := ui_root.size
	var k := AICineUtil.smooth(_letterbox_k)
	var bar := s.y * 0.1 * k
	_bar_top.position = Vector2.ZERO
	_bar_top.size = Vector2(s.x, bar)
	_bar_bottom.position = Vector2(0.0, s.y - bar)
	_bar_bottom.size = Vector2(s.x, bar)


func _show_skip() -> void:
	_skip_shown = true
	_skip.visible = true
	_skip.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(_skip, "modulate:a", 1.0, 0.4)
