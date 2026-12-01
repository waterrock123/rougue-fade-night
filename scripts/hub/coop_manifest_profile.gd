## 联机实体的可信配置适配器。数值、碰撞形状、状态和贴图均读取原Manifest，不复制技能数值。
@tool
class_name CoopManifestProfile
extends RefCounted

const INJECTION_KIND: int = 8
const RING_SPORE: int = 9
const LANDING_SPORE: int = 10
const NORMAL_LIMIT: int = 64
const SPORE_LIMIT: int = 64
const ENEMY_ONLY: Array[int] = [4, 5, 6, RING_SPORE, LANDING_SPORE]
const SCENES: Array[String] = [
	"res://scenes/ability/manifest/consumable_stone_manifest.tscn",
	"res://scenes/ability/manifest/snowball_thrown_manifest.tscn",
	"res://scenes/ability/manifest/Icepitonmanifest.tscn",
	"res://scenes/ability/manifest/fireball_ability_manifest.tscn",
	"res://scenes/ability/manifest/skeleton_slash_manifest.tscn",
	"res://scenes/ability/manifest/skeleton_slash_wave.tscn",
	"res://scenes/ability/manifest/frost_sentinel_bolt.tscn",
	"res://scenes/ability/manifest/weapon_thrown_manifest.tscn",
	"res://scenes/ability/manifest/instant_injection_bullet.tscn",
	"res://scenes/ability/manifest/mushroom_ring_spore.tscn",
	"res://scenes/ability/manifest/mushroom_landing_spore.tscn",
]


static func kind(scene: PackedScene) -> int:
	return SCENES.find(scene.resource_path) if scene != null else -1


static func build(scene: PackedScene, overrides: Dictionary = {}, multiplier: float = 1.0, factory: Callable = Callable()) -> Dictionary:
	if kind(scene) < 0: return {}
	var node: Node2D = (factory.call(scene) if factory.is_valid() else scene.instantiate()) as Node2D
	if node == null: return {}
	for key: String in overrides:
		if key in node: node.set(key, overrides[key])
	var result: Dictionary = {"kind": kind(scene), "scene": scene, "scale": node.scale * multiplier, "animated_projectile": "start_animation" in node and "repeat_animation" in node}
	if result["kind"] == 4: _read_hitbox_timing(node, result)
	if result["kind"] == INJECTION_KIND:
		for property: String in ["enemy_poison", "ally_boost", "poison_stacks", "ally_heal"]:
			result[property] = node.get(property)
	if "hit_sound" in node: result["hit_sound"] = node.get("hit_sound")
	for property: String in ["damage", "damage_types", "tags", "scaling_rule", "can_crit", "poise_damage", "speed", "max_distance", "is_penetrate", "blocked_by_world", "world_collision_mask", "flight_time", "arc_height", "max_range", "impact_status", "impact_status_stacks", "impact_status_duration_override", "on_hit_status", "on_hit_status_chance", "on_hit_status_stacks", "on_hit_status_duration_override", "luck_chance_bonus_per_point", "start_animation", "repeat_animation", "hit_animation", "is_rotate", "rotate_speed"]:
		if property in node: result[property] = node.get(property)
	_read_sprite_timing(node, result)
	if result["kind"] == LANDING_SPORE:
		for property: String in ["radius", "area_duration", "status_interval", "status_data", "status_duration"]:
			result[property] = node.get(property)
		var circle: CircleShape2D = CircleShape2D.new()
		circle.radius = result["radius"]
		result["shape"] = circle
		result["shape_transform"] = Transform2D.IDENTITY
		var tags: Array[String] = ["skill", "thrown", "aoe"]
		result["tags"] = tags
		result["can_crit"] = false
		result["poise_damage"] = 0.0
	var shape: CollisionShape2D = node.get_node_or_null("ImpactArea/CollisionShape2D" if result["kind"] == 1 else "Area2D/CollisionShape2D") as CollisionShape2D
	if shape != null and shape.shape != null:
		result["shape"] = shape.shape
		result["shape_transform"] = node.transform.affine_inverse() * shape.get_global_transform()
		result["shape_transform"] = Transform2D(0.0, result["scale"], 0.0, Vector2.ZERO) * result["shape_transform"]
	node.free()
	return result if result.has("shape") else {}


## 创建配置时缓存原帧时间轴，表现取帧不再每帧重新累计权重。
static func _read_sprite_timing(node: Node2D, result: Dictionary) -> void:
	var sprite: AnimatedSprite2D = node.get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	if sprite == null or sprite.sprite_frames == null: return
	var frames: SpriteFrames = sprite.sprite_frames
	var timelines: Dictionary = {}
	for name: StringName in frames.get_animation_names():
		var ends: Array[float] = []
		var elapsed: float = 0.0
		var rate: float = maxf(frames.get_animation_speed(name) * absf(sprite.speed_scale), 0.001)
		for index: int in range(frames.get_frame_count(name)):
			elapsed += frames.get_frame_duration(name, index) / rate
			ends.append(elapsed)
		timelines[name] = {"ends": ends, "duration": elapsed}
	result["timelines"] = timelines
	result["default_animation"] = sprite.animation
	if result.get("animated_projectile", false):
		result["hit_duration"] = timelines.get(result.get("hit_animation", &"hit"), {}).get("duration", 0.0)


## 从原SpriteFrames的帧权重计算判定时刻；重复帧只结算一次，越界帧不生成伤害。
static func _read_hitbox_timing(node: Node2D, result: Dictionary) -> void:
	var sprite: AnimatedSprite2D = node.get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	if sprite == null or sprite.sprite_frames == null: return
	var name: StringName = node.get("animation_name")
	var frames: SpriteFrames = sprite.sprite_frames
	if not frames.has_animation(name): return
	var times: Array[float] = []
	var elapsed: float = 0.0
	var rate: float = maxf(frames.get_animation_speed(name) * absf(sprite.speed_scale), 0.001)
	var selected: Array = node.get("damage_frames")
	for index: int in range(frames.get_frame_count(name)):
		if selected.has(index): times.append(elapsed)
		elapsed += frames.get_frame_duration(name, index) / rate
	result["damage_times"] = times
	result["animation_duration"] = elapsed
	result["animation_name"] = name


## 协议校验留在纯数据层，避免编辑器启动前拉入Entity及单人全局依赖。
static func valid_snapshot(data: Variant, ids: Array) -> bool:
	if not data is Array or data.size() > NORMAL_LIMIT + SPORE_LIMIT: return false
	var seen: Dictionary = {}
	var spores: int = 0
	for row: Variant in data:
		if not row is Dictionary: return false
		var landing: bool = row.get("kind") == LANDING_SPORE
		if landing and not CoopCombatState._point_valid(row.get("target")): return false
		if not landing and row.has("target"): return false
		if row.size() != 7 + int(landing) + int(row.has("scale")): return false
		if row.has("scale") and (not row["scale"] is Vector2 or not row["scale"].is_finite() or absf(row["scale"].x) > 100.0 or absf(row["scale"].y) > 100.0): return false
		if not CoopJourneySnapshot.integer(row.get("id"), 1, 2147483647) or seen.has(row["id"]): return false
		if not CoopJourneySnapshot.integer(row.get("kind"), 0, SCENES.size() - 1): return false
		if not row.get("owner") is int: return false
		# 敌方火球、剑气和动画命中盒只能引用本场登记的敌人，不能指定资源路径。
		if not ids.has(row["owner"]) and not ((row["kind"] == 3 or row["kind"] in ENEMY_ONLY) and CoopJourneySnapshot.integer(row["owner"], -CoopWaveSchedule.MAX_ENEMIES, -1)): return false
		if row["kind"] in ENEMY_ONLY and int(row["owner"]) >= 0: return false
		if row["kind"] in [RING_SPORE, LANDING_SPORE]: spores += 1
		if not CoopCombatState._point_valid(row.get("position")) or not CoopCombatState._point_valid(row.get("direction")): return false
		if row.get("phase") not in ["fly", "hit"] or not CoopJourneySnapshot.number(row.get("elapsed"), 0, 600): return false
		seen[row["id"]] = true
	return spores <= SPORE_LIMIT and data.size() - spores <= NORMAL_LIMIT


## 命中后弹体可能已消失，声音单独短暂保留；网络不能指定音频路径。
static func valid_sound_snapshot(data: Variant) -> bool:
	if not data is Array or data.size() > 32: return false
	var previous: int = 0
	for row: Variant in data:
		if not row is Dictionary or row.size() != 4: return false
		if not CoopJourneySnapshot.integer(row.get("id"), previous + 1, 2147483647): return false
		if not CoopJourneySnapshot.integer(row.get("kind"), 0, SCENES.size() - 1): return false
		if not CoopCombatState._point_valid(row.get("position")): return false
		if not CoopJourneySnapshot.number(row.get("elapsed"), 0, 0.5): return false
		previous = row["id"]
	return true
