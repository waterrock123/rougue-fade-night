## 联机技能白名单配置。资源路径仅由项目作者填写，网络请求不能传入路径或数值。
@tool
class_name CoopSkillDefinition
extends Resource

@export var skill_id: StringName
@export var display_name: String
@export var input_action: StringName
@export var executor_key: StringName
@export var is_basic: bool = false
@export var cooldown: float = 0.0
@export var energy_cost: float = 0.0
@export_range(0.0, 0.1) var input_buffer: float = 0.0
@export var allowed_phases: Array[String] = [""]
@export_file("*.tres") var source_data_path: String
## 基础攻击冷却以角色的实际开局技能为准，避免角色内嵌配置与独立技能资源分叉。
## 只决定冷却来源，不替换既有执行器、伤害、消耗或表现配置。
@export var cooldown_character_id: String = ""
## 范围技能按住预览、松开释放；吟唱/自身增益按下即开始。
@export var aim_preview: bool = false
var cached_source: Resource


func source_data() -> Resource:
	if cached_source == null and not source_data_path.is_empty():
		cached_source = load(source_data_path) as Resource
	return cached_source


func cooldown_seconds() -> float:
	if not cooldown_character_id.is_empty():
		var character: Resource = CoopLobbyRules.get_character(cooldown_character_id)
		var entry: Resource = character.get("start_skill") as Resource if character != null else null
		var data: Resource = entry.get("skill_data") as Resource if entry != null else null
		# 配置缺失时拒绝注册，不能静默回到旧测试冷却。
		return float(data.get("base_cooldown")) if data != null else NAN
	var source: Resource = source_data()
	return float(source.get("base_cooldown")) if source != null else cooldown


func cost() -> float:
	var source: Resource = source_data()
	return float(source.get("base_energy_cost")) if source != null else energy_cost


func ability_scene() -> PackedScene:
	var data: Resource = source_data()
	return data.get("ability_scene") as PackedScene if data != null else null


func valid() -> bool:
	return skill_id != &"" and executor_key != &"" and input_action != &"" and is_finite(cooldown_seconds()) and cooldown_seconds() >= 0.0 and is_finite(cost()) and cost() >= 0.0 and is_finite(input_buffer) and input_buffer >= 0.0 and input_buffer <= 0.1 and allowed_phases.has("")
