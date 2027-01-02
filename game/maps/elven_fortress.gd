extends "res://game/maps/runtime_region.gd"

const Geometry = preload("res://game/maps/fortress/geometry.gd")
const Packages = Geometry.Packages
const Population = preload("res://game/maps/fortress/population.gd")
const INSTALL_MESSAGE := "Elven Fortress needs Lineage II High Five, L2PE 2.3.3 and a JDK. Check Settings and DHGP2_L2PE."
const NAV_CELL_SIZE := 0.25
const NAV_AGENT_RADIUS := NAV_CELL_SIZE * 4
const NAV_SEARCH_POLYGONS := 16384
const PLAYER_SPAWNS := [
	Vector3(-237.25, 21.4725, -108.875), Vector3(-237.25, 21.4725, 138.125),
	Vector3(-146.25, 13.1525, 13), Vector3(-97.5, 13.1525, 107.25),
	Vector3(-48.75, 2.7525, -32.5), Vector3(36.75, 4.8325, 52),
	Vector3(201.5, 13.1525, 91), Vector3(250.25, 13.1525, -97.5),
]
const SPAWN_YAWS := [PI, 0.0, PI * 0.5, 0.0, -PI * 0.5, 0.0, 0.0, PI * 0.5]

static var configured_path := ""
var enabled_occlusion := false


static func available() -> bool:
	return not Packages.find_install(configured_path).is_empty() and not Packages.reader().is_empty()


func prepare(render: bool, authoritative: bool) -> bool:
	var geometry := Geometry.new()
	if not geometry.build(Packages.find_install(configured_path), $Architecture if render else null):
		return false
	# Sample the ramp transitions closely enough for the shared movement hull.
	var nav := navigation_settings(NAV_AGENT_RADIUS)
	nav.cell_size = NAV_CELL_SIZE
	nav.detail_sample_distance = 3.0
	# Keep paths off the raised lips around the vault's pool and pillars.
	nav.agent_max_climb = 0.3125
	var mission := $SpawnerController
	if authoritative:
		mission.add_mob_boundaries()
	return build_world(geometry.faces, authoritative, $SpawnerController/Regions/Vault/EnemySpawns/Crypt.position, nav)


func _ready() -> void:
	if $Architecture.get_child_count() and not get_viewport().use_occlusion_culling:
		get_viewport().use_occlusion_culling = true
		enabled_occlusion = true


func _exit_tree() -> void:
	if enabled_occlusion:
		get_viewport().use_occlusion_culling = false
