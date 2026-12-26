extends RefCounted

const HISTORY := 10
const WINDOW := 180
const WIDTH := 8
const JUMP_HELD := 1
const JUMP_PRESSED := 2
const CROUCH_HELD := 4
const WEAPON_SHIFT := 3
const MAX_BUTTONS := (3 << WEAPON_SHIFT) | CROUCH_HELD | JUMP_PRESSED | JUMP_HELD

# The high button bits report the held weapon. The last field stays zero
# except on a fire edge, which carries the weapon selected at click time.
static func make(seq: int, axis: Vector2, yaw: float, pitch: float, jump: bool, profile: int, attack: int,
		jump_press := false, crouch := false, selected_weapon := 0) -> PackedFloat32Array:
	var buttons := int(jump) * JUMP_HELD | int(jump_press) * JUMP_PRESSED | int(crouch) * CROUCH_HELD
	buttons |= selected_weapon << WEAPON_SHIFT
	return PackedFloat32Array([seq, axis.x, axis.y, yaw, pitch, buttons, profile, attack])


static func valid(command: PackedFloat32Array) -> bool:
	if command.size() != WIDTH:
		return false
	for value in command:
		if not is_finite(value):
			return false
	return command[0] >= 1 and command[0] < 16777216 and command[0] == int(command[0]) \
		and absf(command[1]) <= 1.0 and absf(command[2]) <= 1.0 \
		and absf(command[3]) <= 3.142 and absf(command[4]) <= 1.551 \
		and command[5] >= 0 and command[5] <= MAX_BUTTONS and command[5] == int(command[5]) \
		and command[6] in [0.0, 1.0] and command[7] in [0.0, 1.0, 2.0, 3.0]
