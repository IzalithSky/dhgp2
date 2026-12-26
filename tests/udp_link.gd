extends Node

var front := PacketPeerUDP.new()
var back := PacketPeerUDP.new()
var server_port := 0
var client_port := 0
var tick := 0
var received := [0, 0]
var dropped := 0
var forwarded := 0
var queue: Array[Array] = []


func start(destination: int) -> Error:
	server_port = destination
	var result := front.bind(0, "127.0.0.1")
	if result != OK:
		return result
	return back.bind(0, "127.0.0.1")


func _physics_process(_delta: float) -> void:
	tick += 1
	_read(front, 0)
	_read(back, 1)
	for i in range(queue.size() - 1, -1, -1):
		var packet := queue[i]
		if packet[0] <= tick:
			var socket := back if packet[1] == 0 else front
			var port := server_port if packet[1] == 0 else client_port
			if port != 0:
				socket.set_dest_address("127.0.0.1", port)
				socket.put_packet(packet[2])
				forwarded += 1
			queue.remove_at(i)


func _read(socket: PacketPeerUDP, direction: int) -> void:
	while socket.get_available_packet_count() > 0:
		var data := socket.get_packet()
		if direction == 0:
			client_port = socket.get_packet_port()
		received[direction] += 1
		if received[direction] % 9 == 0:
			dropped += 1
		else:
			queue.append([tick + 3 + received[direction] % 3, direction, data])
