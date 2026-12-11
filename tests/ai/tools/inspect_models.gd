extends SceneTree
## Dev tool: prints node trees, meshes (surfaces, LODs, tris), materials of the user models.
## Run: godot --headless --path . -s res://tests/ai/tools/inspect_models.gd


func _init() -> void:
	for path: String in [ModelUtil.KEY, ModelUtil.ROCKET, ModelUtil.EARTH, ModelUtil.JUPITER]:
		print("=== ", path)
		var w := ModelUtil.instance_model(path, 1.0)
		print("fitted size (target 1.0): ", w.get_meta(&"model_aabb_size"))
		_dump(w, 0)
		w.free()
	quit()


func _dump(n: Node, depth: int) -> void:
	var pad := "  ".repeat(depth)
	var line := pad + n.name + " <" + n.get_class() + ">"
	if n is Node3D:
		var n3 := n as Node3D
		line += " pos=" + str(n3.position.snapped(Vector3.ONE * 0.001)) + " rot=" + str(n3.rotation_degrees.snapped(Vector3.ONE * 0.1)) + " scl=" + str(n3.scale.snapped(Vector3.ONE * 0.001))
	print(line)
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		var m := mi.mesh
		if m:
			print(pad, "  mesh ", m.get_class(), " aabb=", m.get_aabb(), " surfaces=", m.get_surface_count())
			for s in m.get_surface_count():
				var tris := 0
				if m is ArrayMesh:
					var am := m as ArrayMesh
					var arr := am.surface_get_arrays(s)
					var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
					tris = idx.size() / 3 if idx.size() > 0 else (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
				var mat := mi.get_active_material(s)
				var mdesc := "null"
				if mat is StandardMaterial3D:
					var sm := mat as StandardMaterial3D
					mdesc = "Std name=%s albedo=%s tex=%s emis=%s(%s tex=%s) transp=%d metal=%.2f rough=%.2f cull=%d" % [sm.resource_name, sm.albedo_color, sm.albedo_texture != null, sm.emission_enabled, sm.emission, sm.emission_texture != null, sm.transparency, sm.metallic, sm.roughness, sm.cull_mode]
				elif mat:
					mdesc = mat.get_class()
				print(pad, "   s", s, " tris=", tris, " mat=", mdesc)
	for c in n.get_children():
		_dump(c, depth + 1)
