extends SceneTree
## Build a Godot scene from the placements extracted by the Carnival installer.

const SOURCE := "res://Assets/Synty/PolygonHorrorCarnival/"
const GROUND_SHADER := preload("res://locations/synty_demos/carnival_ground.gdshader")
const CELL_SIZE := 16.0
const BUILD_SUPPORT_LAYER := 1 << 4
const REFLECT_X := Transform3D(Vector3.LEFT, Vector3.UP, Vector3.BACK, Vector3.ZERO)

var level := Node3D.new()
var manifest: Dictionary
var files := {}
var materials := {}
var textures := {}
var collision_faces := {}
var support_faces := {}
var missing_meshes: Array[String] = []


func _initialize() -> void:
	call_deferred("_build")


func _build() -> void:
	var layout: Variant = JSON.parse_string(FileAccess.get_file_as_string(SOURCE + "layout.json"))
	if not layout is Dictionary:
		printerr("Run the Horror Carnival installer to prepare the map inputs.")
		level.free()
		quit(1)
		return
	manifest = layout
	level.name = "HorrorCarnivalDemo"
	var scenery := Node3D.new()
	scenery.name = "OriginalPlacements"
	_add(level, scenery)
	var loose_batches: Array[Dictionary] = []
	var placements := 0
	for entry: Dictionary in manifest.models:
		var parts := _pieces(entry)
		if parts.is_empty():
			missing_meshes.append(entry.model)
			continue
		for piece: Dictionary in parts:
			var mesh := _material_mesh(piece.mesh, piece.name, entry)
			var cells := {}
			var support_range := _support_range(entry.model)
			for chain: Array in entry.transforms:
				var placement: Transform3D = _placement(chain) * piece.transform
				var cell := _cell(placement.origin)
				var group: Array = cells.get_or_add(cell, [])
				group.append(placement)
				if _is_solid(entry.model):
					_add_faces(collision_faces, mesh, placement, cell)
				elif _supports_loose_props(entry.model):
					_add_faces(support_faces, mesh, placement, cell)
			for cell: Vector2i in cells:
				if support_range > 0.0:
					loose_batches.append({
						"model": entry.model, "mesh": mesh, "placements": cells[cell],
						"range": support_range,
					})
				else:
					_add_batch(scenery, entry.model, mesh, cells[cell])
		placements += entry.transforms.size()

	var rides := Node3D.new()
	rides.name = "Rides"
	_add(level, rides)
	for entry: Dictionary in manifest.rides:
		var ride := Node3D.new()
		ride.name = entry.model
		ride.transform = _placement(entry.transform)
		_add(rides, ride)
		var parts: Array = _file_pieces(entry.file)
		if parts.is_empty():
			missing_meshes.append(entry.model)
		for piece: Dictionary in parts:
			var instance := MeshInstance3D.new()
			instance.name = piece.name
			instance.mesh = _material_mesh(piece.mesh, piece.name, entry)
			instance.transform = piece.transform
			_add(ride, instance)
			if piece.name == entry.model or "Platform" in piece.name or "woodFloor" in piece.name:
				var placement := ride.transform * instance.transform
				_add_faces(collision_faces, instance.mesh, placement, _cell(placement.origin))
	var body := _collision_body(collision_faces, 1)
	body.name = "WalkableScenery"
	_add(level, body)
	for shape in body.get_children():
		shape.owner = level
	var temporary_support := _collision_body(support_faces, BUILD_SUPPORT_LAYER)
	level.add_child(temporary_support)
	root.add_child(level)
	await physics_frame
	await physics_frame
	var adjustment_count := _place_loose_props(scenery, loose_batches)
	temporary_support.free()
	_add_lighting()
	if not missing_meshes.is_empty():
		print("Imported FBXs without usable meshes: ", ", ".join(missing_meshes))

	var scene := PackedScene.new()
	var status := scene.pack(level)
	if status == OK:
		status = ResourceSaver.save(scene, SOURCE + "Demo.scn", ResourceSaver.FLAG_COMPRESS)
	level.free()
	if status == OK:
		print("Horror Carnival: ", placements, " scenery placements, ", manifest.rides.size(), " ride and clown placements.")
		print("Adjusted ", adjustment_count, " loose props to sit on a nearby surface.")
	else:
		printerr("Could not save the Horror Carnival demo. ", error_string(status))
	quit(int(status != OK))


func _add(parent: Node, child: Node) -> void:
	parent.add_child(child, true)
	child.owner = level


func _vector(values: Array) -> Vector3:
	return Vector3(values[0], values[2], values[1])


func _placement(chain: Array) -> Transform3D:
	var result := Transform3D.IDENTITY
	for transform: Array in chain:
		var angles: Array = transform[1]
		var rotation := Basis(Vector3.UP, -deg_to_rad(angles[1])) \
			* Basis(Vector3.BACK, deg_to_rad(angles[0])) * Basis(Vector3.RIGHT, deg_to_rad(angles[2]))
		result *= Transform3D(rotation * Basis.from_scale(_vector(transform[2])), _vector(transform[0]) * 0.01)
	return result


func _cell(point: Vector3) -> Vector2i:
	return Vector2i(floori(point.x / CELL_SIZE), floori(point.z / CELL_SIZE))


func _file_pieces(filename: String) -> Array:
	if files.has(filename):
		return files[filename]
	var packed := load(SOURCE + "Models/" + filename) as PackedScene
	var scene := packed.instantiate()
	var pieces := []
	var children := scene.find_children("*", "MeshInstance3D", true, false)
	if scene is MeshInstance3D:
		children.push_front(scene)
	for child: MeshInstance3D in children:
		var child_name := String(child.name)
		if child.mesh == null or "collision" in child_name.to_lower() or child_name.begins_with("UCX_"):
			continue
		var mesh_name := child.mesh.resource_name
		var transform := child.transform
		var parent := child.get_parent() as Node3D
		while parent:
			transform = parent.transform * transform
			parent = parent.get_parent() as Node3D
		pieces.append({
			"name": mesh_name if not mesh_name.is_empty() else child_name,
			"mesh": child.mesh, "transform": transform,
		})
	scene.free()
	files[filename] = pieces
	return pieces


func _pieces(entry: Dictionary) -> Array:
	var pieces := _file_pieces(entry.file)
	var key: String = entry.model.to_lower()
	for suffix in ["", "_lod0"]:
		for piece: Dictionary in pieces:
			if piece.name.to_lower() == key + suffix:
				var selected := piece.duplicate()
				# The map carries the split component's position. The combined FBX
				# translation belongs to the authoring assembly.
				selected.transform = Transform3D.IDENTITY
				return [selected]
	if entry.file.get_basename().to_lower() == key:
		return pieces
	return []


func _material_mesh(source: Mesh, name: String, entry: Dictionary) -> Mesh:
	var mesh := source.duplicate() as Mesh
	var model: String = entry.model
	if model.begins_with("SM_Env_Ground_") or model.begins_with("SM_Env_Road_"):
		var turf := 0.0
		if model.begins_with("SM_Env_Ground_Grass"):
			turf = 0.98
		elif model.begins_with("SM_Env_Ground_Hill"):
			turf = 0.78
		for index in mesh.get_surface_count():
			mesh.surface_set_material(index, _ground_material(turf))
		return mesh
	var slots: Array = manifest.slots.get(name.to_lower(), manifest.slots.get(entry.model.to_lower(), []))
	var overrides: Array = entry.get("overrides", [])
	for index in mesh.get_surface_count():
		var slot: Dictionary = slots[mini(index, slots.size() - 1)] if not slots.is_empty() else {}
		var albedo: String = slot.get("Albedo", manifest.atlas)
		if index < overrides.size() and not overrides[index].is_empty() and overrides[index] in manifest.textures:
			albedo = overrides[index]
		var emission: String = slot.get("Emission", "")
		if albedo == "Decal_Diffuse_01.tga":
			emission = "Decal_Emission_01.png"
		var alpha := albedo.ends_with(".tga") or "Decal" in name or "Background_Card" in name
		var key := [albedo, emission, alpha]
		if not materials.has(key):
			var material := StandardMaterial3D.new()
			material.albedo_texture = _texture(albedo)
			material.roughness = 0.88
			if alpha:
				material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
				material.alpha_scissor_threshold = 0.25
				material.cull_mode = BaseMaterial3D.CULL_DISABLED
			var glow := _texture(emission)
			if glow:
				material.emission_enabled = true
				material.emission_texture = glow
				material.emission = Color.BLACK
				material.emission_energy_multiplier = 0.7
			materials[key] = material
		mesh.surface_set_material(index, materials[key])
	return mesh


func _ground_material(turf: float) -> ShaderMaterial:
	if not materials.has(turf):
		var material := ShaderMaterial.new()
		material.shader = GROUND_SHADER
		material.set_shader_parameter("turf_coverage", turf)
		material.set_shader_parameter("atlas", _texture(manifest.atlas))
		material.set_shader_parameter("soil", _texture("Generic_Dirt.png"))
		material.set_shader_parameter("turf", _texture("Generic_Grass.png"))
		material.set_shader_parameter("soil_normal", _texture("Generic_Normals_01.png"))
		material.set_shader_parameter("turf_normal", _texture("Generic_Grass_Normals.png"))
		materials[turf] = material
	return materials[turf]


func _texture(filename: String) -> Texture2D:
	if filename not in textures and filename in manifest.textures:
		textures[filename] = load(SOURCE + "textures/" + manifest.textures[filename])
	return textures.get(filename)


func _add_batch(parent: Node3D, model: String, mesh: Mesh, placements: Array) -> void:
	var normal: Array[Transform3D] = []
	var reflected: Array[Transform3D] = []
	for placement: Transform3D in placements:
		if placement.basis.determinant() < 0.0:
			reflected.append(REFLECT_X * placement)
		else:
			normal.append(placement)
	if not normal.is_empty():
		_add_instances(parent, model, mesh, normal, Transform3D.IDENTITY)
	if not reflected.is_empty():
		# The renderer selects face winding once for a MultiMesh. Put the reflection
		# on the parent transform so the reflected instances get the correct winding.
		_add_instances(parent, model, mesh, reflected, REFLECT_X)


func _add_instances(parent: Node3D, model: String, mesh: Mesh, placements: Array[Transform3D],
		group_transform: Transform3D) -> void:
	var instance: GeometryInstance3D
	if placements.size() == 1:
		var single := MeshInstance3D.new()
		single.mesh = mesh
		single.transform = group_transform * placements[0]
		instance = single
	else:
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.mesh = mesh
		batch.instance_count = placements.size()
		# Store all rows together. The headless renderer does not retain the
		# per-instance setters in the buffer that ResourceSaver writes.
		var buffer := PackedFloat32Array()
		for placement in placements:
			var basis := placement.basis
			var origin := placement.origin
			buffer.append_array([
				basis.x.x, basis.y.x, basis.z.x, origin.x,
				basis.x.y, basis.y.y, basis.z.y, origin.y,
				basis.x.z, basis.y.z, basis.z.z, origin.z,
			])
		batch.buffer = buffer
		var group := MultiMeshInstance3D.new()
		group.multimesh = batch
		group.transform = group_transform
		instance = group
	instance.name = model
	if model.begins_with("SM_Env_Grass") or "Background_Card" in model or "Decal" in model:
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_add(parent, instance)


func _is_solid(model: String) -> bool:
	return model.begins_with("SM_Bld_") or model.begins_with("SM_Veh_") \
		or model.begins_with("SM_Env_Ground_") or model.begins_with("SM_Env_Road_") \
		or model.begins_with("SM_Prop_Barricade") or model.begins_with("SM_Prop_Tent") \
		or "Entrance" in model or "Booth" in model or "Arena" in model \
		or model.begins_with("SM_Prop_Table") or model.begins_with("SM_Prop_Stall")


func _support_range(model: String) -> float:
	if model.begins_with("SM_Env_Plant_"):
		return 0.55
	for prefix in ["Rubbish_", "Papers_", "Pumpkin_", "Barrel_", "Bucket_", "Skull_", "Cup_", "Can_Toss_Can_"]:
		if model.begins_with("SM_Prop_" + prefix):
			return 0.95
	# Individual prizes can sit on a booth shelf. Leave pinned and hanging displays in place.
	if model.begins_with("SM_Prop_Plushie_") or model.begins_with("SM_Prop_Plushies_Grouped_"):
		return 0.32
	return 0.0


func _supports_loose_props(model: String) -> bool:
	for prefix in ["Hay_Bale_", "Box_", "Crate_", "Bench_", "Stand_", "Portaloo_01", "Trunk_", "Cart_"]:
		if model.begins_with("SM_Prop_" + prefix):
			return true
	return false


func _place_loose_props(scenery: Node3D, batches: Array[Dictionary]) -> int:
	var adjusted := 0
	var space := level.get_world_3d().direct_space_state
	for batch: Dictionary in batches:
		var mesh: Mesh = batch.mesh
		var bounds := mesh.get_aabb()
		var vertices := mesh.get_faces()
		var placements: Array[Transform3D] = []
		for placement: Transform3D in batch.placements:
			if vertices.is_empty():
				placements.append(placement)
				continue
			var center := placement * bounds.get_center()
			var bottom := INF
			for vertex in vertices:
				bottom = minf(bottom, (placement * vertex).y)
			var offset := (placement * bounds).size * 0.20
			var highest := -INF
			for sample: Vector3 in [Vector3.ZERO, Vector3(offset.x, 0, 0), Vector3(-offset.x, 0, 0),
				Vector3(0, 0, offset.z), Vector3(0, 0, -offset.z)]:
				var foot := Vector3(center.x, bottom, center.z) + sample
				var ray := PhysicsRayQueryParameters3D.create(foot + Vector3.UP * 0.035,
					foot - Vector3.UP * float(batch.range), 1 | BUILD_SUPPORT_LAYER)
				var hit := space.intersect_ray(ray)
				if not hit.is_empty() and hit.normal.y > 0.45:
					highest = maxf(highest, hit.position.y)
			if highest > -INF and bottom - highest > 0.035:
				placement.origin.y += highest - bottom + 0.008
				adjusted += 1
			placements.append(placement)
		_add_batch(scenery, batch.model, mesh, placements)
	return adjusted


func _add_faces(cells: Dictionary, mesh: Mesh, placement: Transform3D, cell: Vector2i) -> void:
	var faces: PackedVector3Array = cells.get(cell, PackedVector3Array())
	for point in mesh.get_faces():
		faces.append(placement * point)
	cells[cell] = faces


func _collision_body(cells: Dictionary, layer: int) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = layer
	body.collision_mask = 0
	for cell: Vector2i in cells:
		if cells[cell].is_empty():
			continue
		var polygon := ConcavePolygonShape3D.new()
		polygon.set_faces(cells[cell])
		polygon.backface_collision = true
		var shape := CollisionShape3D.new()
		shape.name = "Cell_%d_%d" % [cell.x, cell.y]
		shape.shape = polygon
		body.add_child(shape)
	return body


func _add_lighting() -> void:
	var settings := Environment.new()
	settings.background_mode = Environment.BG_COLOR
	settings.background_color = Color("#192137")
	settings.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	settings.ambient_light_color = Color("#adbbda")
	settings.ambient_light_energy = 0.55
	settings.fog_enabled = true
	settings.fog_light_color = Color("#192137")
	settings.fog_density = 0.014
	var environment := WorldEnvironment.new()
	environment.name = "WorldEnvironment"
	environment.environment = settings
	_add(level, environment)

	var moon := DirectionalLight3D.new()
	moon.name = "Moon"
	moon.rotation_degrees = Vector3(-48, -30, 0)
	moon.light_color = Color("#b6c5ff")
	moon.light_energy = 0.6
	moon.shadow_enabled = true
	moon.shadow_bias = 0.04
	moon.shadow_normal_bias = 0.65
	moon.directional_shadow_max_distance = 80
	_add(level, moon)

	var lights := Node3D.new()
	lights.name = "CarnivalLights"
	_add(level, lights)
	for entry: Dictionary in manifest.lights:
		var lamp := OmniLight3D.new()
		lamp.position = _placement(entry.transform).origin
		lamp.light_color = Color8(entry.color[0], entry.color[1], entry.color[2])
		lamp.light_energy = clampf(entry.intensity, 0.2, 3.0)
		lamp.omni_range = clampf(entry.radius * 0.01, 1.0, 16.0)
		_add(lights, lamp)
