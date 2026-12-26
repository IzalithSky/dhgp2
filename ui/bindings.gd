extends RefCounted

const PATH := "user://bindings.cfg"
const DEFAULTS := {
	"forward": KEY_W, "back": KEY_S, "left": KEY_A, "right": KEY_D, "jump": KEY_SPACE,
	"attack": -MOUSE_BUTTON_LEFT, "hitscan": KEY_1, "projectile": KEY_2, "melee": KEY_3,
	"profile": KEY_TAB, "menu": KEY_ESCAPE,
}
const LABELS := {
	"forward": "Move forward", "back": "Move backward", "left": "Strafe left",
	"right": "Strafe right", "jump": "Jump", "attack": "Attack",
	"hitscan": "Select hitscan", "projectile": "Select projectile", "melee": "Select melee",
	"profile": "Switch movement profile", "menu": "Open game menu",
}

var values: Dictionary = DEFAULTS.duplicate()


func load_saved() -> void:
	var config := ConfigFile.new()
	if config.load(PATH) == OK:
		var saved := {}
		for action in DEFAULTS:
			var code: Variant = config.get_value("bindings", action, DEFAULTS[action])
			if code is int and code != 0 and code >= -9 and code <= 0x1ffffff and not saved.values().has(code):
				saved[action] = code
		if saved.size() == DEFAULTS.size():
			values = saved
	apply()


func rebind(action: String, code: int) -> Error:
	var previous := values.duplicate()
	var conflict: Variant = values.find_key(code)
	if conflict != null:
		values[conflict] = values[action]
	values[action] = code
	var result := _save()
	if result == OK:
		apply()
	else:
		values = previous
	return result


func _save() -> Error:
	var config := ConfigFile.new()
	for action in values:
		config.set_value("bindings", action, values[action])
	return config.save(PATH)


func apply() -> void:
	for action in values:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		Input.action_release(action)
		InputMap.action_erase_events(action)
		var code: int = values[action]
		var event: InputEvent
		if code > 0:
			var key := InputEventKey.new()
			key.physical_keycode = code as Key
			event = key
		else:
			var mouse := InputEventMouseButton.new()
			mouse.button_index = -code as MouseButton
			event = mouse
		InputMap.action_add_event(action, event)


func description(action: String) -> String:
	var code: int = values[action]
	if code > 0:
		var key := code as Key
		if DisplayServer.get_name() != "headless":
			key = DisplayServer.keyboard_get_keycode_from_physical(key)
		return OS.get_keycode_string(key)
	var buttons := ["", "Mouse left", "Mouse right", "Mouse middle", "Wheel up",
		"Wheel down", "Wheel left", "Wheel right", "Mouse 4", "Mouse 5"]
	return buttons[-code]
