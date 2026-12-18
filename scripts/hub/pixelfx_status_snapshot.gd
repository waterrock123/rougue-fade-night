## 网络携带灼烧/束缚/护甲/吟唱/中毒/冻结/流血七位只读标记；不在客户端添加真实状态。
@tool
class_name PixelfxStatusSnapshot
extends RefCounted


static func capture(players: Dictionary, enemies: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for id: int in players: _capture_actor(result, id, players[id])
	for id: int in enemies: _capture_actor(result, -id - 1, enemies[id])
	return result


static func _capture_actor(result: Dictionary, id: int, actor: Node) -> void:
	if not is_instance_valid(actor) or bool(actor.get("is_dead")): return
	var controller: Node = actor.get("status_controller") as Node
	if controller == null: return
	var mask: int = int(controller.call("has_status", &"burn")) | (int(controller.call("has_status", &"root_entangle")) << 1)
	if controller.call("has_status", &"shield_spell"): mask |= 4
	if controller.call("has_status", &"poison"): mask |= 16
	if controller.call("has_status", &"freeze"): mask |= 32
	if controller.call("has_status", &"bleed"): mask |= 64
	var runtime: Node = actor.get_parent()
	if is_instance_valid(runtime) and "runners" in runtime:
		var runner: Node = runtime.get("runners").get(id) as Node
		if is_instance_valid(runner) and is_instance_valid(runner.get("ability")):
			var channel: Node = runner.get("ability").get_node_or_null("Channel")
			if channel != null and channel.get("active_context") != null: mask |= 8
	if mask > 0: result[id] = mask


static func valid(data: Variant, players: Array, enemies: Array) -> bool:
	if not data is Dictionary or data.size() > players.size() + enemies.size(): return false
	for id: Variant in data:
		if not id is int or (not players.has(id) and not (id < 0 and enemies.has(-id - 1))): return false
		if not data[id] is int or data[id] < 1 or data[id] > 127: return false
	return true
