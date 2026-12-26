extends Node3D

const Weapon = preload("res://game/weapon.gd")
const Motor = preload("res://game/motor.gd")
const Arena = preload("res://game/arena.gd")

const TICKS_PER_SECOND := 60.0
const INTERPOLATION_TICKS := 6.0

var frames: Array[Array] = []
var clock := -1.0
var actors := {}
var weapons: Dictionary[int, Weapon] = {}
var projectiles := {}
var projectile_samples := {}
var projectile_ends := {}
var traces := {}


func push(tick: int, own: int, roster: Dictionary, rows: Dictionary, shots: Dictionary, beams: Dictionary) -> void:
	var poses := {}
	for id in rows:
		if id == own or not roster.has(id):
			continue
		var row: Array = rows[id]
		if not actors.has(id):
			var color: Color = [Color("#3399fa"), Color("#e84b31"), Color("#ff883d")][roster[id]]
			var hull := BoxMesh.new()
			hull.size = Vector3(Motor.BODY_WIDTH, Motor.STANDING_HEIGHT, Motor.BODY_WIDTH)
			var actor := Node3D.new()
			actor.hide()
			add_child(actor)
			var shape := _mesh(hull, color, actor)
			shape.name = "Hull"
			var face := BoxMesh.new()
			face.size = Vector3(0.38, 0.16, 0.06)
			var marker := _mesh(face, Color("#e0e7ed"), shape)
			marker.position = Vector3(0, Motor.STANDING_HEIGHT * 0.5 - 0.25, -0.36)
			actors[id] = actor
			var held := Weapon.new()
			held.position = Motor.EYE
			actor.add_child(held)
			weapons[id] = held
		var crouch := float(bool(int(row[0][3]) & Motor.CROUCH_STATE))
		poses[id] = [row[0][0], row[1], row[2], crouch, row[3] > 0, row[6], row[5]]
	_prune(actors, poses)
	for id in weapons.keys():
		if not poses.has(id):
			weapons.erase(id)

	for id in shots:
		projectile_samples[id] = [tick, shots[id]]
		if not projectiles.has(id):
			var sphere := SphereMesh.new()
			sphere.radius = 0.12
			sphere.height = 0.24
			projectiles[id] = _mesh(sphere, Weapon.PROJECTILE_COLOR, null, true)
	for id in projectiles:
		if not shots.has(id) and not projectile_ends.has(id):
			projectile_ends[id] = tick

	for id in beams:
		if traces.has(id):
			continue
		var beam: Array = beams[id]
		var start: Vector3 = beam[0]
		var end: Vector3 = beam[1]
		if start.distance_squared_to(end) < 0.0001:
			continue
		var line := BoxMesh.new()
		line.size = Vector3(0.025, 0.025, start.distance_to(end))
		var shape := _mesh(line, Weapon.PROJECTILE_COLOR if beam[3] == Arena.Attack.PROJECTILE else Color("#e6b5ff"), null, true)
		shape.position = (start + end) / 2.0
		shape.look_at(end, Vector3.FORWARD if absf((end - start).normalized().y) > 0.99 else Vector3.UP)
		traces[id] = shape
	_prune(traces, beams)

	frames.append([tick, poses, shots])
	if frames.size() > 32:
		frames.pop_front()
	if clock < 0.0:
		clock = tick - INTERPOLATION_TICKS


func _process(delta: float) -> void:
	if frames.is_empty():
		return
	var newest: int = frames.back()[0]
	var target := newest - INTERPOLATION_TICKS
	if absf(clock - target) > 18.0:
		clock = target
	clock = minf(newest, clock + delta * (TICKS_PER_SECOND + clampf((target - clock) * 3.0, -15.0, 15.0)))
	while frames.size() > 2 and frames[1][0] <= clock:
		frames.pop_front()
	var first: Array = frames[0]
	var second: Array = frames[1] if frames.size() > 1 else first
	var weight := clampf((clock - first[0]) / maxf(second[0] - first[0], 1.0), 0.0, 1.0)
	for id in actors:
		var actor: Node3D = actors[id]
		var a: Array = first[1].get(id, [])
		var b: Array = second[1].get(id, a)
		# Lifetimes and visibility switch at the snapshot boundary. Never blend
		# through a death or across two lives, even if every death packet was lost.
		if weight >= 1.0:
			a = b
		elif a.is_empty() or not a[4] or not b[4] or a[5] != b[5]:
			b = a
		actor.visible = not a.is_empty() and a[4]
		if not actor.visible:
			continue
		actor.position = a[0].lerp(b[0], weight)
		actor.rotation.y = lerp_angle(a[1], b[1], weight)
		weapons[id].select(a[6])
		weapons[id].rotation.x = lerpf(a[2], b[2], weight)
		var crouch := lerpf(a[3], b[3], weight)
		var hull := actor.get_node("Hull") as MeshInstance3D
		hull.scale.y = 1.0 - crouch * Motor.HEIGHT_CHANGE / Motor.STANDING_HEIGHT
		hull.position.y = -crouch * Motor.HEIGHT_CHANGE * 0.5
		weapons[id].position.y = Motor.EYE.y - crouch * Motor.EYE_DROP
	for id in projectiles.keys():
		var projectile: MeshInstance3D = projectiles[id]
		if projectile_ends.has(id) and projectile_ends[id] <= clock:
			projectile.queue_free()
			projectiles.erase(id)
			projectile_samples.erase(id)
			projectile_ends.erase(id)
			continue
		var latest: Array = projectile_samples[id][1]
		var born: int = latest[2]
		projectile.visible = clock >= born
		if not projectile.visible:
			projectile.position = latest[1]
		elif first[2].has(id):
			var a: Array = first[2][id]
			var b: Array = second[2].get(id, a)
			projectile.position = a[0].lerp(b[0], weight)
		else:
			# The first received sample may be several ticks past the muzzle.
			var sample: Array = second[2].get(id, latest)
			var sample_tick: int = second[0] if second[2].has(id) else projectile_samples[id][0]
			var flight := clampf((clock - born) / maxf(sample_tick - born, 1.0), 0.0, 1.0)
			projectile.position = sample[1].lerp(sample[0], flight)


func _prune(nodes: Dictionary, present: Dictionary) -> void:
	for id in nodes.keys():
		if not present.has(id):
			nodes[id].queue_free()
			nodes.erase(id)


func _mesh(mesh: Mesh, tint: Color, parent: Node3D = null, unlit := false) -> MeshInstance3D:
	var render := MeshInstance3D.new()
	var material := StandardMaterial3D.new()
	material.albedo_color = tint
	if unlit:
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	render.mesh = mesh
	render.material_override = material
	if parent:
		parent.add_child(render)
	else:
		add_child(render)
	return render
