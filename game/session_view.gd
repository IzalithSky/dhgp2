extends Node3D

const TICKS_PER_SECOND := 60.0
const INTERPOLATION_TICKS := 6.0
const HALF_HEIGHT := 0.85

var frames: Array[Array] = []
var clock := -1.0
var actors := {}
var projectiles := {}
var traces := {}


func push(tick: int, own: int, roster: Dictionary, rows: Dictionary, shots: Dictionary, beams: Dictionary) -> void:
	var poses := {}
	for id in rows:
		if id == own or not roster.has(id):
			continue
		var row: Array = rows[id]
		if not actors.has(id):
			var color: Color = [Color("#9eb7f2"), Color("#ef9673"), Color("#d9b366")][roster[id]]
			var hull := BoxMesh.new()
			hull.size = Vector3(0.7, 1.7, 0.7)
			var shape := _mesh(hull, color)
			var face := BoxMesh.new()
			face.size = Vector3(0.38, 0.16, 0.06)
			var marker := _mesh(face, Color("#142332"), shape)
			marker.position = Vector3(0, HALF_HEIGHT - 0.25, -0.36)
			actors[id] = shape
		actors[id].visible = row[3] > 0
		poses[id] = [row[0][0], row[1]]
	_prune(actors, poses)

	for id in shots:
		if not projectiles.has(id):
			var sphere := SphereMesh.new()
			sphere.radius = 0.12
			sphere.height = 0.24
			projectiles[id] = _mesh(sphere, Color("#ffcb70"), null, true)
	_prune(projectiles, shots)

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
		var shape := _mesh(line, Color("#ffb777") if beam[3] == 3 else Color("#b3efff"), null, true)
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
		var a: Array = first[1].get(id, frames.back()[1][id])
		var b: Array = second[1].get(id, a)
		actors[id].position = a[0].lerp(b[0], weight)
		actors[id].rotation.y = lerp_angle(a[1], b[1], weight)
	for id in projectiles:
		var a: Vector3 = first[2].get(id, frames.back()[2][id])
		var b: Vector3 = second[2].get(id, a)
		projectiles[id].position = a.lerp(b, weight)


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
