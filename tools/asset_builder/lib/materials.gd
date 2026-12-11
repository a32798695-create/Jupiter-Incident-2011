extends RefCounted
## ============================================================================
##  Creates and saves the shared ship materials (materials/ship/*.tres) and
##  returns slot -> Material (loaded back from disk so scenes/meshes reference
##  them as external resources).
## ============================================================================

const TEX := "res://assets/textures/ship/"
const PTEX := "res://assets/textures/props/"
const OUT := "res://materials/ship/"

const SURFACE_SHADER := "res://shaders/ship/ship_surface.gdshader"
const CUTOUT_SHADER := "res://shaders/ship/ship_surface_cutout.gdshader"
const LIGHT_SHADER := "res://shaders/ship/ship_light.gdshader"
const SCREEN_SHADER := "res://shaders/ship/ship_screen.gdshader"
const DECAL_SHADER := "res://shaders/ship/ship_decal.gdshader"

## Slots that are emissive / data-carrying: the AO bake must keep their UV2.
const EMISSIVE_SLOTS := {&"light": true, &"light_emergency": true, &"led": true, &"beacon": true, &"screen": true}
## Slots that do not occlude in the AO bake.
const NON_OCCLUDERS := {&"glass": true, &"signs": true, &"signs_lit": true, &"screen": true, &"led": true, &"grate": true}

static var _cache: Dictionary = {}


static func _surface(set_name: String, params: Dictionary, cutout: bool = false) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(CUTOUT_SHADER if cutout else SURFACE_SHADER)
	m.set_shader_parameter("albedo_tex", load(TEX + set_name + "_albedo.png"))
	m.set_shader_parameter("normal_tex", load(TEX + set_name + "_normal.png"))
	m.set_shader_parameter("orm_tex", load(TEX + set_name + "_orm.png"))
	for k in params:
		m.set_shader_parameter(k, params[k])
	return m


static func _light(color: Color, energy: float, power: float, extra: Dictionary = {}) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(LIGHT_SHADER)
	m.set_shader_parameter("light_color", color)
	m.set_shader_parameter("energy", energy)
	m.set_shader_parameter("power", power)
	for k in extra:
		m.set_shader_parameter(k, extra[k])
	return m


static func _save(slot: StringName, m: Material) -> Material:
	var path := OUT + String(slot) + ".tres"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var err := ResourceSaver.save(m, path)
	if err != OK:
		push_error("materials: cannot save " + path)
	return load(path)


## Builds (once per run) and returns the ship material dictionary.
static func ship() -> Dictionary:
	if not _cache.is_empty():
		return _cache
	var d := {}
	d[&"painted"] = _surface("painted_metal", {"uv_scale": 1.0, "wear_amount": 0.55, "dirt_strength": 0.45, "roughness_add": 0.02})
	d[&"metal"] = _surface("bare_metal", {"uv_scale": 1.0, "wear_amount": 0.0, "dirt_strength": 0.45, "specular_amount": 0.5})
	d[&"floor"] = _surface("floor_plate", {"uv_scale": 1.3, "wear_amount": 0.2, "dirt_strength": 0.6, "normal_strength": 1.2})
	d[&"floor_rubber"] = _surface("floor_rubber", {"uv_scale": 1.0, "wear_amount": 0.0, "dirt_strength": 0.5})
	d[&"rubber"] = _surface("rubber", {"uv_scale": 2.0, "wear_amount": 0.0, "dirt_strength": 0.35, "specular_amount": 0.35})
	d[&"fabric"] = _surface("fabric", {"uv_scale": 4.0, "wear_amount": 0.0, "dirt_strength": 0.3, "specular_amount": 0.2, "ao_light_affect": 0.6})
	d[&"padded"] = _surface("padded", {"uv_scale": 2.0, "wear_amount": 0.0, "dirt_strength": 0.3, "specular_amount": 0.25})
	d[&"grate"] = _surface("grate", {"uv_scale": 2.0, "dirt_strength": 0.4, "ao_strength": 0.6}, true)
	var signs := ShaderMaterial.new()
	signs.shader = load(DECAL_SHADER)
	signs.set_shader_parameter("atlas_tex", load(TEX + "signs_atlas.png"))
	d[&"signs"] = signs
	var signs_lit := ShaderMaterial.new()
	signs_lit.shader = load(DECAL_SHADER)
	signs_lit.set_shader_parameter("atlas_tex", load(TEX + "signs_atlas.png"))
	signs_lit.set_shader_parameter("emission_energy", 1.4)
	signs_lit.set_shader_parameter("roughness", 0.25)
	d[&"signs_lit"] = signs_lit
	var glass := StandardMaterial3D.new()
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.albedo_color = Color(0.55, 0.66, 0.72, 0.1)
	glass.roughness = 0.04
	glass.metallic_specular = 0.75
	glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	d[&"glass"] = glass
	d[&"light"] = _light(Color(0.86, 0.93, 1.0), 4.5, 1.0)
	d[&"light_emergency"] = _light(Color(1.0, 0.08, 0.04), 5.0, 0.0, {"off_color": Color(0.45, 0.12, 0.1)})
	d[&"led"] = _light(Color(1, 1, 1), 3.0, 1.0, {"off_color": Color(0.2, 0.2, 0.2), "roughness": 0.2})
	d[&"beacon"] = _light(Color(1.0, 0.1, 0.03), 6.0, 0.0, {"off_color": Color(0.5, 0.08, 0.05), "roughness": 0.15})
	var screen := ShaderMaterial.new()
	screen.shader = load(SCREEN_SHADER)
	screen.set_shader_parameter("screen_tex", load(PTEX + "screens_atlas.png"))
	var sj := screens_json()
	var w: Array = sj["words"]["АВАРИЯ"]
	screen.set_shader_parameter("alarm_word_rect", Vector4(w[0], w[1], w[2], w[3]))
	d[&"screen"] = screen
	for k in d.keys():
		d[k] = _save(k, d[k])
	_cache = d
	return d


static var _signs_json: Dictionary = {}
static var _screens_json: Dictionary = {}
static var _props_json: Dictionary = {}


static func _read_json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("materials: cannot read " + path)
		return {}
	var data: Variant = JSON.parse_string(f.get_as_text())
	return data if data is Dictionary else {}


static func signs_json() -> Dictionary:
	if _signs_json.is_empty():
		_signs_json = _read_json(TEX + "signs_atlas.json")
	return _signs_json


static func screens_json() -> Dictionary:
	if _screens_json.is_empty():
		_screens_json = _read_json(PTEX + "screens_atlas.json")
	return _screens_json


static func props_json() -> Dictionary:
	if _props_json.is_empty():
		_props_json = _read_json(PTEX + "props_atlas.json")
	return _props_json


## Atlas rect (UV) of a named sign region.
static func sign_rect(name: String) -> Rect2:
	var r: Dictionary = signs_json()["regions"].get(name, {})
	if r.is_empty():
		push_error("materials: unknown sign " + name)
		return Rect2(0, 0, 0.01, 0.01)
	var uv: Array = r["uv"]
	return Rect2(uv[0], uv[1], uv[2] - uv[0], uv[3] - uv[1])


## Pixel aspect (w / h) of a sign region.
static func sign_aspect(name: String) -> float:
	var r: Dictionary = signs_json()["regions"].get(name, {})
	if r.is_empty():
		return 1.0
	var px: Array = r["px"]
	return float(px[0]) / float(px[1])


static func screen_rect(slot_name: String) -> Rect2:
	var r: Array = screens_json()["slots"][slot_name]
	return Rect2(r[0], r[1], r[2] - r[0], r[3] - r[1])


static func props_rect(name: String) -> Rect2:
	var r: Array = props_json()["regions"][name]
	return Rect2(r[0], r[1], r[2] - r[0], r[3] - r[1])
