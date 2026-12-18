## 去掉美术材质后复现原剑气墙体检查，区分表现变更与物理问题。
extends "res://scripts/utils/coop_sword_manifest_editor_check.gd"


func _instantiate_editor_scene(scene: PackedScene) -> Node:
	var node: Node = super._instantiate_editor_scene(scene)
	var sprite: CanvasItem = node.get_node_or_null("AnimatedSprite2D") as CanvasItem
	if sprite != null: sprite.material = null
	return node


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	await _check_wave_wall()
	resources.clear()
	print("SKELETON_WALL_WITHOUT_MATERIAL: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)
