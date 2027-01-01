extends NavigationRegion3D

const Archive = preload("res://game/maps/parish/archive.gd")
const Scenery = preload("res://game/maps/parish/scenery.gd")
const INSTALL_MESSAGE := "Undead Parish needs Dark Souls Prepare to Die Edition. Choose its folder in Settings or set DHGP2_DARK_SOULS."
const PLAYER_SPAWNS := [
	Vector3(7, 16.9, -5), Vector3(9, 16.9, -10),
	Vector3(16, 23.98, -23), Vector3(10.75, 27.8, -61),
	Vector3(10.75, 30.22, -122), Vector3(29, 27.5, -113),
	Vector3(70, 22.3, -107.5), Vector3(88, 15.88, -109),
]

# Face the nearest approach to the church on entry.
const SPAWN_YAWS := [0.0, 0.0, 0.0, 0.0, PI, 2.1, PI * 0.5, PI]

static var configured_path := ""


static func available() -> bool:
	return not Archive.find_install(configured_path).is_empty()


func prepare(render: bool, authoritative: bool) -> bool:
	var archive := Archive.new()
	if not archive.open(Archive.find_install(configured_path)):
		return false
	var faces := archive.collision_faces()
	if faces.is_empty():
		return false
	var wood: StandardMaterial3D
	if render:
		if not Scenery.new().build(archive, $Architecture):
			return false
		wood = StandardMaterial3D.new()
		wood.albedo_texture = archive.texture("m10_01_wood_01")
		wood.uv1_triplanar = true
		wood.uv1_world_triplanar = true
		wood.uv1_scale = Vector3.ONE * 0.4
		wood.roughness = 0.93
	_smooth_stairs(faces)
	_roof_stair(faces, wood)
	# Close routes out of the playable compound at the Burg and forest.
	_box(faces, wood, Vector3(7.5, 18.5, 0), Vector3(16, 6, 0.3))
	_box(faces, wood, Vector3(88, 7, -96), Vector3(5, 5, 0.3))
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
		var source := NavigationMeshSourceGeometryData3D.new()
		source.add_faces(faces, Transform3D.IDENTITY)
		# Leave turning room around the pillar at the first rampart stair.
		# A larger agent radius here would also close the workshop stairs.
		source.add_projected_obstruction(PackedVector3Array([
			Vector3(12, 0, -9.67), Vector3(12.84, 0, -9.67),
			Vector3(12.84, 0, -8.55), Vector3(12, 0, -8.55),
		]), 15.9, 2.5, false)
		var nav := NavigationMesh.new()
		nav.cell_size = 0.125
		nav.cell_height = 0.0625
		nav.agent_height = 1.75
		nav.agent_radius = 0.5
		nav.agent_max_climb = 0.5
		nav.agent_max_slope = 45.0
		NavigationServer3D.bake_from_source_geometry_data(nav, source)
		if not _keep_connected_floor(nav, $SpawnerController/EnemySpawns/Nave.position):
			return false
		navigation_mesh = nav
	return true


# Recast also finds walkable triangles on parapets, sealed rooms and terrain
# below the compound. A nearest-point query can land on one of these islands
# even when the player is on the adjacent stairs. Keep only the component
# reached from the nave over shared edges, never just a shared corner or XZ.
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


static func _smooth_stairs(faces: PackedVector3Array) -> void:
	# The original narrow, bevelled risers can catch the box hull. Cover
	# the stair noses with the same walkable planes on all endpoints.
	_ramp(faces, Vector3(19.25, 28.22, -107.5), Vector3(17.6, 28.51, -107.5), 4.5)
	_ramp(faces, Vector3(29.53, 26.6, -94.16), Vector3(35.91, 29.55, -94.16), 2.61)
	_ramp(faces, Vector3(51.1, 21.4, -107.5), Vector3(42.25, 26.66, -107.5), 2.22)
	_ramp(faces, Vector3(80.98, 21.4, -107.5), Vector3(82.06, 22.05, -107.5), 2.2)
	_ramp(faces, Vector3(92.24, 5.41, -104.8), Vector3(92.24, 8.46, -110.22), 1.95)
	_ramp(faces, Vector3(91.98, 8.37, -110.65), Vector3(85.54, 12.04, -110.65), 1.9)
	_ramp(faces, Vector3(85, 11.98, -110.45), Vector3(85, 15.03, -105.08), 1.98)
	_ramp(faces, Vector3(92.24, 14.98, -105.58), Vector3(92.24, 16.27, -103.22), 1.95)
	_ramp(faces, Vector3(91.96, 16.19, -102.85), Vector3(86.23, 19.48, -102.85), 1.95)
	_ramp(faces, Vector3(85.86, 19.4, -112.28), Vector3(87.5, 20.35, -112.28), 1.92)
	_ramp(faces, Vector3(87.5, 20.35, -112.28), Vector3(90.19, 22.03, -112.28), 1.92)


# The original tower uses ladders. Give the CPM hull and pursuing mobs a
# continuous route to the roof via a switchback along the east wall.
func _roof_stair(faces: PackedVector3Array, wood: Material) -> void:
	_flight(faces, wood, Vector3(25, 26.6, -98), Vector3(25, 36.95, -82))
	_box(faces, wood, Vector3(23.25, 36.81, -80.5), Vector3(6.5, 0.28, 3.1))
	_flight(faces, wood, Vector3(21.5, 36.95, -82), Vector3(21.5, 47.3, -98))
	_box(faces, wood, Vector3(19.5, 47.16, -99.5), Vector3(7, 0.28, 3.1))
	if wood:
		for x in [20.25, 22.75, 26.25]:
			for z in [-79.3, -81.8, -89.8, -97.8]:
				var rise := maxf(0, -z - 82) * 10.35 / 16.0
				var top := 36.95 + (rise if x < 24 else -rise)
				_timber(wood, Vector3(x, (top + 10) * 0.5, z), Vector3(0.22, top - 10, 0.22))


static func _ramp(faces: PackedVector3Array, start: Vector3, end: Vector3, width: float) -> void:
	var side := (end - start).cross(Vector3.UP).normalized() * width * 0.5
	faces.append_array(PackedVector3Array([
		start - side, end + side, start + side,
		end + side, start - side, end - side,
	]))


func _flight(faces: PackedVector3Array, wood: Material, start: Vector3, end: Vector3) -> void:
	var run := end - start
	var slope := -atan(run.y / run.z)
	var center := (start + end) * 0.5
	_box(faces, null, center - Vector3.UP * 0.15, Vector3(3, 0.25, run.length() + 0.1), slope)
	if wood:
		for i in 48:
			var at := start.lerp(end, (i + 0.5) / 48.0)
			_timber(wood, at, Vector3(3, 0.18, 0.36))
		for side in [-1, 1]:
			_timber(wood, center + Vector3(side * 1.32, -0.23, 0), Vector3(0.22, 0.38, run.length()), slope)


func _box(faces: PackedVector3Array, wood: Material, center: Vector3, size: Vector3, angle := 0.0) -> void:
	var box := BoxMesh.new()
	box.size = size
	faces.append_array(Transform3D(Basis(Vector3.RIGHT, angle), center) * box.get_faces())
	if wood:
		_timber(wood, center, size, angle)


func _timber(wood: Material, center: Vector3, size: Vector3, angle := 0.0) -> void:
	var box := BoxMesh.new()
	box.size = size
	var timber := MeshInstance3D.new()
	timber.mesh = box
	timber.material_override = wood
	timber.transform = Transform3D(Basis(Vector3.RIGHT, angle), center)
	$Architecture.add_child(timber)
