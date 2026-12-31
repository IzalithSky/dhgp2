extends RefCounted

enum Ammo { NONE, CARTRIDGE, SHELL, BALL }

const COLUMNS := 10
const ROWS := 4
const CELLS := COLUMNS * ROWS
const BOX_WIDTH := 2
const EQUIPPED := CELLS
const DROP := -1
const NAMES := ["", "Revolver cartridges", "Shotgun shells", "Crossbow balls"]
const WEAPON_NAMES := ["Unarmed", "Revolver", "Shotgun", "Melee", "Crossbow"]
const STACK_LIMIT := [0, 36, 24, 16]
const STARTER_AMMO := [0, 12, 6, 4]

# Each anchor holds (item type, loose or loaded rounds, stable item ID).
# Weapon types follow ammo types. Two guns of the same type keep separate loads.
var stacks: Dictionary[int, Vector3i] = {}
var next_stack := 1

var loaded: int:
	get:
		return stacks.get(EQUIPPED, Vector3i.ZERO).y
	set(value):
		stacks[EQUIPPED].y = value


func reset(capacity: Array) -> void:
	stacks.clear()
	for ammo in range(Ammo.CARTRIDGE, NAMES.size()):
		add(ammo, STARTER_AMMO[ammo])
	for weapon in range(1, WEAPON_NAMES.size()):
		var slot := EQUIPPED if weapon == 1 else COLUMNS + (weapon - 2) * BOX_WIDTH
		stacks[slot] = Vector3i(weapon_item(weapon), capacity[weapon], next_stack)
		next_stack += 1


static func weapon_item(weapon: int) -> int:
	return Ammo.BALL + weapon


static func weapon_type(item: int) -> int:
	return maxi(0, item - Ammo.BALL)


static func item_name(item: int) -> String:
	var weapon := weapon_type(item)
	return WEAPON_NAMES[weapon] if weapon else NAMES[item]


static func equipped(items: Dictionary) -> int:
	return weapon_type(items.get(EQUIPPED, Vector3i.ZERO).x)


static func weapon_slot(items: Dictionary, weapon: int) -> int:
	if weapon <= 0:
		return -1
	if equipped(items) == weapon:
		return EQUIPPED
	for slot in items:
		if items[slot].x == weapon_item(weapon):
			return slot
	return -1


static func loaded_rounds(items: Dictionary, weapon: int) -> int:
	var slot := weapon_slot(items, weapon)
	return items[slot].y if slot >= 0 else 0


static func weapon_space(items: Dictionary) -> int:
	if not items.has(EQUIPPED):
		return EQUIPPED
	for slot in CELLS:
		if fits(items, slot):
			return slot
	return -1


func add_weapon(item: int, rounds: int) -> bool:
	var slot := weapon_space(stacks)
	if slot < 0:
		return false
	stacks[slot] = Vector3i(item, rounds, next_stack)
	next_stack += 1
	return true


static func anchor_at(items: Dictionary, cell: int) -> int:
	if cell == EQUIPPED:
		return EQUIPPED if items.has(cell) else -1
	if cell < 0 or cell >= CELLS:
		return -1
	if items.has(cell):
		return cell
	if cell % COLUMNS > 0 and items.has(cell - 1):
		return cell - 1
	return -1


static func slot_of(items: Dictionary, stack_id: int) -> int:
	for slot in items:
		if items[slot].z == stack_id:
			return slot
	return -1


static func fits(items: Dictionary, slot: int, ignore := -1) -> bool:
	if slot < 0 or slot >= CELLS or slot % COLUMNS + BOX_WIDTH > COLUMNS:
		return false
	for cell in range(slot, slot + BOX_WIDTH):
		var occupied := anchor_at(items, cell)
		if occupied >= 0 and occupied != ignore:
			return false
	return true


static func count(items: Dictionary, ammo: int) -> int:
	var rounds := 0
	for box: Vector3i in items.values():
		if box.x == ammo:
			rounds += box.y
	return rounds


static func room_for(items: Dictionary, ammo: int) -> int:
	var limit: int = STACK_LIMIT[ammo]
	var room := 0
	for box: Vector3i in items.values():
		if box.x == ammo:
			room += limit - box.y
	var slot := 0
	while slot < CELLS:
		if fits(items, slot):
			room += limit
			slot += BOX_WIDTH
		else:
			slot += 1
	return room


func add(ammo: int, rounds: int) -> int:
	var remaining := rounds
	var limit: int = STACK_LIMIT[ammo]
	for slot in stacks:
		var box := stacks[slot]
		if box.x == ammo:
			var moved := mini(remaining, limit - box.y)
			box.y += moved
			stacks[slot] = box
			remaining -= moved
			if remaining == 0:
				return rounds
	for slot in CELLS:
		if fits(stacks, slot):
			var moved := mini(remaining, limit)
			stacks[slot] = Vector3i(ammo, moved, next_stack)
			next_stack += 1
			remaining -= moved
			if remaining == 0:
				break
	return rounds - remaining


func take(ammo: int, rounds: int) -> int:
	var remaining := rounds
	for slot in stacks.keys():
		var box := stacks[slot]
		if box.x != ammo:
			continue
		var moved := mini(box.y, remaining)
		box.y -= moved
		remaining -= moved
		if box.y == 0:
			stacks.erase(slot)
		else:
			stacks[slot] = box
		if remaining == 0:
			break
	return rounds - remaining


func move_item(source: int, destination: int) -> void:
	if source == destination or not stacks.has(source):
		return
	var box := stacks[source]
	var target := anchor_at(stacks, destination)
	if destination == EQUIPPED or (source == EQUIPPED and target >= 0):
		if not weapon_type(box.x) or (target >= 0 and not weapon_type(stacks[target].x)):
			return
		if target >= 0:
			stacks[source] = stacks[target]
		else:
			stacks.erase(source)
		stacks[EQUIPPED if destination == EQUIPPED else target] = box
	elif target >= 0 and target != source:
		var other := stacks[target]
		if box.x == other.x and not weapon_type(box.x):
			var moved := mini(box.y, STACK_LIMIT[box.x] - other.y)
			box.y -= moved
			other.y += moved
			stacks[target] = other
			if box.y == 0:
				stacks.erase(source)
			else:
				stacks[source] = box
	elif fits(stacks, destination, source):
		stacks.erase(source)
		stacks[destination] = box
