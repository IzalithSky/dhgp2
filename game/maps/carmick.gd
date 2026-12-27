@tool
extends Node3D

const Grid = preload("res://game/maps/carmick_grid.gdshader")


func _ready() -> void:
	for piece: MeshInstance3D in $FortGeometry.find_children("*", "MeshInstance3D", true, false):
		for surface in piece.mesh.get_surface_count():
			var original := piece.get_active_material(surface) as StandardMaterial3D
			if original == null:
				continue
			var material := ShaderMaterial.new()
			material.shader = Grid
			material.set_shader_parameter("base_color", original.albedo_color)
			material.set_shader_parameter("roughness", original.roughness)
			piece.set_surface_override_material(surface, material)
