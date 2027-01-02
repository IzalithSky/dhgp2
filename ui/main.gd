extends Node

const Bindings = preload("res://ui/bindings.gd")
const ViewSettings = preload("res://ui/view_settings.gd")
const Weapon = preload("res://game/weapon.gd")
const HalfLifeHud = preload("res://ui/half_life_hud.gd")
const HalfLife = preload("res://game/half_life.gd")
const Session = preload("res://game/session.gd")
const Arena = preload("res://game/arena.gd")
const Command = preload("res://game/command.gd")
const Inventory = preload("res://game/inventory.gd")
const InventoryGrid = preload("res://ui/inventory_grid.gd")
const Motor = preload("res://game/motor.gd")
const Walkthrough = preload("res://locations/synty_demos/walkthrough.gd")

const JOIN_CONFIG := "user://join.cfg"
const MAP_CONFIG := "user://map.cfg"
const INK := Color("#e5eef6")
const MUTED := Color("#a9bfce")
const ACCENT := Color("#ffbd7e")
const SHOTGUN_CLIPS := ["", "start_reload", "reload", "pump"]
const MAP_TITLES := {
	Arena.MapId.TEST: "Test Arena",
	Arena.MapId.CARMICK: "Fort Carmick",
	Arena.MapId.ALDER_LANDING: "Alder Landing",
	Arena.MapId.UNDEAD_PARISH: "Undead Parish",
	Arena.MapId.ELVEN_FORTRESS: "Elven Fortress",
}
const WALKTHROUGHS := {
	Walkthrough.Demo.APOCALYPSE: {
		"title": "Apocalypse",
		"scene": preload("res://locations/synty_demos/apocalypse_walkthrough.tscn"),
	},
	Walkthrough.Demo.SWAMP_MARSHLAND: {
		"title": "Swamp Marshland",
		"scene": preload("res://locations/synty_demos/swamp_marshland_walkthrough.tscn"),
	},
	Walkthrough.Demo.HORROR_CARNIVAL: {
		"title": "Horror Carnival",
		"scene": preload("res://locations/synty_demos/horror_carnival_walkthrough.tscn"),
	},
}
const DEATH_CAMERA_SECONDS := 0.45
const DEFEAT_SCREEN_DELAY := 3.0
const DEAD_EYE_HEIGHT := 8.0 * Motor.QUAKE_UNIT
const UNLOAD_HOLD_TICKS := 30

var session: Session
var camera: Camera3D
var weapon_layer: SubViewportContainer
var weapon_camera: Camera3D
var view_weapon: Weapon
var layer: CanvasLayer
var backdrop: ColorRect
var center: CenterContainer
var menu: VBoxContainer
var hud: Control
var hud_health: Label
var hud_ammo: Label
var hud_speed: Label
var hud_fps: Label
var sprite_hud: HalfLifeHud
var hud_crosshair: Label
var session_info: VBoxContainer
var info_status: Label
var info_help: Label
var info_objectives: Label
var info_pickup: Label
var inventory_layer: ColorRect
var inventory_content: VBoxContainer
var inventory_grid: InventoryGrid
var damage_flash: TextureRect
var theme: Theme
var address: LineEdit
var port_edit: SpinBox
var notice: Label

var bindings := Bindings.new()
var view_settings := ViewSettings.new()
var zoom_weight := 0.0
var default_fov_input: SpinBox
var zoom_fov_input: SpinBox
var jump_effect_input: SpinBox
var land_effect_input: SpinBox
var half_life_input: CheckBox
var half_life_path_input: LineEdit
var half_life_dialog: FileDialog
var dark_souls_path_input: LineEdit
var dark_souls_dialog: FileDialog
var lineage_path_input: LineEdit
var lineage_dialog: FileDialog
var volume_inputs: Dictionary[String, SpinBox] = {}
var half_life: HalfLife
var page := ""
var submenu_return := "main"
var waiting_for := ""
var waiting_slot := -1
var binding_buttons := {}
var launch_address := ""
var launch_port := Session.DEFAULT_PORT
var selected_map: int = Arena.MapId.TEST
var message := ""
var yaw := 0.0
var pitch := 0.0
var weapon := Arena.Attack.REVOLVER
var selection := 0
var selection_seq := 0
var attacks: Array[int] = []
var jump_edge := false
var reload_edge := false
var interact_edge := false
var heal_edge := false
var reload_hold_ticks := -1
var reload_weapon := 0
var inventory_actions: Array[Vector2i] = []
var seen_local_shot := -1
var death_camera_time := -1.0
var death_camera_from := Vector3.ZERO
var death_angles_from := Vector3.ZERO
var defeat_elapsed := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	session = Session.new()
	session.name = "Session"
	session.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(session)
	var args := OS.get_cmdline_user_args()
	view_settings.load_saved()
	Arena.Parish.configured_path = view_settings.dark_souls_path
	Arena.Fortress.configured_path = view_settings.lineage_path
	var command_line_map := Arena.MapId.TEST
	if "--fortress" in args:
		command_line_map = Arena.MapId.ELVEN_FORTRESS
	elif "--parish" in args:
		command_line_map = Arena.MapId.UNDEAD_PARISH
	elif "--alder" in args:
		command_line_map = Arena.MapId.ALDER_LANDING
	elif "--carmick" in args:
		command_line_map = Arena.MapId.CARMICK
	if "--server" in args:
		var port_arg := args.find("--port")
		var port := Session.DEFAULT_PORT
		if port_arg >= 0:
			port = int(args[port_arg + 1]) if port_arg + 1 < args.size() else 0
		if port < 1 or port > 65535:
			printerr("Use a UDP port from 1 to 65535.")
			get_tree().quit(1)
			return
		var result := session.start_server(Session.Mode.DEDICATED, port, command_line_map)
		if result == OK:
			print("DHGP2 server ready on UDP ", port)
		else:
			if result == ERR_FILE_NOT_FOUND:
				printerr(Arena.install_message(command_line_map))
			else:
				printerr("Server failed: ", error_string(result))
			get_tree().quit(1)
		return
	bindings.load_saved()
	view_settings.apply_volume()
	var config := ConfigFile.new()
	if config.load(JOIN_CONFIG) == OK:
		launch_address = str(config.get_value("join", "address", ""))
	if config.load(MAP_CONFIG) == OK:
		var saved_map: Variant = config.get_value("game", "map", Arena.MapId.TEST)
		if saved_map is int and (MAP_TITLES.has(saved_map) or WALKTHROUGHS.has(saved_map)):
			selected_map = saved_map
	if command_line_map != Arena.MapId.TEST:
		selected_map = command_line_map
	session.local_input = _command
	session.entered.connect(_entered)
	session.ended.connect(_ended)
	camera = Camera3D.new()
	camera.keep_aspect = Camera3D.KEEP_WIDTH
	camera.fov = view_settings.normal_fov
	add_child(camera)
	_build_canvas()
	_apply_weapon_settings()
	_show("main")


func _build_weapon_layer() -> void:
	# Give the weapon its own depth buffer and composite it before drawing the HUD.
	weapon_layer = SubViewportContainer.new()
	weapon_layer.stretch = true
	weapon_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	weapon_layer.focus_mode = Control.FOCUS_NONE
	layer.add_child(weapon_layer)
	weapon_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	weapon_layer.hide()

	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	viewport.transparent_bg = true
	viewport.gui_disable_input = true
	weapon_layer.add_child(viewport)

	weapon_camera = Camera3D.new()
	weapon_camera.keep_aspect = camera.keep_aspect
	weapon_camera.near = 0.02
	var lighting := Environment.new()
	lighting.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	lighting.ambient_light_color = Color("#d4dfeb")
	lighting.ambient_light_energy = 0.65
	weapon_camera.environment = lighting
	viewport.add_child(weapon_camera)
	var key_light := DirectionalLight3D.new()
	key_light.rotation = Vector3(-0.85, -0.4, 0.0)
	key_light.light_energy = 0.85
	weapon_camera.add_child(key_light)

	view_weapon = Weapon.new()
	view_weapon.process_mode = Node.PROCESS_MODE_PAUSABLE
	weapon_camera.add_child(view_weapon)
	view_weapon.hide()


func _style(fill: Color, border: Color, width := 1) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = border
	box.set_border_width_all(width)
	box.set_corner_radius_all(5)
	box.content_margin_left = 16
	box.content_margin_right = 16
	box.content_margin_top = 8
	box.content_margin_bottom = 8
	return box


func _build_canvas() -> void:
	theme = Theme.new()
	theme.default_font_size = 18
	theme.set_color("font_color", "Label", INK)
	theme.set_color("font_color", "Button", INK)
	theme.set_color("font_hover_color", "Button", ACCENT)
	theme.set_color("font_focus_color", "Button", ACCENT)
	theme.set_stylebox("normal", "Button", _style(Color("#192c3b"), Color("#375366")))
	theme.set_stylebox("hover", "Button", _style(Color("#243e51"), Color("#7699a9")))
	theme.set_stylebox("pressed", "Button", _style(Color("#2e4c61"), ACCENT))
	theme.set_stylebox("focus", "Button", _style(Color.TRANSPARENT, ACCENT, 2))
	theme.set_type_variation("BindingButton", "Button")
	for state in ["normal", "hover", "pressed", "focus"]:
		var compact: StyleBoxFlat = theme.get_stylebox(state, "Button").duplicate()
		compact.content_margin_top = 2
		compact.content_margin_bottom = 2
		theme.set_stylebox(state, "BindingButton", compact)
	theme.set_stylebox("panel", "PanelContainer", _style(Color("#101f2d"), Color("#426073")))
	theme.set_stylebox("normal", "LineEdit", _style(Color("#162735"), Color("#537184")))
	theme.set_stylebox("focus", "LineEdit", _style(Color.TRANSPARENT, ACCENT))

	layer = CanvasLayer.new()
	add_child(layer)
	_build_weapon_layer()
	hud = Control.new()
	layer.add_child(hud)
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.theme = theme
	_build_damage_flash()
	var cross := Label.new()
	cross.text = "+"
	cross.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cross.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cross.add_theme_font_size_override("font_size", 25)
	cross.add_theme_color_override("font_outline_color", Color("#162330"))
	cross.add_theme_constant_override("outline_size", 4)
	hud.add_child(cross)
	hud_crosshair = cross
	cross.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cross.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sprite_hud = HalfLifeHud.new()
	sprite_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(sprite_hud)
	sprite_hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hud_health = _hud_counter(Control.PRESET_BOTTOM_LEFT, Vector2(24, -24))
	hud_ammo = _hud_counter(Control.PRESET_BOTTOM_RIGHT, Vector2(-24, -24))
	hud_speed = _hud_counter(Control.PRESET_CENTER_BOTTOM, Vector2(0, -24), false)
	hud_fps = _hud_counter(Control.PRESET_TOP_RIGHT, Vector2(-24, 24), false)
	_build_inventory()

	backdrop = ColorRect.new()
	layer.add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center = CenterContainer.new()
	backdrop.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.theme = theme


func _build_inventory() -> void:
	inventory_layer = ColorRect.new()
	inventory_layer.color = Color("#08111bbb")
	inventory_layer.hide()
	layer.add_child(inventory_layer)
	inventory_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var align := CenterContainer.new()
	align.theme = theme
	inventory_layer.add_child(align)
	align.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _style(Color("#101f2d"), Color("#526f83")))
	align.add_child(panel)
	var content := VBoxContainer.new()
	inventory_content = content
	content.add_theme_constant_override("separation", 10)
	panel.add_child(content)
	var heading := Label.new()
	heading.text = "Inventory"
	heading.add_theme_font_size_override("font_size", 27)
	content.add_child(heading)
	inventory_grid = InventoryGrid.new()
	inventory_grid.action_requested.connect(_queue_inventory_action)
	content.add_child(inventory_grid)
	var hint := Label.new()
	hint.text = "Click or drag to move  ·  Double-click to equip  ·  Right-click to drop"
	hint.add_theme_font_size_override("font_size", 16)
	hint.add_theme_color_override("font_color", MUTED)
	content.add_child(hint)
	session_info = VBoxContainer.new()
	session_info.add_theme_constant_override("separation", 4)
	content.add_child(session_info)
	info_status = _info_label(INK)
	info_objectives = _info_label(ACCENT)
	info_pickup = _info_label(INK)
	info_help = _info_label(MUTED)


func _info_label(color: Color) -> Label:
	var label := Label.new()
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", 15)
	label.add_theme_color_override("font_color", color)
	session_info.add_child(label)
	return label


func _set_inventory(open: bool) -> void:
	inventory_layer.visible = open
	inventory_grid.clear_selection()
	attacks.clear()
	jump_edge = false
	reload_edge = false
	interact_edge = false
	heal_edge = false
	reload_hold_ticks = -1
	if open:
		inventory_grid.show_items(session.local_inventory(), session.local_equipped_id())
		_refresh_help()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if open else Input.MOUSE_MODE_CAPTURED


func _queue_inventory_action(stack_id: int, destination: int) -> void:
	if inventory_layer.visible and inventory_actions.size() < Command.HISTORY:
		inventory_actions.append(Vector2i(stack_id, destination))


func _build_damage_flash() -> void:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
	gradient.colors = PackedColorArray([
		Color(1.0, 0.04, 0.05, 0.02),
		Color(1.0, 0.04, 0.05, 0.05),
		Color(0.9, 0.015, 0.03, 0.26),
	])
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(0.5, 0.0)
	damage_flash = TextureRect.new()
	damage_flash.texture = texture
	damage_flash.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	damage_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	damage_flash.hide()
	hud.add_child(damage_flash)
	damage_flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _hud_counter(anchor: int, offset: Vector2, show_background := true) -> Label:
	var panel := PanelContainer.new()
	if not show_background:
		panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(panel)
	panel.set_anchors_and_offsets_preset(anchor, Control.PRESET_MODE_MINSIZE)
	panel.grow_vertical = Control.GROW_DIRECTION_END if anchor == Control.PRESET_TOP_RIGHT else Control.GROW_DIRECTION_BEGIN
	match anchor:
		Control.PRESET_BOTTOM_LEFT:
			panel.grow_horizontal = Control.GROW_DIRECTION_END
		Control.PRESET_CENTER_BOTTOM:
			panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
		_:
			panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	panel.position += offset
	var label := Label.new()
	label.add_theme_font_size_override("font_size", 16)
	panel.add_child(label)
	return label


func _show(next: String) -> void:
	if page == "join":
		_remember_join_address()
	page = next
	get_tree().paused = session.mode == Session.Mode.SINGLEPLAYER and next != ""
	waiting_for = ""
	waiting_slot = -1
	binding_buttons.clear()
	attacks.clear()
	jump_edge = false
	reload_edge = false
	interact_edge = false
	heal_edge = false
	reload_hold_ticks = -1
	inventory_actions.clear()
	inventory_layer.hide()
	hud.visible = next == ""
	backdrop.visible = next != ""
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if next == "" else Input.MOUSE_MODE_VISIBLE
	if session_info.get_parent() != inventory_content:
		session_info.reparent(inventory_content, false)
	for child in center.get_children():
		center.remove_child(child)
		child.queue_free()
	if next == "":
		return
	backdrop.color = Color("#091520d9") if session.own != 0 else Color("#0c1824")
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = 650 if next == "settings" else 430
	center.add_child(panel)
	var inset := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		var margin := 20
		if next in ["bindings", "settings"] and side in ["top", "bottom"]:
			margin = 12
		inset.add_theme_constant_override("margin_" + side, margin)
	panel.add_child(inset)
	menu = VBoxContainer.new()
	menu.add_theme_constant_override("separation", 6 if next == "bindings" else 8)
	if next == "settings":
		menu.add_theme_constant_override("separation", 3)
	inset.add_child(menu)

	match next:
		"main":
			_title("Demon Hunter FPS", "Movement and multiplayer test arena")
			_button("Singleplayer", "Singleplayer", _show.bind("singleplayer"))
			_button("Host", "Host", _show.bind("host"))
			_button("Join", "Join", _show.bind("join"))
			_button("KeyBindings", "Key Bindings", _open_submenu.bind("bindings"))
			_button("Settings", "Settings", _open_submenu.bind("settings"))
			_button("Exit", "Exit Game", _exit_game)
		"singleplayer":
			_title("Singleplayer")
			var map_select := _map_picker(true)
			_button("StartSingleplayer", "Start Game", _start.bind(Session.Mode.SINGLEPLAYER, map_select))
			_button("Back", "Back", _show.bind("main"))
		"host", "join":
			var map_select: OptionButton
			if next == "host":
				_title("Host Session")
				map_select = _map_picker()
			else:
				_title("Join Session", "Enter the server address and port")
			if next == "join":
				_label("Server address", MUTED)
				address = LineEdit.new()
				address.name = "Address"
				address.placeholder_text = "IP address or hostname"
				address.text = launch_address
				address.text_submitted.connect(func(_value: String): _connect_to_host())
				menu.add_child(address)
				address.grab_focus()
			_label("UDP port", MUTED)
			port_edit = SpinBox.new()
			port_edit.name = "Port"
			port_edit.min_value = 1
			port_edit.max_value = 65535
			port_edit.value = launch_port
			menu.add_child(port_edit)
			if next == "host":
				_button("StartHost", "Start Host", _start.bind(Session.Mode.HOST, map_select))
			else:
				_button("Connect", "Connect", _connect_to_host)
			_button("Back", "Back", _show.bind("main"))
		"connecting":
			_title("Connecting", "Waiting for the server…")
			_button("Cancel", "Cancel", session.stop)
		"pause":
			_title("Game Menu", MAP_TITLES[session.arena.map_id])
			_button("Resume", "Resume", _show.bind(""))
			_button("KeyBindings", "Key Bindings", _open_submenu.bind("bindings"))
			_button("Settings", "Settings", _open_submenu.bind("settings"))
			_button("Leave", "Leave Session", session.leave)
			_button("Exit", "Exit Game", _exit_game)
			session_info.reparent(menu, false)
			_refresh_help()
		"result":
			var won: bool = session.mission_state["phase"] == Arena.CarmickMission.Phase.VICTORY
			_title("Victory" if won else "Game Over", "Extraction complete" if won else "No players survived")
			if session.mode == Session.Mode.SINGLEPLAYER:
				_button("Retry", "Retry", _retry_mission)
			_button("GameMenu", "Game Menu", _show.bind("pause"))
			_button("Leave", "Return to Main Menu", session.leave)
		"bindings":
			_title("Key Bindings", "Choose a slot, then press a key, click, or scroll.")
			var scroll := ScrollContainer.new()
			scroll.custom_minimum_size.y = 450
			scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
			scroll.follow_focus = true
			menu.add_child(scroll)
			var grid := GridContainer.new()
			grid.columns = 3
			grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			grid.add_theme_constant_override("h_separation", 16)
			grid.add_theme_constant_override("v_separation", 2)
			scroll.add_child(grid)
			for heading in ["Action", "Primary", "Alternate"]:
				var label := Label.new()
				label.text = heading
				label.add_theme_color_override("font_color", MUTED)
				grid.add_child(label)
			for action in Bindings.LABELS:
				var label := Label.new()
				label.text = Bindings.LABELS[action]
				grid.add_child(label)
				var buttons: Array[Button] = []
				for slot in range(Bindings.SLOTS):
					var button := Button.new()
					button.name = "%s%d" % [action, slot + 1]
					button.theme_type_variation = "BindingButton"
					button.add_theme_font_size_override("font_size", 16)
					button.text = bindings.description(action, slot)
					button.custom_minimum_size = Vector2(126, 24)
					button.pressed.connect(_capture.bind(action, slot))
					grid.add_child(button)
					buttons.append(button)
				binding_buttons[action] = buttons
			_label("While binding, Esc cancels and Backspace clears the slot.", MUTED)
			_button("Back", "Back", _back)
		"settings":
			_title("Settings")
			default_fov_input = _view_setting("DefaultFov", "Default horizontal FOV", view_settings.normal_fov, true)
			zoom_fov_input = _view_setting("ZoomFov", "Held zoom horizontal FOV", view_settings.zoom_fov, true)
			jump_effect_input = _view_setting("JumpEffect", "Jump camera effect", view_settings.jump_effect)
			land_effect_input = _view_setting("LandEffect", "Landing camera effect", view_settings.land_effect)
			for bus: String in ViewSettings.BUS_TRIM:
				volume_inputs[bus] = _view_setting(bus + "Volume", bus + " volume", view_settings.volumes[bus])
			half_life_input = CheckBox.new()
			half_life_input.name = "HalfLife"
			half_life_input.text = "Use Half-Life weapons, ammo and HUD when installed"
			half_life_input.button_pressed = view_settings.use_half_life
			menu.add_child(half_life_input)
			half_life_dialog = FileDialog.new()
			half_life_path_input = _folder_setting("HalfLifePath", "Half-Life", view_settings.half_life_path,
				half_life_dialog, HalfLife.find_install)
			dark_souls_dialog = FileDialog.new()
			dark_souls_path_input = _folder_setting("DarkSoulsPath", "Dark Souls PTDE", view_settings.dark_souls_path,
				dark_souls_dialog, Arena.Parish.Archive.find_install)
			lineage_dialog = FileDialog.new()
			lineage_path_input = _folder_setting("LineagePath", "Lineage II High Five", view_settings.lineage_path,
				lineage_dialog, Arena.Fortress.Packages.find_install)
			_button("Apply", "Apply", _save_view_settings)
			_button("Back", "Back", _back)
	notice = _label(message, ACCENT)
	notice.visible = not message.is_empty()


func _title(title: String, detail := "") -> void:
	var label := _label(title, INK)
	label.add_theme_font_size_override("font_size", 34)
	if not detail.is_empty():
		_label(detail, MUTED)
	var gap := Control.new()
	gap.custom_minimum_size.y = 6
	menu.add_child(gap)


func _label(value: String, color: Color) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_color_override("font_color", color)
	menu.add_child(label)
	return label


func _button(id: String, caption: String, callback: Callable) -> void:
	var button := Button.new()
	button.name = id
	button.text = caption
	button.custom_minimum_size.y = 38
	button.pressed.connect(callback)
	menu.add_child(button)
	if id in ["Singleplayer", "StartSingleplayer", "Resume", "StartHost", "Cancel", "Retry"] or (
			id == "Leave" and page == "result" and session.mode != Session.Mode.SINGLEPLAYER):
		button.grab_focus()


func _map_picker(include_walkthroughs := false) -> OptionButton:
	_label("Map", MUTED)
	var selector := OptionButton.new()
	selector.name = "Map"
	selector.custom_minimum_size.y = 38
	for map_id: Arena.MapId in MAP_TITLES:
		var title: String = MAP_TITLES[map_id]
		if not Arena.map_available(map_id):
			title += " (assets required)"
		selector.add_item(title, map_id)
	if include_walkthroughs:
		for demo_id: Walkthrough.Demo in WALKTHROUGHS:
			var title: String = WALKTHROUGHS[demo_id]["title"]
			if not Walkthrough.available(demo_id):
				title += " (assets required)"
			selector.add_item(title, demo_id)
	var selected_index := selector.get_item_index(selected_map)
	selector.select(selected_index if selected_index >= 0 else selector.get_item_index(Arena.MapId.TEST))
	selector.item_selected.connect(func(index: int) -> void:
		_remember_map(selector.get_item_id(index)))
	menu.add_child(selector)
	return selector


func _open_submenu(next: String) -> void:
	submenu_return = page
	_show(next)


func _capture(action: String, slot: int) -> void:
	waiting_for = action
	waiting_slot = slot
	_refresh_binding_buttons()


func _refresh_binding_buttons() -> void:
	for binding in binding_buttons:
		for slot in range(Bindings.SLOTS):
			var listening: bool = binding == waiting_for and slot == waiting_slot
			binding_buttons[binding][slot].text = "Press input…" if listening else bindings.description(binding, slot)


func _view_setting(id: String, caption: String, value: float, fov := false) -> SpinBox:
	var row := HBoxContainer.new()
	menu.add_child(row)
	var label := Label.new()
	label.text = caption
	label.add_theme_color_override("font_color", MUTED)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	var setting := SpinBox.new()
	setting.name = id
	setting.min_value = ViewSettings.MIN_FOV if fov else 0.0
	setting.max_value = ViewSettings.MAX_FOV if fov else 100.0
	setting.step = 0.5 if fov else 1.0
	setting.suffix = "°" if fov else "%"
	setting.value = value
	row.add_child(setting)
	return setting


func _folder_setting(id: String, game: String, path: String, dialog: FileDialog, find_install: Callable) -> LineEdit:
	var row := HBoxContainer.new()
	menu.add_child(row)
	var label := Label.new()
	label.text = game + " folder"
	label.add_theme_color_override("font_color", MUTED)
	row.add_child(label)
	var field := LineEdit.new()
	field.name = id
	field.placeholder_text = "Automatic detection"
	field.text = path
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(field)
	var browse := Button.new()
	browse.text = "Browse…"
	row.add_child(browse)
	dialog.title = "Select the %s folder" % game
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	menu.add_child(dialog)
	dialog.dir_selected.connect(func(directory: String): field.text = directory)
	browse.pressed.connect(func():
		var directory: String = find_install.call(field.text.strip_edges())
		if not directory.is_empty():
			dialog.current_dir = directory
		dialog.popup_centered_clamped(Vector2i(760, 480)))
	return field


func _apply_weapon_settings() -> void:
	var directory := HalfLife.find_install(view_settings.half_life_path) if view_settings.use_half_life else ""
	if directory.is_empty():
		half_life = null
	elif not half_life or half_life.directory != directory:
		half_life = HalfLife.new(directory)
	sprite_hud.set_pack(half_life)
	view_weapon.set_half_life(half_life)
	inventory_grid.half_life = half_life
	inventory_grid.bolts = half_life != null and half_life.view_model(Arena.Attack.CROSSBOW) != null
	inventory_grid.crowbar = half_life != null and half_life.view_model(Arena.Attack.MELEE) != null
	inventory_grid.queue_redraw()
	if session.view:
		session.view.set_half_life(half_life)


func _save_view_settings() -> void:
	var directory := half_life_path_input.text.strip_edges()
	if not directory.is_empty() and HalfLife.valve_dir(directory).is_empty():
		_error("Choose a Half-Life installation or clear the folder to detect it automatically.")
		return
	var dark_souls := dark_souls_path_input.text.strip_edges()
	if not dark_souls.is_empty() and Arena.Parish.Archive.data_dir(dark_souls).is_empty():
		_error("Choose the Prepare to Die Edition folder or clear it for automatic detection.")
		return
	var lineage := lineage_path_input.text.strip_edges()
	if not lineage.is_empty() and Arena.Fortress.Packages.find_install(lineage).is_empty():
		_error("Choose the Lineage II High Five folder or clear it for automatic detection.")
		return
	var audio := {}
	for bus in volume_inputs:
		audio[bus] = volume_inputs[bus].value
	var result := view_settings.save(default_fov_input.value, zoom_fov_input.value, jump_effect_input.value,
		land_effect_input.value, half_life_input.button_pressed, directory, audio, dark_souls, lineage)
	if result == OK:
		Arena.Parish.configured_path = view_settings.dark_souls_path
		Arena.Fortress.configured_path = view_settings.lineage_path
		view_settings.apply_volume()
		_apply_weapon_settings()
		zoom_fov_input.value = view_settings.zoom_fov
		notice.text = "Settings saved."
		if view_settings.use_half_life and not half_life:
			notice.text += " Half-Life not found. Using default weapons."
		notice.show()
	else:
		_error("Could not save settings. " + error_string(result))


func _back() -> void:
	message = ""
	_show(submenu_return)


func _exit_game() -> void:
	var was_playing := session.view != null
	if session.mode != Session.Mode.CLOSED:
		session.stop()
	if was_playing:
		# Allow the mixer to release the stopped streams before quitting.
		await get_tree().create_timer(0.06).timeout
	get_tree().quit()


func _escape() -> void:
	match page:
		"":
			if inventory_layer.visible and session.local_health() > 0:
				_set_inventory(false)
				return
			_show("pause")
		"pause": _show("")
		"singleplayer", "host", "join": _show("main")
		"bindings", "settings": _back()
		"connecting": session.stop()
		"result": _show("pause")
		"main": _exit_game()


func _retry_mission() -> void:
	var map_id := session.arena.map_id
	session.stop()
	var result := session.start_server(Session.Mode.SINGLEPLAYER, launch_port, map_id)
	if result != OK:
		_error("Could not restart %s. %s" % [MAP_TITLES[map_id], error_string(result)])


func _start(mode: Session.Mode, map_select: OptionButton) -> void:
	if mode == Session.Mode.HOST:
		launch_port = int(port_edit.value)
	var map_id := map_select.get_selected_id()
	_remember_map(map_id)
	if mode == Session.Mode.SINGLEPLAYER and WALKTHROUGHS.has(map_id):
		var demo_id := map_id as Walkthrough.Demo
		if not Walkthrough.available(demo_id):
			_error(Walkthrough.install_message(demo_id))
			return
		var demo_scene: PackedScene = WALKTHROUGHS[demo_id]["scene"]
		var scene_result := get_tree().change_scene_to_packed(demo_scene)
		if scene_result != OK:
			_error("Could not open the walkthrough. " + error_string(scene_result))
		return
	var result := session.start_server(mode, launch_port, map_id as Arena.MapId)
	if result == ERR_FILE_NOT_FOUND:
		_error(Arena.install_message(map_id))
	elif result != OK:
		_error("Could not start the session. " + error_string(result))


func _remember_map(map_id: int) -> void:
	if map_id == selected_map:
		return
	selected_map = map_id
	var config := ConfigFile.new()
	config.set_value("game", "map", map_id)
	var result := config.save(MAP_CONFIG)
	if result != OK:
		push_warning("Could not save the selected map. " + error_string(result))


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		reload_hold_ticks = -1
		reload_edge = false
	if what == NOTIFICATION_WM_CLOSE_REQUEST and page == "join":
		_remember_join_address()


func _remember_join_address() -> void:
	var value := address.text.strip_edges()
	if value == launch_address:
		return
	launch_address = value
	var config := ConfigFile.new()
	config.set_value("join", "address", launch_address)
	var result := config.save(JOIN_CONFIG)
	if result != OK:
		push_warning("Could not save the Join address. " + error_string(result))


func _connect_to_host() -> void:
	_remember_join_address()
	launch_port = int(port_edit.value)
	if launch_address.is_empty():
		_error("Enter a server address.")
		return
	var result := session.join(launch_address, launch_port)
	if result == OK:
		message = ""
		_show("connecting")
	else:
		_error("Could not connect. " + error_string(result))


func _error(value: String) -> void:
	message = value
	notice.text = value
	notice.show()


func _entered() -> void:
	session.view.set_half_life(half_life)
	message = ""
	yaw = 0.0
	if session.arena.navigation_region is Arena.RuntimeRegion:
		var spawn := session.predicted.position if session.predicted else session.arena.actors[session.own].spawn
		var slot := Arena.player_spawns(session.arena.map_id).find(spawn)
		if slot >= 0:
			yaw = session.arena.navigation_region.SPAWN_YAWS[slot]
	pitch = 0.0
	weapon = Arena.Attack.REVOLVER
	selection = 0
	selection_seq = 0
	seen_local_shot = -1
	zoom_weight = 0.0
	death_camera_time = -1.0
	defeat_elapsed = 0.0
	damage_flash.hide()
	_show("")


func _ended(reason: String) -> void:
	message = reason
	view_weapon.holster()
	weapon_layer.hide()
	view_weapon.hide()
	damage_flash.hide()
	_show("main")


func _refresh_help() -> void:
	info_help.text = "%s / %s / %s / %s weapons  ·  %s reload (hold to unload)\n%s inventory  ·  %s pick up  ·  %s heal  ·  %s zoom  ·  %s crouch  ·  %s sprint  ·  Esc menu" % [
		bindings.description("hitscan"), bindings.description("projectile"), bindings.description("melee"),
		bindings.description("crossbow"), bindings.description("reload"), bindings.description("inventory"),
		bindings.description("interact"), bindings.description("heal"), bindings.description("zoom"),
		bindings.description("crouch"), bindings.description("sprint")]


func _input(event: InputEvent) -> void:
	if not session or not camera or (is_instance_valid(half_life_dialog) and half_life_dialog.visible) \
			or (is_instance_valid(dark_souls_dialog) and dark_souls_dialog.visible) \
			or (is_instance_valid(lineage_dialog) and lineage_dialog.visible):
		return
	if not waiting_for.is_empty():
		if event is InputEventKey and event.pressed and not event.echo:
			var code: int = event.physical_keycode if event.physical_keycode else event.keycode
			_finish_capture(code, code == KEY_ESCAPE)
		elif event is InputEventMouseButton and event.pressed:
			_finish_capture(-event.button_index, false)
		return
	var escape: bool = event is InputEventKey and event.pressed and not event.echo and (
		event.physical_keycode == KEY_ESCAPE or event.keycode == KEY_ESCAPE)
	if escape or (page in ["", "pause", "result"] and event.is_action_pressed("menu")):
		get_viewport().set_input_as_handled()
		_escape()
	elif page == "" and session.own != 0 and session.local_health() > 0 \
			and not session.mission_finished() and event.is_action_pressed("inventory"):
		get_viewport().set_input_as_handled()
		_set_inventory(not inventory_layer.visible)


func _finish_capture(code: int, cancel: bool) -> void:
	get_viewport().set_input_as_handled()
	if not cancel:
		var result := bindings.rebind(waiting_for, waiting_slot, 0 if code == KEY_BACKSPACE else code)
		if result != OK:
			_error("Could not save bindings. " + error_string(result))
		else:
			message = ""
			notice.hide()
	waiting_for = ""
	waiting_slot = -1
	_refresh_binding_buttons()


func _choose_weapon(slot: int) -> void:
	if Inventory.weapon_slot(session.local_inventory(), slot) >= 0:
		weapon = slot as Arena.Attack
		selection = slot


func _unhandled_input(event: InputEvent) -> void:
	if not session or session.own == 0 or page != "" or inventory_layer.visible or session.local_health() <= 0:
		return
	if event is InputEventMouseMotion:
		var look_scale := _zoom_sensitivity()
		yaw = wrapf(yaw - event.relative.x * 0.0023 * look_scale, -PI, PI)
		pitch = clampf(pitch - event.relative.y * 0.0023 * look_scale, -Motor.PITCH_LIMIT, Motor.PITCH_LIMIT)
	elif event.is_action_pressed("hitscan"):
		_choose_weapon(Arena.Attack.REVOLVER)
	elif event.is_action_pressed("projectile"):
		_choose_weapon(Arena.Attack.SHOTGUN)
	elif event.is_action_pressed("melee"):
		_choose_weapon(Arena.Attack.MELEE)
	elif event.is_action_pressed("crossbow"):
		_choose_weapon(Arena.Attack.CROSSBOW)
	elif event.is_action_pressed("jump"):
		jump_edge = true
	elif event.is_action_pressed("reload"):
		reload_hold_ticks = 0
		reload_weapon = weapon
	elif event.is_action_released("reload") and reload_hold_ticks >= 0:
		reload_edge = reload_weapon == weapon
		reload_hold_ticks = -1
	elif event.is_action_pressed("heal"):
		heal_edge = true
	elif event.is_action_pressed("interact"):
		interact_edge = true
	elif event.is_action_pressed("attack") and attacks.size() < 10:
		attacks.append(weapon)


func _command(seq: int) -> PackedFloat32Array:
	var axis := Vector2.ZERO
	var jump := false
	var attack := 0
	var alive := page == "" and session.local_health() > 0
	var playing := alive and not inventory_layer.visible
	var unload_press := false
	if playing:
		axis = Input.get_vector("left", "right", "forward", "back")
		jump = bindings.is_held("jump")
		if not attacks.is_empty():
			attack = attacks.pop_front()
		if reload_weapon != weapon:
			reload_hold_ticks = -1
		if reload_hold_ticks >= 0:
			reload_hold_ticks += 1
			if reload_hold_ticks >= UNLOAD_HOLD_TICKS:
				unload_press = true
				reload_hold_ticks = -1
	var crouch := playing and Input.is_action_pressed("crouch")
	var sprint := playing and Input.is_action_pressed("sprint")
	var inventory_action := Vector2i.ZERO
	if alive and not inventory_actions.is_empty():
		inventory_action = inventory_actions.pop_front()
	if selection > 0:
		selection_seq = seq
	var command := Command.make(seq, axis, yaw, pitch, jump, attack, jump_edge, crouch, selection, sprint,
		playing and reload_edge and reload_weapon == weapon, unload_press, playing and interact_edge, inventory_action,
		playing and heal_edge)
	selection = 0
	jump_edge = false
	reload_edge = false
	interact_edge = false
	heal_edge = false
	return command


func _zoom_held() -> bool:
	return page == "" and not inventory_layer.visible and Input.is_action_pressed("zoom")


func _zoom_sensitivity() -> float:
	if not _zoom_held():
		return 1.0
	var size := get_viewport().get_visible_rect().size
	var vertical := rad_to_deg(2.0 * atan(tan(deg_to_rad(camera.fov * 0.5)) * size.y / maxf(size.x, 1.0)))
	return vertical / 75.0


func _process(delta: float) -> void:
	if not camera or session.own == 0 or page == "result":
		return
	var defeated: bool = session.mission_state.get("phase") == Arena.CarmickMission.Phase.DEFEAT
	if defeated:
		defeat_elapsed += delta
	if page == "" and session.mission_finished() and (not defeated or defeat_elapsed >= DEFEAT_SCREEN_DELAY):
		weapon_layer.hide()
		view_weapon.hide()
		_show("result")
		return
	var health := session.local_health()
	if page == "pause" or inventory_layer.visible:
		_update_session_info(health)
	if get_tree().paused:
		return
	if inventory_layer.visible:
		if health > 0:
			inventory_grid.show_items(session.local_inventory(), session.local_equipped_id())
		else:
			_set_inventory(false)
	var death := session.local_death()
	var flash := session.view.advance_damage_flash(delta)
	damage_flash.self_modulate.a = flash
	damage_flash.visible = flash > 0.0
	zoom_weight = move_toward(zoom_weight, 1.0 if health > 0 and _zoom_held() else 0.0, delta / ViewSettings.ZOOM_SECONDS)
	camera.fov = lerpf(view_settings.normal_fov, view_settings.zoom_fov, zoom_weight)
	if death.is_empty():
		var eye := session.camera_position()
		var aim := Vector3(pitch, yaw, 0)
		var motion_weight := minf(lerpf(1.0, 0.35, zoom_weight), camera.fov / 45.0)
		var motion := session.camera_motion(yaw, delta, motion_weight,
			view_settings.jump_effect / 100.0, view_settings.land_effect / 100.0)
		camera.position = eye + Vector3.UP * motion.x
		camera.rotation = aim + Vector3(motion.y, 0.0, motion.z)
		weapon_camera.global_transform = camera.global_transform
		var weapon_origin := eye + Vector3.UP * session.view.step_camera_offset
		view_weapon.global_transform = Transform3D(Basis.from_euler(aim), weapon_origin)
		# Project the unshaken aim direction so flinching never shifts the shot.
		var aim_point := eye + Arena.aim(yaw, pitch) * 90.0
		hud_crosshair.position = camera.unproject_position(aim_point) - get_viewport().get_visible_rect().get_center()
		death_camera_time = -1.0
	else:
		_fall_camera(death, delta)
	# Predict number keys until acknowledged. Inventory actions and respawns
	# then drive both the HUD and the view model from the equipped item.
	if selection == 0 and (session.mode != Session.Mode.CLIENT or session.ack >= selection_seq):
		weapon = session.local_weapon() as Arena.Attack
	var loaded := session.local_ammo(weapon)
	view_weapon.select(weapon, loaded > 0)
	weapon_camera.fov = 105.0 if view_weapon.studio else camera.fov
	view_weapon.visible = health > 0 and weapon != Arena.Attack.NONE and zoom_weight < 0.5
	weapon_layer.visible = view_weapon.visible
	hud_crosshair.visible = health > 0 and not inventory_layer.visible
	var sprinting: bool = health > 0 and Arena.AMMO_CAPACITY[weapon] > 0 and session.local_sprinting()
	view_weapon.set_sprint_pose(sprinting, delta)
	var reloading := health > 0 and not sprinting and weapon != Arena.Attack.NONE and session.local_reload_weapon() == weapon
	if reloading and weapon == Arena.Attack.SHOTGUN:
		var stage := session.local_shotgun_reload()
		var duration: int = Arena.SHOTGUN_RELOAD_TICKS[stage.x]
		var tick := session.server_tick if session.mode == Session.Mode.CLIENT else session.arena.tick_number
		var elapsed := clampi(tick - (stage.y - duration), 0, duration)
		var seconds := 0.6 if stage.x == Arena.ShotgunReload.START else duration * Motor.DT
		view_weapon.set_reloading(true, seconds, SHOTGUN_CLIPS[stage.x], stage.y, elapsed * Motor.DT)
	else:
		view_weapon.set_reloading(reloading, Arena.RELOAD_TICKS[weapon] * Motor.DT)
	var shot := session.local_shot()
	if shot.x > seen_local_shot:
		seen_local_shot = shot.x
		if (view_weapon.visible or view_weapon.studio) and health > 0 and shot.y == weapon:
			view_weapon.play_attack(shot.y, session.view.audio.local_contact_tick == shot.x)
	var ammo_type: int = Arena.AMMO_TYPE[weapon]
	var total := loaded + Inventory.count(session.local_inventory(), ammo_type)
	sprite_hud.update_values(health, ammo_type, loaded, total)
	hud_health.get_parent().visible = health > 0 and not sprite_hud.shows_health()
	hud_health.text = "%d HP" % health
	hud_ammo.get_parent().visible = health > 0 and ammo_type != Inventory.Ammo.NONE and not sprite_hud.shows_ammo()
	hud_ammo.text = "%d / %d" % [loaded, total]
	var show_counters := not inventory_layer.visible
	hud_speed.get_parent().visible = show_counters
	hud_fps.get_parent().visible = show_counters
	if show_counters:
		hud_speed.text = "%.0f u/s" % (session.local_speed() / Motor.QUAKE_UNIT)
		hud_fps.text = "%d FPS" % Engine.get_frames_per_second()


func _update_session_info(health: int) -> void:
	var objectives := session.local_objectives
	info_objectives.visible = not objectives.is_empty() and not session.mission_finished()
	if info_objectives.visible:
		if objectives["phase"] == Arena.CarmickMission.Phase.EXTRACTION:
			info_objectives.text = "Hold the extraction zone for 5 seconds"
			if session.arena.map_id == Arena.MapId.UNDEAD_PARISH:
				info_objectives.text = "Take the east yard stairs to the church roof  ·  Hold for 5 seconds"
		else:
			info_objectives.text = "Capture points  %d / %d  ·  Hold each zone for 3 seconds" % [
				objectives["captured"], session.local_mission.capture_limit]
		if session.arena.map_id == Arena.MapId.ELVEN_FORTRESS:
			info_objectives.text = "%s  ·  %s" % [session.local_mission.name.capitalize(), info_objectives.text]
	var items := session.local_inventory()
	var equipped := session.local_weapon()
	var held_weapon: String = Inventory.WEAPON_NAMES[equipped]
	if equipped == Arena.Attack.MELEE and view_weapon.studio:
		held_weapon = "Crowbar"
	var capacity: int = Arena.AMMO_CAPACITY[equipped]
	if health > 0 and capacity > 0:
		var reserve := Inventory.count(items, Arena.AMMO_TYPE[equipped])
		held_weapon += "   %d / %d   ·   %d reserve" % [session.local_ammo(equipped), capacity, reserve]
		if session.local_reload_weapon() == equipped:
			held_weapon += "   Reloading…"
	var status := PackedStringArray()
	if health <= 0:
		status.append("Eliminated" if session.arena.mission else "Respawning…")
	else:
		status.append("%d HP" % health)
	var medkits := Inventory.count(items, Inventory.MEDKIT)
	if health > 0 and medkits > 0:
		status.append("%d medkits" % medkits)
	status.append(held_weapon)
	info_status.text = "   |   ".join(status)
	var pickup := session.aimed_pickup(yaw, pitch) if health > 0 else []
	info_pickup.visible = not pickup.is_empty()
	if not pickup.is_empty():
		var kind: int = pickup[1]
		var dropped := Inventory.weapon_type(kind)
		var label := inventory_grid.item_name(kind)
		var full: bool
		if dropped:
			full = Inventory.space_for(items, kind) < 0
			if Arena.AMMO_CAPACITY[dropped] > 0:
				label += "   ·   %d loaded" % pickup[2]
		else:
			full = Inventory.room_for(items, kind) == 0
			label += " ×%d" % pickup[2]
		var prompt := "Inventory full   ·" if full else bindings.description("interact") + "   Pick up"
		info_pickup.text = "%s %s" % [prompt, label]


func _fall_camera(death: Array, delta: float) -> void:
	if death_camera_time < 0.0:
		death_camera_time = 0.0
		death_camera_from = camera.position
		death_angles_from = camera.rotation
		attacks.clear()
		jump_edge = false
		reload_edge = false
		interact_edge = false
		heal_edge = false
		reload_hold_ticks = -1
		inventory_actions.clear()
	death_camera_time += delta
	var blend := smoothstep(0.0, DEATH_CAMERA_SECONDS, death_camera_time)
	var target := session.camera_position()
	target.y = death[1] + DEAD_EYE_HEIGHT
	camera.position = death_camera_from.lerp(target, blend)
	camera.rotation = Vector3(lerpf(death_angles_from.x, deg_to_rad(15), blend),
		lerp_angle(death_angles_from.y, death[2], blend), lerpf(death_angles_from.z, deg_to_rad(40), blend))
