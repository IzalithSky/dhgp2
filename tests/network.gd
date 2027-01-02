extends "res://tests/checks.gd"

const Session = preload("res://game/session.gd")
const Arena = preload("res://game/arena.gd")
const HollowArt = preload("res://game/hollow_art.gd")
const Motor = preload("res://game/motor.gd")
const Command = preload("res://game/command.gd")
const Link = preload("res://tests/udp_link.gd")
const ArenaAudio = preload("res://game/arena_audio.gd")
const Inventory = preload("res://game/inventory.gd")

var axis := Vector2.ZERO
var heading := 0.0
var input_pitch := 0.0
var jump := false
var crouch := false
var sprint := false
var fire := 0
var reload_press := false
var unload_press := false
var interact_press := false
var heal_press := false
var inventory_action := Vector2i.ZERO
var viewports: Array[SubViewport] = []
var main_scene: PackedScene


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	main_scene = load(ProjectSettings.get_setting("application/run/main_scene")) as PackedScene
	check(main_scene != null, "load configured game scene for network endpoints")
	if not main_scene:
		finish("network")
		return
	var host_ui := _endpoint("Server")
	var one := _endpoint("ClientOne")
	var two := _endpoint("ClientTwo")
	# Exercise mixed presentation on machines with a local Half-Life install.
	one.view_settings.use_half_life = false
	one._apply_weapon_settings()
	var server: Session = host_ui.session
	var first: Session = one.session
	var second: Session = two.session

	var args := OS.get_cmdline_user_args()
	if "--parish" in args or "--fortress" in args:
		var map_id := Arena.MapId.ELVEN_FORTRESS if "--fortress" in args else Arena.MapId.UNDEAD_PARISH
		var title: String = host_ui.MAP_TITLES[map_id]
		if Arena.map_available(map_id):
			await _check_runtime_map(server, first, second, map_id)
			await _finish_network(title + " dedicated server and two clients")
		else:
			await _finish_network(title + " network skipped without local assets")
		return

	var port := _port()
	if port == 0 or server.start_server(Session.Mode.DEDICATED, port) != OK:
		check(false, "bind dedicated ENet server")
		finish("network")
		return
	# Keep the bots running, outside aggro range of the two spawn slots.
	# Otherwise the stationary second client dies during the movement checks.
	server.arena.actors[-1].motor.reset(Vector3(-25, 0.87, -4))
	server.arena.actors[-2].motor.reset(Vector3(-25, 0.87, -10))
	var link := Link.new()
	root.add_child(link)
	check(link.start(port) == OK, "bind delayed/lossy loopback link")
	_join(one, link.front.get_local_port())
	# Connect one first so it starts in the launch pad's lane.
	await _until(func(): return first.own != 0, 240)
	_join(two, port)
	await _until(func(): return second.own != 0 and first.latest_rows.has(second.own), 240)
	check(first.own != 0 and second.own != 0 and first.own != second.own, "dedicated server accepts two ENet clients")
	if first.own == 0 or second.own == 0:
		finish("network")
		return
	check(server.view == null, "dedicated server has no audio playback nodes")

	for session in [server, first, second]:
		var map := session.arena.get_node_or_null("TestMap") as Node3D
		check(map != null and map.get_child_count() > 0, "each network endpoint runs the playable arena scene")
	var first_id := first.own
	var second_id := second.own
	var selection := InputEventKey.new()
	selection.physical_keycode = KEY_2
	selection.pressed = true
	var before_switch := server.arena.next_effect
	one._unhandled_input(selection)
	var sees_selection := func():
		return (second.view.weapons.has(first_id)
			and second.view.weapons[first_id].selected == Arena.Attack.SHOTGUN)
	var switched := await _until(sees_selection, 60)
	check(switched and server.arena.actors[first_id].weapon == Arena.Attack.SHOTGUN
		and server.arena.next_effect == before_switch, "a weapon switch replicates through loss before firing")

	# Let ENet continue to receive both command streams during a simulation hitch.
	server.set_physics_process(false)
	await frames(24)
	server.set_physics_process(true)
	await frames(30)
	check(first.sequence - server.arena.actors[first_id].ack < 18
		and second.sequence - server.arena.actors[second_id].ack < 12,
		"server discards stale movement after a hitch on both direct and lossy connections")
	first.local_input = _input_command
	await frames(20)
	crouch = true
	await frames(26)
	var player: Motor = server.arena.actors[first_id].motor
	check(player.crouched and first.predicted.crouched and
		second.view.weapons[first_id].position.y < Motor.EYE.y - 0.4,
		"crouch reaches the server, predicting client and remote view through packet loss")
	crouch = false
	await frames(26)
	check(not player.crouched and not first.predicted.crouched and
		is_equal_approx(second.view.weapons[first_id].position.y, Motor.EYE.y),
		"standing reaches both clients after crouch release")

	var sprinter := server.arena.actors[first_id]
	sprinter.inventory.loaded = 7
	sprint = true
	reload_press = true
	var stationary_reload := await _until(func(): return first.local_reload_weapon() == Arena.Attack.SHOTGUN, 35)
	check(stationary_reload and not first.local_sprinting(), "holding sprint while standing still allows reload over ENet")
	# Sprint away from the pad so its impulse cannot affect the speed check.
	axis = Vector2.DOWN
	await frames(36)
	check(absf(Motor.horizontal(player.velocity).length() - Motor.SPRINT_SPEED) < 0.1
		and absf(first.local_speed() - Motor.SPRINT_SPEED) < 0.1 and player.sprinting and first.local_sprinting(),
		"sprint reaches the same speed on the server and predicting client under loss")
	check(first.local_reload_weapon() == Arena.Attack.NONE and sprinter.reload_until == 0
		and first.local_ammo(Arena.Attack.SHOTGUN) == 7, "active sprint cancels the shotgun reload across packet loss")
	sprint = false
	await frames(36)
	check(absf(Motor.horizontal(player.velocity).length() - Motor.WALK_SPEED) < 0.1
		and absf(first.local_speed() - Motor.WALK_SPEED) < 0.1,
		"releasing sprint returns both peers to walking speed")
	axis = Vector2.ZERO
	sprinter.inventory.loaded = Arena.AMMO_CAPACITY[Arena.Attack.SHOTGUN]
	player.reset(Vector3(0, 0.87, 1))
	await frames(22)

	axis = Vector2.UP
	var peak := 0.0
	var client_peak := 0.0
	for i in range(110):
		await physics_frame
		peak = maxf(peak, Motor.horizontal(server.arena.actors[first_id].motor.velocity).length())
		client_peak = maxf(client_peak, first.local_speed())
	axis = Vector2.ZERO
	var launch_speed := Motor.horizontal(Motor.LAUNCH).length()
	check(peak >= launch_speed - 0.4 and client_peak >= launch_speed - 0.4,
		"predicted and authoritative movement both receive the pad impulse")
	check(peak < 34.0 and client_peak < 34.0, "loss and replay never stack the launch impulse")
	# CPM can carry the launch over the end ramp and out of the arena.
	var settled := await _until(func(): return player.grounded and player.velocity.is_zero_approx(), 260)
	check(settled, "pad launch settles or respawns")
	await frames(20)
	_converged(server, first, second, first_id)

	server.arena.actors[first_id].motor.reset(Vector3(-3, 0.85, 11))
	heading = 0.0
	await frames(20)
	axis = Vector2(1, -1).normalized()
	var hops := 0
	var too_fast := false
	var body := server.arena.actors[first_id].motor
	var saw_takeoff := false
	var saw_landing := false
	jump = true
	for i in range(140):
		var was_grounded: bool = body.grounded
		heading = wrapf(heading + 0.055, -PI, PI)
		await physics_frame
		hops += int(was_grounded and not body.grounded)
		too_fast = too_fast or maxf(Motor.horizontal(body.velocity).length(), first.local_speed()) > Motor.BHOP_CAP + 0.02
		saw_takeoff = saw_takeoff or first.view.jump_time < 0.10
		saw_landing = saw_landing or first.view.land_time < 0.12
	check(hops >= 2 and not too_fast, "CPM repeats held jumps and remains capped under loss")
	check(saw_takeoff and saw_landing and is_equal_approx(one.camera.fov, 90.0),
		"the predicting client shows takeoff and landing at fixed FOV through packet loss")
	axis = Vector2.ZERO
	jump = false
	await frames(90)
	_converged(server, first, second, first_id)

	# Place both players in a clear range slot.
	player.reset(Vector3(14, 0.87, 4))
	var opponent: Motor = server.arena.actors[second_id].motor
	opponent.reset(Vector3(14, 0.87, 1))
	heading = 0.0
	await frames(20)
	axis = Vector2.UP
	await frames(58)
	check(player.position.z >= opponent.position.z + Motor.BODY_WIDTH - 0.02
		and first.predicted.position.z >= opponent.position.z + Motor.BODY_WIDTH - 0.08
		and player.position.z < opponent.position.z + Motor.BODY_WIDTH + 0.12,
		"both authoritative and predicted motion stop at another player")
	axis = Vector2.ZERO
	await frames(20)
	server.arena.actors[first_id].motor.reset(Vector3(14, 0.87, 4))
	server.arena.actors[second_id].motor.reset(Vector3(14, 0.87, -1))
	heading = 0.0
	await frames(20)
	var ball_id := server.arena.next_effect
	fire = Arena.Attack.CROSSBOW
	var saw_ball := await _until(func():
		return _sees_crossbow_projectile(first, ball_id) and _sees_crossbow_projectile(second, ball_id), 32)
	var saw_release := await _until(func():
		var held := second.view.weapons.get(first_id) as Node3D
		if not held or held.selected != Arena.Attack.CROSSBOW:
			return false
		var model: Node3D = held.models[Arena.Attack.CROSSBOW]
		if model is MeshInstance3D:
			return held.attack_weapon == Arena.Attack.CROSSBOW and held.is_processing()
		return model.get_node("AnimationPlayer").current_animation == &"Fire", 24)
	await frames(22)
	_health(server, first, second, second_id, Arena.MAX_HEALTH - Arena.DAMAGE[Arena.Attack.CROSSBOW])
	check(saw_ball and saw_release and server.arena.next_effect == ball_id + 1,
		"one crossbow press replicates the local projectile and the remote release through loss")
	var crossbow := Arena.Attack.CROSSBOW
	check(first.local_ammo(crossbow) == 4 and server.arena.actors[first_id].inventory.loaded == 4,
		"the remaining count reaches the shooter through packet loss")
	reload_press = true
	var saw_reload := await _until(func():
		return (first.local_reload_weapon() == crossbow and one.view_weapon.reloading
			and second.view.weapons[first_id].reloading), 35)
	check(saw_reload and first.local_ammo(crossbow) == 4,
		"both clients lower the crossbow while an authoritative reload is in progress")
	var reload_finished := await _until(func():
		return (first.local_ammo(crossbow) == 5 and not one.view_weapon.reloading
			and not second.view.weapons[first_id].reloading), Arena.RELOAD_TICKS[crossbow] + 45)
	check(reload_finished and server.arena.actors[first_id].inventory.loaded == 5,
		"both clients raise the crossbow and the shooter's ammo count reaches five")
	var ammo := Inventory.Ammo.BALL
	var target_reserve: int = Inventory.STARTER_AMMO[ammo] + 4
	unload_press = true
	var unloaded := await _until(func():
		return first.local_ammo(crossbow) == 0 and Inventory.count(first.local_inventory(), ammo) == target_reserve, 35)
	check(unloaded, "unloading sends the round back to the inventory through packet loss")
	if unloaded:
		var dropped := server.arena.next_pickup
		for box: Vector3i in first.local_inventory().values():
			if box.x == ammo:
				inventory_action = Vector2i(box.z, Inventory.DROP)
				break
		var appeared := await _until(func():
			return (first.view.pickup_models.has(dropped) and second.view.pickup_models.has(dropped)
				and Inventory.count(first.local_inventory(), ammo) == 0), 35)
		check(appeared and server.arena.next_pickup == dropped + 1,
			"one drop command creates one shared box and removes the inventory stack")
		input_pitch = -0.78
		interact_press = true
		var collected := await _until(func():
			return (not first.view.pickup_models.has(dropped) and not second.view.pickup_models.has(dropped)
				and Inventory.count(first.local_inventory(), ammo) == target_reserve), 35)
		check(collected and not server.arena.pickups.has(dropped),
			"collecting the shared box restores the stack and removes it for both clients")
		input_pitch = 0.0
	var weapon_drop := server.arena.next_pickup
	var held_id := first.local_equipped_id()
	inventory_action = Vector2i(held_id, Inventory.DROP)
	var disarmed := await _until(func():
		return (first.local_equipped_id() == 0 and Inventory.slot_of(first.local_inventory(), held_id) < 0 and one.weapon == Arena.Attack.NONE
			and not second.view.weapons[first_id].visible and second.view.pickup_models.has(weapon_drop)), 45)
	check(disarmed and server.arena.next_pickup == weapon_drop + 1, "one drop disarms the player on both clients")
	if disarmed:
		input_pitch = -0.78
		interact_press = true
		var equipped := await _until(func():
			return (one.weapon == crossbow and second.view.weapons[first_id].visible
				and not second.view.pickup_models.has(weapon_drop)), 45)
		check(equipped and first.local_ammo(crossbow) == 0, "both clients see the empty crossbow picked up and equipped")
		input_pitch = 0.0
	var healer := server.arena.actors[first_id]
	healer.inventory.add(Inventory.MEDKIT, 2)
	healer.health = 40
	heal_press = true
	var healed := await _until(func():
		return (first.local_health() == 65 and second.latest_rows[first_id][3] == 65
			and Inventory.count(first.local_inventory(), Inventory.MEDKIT) == 1), 45)
	await frames(18)
	check(healed and healer.health == 65 and Inventory.count(healer.inventory.stacks, Inventory.MEDKIT) == 1,
		"one heal press consumes one medkit and replicates health exactly once through packet loss")
	healer.health = Arena.MAX_HEALTH
	server.arena.actors[second_id].health = Arena.MAX_HEALTH
	await frames(18)

	var effect := server.arena.next_effect
	var shooter_audio := [0, 0]
	var victim_audio := [0, 0]
	var revolvers := ArenaAudio.REVOLVER.duplicate()
	var hits := ArenaAudio.BODY_HITS.duplicate()
	if two.half_life:
		var local_clips := []
		for name in ["357_shot1", "357_shot2"]:
			var sound: AudioStream = two.half_life.sound("weapons/" + name)
			if sound:
				local_clips.append(sound)
		if local_clips.size() == 2:
			revolvers = local_clips
		else:
			revolvers.append_array(local_clips)
		for name in ArenaAudio.BULLET_HITS:
			var sound: AudioStream = two.half_life.sound("weapons/" + name)
			if sound:
				hits.append(sound)
	first.view.audio.child_entered_tree.connect(func(node: Node):
		if node is AudioStreamPlayer and node.stream in ArenaAudio.REVOLVER:
			shooter_audio[0] += 1
		elif node is AudioStreamPlayer3D and node.stream in ArenaAudio.BODY_HITS:
			shooter_audio[1] += 1)
	second.view.audio.child_entered_tree.connect(func(node: Node):
		if node is AudioStreamPlayer3D and node.stream in revolvers:
			victim_audio[0] += 1
		elif node is AudioStreamPlayer and node.stream in hits:
			victim_audio[1] += 1)
	fire = Arena.Attack.REVOLVER
	var saw_flinch := await _until(func(): return two.camera.rotation.x < -0.015, 26)
	check(saw_flinch and absf(one.camera.rotation.x) < 0.001 and two.damage_flash.visible and not one.damage_flash.visible,
		"confirmed projectile damage kicks and flashes only the victim's camera")
	await frames(24)
	_health(server, first, second, second_id, 72)
	check(absf(two.camera.rotation.x) < 0.001 and not two.damage_flash.visible,
		"repeated snapshots cannot replay damage feedback")
	check(shooter_audio == [1, 1] and victim_audio == [1, 1],
		"confirmed shot and hit sounds play once and use the listener's perspective through packet loss")
	var mob := server.arena.actors[-1]
	server.arena._damage_hit({"collider": mob.motor.solid_body}, Arena.Attack.REVOLVER, first_id)
	var stagger_until := mob.nav.stagger_until
	var stagger_arrived := await _until(func(): return (first.latest_rows[-1][16] == stagger_until
		and second.latest_rows[-1][16] == stagger_until), 40)
	check(stagger_until > 0 and stagger_arrived and not one.damage_flash.visible,
		"both clients receive the same authoritative mob stagger through packet loss")
	_health(server, first, second, -1, 50)
	fire = Arena.Attack.SHOTGUN
	var saw_projectile := [false, false]
	for i in range(45):
		await physics_frame
		saw_projectile[0] = saw_projectile[0] or not first.view.projectiles.is_empty() or not first.view.traces.is_empty()
		saw_projectile[1] = saw_projectile[1] or not second.view.projectiles.is_empty() or not second.view.traces.is_empty()
	_health(server, first, second, second_id, 36)
	check(saw_projectile.all(func(seen: bool): return seen), "both clients display a shotgun projectile or its impact trace")
	var shotgun := Arena.Attack.SHOTGUN
	server.arena.actors[first_id].inventory.loaded = 6
	var shells := Inventory.count(first.local_inventory(), Inventory.Ammo.SHELL)
	reload_press = true
	var inserted := await _until(func():
		return (first.local_shotgun_reload().x == Arena.ShotgunReload.INSERT and first.local_ammo(shotgun) == 7
			and one.view_weapon.reloading and second.view.weapons[first_id].reloading
			and Inventory.loaded_rounds(second.latest_rows[first_id][12], shotgun, second.latest_rows[first_id][16]) == 7), 135)
	check(inserted and Inventory.count(first.local_inventory(), Inventory.Ammo.SHELL) == shells - 1,
		"an individual shotgun insertion reaches both clients under loss")
	var pumping := await _until(func():
		return first.local_shotgun_reload().x == Arena.ShotgunReload.PUMP and first.local_ammo(shotgun) == 8, 60)
	check(pumping and Inventory.count(first.local_inventory(), Inventory.Ammo.SHELL) == shells - 2,
		"the final shotgun shell replicates before the pump finishes")
	var ready := await _until(func():
		return not one.view_weapon.reloading and not second.view.weapons[first_id].reloading, 80)
	check(ready and server.arena.actors[first_id].reload_until == 0, "both clients see the shotgun ready after pumping")
	server.arena.actors[second_id].motor.reset(Vector3(14, 0.87, 2.6))
	await frames(15)
	fire = Arena.Attack.MELEE
	await frames(26)
	_health(server, first, second, second_id, 8)
	check(server.arena.next_effect == effect + 2 + Arena.PELLET_COUNT, "redundant command sends create each attack only once")

	fire = Arena.Attack.REVOLVER
	var corpse := first.view.actors[second_id].get_node("Hull") as Node3D
	var saw_death := await _until(func(): return corpse.rotation.x > 0.2, 60)
	check(saw_death and corpse.is_visible_in_tree(), "a killed remote player falls and remains visible under loss")
	check(two.camera.rotation.z > 0.1 and not two.view_weapon.visible,
		"the victim's client lowers and rolls its camera on death")
	if saw_death:
		var saw_respawn := await _until(func(): return is_zero_approx(corpse.rotation.x), 155)
		var spawn: Vector3 = server.arena.actors[second_id].spawn
		check(saw_respawn and first.view.actors[second_id].position.distance_to(spawn) < 0.10,
			"the first visible multiplayer respawn frame is at the spawn point")

	var menu_event := InputEventKey.new()
	menu_event.physical_keycode = KEY_ESCAPE
	menu_event.pressed = true
	one._input(menu_event)
	var running := server.arena.tick_number
	await frames(8)
	check(server.arena.tick_number >= running + 7 and first.own == first_id, "game menu leaves multiplayer running")
	_press(one, "Leave")
	var departed := func():
		return (one.page == "main" and not server.arena.actors.has(first_id)
			and not second.roster.has(first_id))
	var left := await _until(departed, 240)
	check(left, "leave removes player on server and other client")
	if left:
		_join(one, link.front.get_local_port())
		var rejoined := await _until(func(): return first.own != 0 and second.roster.has(first.own), 240)
		check(rejoined and server.spawn_slots[first.own] == 0, "rejoin replicates and reuses open spawn slot")
	check(link.dropped > 12 and link.forwarded > 100, "loopback delivered traffic with actual packet loss")
	one.session.stop()
	two.session.stop()
	server.stop()
	link.queue_free()

	_press(host_ui, "Host")
	var maps := host_ui.find_child("Map", true, false) as OptionButton
	check(maps != null and maps.get_item_index(Arena.MapId.TEST) >= 0
		and maps.get_item_index(Arena.MapId.CARMICK) >= 0 and maps.get_item_index(Arena.MapId.ALDER_LANDING) >= 0
		and maps.get_item_index(Arena.MapId.UNDEAD_PARISH) >= 0 and maps.get_item_index(Arena.MapId.ELVEN_FORTRESS) >= 0,
		"Host offers all five maps")
	if maps:
		maps.select(maps.get_item_index(Arena.MapId.CARMICK))
	host_ui.port_edit.value = _port()
	var host_port: int = int(host_ui.port_edit.value)
	_press(host_ui, "StartHost")
	_join(two, host_port)
	var joined_host := await _until(func(): return second.own != 0 and second.latest_rows.has(1), 150)
	check(host_ui.page == "" and server.own == 1 and joined_host, "Host menu enters Carmick and accepts Join")
	if joined_host:
		check(server.arena.has_node("Carmick/FortGeometry") and second.arena.has_node("Carmick/FortGeometry"),
			"the joining client loads the host's Carmick geometry")
		var host_spawn: Vector3 = server.arena.actors[1].spawn
		var client_spawn: Vector3 = server.arena.actors[second.own].spawn
		check(host_spawn in Arena.CARMICK_SPAWNS and client_spawn in Arena.CARMICK_SPAWNS
			and host_spawn != client_spawn and second.predicted.position.distance_to(client_spawn) < 0.1,
			"the host and client start at distinct Carmick perimeter positions")
		var melee_ids := second.latest_rows.keys().filter(func(id: int):
			return id < 0 and second.latest_rows[id][10] == Arena.Kind.MELEE_AI)
		var ranged_ids := second.latest_rows.keys().filter(func(id: int):
			return id < 0 and second.latest_rows[id][10] == Arena.Kind.RANGED_AI)
		check(second.mission_state.get("points", {}).size() == 3 and melee_ids.size() == 4 and ranged_ids.size() == 2,
			"Carmick's capture points, four melee mobs and two archers replicate to the joining client")
		var has_hollow := Arena.Parish.available()
		var has_melee_art := has_hollow or (not OS.has_environment("DHGP2_PLACEHOLDERS") \
			and ResourceLoader.exists("res://local_assets/synty/melee.scn", "PackedScene"))
		for id in melee_ids:
			var chaser: Node3D = second.view.actors.get(id)
			var model = second.view.mobs.get(id)
			check(chaser != null and chaser.get_node("Hull").visible == (not has_melee_art)
				and (model != null and not model.ranged if has_melee_art else model == null)
				and (model is HollowArt) == has_hollow
				and second.latest_rows[id][4] == Arena.Attack.MELEE,
				"each replicated Carmick chaser uses the available melee art")
		for id in ranged_ids:
			check(second.view.actors.has(id) and second.latest_rows[id][4] == Arena.Attack.BOW,
				"each replicated Carmick archer carries a bow")
		var chase_replicated := await _until(func():
			for id in melee_ids:
				if second.latest_rows[id][0][0].distance_to(server.arena.actors[id].spawn) > 1.0:
					return true
			return false,
			90)
		check(chase_replicated and second.arena.actors.is_empty(),
			"a joining client receives the server-driven Carmick chase")
		await _check_large_snapshot(server, second)
		for id in server.arena.actors.keys():
			if id < 0:
				server.arena.remove_actor(id)
		server.arena.actors[second.own].motor.reset(Vector3(-18.5, 2.37, 12))
		await frames(6)
		second.local_input = _input_command
		axis = Vector2.RIGHT
		await frames(68)
		axis = Vector2.ZERO
		var host_position: Vector3 = server.arena.actors[second.own].motor.position
		check(absf(host_position.x - (-16.35)) < 0.08 and second.predicted.grounded
			and second.predicted.position.distance_to(host_position) < 0.08,
			"authoritative and predicted movement both stop at Carmick's south building")

		var climber := server.arena.actors[second.own].motor
		climber.reset(Vector3(8.5, 2.37, -5.0))
		await frames(20)
		axis = Vector2.DOWN
		var climbed := await _until(func(): return climber.position.z >= 8.2, 220)
		axis = Vector2.ZERO
		await frames(24)
		check(climbed and climber.grounded and climber.position.y > 9.2
			and second.predicted.grounded and second.predicted.position.distance_to(climber.position) < 0.08,
			"the host and predicting client reach the top of Carmick's stairs (%s and %s)" % [
				climber.position, second.predicted.position])
		await _check_carmick_bow_draw(server, second)
		await _check_carmick_result(server, second, host_ui, two)
		await _check_carmick_defeat(server, second, host_ui, two)
	two.session.stop()
	server.stop()
	await _finish_network("two ENet clients, prediction, loss, convergence, combat, leave/rejoin and Host/Join")


func _finish_network(label: String) -> void:
	for viewport in viewports:
		set_multiplayer(null, viewport.get_path())
		viewport.queue_free()
	# Give the audio mixer time to release the stopped ambience streams.
	await create_timer(0.15).timeout
	finish(label)


func _check_runtime_map(server: Session, first: Session, second: Session, map_id: Arena.MapId) -> void:
	var port := _port()
	var started := port > 0 and server.start_server(Session.Mode.DEDICATED, port, map_id) == OK
	check(started, "dedicated server loads local collision and navigation")
	if not started:
		return
	for client in [first, second]:
		client.local_input = Callable()
		check(client.join("127.0.0.1", port) == OK, "start client")
	var joined := await _until(func(): return (first.own != 0 and second.own != 0
		and second.latest_rows.has(first.own) and first.latest_rows.has(second.own)), 180)
	check(joined, "both players join the local map")
	if joined:
		var fortress := map_id == Arena.MapId.ELVEN_FORTRESS
		for client in [first, second]:
			check(client.arena.map_id == map_id and client.arena.navigation_region.has_node("Masonry")
				and not client.arena.navigation_region.navigation_mesh
				and client.local_objectives.points.size() == 3 and client.latest_pickups.size() == 32
				and (client.latest_rows.size() in [20, 38] if fortress else client.latest_rows.size() == 8),
				"clients load collision and receive local objectives, pickups and mobs")
			if fortress:
				for id in client.latest_rows:
					if id < 0:
						var row: Array = client.latest_rows[id]
						check(row.size() > 15 and row[15] == server.arena.actors[id].npc_template
							and Arena.Fortress.Population.MODELS.has(row[15]),
							"both clients receive the server's original fortress NPC template")
		var arena := server.arena
		for id in arena.actors.keys():
			if id < 0:
				arena.remove_actor(id)
		if fortress:
			# Opening waves were checked above. Keep the objective and slope
			# checks independent of combat as both players change regions.
			for region: Arena.CarmickMission in arena.mission.regions:
				region.next_wave = arena.tick_number + Arena.CarmickMission.WAVE_TICKS
			await _check_fortress_regions(server, first, second)
		var player := arena.actors[first.own].motor
		var start := Vector3(295.75, 20.595, -98.5725) if fortress else Vector3(52, 22.3, -107.5)
		player.reset(start)
		arena.actors[second.own].motor.reset(Vector3(234, 13.1525, -97.5) if fortress else Vector3(10.75, 29.37, -99))
		await frames(12)
		first.local_input = func(seq: int) -> PackedFloat32Array:
			return Command.make(seq, Vector2.LEFT, 0.0, 0.0, false, 0)
		await frames(65)
		first.local_input = Callable()
		await frames(25)
		check(player.position.x < start.x - 3 and player.grounded and first.predicted.grounded
			and first.predicted.position.distance_to(player.position) < 0.12
			and second.latest_rows[first.own][0][0].distance_to(player.position) < 0.12,
			"slope movement agrees on authority, prediction and remote view")
		if fortress:
			var west: Arena.CarmickMission = arena.mission.regions[0]
			player.reset(west.extraction.position + Vector3.UP * 0.9)
			west.extraction_ticks = Arena.CarmickMission.EXTRACTION_TICKS - 1
			var extracted := await _until(func(): return first.mission_finished() and second.mission_finished(), 90)
			check(extracted and west.phase == Arena.CarmickMission.Phase.VICTORY
				and arena.mission.regions[3].phase == Arena.CarmickMission.Phase.EXTRACTION,
				"the team can leave through West Towers while Gatehouse is also open")
		# Let the headless mixer release both ambience streams before
		# the last disconnect synchronously rebuilds the server world.
		for client in [first, second]:
			for voice in client.view.audio.get_children():
				voice.stop()
				voice.stream = null
		await create_timer(0.15).timeout
		first.leave()
		second.leave()
		var reset := await _until(func(): return server.spawn_slots.is_empty(), 180)
		check(reset and server.arena.map_id == map_id
			and server.arena.mission.phase == Arena.CarmickMission.Phase.WAITING,
			"an empty dedicated server resets to the same map")
	first.stop()
	second.stop()
	server.stop()


func _check_fortress_regions(server: Session, first: Session, second: Session) -> void:
	var mission := server.arena.mission as Arena.FortressMission
	var west := mission.regions[0]
	var east := mission.regions[3]
	var one := server.arena.actors[first.own].motor
	var two := server.arena.actors[second.own].motor
	one.reset(Arena.Fortress.PLAYER_SPAWNS[0])
	two.reset(Arena.Fortress.PLAYER_SPAWNS[7])
	var switched := await _until(func(): return (first.local_mission.name == west.name
		and second.local_mission.name == east.name and first.mission_state.regions.size() == 4), 120)
	check(switched, "clients in different fortress regions see their own objectives")
	east.captured = east.capture_limit - 1
	var index: int = east.active.keys()[0]
	east.active[index] = Arena.CarmickMission.CAPTURE_TICKS - 1
	two.reset(east.capture_points.get_child(index).position + Vector3.UP * 0.9)
	var unlocked := await _until(func(): return (first.view.extraction_markers[3].visible
		and second.view.extraction_markers[3].visible), 90)
	check(unlocked and not first.view.extraction_markers[0].visible
		and first.local_objectives.phase == Arena.CarmickMission.Phase.CAPTURE,
		"clients see the open Gatehouse extraction while West Towers still has captures")
	west.captured = west.capture_limit - 1
	index = west.active.keys()[0]
	west.active[index] = Arena.CarmickMission.CAPTURE_TICKS - 1
	one.reset(west.capture_points.get_child(index).position + Vector3.UP * 0.9)
	var both_open := func(): return (first.view.extraction_markers[0].visible
		and first.view.extraction_markers[3].visible and second.view.extraction_markers[0].visible
		and second.view.extraction_markers[3].visible)
	check(await _until(both_open, 90), "both open extractions are marked on both clients")


func _check_large_snapshot(server: Session, client: Session) -> void:
	var shots := {}
	var rng := RandomNumberGenerator.new()
	rng.seed = 694
	var tick := server.arena.tick_number + 1
	for id in 96:
		var at := Vector3(rng.randf(), rng.randf(), rng.randf()) * 40.0
		shots[1000 + id] = [at, Vector3.ZERO, tick, Vector3.FORWARD, Arena.Attack.REVOLVER]
	var marks := {1200: [Vector3(8, 2, 3), Vector3.BACK, Arena.Attack.REVOLVER, tick]}
	var state := [server.latest_rows, shots, {}, [], server.arena.mission.state(), server.arena.pickups, marks]
	check(var_to_bytes(state).compress(FileAccess.COMPRESSION_DEFLATE).size() > Session.SNAPSHOT_PART_BYTES,
		"the projectile snapshot exceeds one packet")
	server.set_physics_process(false)
	var applied := false
	# A missed unreliable packet can discard a whole snapshot. The next one can still arrive.
	for attempt in 3:
		server.arena.tick_number += 1
		server._send_snapshot(state)
		applied = await _until(func(): return client.server_tick == server.arena.tick_number, 15)
		if applied:
			break
	check(applied and client.view.projectiles.has(1095) and client.view.hitmark_nodes.has(1200),
		"the client reassembles a large snapshot including its wall marks")
	server.set_physics_process(true)


func _check_carmick_bow_draw(server: Session, client: Session) -> void:
	var start := Vector3(-67, 2.37, 20)
	server.arena.actors[client.own].motor.reset(start + Vector3.FORWARD * 8.0)
	server.arena.add_actor(-4, Arena.Kind.RANGED_AI, start)
	var drawing := await _until(func():
		if not client.latest_rows.has(-4) or client.latest_rows[-4][11] <= client.server_tick:
			return false
		var model = client.view.mobs.get(-4)
		if model is HollowArt:
			return model.skeleton.get_bone_pose_scale(model.joints["sword"]).is_equal_approx(Vector3.ONE)
		return model == null or (model.player.current_animation == &"draw" and model.player.current_animation_position > 0.0),
		45)
	check(drawing and server.arena.actors[-4].shot_tick < 0, "the client shows the bow draw before the server fires")
	server.arena.remove_actor(-4)


func _check_carmick_result(server: Session, client: Session, host_ui: Node, client_ui: Node) -> void:
	var mission := server.arena.mission
	var rules = Arena.CarmickMission
	if mission.active.is_empty():
		check(false, "Carmick has an active capture point")
		return
	var player := server.arena.actors[client.own].motor
	var index: int = mission.active.keys()[0]
	mission.captured = rules.CAPTURE_LIMIT - 1
	mission.active[index] = rules.CAPTURE_TICKS - 1
	player.reset(mission.capture_points.get_child(index).position + Vector3.UP * 0.87)
	var unlocked := await _until(func(): return client.mission_state.get("phase") == rules.Phase.EXTRACTION, 30)
	check(unlocked and client.view.extraction_markers[0].visible, "the server unlocks extraction on the client")
	if not unlocked:
		return
	player.reset(mission.extraction.position + Vector3.UP * 0.87)
	mission.extraction_ticks = rules.EXTRACTION_TICKS - 1
	var won := await _until(func(): return host_ui.page == "result" and client_ui.page == "result", 60)
	check(won and client.mission_state.get("phase") == rules.Phase.VICTORY,
		"the host and client both show the authoritative victory")


func _check_carmick_defeat(server: Session, client: Session, host_ui: Node, client_ui: Node) -> void:
	client.stop()
	server.stop()
	var port := _port()
	var joined := port > 0 and server.start_server(Session.Mode.HOST, port, Arena.MapId.CARMICK) == OK \
		and client.join("127.0.0.1", port) == OK
	if joined:
		joined = await _until(func(): return client.own != 0 and client.latest_rows.has(client.own), 150)
	check(joined, "start a fresh Carmick session to check defeat")
	if not joined:
		return
	var arena := server.arena
	for id in arena.actors.keys():
		if id < 0:
			arena.remove_actor(id)
	arena._eliminate(arena.actors[server.own])
	await frames(40)
	check(host_ui.page == "" and not server.mission_finished(), "the host's death camera plays while a teammate survives")
	host_ui._escape()
	check(host_ui.page == "pause", "the eliminated host can open the game menu while a teammate survives")
	host_ui._escape()
	client_ui._show("pause")
	arena._eliminate(arena.actors[client.own])
	await frames(45)
	check(client.mission_state.get("phase") == Arena.CarmickMission.Phase.DEFEAT
		and client_ui.page == "pause" and client_ui.camera.rotation.z > deg_to_rad(38),
		"the last death leaves the client's game menu open")
	client_ui._escape()
	await frames(100)
	check(host_ui.page == "" and client_ui.page == "", "both death views stay visible during the defeat delay")
	var finished := await _until(func(): return host_ui.page == "result" and client_ui.page == "result", 100)
	check(finished, "the host and client show Game Over after the team wipe delay")


func _endpoint(name: String) -> Node:
	var viewport := SubViewport.new()
	viewport.name = name
	viewport.size = Vector2i(1152, 720)
	viewport.own_world_3d = true
	root.add_child(viewport)
	set_multiplayer(MultiplayerAPI.create_default_interface(), viewport.get_path())
	viewports.append(viewport)
	var ui := main_scene.instantiate()
	viewport.add_child(ui)
	return ui


func _port() -> int:
	var socket := PacketPeerUDP.new()
	if socket.bind(0, "127.0.0.1") != OK:
		return 0
	var port := socket.get_local_port()
	socket.close()
	return port


func _join(ui: Node, port: int) -> void:
	_press(ui, "Join")
	ui.address.text = "127.0.0.1"
	ui.port_edit.value = port
	_press(ui, "Connect")


func _press(ui: Node, id: String) -> void:
	var button: Button = ui.find_child(id, true, false)
	check(button != null, "menu contains " + id)
	if button:
		button.pressed.emit()


func _until(predicate: Callable, ticks: int) -> bool:
	for i in range(ticks):
		if predicate.call():
			return true
		await physics_frame
	return false


func _input_command(seq: int) -> PackedFloat32Array:
	var result := Command.make(seq, axis, heading, input_pitch, jump, fire, false, crouch, 0, sprint,
		reload_press, unload_press, interact_press, inventory_action, heal_press)
	fire = 0
	reload_press = false
	unload_press = false
	interact_press = false
	heal_press = false
	inventory_action = Vector2i.ZERO
	return result


func _converged(server: Session, first: Session, second: Session, id: int) -> void:
	var at: Vector3 = server.arena.actors[id].motor.position
	check(first.predicted.position.distance_to(at) < 0.08, "own prediction %s converges to server %s" % [first.predicted.position, at])
	var remote: Vector3 = second.view.actors[id].position if second.view.actors.has(id) else Vector3.INF
	check(remote.distance_to(at) < 0.12, "remote interpolated position %s converges to server %s" % [remote, at])
	check(first.ack > 0 and first.sequence - first.ack < 30, "client acknowledges current command stream")


func _sees_crossbow_projectile(client: Session, id: int) -> bool:
	var projectile := client.view.projectiles.get(id) as Node3D
	if not projectile:
		return false
	var pack := client.view.half_life
	if pack and pack.models.get("crossbow_bolt"):
		var shaft := projectile.get_child(0) as MeshInstance3D
		var direction: Vector3 = client.view.projectile_samples[id][1][3]
		return shaft.mesh == pack.models["crossbow_bolt"].mesh and -projectile.basis.z.dot(direction) > 0.99
	var ball := projectile as MeshInstance3D
	return ball != null and ball.mesh is SphereMesh and is_equal_approx(ball.mesh.radius, Arena.CROSSBOW_RADIUS)


func _health(server: Session, first: Session, second: Session, id: int, amount: int) -> void:
	var hp := [server.arena.actors[id].health, first.latest_rows[id][3], second.latest_rows[id][3]]
	check(hp == [amount, amount, amount], "server and both clients agree on %d HP, got %s" % [amount, hp])
