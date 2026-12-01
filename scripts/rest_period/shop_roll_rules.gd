## 商店权重算法共用，随机数由调用环境传入；联机不推进单人 RunRng。
@tool
class_name ShopRollRules
extends RefCounted


static func weight_for(relic: Resource, keeper: Resource) -> float:
	if relic == null: return 0.0
	if keeper == null: return 1.0
	var value: float = float(keeper.call("get_relic_base_weight", relic, 1.0))
	for preferred: Resource in keeper.get("havetag"):
		if preferred == null: continue
		for tag: Resource in relic.get("tags"):
			if tag != null and (tag == preferred or tag.get("tag_name") == preferred.get("tag_name")):
				value += float(keeper.get("preferred_tag_weight_bonus"))
				break
	return maxf(value, 0.01)


static func pick(candidates: Array, weight_reader: Callable, fraction: float) -> Resource:
	if candidates.is_empty() or not weight_reader.is_valid() or not is_finite(fraction): return null
	var total: float = 0.0
	for relic: Resource in candidates: total += maxf(float(weight_reader.call(relic)), 0.0)
	if total <= 0.0: return null
	var roll: float = clampf(fraction, 0.0, 1.0) * total
	for relic: Resource in candidates:
		roll -= maxf(float(weight_reader.call(relic)), 0.0)
		if roll < 0.0: return relic
	return candidates.back() as Resource
