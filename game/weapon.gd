extends Node3D

const CombatArt = preload("res://game/combat_art.gd")
const HalfLife = preload("res://game/half_life.gd")
const HalfLifeWeapon = preload("res://game/half_life_weapon.gd")
const CROSSBOW_MODEL = preload("res://game/models/crossbow.glb")

const MUZZLE := Vector3(0.24, -0.22, -0.70)
const CROSSBOW_MUZZLE := Vector3(0.12, -0.18, -1.0)
const PROJECTILE_COLOR := Color("#b9ff46")
const TRACER_COLOR := Color("#ffd17c")
const COLORS := [Color("#713eb7"), Color("#a451cb"), Color("#b38ac9")]
const ASSETS := ["western_revolver", "western_shotgun", "sword"]
const CROSSBOW := 4
const BOW := 5
const SPRINT_PITCH := deg_to_rad(17.0)
const SPRINT_POSE_SECONDS := 0.14

var receiver: StandardMaterial3D
var tip: MeshInstance3D
var muzzle: Marker3D
var selected := 0
var visual: Node3D
var sprint_pose: Node3D
var placeholder: Node3D
var receiver_mesh: MeshInstance3D
var models: Dictionary[int, Node3D] = {}
var attack_time := 0.0
var attack_weapon := 0
var reloading := false
var reload_deadline := 0
var flash: MeshInstance3D
var half_life: HalfLife
var studio: HalfLifeWeapon


func _ready() -> void:
	set_process(false)
	visual = Node3D.new()
	if get_parent() is Camera3D:
		# Keep the sprint tilt separate from recoil, reload poses and the muzzle marker.
		sprint_pose = Node3D.new()
		add_child(sprint_pose)
		sprint_pose.add_child(visual)
	else:
		add_child(visual)
	placeholder = Node3D.new()
	visual.add_child(placeholder)
	receiver = _material(COLORS[0], 0.52, 0.18)
	var dark_metal := _material(Color("#43344d"), 0.4, 0.42)
	receiver_mesh = _box(Vector3(0.24, -0.24, -0.36), Vector3(0.17, 0.14, 0.36), receiver)
	_box(Vector3(0.24, -0.29, -0.26), Vector3(0.11, 0.14, 0.14), _material(Color("#302638"), 0.9, 0.0))
	tip = _box(Vector3(0.24, -0.22, -0.60), Vector3(0.09, 0.09, 0.20), dark_metal)
	_box(Vector3(0.24, -0.168, -0.39), Vector3(0.06, 0.018, 0.20), _material(Color("#c197d9"), 0.34, 0.25))
	var side_plate := _material(Color("#9c72b7"), 0.58, 0.23)
	_box(Vector3(0.153, -0.232, -0.39), Vector3(0.018, 0.068, 0.20), side_plate)
	_box(Vector3(0.24, -0.15, -0.48), Vector3(0.045, 0.032, 0.028), dark_metal)
	muzzle = Marker3D.new()
	muzzle.name = "Muzzle"
	muzzle.position = MUZZLE
	add_child(muzzle)
	flash = MeshInstance3D.new()
	var glow := CylinderMesh.new()
	glow.top_radius = 0.0
	glow.bottom_radius = 0.025
	glow.height = 0.12
	glow.radial_segments = 6
	flash.mesh = glow
	var light := StandardMaterial3D.new()
	light.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	light.albedo_color = Color("#ffca77")
	flash.material_override = light
	flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	flash.position = MUZZLE + Vector3.FORWARD * glow.height * 0.5
	flash.rotation.x = -PI / 2.0
	flash.hide()
	visual.add_child(flash)


func set_half_life(pack: HalfLife) -> void:
	if half_life == pack:
		return
	half_life = pack
	holster()
	for model in models.values():
		if model:
			model.queue_free()
	models.clear()


func holster() -> void:
	if studio:
		studio.holster()
	studio = null
	selected = 0
	reloading = false
	reload_deadline = 0
	visual.hide()
	if sprint_pose:
		sprint_pose.rotation.x = 0.0
	_reset_pose()


func select(weapon: int, loaded := true) -> void:
	if selected == weapon:
		if studio:
			studio.empty = not loaded
		return
	holster()
	selected = weapon
	if weapon < 1 or weapon > BOW:
		return
	visual.show()
	muzzle.position = muzzle_offset(weapon)
	if not models.has(weapon):
		var model: Node3D
		if half_life and weapon <= CROSSBOW:
			if get_parent() is Camera3D:
				if half_life.view_model(weapon):
					model = HalfLifeWeapon.new(half_life, weapon)
			else:
				model = half_life.held_model(weapon, muzzle.position)
		if model:
			visual.add_child(model)
		else:
			model = _fallback(weapon)
		models[weapon] = model
	studio = models[weapon] as HalfLifeWeapon
	if studio:
		studio.equip(loaded)
	for index in models:
		if models[index]:
			models[index].visible = index == weapon
	placeholder.visible = models[weapon] == null
	if not placeholder.visible:
		return
	receiver.albedo_color = COLORS[mini(weapon, ASSETS.size()) - 1]
	var body := receiver_mesh.mesh as BoxMesh
	body.size.z = 0.46 if weapon == 2 else 0.36
	receiver_mesh.position.z = -0.31 if weapon == 2 else -0.36
	var barrel := tip.mesh as BoxMesh
	barrel.size = Vector3(0.15, 0.15, 0.28) if weapon == 2 else Vector3(0.09, 0.09, 0.20)
	tip.position.z = MUZZLE.z + barrel.size.z * 0.5
	if weapon == 3:
		barrel.size = Vector3(0.048, 0.022, 0.20)


func _fallback(weapon: int) -> Node3D:
	var model: Node3D
	if weapon == CROSSBOW:
		model = CROSSBOW_MODEL.instantiate()
	elif weapon <= ASSETS.size():
		model = CombatArt.instantiate(ASSETS[weapon - 1])
	if model:
		visual.add_child(model)
		model.position = muzzle.position
		if weapon == 2 and get_parent() is Camera3D:
			# Lift the receiver into frame with the barrel tip at the muzzle.
			model.rotation = Vector3(-0.21, -0.055, 0.0)
		for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return model


func set_sprint_pose(active: bool, delta: float) -> void:
	var target := -SPRINT_PITCH if active else 0.0
	sprint_pose.rotation.x = move_toward(sprint_pose.rotation.x, target, SPRINT_PITCH * delta / SPRINT_POSE_SECONDS)


func set_reloading(active: bool, seconds := 1.0, clip := "reload", deadline := 0, elapsed := 0.0) -> void:
	if reloading == active and reload_deadline == deadline:
		return
	reloading = active
	reload_deadline = deadline
	_reset_pose()
	if studio:
		if reloading:
			studio.reload_weapon(seconds, clip, elapsed)
		else:
			studio.idle()
	elif reloading:
		visual.position.y = -0.55 if get_parent() is Camera3D else -0.35


func _reset_pose() -> void:
	set_process(false)
	flash.hide()
	visual.transform = Transform3D.IDENTITY


func play_attack(weapon: int, contact := false) -> void:
	if reloading:
		return
	if studio:
		studio.attack(contact)
	elif weapon == CROSSBOW:
		if not models.has(weapon):
			select(weapon)
		var animation := models[weapon].get_node_or_null("AnimationPlayer") as AnimationPlayer
		if animation:
			animation.stop()
			animation.play(&"Fire")
			animation.advance(0.0)
			_reset_pose()
			return
	attack_weapon = weapon
	attack_time = 0.0
	flash.visible = weapon == 1 or weapon == 2
	flash.position = MUZZLE + Vector3.FORWARD * 0.06
	if studio:
		flash.position = Vector3(0.16, -0.22, -1.0) if weapon == 2 else Vector3(0.18, -0.18, -0.76)
	var flash_width := 1.45 if weapon == 2 else 1.0
	flash.scale = Vector3(flash_width, 1.0, flash_width)
	set_process(true)


func _process(delta: float) -> void:
	attack_time += delta
	if attack_time >= 0.042:
		flash.hide()
	if studio:
		set_process(flash.visible)
		return
	var duration := 0.28 if attack_weapon == 3 else (0.34 if attack_weapon == 2 else 0.23)
	var progress := minf(attack_time / duration, 1.0)
	var weight := sin(progress * PI)
	if progress >= 1.0:
		set_process(false)
		visual.transform = Transform3D.IDENTITY
	elif attack_weapon == 3:
		visual.rotation = Vector3(-0.45 * weight, 0.7 * sin(progress * TAU) * weight, -0.35 * weight)
		visual.position = Vector3(-0.17 * weight, 0.08 * weight, -0.05 * weight)
	else:
		var rise := 0.035
		var recovery := clampf((attack_time - rise) / (duration - rise), 0.0, 1.0)
		var recoil := attack_time / rise if attack_time < rise else (1.0 - recovery) ** 2
		var pitch_kick := recoil * (0.16 if attack_weapon == 1 else 0.26)
		var pivot := Vector3(MUZZLE.x, MUZZLE.y, -0.22)
		var rotation_basis := Basis(Vector3.RIGHT, pitch_kick)
		var kick := Vector3.BACK * recoil * (0.045 if attack_weapon == 1 else 0.08)
		visual.transform = Transform3D(rotation_basis, pivot - rotation_basis * pivot + kick)


static func muzzle_offset(weapon: int) -> Vector3:
	return CROSSBOW_MUZZLE if weapon == CROSSBOW else MUZZLE


static func muzzle_at(eye: Vector3, yaw: float, pitch: float, weapon := 0) -> Vector3:
	return eye + Basis.from_euler(Vector3(pitch, yaw, 0)) * muzzle_offset(weapon)


func _box(at: Vector3, size: Vector3, material: StandardMaterial3D) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	part.mesh = mesh
	part.material_override = material
	part.position = at
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	placeholder.add_child(part)
	return part


func _material(color: Color, roughness: float, metalness: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	material.roughness = roughness
	material.metallic = metalness
	return material
