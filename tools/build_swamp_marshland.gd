extends SceneTree
## Assemble the local Godot demo from the terrain and placement data extracted by the installer.

const SOURCE := "res://Assets/Synty/PolygonSwampMarshland/"
const TERRAIN_SHADER := preload("res://locations/synty_demos/swamp_terrain.gdshader")
const CANOPY_SHADER := preload("res://locations/synty_demos/swamp_canopy.gdshader")
const WATER_SHADER := preload("res://locations/synty_demos/swamp_water.gdshader")
# Base and mud use the remaining weight. Channels 0–3 live in COLOR,
# while 4–6 live in CUSTOM0 so the shader can blend all source layers.
const PAINT_CHANNELS := [-1, -1, 3, 0, 1, 4, 2, 5, 6]
const CELL_SIZE := 32.0

var level := Node3D.new()
var manifest: Dictionary
var textures: Dictionary
var materials: Dictionary
var models: Dictionary
var obstacle_faces: Dictionary


func _initialize() -> void:
	call_deferred("_build")


func _build() -> void:
	var layout := FileAccess.get_file_as_string(SOURCE + "layout.json")
	var parsed: Variant = JSON.parse_string(layout)
	var heights := FileAccess.open(SOURCE + "terrain.bin", FileAccess.READ)
	if not parsed is Dictionary or heights == null:
		printerr("Run the Swamp Marshland installer to prepare the map inputs.")
		quit(1)
		return

	manifest = parsed
	level.name = "SwampMarshlandDemo"
	_build_terrain(heights)
	if not _build_models():
		level.free()
		quit(1)
		return
	_build_obstacle_collision()
	var lighting := preload("res://locations/synty_demos/swamp_daylight.tscn").instantiate()
	_add(level, lighting)
	var scene := PackedScene.new()
	var status := scene.pack(level)
	if status == OK:
		status = ResourceSaver.save(scene, SOURCE + "Demo.scn", ResourceSaver.FLAG_COMPRESS)
	level.free()
	if status != OK:
		printerr("Could not save the Swamp Marshland demo. ", error_string(status))
	quit(int(status != OK))


func _add(parent: Node, child: Node) -> void:
	parent.add_child(child)
	child.owner = level


func _vector(values: Array) -> Vector3:
	return Vector3(values[0], values[2], values[1])


func _transform(values: Array) -> Transform3D:
	var angles: Array = values[1]
	var rotation := Basis(Vector3.UP, -deg_to_rad(angles[1])) \
		* Basis(Vector3.BACK, deg_to_rad(angles[0])) * Basis(Vector3.RIGHT, deg_to_rad(angles[2]))
	return Transform3D(rotation * Basis.from_scale(_vector(values[2])), _vector(values[0]) * 0.01)


func _texture(filename: String) -> Texture2D:
	if filename not in textures and filename in manifest.textures:
		textures[filename] = load(SOURCE + "textures/" + filename)
	return textures.get(filename)


func _build_terrain(heights: FileAccess) -> void:
	var data: Dictionary = manifest.terrain
	var transform := _transform(data.transform)
	var parent := Node3D.new()
	parent.name = "Landscape"
	parent.transform = transform.orthonormalized()
	_add(level, parent)
	var spacing := float(data.step) * transform.basis.x.length() * 0.01
	var height_scale := transform.basis.y.length() * 0.01 / 128.0
	var size := int(data.tile_size / data.step) + 1
	var material := ShaderMaterial.new()
	material.shader = TERRAIN_SHADER
	for parameter: String in manifest.terrain_textures:
		material.set_shader_parameter(parameter, _texture(manifest.terrain_textures[parameter]))
	material.set_shader_parameter("painted_detail", true)

	var indices := PackedInt32Array()
	for z in range(size - 1):
		for x in range(size - 1):
			var a := z * size + x
			indices.append_array([a, a + 1, a + size, a + 1, a + size + 1, a + size])

	for grid: Array in data.grid:
		var offset := Vector3(grid[0], 0, grid[1]) * transform.basis.x.length() * 0.01
		var vertices := PackedVector3Array()
		var normals := PackedVector3Array()
		var tangents := PackedFloat32Array()
		var uv := PackedVector2Array()
		var colors := PackedColorArray()
		var extra_paint := PackedByteArray()
		extra_paint.resize(size * size * 4)
		var collision := PackedFloat32Array()
		for z in range(size):
			for x in range(size):
				var height := (heights.get_16() - 32768) * height_scale
				vertices.append(Vector3(x * spacing, height, z * spacing) + offset)
				uv.append(Vector2(vertices[-1].x, vertices[-1].z))
				var channel: int = PAINT_CHANNELS[heights.get_8()]
				var color := Color(0, 0, 0, 0)
				if channel >= 4:
					extra_paint[(z * size + x) * 4 + channel - 4] = 255
				elif channel >= 0:
					color[channel] = 1.0
				colors.append(color)
				collision.append(height / spacing)
		for z in range(size):
			for x in range(size):
				var east := vertices[z * size + mini(x + 1, size - 1)] - vertices[z * size + maxi(x - 1, 0)]
				var south := vertices[mini(z + 1, size - 1) * size + x] - vertices[maxi(z - 1, 0) * size + x]
				normals.append(south.cross(east).normalized())
				var tangent := east.normalized()
				tangents.append_array([tangent.x, tangent.y, tangent.z, -1.0])

		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_TANGENT] = tangents
		arrays[Mesh.ARRAY_TEX_UV] = uv
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_CUSTOM0] = extra_paint
		arrays[Mesh.ARRAY_INDEX] = indices
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(0, material)
		var tile := MeshInstance3D.new()
		tile.name = "Tile_%d_%d" % [grid[0], grid[1]]
		tile.mesh = mesh
		tile.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_add(parent, tile)

		var shape := HeightMapShape3D.new()
		shape.map_width = size
		shape.map_depth = size
		shape.map_data = collision
		var body := StaticBody3D.new()
		body.name = "Ground"
		body.collision_mask = 0
		_add(tile, body)
		var surface := CollisionShape3D.new()
		surface.shape = shape
		surface.position = offset + Vector3(1, 0, 1) * spacing * (size - 1) * 0.5
		surface.scale = Vector3.ONE * spacing
		_add(body, surface)


func _build_models() -> bool:
	var props := Node3D.new()
	props.name = "PlacedModels"
	_add(level, props)
	for model: String in manifest.models:
		var entry: Dictionary = manifest.models[model]
		var mesh := _source_mesh(model, entry.file)
		if mesh == null:
			printerr("Could not find source mesh ", model, " in ", entry.file)
			return false
		var instances := {}
		for chain: Array in entry.transforms:
			var placement := Transform3D.IDENTITY
			for transform: Array in chain:
				placement *= _transform(transform)
			var cell := Vector2i(floori(placement.origin.x / CELL_SIZE),
				floori(placement.origin.z / CELL_SIZE)) if entry.transforms.size() > 6 else Vector2i.ZERO
			if not instances.has(cell):
				instances[cell] = []
			instances[cell].append(placement)
			_add_model_collision(model, mesh, placement, cell)
		for cell: Vector2i in instances:
			var name := model if instances.size() == 1 else "%s_%d_%d" % [model, cell.x, cell.y]
			_add_instances(props, name, model, mesh, instances[cell])
	return true


func _source_mesh(model: String, file: String) -> ArrayMesh:
	if not models.has(file):
		models[file] = load(SOURCE + "Models/" + file) as PackedScene
	var packed: PackedScene = models[file]
	if packed == null:
		return null
	var scene := packed.instantiate()
	var source: MeshInstance3D
	var meshes := scene.find_children("*", "MeshInstance3D", true, false)
	if scene is MeshInstance3D:
		meshes.push_front(scene)
	var candidates := [model.to_lower(), file.get_basename().to_lower()]
	for candidate: String in candidates:
		var lod := "_lod1" if _is_canopy(model) else "_lod0"
		for child: MeshInstance3D in meshes:
			var name := String(child.name).to_lower()
			if name == candidate + lod or name == candidate or (source == null and name == candidate + "_lod0"):
				source = child
		if source:
			break
	if source == null and meshes.size() == 1:
		source = meshes[0]
	var mesh: ArrayMesh
	if source:
		mesh = source.mesh.duplicate()
		var slots: Array = manifest.slots.get(String(source.name).to_lower(),
			manifest.slots.get(model.to_lower(), []))
		for surface in mesh.get_surface_count():
			var slot: Dictionary = slots[mini(surface, slots.size() - 1)] if not slots.is_empty() else {}
			mesh.surface_set_material(surface, _material(model, slot))
	scene.free()
	return mesh


func _is_canopy(model: String) -> bool:
	return model.begins_with("SM_Env_Tree_") and not ("MOSS" in model.to_upper() or "Dead" in model)


func _material(model: String, slot: Dictionary) -> Material:
	if model == "SM_Env_Water_Plane_01":
		var water := ShaderMaterial.new()
		water.shader = WATER_SHADER
		water.set_shader_parameter("ripples", _texture("WaterNormals_01.png"))
		return water
	var albedo: String = slot.get("Albedo", slot.get("_Leaf_Texture", "PolygonNatureBiomes_Swamp_Texture_02.png"))
	var bark: String = slot.get("_Trunk_Texture", "")
	var canopy := _is_canopy(model) and not bark.is_empty()
	var key := [albedo, bark, canopy]
	if materials.has(key):
		return materials[key]
	var material: Material
	if canopy:
		var shader := ShaderMaterial.new()
		shader.shader = CANOPY_SHADER
		shader.set_shader_parameter("leaves", _texture(albedo))
		shader.set_shader_parameter("bark", _texture(bark))
		material = shader
	else:
		var standard := StandardMaterial3D.new()
		standard.albedo_texture = _texture(albedo)
		standard.roughness = 0.92
		if albedo.ends_with(".tga") or slot.has("_Leaf_Texture"):
			standard.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			standard.alpha_scissor_threshold = 0.42
			standard.cull_mode = BaseMaterial3D.CULL_DISABLED
		material = standard
	materials[key] = material
	return material


func _add_instances(parent: Node3D, name: String, model: String, mesh: ArrayMesh, placements: Array) -> void:
	var instance: GeometryInstance3D
	if placements.size() == 1:
		var single := MeshInstance3D.new()
		single.mesh = mesh
		single.transform = placements[0]
		instance = single
	else:
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.mesh = mesh
		batch.instance_count = placements.size()
		for index in placements.size():
			batch.set_instance_transform(index, placements[index])
		var group := MultiMeshInstance3D.new()
		group.multimesh = batch
		instance = group
	if model.begins_with("SM_Env_Grass") or model.begins_with("SM_Env_MossMound") or "Swamp_Scum" in model:
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		instance.visibility_range_end = 72.0
	instance.name = name
	_add(parent, instance)


func _add_model_collision(model: String, mesh: ArrayMesh, placement: Transform3D, cell: Vector2i) -> void:
	if _is_canopy(model) or model.begins_with("SM_Env_Tree_Dead"):
		var body := StaticBody3D.new()
		body.name = "TreeTrunk"
		body.collision_mask = 0
		body.position = placement.origin + Vector3.UP * 0.75
		_add(level, body)
		var trunk := CylinderShape3D.new()
		trunk.height = 3.0
		trunk.radius = clampf(mesh.get_aabb().size.y * 0.026 * placement.basis.x.length(), 0.16, 0.85)
		var shape := CollisionShape3D.new()
		shape.shape = trunk
		_add(body, shape)
		return
	if not (model.begins_with("SM_Bld_") or "Jetty" in model or "Rock_Swamp" in model
		or "Fence" in model or "Swamp_Log" in model or "Sewerpipe" in model):
		return
	var faces: PackedVector3Array = obstacle_faces.get(cell, PackedVector3Array())
	for point in mesh.get_faces():
		faces.append(placement * point)
	if model == "SM_Prop_Jetty_Stairs_01":
		# Bridge the open risers so the motor can climb the original treads.
		var bottom_left := Vector3(-0.63, -0.24, -4.2)
		var bottom_right := Vector3(0.63, -0.24, -4.2)
		var top_left := Vector3(-0.63, 1.88, 0.04)
		var top_right := Vector3(0.63, 1.88, 0.04)
		for point: Vector3 in [bottom_left, bottom_right, top_left, bottom_right, top_right, top_left]:
			faces.append(placement * point)
	obstacle_faces[cell] = faces


func _build_obstacle_collision() -> void:
	var body := StaticBody3D.new()
	body.name = "Structures"
	body.collision_mask = 0
	_add(level, body)
	for cell: Vector2i in obstacle_faces:
		var mesh := ConcavePolygonShape3D.new()
		mesh.set_faces(obstacle_faces[cell])
		mesh.backface_collision = true
		var shape := CollisionShape3D.new()
		shape.shape = mesh
		_add(body, shape)
