extends RefCounted

const HISTORY := 10
const WINDOW := 180
const Inventory = preload("res://game/inventory.gd")
const WIDTH := 9
const ATTACK := 6
const ITEM := 7
const DESTINATION := 8
const JUMP_HELD := 1
const JUMP_PRESSED := 2
const CROUCH_HELD := 4
const SPRINT_HELD := 8
const WEAPON_SHIFT := 4
const WEAPON_MASK := 7
const RELOAD_PRESSED := 1 << 7
const UNLOAD_PRESSED := 1 << 8
const INTERACT_PRESSED := 1 << 9
const HEAL_PRESSED := 1 << 10
const PRESSED_ACTIONS := (WEAPON_MASK << WEAPON_SHIFT) | JUMP_PRESSED | RELOAD_PRESSED | UNLOAD_PRESSED | INTERACT_PRESSED | HEAL_PRESSED
const MAX_PLAYER_WEAPON := 4
const MAX_BUTTONS := PRESSED_ACTIONS | SPRINT_HELD | CROUCH_HELD | JUMP_HELD

# The attack field carries the weapon selected at click time. An inventory
# action identifies a stack by ID and a destination cell or an equip or drop action.
static func make(seq: int, axis: Vector2, yaw: float, pitch: float, jump: bool, attack: int,
		jump_press := false, crouch := false, selected_weapon := 0, sprint := false,
		reload_press := false, unload_press := false, interact_press := false,
		inventory_action := Vector2i.ZERO, heal_press := false) -> PackedFloat32Array:
	var buttons := int(jump) * JUMP_HELD | int(jump_press) * JUMP_PRESSED | int(crouch) * CROUCH_HELD
	buttons |= selected_weapon << WEAPON_SHIFT
	buttons |= int(sprint) * SPRINT_HELD
	buttons |= int(reload_press) * RELOAD_PRESSED
	buttons |= int(unload_press) * UNLOAD_PRESSED
	buttons |= int(interact_press) * INTERACT_PRESSED
	buttons |= int(heal_press) * HEAL_PRESSED
	return PackedFloat32Array([seq, axis.x, axis.y, yaw, pitch, buttons, attack, inventory_action.x, inventory_action.y])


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
		and command[ATTACK] >= 0 and command[ATTACK] <= MAX_PLAYER_WEAPON and command[ATTACK] == int(command[ATTACK]) \
		and command[ITEM] >= 0 and command[ITEM] < 16777216 and command[ITEM] == int(command[ITEM]) \
		and command[DESTINATION] >= Inventory.EQUIP and command[DESTINATION] < Inventory.CELLS \
		and command[DESTINATION] == int(command[DESTINATION])
