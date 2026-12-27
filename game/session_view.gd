extends Node3D

const Weapon = preload("res://game/weapon.gd")
const Motor = preload("res://game/motor.gd")
const Arena = preload("res://game/arena.gd")
const CombatArt = preload("res://game/combat_art.gd")
const MobArt = preload("res://game/mob_art.gd")

const TICKS_PER_SECOND := 60.0
const INTERPOLATION_TICKS := 6.0
const CORPSE_FALL_SECONDS := 0.52
const STEP_CAMERA_SECONDS := 0.05
# Leave the descending camera below the top of the crouched hull.
const STEP_CAMERA_HEADROOM := 0.17

var frames: Array[Array] = []
var clock := -1.0
var actors := {}
var weapons: Dictionary[int, Weapon] = {}
var mobs: Dictionary[int, MobArt] = {}
var seen_shot := {}
var projectiles := {}
var projectile_samples := {}
var projectile_ends := {}
var traces := {}
var local_position := Vector3.ZERO
var local_grounded := false
var local_life := 0
var step_camera_offset := 0.0


func sample_local_step(motor: Motor, life: int) -> void:
	var travel := motor.position - local_position
	var flat := Motor.horizontal(travel)
	if life != local_life or flat.length() > Motor.BODY_WIDTH or absf(travel.y) > Motor.STEP_HEIGHT:
		step_camera_offset = 0.0
	elif local_grounded and motor.grounded:
		# Subtract the vertical travel accounted for by the floor's slope.
		var rise := travel.dot(motor.ground_normal) / motor.ground_normal.y
		if absf(rise) > 0.05:
			step_camera_offset = clampf(step_camera_offset - rise, -Motor.STEP_HEIGHT, STEP_CAMERA_HEADROOM)
	local_position = motor.position
	local_grounded = motor.grounded
	local_life = life


func smooth_camera_step(delta: float) -> float:
	step_camera_offset *= exp(-delta / STEP_CAMERA_SECONDS)
	return step_camera_offset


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
			if roster[id] != Arena.Kind.PLAYER:
				var mob := MobArt.new()
				actor.add_child(mob)
				if mob.equip(roster[id] == Arena.Kind.RANGED_AI):
					mobs[id] = mob
					shape.hide()
					held.hide()
				else:
					mob.queue_free()
		var crouch := float(bool(int(row[0][3]) & Motor.CROUCH_STATE))
		var speed := Motor.horizontal(row[0][1]).length()
		poses[id] = [row[0][0], row[1], row[2], crouch, row[3] > 0, row[5], row[4], row[6], speed, row[7]]
	_prune(actors, poses)
	for id in weapons.keys():
		if not poses.has(id):
			weapons.erase(id)
			mobs.erase(id)
			seen_shot.erase(id)

	for id in shots:
		projectile_samples[id] = [tick, shots[id]]
		if not projectiles.has(id):
			var shot: Array = shots[id]
			var model := CombatArt.instantiate("arrow") if shot[4] else null
			if model:
				add_child(model)
				model.hide()
				var direction: Vector3 = shot[3]
				if not direction.is_zero_approx():
					model.basis = Basis.looking_at(direction, Vector3.FORWARD if absf(direction.y) > 0.99 else Vector3.UP)
				projectiles[id] = model
			elif shot[4]:
				var sphere := SphereMesh.new()
				sphere.radius = 0.12
				sphere.height = 0.24
				projectiles[id] = _mesh(sphere, Weapon.PROJECTILE_COLOR, null, true)
			else:
				var streak := BoxMesh.new()
				streak.size = Vector3(0.015, 0.015, 0.24)
				projectiles[id] = _mesh(streak, Weapon.TRACER_COLOR, null, true)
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
		var tint := Color("#e6b5ff") if beam[3] == Arena.Attack.MELEE else Weapon.TRACER_COLOR
		if beam[3] == Arena.Attack.BOW:
			tint = Weapon.PROJECTILE_COLOR
		var shape := _mesh(line, tint, null, true)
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
		# Lifetimes switch at the snapshot boundary, including when all death
		# snapshots were lost. Preserve the old corpse until the new life begins.
		if weight >= 1.0:
			a = b
		elif a.is_empty() or not a[4] or not b[4] or a[5] != b[5]:
			b = a
		actor.visible = not a.is_empty() and (a[4] or not a[9].is_empty())
		if not actor.visible:
			continue
		var body_position: Vector3 = a[0].lerp(b[0], weight)
		actor.rotation.y = lerp_angle(a[1], b[1], weight)
		var crouch := lerpf(a[3], b[3], weight)
		if not a[4]:
			var death: Array = a[9]
			var elapsed := maxf(0.0, (clock - death[0]) / TICKS_PER_SECOND)
			var progress := smoothstep(0.0, CORPSE_FALL_SECONDS, elapsed)
			actor.position = body_position
			actor.position.y = lerpf(body_position.y, death[1] + Motor.STANDING_HEIGHT * 0.5, progress)
			_present_corpse(id, actor, crouch, progress)
			continue
		actor.position = body_position
		if mobs.has(id):
			mobs[id].present(delta, lerpf(a[8], b[8], weight), crouch, a[5], a[7], clock)
		else:
			var held := weapons[id]
			held.show()
			held.select(a[6])
			held.rotation.x = lerpf(a[2], b[2], weight)
			held.position.y = Motor.EYE.y - crouch * Motor.EYE_DROP
			if a[7] >= 0 and a[7] != seen_shot.get(id, -1) and a[7] <= clock:
				seen_shot[id] = a[7]
				if clock - a[7] < 12.0:
					held.play_attack(a[6])
			var hull := actor.get_node("Hull") as MeshInstance3D
			hull.rotation = Vector3.ZERO
			hull.scale.y = 1.0 - crouch * Motor.HEIGHT_CHANGE / Motor.STANDING_HEIGHT
			hull.position.y = -crouch * Motor.HEIGHT_CHANGE * 0.5
	for id in projectiles.keys():
		var projectile: Node3D = projectiles[id]
		if projectile_ends.has(id) and projectile_ends[id] <= clock:
			projectile.queue_free()
			projectiles.erase(id)
			projectile_samples.erase(id)
			projectile_ends.erase(id)
			continue
		var latest: Array = projectile_samples[id][1]
		var born: int = latest[2]
		var direction: Vector3 = latest[3]
		if not direction.is_zero_approx():
			projectile.basis = Basis.looking_at(direction, Vector3.FORWARD if absf(direction.y) > 0.99 else Vector3.UP)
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


func _present_corpse(id: int, actor: Node3D, crouch: float, progress: float) -> void:
	if mobs.has(id):
		mobs[id].present_death(crouch, progress)
		return
	weapons[id].hide()
	var hull := actor.get_node("Hull") as MeshInstance3D
	var angle := PI * 0.5 * progress
	var height := Motor.STANDING_HEIGHT - crouch * Motor.HEIGHT_CHANGE
	hull.scale.y = height / Motor.STANDING_HEIGHT
	hull.rotation.x = angle
	# The box tips from its feet and rests on its back above the floor.
	hull.position = Vector3(0.0,
		-Motor.STANDING_HEIGHT * 0.5 + height * 0.5 * cos(angle) + Motor.BODY_WIDTH * 0.5 * sin(angle),
		height * 0.5 * sin(angle))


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
