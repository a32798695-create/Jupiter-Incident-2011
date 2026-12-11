class_name GPHighlight
extends RefCounted
## Focus highlight: a cheap additive fresnel rim (material_overlay) on every
## MeshInstance3D below a node, faded in/out. One shared shader for all items.

const SHADER_CODE := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled, fog_disabled;
uniform vec4 rim_color : source_color = vec4(0.35, 0.85, 1.0, 1.0);
uniform float intensity = 0.0;
void fragment() {
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.2);
	float pulse = 0.75 + 0.25 * sin(TIME * 5.0);
	ALBEDO = rim_color.rgb * (rim * 1.6 + 0.12) * intensity * pulse;
}
"""

static var _shader: Shader

var _root: Node3D
var _material: ShaderMaterial
var _meshes: Array[MeshInstance3D] = []
var _tween: Tween
var _value := 0.0


func _init(root: Node3D, color: Color = Color(0.35, 0.85, 1.0)) -> void:
	_root = root
	if _shader == null:
		_shader = Shader.new()
		_shader.code = SHADER_CODE
	_material = ShaderMaterial.new()
	_material.shader = _shader
	_material.set_shader_parameter(&"rim_color", color)
	_material.set_shader_parameter(&"intensity", 0.0)
	if _root:
		_meshes = ModelUtil.get_mesh_instances(_root)


func set_active(on: bool) -> void:
	if _root == null or not is_instance_valid(_root) or not _root.is_inside_tree():
		return
	if _tween and _tween.is_valid():
		_tween.kill()
	if on:
		for m in _meshes:
			if is_instance_valid(m):
				m.material_overlay = _material
	_tween = _root.create_tween()
	_tween.tween_method(_set_value, _value, 1.0 if on else 0.0, 0.18 if on else 0.25)
	if not on:
		_tween.tween_callback(_clear)


func _set_value(v: float) -> void:
	_value = v
	_material.set_shader_parameter(&"intensity", v)


func _clear() -> void:
	for m in _meshes:
		if is_instance_valid(m) and m.material_overlay == _material:
			m.material_overlay = null
