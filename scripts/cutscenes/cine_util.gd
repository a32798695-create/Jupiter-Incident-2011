class_name AICineUtil
extends RefCounted
## Static helpers shared by the cutscenes: primitive builders, truss beams in a
## single MultiMesh, additive flares, smoke particle presets, easing, fonts.

const NOISE_PATH := "res://assets/textures/cutscenes/cine_noise.tres"
const FLARE_SHADER := preload("res://shaders/cutscenes/flare.gdshader")
const SMOKE_SHADER := preload("res://shaders/cutscenes/smoke_particle.gdshader")
const RIM_SHADER := preload("res://shaders/cutscenes/atmosphere_rim.gdshader")
const FONT_NAMES: PackedStringArray = ["Inter Display", "Inter", "Roboto", "Noto Sans", "Open Sans", "DejaVu Sans", "sans-serif"]

static var _flare_mat: ShaderMaterial = null
static var _quad: QuadMesh = null
static var _fonts: Dictionary = {}


static func noise() -> Texture2D:
	return load(NOISE_PATH) as Texture2D


static func mat(color: Color, roughness: float = 0.85, metallic: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	m.metallic = metallic
	return m


static func glow_mat(color: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.04, 0.04, 0.04)
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	m.roughness = 0.6
	return m


static func add_mesh(parent: Node, mesh: Mesh, pos: Vector3, material: Material, rot_deg: Vector3 = Vector3.ZERO, shadows: bool = true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = material
	mi.position = pos
	mi.rotation_degrees = rot_deg
	if not shadows:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


static func box(parent: Node, size: Vector3, pos: Vector3, material: Material, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var b := BoxMesh.new()
	b.size = size
	return add_mesh(parent, b, pos, material, rot_deg)


static func cylinder(parent: Node, radius: float, height: float, pos: Vector3, material: Material, rot_deg: Vector3 = Vector3.ZERO, sides: int = 20) -> MeshInstance3D:
	var c := CylinderMesh.new()
	c.top_radius = radius
	c.bottom_radius = radius
	c.height = height
	c.radial_segments = sides
	c.rings = 1
	return add_mesh(parent, c, pos, material, rot_deg)


static func sphere(parent: Node, radius: float, pos: Vector3, material: Material, segments: int = 24) -> MeshInstance3D:
	var s := SphereMesh.new()
	s.radius = radius
	s.height = radius * 2.0
	s.radial_segments = segments
	s.rings = segments / 2
	return add_mesh(parent, s, pos, material)


## Transform that maps a unit box onto a beam from a to b with square section w.
static func beam_xform(a: Vector3, b: Vector3, w: float) -> Transform3D:
	var d := b - a
	var l := maxf(d.length(), 0.001)
	var y := d / l
	var ref := Vector3.UP if absf(y.y) < 0.95 else Vector3.RIGHT
	var x := ref.cross(y).normalized()
	var z := x.cross(y).normalized()
	return Transform3D(Basis(x * w, y * l, z * w), (a + b) * 0.5)


## Truss/lattice beams in ONE draw call. `segments` = [a0, b0, a1, b1, ...];
## `widths` optional per-beam thickness (defaults to `w`).
static func beams(parent: Node, segments: PackedVector3Array, w: float, material: Material, widths: PackedFloat32Array = PackedFloat32Array()) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE
	mm.mesh = bm
	var n := segments.size() / 2
	mm.instance_count = n
	for i in n:
		var bw := widths[i] if i < widths.size() else w
		mm.set_instance_transform(i, beam_xform(segments[i * 2], segments[i * 2 + 1], bw))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = material
	parent.add_child(mmi)
	return mmi


## Additive camera-facing glow (shared material, per-instance intensity/tint).
static func flare(parent: Node, pos: Vector3, size: float, tint: Color, intensity: float = 1.0) -> MeshInstance3D:
	if _flare_mat == null:
		_flare_mat = ShaderMaterial.new()
		_flare_mat.shader = FLARE_SHADER
	if _quad == null:
		_quad = QuadMesh.new()
	var mi := MeshInstance3D.new()
	mi.mesh = _quad
	mi.material_override = _flare_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = pos
	mi.scale = Vector3.ONE * size
	mi.extra_cull_margin = size
	parent.add_child(mi)
	mi.set_instance_shader_parameter(&"intensity", intensity)
	mi.set_instance_shader_parameter(&"tint", tint)
	return mi


static func set_flare(mi: MeshInstance3D, intensity: float) -> void:
	mi.set_instance_shader_parameter(&"intensity", intensity)


## Fresnel atmosphere shell (additive) around a planet of radius r.
static func atmosphere(parent: Node, r: float, pos: Vector3, color: Color, power: float = 3.0, strength: float = 1.5) -> MeshInstance3D:
	var m := ShaderMaterial.new()
	m.shader = RIM_SHADER
	m.set_shader_parameter(&"rim_color", color)
	m.set_shader_parameter(&"rim_power", power)
	m.set_shader_parameter(&"strength", strength)
	var mi := sphere(parent, r, pos, m, 64)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## Smoke material for particles (unshaded billboard puffs).
static func smoke_material(lit: Color, shade: Color, opacity: float = 1.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SMOKE_SHADER
	m.set_shader_parameter(&"noise_tex", noise())
	m.set_shader_parameter(&"lit_color", lit)
	m.set_shader_parameter(&"shade_color", shade)
	m.set_shader_parameter(&"opacity", opacity)
	return m


## GPUParticles3D smoke emitter. cfg keys (all optional): amount, lifetime,
## box (Vector3 extents), sphere (radius), dir (Vector3), spread (deg),
## vel (Vector2 min/max), damping (Vector2), gravity (Vector3), scale (Vector2),
## grow (start fraction of size), aabb (AABB), explosiveness, preprocess,
## local (bool), fade_in (life fraction), alpha (peak alpha), color (Color).
static func smoke_emitter(parent: Node, material: ShaderMaterial, cfg: Dictionary) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = int(cfg.get("amount", 60))
	p.lifetime = float(cfg.get("lifetime", 5.0))
	p.explosiveness = float(cfg.get("explosiveness", 0.0))
	p.randomness = 0.3
	p.preprocess = float(cfg.get("preprocess", 0.0))
	p.local_coords = bool(cfg.get("local", false))
	p.draw_order = GPUParticles3D.DRAW_ORDER_VIEW_DEPTH
	p.visibility_aabb = cfg.get("aabb", AABB(Vector3(-80, -20, -80), Vector3(160, 120, 160)))
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm := ParticleProcessMaterial.new()
	if cfg.has("sphere"):
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		pm.emission_sphere_radius = float(cfg["sphere"])
	else:
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		pm.emission_box_extents = cfg.get("box", Vector3.ONE)
	pm.direction = cfg.get("dir", Vector3.UP)
	pm.spread = float(cfg.get("spread", 25.0))
	var vel: Vector2 = cfg.get("vel", Vector2(2.0, 5.0))
	pm.initial_velocity_min = vel.x
	pm.initial_velocity_max = vel.y
	var damp: Vector2 = cfg.get("damping", Vector2(0.5, 1.5))
	pm.damping_min = damp.x
	pm.damping_max = damp.y
	pm.gravity = cfg.get("gravity", Vector3(0, 0.6, 0))
	var sc: Vector2 = cfg.get("scale", Vector2(3.0, 6.0))
	pm.scale_min = sc.x
	pm.scale_max = sc.y
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.angular_velocity_min = -12.0
	pm.angular_velocity_max = 12.0
	pm.anim_offset_min = 0.0
	pm.anim_offset_max = 1.0
	var grow := Curve.new()
	grow.add_point(Vector2(0.0, float(cfg.get("grow", 0.35))))
	grow.add_point(Vector2(0.35, 0.8))
	grow.add_point(Vector2(1.0, 1.0))
	var gt := CurveTexture.new()
	gt.curve = grow
	pm.scale_curve = gt
	var col: Color = cfg.get("color", Color.WHITE)
	var peak := float(cfg.get("alpha", 0.9))
	var fade_in := float(cfg.get("fade_in", 0.06))
	var g := Gradient.new()
	g.set_color(0, Color(col.r, col.g, col.b, 0.0))
	g.set_color(1, Color(col.r, col.g, col.b, 0.0))
	g.add_point(fade_in, Color(col.r, col.g, col.b, peak))
	g.add_point(0.55, Color(col.r, col.g, col.b, peak * 0.75))
	var ramp := GradientTexture1D.new()
	ramp.gradient = g
	pm.color_ramp = ramp
	p.process_material = pm
	var q := QuadMesh.new()
	q.material = material
	p.draw_pass_1 = q
	p.add_to_group(&"quality_particles")
	parent.add_child(p)
	return p


static func seg(t: float, t0: float, t1: float) -> float:
	return clampf((t - t0) / (t1 - t0), 0.0, 1.0)


static func smooth(x: float) -> float:
	x = clampf(x, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)


static func smoother(x: float) -> float:
	x = clampf(x, 0.0, 1.0)
	return x * x * x * (x * (x * 6.0 - 15.0) + 10.0)


static func ease_out(x: float, p: float = 2.0) -> float:
	return 1.0 - pow(1.0 - clampf(x, 0.0, 1.0), p)


static func ease_in(x: float, p: float = 2.0) -> float:
	return pow(clampf(x, 0.0, 1.0), p)


## Camera transform at `from` looking at `at`, with roll (degrees).
static func look(from: Vector3, at: Vector3, roll_deg: float = 0.0) -> Transform3D:
	var dir := at - from
	if dir.length_squared() < 1e-8:
		dir = Vector3.FORWARD
	var up := Vector3.UP if absf(dir.normalized().y) < 0.985 else Vector3.BACK
	var b := Basis.looking_at(dir, up)
	if roll_deg != 0.0:
		b = b * Basis(Vector3.BACK, deg_to_rad(roll_deg))
	return Transform3D(b, from)


static func lerp_xform(a: Transform3D, b: Transform3D, k: float) -> Transform3D:
	return a.interpolate_with(b, clampf(k, 0.0, 1.0))


## Cached SystemFont (Cyrillic-capable families first; Android maps
## "sans-serif" to Roboto). Optional letter spacing via FontVariation.
static func font(weight: int = 600, spacing: int = 0) -> Font:
	var key := "%d_%d" % [weight, spacing]
	if _fonts.has(key):
		return _fonts[key]
	var sf := SystemFont.new()
	sf.font_names = FONT_NAMES
	sf.font_weight = weight
	sf.allow_system_fallback = true
	var f: Font = sf
	if spacing != 0:
		var fv := FontVariation.new()
		fv.base_font = sf
		fv.spacing_glyph = spacing
		f = fv
	_fonts[key] = f
	return f


static func label(parent: Node, text: String, size: int, f: Font, color: Color = Color.WHITE, outline: int = 0, outline_color: Color = Color(0, 0, 0, 0.8)) -> Label:
	var l := Label.new()
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_override(&"font", f)
	l.add_theme_font_size_override(&"font_size", size)
	l.add_theme_color_override(&"font_color", color)
	if outline > 0:
		l.add_theme_constant_override(&"outline_size", outline)
		l.add_theme_color_override(&"font_outline_color", outline_color)
	parent.add_child(l)
	return l
