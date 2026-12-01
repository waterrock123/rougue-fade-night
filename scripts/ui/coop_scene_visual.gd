## 单人场景的只读视觉适配：保留美术、布局和原生容器连接，移除单人业务回调后再入树。
class_name CoopSceneVisual
extends RefCounted


static func create(path: String) -> Control:
	var scene: Control = (load(path) as PackedScene).instantiate() as Control
	strip(scene)
	return scene


## 从原场景提取单个控件，不运行该场景的_ready或单人流程。
static func extract(path: String, node_path: NodePath) -> Control:
	var source: Node = (load(path) as PackedScene).instantiate()
	var control: Control = source.get_node(node_path)
	strip(control)
	_clear_owners(control)
	control.get_parent().remove_child(control)
	source.free()
	return control


static func strip(node: Node) -> void:
	# 移除单人业务前保留属性格的展示配置，样式和图标仍来自原场景。
	var script: Script = node.get_script() as Script
	if script != null and script.resource_path == "res://scripts/ui/attribute_ui.gd":
		var settings: Dictionary = {}
		for key: String in ["attribute", "display_name", "icon", "value_format", "decimal_places"]: settings[key] = node.get(key)
		node.set_meta("coop_attribute_view", settings)
	for event: Dictionary in node.get_signal_list():
		for link: Dictionary in node.get_signal_connection_list(event["name"]):
			if int(link["flags"]) & Object.CONNECT_PERSIST: node.disconnect(event["name"], link["callable"])
	node.set_script(null)
	if node is BaseButton:
		(node as BaseButton).shortcut = null
		(node as BaseButton).focus_mode = Control.FOCUS_NONE
	if node is Control: (node as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child: Node in node.get_children(): strip(child)


## 用可执行适配器承载原生视觉树，避免编辑器占位脚本和手写一套美术控件。
static func create_with_script(path: String, script: Script) -> Control:
	var visual: Control = create(path)
	var result: Control = script.new()
	for key: String in ["custom_minimum_size", "size_flags_horizontal", "size_flags_vertical", "theme", "texture_filter"]:
		result.set(key, visual.get(key))
	for property: Dictionary in visual.get_property_list():
		if String(property["name"]).begins_with("theme_override"):
			result.set(property["name"], visual.get(property["name"]))
	for child: Node in visual.get_children():
		_clear_owners(child)
		visual.remove_child(child)
		result.add_child(child)
		_restore_unique_owners(child, result)
	visual.free()
	return result


static func _clear_owners(node: Node) -> void:
	node.owner = null
	for child: Node in node.get_children(): _clear_owners(child)


static func _restore_unique_owners(node: Node, root: Node) -> void:
	if node.unique_name_in_owner: node.owner = root
	for child: Node in node.get_children(): _restore_unique_owners(child, root)


static func show_stage(node: Node, enabled: bool) -> void:
	if node is CanvasLayer: (node as CanvasLayer).visible = enabled
	for child: Node in node.get_children(): show_stage(child, enabled)
