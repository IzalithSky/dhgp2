extends SceneTree
## Assemble the project's local period structures. Doors are open for arena traversal.

const FOLDER := "res://Assets/Synty/PolygonAlderLanding/"
const BUILDINGS := ["TradingPost", "MillHall", "Chapel"]

var library := Node3D.new()
var materials := {}


func _initialize() -> void:
	call_deferred("_build")


func _build() -> void:
	var layout: Variant = JSON.parse_string(FileAccess.get_file_as_string(FOLDER + "layout.json"))
	if not layout is Array:
		printerr("Run the Alder Landing art installer first.")
		library.free()
		quit(1)
		return
	library.name = "AlderLandingCompounds"
	for entry: Dictionary in layout:
		if not _prepare_model(entry):
			library.free()
			quit(1)
			return
	var scene := PackedScene.new()
	var result := scene.pack(library)
	if result == OK:
		result = ResourceSaver.save(scene, FOLDER + "Compounds.scn", ResourceSaver.FLAG_COMPRESS)
	library.free()
	if result != OK:
		printerr("Could not save the Alder Landing art library. ", error_string(result))
	quit(int(result != OK))


func _prepare_model(entry: Dictionary) -> bool:
	var source := load(FOLDER + "Models/" + entry.file) as PackedScene
	if source == null:
		return false
	var imported := source.instantiate() as Node3D
	var model := Node3D.new()
	model.name = entry.title
	_add(library, model)
	var building: bool = entry.title in BUILDINGS
	var body := StaticBody3D.new()
	var faces := PackedVector3Array()
	for source_mesh: MeshInstance3D in imported.find_children("*", "MeshInstance3D", true, false):
		if source_mesh.mesh == null or (building and "_Door_" in String(source_mesh.mesh.resource_name)):
			continue
		var instance := MeshInstance3D.new()
		instance.name = source_mesh.mesh.resource_name
		instance.transform = source_mesh.transform
		var parent := source_mesh.get_parent() as Node3D
		while parent:
			instance.transform = parent.transform * instance.transform
			parent = parent.get_parent() as Node3D
		var glass := "Glass" in instance.name or "Window" in instance.name
		instance.mesh = source_mesh.mesh.duplicate()
		for surface in instance.mesh.get_surface_count():
			instance.mesh.surface_set_material(surface, _material(entry.atlas, glass, entry.title == "Lantern"))
		_add(model, instance)
		if building and not glass and not "Tower" in instance.name:
			for point in instance.mesh.get_faces():
				faces.append(instance.transform * point)
	imported.free()
	if building and not faces.is_empty():
		body.name = "Shell"
		body.collision_mask = 0
		_add(model, body)
		var mesh_shape := ConcavePolygonShape3D.new()
		mesh_shape.set_faces(faces)
		mesh_shape.backface_collision = true
		var collider := CollisionShape3D.new()
		collider.shape = mesh_shape
		_add(body, collider)
	else:
		body.free()
	return model.get_child_count() > 0


func _material(atlas: String, glass: bool, lantern: bool) -> StandardMaterial3D:
	var key := [atlas, glass, lantern]
	if not materials.has(key):
		var material := StandardMaterial3D.new()
		if glass:
			material.albedo_color = Color("#d7ac66") if lantern else Color(0.50, 0.70, 0.65, 0.34)
			material.cull_mode = BaseMaterial3D.CULL_DISABLED
			if lantern:
				material.emission_enabled = true
				material.emission = Color("#e19540")
				material.emission_energy_multiplier = 0.55
			else:
				material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		else:
			material.albedo_texture = load(FOLDER + "textures/" + atlas)
			material.cull_mode = BaseMaterial3D.CULL_DISABLED
		material.roughness = 0.87
		materials[key] = material
	return materials[key]


func _add(parent: Node, child: Node) -> void:
	parent.add_child(child, true)
	child.owner = library
