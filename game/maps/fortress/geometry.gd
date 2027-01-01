extends RefCounted
## Read the fortress interior from the High Five tile in memory. Unreal uses
## Z up, clockwise yaw and rotators with 65536 units per revolution.

const Packages = preload("res://game/maps/fortress/packages.gd")
const Record = Packages.Record
const ORIGIN := Vector3(18000, 78000, -4500)
# The seated skeleton's 6-unit cranium is about 0.20 m tall at this scale.
const METERS_PER_UNIT := 0.0325
const FORMATS := {3: Image.FORMAT_DXT1, 7: Image.FORMAT_DXT3, 8: Image.FORMAT_DXT5}

var faces := PackedVector3Array()
var art: Node3D
var placements := {}
var textures: Dictionary[String, Texture2D] = {}
var next_frame: Dictionary[String, String] = {}
var frame_rates: Dictionary[String, float] = {}
var diffuse: Dictionary[String, String] = {
	"fx_e_t.flameset.default_flame_final": "fx_e_t.flameset.de_fire_0000",
	"fx_e_t.flameset.de_fire_glow_shader": "fx_e_t.flameset.de_fire_glow",
	"fx_e_t.watersurfaceshaderset.texoscillator0": "fx_e_t.watersurfaceset.ocean011",
}
var materials: Dictionary[String, StandardMaterial3D] = {}


func build(directory: String, visuals: Node3D) -> bool:
	art = visuals
	return Packages.load_packages(directory, art != null, _read) and not faces.is_empty()


func _read(key: String, type: String, r: Record) -> void:
	key = key.to_lower()
	if type == "Engine.StaticMeshActor" or type == "Engine.Light":
		# Actor execution state precedes its tagged properties.
		r.index()
		r.index()
		r.pos += 12
		r.index()
		var actor := r.properties()
		if actor.Zone == 1 or actor.Zone == 24 or actor.Zone == 26:
			return # Exterior, sky and unrelated structures on the same tile.
		var at := _world(actor.Location)
		if type == "Engine.Light":
			_light(at, actor)
		else:
			var mesh: String = actor.StaticMesh.to_lower()
			if not placements.has(mesh):
				placements[mesh] = []
			var rot: Vector3 = actor.get("Rotation", Vector3.ZERO) * (TAU / 65536.0)
			var basis := Basis.from_euler(Vector3(rot.z, -rot.y, rot.x), EULER_ORDER_YZX)
			var scale: Vector3 = actor.get("DrawScale3D", Vector3.ONE) * actor.get("DrawScale", 1.0)
			var placement := Transform3D(basis * Basis.from_scale(_swap(scale)), at)
			placements[mesh].append([placement, actor.get("bBlockPlayers", true)])
		return
	var fields := r.properties()
	match type:
		"Engine.Model":
			_bsp(r)
		"Engine.StaticMesh":
			if placements.has(key):
				_static_mesh(key, fields.Materials, r)
		"Engine.Texture":
			_texture(key, fields, r)
		"Engine.Shader":
			if fields.has("Diffuse"):
				diffuse[key] = fields.Diffuse.to_lower()


static func _swap(v: Vector3) -> Vector3:
	return Vector3(v.x, v.z, v.y)


static func _world(v: Vector3) -> Vector3:
	return _swap(v - ORIGIN) * METERS_PER_UNIT


func _texture(key: String, fields: Dictionary, r: Record) -> void:
	# Skip the material header, name and shader text before the mip chain.
	r.pos += 37
	var length := r.index()
	r.pos += length + 1
	length = r.index()
	r.pos += length + 4
	var levels := r.data[r.pos]
	r.pos += 1
	var pixels := PackedByteArray()
	for i in levels:
		r.pos += 4
		var size := r.index()
		pixels.append_array(r.data.slice(r.pos, r.pos + size))
		r.pos += size + 10
	var width: int = fields.USize
	var height: int = fields.VSize
	# Rectangular UE2 chains finish when the short edge reaches one.
	# Godot needs the remaining sub-block levels down to 1 x 1.
	var block := 8 if fields.Format == 3 else 16
	while maxi(width, height) >> levels:
		pixels.append_array(pixels.slice(-block))
		levels += 1
	var image := Image.create_from_data(width, height, true, FORMATS[fields.Format], pixels)
	textures[key] = ImageTexture.create_from_image(image)
	if fields.has("AnimNext"):
		next_frame[key] = fields.AnimNext.to_lower()
		frame_rates[key] = fields.get("MaxFrameRate", 0.0)


func _animate(material: StandardMaterial3D, first: String) -> void:
	# All instances of a flame or pool share one material and one clock.
	var frames: Array[Texture2D] = [textures[first]]
	var key := first
	while next_frame.has(key) and textures.has(next_frame[key]):
		key = next_frame[key]
		if frames.has(textures[key]):
			break
		frames.append(textures[key])
	var period := 1.0 / frame_rates[first]
	var owner := art
	owner.ready.connect(func() -> void:
		var loop := owner.create_tween().set_loops()
		for frame in frames:
			loop.tween_callback(material.set_texture.bind(BaseMaterial3D.TEXTURE_ALBEDO, frame))
			loop.tween_interval(period)
	, CONNECT_ONE_SHOT)


func _material(key: String) -> StandardMaterial3D:
	if materials.has(key):
		return materials[key]
	var material := StandardMaterial3D.new()
	material.resource_name = key
	var texture: String = diffuse.get(key, key)
	material.albedo_texture = textures.get(texture)
	material.roughness = 0.95
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if key.begins_with("fx_e_t.flameset."):
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
		material.billboard_keep_scale = true
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
	elif key.begins_with("fx_e_t.watersurfaceshaderset."):
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.roughness = 0.25
	elif diffuse.has(key):
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		material.alpha_scissor_threshold = 0.32
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
	if frame_rates.get(texture, 0.0) > 0.0:
		_animate(material, texture)
	materials[key] = material
	return material


func _light(at: Vector3, fields: Dictionary) -> void:
	var light := OmniLight3D.new()
	light.position = at
	light.light_color = Color.from_hsv(fields.get("LightHue", 0) / 255.0,
		1.0 - fields.get("LightSaturation", 255) / 255.0, 1.0)
	light.omni_range = clampf(fields.get("LightRadius", 16.0) * 40.0, 200.0, 1200.0) * METERS_PER_UNIT
	light.light_energy = fields.get("LightBrightness", 64.0) / 160.0
	light.omni_attenuation = 1.5
	light.distance_fade_enabled = true
	light.distance_fade_begin = 3200 * METERS_PER_UNIT
	light.distance_fade_length = 1200 * METERS_PER_UNIT
	art.add_child(light)


class BspSurface:
	var material: String
	var flags: int
	var base: Vector3
	var normal: Vector3
	var u: Vector3
	var v: Vector3

	func _init(r: Record, points: PackedVector3Array, axes: PackedVector3Array) -> void:
		material = r.objects[r.index()].to_lower()
		flags = r.data.decode_u32(r.pos)
		r.pos += 4
		base = points[r.index()]
		normal = axes[r.index()]
		u = axes[r.index()]
		v = axes[r.index()]
		r.index() # Brush polygon
		r.index() # Owner
		r.pos += 24 # Plane and lightmap settings


func _bsp(r: Record) -> void:
	r.pos += 41 # Primitive bounds
	var axes := r.vectors()
	var points := r.vectors()
	var nodes: Array[Vector4i] = []
	for i in r.index():
		r.pos += 25 # Partition plane, zone mask and flags
		var first := r.index()
		var surface := r.index()
		for link in 5:
			r.index()
		r.pos += 32
		r.index()
		var zone := r.index()
		var count := r.data[r.pos]
		r.pos += 21
		if zone > 1 and count >= 3:
			nodes.append(Vector4i(first, surface, zone, count))
	var surfaces: Array[BspSurface] = []
	for i in r.index():
		surfaces.append(BspSurface.new(r, points, axes))
	var vertices := PackedInt32Array()
	vertices.resize(r.index())
	for i in vertices.size():
		vertices[i] = r.index()
		r.index() # Shared edge
	var batches := {}
	for node in nodes:
		var surface := surfaces[node.y]
		if not surface.material.begins_with("oren_hed_t2."):
			continue
		# The portal into the exterior is the only exit. Close it with stone.
		var entrance := node.z == 15 and surface.flags & 1 and points[vertices[node.x]].x > 27780
		if surface.flags & 1 and not entrance:
			continue
		var material := "oren_hed_t2.hed_wall02" if entrance else surface.material
		var batch: SurfaceTool
		var size: Vector2
		if art:
			# Group by room and material so each room gets its own local lights.
			var group := str(node.z) + material
			if not batches.has(group):
				batch = SurfaceTool.new()
				batch.begin(Mesh.PRIMITIVE_TRIANGLES)
				batch.set_material(_material(material))
				batches[group] = batch
			batch = batches[group]
			size = textures[material].get_size()
		var first := points[vertices[node.x]]
		for j in range(2, node.w):
			var second := points[vertices[node.x + j - 1]]
			var third := points[vertices[node.x + j]]
			if (second - first).cross(third - first).length_squared() < 0.01:
				continue
			for point: Vector3 in [first, second, third]:
				var position := _world(point)
				if not (surface.flags & 8) or entrance:
					faces.append(position)
				if art:
					var delta := point - surface.base
					batch.set_uv(Vector2(delta.dot(surface.u), delta.dot(surface.v)) / size)
					batch.set_normal(_swap(surface.normal))
					batch.add_vertex(position)
	for batch: SurfaceTool in batches.values():
		var part := MeshInstance3D.new()
		part.mesh = batch.commit()
		art.add_child(part)
	if art:
		# The solid BSP alone hides most adjoining rooms and their props.
		var indices := PackedInt32Array()
		indices.resize(faces.size())
		for i in indices.size():
			indices[i] = i
		var walls := ArrayOccluder3D.new()
		walls.set_arrays(faces, indices)
		var occluder := OccluderInstance3D.new()
		occluder.occluder = walls
		art.add_child(occluder)


func _static_mesh(key: String, slots: Array, r: Record) -> void:
	r.pos += 41
	var sections: Array[Vector2i] = []
	for i in r.index():
		var start := r.data.decode_u16(r.pos + 4)
		var count := r.data.decode_u16(r.pos + 12) * 3
		sections.append(Vector2i(start, count))
		r.pos += 14
	r.pos += 25 # Local bounding box
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	for i in r.index():
		var vertex := Vector3(r.data.decode_float(r.pos), r.data.decode_float(r.pos + 4), r.data.decode_float(r.pos + 8))
		vertices.append(_swap(vertex) * METERS_PER_UNIT)
		r.pos += 12
		if art:
			normals.append(_swap(Vector3(r.data.decode_float(r.pos), r.data.decode_float(r.pos + 4), r.data.decode_float(r.pos + 8))))
		r.pos += 12
	r.pos += 4
	for i in 2:
		var colors := r.index()
		r.pos += colors * 4 + 4
	var uv := PackedVector2Array()
	for channel in r.index():
		var length := r.index() * 8
		if art and channel == 0:
			uv = r.data.slice(r.pos, r.pos + length).to_vector2_array()
		r.pos += length + 8
	r.index() # Index count
	var mesh := ArrayMesh.new() if art else null
	var collision := PackedVector3Array()
	for i in sections.size():
		var span := sections[i]
		if not span.y:
			continue
		var indices := PackedInt32Array()
		indices.resize(span.y)
		# Reading the triangle list backwards reverses winding after swapping Y and Z.
		for j in span.y:
			indices[j] = r.data.decode_u16(r.pos + (span.x + span.y - 1 - j) * 2)
		# These thin floor ornaments overlap the BSP and can snag the hull at their edges.
		if key.begins_with("oren_hed_s.") and key != "oren_hed_s.hed_deco17" and slots[i].get("EnableCollision", true):
			for id in indices:
				collision.append(vertices[id])
		if art:
			var arrays := []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = vertices
			arrays[Mesh.ARRAY_NORMAL] = normals
			arrays[Mesh.ARRAY_TEX_UV] = uv
			arrays[Mesh.ARRAY_INDEX] = indices
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			mesh.surface_set_material(mesh.get_surface_count() - 1, _material(slots[i].Material.to_lower()))
	for actor: Array in placements[key]:
		var transform: Transform3D = actor[0]
		if actor[1] and not collision.is_empty():
			faces.append_array(transform * collision)
		if art:
			var part := MeshInstance3D.new()
			part.mesh = mesh
			part.transform = transform
			part.visibility_range_end = 6500 * METERS_PER_UNIT
			art.add_child(part)
