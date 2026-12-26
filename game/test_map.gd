@tool
extends Node3D

const PAD := AABB(Vector3(-1.4, 0.0, -6.8), Vector3(2.8, 1.25, 2.6))
const PLAYER_SPAWNS := [
	Vector3(0, 0.87, 1), Vector3(4, 0.87, 1), Vector3(-4, 0.87, 1), Vector3(0, 0.87, 5),
	Vector3(4, 0.87, 5), Vector3(-4, 0.87, 5), Vector3(0, 0.87, 9), Vector3(4, 0.87, 9),
]
const MELEE_SPAWN := Vector3(17, 0.87, -4)
const RANGED_SPAWN := Vector3(22, 0.87, -11)


func _ready() -> void:
	var sky := WorldEnvironment.new()
	sky.environment = Environment.new()
	sky.environment.background_mode = Environment.BG_COLOR
	sky.environment.background_color = Color("#182330")
	sky.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	sky.environment.ambient_light_color = Color("#d6e7ff")
	sky.environment.ambient_light_energy = 0.7
	add_child(sky)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-52, -34, 0)
	light.light_energy = 1.0
	light.shadow_enabled = true
	add_child(light)
	var stone := Color("#51697a")
	var cyan := Color("#4d919d")
	var orange := Color("#be7954")
	_box(Vector3(0, -0.5, 0), Vector3(58, 1, 55), Color("#384b5c"))
	for i in range(-13, 14):
		_box(Vector3(i * 2, 0.002, 0), Vector3(0.018, 0.004, 54), stone, 0.0, false)
		_box(Vector3(0, 0.002, i * 2), Vector3(57, 0.004, 0.018), stone, 0.0, false)
	for side in [-1, 1]:
		_box(Vector3(side * 29, 1.5, 0), Vector3(1, 3, 56), stone)
		_box(Vector3(0, 1.5, side * 27.5), Vector3(58, 3, 1), stone)

	for i in range(4):
		var height := [0.45, 1.2, 2.1, 3.5][i] as float
		_box(Vector3(-20 + i * 4.2, height / 2, -14), Vector3(3, height, 3), cyan)
		var kerb := [0.16, 0.32, 0.55, 0.95][i] as float
		_box(Vector3(-21 + i * 6, kerb / 2, 16), Vector3(4.5, kerb, 1), stone)
	for i in range(5):
		var height := (i + 1) * 0.28
		_box(Vector3(9, height / 2, -13 - i * 1.2), Vector3(5, height, 1.2), cyan)
	for i in range(3):
		var angle: float = [12.0, 24.0, 32.0][i]
		_box(Vector3(-21 + i * 6, sin(deg_to_rad(angle)) * 4, 5),
			Vector3(4.4, 0.35, 8), stone, angle)
		angle = [44.0, 50.0, 55.0][i]
		_box(Vector3(-16 + i * 7, sin(deg_to_rad(angle)) * 3, -22),
			Vector3(5, 0.35, 6), cyan if i == 0 else orange, angle)

	_box(Vector3(0, 0.016, -5.5), Vector3(2.8, 0.03, 2.6), Color("#ffc279"), 0, false)
	for z in range(-8, -24, -3):
		_box(Vector3(0, 0.007, z), Vector3(0.18, 0.01, 1.5), orange, 0, false)
	_box(Vector3(19, 0.65, -17), Vector3(3.5, 1.3, 1), stone)
	_box(Vector3(24, 0.85, -1), Vector3(1, 1.7, 3.5), stone)
	_sign("IMPULSE PAD", Vector3(0, 1.05, -6.9), Color("#ffc279"))
	_sign("COMBAT  →", Vector3(5.2, 1.95, -7), Color("#d7e5f1"))
	_sign("←  MOVEMENT", Vector3(-5.2, 1.95, -7), Color("#d7e5f1"))


func _box(at: Vector3, size: Vector3, color: Color, angle := 0.0, solid := true) -> void:
	var anchor: Node3D
	if solid:
		var body := StaticBody3D.new()
		var collider := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = size
		collider.shape = shape
		body.add_child(collider)
		anchor = body
	else:
		anchor = Node3D.new()
	anchor.position = at
	anchor.rotation_degrees.x = angle
	var visual := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	visual.mesh = mesh
	if not solid:
		visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 1.0
	visual.material_override = material
	anchor.add_child(visual)
	add_child(anchor)


func _sign(caption: String, at: Vector3, color: Color) -> void:
	var sign := Label3D.new()
	sign.text = caption
	sign.font_size = 54
	sign.pixel_size = 0.005
	sign.modulate = color
	sign.outline_size = 8
	sign.position = at
	add_child(sign)
