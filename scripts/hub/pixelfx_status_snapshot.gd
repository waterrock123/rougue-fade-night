## 网络只携带灼烧/束缚的两位只读标记；不在客户端添加真实状态。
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
	if mask > 0: result[id] = mask


static func valid(data: Variant, players: Array, enemies: Array) -> bool:
	if not data is Dictionary or data.size() > players.size() + enemies.size(): return false
	for id: Variant in data:
		if not id is int or (not players.has(id) and not (id < 0 and enemies.has(-id - 1))): return false
		if not data[id] is int or data[id] < 1 or data[id] > 3: return false
	return true
