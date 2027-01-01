@abstract
extends NavigationRegion3D
## Runtime arenas build identical world collision on every endpoint and
## bake the connected navigation surface only on the authority.

@abstract func prepare(render: bool, authoritative: bool) -> bool


static func navigation_settings(radius: float) -> NavigationMesh:
	var nav := NavigationMesh.new()
	nav.cell_size = 0.125
	nav.cell_height = 0.0625
	nav.agent_height = 1.75
	nav.agent_radius = radius
	nav.agent_max_climb = 0.5
	nav.agent_max_slope = 45.0
	return nav


func build_world(faces: PackedVector3Array, authoritative: bool, anchor: Vector3, nav: NavigationMesh,
		source := NavigationMeshSourceGeometryData3D.new()) -> bool:
	var body := StaticBody3D.new()
	body.name = "Masonry"
	body.collision_mask = 0
	var collider := CollisionShape3D.new()
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	collider.shape = shape
	body.add_child(collider)
	add_child(body)
	if authoritative:
		source.add_faces(faces, Transform3D.IDENTITY)
		NavigationServer3D.bake_from_source_geometry_data(nav, source)
		if not _keep_connected_floor(nav, anchor):
			return false
		navigation_mesh = nav
	return true


# Recast also finds walkable surfaces on roofs and in sealed spaces.
# Keep the component reached from the anchor over shared edges, never just
# a shared corner or an overlap in the horizontal plane.
static func _keep_connected_floor(nav: NavigationMesh, anchor: Vector3) -> bool:
	var vertices := nav.vertices
	var triangles: Array[PackedInt32Array] = []
	var neighbors: Array[Array] = []
	var edges: Dictionary[Vector2i, int] = {}
	var seed_index := -1
	for i in nav.get_polygon_count():
		var tri := nav.get_polygon(i)
		triangles.append(tri)
		neighbors.append([])
		if seed_index < 0 and Geometry3D.segment_intersects_triangle(anchor + Vector3.UP * 0.5,
				anchor - Vector3.UP * 0.5, vertices[tri[0]], vertices[tri[1]], vertices[tri[2]]) != null:
			seed_index = i
		for j in tri.size():
			var a := tri[j - 1]
			var b := tri[j]
			var edge := Vector2i(mini(a, b), maxi(a, b))
			if edges.has(edge):
				var other := edges[edge]
				neighbors[i].append(other)
				neighbors[other].append(i)
			else:
				edges[edge] = i
	if seed_index < 0:
		return false

	var connected := PackedByteArray()
	connected.resize(triangles.size())
	connected[seed_index] = 1
	var pending: Array[int] = [seed_index]
	while not pending.is_empty():
		var current: int = pending.pop_back()
		for next: int in neighbors[current]:
			if not connected[next]:
				connected[next] = 1
				pending.append(next)
	nav.clear_polygons()
	for i in triangles.size():
		if connected[i]:
			nav.add_polygon(triangles[i])
	return true
