extends RefCounted

const HISTORY := 10
const WINDOW := 180
const WIDTH := 7
const ATTACK := 6
const JUMP_HELD := 1
const JUMP_PRESSED := 2
const CROUCH_HELD := 4
const SPRINT_HELD := 8
const WEAPON_SHIFT := 4
const WEAPON_MASK := 7
const MAX_PLAYER_WEAPON := 4
const MAX_BUTTONS := SPRINT_HELD | (WEAPON_MASK << WEAPON_SHIFT) | CROUCH_HELD | JUMP_PRESSED | JUMP_HELD

# Three button bits report the held weapon. The last field stays zero
# except on a fire edge, which carries the weapon selected at click time.
static func make(seq: int, axis: Vector2, yaw: float, pitch: float, jump: bool, attack: int,
		jump_press := false, crouch := false, selected_weapon := 0, sprint := false) -> PackedFloat32Array:
	var buttons := int(jump) * JUMP_HELD | int(jump_press) * JUMP_PRESSED | int(crouch) * CROUCH_HELD
	buttons |= selected_weapon << WEAPON_SHIFT
	buttons |= int(sprint) * SPRINT_HELD
	return PackedFloat32Array([seq, axis.x, axis.y, yaw, pitch, buttons, attack])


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
		and ((int(command[5]) >> WEAPON_SHIFT) & WEAPON_MASK) <= MAX_PLAYER_WEAPON \
		and command[ATTACK] >= 0 and command[ATTACK] <= MAX_PLAYER_WEAPON and command[ATTACK] == int(command[ATTACK])
