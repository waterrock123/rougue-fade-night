## 多人流程屏障：各自领取一次奖励、独立准备；不允许一方替另一方推进。
@tool
class_name CoopJourneyFlow
extends RefCounted

var round_index: int = 1
var battle_ticket: int = 0
var in_rest: bool = false
var phases: Dictionary = {}
var ready: Dictionary = {}


func begin(ids: Array) -> void:
	round_index = 1
	battle_ticket = 0
	in_rest = false
	phases.clear()
	ready.clear()
	for id: int in ids:
		phases[id] = "battle"
		ready[id] = false


func finish_battle(ticket: int) -> bool:
	if in_rest or ticket <= battle_ticket or phases.is_empty(): return false
	battle_ticket = ticket
	in_rest = true
	for id: int in phases:
		phases[id] = "reward"
		ready[id] = false
	return true


func choose_reward(id: int) -> bool:
	if not in_rest or phases.get(id) != "reward": return false
	phases[id] = "waiting"
	for phase: String in phases.values():
		if phase == "reward": return true
	for peer: int in phases: phases[peer] = "rest"
	return true


func set_ready(id: int, value: bool) -> bool:
	if not in_rest or phases.get(id) != "rest" or ready.get(id) == value: return false
	ready[id] = value
	return true


func can_edit(id: int) -> bool:
	return in_rest and phases.get(id) == "rest" and not bool(ready.get(id, false))


func can_advance() -> bool:
	if not in_rest or not CoopLobbyRules.valid_party_size(phases.size()): return false
	for id: int in phases:
		if phases[id] != "rest" or not bool(ready.get(id, false)): return false
	return true


func advance() -> bool:
	if not can_advance(): return false
	round_index += 1
	in_rest = false
	for id: int in phases:
		phases[id] = "battle"
		ready[id] = false
	return true
