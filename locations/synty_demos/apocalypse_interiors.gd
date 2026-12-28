extends Node3D

const BUNKER := "res://Assets/Synty/PolygonApocalypse/Scenes/Demo_Bunker.tscn"
const DRESSING := "res://Assets/Synty/PolygonApocalypse/Scenes/Demo_Building_Interior_Dressing.tscn"
const USE_DISTANCE := 2.0

@export var furnished_buildings: PackedStringArray

@onready var city_landing: Marker3D = $CityLanding
@onready var bunker_landing: Marker3D = $Bunker/BunkerLanding

var bunker: Node3D
var bunker_environment: Environment
var connected := false
var _world_environment: WorldEnvironment
var _city_environment: Environment


func install(city: Node3D) -> void:
	_add_furnishings(city)
	if not ResourceLoader.exists(BUNKER, "PackedScene"):
		return
	var packed := load(BUNKER) as PackedScene
	bunker = packed.instantiate() as Node3D
	_world_environment = city.get_node("WorldEnvironment") as WorldEnvironment
	_city_environment = _world_environment.environment
	var environment := bunker.get_node("WorldEnvironment") as WorldEnvironment
	bunker_environment = environment.environment.duplicate() as Environment
	bunker_environment.sky = _city_environment.sky
	environment.free()
	bunker.get_node("Main Camera").free()
	$Bunker.add_child(bunker)


func connect_landings(collision_layer: int) -> void:
	if not bunker:
		return
	var space := get_world_3d().direct_space_state
	for landing: Marker3D in [city_landing, bunker_landing]:
		var sample := landing.global_position
		var ray := PhysicsRayQueryParameters3D.create(sample + Vector3.UP * 0.5,
			sample - Vector3.UP * 0.75, collision_layer)
		var hit := space.intersect_ray(ray)
		if hit.is_empty():
			return
		landing.global_position = hit.position
	connected = true


func can_use(feet: Vector3, in_bunker: bool) -> bool:
	var landing := bunker_landing if in_bunker else city_landing
	return connected and feet.distance_squared_to(landing.global_position) < USE_DISTANCE * USE_DISTANCE


func set_bunker_active(active: bool) -> void:
	var settings := bunker_environment if active else _city_environment
	if _world_environment and _world_environment.environment != settings:
		_world_environment.environment = settings


func _add_furnishings(city: Node3D) -> void:
	if furnished_buildings.is_empty() or not ResourceLoader.exists(DRESSING, "PackedScene"):
		return
	var showroom := (load(DRESSING) as PackedScene).instantiate()
	for building_name: String in furnished_buildings:
		var building := city.get_node_or_null("Buildings/" + building_name) as Node3D
		var layout := showroom.get_node_or_null("Interior_Dressing_" + building_name) as Node3D
		if not building or not layout:
			continue
		# The city already has the corresponding shell. Retain the showroom's prop transforms.
		layout.get_node(building_name).free()
		showroom.remove_child(layout)
		layout.owner = null
		layout.transform = Transform3D.IDENTITY
		building.add_child(layout)
	showroom.free()
