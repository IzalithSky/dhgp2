extends RefCounted
## Single-block hk_2010.2 spline clips in the two verified PC animation binders.
## Bake once per model. Motion across the map comes from the server, so omit
## hkaDefaultAnimatedReferenceFrame and keep the skeletal tracks in place.

const Archive = preload("res://game/maps/parish/archive.gd")
const BINDERS := {
	"c2500": "b418b9e9531508ffb721709ea5c687d3293bbe3b9272706fabefac27c95e71d3",
	"c2550": "4108f8cf18b7c2c8ca243aff024592bd4400d827c0de361af5f2d3b1c3f9546e",
}
const FPS := 30.0

var data: PackedByteArray
var cursor: int
var frames: int


func load_clips(archive: Archive, id: String, skeleton: Skeleton3D) -> AnimationLibrary:
	var packed := archive.read_file("/chr/%s.anibnd.dcx" % id)
	if not Archive.matches([packed], BINDERS[id]):
		return null
	var binder := Archive.unpack(packed)
	var clips := {
		"a00_0000": &"idle",
		"a00_0200": &"walk",
		"a00_0500": &"run",
		"a02_3000" if id == "c2500" else "a01_3000": &"attack",
	}
	var library := AnimationLibrary.new()
	for i in binder.decode_u32(16):
		var entry := 32 + i * 24
		var start := binder.decode_u32(entry + 16)
		var path := binder.slice(start, binder.find(0, start)).get_string_from_ascii()
		var name := path.replace("\\", "/").get_file().get_basename()
		if not clips.has(name):
			continue
		var offset := binder.decode_u32(entry + 8)
		var animation := _decode(binder.slice(offset, offset + binder.decode_u32(entry + 4)), skeleton)
		if clips[name] != &"attack":
			animation.loop_mode = Animation.LOOP_LINEAR
		library.add_animation(clips[name], animation)
	return library if library.get_animation_list().size() == clips.size() else null


func _decode(hkx: PackedByteArray, skeleton: Skeleton3D) -> Animation:
	var base := hkx.decode_u32(180)
	var pointers: Dictionary[int, int] = {}
	for pos in range(base + hkx.decode_u32(184), base + hkx.decode_u32(188), 8):
		pointers[hkx.decode_u32(pos)] = base + hkx.decode_u32(pos + 4)
	# Spline object at +208, annotation names in bone order at +352.
	frames = hkx.decode_u32(base + 248)
	var count := hkx.decode_u32(base + 224)
	data = hkx.slice(pointers[324], pointers[324] + hkx.decode_u32(base + 328))
	cursor = count * 4
	var animation := Animation.new()
	animation.length = (frames - 1) / FPS
	var master: Array[Transform3D] = []
	for i in count:
		var start := pointers[352 + i * 16]
		var bone := hkx.slice(start, hkx.find(0, start)).get_string_from_ascii()
		var positions := _channel(data[i * 4 + 1], false)
		var rotations := _channel(data[i * 4 + 2], true)
		# Scale is unit or near-unit on the character. The bow clip's arrow
		# visibility is keyed to the authoritative release instead.
		_channel(data[i * 4 + 3], false)
		var index := skeleton.find_bone(bone)
		if index < 0:
			continue
		var path := NodePath("Skeleton3D:" + bone)
		var position_track := -1
		var rotation_track := -1
		if i > 0:
			position_track = animation.add_track(Animation.TYPE_POSITION_3D)
			rotation_track = animation.add_track(Animation.TYPE_ROTATION_3D)
			animation.track_set_path(position_track, path)
			animation.track_set_path(rotation_track, path)
		var sample_count := frames if i < 2 else maxi(positions.size(), rotations.size())
		for frame in sample_count:
			var p := positions[mini(frame, positions.size() - 1)]
			var q := rotations[mini(frame, rotations.size() - 1)]
			var origin := Vector3(p.x, p.y, -p.z)
			var rotation := Quaternion(-q.x, -q.y, q.z, q.w).normalized()
			# HKX parents Pelvis to Master. FLVER makes Pelvis a root.
			if i == 0:
				master.append(Transform3D(Basis(rotation), origin))
				continue
			if i == 1:
				origin = master[frame] * origin
				rotation = master[frame].basis.get_rotation_quaternion() * rotation
			if i == 1 or positions.size() > 1 or frame == 0:
				animation.position_track_insert_key(position_track, frame / FPS, origin)
			if i == 1 or rotations.size() > 1 or frame == 0:
				animation.rotation_track_insert_key(rotation_track, frame / FPS, rotation)
	return animation


func _channel(mask: int, rotation: bool) -> PackedVector4Array:
	var dynamic := mask >> 4
	var count := 1
	var degree := 0
	var knots := PackedByteArray()
	if dynamic:
		count = data.decode_u16(cursor) + 1
		degree = data[cursor + 2]
		cursor += 3
		knots = data.slice(cursor, cursor + count + degree + 1)
		cursor += knots.size()
	var points := PackedVector4Array()
	if rotation:
		for i in count:
			points.append(_quaternion() if mask else Vector4(0, 0, 0, 1))
	else:
		cursor = (cursor + 3) & ~3
		var low := Vector4.ZERO
		var step := Vector4.ZERO
		for axis in 3:
			if (dynamic | mask) & (1 << axis):
				low[axis] = data.decode_float(cursor)
				cursor += 4
			if dynamic & (1 << axis):
				step[axis] = (data.decode_float(cursor) - low[axis]) / 65535.0
				cursor += 4
		for i in count:
			var point := low
			for axis in 3:
				if dynamic & (1 << axis):
					point[axis] += step[axis] * data.decode_u16(cursor)
					cursor += 2
			points.append(point)
	cursor = (cursor + 3) & ~3
	if count == 1:
		return points
	# Evaluate each integer frame with de Boor's algorithm. Godot interpolates
	# the resulting positions and unit quaternions at presentation time.
	var samples := PackedVector4Array()
	var span := degree
	for frame in frames:
		while span + 1 < count and knots[span + 1] <= frame:
			span += 1
		var work := points.slice(span - degree, span + 1)
		for level in range(1, degree + 1):
			for j in range(degree, level - 1, -1):
				var left := knots[span - degree + j]
				var right := knots[span + j - level + 1]
				work[j] = work[j - 1].lerp(work[j], float(frame - left) / (right - left))
		samples.append(work[degree])
	return samples


func _quaternion() -> Vector4:
	# Three signed-offset 12-bit components, omitted axis, then sign.
	var bits := data.decode_u32(cursor) | (data[cursor + 4] << 32)
	cursor += 5
	var omitted := (bits >> 36) & 3
	var value := Vector4.ZERO
	var shift := 0
	for axis in 4:
		if axis != omitted:
			value[axis] = float(((bits >> shift) & 4095) - 2047) / (2047.0 * sqrt(2.0))
			shift += 12
	value[omitted] = sqrt(maxf(0.0, 1.0 - value.length_squared()))
	if bits & (1 << 38):
		value[omitted] *= -1.0
	return value
