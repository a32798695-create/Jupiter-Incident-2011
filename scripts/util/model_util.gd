class_name ModelUtil
extends RefCounted
## ============================================================================
##  ModelUtil — helpers for imported models (OWNER: Lead Architect, shared).
##  The user's GLB files have arbitrary pivots/scales (e.g. rocket.glb sits at
##  ~(1, -167, -393)). Always wrap them with instance_model() to get a clean,
##  centred, real-size node.
## ============================================================================

const ROCKET := "res://assets/models/external/rocket.glb"
const JUPITER := "res://assets/models/external/jupiter.glb"
const EARTH := "res://assets/models/external/earth.glb"
const KEY := "res://assets/models/external/key.glb"

enum Align { CENTER, BOTTOM }


## Instantiates a model and returns a wrapper Node3D whose child model is
## re-centred (Align.CENTER: AABB centre at origin; Align.BOTTOM: AABB bottom
## centre at origin) and uniformly scaled so the longest AABB side equals
## target_size (<= 0 keeps the original scale).
static func instance_model(path: String, target_size: float = 0.0, align: int = Align.CENTER) -> Node3D:
	var wrapper := Node3D.new()
	wrapper.name = path.get_file().get_basename().to_pascal_case()
	var packed := load(path) as PackedScene
	if packed == null:
		push_error("ModelUtil: cannot load " + path)
		return wrapper
	var model := packed.instantiate() as Node3D
	wrapper.add_child(model)
	fit(wrapper, model, target_size, align)
	return wrapper


## Re-centres/scales `model` (a direct child of `wrapper`) — see instance_model().
static func fit(wrapper: Node3D, model: Node3D, target_size: float, align: int = Align.CENTER) -> void:
	model.transform = Transform3D.IDENTITY
	var aabb := get_merged_aabb(model)
	if aabb.size == Vector3.ZERO:
		return
	var s := 1.0
	if target_size > 0.0:
		s = target_size / maxf(aabb.size.x, maxf(aabb.size.y, aabb.size.z))
	var pivot := aabb.get_center()
	if align == Align.BOTTOM:
		pivot.y = aabb.position.y
	model.transform = Transform3D(Basis.from_scale(Vector3.ONE * s), -pivot * s)
	wrapper.set_meta(&"model_aabb_size", aabb.size * s)


## Merged AABB of every VisualInstance3D below `root`, expressed in `root`'s
## local space (works before the node enters the tree).
static func get_merged_aabb(root: Node3D) -> AABB:
	var result := AABB()
	var first := true
	for vi in _collect_visual_instances(root):
		var xf := _relative_transform(root, vi)
		var box: AABB = xf * vi.get_aabb()
		if first:
			result = box
			first = false
		else:
			result = result.merge(box)
	return result


static func set_layers_recursive(node: Node, layers: int) -> void:
	if node is VisualInstance3D:
		(node as VisualInstance3D).layers = layers
	for c in node.get_children():
		set_layers_recursive(c, layers)


static func set_cast_shadows_recursive(node: Node, setting: GeometryInstance3D.ShadowCastingSetting) -> void:
	if node is GeometryInstance3D:
		(node as GeometryInstance3D).cast_shadow = setting
	for c in node.get_children():
		set_cast_shadows_recursive(c, setting)


## Returns every MeshInstance3D below node (inclusive).
static func get_mesh_instances(node: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if node is MeshInstance3D:
		out.append(node)
	for c in node.get_children():
		out.append_array(get_mesh_instances(c))
	return out


static func _collect_visual_instances(node: Node) -> Array[VisualInstance3D]:
	var out: Array[VisualInstance3D] = []
	if node is VisualInstance3D and not (node is Light3D) and not (node is GPUParticles3D):
		out.append(node)
	for c in node.get_children():
		out.append_array(_collect_visual_instances(c))
	return out


static func _relative_transform(root: Node3D, node: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var n: Node = node
	while n != null and n != root:
		if n is Node3D:
			xf = (n as Node3D).transform * xf
		n = n.get_parent()
	return xf
