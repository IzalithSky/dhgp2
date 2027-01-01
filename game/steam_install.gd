extends RefCounted


static func find_folder(game_folder: String, validate: Callable) -> String:
	var home := OS.get_environment("HOME")
	var roots: Array[String] = []
	if OS.get_name() == "Windows":
		roots.append(OS.get_environment("ProgramFiles(x86)").path_join("Steam"))
	elif not home.is_empty():
		for folder in [".steam/steam", ".local/share/Steam", ".var/app/com.valvesoftware.Steam/data/Steam",
				"Library/Application Support/Steam"]:
			roots.append(home.path_join(folder))
	for root in roots:
		var libraries := [root]
		var file := FileAccess.open(root.path_join("steamapps/libraryfolders.vdf"), FileAccess.READ)
		if file:
			while not file.eof_reached():
				var line := file.get_line().strip_edges()
				if line.begins_with('"path"'):
					var path := line.trim_prefix('"path"').strip_edges().trim_prefix('"').trim_suffix('"')
					libraries.append(path.replace("\\\\", "/"))
		for library: String in libraries:
			var result: String = validate.call(library.path_join("steamapps/common").path_join(game_folder))
			if not result.is_empty():
				return result
	return ""
