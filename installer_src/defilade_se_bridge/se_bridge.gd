# se_bridge.gd - Thin compatibility bridge when DefiladeSE owns libsentry.
extends Node


func _mod_init(_api) -> void:
	call_deferred("_mount_neoru_loc")


func _resolve_patch_source() -> String:
	var res_path := "res://neoru_loc/ru_patch.gd"
	if FileAccess.file_exists(res_path):
		return FileAccess.get_file_as_string(res_path)
	var exe_dir := OS.get_executable_path().get_base_dir()
	var abs_path := exe_dir.path_join("neoru_loc/ru_patch.gd")
	if FileAccess.file_exists(abs_path):
		return FileAccess.get_file_as_string(abs_path)
	return ""


func _mount_neoru_loc() -> void:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return
	if tree.root.get_node_or_null("NeoLocRu") != null:
		return
	var src_code := _resolve_patch_source()
	if src_code.is_empty():
		return
	var scr := GDScript.new()
	scr.source_code = src_code
	if scr.reload() != OK:
		return
	var inst: Variant = scr.new()
	if inst is Node:
		(inst as Node).name = "NeoLocRu"
		tree.root.add_child(inst as Node)
