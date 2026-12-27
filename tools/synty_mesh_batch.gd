extends RefCounted


static func create(mesh: Mesh, placements: Array) -> MultiMesh:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = mesh
	batch.instance_count = placements.size()
	# The headless renderer does not persist per-instance setters in the saved buffer.
	var buffer := PackedFloat32Array()
	for placement: Transform3D in placements:
		var basis := placement.basis
		var origin := placement.origin
		buffer.append_array([
			basis.x.x, basis.y.x, basis.z.x, origin.x,
			basis.x.y, basis.y.y, basis.z.y, origin.y,
			basis.x.z, basis.y.z, basis.z.z, origin.z,
		])
	batch.buffer = buffer
	return batch
