extends RefCounted

const HISTORY := 10
const WINDOW := 180
const WIDTH := 8

# One axis pair, view angles, jump state, profile, and optional attack edge per sequence.
static func make(seq: int, axis: Vector2, yaw: float, pitch: float, jump: bool, profile: int, attack: int) -> PackedFloat32Array:
	return PackedFloat32Array([seq, axis.x, axis.y, yaw, pitch, int(jump), profile, attack])


static func valid(command: PackedFloat32Array) -> bool:
	if command.size() != WIDTH:
		return false
	for value in command:
		if not is_finite(value):
			return false
	return command[0] == int(command[0]) and command[0] >= 1 and command[0] < 16777216 \
		and absf(command[1]) <= 1.0 and absf(command[2]) <= 1.0 \
		and absf(command[3]) <= 3.142 and absf(command[4]) <= 1.551 \
		and command[5] in [0.0, 1.0] and command[6] in [0.0, 1.0] \
		and command[7] in [0.0, 1.0, 2.0, 3.0]
