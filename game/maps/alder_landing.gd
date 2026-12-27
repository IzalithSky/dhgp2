extends Node3D

const Compound = preload("res://game/maps/alder/compound.gd")
const Geometry = preload("res://locations/synty_demos/swamp_geometry.gd")
const MeshBatch = preload("res://tools/synty_mesh_batch.gd")
const SWAMP_SCENE := "res://Assets/Synty/PolygonSwampMarshland/Demo.scn"
const INSTALL_MESSAGE := "Install Swamp Marshland and the Alder Landing building pack to play this map."
const PLAYER_SPAWNS := [
	Vector3(-20, 1.31, -17), Vector3(-22.7, 1.33, -17),
	Vector3(-17.3, 1.27, -17), Vector3(-23, 1.32, -19.5),
	Vector3(28.0, 0.94, -16.7), Vector3(34.5, 1.48, -16.7),
	Vector3(-34.3, 3.07, 53.7), Vector3(-38.2, 3.39, 53.7),
]

var footprints: Array[PackedVector2Array] = []
var footprint_bounds: Array[Rect2] = []


static func available() -> bool:
	return ResourceLoader.exists(SWAMP_SCENE, "PackedScene") and ResourceLoader.exists(Compound.ART, "PackedScene")


func _ready() -> void:
	if not available():
		push_warning(INSTALL_MESSAGE)
		return
	for compound: Compound in get_children():
		var outline := compound.footprint()
		var bounds := Rect2(outline[0], Vector2.ZERO)
		for vertex: Vector2 in outline:
			bounds = bounds.expand(vertex)
		footprints.append(outline)
		footprint_bounds.append(bounds)
	var landscape := (load(SWAMP_SCENE) as PackedScene).instantiate() as Node3D
	_prepare_landscape(landscape)
	add_child(landscape)
	_lighting()


func _prepare_landscape(landscape: Node3D) -> void:
	var daylight := landscape.get_node_or_null("SwampDaylight")
	if daylight:
		daylight.free()
	var removed_trees := {}
	var retained_faces := {}
	for instance: GeometryInstance3D in landscape.get_node("PlacedModels").get_children():
		var model := String(instance.name)
		if model.begins_with("SM_Env_Water_Plane_") or model.begins_with("SM_Env_Background_"):
			continue
		var mesh: Mesh
		var placements: Array[Transform3D] = []
		if instance is MultiMeshInstance3D:
			mesh = instance.multimesh.mesh
			# MultiMesh instance getters are unavailable on Godot's headless renderer.
			var buffer: PackedFloat32Array = instance.multimesh.buffer
			for i in range(0, buffer.size(), 12):
				var axes := Basis(Vector3(buffer[i], buffer[i + 4], buffer[i + 8]),
					Vector3(buffer[i + 1], buffer[i + 5], buffer[i + 9]),
					Vector3(buffer[i + 2], buffer[i + 6], buffer[i + 10]))
				var origin := Vector3(buffer[i + 3], buffer[i + 7], buffer[i + 11])
				placements.append(Transform3D(axes, origin))
		else:
			mesh = instance.mesh
			placements.append(Transform3D.IDENTITY)
		var retained: Array[Transform3D] = []
		for placement: Transform3D in placements:
			var transform_in_map := instance.transform * placement
			if overlaps_compound(transform_in_map * mesh.get_aabb()):
				if Geometry.is_tree(model):
					removed_trees[Vector2(transform_in_map.origin.x, transform_in_map.origin.z)] = true
				continue
			retained.append(placement)
			if Geometry.has_structure_collision(model):
				var size := Geometry.STRUCTURE_CELL_SIZE
				var cell := Vector2i(floori(transform_in_map.origin.x / size), floori(transform_in_map.origin.z / size))
				var faces: PackedVector3Array = retained_faces.get(cell, PackedVector3Array())
				Geometry.add_structure_faces(model, mesh, transform_in_map, faces)
				retained_faces[cell] = faces
		if retained.is_empty():
			instance.free()
		elif retained.size() < placements.size():
			instance.multimesh = MeshBatch.create(mesh, retained)
	for node in landscape.get_children():
		if node is StaticBody3D and removed_trees.has(Vector2(node.position.x, node.position.z)):
			node.free()
	var structures := landscape.get_node("Structures")
	for collider in structures.get_children():
		collider.free()
	for faces: PackedVector3Array in retained_faces.values():
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(faces)
		shape.backface_collision = true
		var collider := CollisionShape3D.new()
		collider.shape = shape
		structures.add_child(collider)


func overlaps_compound(bounds: AABB) -> bool:
	var rect := Rect2(bounds.position.x, bounds.position.z, bounds.size.x, bounds.size.z).grow(0.20)
	var corners := PackedVector2Array([
		rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y),
	])
	for i in footprints.size():
		if footprint_bounds[i].intersects(rect) and not Geometry2D.intersect_polygons(footprints[i], corners).is_empty():
			return true
	return false


func _lighting() -> void:
	var sky := ProceduralSkyMaterial.new()
	sky.sky_top_color = Color("#182238")
	sky.sky_horizon_color = Color("#4a5455")
	sky.ground_bottom_color = Color("#182425")
	sky.ground_horizon_color = Color("#4a5455")
	var environment := Environment.new()
	environment.sky = Sky.new()
	environment.sky.sky_material = sky
	environment.background_mode = Environment.BG_SKY
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("#94aebf")
	environment.ambient_light_energy = 0.66
	environment.fog_enabled = true
	environment.fog_light_color = Color("#465c66")
	environment.fog_density = 0.008
	environment.fog_sky_affect = 0.60
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)
	var moon := DirectionalLight3D.new()
	moon.rotation_degrees = Vector3(-34, 126, 0)
	moon.light_color = Color("#a8c3ee")
	moon.light_energy = 0.63
	moon.shadow_enabled = true
	moon.shadow_bias = 0.08
	moon.shadow_normal_bias = 0.8
	moon.directional_shadow_max_distance = 88
	add_child(moon)
