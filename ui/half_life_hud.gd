extends Control
## Original health and ammo glyphs from the optional local 640 HUD atlas.

const HalfLife = preload("res://game/half_life.gd")
const Inventory = preload("res://game/inventory.gd")
const AMBER := Color("#ffab28")
const LOW_HEALTH := Color("#ff5629")

var digits: Array[Texture2D] = []
var cross: Texture2D
var divider: Texture2D
var ammo_icons: Dictionary[int, Texture2D] = {}
var health := 0
var loaded := 0
var reserve := 0
var ammo := Inventory.Ammo.NONE


func set_pack(pack: HalfLife) -> void:
	digits.clear()
	cross = null
	divider = null
	ammo_icons.clear()
	if pack:
		for i in 10:
			var digit := pack.hud_texture(7, Rect2i(24 * i, 0, 20, 24))
			if not digit:
				digits.clear()
				break
			digits.append(digit)
		cross = pack.hud_texture(7, Rect2i(80, 24, 32, 32))
		divider = pack.hud_texture(7, Rect2i(240, 0, 2, 40))
		for kind in range(Inventory.Ammo.CARTRIDGE, Inventory.Ammo.BALL + 1):
			ammo_icons[kind] = pack.inventory_icon(kind, false)
	queue_redraw()


func update_values(hp: int, kind: int, in_weapon: int, in_inventory: int) -> void:
	if health == hp and ammo == kind and loaded == in_weapon and reserve == in_inventory:
		return
	health = hp
	ammo = kind as Inventory.Ammo
	loaded = in_weapon
	reserve = in_inventory
	queue_redraw()


func shows_health() -> bool:
	return health > 0 and cross != null and digits.size() == 10


func shows_ammo() -> bool:
	return health > 0 and ammo_icons.get(ammo) != null and divider != null and digits.size() == 10


func _draw() -> void:
	var baseline := size.y - 24
	if shows_health():
		var tint := LOW_HEALTH if health <= 25 else AMBER
		_draw_glyph(cross, Vector2(24, baseline - 32), tint)
		_draw_number(str(health), Vector2(62, baseline - 24), tint)
	if shows_ammo():
		var ammo_icon := ammo_icons[ammo]
		var reserve_text := str(reserve)
		var loaded_text := str(loaded)
		var right := size.x - 24
		var tint := LOW_HEALTH if loaded == 0 and reserve == 0 else AMBER
		_draw_glyph(ammo_icon, Vector2(right - 24, baseline - 24), tint)
		right -= 30 + reserve_text.length() * 20
		_draw_number(reserve_text, Vector2(right, baseline - 24), tint)
		right -= 10
		_draw_glyph(divider, Vector2(right, baseline - 32), tint)
		right -= 8 + loaded_text.length() * 20
		_draw_number(loaded_text, Vector2(right, baseline - 24), tint)


func _draw_number(value: String, at: Vector2, tint: Color) -> void:
	for digit in value:
		_draw_glyph(digits[int(digit)], at, tint)
		at.x += 20


func _draw_glyph(texture: Texture2D, at: Vector2, tint: Color) -> void:
	draw_texture(texture, at + Vector2.ONE, Color(0.06, 0.05, 0.04, 0.8))
	draw_texture(texture, at, tint)
