extends Node3D

const MUZZLE := Vector3(0.24, -0.22, -0.70)
const PROJECTILE_COLOR := Color("#b9ff46")
const COLORS := [Color("#713eb7"), Color("#a451cb"), Color("#b38ac9")]

var receiver: StandardMaterial3D
var tip: MeshInstance3D
var muzzle: Marker3D
var selected := 0


func _ready() -> void:
	receiver = _material(COLORS[0], 0.52, 0.18)
	var dark_metal := _material(Color("#43344d"), 0.4, 0.42)
	_box(Vector3(0.24, -0.24, -0.36), Vector3(0.17, 0.14, 0.36), receiver)
	_box(Vector3(0.24, -0.29, -0.26), Vector3(0.11, 0.14, 0.14), _material(Color("#302638"), 0.9, 0.0))
	tip = _box(Vector3(0.24, -0.22, -0.60), Vector3(0.09, 0.09, 0.20), dark_metal)
	_box(Vector3(0.24, -0.168, -0.39), Vector3(0.06, 0.018, 0.20), _material(Color("#c197d9"), 0.34, 0.25))
	var side_plate := _material(Color("#9c72b7"), 0.58, 0.23)
	_box(Vector3(0.153, -0.232, -0.39), Vector3(0.018, 0.068, 0.20), side_plate)
	_box(Vector3(0.24, -0.15, -0.48), Vector3(0.045, 0.032, 0.028), dark_metal)
	muzzle = Marker3D.new()
	muzzle.name = "Muzzle"
	muzzle.position = MUZZLE
	add_child(muzzle)


func select(weapon: int) -> void:
	if selected == weapon:
		return
	selected = weapon
	receiver.albedo_color = COLORS[weapon - 1]
	var barrel := tip.mesh as BoxMesh
	barrel.size = Vector3(0.15, 0.15, 0.20) if weapon == 2 else Vector3(0.09, 0.09, 0.20)
	if weapon == 3:
		barrel.size = Vector3(0.048, 0.022, 0.20)


static func muzzle_at(eye: Vector3, yaw: float, pitch: float) -> Vector3:
	return eye + Basis.from_euler(Vector3(pitch, yaw, 0)) * MUZZLE


func _box(at: Vector3, size: Vector3, material: StandardMaterial3D) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	part.mesh = mesh
	part.material_override = material
	part.position = at
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(part)
	return part


func _material(color: Color, roughness: float, metalness: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	material.roughness = roughness
	material.metallic = metalness
	return material
