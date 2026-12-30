@tool
extends Node3D

const PAD := AABB(Vector3(-1.4, 0.0, -6.8), Vector3(2.8, 1.25, 2.6))
const FALL_LIMIT := -8.0
const PLAYER_SPAWNS := [
	Vector3(0, 0.87, 1), Vector3(4, 0.87, 1), Vector3(-4, 0.87, 1), Vector3(0, 0.87, 5),
	Vector3(4, 0.87, 5), Vector3(-4, 0.87, 5), Vector3(0, 0.87, 9), Vector3(4, 0.87, 9),
]
const CROUCH_TUNNEL := Vector3(-13, 1.56, 11.5)
const MELEE_SPAWN := Vector3(17, 0.87, -4)
const RANGED_SPAWN := Vector3(22, 0.87, -11)
const AMMO_SITES := [Vector3(0, 0.87, -1.5), Vector3(13, 0.87, -7)]


func _ready() -> void:
	var sky := WorldEnvironment.new()
	sky.environment = Environment.new()
	sky.environment.background_mode = Environment.BG_COLOR
	sky.environment.background_color = Color("#242630")
	sky.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	sky.environment.ambient_light_color = Color("#e4e7f1")
	sky.environment.ambient_light_energy = 0.55
	add_child(sky)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-52, -34, 0)
	light.light_energy = 0.72
	light.shadow_enabled = true
	add_child(light)
	var stone := Color("#676875")
	var fixture := Color("#8b8e99")
	var steep := Color("#a6a4ad")
	_box(Vector3(0, -0.5, 0), Vector3(58, 1, 55), Color("#41424c"))
	for i in range(-13, 14):
		_box(Vector3(i * 2, 0.002, 0), Vector3(0.018, 0.004, 54), stone, 0.0, false)
		_box(Vector3(0, 0.002, i * 2), Vector3(57, 0.004, 0.018), stone, 0.0, false)
	for side in [-1, 1]:
		_box(Vector3(side * 29, 1.5, 0), Vector3(1, 3, 56), stone)
		_box(Vector3(0, 1.5, side * 27.5), Vector3(58, 3, 1), stone)

	for i in range(4):
		var height := [0.45, 1.2, 2.1, 3.5][i] as float
		_box(Vector3(-20 + i * 4.2, height / 2, -14), Vector3(3, height, 3), fixture)
		var kerb := [0.16, 0.32, 0.55, 0.95][i] as float
		_box(Vector3(-21 + i * 6, kerb / 2, 16), Vector3(4.5, kerb, 1), stone)
	for i in range(5):
		var height := (i + 1) * 0.28
		_box(Vector3(9, height / 2, -13 - i * 1.2), Vector3(5, height, 1.2), fixture)
	for i in range(3):
		var angle: float = [12.0, 24.0, 32.0][i]
		_box(Vector3(-21 + i * 6, sin(deg_to_rad(angle)) * 4, 5),
			Vector3(4.4, 0.35, 8), stone, angle)
		angle = [44.0, 50.0, 55.0][i]
		_box(Vector3(-16 + i * 7, sin(deg_to_rad(angle)) * 3, -22),
			Vector3(5, 0.35, 6), fixture if i == 0 else steep, angle)

	_box(Vector3(0, 0.016, -5.5), Vector3(2.8, 0.03, 2.6), Color("#f5f1e8"), 0, false)
	for z in range(-8, -24, -3):
		_box(Vector3(0, 0.007, z), Vector3(0.18, 0.01, 1.5), steep, 0, false)
	_box(CROUCH_TUNNEL, Vector3(4.5, 0.30, 3.4), fixture)
	for side in [-1, 1]:
		_box(Vector3(CROUCH_TUNNEL.x + 2.1 * side, 0.71, CROUCH_TUNNEL.z), Vector3(0.3, 1.42, 3.4), stone)
	_sign("CROUCH", CROUCH_TUNNEL + Vector3(0, 0.56, 1.7), Color("#f3f0f7"))
	_box(Vector3(19, 0.65, -17), Vector3(3.5, 1.3, 1), stone)
	_box(Vector3(24, 0.85, -1), Vector3(1, 1.7, 3.5), stone)
	_sign("IMPULSE PAD", Vector3(0, 1.05, -6.9), Color("#f5f1e8"))
	_sign("COMBAT  →", Vector3(5.2, 1.95, -7), Color("#f3f0f7"))
	_sign("←  MOVEMENT", Vector3(-5.2, 1.95, -7), Color("#f3f0f7"))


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
	var label := Label3D.new()
	label.text = caption
	label.font_size = 54
	label.pixel_size = 0.005
	label.modulate = color
	label.outline_size = 8
	label.position = at
	add_child(label)
