extends RefCounted

enum Ammo { NONE, CARTRIDGE, SHELL, BALL }

const COLUMNS := 10
const ROWS := 4
const CELLS := COLUMNS * ROWS
const BOX_WIDTH := 2
const DROP := -1
const NAMES := ["", "Revolver cartridges", "Shotgun shells", "Crossbow balls"]
const STACK_LIMIT := [0, 36, 24, 16]
const STARTER_AMMO := [0, 12, 6, 4]

# Each anchor cell maps to (ammo type, rounds, stack ID).
var stacks: Dictionary[int, Vector3i] = {}
var next_stack := 1


func reset() -> void:
	stacks.clear()
	for ammo in range(Ammo.CARTRIDGE, NAMES.size()):
		add(ammo, STARTER_AMMO[ammo])


static func anchor_at(items: Dictionary, cell: int) -> int:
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


func move_box(source: int, destination: int) -> void:
	if source == destination:
		return
	var box := stacks[source]
	var target := anchor_at(stacks, destination)
	if target >= 0 and target != source:
		var other := stacks[target]
		if box.x == other.x:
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
