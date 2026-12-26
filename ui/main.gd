extends Node

const Bindings = preload("res://ui/bindings.gd")
const Session = preload("res://game/session.gd")
const Command = preload("res://game/command.gd")
const Motor = preload("res://game/motor.gd")

const INK := Color("#e5eef6")
const MUTED := Color("#a9bfce")
const ACCENT := Color("#ffbd7e")
const WEAPONS := ["", "Hitscan", "Projectile", "Melee"]

var session: Session
var camera: Camera3D
var layer: CanvasLayer
var backdrop: ColorRect
var center: CenterContainer
var menu: VBoxContainer
var hud: Control
var hud_status: Label
var hud_help: Label
var theme: Theme
var address: LineEdit
var port_edit: SpinBox
var notice: Label

var bindings := Bindings.new()
var page := ""
var binding_return := ""
var waiting_for := ""
var binding_buttons := {}
var launch_address := ""
var launch_port := Session.DEFAULT_PORT
var message := ""
var yaw := 0.0
var pitch := 0.0
var profile := Motor.Profile.VQ3
var weapon := 1
var attacks: Array[int] = []
var jump_edge := false


func _ready() -> void:
	session = Session.new()
	session.name = "Session"
	add_child(session)
	var args := OS.get_cmdline_user_args()
	if "--server" in args:
		var port_arg := args.find("--port")
		var port := Session.DEFAULT_PORT
		if port_arg >= 0:
			port = int(args[port_arg + 1]) if port_arg + 1 < args.size() else 0
		if port < 1 or port > 65535:
			printerr("Use a UDP port from 1 to 65535.")
			get_tree().quit(1)
			return
		var result := session.start_server(Session.Mode.DEDICATED, port)
		if result == OK:
			print("DHGP2 server ready on UDP ", port)
		else:
			printerr("Server failed: ", error_string(result))
			get_tree().quit(1)
		return
	bindings.load_saved()
	session.local_input = _command
	session.entered.connect(_entered)
	session.ended.connect(_ended)
	camera = Camera3D.new()
	camera.fov = 88
	add_child(camera)
	_build_canvas()
	_show("main")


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
		compact.content_margin_top = 3
		compact.content_margin_bottom = 3
		theme.set_stylebox(state, "BindingButton", compact)
	theme.set_stylebox("panel", "PanelContainer", _style(Color("#101f2d"), Color("#426073")))
	theme.set_stylebox("normal", "LineEdit", _style(Color("#162735"), Color("#537184")))
	theme.set_stylebox("focus", "LineEdit", _style(Color.TRANSPARENT, ACCENT))

	layer = CanvasLayer.new()
	add_child(layer)
	hud = Control.new()
	layer.add_child(hud)
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.theme = theme
	var cross := Label.new()
	cross.text = "+"
	cross.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cross.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cross.add_theme_font_size_override("font_size", 25)
	cross.add_theme_color_override("font_outline_color", Color("#162330"))
	cross.add_theme_constant_override("outline_size", 4)
	hud.add_child(cross)
	cross.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cross.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_status = _hud_panel(Control.PRESET_BOTTOM_LEFT, Vector2(24, -88))
	hud_help = _hud_panel(Control.PRESET_TOP_LEFT, Vector2(24, 24))

	backdrop = ColorRect.new()
	layer.add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center = CenterContainer.new()
	backdrop.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.theme = theme


func _hud_panel(anchor: int, offset: Vector2) -> Label:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(panel)
	panel.set_anchors_and_offsets_preset(anchor, Control.PRESET_MODE_MINSIZE)
	panel.position += offset
	var label := Label.new()
	label.add_theme_font_size_override("font_size", 16)
	panel.add_child(label)
	return label


func _show(next: String) -> void:
	page = next
	waiting_for = ""
	binding_buttons.clear()
	attacks.clear()
	jump_edge = false
	hud.visible = next == ""
	backdrop.visible = next != ""
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if next == "" else Input.MOUSE_MODE_VISIBLE
	for child in center.get_children():
		center.remove_child(child)
		child.queue_free()
	if next == "":
		_refresh_help()
		return
	backdrop.color = Color("#091520d9") if session.own != 0 else Color("#0c1824")
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = 430
	center.add_child(panel)
	var inset := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		inset.add_theme_constant_override("margin_" + side, 20)
	panel.add_child(inset)
	menu = VBoxContainer.new()
	menu.add_theme_constant_override("separation", 8)
	inset.add_child(menu)

	match next:
		"main":
			_title("Demon Hunter FPS", "Movement and multiplayer test arena")
			_button("Singleplayer", "Singleplayer", _start.bind(Session.Mode.SINGLEPLAYER))
			_button("Host", "Host", _show.bind("host"))
			_button("Join", "Join", _show.bind("join"))
			_button("KeyBindings", "Key Bindings", _show.bind("bindings"))
		"host", "join":
			_title("Host Session" if next == "host" else "Join Session", "Test Arena")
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
				_button("StartHost", "Start Host", _start.bind(Session.Mode.HOST))
			else:
				_button("Connect", "Connect", _connect_to_host)
			_button("Back", "Back", _show.bind("main"))
		"connecting":
			_title("Connecting", "Waiting for the server…")
			_button("Cancel", "Cancel", session.stop)
		"pause":
			_title("Game Menu", "Test Arena  /  Session running")
			_button("Resume", "Resume", _show.bind(""))
			_button("KeyBindings", "Key Bindings", _show.bind("bindings"))
			_button("Leave", "Leave Session", session.stop)
		"bindings":
			_title("Key Bindings", "Select an action, then press a key or mouse button.")
			var grid := GridContainer.new()
			grid.columns = 2
			grid.add_theme_constant_override("h_separation", 18)
			menu.add_child(grid)
			for action in Bindings.LABELS:
				var label := Label.new()
				label.text = Bindings.LABELS[action]
				grid.add_child(label)
				var button := Button.new()
				button.name = action
				button.theme_type_variation = "BindingButton"
				button.text = bindings.description(action)
				button.custom_minimum_size = Vector2(134, 34)
				button.pressed.connect(_capture.bind(action))
				grid.add_child(button)
				binding_buttons[action] = button
			_button("Back", "Back", _back_from_bindings)
	notice = _label(message, ACCENT)
	notice.visible = not message.is_empty()


func _title(title: String, detail: String) -> void:
	var label := _label(title, INK)
	label.add_theme_font_size_override("font_size", 34)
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
	if id in ["Singleplayer", "Resume", "StartHost", "Cancel"]:
		button.grab_focus()
	if id == "KeyBindings":
		var origin := page
		button.pressed.connect(func(): binding_return = origin)


func _capture(action: String) -> void:
	waiting_for = action
	for name in binding_buttons:
		binding_buttons[name].text = "Press input…" if name == action else bindings.description(name)


func _back_from_bindings() -> void:
	message = ""
	_show(binding_return)


func _start(mode: int) -> void:
	if mode == Session.Mode.HOST:
		launch_port = int(port_edit.value)
	var result := session.start_server(mode, launch_port)
	if result != OK:
		_error("Could not start the session. " + error_string(result))


func _connect_to_host() -> void:
	launch_address = address.text.strip_edges()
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
	message = ""
	yaw = 0.0
	pitch = 0.0
	profile = Motor.Profile.VQ3
	weapon = 1
	_show("")


func _ended(reason: String) -> void:
	message = reason
	_show("main")


func _refresh_help() -> void:
	hud_help.text = "%s  /  %s  /  %s   attacks    %s   profile    %s   menu" % [
		bindings.description("hitscan"), bindings.description("projectile"), bindings.description("melee"),
		bindings.description("profile"), bindings.description("menu")]


func _input(event: InputEvent) -> void:
	if waiting_for.is_empty():
		return
	var code := 0
	if event is InputEventKey and event.pressed and not event.echo:
		code = event.physical_keycode
		if code == 0:
			code = event.keycode
	elif event is InputEventMouseButton and event.pressed:
		code = -event.button_index
	if code != 0:
		get_viewport().set_input_as_handled()
		var result := bindings.rebind(waiting_for, code)
		if result != OK:
			_error("Could not save bindings. " + error_string(result))
		else:
			message = ""
			notice.hide()
		waiting_for = ""
		for name in binding_buttons:
			binding_buttons[name].text = bindings.description(name)


func _unhandled_input(event: InputEvent) -> void:
	if not session or session.own == 0:
		return
	if event.is_action_pressed("menu"):
		if page == "":
			_show("pause")
		elif page == "pause":
			_show("")
		return
	if page != "":
		return
	if event is InputEventMouseMotion:
		yaw = wrapf(yaw - event.relative.x * 0.0023, -PI, PI)
		pitch = clampf(pitch - event.relative.y * 0.0023, -Motor.PITCH_LIMIT, Motor.PITCH_LIMIT)
	elif event.is_action_pressed("hitscan"):
		weapon = 1
	elif event.is_action_pressed("projectile"):
		weapon = 2
	elif event.is_action_pressed("melee"):
		weapon = 3
	elif event.is_action_pressed("profile"):
		profile = 1 - profile
	elif event.is_action_pressed("jump"):
		jump_edge = true
	elif event.is_action_pressed("attack") and attacks.size() < 10:
		attacks.append(weapon)


func _command(seq: int) -> PackedFloat32Array:
	var axis := Vector2.ZERO
	var jump := false
	var attack := 0
	if page == "":
		axis = Input.get_vector("left", "right", "forward", "back")
		jump = jump_edge or Input.is_action_pressed("jump")
		jump_edge = false
		if not attacks.is_empty():
			attack = attacks.pop_front()
	return Command.make(seq, axis, yaw, pitch, jump, profile, attack)


func _process(_delta: float) -> void:
	if not camera or session.own == 0:
		return
	camera.position = session.camera_position()
	camera.rotation = Vector3(pitch, yaw, 0)
	var health := 100
	if session.latest_rows.has(session.own):
		health = session.latest_rows[session.own][3]
	hud_status.text = "%s   |   %s   |   %s   |   %.1f m/s" % [
		"%d HP" % health if health > 0 else "Respawning…", WEAPONS[weapon],
		"VQ3" if profile == Motor.Profile.VQ3 else "CPM", session.local_speed()]
