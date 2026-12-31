extends Node3D

const Arena = preload("res://game/arena.gd")
const Motor = preload("res://game/motor.gd")
const HalfLife = preload("res://game/half_life.gd")

const AMBIENCE = preload("res://art/audio/arena_wind.ogg")
const STEPS := [
	preload("res://art/audio/step_1.ogg"), preload("res://art/audio/step_2.ogg"),
	preload("res://art/audio/step_3.ogg"), preload("res://art/audio/step_4.ogg"),
]
const REVOLVER := [preload("res://art/audio/revolver.ogg")]
const SHOTGUN := [preload("res://art/audio/shotgun.ogg")]
const SWINGS := [preload("res://art/audio/swing_1.ogg"), preload("res://art/audio/swing_2.ogg")]
const BOW := [preload("res://art/audio/bow.ogg")]
const BODY_HITS := [preload("res://art/audio/body_hit_1.ogg"), preload("res://art/audio/body_hit_2.ogg")]
const WORLD_HITS := [preload("res://art/audio/world_hit_1.ogg"), preload("res://art/audio/world_hit_2.ogg")]
# Each cue specifies its variants, playback trim, and audible radius in meters.
const COMBAT := {
	Arena.Cue.REVOLVER: [REVOLVER, -4.0, 50.0],
	Arena.Cue.SHOTGUN: [SHOTGUN, -3.0, 55.0],
	Arena.Cue.SWING: [SWINGS, -8.0, 18.0],
	Arena.Cue.MELEE_CONTACT: [SWINGS, -8.0, 18.0],
	Arena.Cue.PICKUP: [WORLD_HITS, -6.0, 12.0],
	Arena.Cue.HEAL: [[], -6.0, 12.0],
	Arena.Cue.BOW: [BOW, -7.0, 25.0],
	Arena.Cue.BODY_HIT: [BODY_HITS, -2.0, 28.0],
	Arena.Cue.WORLD_HIT: [WORLD_HITS, -5.0, 32.0],
}
const MAX_VOICES := 24
const BULLET_HITS := ["bullet_hit1", "bullet_hit2"]
const RICOCHETS := ["ric1", "ric2", "ric3", "ric4", "ric5"]
const BOLT_BODY_HITS := ["xbow_hitbod1", "xbow_hitbod2"]
const BOLT_WORLD_HITS := ["xbow_hit1", "xbow_hit2"]
const LOCAL_SOUNDS := {
	Arena.Cue.REVOLVER: {Arena.Attack.REVOLVER: ["357_shot1", "357_shot2"]},
	Arena.Cue.SHOTGUN: {Arena.Attack.SHOTGUN: ["sbarrel1"]},
	Arena.Cue.SWING: {Arena.Attack.MELEE: ["cbar_miss1"]},
	Arena.Cue.BOW: {Arena.Attack.CROSSBOW: ["xbow_fire1"]},
	Arena.Cue.BODY_HIT: {
		Arena.Attack.REVOLVER: BULLET_HITS, Arena.Attack.SHOTGUN: BULLET_HITS,
		Arena.Attack.MELEE: ["cbar_hitbod1", "cbar_hitbod2", "cbar_hitbod3"],
		Arena.Attack.CROSSBOW: BOLT_BODY_HITS, Arena.Attack.BOW: BOLT_BODY_HITS,
	},
	Arena.Cue.WORLD_HIT: {
		Arena.Attack.REVOLVER: RICOCHETS, Arena.Attack.SHOTGUN: RICOCHETS,
		Arena.Attack.MELEE: ["cbar_hit1", "cbar_hit2"],
		Arena.Attack.CROSSBOW: BOLT_WORLD_HITS, Arena.Attack.BOW: BOLT_WORLD_HITS,
	},
}

var half_life: HalfLife
var local_contact_tick := -1
var stride := {}
var remote_motion := {}
var last_event := 0
var pending: Array[Array] = []
var variation := RandomNumberGenerator.new()


func start() -> void:
	var ambience := AudioStreamPlayer.new()
	ambience.stream = AMBIENCE
	ambience.bus = &"Ambience"
	add_child(ambience)
	ambience.play()


func stop() -> void:
	for player in get_children():
		player.stop()


func forget_actor(id: int) -> void:
	stride.erase(id)
	remote_motion.erase(id)


func remote_step(id: int, origin: Vector3, life: int, grounded: bool, speed: float, crouched: bool, enemy: bool) -> void:
	var previous: Array = remote_motion.get(id, [])
	remote_motion[id] = [origin, life, grounded]
	if previous.is_empty() or previous[1] != life or not previous[2] or not grounded:
		stride.erase(id)
		return
	step(id, origin - previous[0], speed, crouched, origin, enemy)


func step(id: int, travel: Vector3, speed: float, crouched: bool, origin: Vector3, enemy := false) -> void:
	if speed < 0.35 or travel.length_squared() > 1.4 * 1.4:
		stride.erase(id)
		return
	var sprint := inverse_lerp(Motor.WALK_SPEED, Motor.SPRINT_SPEED, clampf(speed, Motor.WALK_SPEED, Motor.SPRINT_SPEED))
	var spacing := 1.0 if crouched else lerpf(1.65, 2.55, sprint)
	var phase: float = stride.get(id, 0.55) + travel.length() / spacing
	stride[id] = fposmod(phase, 1.0)
	if phase < 1.0:
		return
	var gain := -9.0 if id == 0 else (2.0 if enemy else -6.0)
	gain += -9.0 if crouched else sprint * 2.0
	_play(STEPS, gain, 26.0 if enemy else 19.0, origin - Vector3.UP * Motor.STANDING_HEIGHT * 0.5, id == 0,
		0.88 if enemy else 1.0)


func receive(events: Array, own: int) -> void:
	# Snapshots repeat recent events to cover gaps in the unreliable channel.
	for event: Array in events:
		if event[0] <= last_event:
			continue
		last_event = event[0]
		if event[4] == own:
			_combat(event, true)
		else:
			pending.append(event)


func play_pending(tick: float) -> void:
	while not pending.is_empty() and pending.front()[1] <= tick:
		var event: Array = pending.pop_front()
		if tick - event[1] < Arena.SOUND_HISTORY_TICKS:
			_combat(event, false)


func _combat(event: Array, centered: bool) -> void:
	var kind: int = event[2]
	var cue: Array = COMBAT[kind]
	var clips: Array = cue[0]
	var pitch := 1.45 if kind == Arena.Cue.PICKUP else 1.0
	if kind == Arena.Cue.MELEE_CONTACT and centered:
		local_contact_tick = event[1]
	if half_life:
		if kind == Arena.Cue.MELEE_CONTACT:
			# The separate impact event plays the crowbar hit instead of a miss.
			return
		var stream: AudioStream
		if kind == Arena.Cue.PICKUP:
			stream = half_life.sound("items/9mmclip1")
		elif kind == Arena.Cue.HEAL:
			stream = half_life.sound("items/smallmedkit1")
		elif LOCAL_SOUNDS.has(kind):
			var variants: Array = LOCAL_SOUNDS[kind].get(event[5], [])
			if not variants.is_empty():
				stream = half_life.sound("weapons/" + variants[variation.randi_range(0, variants.size() - 1)])
		if stream:
			clips = [stream]
			pitch = 1.0
	if not clips.is_empty():
		_play(clips, cue[1] - (0.0 if centered else 3.0), cue[2], event[3], centered, pitch)


func _play(clips: Array, gain: float, radius: float, origin: Vector3, centered: bool, pitch := 1.0) -> void:
	if get_child_count() > MAX_VOICES:
		return
	var stream: AudioStream = clips[variation.randi_range(0, clips.size() - 1)]
	pitch *= variation.randf_range(0.96, 1.04)
	if centered:
		var voice := AudioStreamPlayer.new()
		voice.stream = stream
		voice.bus = &"Effects"
		voice.volume_db = gain
		voice.pitch_scale = pitch
		add_child(voice)
		voice.finished.connect(voice.queue_free)
		voice.play()
	else:
		var voice := AudioStreamPlayer3D.new()
		voice.stream = stream
		voice.bus = &"Effects"
		voice.position = origin
		voice.max_distance = radius
		voice.unit_size = minf(4.0, radius * 0.15)
		voice.max_db = gain
		voice.volume_db = gain
		voice.pitch_scale = pitch
		add_child(voice)
		voice.finished.connect(voice.queue_free)
		voice.play()
