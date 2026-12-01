## 复用已有Manifest场景的视觉树；入树前移除业务脚本、组和非视觉节点，杜绝重复伤害。
@tool
class_name CoopManifestVisual
extends RefCounted


static func create(scene: PackedScene) -> Node2D:
	var root: Node2D = scene.instantiate() as Node2D
	if root != null:
		_strip(root)
	return root


static func _strip(node: Node) -> void:
	for group: StringName in node.get_groups():
		node.remove_from_group(group)
	node.set_script(null)
	for child: Node in node.get_children():
		if not child is Node2D or child is CollisionObject2D or child is CollisionShape2D or child is CollisionPolygon2D:
			node.remove_child(child)
			child.free()
		else:
			_strip(child)
	if node is AnimatedSprite2D:
		(node as AnimatedSprite2D).autoplay = ""
		(node as AnimatedSprite2D).stop()


## 使用同步进度手动取帧，既不重启动画，也不修改共享SpriteFrames。
static func sample(node: Node, progress: float) -> void:
	if node is AnimatedSprite2D:
		var sprite: AnimatedSprite2D = node as AnimatedSprite2D
		var frames: SpriteFrames = sprite.sprite_frames
		if frames != null and frames.has_animation(sprite.animation):
			var count: int = frames.get_frame_count(sprite.animation)
			if count > 0:
				sprite.set_frame_and_progress(clampi(int(clampf(progress, 0, 1) * count), 0, count - 1), 0)
	for child: Node in node.get_children():
		sample(child, progress)


## 按帧权重计算原动画时长，纯表现同步不执行原Manifest的业务脚本。
static func duration(node: Node) -> float:
	var seconds: float = 0.01
	if node is AnimatedSprite2D:
		var sprite: AnimatedSprite2D = node
		var frames: SpriteFrames = sprite.sprite_frames
		if frames != null and frames.has_animation(sprite.animation):
			var units: float = 0.0
			for index: int in range(frames.get_frame_count(sprite.animation)): units += frames.get_frame_duration(sprite.animation, index)
			seconds = units / maxf(frames.get_animation_speed(sprite.animation), 0.01)
	for child: Node in node.get_children(): seconds = maxf(seconds, duration(child))
	return seconds
