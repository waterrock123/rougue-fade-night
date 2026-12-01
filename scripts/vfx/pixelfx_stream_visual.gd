## 只读取喷火Manifest的有效期和朝向，不参与扇形查询、燃烧或伤害节拍。
extends Node2D

var stream: Node2D
var sprite: AnimatedSprite2D


func _ready() -> void:
	stream = get_parent() as Node2D
	sprite = AnimatedSprite2D.new()
	sprite.sprite_frames = PixelfxLibrary.frames("flamethrower")
	sprite.centered = false
	sprite.position = PixelfxLibrary.offset("flamethrower")
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(sprite)
	top_level = true
	visible = false


func _process(_delta: float) -> void:
	if not is_instance_valid(stream): return
	var active: bool = stream.get("cast_context") != null and not bool(stream.get("finished"))
	var enabled: bool = PixelfxLibrary.enabled("flamethrower")
	var old: CPUParticles2D = stream.get_node_or_null("Flames") as CPUParticles2D
	if old != null:
		old.visible = not enabled
		old.emitting = active and not enabled
	visible = active and enabled
	if not visible: return
	# 排除角色缩放，只跟随原Manifest的世界原点和实时瞄准角。
	global_transform = Transform2D(stream.global_rotation, stream.global_position)
	var duration: float = float(PixelfxLibrary.definition("flamethrower")["duration"])
	sprite.frame = int(fmod(float(stream.get("elapsed")), duration) / duration * sprite.sprite_frames.get_frame_count(&"default"))
