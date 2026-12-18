## The same presentation is used by the solo reward scene and its co-op visual copy.
@tool
class_name RewardCharacterPreview
extends RefCounted

const MAX_FRAME_SIZE := Vector2(260.0, 260.0)


static func apply(preview: Control, character: Resource) -> void:
	var visual: Resource = character.get("visual_data") as Resource if character != null else null
	var frames: SpriteFrames = visual.get("sprite_frames") as SpriteFrames if visual != null else null
	var sprite: AnimatedSprite2D = preview.get_node("IdleSprite")
	if frames == null or not frames.has_animation(&"idle") or frames.get_frame_count(&"idle") == 0:
		sprite.stop()
		preview.hide()
		return
	var maximum := Vector2.ONE
	for index: int in range(frames.get_frame_count(&"idle")):
		var frame: Texture2D = frames.get_frame_texture(&"idle", index)
		if frame != null:
			maximum = maximum.max(frame.get_size())
	var factor: float = minf(MAX_FRAME_SIZE.x / maximum.x, MAX_FRAME_SIZE.y / maximum.y)
	sprite.sprite_frames = frames
	sprite.scale = Vector2.ONE * (floorf(factor) if factor >= 1.0 else factor)
	sprite.offset.y = -maximum.y * 0.5
	sprite.flip_h = bool(visual.get("default_facing_left"))
	sprite.play(&"idle")
	(preview.get_node("CharacterName") as Label).text = str(character.get("character_name"))
	preview.show()
