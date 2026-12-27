extends "res://tests/checks.gd"

const Apocalypse = preload("res://locations/synty_demos/apocalypse_walkthrough.tscn")
const Carnival = preload("res://locations/synty_demos/horror_carnival_walkthrough.tscn")
const Motor = preload("res://game/motor.gd")
const NO_LAUNCH_PAD := AABB(Vector3(0, -1000, 0), Vector3.ZERO)


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var preview := Apocalypse.instantiate()
	root.add_child(preview)
	await frames(6)
	if ResourceLoader.exists(preview.demo_path, "PackedScene"):
		var motor: Motor = preview.motor
		check(motor != null, "the walkthrough starts on the original demo collision")
		_check_night_lighting(preview)
		if motor:
			var start := motor.position
			for tick in range(43):
				motor.tick(Vector2.UP, preview.yaw, false, NO_LAUNCH_PAD)
			check(motor.grounded and Motor.horizontal(motor.position - start).length() > 0.75,
				"the city supports normal player movement on the starting route")
			for tick in range(66):
				motor.tick(Vector2.UP, preview.yaw, false, NO_LAUNCH_PAD)
			check(motor.grounded and motor.position.z > -186.9 and motor.position.y > 1.02,
				"the original industrial hall can be entered through its existing doorway")
			_check_hall_furnishings(preview.demo)
			await _check_navigation(preview.demo, AABB(Vector3(-123, -2, -202), Vector3(34, 9, 34)),
				preview.spawn_floor, Vector3(-107.29, 0.233, -185.1), "the furnished industrial hall")
			await _check_bunker(preview, motor)
	else:
		check(preview.motor == null and "install" in preview.get_node("Overlay/Controls").text.to_lower(),
			"the walkthrough reports the missing optional demo")
	preview.free()
	await frames(2)
	await _check_horror_carnival()
	_check_swamp_ground()
	await _check_swamp_marshland()
	finish("Synty demo walkthroughs, Apocalypse interiors, Horror Carnival layout and Swamp Marshland traversal")


func _check_horror_carnival() -> void:
	var preview := Carnival.instantiate()
	root.add_child(preview)
	await frames(6)
	if ResourceLoader.exists(preview.demo_path, "PackedScene"):
		check(preview.motor != null and preview.motor.grounded, "Horror Carnival starts on the imported terrain")
		var populated := 0
		var start_tile := false
		var valid_transforms := true
		for group: MultiMeshInstance3D in preview.demo.find_children("*", "MultiMeshInstance3D", true, false):
			var batch := group.multimesh
			var buffer := batch.buffer
			if buffer.size() != batch.instance_count * 12:
				valid_transforms = false
				continue
			for index in range(0, buffer.size(), 12):
				var x := Vector3(buffer[index], buffer[index + 1], buffer[index + 2])
				var y := Vector3(buffer[index + 4], buffer[index + 5], buffer[index + 6])
				var z := Vector3(buffer[index + 8], buffer[index + 9], buffer[index + 10])
				valid_transforms = valid_transforms and absf(x.dot(y.cross(z))) > 0.000001
				var origin := group.transform * Vector3(buffer[index + 3], buffer[index + 7], buffer[index + 11])
				if batch.mesh.resource_name == "SM_Env_Ground_Grass_01":
					start_tile = start_tile or origin.distance_to(Vector3(-5.04, -0.02509, 40.99)) < 0.01
				populated += 1
		check(valid_transforms and populated > 1900, "the saved Carnival batches retain their instance transforms")
		check(start_tile, "the repeated entrance grass tile keeps its original position")
	else:
		check(preview.motor == null and "install_horror_carnival.py" in preview.hint.text,
			"the Carnival walkthrough explains how to install the optional map")
	preview.free()
	await frames(2)


func _check_swamp_ground() -> void:
	var path := "res://Assets/Synty/PolygonSwampMarshland/Demo.scn"
	if not ResourceLoader.exists(path, "PackedScene"):
		return
	var packed := load(path) as PackedScene
	var demo := packed.instantiate()
	var tile := demo.get_node("Landscape/Tile_2040_2040") as MeshInstance3D
	var east := demo.get_node("Landscape/Tile_2295_2040") as MeshInstance3D
	var material := tile.mesh.surface_get_material(0) as ShaderMaterial
	var paint := material.get_shader_parameter("paint_0") as Texture2D
	var image := paint.get_image() if paint else null
	var valid_paint := image != null and image.get_size() == Vector2i(2168, 2168) and image.has_mipmaps()
	check(valid_paint and material.get_shader_parameter("use_ground_paint"),
		"Swamp Marshland uses the continuous, mipmapped terrain paint")
	if valid_paint:
		var moss := image.get_pixel(940, 700)
		var debris := image.get_pixel(1298, 903)
		var blend := image.get_pixel(1244, 942)
		check(moss.r > 0.99 and moss.a < 0.01 and debris.b > 0.99
			and absf(blend.r - 0.5) < 0.01 and absf(blend.b - 0.5) < 0.01,
			"the paint keeps independent channels through import and preserves local layer blends")
	var left_normals: PackedVector3Array = tile.mesh.surface_get_arrays(0)[Mesh.ARRAY_NORMAL]
	var right_normals: PackedVector3Array = east.mesh.surface_get_arrays(0)[Mesh.ARRAY_NORMAL]
	var tile_side := int(sqrt(float(left_normals.size())))
	var shared_normals := true
	for row in tile_side:
		var edge := (row + 1) * tile_side - 1
		shared_normals = shared_normals and left_normals[edge].distance_to(right_normals[row * tile_side]) < 0.002
	check(shared_normals, "ground lighting normals match across the shared tile edge")
	var batches := demo.find_children("SM_Env_Grass_Swamp_*", "MultiMeshInstance3D", true, false)
	var populated_grass := 0
	for group: MultiMeshInstance3D in batches:
		var buffer := group.multimesh.buffer
		for index in range(0, buffer.size(), 12):
			if Vector3(buffer[index], buffer[index + 1], buffer[index + 2]).length_squared() > 0.001:
				populated_grass += 1
	check(populated_grass > 6500, "Swamp Marshland retains the repeated grass placements")
	demo.free()


func _check_swamp_marshland() -> void:
	var main: String = ProjectSettings.get_setting("application/run/main_scene")
	change_scene_to_file(main)
	await scene_changed
	var button := current_scene.find_child("SwampMarshland", true, false) as Button
	check(button != null and button.is_visible_in_tree(), "the main menu offers Swamp Marshland")
	if button == null:
		return
	button.pressed.emit()
	await scene_changed
	await frames(6)
	var preview := current_scene
	if ResourceLoader.exists(preview.demo_path, "PackedScene"):
		var motor: Motor = preview.motor
		check(motor != null and motor.grounded, "Swamp Marshland starts on the imported terrain")
		var environment := preview.get_world_3d().environment as Environment
		check(preview.has_node("SwampNight/Moon") and preview.has_node("SwampNight/JettyStairs")
			and environment != null and environment.fog_enabled and environment.fog_light_color.r < 0.16
			and not preview.demo.get_node("SwampDaylight/Sun").is_visible_in_tree(),
			"moonlight, night fog and jetty lighting replace the imported daylight")
		if motor:
			var start := motor.position
			for tick in range(145):
				motor.tick(Vector2.UP, preview.yaw, false, NO_LAUNCH_PAD)
			check(motor.grounded and motor.position.y > start.y + 1.9 and motor.position.z < -24.5,
				"the player climbs the original jetty stairs and stands on the raised shack deck")
			var reset := InputEventKey.new()
			reset.physical_keycode = KEY_R
			reset.pressed = true
			preview._unhandled_input(reset)
			check(motor.position.distance_to(start) < 0.04, "R returns to the Swamp Marshland spawn")
	else:
		check(preview.motor == null and "install_swamp_marshland.py" in preview.hint.text,
			"the Swamp Marshland menu entry explains how to install the optional map")
	var escape := InputEventKey.new()
	escape.physical_keycode = KEY_ESCAPE
	escape.pressed = true
	preview._unhandled_input(escape)
	await scene_changed
	check(current_scene.scene_file_path == main, "Escape returns from Swamp Marshland to the main menu")


func _check_night_lighting(preview: Node3D) -> void:
	var environment := preview.get_world_3d().environment as Environment
	check(preview.has_node("Night/Moon") and environment != null
		and environment.background_mode == Environment.BG_COLOR and environment.fog_enabled,
		"the walkthrough uses the night environment")
	for daylight: DirectionalLight3D in preview.demo.find_children("*", "DirectionalLight3D", true, false):
		check(not daylight.is_visible_in_tree(), "the vendor daylight is disabled in the walkthrough")
	var dome := preview.demo.find_child("SM_Generic_SkyDome_Apoco", true, false) as Node3D
	check(dome != null and not dome.is_visible_in_tree(), "the bright source sky dome is hidden")


func _check_hall_furnishings(city: Node3D) -> void:
	var hall := city.get_node("Buildings/SM_Bld_Industrial_Large_01") as Node3D
	var furnishings := hall.get_node("Interior_Dressing_SM_Bld_Industrial_Large_01") as Node3D
	var desk := furnishings.get_node("SM_Prop_Desk_02 (87)") as Node3D
	check(furnishings.transform == Transform3D.IDENTITY and furnishings.get_child_count() > 100
		and not furnishings.has_node("SM_Bld_Industrial_Large_01")
		and desk.position.is_equal_approx(Vector3(8.220963, 6.222, -4.35701)),
		"the existing hall uses the original showroom furnishing layout and only one shell")


func _check_bunker(preview: Node3D, motor: Motor) -> void:
	var interiors := preview.get_node("Interiors")
	check(interiors.connected, "both sides of the bunker connection have a floor")
	if not interiors.connected:
		return
	var city_environment := preview.get_world_3d().environment
	preview._use_entrance()
	check(not preview.in_bunker, "the bunker is inaccessible from across town")
	var city_landing: Vector3 = interiors.city_landing.global_position
	preview._place_at(Vector3(56.35, 0.37, -120.79), deg_to_rad(-75.0))
	var start := motor.position
	for tick in range(30):
		motor.tick(Vector2.UP, preview.yaw, false, NO_LAUNCH_PAD)
	check(motor.grounded and motor.position.distance_to(start) > 1.0,
		"the player can walk up to the original bunker entrance")
	await _check_navigation(preview.demo, AABB(Vector3(51, -2, -132), Vector3(17, 6, 18)),
		Vector3(56.35, 0.37, -120.79), city_landing, "the city-side bunker entrance")
	preview._use_entrance()
	check(preview.in_bunker and preview.get_world_3d().environment == interiors.bunker_environment,
		"the city entrance opens Synty's bunker with its own lighting")
	if not preview.in_bunker:
		return
	var bunker_landing: Vector3 = interiors.bunker_landing.global_position
	start = motor.position
	for tick in range(45):
		motor.tick(Vector2.UP, preview.yaw, false, NO_LAUNCH_PAD)
	check(motor.grounded and motor.position.x < start.x - 2.0,
		"the player can walk from the bunker landing through the furnished room")
	await _check_navigation(interiors.bunker, AABB(Vector3(-9, -4, -9), Vector3(26, 4, 14)),
		bunker_landing, Vector3(3.2, bunker_landing.y, -2.85), "the bunker room")
	preview._place_at(bunker_landing, preview.yaw)
	preview._use_entrance()
	check(not preview.in_bunker and preview.get_world_3d().environment == city_environment
		and motor.position.distance_to(city_landing + Vector3.UP * 0.87) < 0.05,
		"the bunker returns the player to the original city door and restores the night lighting")


func _check_navigation(demo: Node3D, bounds: AABB, start: Vector3, destination: Vector3, place: String) -> void:
	var mesh := NavigationMesh.new()
	mesh.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	mesh.cell_size = 0.125
	mesh.cell_height = 0.0625
	mesh.agent_height = 1.8125
	mesh.agent_radius = 0.375
	mesh.agent_max_climb = 0.25
	mesh.filter_baking_aabb = bounds
	var source := NavigationMeshSourceGeometryData3D.new()
	NavigationServer3D.parse_source_geometry_data(mesh, source, demo)
	NavigationServer3D.bake_from_source_geometry_data(mesh, source)
	var map := root.world_3d.navigation_map
	NavigationServer3D.map_set_cell_size(map, mesh.cell_size)
	NavigationServer3D.map_set_cell_height(map, mesh.cell_height)
	var region := NavigationRegion3D.new()
	region.navigation_mesh = mesh
	region.transform = demo.global_transform
	root.add_child(region)
	var path := PackedVector3Array()
	for tick in range(120):
		await physics_frame
		if NavigationServer3D.map_get_iteration_id(map) > 0 and (
			NavigationServer3D.map_get_closest_point_owner(map, start) == region.get_rid()
		):
			path = NavigationServer3D.map_get_path(map, start, destination, true)
			break
	check(path.size() >= 2 and _nav_reaches_floor(path[0], start) and _nav_reaches_floor(path[-1], destination),
		"navigation baked from Synty collision reaches " + place)
	region.free()


func _nav_reaches_floor(point: Vector3, floor_point: Vector3) -> bool:
	var offset := point - floor_point
	return Motor.horizontal(offset).length() < 0.2 and absf(offset.y) < Motor.STEP_HEIGHT
