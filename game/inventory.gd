extends RefCounted

enum Ammo { NONE, CARTRIDGE, SHELL, BALL }

const COLUMNS := 10
const ROWS := 4
const CELLS := COLUMNS * ROWS
const DROP := -1
const EQUIP := -2
const NAMES := ["", "Revolver cartridges", "Shotgun shells", "Crossbow balls"]
const WEAPON_NAMES := ["Unarmed", "Revolver", "Shotgun", "Melee", "Crossbow"]
const MEDKIT := Ammo.BALL + 5
const STACK_LIMIT := [0, 36, 24, 16, 0, 0, 0, 0, 5]
const STARTER_AMMO := [0, 12, 6, 4]
const STARTER_WEAPON_CELLS := [0, 30, 4, 24, 0]
const WEAPON_SIZES := [Vector2i.ZERO, Vector2i(3, 1), Vector2i(4, 2), Vector2i(4, 1), Vector2i(4, 3)]

# Each anchor holds (item type, quantity or loaded rounds, stable item ID).
var stacks: Dictionary[int, Vector3i] = {}
var next_stack := 1
var equipped_id := 0

var weapon: int:
	get:
		return weapon_type(stacks.get(slot_of(stacks, equipped_id), Vector3i.ZERO).x)

var loaded: int:
	get:
		return stacks.get(slot_of(stacks, equipped_id), Vector3i.ZERO).y
	set(value):
		stacks[slot_of(stacks, equipped_id)].y = value


func reset(capacity: Array) -> void:
	stacks.clear()
	for ammo in range(Ammo.CARTRIDGE, NAMES.size()):
		_store(8 + (ammo - 1) * COLUMNS, ammo, STARTER_AMMO[ammo])
	equipped_id = next_stack
	for kind in range(1, WEAPON_NAMES.size()):
		_store(STARTER_WEAPON_CELLS[kind], weapon_item(kind), capacity[kind])


func _store(slot: int, item: int, quantity: int) -> void:
	stacks[slot] = Vector3i(item, quantity, next_stack)
	next_stack += 1


static func weapon_item(kind: int) -> int:
	return Ammo.BALL + kind


static func weapon_type(item: int) -> int:
	return item - Ammo.BALL if item > Ammo.BALL and item < MEDKIT else 0


static func item_name(item: int) -> String:
	if item == MEDKIT:
		return "Medkit"
	var kind := weapon_type(item)
	return WEAPON_NAMES[kind] if kind else NAMES[item]


static func item_size(item: int) -> Vector2i:
	if item == MEDKIT:
		return Vector2i.ONE
	var kind := weapon_type(item)
	return WEAPON_SIZES[kind] if kind else Vector2i(2, 1)


static func weapon_slot(items: Dictionary, kind: int, equipped := 0) -> int:
	if kind <= 0:
		return -1
	var held := slot_of(items, equipped)
	if held >= 0 and items[held].x == weapon_item(kind):
		return held
	for slot in items:
		if items[slot].x == weapon_item(kind):
			return slot
	return -1


static func loaded_rounds(items: Dictionary, kind: int, equipped := 0) -> int:
	var slot := weapon_slot(items, kind, equipped)
	return items[slot].y if slot >= 0 else 0


static func space_for(items: Dictionary, item: int) -> int:
	for slot in CELLS:
		if fits(items, slot, item):
			return slot
	return -1


func add_weapon(item: int, rounds: int) -> bool:
	var slot := space_for(stacks, item)
	if slot < 0:
		return false
	if equipped_id == 0:
		equipped_id = next_stack
	_store(slot, item, rounds)
	return true


static func anchor_at(items: Dictionary, cell: int) -> int:
	if cell < 0 or cell >= CELLS:
		return -1
	if items.has(cell):
		return cell
	for slot in items:
		var offset := cell_position(cell) - cell_position(slot)
		var extent := item_size(items[slot].x)
		if offset.x >= 0 and offset.y >= 0 and offset.x < extent.x and offset.y < extent.y:
			return slot
	return -1


static func cell_position(slot: int) -> Vector2i:
	@warning_ignore("integer_division")
	return Vector2i(slot % COLUMNS, slot / COLUMNS)


static func slot_of(items: Dictionary, stack_id: int) -> int:
	if stack_id > 0:
		for slot in items:
			if items[slot].z == stack_id:
				return slot
	return -1


static func fits(items: Dictionary, slot: int, item: int, ignore := -1) -> bool:
	var extent := item_size(item)
	var at := cell_position(slot)
	if slot < 0 or at.x + extent.x > COLUMNS or at.y + extent.y > ROWS:
		return false
	var rect := Rect2i(at, extent)
	for anchor in items:
		if anchor != ignore and rect.intersects(Rect2i(cell_position(anchor), item_size(items[anchor].x))):
			return false
	return true


static func count(items: Dictionary, item: int) -> int:
	var quantity := 0
	for box: Vector3i in items.values():
		if box.x == item:
			quantity += box.y
	return quantity


static func room_for(items: Dictionary, item: int) -> int:
	var limit: int = STACK_LIMIT[item]
	var room := 0
	for box: Vector3i in items.values():
		if box.x == item:
			room += limit - box.y
	var width := item_size(item).x
	var slot := 0
	while slot < CELLS:
		if fits(items, slot, item):
			room += limit
			slot += width
		else:
			slot += 1
	return room


func add(item: int, quantity: int) -> int:
	var remaining := quantity
	var limit: int = STACK_LIMIT[item]
	for slot in stacks:
		var box := stacks[slot]
		if box.x == item:
			var moved := mini(remaining, limit - box.y)
			box.y += moved
			stacks[slot] = box
			remaining -= moved
			if remaining == 0:
				return quantity
	for slot in CELLS:
		if fits(stacks, slot, item):
			var moved := mini(remaining, limit)
			_store(slot, item, moved)
			remaining -= moved
			if remaining == 0:
				break
	return quantity - remaining


func take(item: int, quantity: int) -> int:
	var remaining := quantity
	for slot in stacks.keys():
		var box := stacks[slot]
		if box.x != item:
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
	return quantity - remaining


func move_item(source: int, destination: int) -> void:
	if source == destination or not stacks.has(source):
		return
	var box := stacks[source]
	var target := anchor_at(stacks, destination)
	if target >= 0 and target != source:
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
	elif fits(stacks, destination, box.x, source):
		stacks.erase(source)
		stacks[destination] = box
