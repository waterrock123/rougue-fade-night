## 只读本地图集白名单；不接受网络资源路径，不在每帧加载或消耗战斗随机数。
@tool
class_name PixelfxLibrary
extends RefCounted

static var definitions: Dictionary = {}
static var cached_frames: Dictionary = {}


static func definition(key: String) -> Dictionary:
	if definitions.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/pixelfx_vfx.json"))
		if parsed is Dictionary: definitions = parsed
	return definitions.get(key, {})


static func enabled(key: String) -> bool:
	return bool(definition(key).get("enabled", false)) and frames(key) != null


static func frames(key: String) -> SpriteFrames:
	if not cached_frames.has(key):
		var path: String = str(definition(key).get("frames", ""))
		cached_frames[key] = load(path) as SpriteFrames if not path.is_empty() and ResourceLoader.exists(path) else null
	return cached_frames.get(key) as SpriteFrames


static func offset(key: String) -> Vector2:
	var values: Array = definition(key).get("offset", [0, 0])
	return Vector2(float(values[0]), float(values[1]))


## 图集原本朝右；按攻击者到目标的位置关系镜像，保留火花下落方向。
static func hit_facing(source_position: Vector2, target_position: Vector2) -> int:
	return -1 if target_position.x < source_position.x else 1


static func is_gun_projectile(tags: Array) -> bool:
	for tag: String in tags:
		if tag in ["scount_basic", "scount_sidestep", "scount_piercing", "scount_bouncing", "scount_ammo_barrage"]: return true
	return false


## 只分类实际伤害，不把灼烧、连锁闪电或其他投射物误认成枪弹/闪电箭。
static func damage_effect(data: Resource) -> String:
	if data == null or bool(data.get("is_miss")) or float(data.get("final_damage")) <= 0.0: return ""
	var damage_tags: Array = data.get("tags")
	if damage_tags.has("paralysis") and damage_tags.has("status"): return "paralysis_strike"
	if damage_tags.has("status") or damage_tags.has("periodic"): return ""
	if bool(data.get("is_crit")) and enabled("critical_hit"): return "critical_hit"
	var skill: String = str(data.get("source_ability_id"))
	if skill == "114": return "zap_hit"
	if skill in ["108", "121", "122", "124"]: return "bullet_impact"
	var tags: Array = data.get("tags")
	return "bullet_impact" if is_gun_projectile(tags) else ""



## 仅调整美术投影比例；不改技能根节点或判定半径，预览与游戏共用。
static func visual_scale(key: String) -> Vector2:
	var values: Array = definition(key).get("visual_scale", [1.0, 1.0])
	return Vector2(float(values[0]), float(values[1]))
