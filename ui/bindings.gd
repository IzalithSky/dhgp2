extends RefCounted

const PATH := "user://bindings.cfg"
const SLOTS := 2
const DEFAULTS := {
	"forward": [KEY_W, 0], "back": [KEY_S, 0], "left": [KEY_A, 0], "right": [KEY_D, 0],
	"jump": [KEY_SPACE, -MOUSE_BUTTON_WHEEL_DOWN], "attack": [-MOUSE_BUTTON_LEFT, 0],
	"reload": [KEY_R, 0], "heal": [KEY_V, 0],
	"interact": [KEY_F, 0], "inventory": [KEY_TAB, 0],
	"hitscan": [KEY_1, 0], "projectile": [KEY_2, 0], "melee": [KEY_3, 0],
	"crossbow": [KEY_4, 0],
	"crouch": [KEY_CTRL, 0], "sprint": [KEY_SHIFT, 0], "zoom": [-MOUSE_BUTTON_RIGHT, 0], "menu": [KEY_ESCAPE, 0],
}
const LABELS := {
	"forward": "Move forward", "back": "Move backward", "left": "Strafe left",
	"right": "Strafe right", "jump": "Jump", "crouch": "Crouch", "sprint": "Hold to sprint", "attack": "Attack",
	"reload": "Reload / hold to unload", "heal": "Use medkit", "interact": "Interact", "inventory": "Inventory",
	"hitscan": "Select revolver", "projectile": "Select shotgun", "melee": "Select melee",
	"crossbow": "Select crossbow",
	"zoom": "Hold to zoom", "menu": "Game menu",
}

var values: Dictionary = DEFAULTS.duplicate(true)


func load_saved() -> void:
	var config := ConfigFile.new()
	if config.load(PATH) == OK:
		var used := {}
		var unspecified: Array[Vector2i] = []
		var actions := DEFAULTS.keys()
		for index in range(actions.size()):
			var action: String = actions[index]
			var stored: Variant = config.get_value("bindings", action, [])
			var slots: Array = stored if stored is Array else [stored]
			values[action] = [0, 0]
			for slot in range(SLOTS):
				if slot >= slots.size() or not slots[slot] is int:
					unspecified.append(Vector2i(index, slot))
					continue
				var code: int = slots[slot]
				if code != 0 and code >= -9 and code <= 0x1ffffff and not used.has(code):
					values[action][slot] = code
					used[code] = true
		for entry in unspecified:
			var action: String = actions[entry.x]
			var code: int = DEFAULTS[action][entry.y]
			if code != 0 and not used.has(code):
				values[action][entry.y] = code
				used[code] = true
	apply()


func rebind(action: String, slot: int, code: int) -> Error:
	var previous := values.duplicate(true)
	if code != 0:
		for other in values:
			var old_slot: int = values[other].find(code)
			if old_slot >= 0:
				values[other][old_slot] = values[action][slot]
				break
	values[action][slot] = code
	var config := ConfigFile.new()
	for name in values:
		config.set_value("bindings", name, values[name])
	var result := config.save(PATH)
	if result == OK:
		apply()
	else:
		values = previous
	return result


func apply() -> void:
	for action in values:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		Input.action_release(action)
		InputMap.action_erase_events(action)
		for code: int in values[action]:
			if code > 0:
				var key := InputEventKey.new()
				key.physical_keycode = code as Key
				InputMap.action_add_event(action, key)
			elif code < 0:
				var mouse := InputEventMouseButton.new()
				mouse.button_index = -code as MouseButton
				InputMap.action_add_event(action, mouse)


func is_held(action: String) -> bool:
	for code: int in values[action]:
		if code > 0 and Input.is_physical_key_pressed(code as Key):
			return true
		if code < 0 and (-code < MOUSE_BUTTON_WHEEL_UP or -code > MOUSE_BUTTON_WHEEL_RIGHT):
			if Input.is_mouse_button_pressed(-code as MouseButton):
				return true
	return false


func description(action: String, slot := -1) -> String:
	if slot < 0:
		for index in range(SLOTS):
			if values[action][index] != 0:
				return description(action, index)
		return "Unbound"
	var code: int = values[action][slot]
	if code > 0:
		var key := code as Key
		if DisplayServer.get_name() != "headless":
			key = DisplayServer.keyboard_get_keycode_from_physical(key)
		return OS.get_keycode_string(key)
	var buttons := ["Unbound", "Mouse left", "Mouse right", "Mouse middle", "Wheel up",
		"Wheel down", "Wheel left", "Wheel right", "Mouse 4", "Mouse 5"]
	return buttons[-code]
