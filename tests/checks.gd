extends SceneTree

var failures := 0


func check(condition: bool, label: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: ", label)


func frames(count: int) -> void:
	for i in range(count):
		await physics_frame


func finish(label: String) -> void:
	if failures == 0:
		print("PASS: ", label)
	quit(int(failures > 0))
