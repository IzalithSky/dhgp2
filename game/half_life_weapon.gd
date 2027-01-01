extends Skeleton3D
## First-person Studio animation. The arena still decides when a shot or reload succeeds.

const HalfLife = preload("res://game/half_life.gd")
const Model = preload("res://game/goldsrc_model.gd")
const MISSES := ["attack1miss", "attack2", "attack3"]
const HITS := ["attack1", "attack2hit", "attack3hit"]

var pack: HalfLife
var model: Model
var slot: int
var empty := false
var sequence := ""
var elapsed := 0.0
var rate := 1.0
var reloading := false
var swing := 0
var shell_bone := -1
var effect := AudioStreamPlayer.new()


func _init(assets: HalfLife, weapon: int) -> void:
	pack = assets
	slot = weapon
	model = pack.view_model(slot)
	if slot == 2:
		shell_bone = model.bone_names.find("shell")
	basis = Model.AXES.scaled(Vector3.ONE * 0.03)
	var skin := Skin.new()
	for i in model.parents.size():
		add_bone("joint%d" % i)
		set_bone_parent(i, model.parents[i])
		skin.add_bind(i, Transform3D.IDENTITY)
	var geometry := MeshInstance3D.new()
	geometry.mesh = model.mesh
	geometry.skin = skin
	geometry.skeleton = NodePath("..")
	geometry.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(geometry)
	effect.bus = &"Effects"
	effect.volume_db = -6.0
	add_child(effect)
	set_process(false)


func equip(loaded: bool) -> void:
	empty = not loaded
	var draw := "draw"
	if slot == 4:
		draw = "draw2" if empty else "draw1"
	_play(draw)
	set_process(true)


func holster() -> void:
	set_process(false)
	effect.stop()


func attack(contact: bool) -> void:
	match slot:
		1: _play("fire1")
		2: _play("shoot")
		3:
			_play(HITS[swing] if contact else MISSES[swing])
			swing = (swing + 1) % HITS.size()
		4: _play("fire3" if empty else "fire1")


func reload_weapon(seconds: float, label: String, offset: float) -> void:
	_play(label)
	reloading = true
	rate = model.clips[sequence].duration() / seconds
	elapsed = offset * rate
	_apply_pose()
	if slot == 2 and label != "start_reload":
		_sound("scock1" if label == "pump" else "reload1")


func idle() -> void:
	_play(_idle_name())


func _idle_name() -> String:
	if slot == 2:
		return "sm_idle"
	return "idle2" if slot == 4 and empty else "idle1"


func _play(label: String) -> void:
	reloading = false
	rate = 1.0
	elapsed = 0.0
	sequence = label
	_apply_pose()


func _process(delta: float) -> void:
	var previous := elapsed
	elapsed += delta * rate
	var clip := model.clips[sequence]
	# Timed against the source clip so reload sounds follow playback speed.
	if sequence == "shoot" and previous < 0.5 and elapsed >= 0.5:
		_sound("scock1")
	elif sequence == "reload":
		if slot == 1 and previous < 70.0 / clip.fps and elapsed >= 70.0 / clip.fps:
			_sound("357_reload1")
		elif slot == 4 and previous < 1.5 and elapsed >= 1.5:
			_sound("xbow_reload1")
	# Hold the last pose until the server advances or cancels the reload.
	if not reloading and elapsed >= clip.duration():
		elapsed = fmod(elapsed - clip.duration(), model.clips[_idle_name()].duration())
		sequence = _idle_name()
	elif sequence.begins_with("idle") and sequence != _idle_name():
		idle()
	_apply_pose()


func _apply_pose() -> void:
	model.clips[sequence].apply(self, elapsed)
	# The shotgun parks the loose shell at the eye outside the insertion clip.
	# Collapse its skinned triangles until the next insertion.
	if shell_bone >= 0 and sequence != "reload":
		set_bone_pose_scale(shell_bone, Vector3.ZERO)


func _sound(stem: String) -> void:
	var stream := pack.sound("weapons/" + stem)
	if stream:
		effect.stream = stream
		effect.play()
