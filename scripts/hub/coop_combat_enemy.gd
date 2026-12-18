## 联机敌人的物理/显示壳；按可信种类读取原美术，不触发单人胜利和掉落。
class_name CoopCombatEnemy
extends CharacterBody2D

const TREE_VISUAL_SCALE: float = 0.70
var net_id: int
var sprite: AnimatedSprite2D
var label: Label
var target_position: Vector2
var health: float = 25.0
var maximum_health: float = 25.0
var animation: StringName = &"idle"
var attack_timer: float = 0.0
var windup: float = 0.0
var attack_target: int = 0
var route: PackedVector2Array = PackedVector2Array()
var route_timer: float = 0.0
var faces_left_by_default: bool = false
var navigation_half_extents: Vector2 = Vector2(6, 6)
var navigation_offset: Vector2 = Vector2.ZERO
var committed_animation: StringName = &""
var defeated: bool = false
var boss_visual := false
var defeat_finished: bool = false
var retreat_distance: float = 0.0
var stop_distance: float = 18.0
var retreating: bool = false
var guarded: bool = false
var combat_facing_enabled: bool = false


func show_guard(value: bool) -> void:
	guarded = value and not defeated
	sprite.modulate = Color(0.6, 0.9, 1.0) if guarded else Color.WHITE


func configure(id: int, frames: SpriteFrames) -> void:
	net_id = id
	collision_layer = 4
	collision_mask = 1
	var collider: CollisionShape2D = CollisionShape2D.new()
	collider.name = "BodyCollisionShape2D"
	var shape: CircleShape2D = CircleShape2D.new()
	shape.radius = 6.0
	collider.shape = shape
	add_child(collider)
	sprite = AnimatedSprite2D.new()
	sprite.name = "AnimatedSprite2D"
	sprite.sprite_frames = frames
	sprite.scale = Vector2(0.6, 0.6)
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sprite.animation_finished.connect(_on_animation_ended)
	sprite.animation_looped.connect(_on_animation_ended)
	add_child(sprite)
	label = Label.new()
	label.position = Vector2(-20, -27)
	label.add_theme_font_override("font", load("res://assets/字体/LanaPixel.ttf"))
	label.add_theme_font_size_override("font_size", 10)
	add_child(label)


## 原碰撞形状与美术只读复用；身体仍是联机壳，不引入原Enemy的全局组、掉落和奖励逻辑。
func apply_original_config(original: Node2D) -> void:
	boss_visual = original.is_in_group("boss")
	if original.has_method("get_combat_ability_scenes"):
		combat_facing_enabled = true
		retreat_distance = maxf(float(original.get("retreat_distance")), 0.0)
		stop_distance = maxf(float(original.get("stop_distance")), 0.0)
	var visual: AnimatedSprite2D = original.get_node("AnimatedSprite2D") as AnimatedSprite2D
	sprite.scale = visual.scale * original.scale
	sprite.position = visual.position * original.scale
	if original is AnchoredEncounterBoss:
		sprite.scale *= TREE_VISUAL_SCALE
		sprite.position *= TREE_VISUAL_SCALE
	faces_left_by_default = bool(original.get("sprite_faces_left_by_default")) if "sprite_faces_left_by_default" in original else false
	var source: CollisionShape2D = original.get_node_or_null("BodyCollisionShape2D") as CollisionShape2D
	if source == null or source.shape == null: return
	var collider: CollisionShape2D = get_node("BodyCollisionShape2D") as CollisionShape2D
	collider.shape = source.shape
	collider.transform = Transform2D(0.0, original.scale, 0.0, Vector2.ZERO) * source.transform
	var bounds: Rect2 = collider.transform * source.shape.get_rect()
	navigation_offset = bounds.get_center()
	navigation_half_extents = bounds.size.max(Vector2.ONE) * 0.5


func display(value: float, anim: StringName) -> void:
	# 死亡记录会反复出现在快照里，只在首次归零时播放，不能每帧重播或复活。
	if defeated: return
	health = value
	if health <= 0.0:
		_begin_defeat()
		return
	label.text = "%d/%d" % [ceili(health), ceili(maximum_health)]
	label.modulate = Color.WHITE if health > 0 else Color.GRAY
	if committed_animation != &"" and anim != committed_animation: return
	if sprite.sprite_frames.has_animation(anim) and sprite.animation != anim:
		sprite.play(anim)
	show()


func show_bounty_marker() -> void:
	if has_node("BountyMarker"): return
	var marker: Label = Label.new()
	marker.name = "BountyMarker"
	marker.text = "悬赏"
	marker.position = Vector2(-19, -50)
	marker.add_theme_font_size_override("font_size", 13)
	marker.add_theme_color_override("font_color", Color(1.0, 0.78, 0.3))
	marker.add_theme_constant_override("outline_size", 4)
	marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(marker)


## 出招一旦开始，动画优先级保留至播完；脱离距离不是取消条件。
func play_committed_attack(anim: StringName) -> void:
	if defeated or not _can_play(anim): return
	committed_animation = anim
	sprite.play(anim)
	sprite.set_frame_and_progress(0, 0.0)


func cancel_committed_attack() -> void:
	committed_animation = &""


func is_attack_committed() -> bool:
	return not defeated and committed_animation != &""


func _can_play(anim: StringName) -> bool:
	return sprite.sprite_frames != null and sprite.sprite_frames.has_animation(anim) and sprite.sprite_frames.get_frame_count(anim) > 0 and sprite.sprite_frames.get_animation_speed(anim) > 0.0


func _begin_defeat() -> void:
	defeated = true
	if boss_visual or has_node("BountyMarker"):
		preload("res://scripts/vfx/combat_burst.gd").play(self, true, boss_visual)
	show_guard(false)
	committed_animation = &""
	velocity = Vector2.ZERO
	target_position = position
	route.clear()
	collision_layer = 0
	collision_mask = 0
	label.hide()
	# 冰冻/无受击动画的停帧不能把死亡动画也冻住。
	sprite.speed_scale = 1.0
	sprite.self_modulate = Color.WHITE
	if _can_play(&"die"):
		show()
		sprite.play(&"die")
		sprite.set_frame_and_progress(0, 0.0)
	else:
		_finish_defeat()


func _on_animation_ended() -> void:
	if defeated and sprite.animation == &"die": _finish_defeat()
	elif sprite.animation == committed_animation: committed_animation = &""


func _finish_defeat() -> void:
	defeat_finished = true
	sprite.stop()
	hide()


## 网络仍需保留死亡编号防止旧快照重建实体；动画结束仅隐藏显示壳，整场退出统一释放。
func defeat_remaining_seconds() -> float:
	if not defeated or defeat_finished or not _can_play(&"die"): return 0.0
	var frames: SpriteFrames = sprite.sprite_frames
	var remaining: float = 0.0
	for index: int in range(sprite.frame, frames.get_frame_count(&"die")):
		remaining += frames.get_frame_duration(&"die", index) * (1.0 - sprite.frame_progress if index == sprite.frame else 1.0)
	return remaining / frames.get_animation_speed(&"die")


func move_authority(direction: Vector2, delta: float, speed: float = 42.0) -> void:
	if defeated: return
	velocity = direction.normalized() * speed
	var hit: KinematicCollision2D = move_and_collide(velocity * delta)
	if hit != null:
		move_and_collide(hit.get_remainder().slide(hit.get_normal()))
	if not combat_facing_enabled and not is_zero_approx(direction.x):
		sprite.flip_h = (direction.x < 0.0) != faces_left_by_default


func should_retreat(target: Vector2) -> bool:
	return retreat_distance > 0.0 and position.distance_to(target) < retreat_distance


func retreat_goal(target: Vector2) -> Vector2:
	var direction: Vector2 = target.direction_to(position)
	if direction.is_zero_approx(): direction = Vector2.RIGHT
	return position + direction * retreat_distance
