## 一级属性奖励的共用规则；不依赖当前单人 Run、UI 或全局信号。
@tool
class_name PrimaryStatRewardRules
extends RefCounted

const KEYS: Array[String] = ["strength", "dexterity", "intelligence", "constitution", "speed", "charm", "luck"]


static func apply_to(stats: Resource, key: StringName, amount: float) -> bool:
	if stats == null or not KEYS.has(String(key)) or not is_finite(amount): return false
	stats.set(key, float(stats.get(key)) + amount)
	return true
