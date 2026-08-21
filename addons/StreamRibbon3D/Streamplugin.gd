@tool
extends EditorPlugin


func _enter_tree() -> void:
	
	add_custom_type(
		"StreamRibbon3D",
		"Node3D",
		preload("res://addons/StreamRibbon3D/Streamplugin.gd"),
		null
	)


func _exit_tree() -> void:
	remove_custom_type("StreamRibbon3D")
