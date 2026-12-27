extends RefCounted

const DIRECTORY := "res://local_assets/synty/"
static var scenes: Dictionary[String, PackedScene] = {}


static func instantiate(asset: String) -> Node3D:
	if OS.has_environment("DHGP2_PLACEHOLDERS"):
		return null
	var path := DIRECTORY + asset + ".scn"
	if not scenes.has(asset):
		if not ResourceLoader.exists(path, "PackedScene"):
			return null
		var scene := load(path) as PackedScene
		if not scene:
			return null
		scenes[asset] = scene
	return scenes[asset].instantiate() as Node3D
