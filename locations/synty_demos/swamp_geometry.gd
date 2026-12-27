extends RefCounted

const STRUCTURE_CELL_SIZE := 32.0


static func is_tree(model: String) -> bool:
	return model.begins_with("SM_Env_Tree_Dead") or (model.begins_with("SM_Env_Tree_")
		and not ("MOSS" in model.to_upper() or "Dead" in model))


static func has_structure_collision(model: String) -> bool:
	return model.begins_with("SM_Bld_") or "Jetty" in model or "Rock_Swamp" in model \
		or "Fence" in model or "Swamp_Log" in model or "Sewerpipe" in model


static func add_structure_faces(model: String, mesh: Mesh, placement: Transform3D,
		faces: PackedVector3Array) -> void:
	for point in mesh.get_faces():
		faces.append(placement * point)
	if model.begins_with("SM_Prop_Jetty_Stairs_01"):
		# Bridge the open risers so the motor can climb the original treads.
		var bottom_left := Vector3(-0.63, -0.24, -4.2)
		var bottom_right := Vector3(0.63, -0.24, -4.2)
		var top_left := Vector3(-0.63, 1.88, 0.04)
		var top_right := Vector3(0.63, 1.88, 0.04)
		for point: Vector3 in [bottom_left, bottom_right, top_left, bottom_right, top_right, top_left]:
			faces.append(placement * point)
