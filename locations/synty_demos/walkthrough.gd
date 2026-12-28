extends Node3D

const Motor = preload("res://game/motor.gd")
const NO_LAUNCH_PAD := AABB(Vector3(0, -1000, 0), Vector3.ZERO)

enum Demo { APOCALYPSE = 100, SWAMP_MARSHLAND, HORROR_CARNIVAL }

const ASSETS := {
	Demo.APOCALYPSE: {
		"path": "res://Assets/Synty/PolygonApocalypse/Scenes/Demo_City.tscn",
		"installer": "tools/install_synty_demo.py",
	},
	Demo.SWAMP_MARSHLAND: {
		"path": "res://Assets/Synty/PolygonSwampMarshland/Demo.scn",
		"installer": "tools/install_swamp_marshland.py",
	},
	Demo.HORROR_CARNIVAL: {
		"path": "res://Assets/Synty/PolygonHorrorCarnival/Demo.scn",
		"installer": "tools/install_horror_carnival.py",
	},
}

@export var demo_id := Demo.APOCALYPSE
@export var lighting: PackedScene
@export var spawn_sample: Vector3
@export var spawn_yaw_degrees := 0.0
@export_file("*.tscn") var return_scene: String

@onready var camera: Camera3D = $Camera3D
@onready var hint: Label = $Overlay/Controls
@onready var interaction: Label = get_node_or_null("Overlay/Interaction")
@onready var interiors := get_node_or_null("Interiors")

var demo: Node3D
var demo_path: String:
	get:
		return ASSETS[demo_id]["path"]
var motor: Motor
var spawn_floor: Vector3
var yaw := 0.0
var pitch := 0.0
var in_bunker := false


static func available(id: Demo) -> bool:
	return ResourceLoader.exists(ASSETS[id]["path"], "PackedScene")


static func install_message(id: Demo) -> String:
	return "Install this Synty demo using %s. See the README for setup." % ASSETS[id]["installer"]


func _ready() -> void:
	if not available(demo_id):
		hint.text = install_message(demo_id)
		if not return_scene.is_empty():
			hint.text += "  Esc  Main menu"
		return
	var packed := load(demo_path) as PackedScene
	if not packed:
		hint.text = "Godot could not load the Synty demo. Check its import in the editor."
		return
	demo = packed.instantiate() as Node3D
	if lighting:
		_replace_lighting()
	$Demo.add_child(demo)
	if interiors:
		interiors.install(demo)
	camera.make_current()
	await get_tree().physics_frame
	await get_tree().physics_frame
	var ray := PhysicsRayQueryParameters3D.create(spawn_sample + Vector3.UP * 4.0,
		spawn_sample - Vector3.UP * 6.0, Motor.WORLD_LAYER)
	var floor_hit := get_world_3d().direct_space_state.intersect_ray(ray)
	if floor_hit.is_empty():
		hint.text = "The demo has no floor collision at the walkthrough start."
		return
	spawn_floor = floor_hit.position
	if interiors:
		interiors.connect_landings(Motor.WORLD_LAYER)
	motor = Motor.new()
	add_child(motor)
	motor.set_solid(false)
	_reset()
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _replace_lighting() -> void:
	var night := lighting.instantiate()
	var source_environment := demo.get_node_or_null("WorldEnvironment") as WorldEnvironment
	if source_environment == null:
		source_environment = demo.find_child("WorldEnvironment", true, false) as WorldEnvironment
	var night_environment := night.get_node("Environment") as WorldEnvironment
	if source_environment and source_environment.environment:
		var settings := night_environment.environment.duplicate() as Environment
		if settings.sky == null:
			# Keep a sky resource for the Compatibility renderer.
			settings.sky = source_environment.environment.sky
		source_environment.environment = settings
		source_environment.camera_attributes = null
		night_environment.free()
	for daylight: DirectionalLight3D in demo.find_children("*", "DirectionalLight3D", true, false):
		daylight.hide()
	var sky_dome := demo.find_child("SM_Generic_SkyDome_Apoco", true, false) as Node3D
	if sky_dome:
		sky_dome.hide()
	add_child(night)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var key: int = event.physical_keycode if event.physical_keycode else event.keycode
		if key == KEY_ESCAPE and not return_scene.is_empty():
			get_viewport().set_input_as_handled()
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			get_tree().change_scene_to_file(return_scene)
			return
		if not motor:
			return
		if key == KEY_ESCAPE:
			var captured := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if captured else Input.MOUSE_MODE_CAPTURED
		elif key == KEY_R:
			_reset()
		elif key == KEY_E and interiors and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			_use_entrance()
	elif motor and event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		yaw = wrapf(yaw - event.relative.x * 0.0023, -PI, PI)
		pitch = clampf(pitch - event.relative.y * 0.0023, -Motor.PITCH_LIMIT, Motor.PITCH_LIMIT)


func _physics_process(_delta: float) -> void:
	if not motor:
		return
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var axis := Vector2(
			float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
			float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W))
		)
		motor.tick(axis, yaw, Input.is_physical_key_pressed(KEY_SPACE), NO_LAUNCH_PAD,
			Motor.WALK_SPEED, false, Input.is_physical_key_pressed(KEY_CTRL), Input.is_physical_key_pressed(KEY_SHIFT))
	else:
		motor.coast(NO_LAUNCH_PAD)
	var floor_y: float = interiors.bunker_landing.global_position.y if in_bunker else spawn_floor.y
	if motor.position.y < floor_y - 25.0:
		if in_bunker:
			_place_at(interiors.bunker_landing.global_position, interiors.bunker_landing.rotation.y)
		else:
			_reset()


func _process(_delta: float) -> void:
	if motor:
		camera.position = motor.eye_position()
		camera.rotation = Vector3(pitch, yaw, 0.0)
		if interaction and interiors:
			interaction.visible = interiors.can_use(_feet(), in_bunker)
			if interaction.visible:
				interaction.text = "E  Return to city" if in_bunker else "E  Enter bunker"


func _feet() -> Vector3:
	return motor.position - Vector3.UP * (Motor.STANDING_HEIGHT * 0.5)


func _use_entrance() -> void:
	if not interiors.can_use(_feet(), in_bunker):
		return
	in_bunker = not in_bunker
	var landing: Marker3D = interiors.bunker_landing if in_bunker else interiors.city_landing
	interiors.set_bunker_active(in_bunker)
	_place_at(landing.global_position, landing.rotation.y)


func _reset() -> void:
	in_bunker = false
	if interiors:
		interiors.set_bunker_active(false)
	_place_at(spawn_floor, deg_to_rad(spawn_yaw_degrees))


func _place_at(landing_floor: Vector3, heading: float) -> void:
	motor.reset(landing_floor + Vector3.UP * (Motor.STANDING_HEIGHT * 0.5 + 0.02))
	yaw = heading
	pitch = 0.0
