@tool
extends Node3D

enum Kind { FERRY, MILL, CHAPEL }

const ART := "res://Assets/Synty/PolygonAlderLanding/Compounds.scn"
const WOOD := Color("#614637")
const POST := Color("#453930")
const SILL := Color("#79604a")
const STONE := Color("#66685a")

@export var kind := Kind.FERRY

var library: Node3D
var construction: StaticBody3D
var materials := {}


func _ready() -> void:
	if not ResourceLoader.exists(ART, "PackedScene"):
		return
	construction = StaticBody3D.new()
	construction.name = "Fixtures"
	construction.collision_mask = 0
	add_child(construction)
	library = (load(ART) as PackedScene).instantiate()
	match kind:
		Kind.FERRY:
			_ferry()
		Kind.MILL:
			_mill()
		Kind.CHAPEL:
			_chapel()
	library.free()


func footprint() -> PackedVector2Array:
	var points := PackedVector2Array()
	var map_inverse := get_parent_node_3d().global_transform.affine_inverse()
	for instance: MeshInstance3D in find_children("*", "MeshInstance3D", true, false):
		var bounds := (map_inverse * instance.global_transform) * instance.mesh.get_aabb()
		var rect := Rect2(bounds.position.x, bounds.position.z, bounds.size.x, bounds.size.z).grow(0.35)
		points.append_array([rect.position, Vector2(rect.end.x, rect.position.y), rect.end,
			Vector2(rect.position.x, rect.end.y)])
	var outline := Geometry2D.convex_hull(points)
	outline.resize(outline.size() - 1)
	return outline


func _ferry() -> void:
	_place("TradingPost", Vector3(1.0, -0.22, -3.1))
	_lamp(Vector3(-0.55, 1.68, -0.08), 1.6, 7.2)
	_crate(Vector3(-4.0, 0.04, 4.5))
	_crate(Vector3(-4.0, 0.54, 4.5), 0.2)
	_lamp(Vector3(-4.0, 0.72, 3.5), 0.9, 5.0, true)


func _mill() -> void:
	_place("MillHall", Vector3(-1, -0.28, -0.8))
	_lamp(Vector3(-2.95, 1.37, -6.53), 1.45, 7.5)
	_lamp(Vector3(-1.8, 1.31, 4.86), 1.35, 7.0)
	_lamp(Vector3(4.10, 0.83, -2.60), 1.4, 8.5)
	_mill_loft()
	_log_stack(Vector3(6.7, 0.47, -4.7), PI * 0.5)
	_log_stack(Vector3(2.8, -0.14, 7.8), 0.10)
	_place("Wagon", Vector3(8.8, -0.08, 6.5), deg_to_rad(-19.0))
	_box(Vector3(8.8, 0.49, 6.4), Vector3(2.0, 1.15, 3.25), WOOD, true, false)
	_lamp(Vector3(6.0, 0.95, 8.5), 1.08, 6.5, true)


func _mill_loft() -> void:
	var loft_floor := 0.87
	for step in range(7):
		var rise := (loft_floor - 0.01) * (step + 1) / 7.0
		var z := 2.2 - step * 0.60
		_box(Vector3(0.5, 0.01 + rise * 0.5, z), Vector3(1.45, rise, 0.60), SILL, true, false)
		_box(Vector3(0.5, rise - 0.03, z), Vector3(1.45, 0.08, 0.54), WOOD.lerp(SILL, float(step % 3) * 0.18), false)
	var stringer_pitch := Basis(Vector3.RIGHT, atan2(loft_floor - 0.01, 4.2))
	for x in [-0.08, 1.08]:
		_box(Vector3(x, 0.36, 0.40), Vector3(0.14, 0.18, 4.24), POST, false, true, stringer_pitch)
	_box(Vector3(0.5, loft_floor - 0.09, -2.38), Vector3(1.66, 0.18, 2.04), WOOD, true, false)
	for plank in 7:
		_box(Vector3(0.5, loft_floor - 0.05, -1.51 - plank * 0.29),
			Vector3(1.66, 0.10, 0.28), WOOD.lerp(SILL, float(plank % 3) * 0.18), false)
	_box(Vector3(0.5, 0.73, -3.24), Vector3(1.55, 0.18, 0.16), POST, false)
	for x in [-0.27, 1.27]:
		_box(Vector3(x, 0.38, -3.30), Vector3(0.14, 0.79, 0.14), POST)
	for corner: Vector2 in [Vector2(-0.27, -1.46), Vector2(-0.27, -3.30), Vector2(1.27, -3.30)]:
		_box(Vector3(corner.x, loft_floor + 0.41, corner.y), Vector3(0.12, 0.82, 0.12), POST, false)
	for height in [0.36, 0.74]:
		_box(Vector3(-0.27, loft_floor + height, -2.4), Vector3(0.11, 0.13, 1.98), SILL, false)
		_box(Vector3(0.5, loft_floor + height, -3.33), Vector3(1.66, 0.13, 0.11), SILL, false)
	_box(Vector3(-0.27, loft_floor + 0.41, -2.4), Vector3(0.14, 0.82, 1.98), POST, true, false)
	_box(Vector3(0.5, loft_floor + 0.41, -3.33), Vector3(1.66, 0.82, 0.14), POST, true, false)


func _chapel() -> void:
	_place("Chapel", Vector3(-1.8, -0.37, -0.8))
	_lamp(Vector3(-3.36, 1.26, 4.63), 1.55, 7.5)
	_lamp(Vector3(-2.83, 1.10, -3.8), 0.87, 9.0)
	for z in [-2.1, -0.8, 0.5, 1.8]:
		for side in [-1, 1]:
			var at := Vector3(-1.8 + side * 1.72, 0.03, z)
			_place("Pew", at)
			_box(at + Vector3.UP * 0.36, Vector3(2.05, 0.73, 0.46), WOOD, true, false)
	_place("Pulpit", Vector3(-1.8, 0.03, -3.85))
	_box(Vector3(-1.8, 0.48, -3.85), Vector3(0.62, 0.89, 0.60), WOOD, true, false)
	for at in [Vector3(4.85, -0.46, 3.0), Vector3(6.35, -0.45, 3.5), Vector3(5.1, -0.20, 5.5)]:
		_place("Headstone", at, deg_to_rad(-12.0))
		_box(at + Vector3.UP * 0.40, Vector3(0.65, 0.83, 0.48), STONE, true, false)
	_lamp(Vector3(8.0, 0.58, 6.4), 0.75, 5.6, true)


func _place(model: String, at: Vector3, yaw := 0.0) -> void:
	var instance := library.get_node(model).duplicate() as Node3D
	instance.position = at
	instance.rotation.y = yaw
	add_child(instance)


func _crate(at: Vector3, yaw := 0.0) -> void:
	_place("Crate", at, yaw)
	_box(at + Vector3.UP * 0.25, Vector3(1.02, 0.50, 0.59), WOOD, true, false, Basis(Vector3.UP, yaw))


func _log_stack(at: Vector3, yaw := 0.0) -> void:
	_place("LogStack", at, yaw)
	_box(at + Vector3.UP * 0.51, Vector3(5.2, 1.04, 1.56), WOOD, true, false, Basis(Vector3.UP, yaw))


func _lamp(at: Vector3, strength: float, radius: float, post := false) -> void:
	if post:
		_box(at - Vector3.UP * 0.40, Vector3(0.14, 0.90, 0.14), POST, false)
	_place("Lantern", at)
	var light := OmniLight3D.new()
	light.position = at + Vector3.UP * 0.28
	light.light_color = Color("#ffbe79")
	light.light_energy = strength
	light.omni_range = radius
	light.omni_attenuation = 1.25
	add_child(light)


func _box(at: Vector3, size: Vector3, color: Color, solid := true, visible_mesh := true,
		orientation := Basis.IDENTITY) -> void:
	if solid:
		var shape := BoxShape3D.new()
		shape.size = size
		var collider := CollisionShape3D.new()
		collider.transform = Transform3D(orientation, at)
		collider.shape = shape
		construction.add_child(collider)
	if not visible_mesh:
		return
	var mesh := BoxMesh.new()
	mesh.size = size
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.transform = Transform3D(orientation, at)
	if not materials.has(color):
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		material.roughness = 0.90
		materials[color] = material
	instance.material_override = materials[color]
	add_child(instance)
