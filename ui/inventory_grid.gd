extends Control

signal action_requested(stack_id: int, destination: int)

const Inventory = preload("res://game/inventory.gd")
const AmmoArt = preload("res://game/ammo_art.gd")
const CELL_SIZE := Vector2(54, 54)
const BOX_SIZE := Vector2(108, 54)
const GRID_TOP := 72.0
const AMBER := Color("#ffbd7e")
const STEEL := Color("#b8cee2")

var crowbar := false
var bolts := false
var items := {}
var selected := 0
var pressed_cell := -1
var hovered_cell := -1


func _ready() -> void:
	custom_minimum_size = CELL_SIZE * Vector2(Inventory.COLUMNS, Inventory.ROWS) + Vector2(0, GRID_TOP)
	mouse_exited.connect(_mouse_exited)


func show_items(stacks: Dictionary) -> void:
	if items == stacks:
		return
	items = stacks.duplicate()
	if Inventory.slot_of(items, selected) < 0:
		clear_selection()
	queue_redraw()


func clear_selection() -> void:
	selected = 0
	pressed_cell = -1
	queue_redraw()


func item_name(item: int) -> String:
	if item == Inventory.Ammo.BALL and bolts:
		return "Crossbow bolts"
	if Inventory.weapon_type(item) == 3 and crowbar:
		return "Crowbar"
	return Inventory.item_name(item)


func _draw() -> void:
	var font := get_theme_default_font()
	var equipped := _item_rect(Inventory.EQUIPPED)
	draw_rect(equipped, Color("#261f1c"))
	draw_rect(equipped, AMBER.darkened(0.32), false, 2.0)
	draw_string(font, Vector2(119, 22), "EQUIPPED WEAPON", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, AMBER)
	var label := "Empty"
	if items.has(Inventory.EQUIPPED):
		var held: Vector3i = items[Inventory.EQUIPPED]
		label = item_name(held.x)
		if Inventory.weapon_type(held.x) != 3:
			label += "   ·   %d loaded" % held.y
	draw_string(font, Vector2(119, 45), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color.WHITE)
	draw_string(font, Vector2(0, 34), "Drag a weapon here", HORIZONTAL_ALIGNMENT_RIGHT, size.x - 16, 15, STEEL)
	for slot in Inventory.CELLS:
		var rect := Rect2(_cell_position(slot), CELL_SIZE).grow(-1.0)
		draw_rect(rect, Color("#0d1822"))
		draw_rect(rect, Color("#354654"), false, 1.0)
	for slot in items:
		var box: Vector3i = items[slot]
		var rect := _item_rect(slot)
		var weapon := Inventory.weapon_type(box.x)
		var color: Color = STEEL if weapon else AmmoArt.COLORS[box.x]
		if slot != Inventory.EQUIPPED:
			draw_rect(rect, color.darkened(0.80))
			draw_rect(rect, color.darkened(0.32), false, 2.0)
		if box.z == selected:
			draw_rect(rect, Color.WHITE, false, 2.0)
		if weapon:
			_draw_weapon(weapon, rect.position, slot == Inventory.EQUIPPED)
		elif box.x == Inventory.Ammo.BALL and bolts:
			for y in [14, 25, 36]:
				var tail := rect.position + Vector2(12, y)
				draw_line(tail, tail + Vector2(53, 0), color, 2)
				draw_line(tail, tail + Vector2(10, 0), color, 5)
				draw_colored_polygon(PackedVector2Array([tail + Vector2(51, -4), tail + Vector2(62, 0),
					tail + Vector2(51, 4)]), color)
		else:
			draw_texture_rect(AmmoArt.ICONS[box.x], Rect2(rect.position + Vector2(5, 1), Vector2(74, 46)), false)
		if slot != Inventory.EQUIPPED and weapon != 3:
			draw_string(font, rect.position + Vector2(67, 42), str(box.y), HORIZONTAL_ALIGNMENT_RIGHT,
				29.0, 16, Color("#f7eedc"))
	var source := Inventory.slot_of(items, selected)
	if source < 0 or hovered_cell < 0 or hovered_cell == source:
		return
	var target := Inventory.anchor_at(items, hovered_cell)
	if hovered_cell == Inventory.EQUIPPED and Inventory.weapon_type(items[source].x):
		draw_rect(equipped, Color.WHITE, false, 2.0)
	elif source == Inventory.EQUIPPED and target >= 0 and Inventory.weapon_type(items[target].x):
		draw_rect(_item_rect(target), Color.WHITE, false, 2.0)
	elif Inventory.fits(items, hovered_cell, source):
		draw_rect(_item_rect(hovered_cell), Color.WHITE, false, 2.0)


func _draw_weapon(weapon: int, at: Vector2, equipped: bool) -> void:
	var ink := AMBER if equipped else STEEL
	var origin := at + Vector2(16, 5) if equipped else at + Vector2(8, 1)
	draw_set_transform(origin, 0.0, Vector2.ONE * (1.25 if equipped else 1.0))
	match weapon:
		1:
			draw_rect(Rect2(24, 8, 38, 6), ink)
			draw_rect(Rect2(18, 6, 16, 11), ink)
			draw_line(Vector2(21, 12), Vector2(13, 25), ink, 9, true)
			draw_arc(Vector2(28, 16), 5, 0.0, PI, 10, ink, 2, true)
		2:
			draw_line(Vector2(3, 23), Vector2(24, 14), ink, 9, true)
			draw_rect(Rect2(22, 10, 20, 8), ink)
			draw_rect(Rect2(42, 10, 36, 4), ink)
			draw_rect(Rect2(46, 15, 21, 5), ink)
		3:
			if crowbar:
				draw_polyline(PackedVector2Array([Vector2(10, 25), Vector2(59, 7), Vector2(66, 8), Vector2(70, 16)]), ink, 5, true)
			else:
				draw_line(Vector2(10, 26), Vector2(69, 5), ink, 5, true)
				draw_line(Vector2(22, 13), Vector2(28, 28), ink, 3, true)
		4:
			draw_line(Vector2(6, 16), Vector2(67, 16), ink, 5, true)
			draw_polyline(PackedVector2Array([Vector2(32, 3), Vector2(55, 16), Vector2(32, 29)]), ink, 4, true)
			draw_polyline(PackedVector2Array([Vector2(32, 3), Vector2(16, 16), Vector2(32, 29)]), ink, 1, true)
	draw_set_transform(Vector2.ZERO)
	if not equipped:
		var label := item_name(Inventory.weapon_item(weapon))
		draw_string(get_theme_default_font(), at + Vector2(8, 42), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, ink)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		hovered_cell = _cell_at(event.position)
		var slot := Inventory.anchor_at(items, hovered_cell)
		tooltip_text = item_name(items[slot].x) if slot >= 0 else ""
		queue_redraw()
	elif event is InputEventMouseButton:
		var cell := _cell_at(event.position)
		if cell < 0:
			pressed_cell = -1
			return
		var slot := Inventory.anchor_at(items, cell)
		if event.button_index == MOUSE_BUTTON_RIGHT and event.pressed and slot >= 0:
			_request(items[slot].z, Inventory.DROP)
		elif event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				if selected > 0:
					_request(selected, cell)
				elif slot >= 0:
					selected = items[slot].z
					pressed_cell = cell
					queue_redraw()
			else:
				if selected > 0 and pressed_cell >= 0 and cell != pressed_cell:
					_request(selected, cell)
				pressed_cell = -1
		accept_event()


func _request(stack_id: int, destination: int) -> void:
	action_requested.emit(stack_id, destination)
	clear_selection()


func _mouse_exited() -> void:
	hovered_cell = -1
	queue_redraw()


func _cell_at(at: Vector2) -> int:
	if _item_rect(Inventory.EQUIPPED).has_point(at):
		return Inventory.EQUIPPED
	at.y -= GRID_TOP
	var cell := Vector2i((at / CELL_SIZE).floor())
	if cell.x < 0 or cell.y < 0 or cell.x >= Inventory.COLUMNS or cell.y >= Inventory.ROWS:
		return -1
	return cell.y * Inventory.COLUMNS + cell.x


func _item_rect(slot: int) -> Rect2:
	var extent := Vector2(size.x, 58) if slot == Inventory.EQUIPPED else BOX_SIZE
	return Rect2(_cell_position(slot), extent).grow(-2.0)


func _cell_position(slot: int) -> Vector2:
	if slot == Inventory.EQUIPPED:
		return Vector2.ZERO
	@warning_ignore("integer_division")
	return Vector2(slot % Inventory.COLUMNS, slot / Inventory.COLUMNS) * CELL_SIZE + Vector2(0, GRID_TOP)
