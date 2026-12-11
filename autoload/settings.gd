extends Node
## ============================================================================
##  Settings — user settings + graphics quality (autoload "Settings").
##  OWNER: Subagent_Architect_UI (implements). API below is a CONTRACT:
##  keep every public member/method name & signature; you may add more.
##  Persisted to user://settings.cfg.
##
##  Quality groups (any domain may put nodes in these groups; Settings applies
##  them automatically on quality change AND when such a node enters the tree):
##    "quality_shadow_light"   Light3D: shadow_enabled = MEDIUM or ULTRA
##    "quality_shadow_ultra"   Light3D: shadow_enabled = ULTRA only
##    "quality_particles"      GPUParticles3D/CPUParticles3D/GPUParticles2D:
##                             amount_ratio = get_particle_scale()
##    "quality_hide_on_low"    Node3D/CanvasItem: visible = quality >= MEDIUM
##    "quality_ultra_only"     Node3D/CanvasItem: visible = quality == ULTRA
##    "quality_environment"    WorldEnvironment: apply_environment_quality()
##
##  Tip: add the group BEFORE add_child() (or in the .tscn). Lights, particles
##  and WorldEnvironments that join a group in their own _ready() are also
##  caught (re-checked once at the end of the frame); other node types can call
##  Settings.apply_quality_to_node(self) after joining a group at runtime.
##
##  Testing: user args `--quality=low|medium|ultra` (not saved) and
##  `--settings-path=/abs/file.cfg` (redirects persistence, e.g. for tests).
## ============================================================================

signal changed

enum Quality { LOW = 0, MEDIUM = 1, ULTRA = 2 }

const SAVE_PATH := "user://settings.cfg"
const SAVE_VERSION := 1
const QUALITY_NAMES: PackedStringArray = ["Низкая", "Средняя", "Ультра"]
## FPS limit choices offered in the settings menu (0 = no limit / vsync).
const FPS_LIMIT_OPTIONS: PackedInt32Array = [30, 60, 0]

const GROUP_SHADOW_LIGHT := &"quality_shadow_light"
const GROUP_SHADOW_ULTRA := &"quality_shadow_ultra"
const GROUP_PARTICLES := &"quality_particles"
const GROUP_HIDE_ON_LOW := &"quality_hide_on_low"
const GROUP_ULTRA_ONLY := &"quality_ultra_only"
const GROUP_ENVIRONMENT := &"quality_environment"

## Per-quality render parameters (index = Quality).
const RENDER_SCALE: PackedFloat32Array = [0.6, 0.8, 1.0]
const MESH_LOD_THRESHOLD: PackedFloat32Array = [4.0, 2.0, 1.0]
const MSAA_LEVELS: Array[int] = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X]
const ANISOTROPY_LEVELS: Array[int] = [Viewport.ANISOTROPY_2X, Viewport.ANISOTROPY_4X, Viewport.ANISOTROPY_8X]
const SHADOW_ATLAS_SIZE: PackedInt32Array = [1024, 2048, 4096]
const SHADOW_FILTER: Array[int] = [
	RenderingServer.SHADOW_QUALITY_HARD,
	RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW,
	RenderingServer.SHADOW_QUALITY_SOFT_LOW,
]

## Settings key -> bus names following it. "UI" and "Ambience" follow SFX.
const BUS_VOLUME_KEYS := {
	&"master_volume": [&"Master"],
	&"music_volume": [&"Music"],
	&"sfx_volume": [&"SFX", &"UI", &"Ambience"],
	&"voice_volume": [&"Voice"],
}

var quality: int = Quality.MEDIUM
## Look sensitivity multiplier (0.2 .. 3.0).
var look_sensitivity: float = 1.0
var invert_y: bool = false
## Linear volumes 0..1 applied to buses Master/Music/SFX/Voice.
var master_volume: float = 1.0
var music_volume: float = 0.8
var sfx_volume: float = 1.0
var voice_volume: float = 1.0
var show_fps: bool = false
var haptics_enabled: bool = true
var aim_assist: bool = true
## Touch controls opacity 0.2..1.0 and scale 0.7..1.4.
var touch_opacity: float = 0.65
var touch_scale: float = 1.0
## Frame-rate cap (Engine.max_fps). 0 = unlimited (vsync).
var fps_limit: int = 60

var _save_path: String = SAVE_PATH
var _save_enabled: bool = true
var _save_timer: Timer
var _dirty: bool = false
var _bus_base_db: Dictionary = {}
var _pending_nodes: Array[Node] = []
var _pending_scheduled: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_save_timer = Timer.new()
	_save_timer.one_shot = true
	_save_timer.wait_time = 0.5
	_save_timer.process_mode = Node.PROCESS_MODE_ALWAYS
	_save_timer.timeout.connect(save_settings)
	add_child(_save_timer)
	_capture_bus_bases()
	_parse_cmdline_path()
	_apply_platform_defaults()
	load_settings()
	_parse_cmdline_overrides()
	get_tree().node_added.connect(_on_node_added)
	apply_all()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_PREDELETE:
		if _dirty:
			save_settings()


# ============================================================================ contract API

func set_quality(level: int) -> void:
	quality = clampi(level, Quality.LOW, Quality.ULTRA)
	_apply_quality()
	Events.quality_changed.emit(quality)
	_emit_changed()
	request_save()


## Multiplier for particle amounts (LOW 0.35, MEDIUM 0.7, ULTRA 1.0).
func get_particle_scale() -> float:
	match quality:
		Quality.LOW:
			return 0.35
		Quality.MEDIUM:
			return 0.7
	return 1.0


func get_shadows_enabled() -> bool:
	return quality >= Quality.MEDIUM


## Applies render scale / MSAA / LOD settings to any Viewport (root or SubViewport).
func apply_viewport_quality(vp: Viewport) -> void:
	if vp == null:
		return
	var q := clampi(quality, Quality.LOW, Quality.ULTRA)
	var mode := Viewport.SCALING_3D_MODE_BILINEAR
	if q == Quality.MEDIUM and not is_compatibility_renderer():
		mode = Viewport.SCALING_3D_MODE_FSR
	vp.scaling_3d_mode = mode
	vp.scaling_3d_scale = RENDER_SCALE[q]
	vp.msaa_3d = MSAA_LEVELS[q] as Viewport.MSAA
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	vp.use_taa = false
	vp.use_debanding = q == Quality.ULTRA
	vp.mesh_lod_threshold = MESH_LOD_THRESHOLD[q]
	vp.anisotropic_filtering_level = ANISOTROPY_LEVELS[q] as Viewport.AnisotropicFiltering
	vp.positional_shadow_atlas_size = _shadow_atlas_size()


## Applies glow/fog/adjustment toggles for the current quality to an Environment.
## The scene's artistic values are remembered (metadata) and never destroyed:
## LOW drops the expensive passes (glow, SSAO/SSIL/SSR/SDFGI, volumetric fog),
## MEDIUM keeps glow, ULTRA restores everything. Depth fog and colour
## adjustments are cheap and part of the look, so they always stay as authored.
func apply_environment_quality(env: Environment) -> void:
	if env == null:
		return
	var orig: Dictionary
	if env.has_meta(&"_quality_original"):
		orig = env.get_meta(&"_quality_original")
	else:
		orig = {
			&"glow_enabled": env.glow_enabled,
			&"fog_enabled": env.fog_enabled,
			&"volumetric_fog_enabled": env.volumetric_fog_enabled,
			&"ssao_enabled": env.ssao_enabled,
			&"ssil_enabled": env.ssil_enabled,
			&"ssr_enabled": env.ssr_enabled,
			&"sdfgi_enabled": env.sdfgi_enabled,
			&"adjustment_enabled": env.adjustment_enabled,
		}
		env.set_meta(&"_quality_original", orig)
	var q := quality
	var forward_plus := RenderingServer.get_current_rendering_method() == "forward_plus"
	env.glow_enabled = bool(orig[&"glow_enabled"]) and q >= Quality.MEDIUM
	env.fog_enabled = bool(orig[&"fog_enabled"])
	env.adjustment_enabled = bool(orig[&"adjustment_enabled"])
	env.volumetric_fog_enabled = bool(orig[&"volumetric_fog_enabled"]) and q == Quality.ULTRA and forward_plus
	env.ssao_enabled = bool(orig[&"ssao_enabled"]) and q == Quality.ULTRA and forward_plus
	env.ssil_enabled = bool(orig[&"ssil_enabled"]) and q == Quality.ULTRA and forward_plus
	env.ssr_enabled = bool(orig[&"ssr_enabled"]) and q == Quality.ULTRA and forward_plus
	env.sdfgi_enabled = bool(orig[&"sdfgi_enabled"]) and q == Quality.ULTRA and forward_plus


func save_settings() -> void:
	_save_timer.stop()
	_dirty = false
	if not _save_enabled:
		return
	var cfg := ConfigFile.new()
	cfg.set_value("meta", "version", SAVE_VERSION)
	cfg.set_value("graphics", "quality", quality)
	cfg.set_value("graphics", "fps_limit", fps_limit)
	cfg.set_value("graphics", "show_fps", show_fps)
	cfg.set_value("controls", "look_sensitivity", look_sensitivity)
	cfg.set_value("controls", "invert_y", invert_y)
	cfg.set_value("controls", "aim_assist", aim_assist)
	cfg.set_value("controls", "haptics_enabled", haptics_enabled)
	cfg.set_value("controls", "touch_opacity", touch_opacity)
	cfg.set_value("controls", "touch_scale", touch_scale)
	cfg.set_value("audio", "master_volume", master_volume)
	cfg.set_value("audio", "music_volume", music_volume)
	cfg.set_value("audio", "sfx_volume", sfx_volume)
	cfg.set_value("audio", "voice_volume", voice_volume)
	var err := cfg.save(_save_path)
	if err != OK:
		push_warning("Settings: cannot save %s (error %d)" % [_save_path, err])


func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(_save_path) != OK:
		return
	quality = clampi(int(cfg.get_value("graphics", "quality", quality)), Quality.LOW, Quality.ULTRA)
	fps_limit = _sanitize_fps(int(cfg.get_value("graphics", "fps_limit", fps_limit)))
	show_fps = bool(cfg.get_value("graphics", "show_fps", show_fps))
	look_sensitivity = clampf(float(cfg.get_value("controls", "look_sensitivity", look_sensitivity)), 0.2, 3.0)
	invert_y = bool(cfg.get_value("controls", "invert_y", invert_y))
	aim_assist = bool(cfg.get_value("controls", "aim_assist", aim_assist))
	haptics_enabled = bool(cfg.get_value("controls", "haptics_enabled", haptics_enabled))
	touch_opacity = clampf(float(cfg.get_value("controls", "touch_opacity", touch_opacity)), 0.2, 1.0)
	touch_scale = clampf(float(cfg.get_value("controls", "touch_scale", touch_scale)), 0.7, 1.4)
	master_volume = clampf(float(cfg.get_value("audio", "master_volume", master_volume)), 0.0, 1.0)
	music_volume = clampf(float(cfg.get_value("audio", "music_volume", music_volume)), 0.0, 1.0)
	sfx_volume = clampf(float(cfg.get_value("audio", "sfx_volume", sfx_volume)), 0.0, 1.0)
	voice_volume = clampf(float(cfg.get_value("audio", "voice_volume", voice_volume)), 0.0, 1.0)


# ============================================================================ extra API

## True on Android/iOS (and other "mobile" feature builds).
func is_mobile() -> bool:
	return OS.has_feature("mobile")


func is_compatibility_renderer() -> bool:
	return RenderingServer.get_current_rendering_method() == "gl_compatibility"


## Localized preset name («Низкая / Средняя / Ультра»). level < 0 = current.
func get_quality_name(level: int = -1) -> String:
	var q := quality if level < 0 else clampi(level, 0, QUALITY_NAMES.size() - 1)
	return QUALITY_NAMES[q]


func get_default_quality() -> int:
	return Quality.MEDIUM if is_mobile() else Quality.ULTRA


## Generic setter used by the settings menu: assigns, applies the affected
## subsystem immediately, emits changed/settings_changed and schedules a save.
func set_value(key: StringName, value: Variant) -> void:
	match key:
		&"quality":
			set_quality(int(value))
			return
		&"fps_limit":
			fps_limit = _sanitize_fps(int(value))
			_apply_fps()
		&"look_sensitivity":
			look_sensitivity = clampf(float(value), 0.2, 3.0)
		&"touch_opacity":
			touch_opacity = clampf(float(value), 0.2, 1.0)
		&"touch_scale":
			touch_scale = clampf(float(value), 0.7, 1.4)
		&"master_volume", &"music_volume", &"sfx_volume", &"voice_volume":
			set(key, clampf(float(value), 0.0, 1.0))
			_apply_volumes()
		&"invert_y", &"show_fps", &"haptics_enabled", &"aim_assist":
			set(key, bool(value))
		_:
			push_warning("Settings.set_value: unknown key " + String(key))
			return
	_emit_changed()
	request_save()


func get_value(key: StringName) -> Variant:
	return get(key)


## Restores every option to its platform default, applies and saves.
func reset_to_defaults() -> void:
	look_sensitivity = 1.0
	invert_y = false
	master_volume = 1.0
	music_volume = 0.8
	sfx_volume = 1.0
	voice_volume = 1.0
	show_fps = false
	haptics_enabled = true
	aim_assist = true
	touch_opacity = 0.65
	touch_scale = 1.0
	_apply_platform_defaults()
	apply_all()
	Events.quality_changed.emit(quality)
	_emit_changed()
	save_settings()


## Re-applies every setting (volumes, FPS cap, root viewport, quality groups).
func apply_all() -> void:
	_apply_volumes()
	_apply_fps()
	_apply_quality()


## Saves shortly after the last change (coalesces slider drags).
func request_save() -> void:
	_dirty = true
	if is_inside_tree():
		_save_timer.start()


## Applies the quality groups to a single node (call after joining a quality
## group at runtime from code that runs after the node entered the tree).
func apply_quality_to_node(node: Node) -> void:
	if node.is_in_group(GROUP_SHADOW_LIGHT) and node is Light3D:
		(node as Light3D).shadow_enabled = quality >= Quality.MEDIUM
	if node.is_in_group(GROUP_SHADOW_ULTRA) and node is Light3D:
		(node as Light3D).shadow_enabled = quality == Quality.ULTRA
	if node.is_in_group(GROUP_PARTICLES) and &"amount_ratio" in node:
		node.set(&"amount_ratio", get_particle_scale())
	if node.is_in_group(GROUP_HIDE_ON_LOW):
		_set_quality_visible(node, quality >= Quality.MEDIUM)
	if node.is_in_group(GROUP_ULTRA_ONLY):
		_set_quality_visible(node, quality == Quality.ULTRA)
	if node.is_in_group(GROUP_ENVIRONMENT) and node is WorldEnvironment:
		apply_environment_quality((node as WorldEnvironment).environment)


# ============================================================================ internals

func _emit_changed() -> void:
	changed.emit()
	Events.settings_changed.emit()


func _apply_platform_defaults() -> void:
	quality = get_default_quality()
	fps_limit = 60 if is_mobile() else 0


func _sanitize_fps(v: int) -> int:
	return v if v in FPS_LIMIT_OPTIONS else 60


func _apply_fps() -> void:
	Engine.max_fps = maxi(fps_limit, 0)


func _shadow_atlas_size() -> int:
	var s := SHADOW_ATLAS_SIZE[quality]
	if is_mobile():
		s = mini(s, 2048)
	return s


func _apply_quality() -> void:
	if not is_inside_tree():
		return
	apply_viewport_quality(get_tree().root)
	var filter := SHADOW_FILTER[quality] as RenderingServer.ShadowQuality
	RenderingServer.directional_soft_shadow_filter_set_quality(filter)
	RenderingServer.positional_soft_shadow_filter_set_quality(filter)
	RenderingServer.directional_shadow_atlas_set_size(_shadow_atlas_size(), true)
	RenderingServer.environment_glow_set_use_bicubic_upscale(quality == Quality.ULTRA)
	for group in [GROUP_SHADOW_LIGHT, GROUP_SHADOW_ULTRA, GROUP_PARTICLES, GROUP_HIDE_ON_LOW, GROUP_ULTRA_ONLY, GROUP_ENVIRONMENT]:
		for node in get_tree().get_nodes_in_group(group):
			apply_quality_to_node(node)


func _set_quality_visible(node: Node, allowed: bool) -> void:
	if not (node is Node3D or node is CanvasItem):
		return
	if allowed:
		if node.has_meta(&"_quality_hidden"):
			node.remove_meta(&"_quality_hidden")
			node.set(&"visible", true)
	elif bool(node.get(&"visible")):
		node.set(&"visible", false)
		node.set_meta(&"_quality_hidden", true)


func _in_quality_group(node: Node) -> bool:
	return node.is_in_group(GROUP_PARTICLES) or node.is_in_group(GROUP_SHADOW_LIGHT) \
		or node.is_in_group(GROUP_HIDE_ON_LOW) or node.is_in_group(GROUP_ULTRA_ONLY) \
		or node.is_in_group(GROUP_SHADOW_ULTRA) or node.is_in_group(GROUP_ENVIRONMENT)


## Called for EVERY node entering the tree: keep it cheap (a few hash lookups).
func _on_node_added(node: Node) -> void:
	if _in_quality_group(node):
		apply_quality_to_node(node)
	elif node is Light3D or node is GPUParticles3D or node is CPUParticles3D \
			or node is GPUParticles2D or node is CPUParticles2D or node is WorldEnvironment:
		# May join its group in _ready(): re-check once at the end of the frame.
		_pending_nodes.append(node)
		if not _pending_scheduled:
			_pending_scheduled = true
			_flush_pending.call_deferred()


func _flush_pending() -> void:
	_pending_scheduled = false
	var nodes := _pending_nodes
	_pending_nodes = []
	for node in nodes:
		if is_instance_valid(node) and node.is_inside_tree() and _in_quality_group(node):
			apply_quality_to_node(node)


func _capture_bus_bases() -> void:
	for key: StringName in BUS_VOLUME_KEYS:
		for bus_name: StringName in BUS_VOLUME_KEYS[key]:
			var idx := AudioServer.get_bus_index(bus_name)
			if idx >= 0 and not _bus_base_db.has(bus_name):
				_bus_base_db[bus_name] = AudioServer.get_bus_volume_db(idx)


## Volume = authored bus offset (default_bus_layout.tres) + linear_to_db(user).
func _apply_volumes() -> void:
	for key: StringName in BUS_VOLUME_KEYS:
		var lin := clampf(float(get(key)), 0.0, 1.0)
		for bus_name: StringName in BUS_VOLUME_KEYS[key]:
			var idx := AudioServer.get_bus_index(bus_name)
			if idx < 0:
				continue
			var base: float = _bus_base_db.get(bus_name, 0.0)
			AudioServer.set_bus_mute(idx, lin <= 0.001)
			AudioServer.set_bus_volume_db(idx, base + linear_to_db(maxf(lin, 0.0001)))


func _parse_cmdline_path() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--settings-path="):
			_save_path = arg.get_slice("=", 1)
		elif arg == "--no-save-settings":
			_save_enabled = false


func _parse_cmdline_overrides() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--quality="):
			match arg.get_slice("=", 1).to_lower():
				"low":
					quality = Quality.LOW
				"medium":
					quality = Quality.MEDIUM
				"ultra", "high":
					quality = Quality.ULTRA
		elif arg == "--show-fps":
			show_fps = true
