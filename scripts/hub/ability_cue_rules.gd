## 网络只传稳定技能ID、组件相对路径与基础数值；不允许传Resource/Object。
@tool
class_name AbilityCueRules
extends RefCounted


static func valid(data: Variant, ids: Array) -> bool:
	if not data is Dictionary or data.size() != 7: return false
	if typeof(data.get("serial")) != TYPE_INT or data["serial"] <= 0: return false
	if typeof(data.get("peer")) != TYPE_INT or not ids.has(data["peer"]): return false
	if not data.get("skill") is String or not data.get("kind") in ["animation", "manifest", "sound"]: return false
	var definition: CoopSkillDefinition = CoopSkillCatalog.definition(StringName(data["skill"]))
	if definition == null or definition.executor_key != &"shared_ability" or definition.ability_scene() == null: return false
	if not data.get("component") is String or data["component"].length() > 256 or data["component"].is_empty() or data["component"].contains("..") or data["component"].begins_with("/"): return false
	if not data.get("position") is Vector2 or not data["position"].is_finite() or data["position"].length_squared() > 1.0e12: return false
	return data.get("direction") is Vector2 and data["direction"].is_finite() and is_equal_approx(data["direction"].length_squared(), 1.0)
