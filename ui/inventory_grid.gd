extends Control

signal action_requested(stack_id: int, destination: int)

const Inventory = preload("res://game/inventory.gd")
const AmmoArt = preload("res://game/ammo_art.gd")
const CELL_SIZE := Vector2(54, 54)
const BOX_SIZE := Vector2(108, 54)

var items := {}
var selected := 0
var pressed_cell := -1
var hovered_cell := -1


func _ready() -> void:
	custom_minimum_size = CELL_SIZE * Vector2(Inventory.COLUMNS, Inventory.ROWS)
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


func _draw() -> void:
	for slot in Inventory.CELLS:
		var rect := Rect2(_cell_position(slot), CELL_SIZE).grow(-1.0)
		draw_rect(rect, Color("#0d1822"))
		draw_rect(rect, Color("#354654"), false, 1.0)
	var font := get_theme_default_font()
	for slot in items:
		var box: Vector3i = items[slot]
		var rect := Rect2(_cell_position(slot), BOX_SIZE).grow(-2.0)
		var color: Color = AmmoArt.COLORS[box.x]
		draw_rect(rect, color.darkened(0.80))
		draw_rect(rect, color if box.z == selected else color.darkened(0.32), false, 2.0)
		draw_texture_rect(AmmoArt.ICONS[box.x], Rect2(rect.position + Vector2(5, 1), Vector2(74, 46)), false)
		draw_string(font, rect.position + Vector2(67, 42), str(box.y), HORIZONTAL_ALIGNMENT_RIGHT,
			29.0, 16, Color("#f7eedc"))
	var source := Inventory.slot_of(items, selected)
	if source >= 0 and hovered_cell >= 0 and hovered_cell != source and Inventory.fits(items, hovered_cell, source):
		var outline := Rect2(_cell_position(hovered_cell), BOX_SIZE).grow(-2.0)
		draw_rect(outline, Color("#e5eef6"), false, 2.0)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		hovered_cell = _cell_at(event.position)
		var slot := Inventory.anchor_at(items, hovered_cell)
		tooltip_text = Inventory.NAMES[items[slot].x] if slot >= 0 else ""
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
	var cell := Vector2i((at / CELL_SIZE).floor())
	if cell.x < 0 or cell.y < 0 or cell.x >= Inventory.COLUMNS or cell.y >= Inventory.ROWS:
		return -1
	return cell.y * Inventory.COLUMNS + cell.x


func _cell_position(slot: int) -> Vector2:
	@warning_ignore("integer_division")
	return Vector2(slot % Inventory.COLUMNS, slot / Inventory.COLUMNS) * CELL_SIZE
