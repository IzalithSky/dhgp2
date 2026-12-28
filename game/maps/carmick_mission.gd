extends Node3D

enum Phase { WAITING, CAPTURE, EXTRACTION, VICTORY, DEFEAT }

const CAPTURE_LIMIT := 10
const ACTIVE_POINTS := 3
const CAPTURE_TICKS := 180
const EXTRACTION_TICKS := 300
const WAVE_TICKS := 3600
const MELEE_PER_WAVE := 4
const RANGED_PER_WAVE := 4
const CAPTURE_RADIUS := 2.0
const EXTRACTION_HALF_WIDTH := 2.1617

@onready var capture_points := $CapturePoints
@onready var extraction: Marker3D = $Extraction
@export var enemy_spawn_path: NodePath = ^"EnemySpawns/Spawner0"
@onready var enemy_spawn: Marker3D = get_node(enemy_spawn_path)

var phase := Phase.WAITING
var captured := 0
var active: Dictionary[int, int] = {}
var extraction_ticks := 0
var remaining_points: Array[int] = []
var next_wave := 0


func tick(players: Array[Vector3], now: int) -> bool:
	if phase == Phase.WAITING:
		if players.is_empty():
			return false
		for index in capture_points.get_child_count():
			remaining_points.append(index)
		remaining_points.shuffle()
		phase = Phase.CAPTURE
		_refill()
	if players.is_empty():
		phase = Phase.DEFEAT
		return false

	if phase == Phase.CAPTURE:
		for index: int in active.keys():
			var point: Marker3D = capture_points.get_child(index)
			if not players.any(func(at: Vector3): return _in_capture(at - point.global_position)):
				continue
			active[index] += 1
			if active[index] == CAPTURE_TICKS:
				active.erase(index)
				captured += 1
				if captured == CAPTURE_LIMIT:
					active.clear()
					phase = Phase.EXTRACTION
					return false
		_refill()
		if now >= next_wave:
			next_wave = now + WAVE_TICKS
			return true
	elif phase == Phase.EXTRACTION:
		if players.any(func(at: Vector3): return _in_extraction(at - extraction.global_position)):
			extraction_ticks += 1
			if extraction_ticks == EXTRACTION_TICKS:
				phase = Phase.VICTORY
		else:
			extraction_ticks = 0
	return false


func state() -> Dictionary:
	return {"phase": phase, "captured": captured, "points": active.duplicate(), "extraction": extraction_ticks}


func _refill() -> void:
	while active.size() < ACTIVE_POINTS and not remaining_points.is_empty():
		active[remaining_points.pop_back()] = 0


static func _in_capture(offset: Vector3) -> bool:
	return offset.y >= 0.0 and offset.y <= 2.3 and Vector2(offset.x, offset.z).length_squared() <= CAPTURE_RADIUS ** 2


static func _in_extraction(offset: Vector3) -> bool:
	return offset.y >= 0.0 and offset.y <= 4.0 and absf(offset.x) <= EXTRACTION_HALF_WIDTH and absf(offset.z) <= EXTRACTION_HALF_WIDTH
