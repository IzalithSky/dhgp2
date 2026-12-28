extends "res://game/arena.gd"

const EXIT_X := 4.0
const DOORWAY_DEPTH := 1.5
const FLOOR_Z := 8.0
const THROAT_HALF_WIDTH := 0.65
const WALL_HEIGHT := 2.4
const TARGET_X := 11.0
const TARGET_Z := 6.5
const TEAL := Color("#48d9df")
const AMBER := Color("#f6ac55")
const TARGET_COLOR := Color("#dde9f6")
const HIT_COLOR := Color("#ff7a70")
const MARKER_COLOR := Color("#131c27")

var targets: Dictionary[int, int] = {}
var directions: Dictionary[int, int] = {}
var target_hits: Dictionary[int, int] = {}
var proxies: Dictionary[int, Node3D] = {}
var arrows: Dictionary[int, MeshInstance3D] = {}


func _load_map() -> void:
	navigation_region = NavigationRegion3D.new()
	navigation_region.navigation_mesh = _navigation_mesh()
	add_child(navigation_region)

	_box(Vector3(0, -0.5, 0), Vector3(68, 1, FLOOR_Z * 2.0 + 0.5), Color("#252e3a"), true)
	for side in [-1, 1]:
		var color := TEAL if side < 0 else AMBER
		_box(Vector3(side * 17.0, 0.006, 0), Vector3(24.8, 0.012, 15.3), color.darkened(0.82))
		_box(Vector3(side * (EXIT_X - DOORWAY_DEPTH * 0.5), 0.016, 0),
			Vector3(DOORWAY_DEPTH, 0.012, THROAT_HALF_WIDTH * 2.0), color.darkened(0.55))
		_box(Vector3(side * EXIT_X, 0.017, 0), Vector3(0.12, 0.014, THROAT_HALF_WIDTH * 2.0), Color("#c6cfdf"))
		_box(Vector3(0, WALL_HEIGHT * 0.5, side * (THROAT_HALF_WIDTH + 0.30)),
			Vector3(2.0 * EXIT_X, WALL_HEIGHT, 0.60), Color("#526075"), true)
		_box(Vector3(0, WALL_HEIGHT * 0.5, side * 4.68),
			Vector3(2.0 * EXIT_X, WALL_HEIGHT, 6.86), Color("#394658"), true)
		_box(Vector3(0, WALL_HEIGHT, side * (THROAT_HALF_WIDTH + 0.15)),
			Vector3(2.0 * EXIT_X, 0.04, 0.07), Color("#dbc68c"))
		for stripe in range(7, 32, 4):
			_box(Vector3(side * stripe, 0.017, 0), Vector3(1, 0.014, 0.045), color.darkened(0.4))


static func _navigation_mesh() -> NavigationMesh:
	var mesh := NavigationMesh.new()
	var vertices := PackedVector3Array()
	for z in [-FLOOR_Z + 0.4, -0.24, 0.24, FLOOR_Z - 0.4]:
		for x in [-33.0, -EXIT_X, EXIT_X, 33.0]:
			vertices.append(Vector3(x, 0, z))
	mesh.vertices = vertices
	# Fan out from each doorway. Extending the narrow passage strip to the
	# back walls can send a route to a far corner before it enters the passage.
	mesh.add_polygon(PackedInt32Array([0, 12, 9, 5]))
	mesh.add_polygon(PackedInt32Array([12, 13, 9]))
	mesh.add_polygon(PackedInt32Array([0, 5, 1]))
	mesh.add_polygon(PackedInt32Array([5, 9, 10, 6]))
	mesh.add_polygon(PackedInt32Array([6, 10, 15, 3]))
	mesh.add_polygon(PackedInt32Array([10, 14, 15]))
	mesh.add_polygon(PackedInt32Array([2, 6, 3]))
	return mesh


static func target_feet(side: int) -> Vector3:
	return Vector3(side * TARGET_X, 0, TARGET_Z)


func populate(count: int, one_way: bool) -> void:
	var height := Motor.STANDING_HEIGHT * 0.5 + 0.02
	for side in [-1, 1]:
		var target_id: int = 1 if side < 0 else 2
		add_actor(target_id, Kind.PLAYER, target_feet(side) + Vector3.UP * height)
		_add_proxy(target_id, TARGET_COLOR)
	# Alternate complete melee/archer pairs between the two starting rooms.
	var slots := {-1: 0, 1: 0}
	var id := -1
	for pair in count >> 1:
		var side := -1 if one_way or pair % 2 == 0 else 1
		for kind in [Kind.MELEE_AI, Kind.RANGED_AI]:
			var slot: int = slots[side]
			var row := slot >> 3
			var column := slot % 8
			var spawn := Vector3(side * (13.5 + row * 1.55), height, (column - 3.5) * 1.55)
			if one_way:
				spawn = Vector3(-10.0 - (slot % 16) * 1.1, height, (slot >> 4) * 1.45)
			add_actor(id, kind, spawn)
			targets[id] = 2 if side < 0 else 1
			directions[id] = -side
			_add_proxy(id, TEAL if side < 0 else AMBER)
			slots[side] += 1
			id -= 1


func _mob_target(actor: Actor) -> Actor:
	var id: int = actor.motor.solid_body.get_meta("actor_id")
	return actors.get(targets.get(id, 0))


func _damage_hit(hit: Dictionary, weapon: int, attacker := 0, damage_from := Vector3.ZERO) -> int:
	var id := super._damage_hit(hit, weapon, attacker, damage_from)
	if id > 0:
		target_hits[weapon] = target_hits.get(weapon, 0) + 1
	return id


func _eliminate(actor: Actor, attacker := 0) -> void:
	if actor.kind == Kind.PLAYER:
		actor.health = 1
		return
	super._eliminate(actor, attacker)


func show_actors() -> void:
	for id in proxies:
		var actor := actors[id]
		var proxy := proxies[id]
		proxy.visible = actor.health > 0
		proxy.position = actor.motor.position
		proxy.rotation.y = actor.yaw
		var hull := proxy.get_child(0) as MeshInstance3D
		if id > 0:
			var hit := actor.damage_tick >= 0 and tick_number - actor.damage_tick < 10
			hull.material_override.albedo_color = HIT_COLOR if hit else TARGET_COLOR
		elif actor.kind == Kind.RANGED_AI:
			var marker := proxy.get_child(1) as MeshInstance3D
			var role := proxy.get_node("Role") as Label3D
			var drawing := actor.nav.windup_until > tick_number
			marker.material_override.albedo_color = Weapon.PROJECTILE_COLOR if drawing else MARKER_COLOR
			role.modulate = Weapon.PROJECTILE_COLOR if drawing else Color.WHITE
	for id in arrows.keys():
		if not projectiles.has(id):
			arrows[id].queue_free()
			arrows.erase(id)
	for id in projectiles:
		var shot := projectiles[id]
		if not arrows.has(id):
			arrows[id] = _box(shot.position, Vector3(0.06, 0.06, 0.6), Weapon.PROJECTILE_COLOR)
			arrows[id].material_override.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		var arrow := arrows[id]
		arrow.position = shot.position
		arrow.look_at(shot.position + shot.velocity)


func _add_proxy(id: int, tint: Color) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var proxy := Node3D.new()
	add_child(proxy)
	proxies[id] = proxy
	var hull := _box(Vector3.ZERO, Vector3(Motor.BODY_WIDTH, Motor.STANDING_HEIGHT, Motor.BODY_WIDTH), tint)
	hull.reparent(proxy, false)
	if id < 0:
		var ranged := actors[id].kind == Kind.RANGED_AI
		var marker := _box(Vector3(0, 0.45, -0.37), Vector3(0.40 if ranged else 0.18, 0.18, 0.05), MARKER_COLOR)
		marker.reparent(proxy, false)
		var role := Label3D.new()
		role.name = "Role"
		role.text = "A" if ranged else "M"
		role.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		role.position.y = Motor.STANDING_HEIGHT * 0.5 + 0.16
		role.font_size = 64
		role.pixel_size = 0.009
		role.outline_size = 16
		role.outline_modulate = MARKER_COLOR
		proxy.add_child(role)


func _box(at: Vector3, size: Vector3, color: Color, solid := false) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.position = at
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.88
	visual.material_override = material
	add_child(visual)
	if solid:
		var body := StaticBody3D.new()
		body.collision_layer = Motor.WORLD_LAYER
		visual.add_child(body)
		var collision := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = size
		collision.shape = box
		body.add_child(collision)
	return visual
