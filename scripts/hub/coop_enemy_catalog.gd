## 网络只发送本地白名单的编号；未接通环境能力的敌人不能借用骷髅技能冒充。
@tool
class_name CoopEnemyCatalog
extends RefCounted

const ANCIENT_TREE: int = 9
const BOUNTY_KNIGHT: int = 10
const SCENES: Array[String] = ["res://entity/enemy/skeleton.tscn", "res://entity/enemy/demon_mouse.tscn", "res://entity/enemy/mushroom_monster.tscn", "res://entity/enemy/treepeople.tscn", "res://entity/enemy/gold_skeleton.tscn", "res://entity/enemy/skeleton_boss.tscn", "res://entity/enemy/frost_crystal_sentinel.tscn", "res://entity/enemy/frost_fang_hound.tscn", "res://entity/enemy/frost_shell_beast.tscn", "res://entity/enemy/mushroom_tree_boss.tscn", "res://entity/enemy/skeleton_knight.tscn"]
const PREVIEW: String = "res://custom_resource/coop_preview_battle.tres"


static func kind(scene: PackedScene) -> int:
	return SCENES.find(scene.resource_path) if scene != null else -1


static func supports(schedule: CoopWaveSchedule) -> bool:
	for wave: Dictionary in schedule.waves:
		for group: Dictionary in wave["groups"]:
			for row: Dictionary in group["rows"]:
				if kind(row["scene"]) < 0: return false
	return not schedule.waves.is_empty()
