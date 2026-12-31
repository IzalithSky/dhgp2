extends Control

signal action_requested(stack_id: int, destination: int)

const Inventory = preload("res://game/inventory.gd")
const AmmoArt = preload("res://game/ammo_art.gd")
const CELL_SIZE := Vector2(54, 54)
const HalfLife = preload("res://game/half_life.gd")
const AMBER := Color("#ffbd7e")
const STEEL := Color("#b8cee2")

var half_life: HalfLife
var equipped_id := 0
var crowbar := false
var bolts := false
var items := {}
var selected := 0
var pressed_cell := -1
var hovered_cell := -1


func _ready() -> void:
	custom_minimum_size = CELL_SIZE * Vector2(Inventory.COLUMNS, Inventory.ROWS)
	mouse_exited.connect(_mouse_exited)


func show_items(stacks: Dictionary, held: int) -> void:
	if items == stacks and equipped_id == held:
		return
	items = stacks.duplicate()
	equipped_id = held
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
	for cell in Inventory.CELLS:
		var rect := Rect2(_cell_position(cell), CELL_SIZE).grow(-1.0)
		draw_rect(rect, Color("#0d1822"))
		draw_rect(rect, Color("#354654"), false, 1.0)
	for slot in items:
		var box: Vector3i = items[slot]
		var rect := _item_rect(slot, box.x)
		var weapon := Inventory.weapon_type(box.x)
		var equipped := box.z == equipped_id
		var medkit := box.x == Inventory.MEDKIT
		var color := STEEL
		if medkit:
			color = AmmoArt.MEDKIT_COLOR
		elif not weapon:
			color = AmmoArt.COLORS[box.x]
		elif equipped:
			color = AMBER
		draw_rect(rect, color.darkened(0.8))
		draw_rect(rect, color if equipped else color.darkened(0.32), false, 2.0)
		if box.z == selected:
			draw_rect(rect.grow(-2.0), Color.WHITE, false, 2.0)
		var icon := half_life.inventory_icon(box.x, equipped) if half_life else null
		var art := rect.grow(-5.0)
		if weapon:
			art.size.y -= 14
			if icon:
				_draw_icon(icon, art, AMBER)
			else:
				_draw_weapon(weapon, art, color)
			var label := item_name(box.x)
			if equipped:
				label += " •"
			draw_string(font, rect.position + Vector2(7, rect.size.y - 6), label,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 14, color)
		elif medkit:
			var center := rect.get_center() - Vector2(3, 4)
			draw_rect(Rect2(center - Vector2(11, 3), Vector2(22, 6)), color)
			draw_rect(Rect2(center - Vector2(3, 11), Vector2(6, 22)), color)
		else:
			art.size.x -= 24
			if icon:
				_draw_icon(icon, art, AMBER)
			elif box.x == Inventory.Ammo.BALL and bolts:
				for y in [14, 25, 36]:
					var tail := rect.position + Vector2(12, y)
					draw_line(tail, tail + Vector2(53, 0), color, 2)
					draw_line(tail, tail + Vector2(10, 0), color, 5)
					draw_colored_polygon(PackedVector2Array([tail + Vector2(51, -4), tail + Vector2(62, 0),
						tail + Vector2(51, 4)]), color)
			else:
				_draw_icon(AmmoArt.ICONS[box.x], art, Color.WHITE)
		if weapon != 3:
			draw_string(font, rect.position + Vector2(rect.size.x - 34, rect.size.y - 6), str(box.y),
				HORIZONTAL_ALIGNMENT_RIGHT, 27.0, 16, Color("#f7eedc"))
	var source := Inventory.slot_of(items, selected)
	if source < 0 or hovered_cell < 0 or hovered_cell == source:
		return
	var kind: int = items[source].x
	if Inventory.fits(items, hovered_cell, kind, source):
		draw_rect(_item_rect(hovered_cell, kind), Color.WHITE, false, 2.0)


func _draw_icon(icon: Texture2D, bounds: Rect2, tint: Color) -> void:
	var icon_scale := minf(bounds.size.x / icon.get_width(), bounds.size.y / icon.get_height())
	var extent := icon.get_size() * icon_scale
	draw_texture_rect(icon, Rect2(bounds.get_center() - extent / 2, extent), false, tint)


func _draw_weapon(weapon: int, rect: Rect2, ink: Color) -> void:
	var icon_scale := minf(rect.size.x / 80.0, rect.size.y / 30.0)
	draw_set_transform(rect.get_center() - Vector2(40, 15) * icon_scale, 0.0, Vector2.ONE * icon_scale)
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
				if event.double_click and slot >= 0 and Inventory.weapon_type(items[slot].x):
					_request(items[slot].z, Inventory.EQUIP)
				elif selected > 0:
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
	var cell := Vector2i((at / CELL_SIZE).floor())
	if cell.x < 0 or cell.y < 0 or cell.x >= Inventory.COLUMNS or cell.y >= Inventory.ROWS:
		return -1
	return cell.y * Inventory.COLUMNS + cell.x


func _item_rect(slot: int, item: int) -> Rect2:
	return Rect2(_cell_position(slot), Vector2(Inventory.item_size(item)) * CELL_SIZE).grow(-2.0)


func _cell_position(slot: int) -> Vector2:
	return Vector2(Inventory.cell_position(slot)) * CELL_SIZE
