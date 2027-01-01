extends RefCounted


static func strip_indices(f: PackedByteArray, start: int, count: int) -> PackedInt32Array:
	var indices := PackedInt32Array()
	var a := 65535
	var b := 65535
	var flip := false
	for pos in range(start, start + count * 2, 2):
		var c := f.decode_u16(pos)
		if c == 65535:
			a = 65535
			b = 65535
			flip = false
			continue
		if a != 65535:
			if a != b and b != c and c != a:
				indices.append(a if flip else b)
				indices.append(b if flip else a)
				indices.append(c)
			flip = not flip
		a = b
		b = c
	return indices


static func filename(f: PackedByteArray, pointer: int) -> String:
	var start := f.decode_u32(pointer)
	var end := start
	while f.decode_u16(end) != 0:
		end += 2
	return f.slice(start, end).get_string_from_utf16().replace("\\", "/").get_file()
