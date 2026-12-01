## 共斗测试地图的输入协议。只接收方向，不接收客户端坐标、移速或时间步长。
@tool
class_name CoopMapMotionState
extends RefCounted

const MOVE_SPEED: float = 100.0
const POSITION_LIMIT: float = 1000000.0
var ticket: int = 0
var inputs: Dictionary = {}
var send_tick: int = 0
var received_tick: int = 0
var speed_limits: Dictionary = {}


func configure(batch: int, members: Array) -> void:
	reset()
	ticket = batch
	for entry: Dictionary in members:
		inputs[int(entry["peer_id"])] = {"direction": Vector2.ZERO, "sequence": -1, "received_ms": 0}
		var key: String = str(entry.get("character_id", ""))
		if CoopLobbyRules.valid_character(key):
			var data: Resource = CoopSkillCatalog.character_stats(key)
			if data != null: speed_limits[int(entry["peer_id"])] = maxf(SkillStatSnapshot.base_move_speed(float(data.get("base_move_speed")), float(data.get("speed"))), 0.0)


func reset() -> void:
	ticket = 0
	inputs.clear()
	speed_limits.clear()
	send_tick = 0
	received_tick = 0


func accept_input(sender: int, batch: int, direction: Vector2, sequence: int, now_ms: int) -> bool:
	if batch != ticket or ticket <= 0 or not inputs.has(sender) or not direction.is_finite():
		return false
	if sequence < 0 or sequence > 2147483647 or sequence <= int(inputs[sender]["sequence"]):
		return false
	inputs[sender] = {"direction": direction.limit_length(1.0), "sequence": sequence, "received_ms": now_ms}
	return true


func get_direction(id: int, now_ms: int) -> Vector2:
	var input: Dictionary = inputs.get(id, {})
	if input.is_empty() or now_ms - int(input.get("received_ms", 0)) > CoopLobbyRules.INPUT_TIMEOUT_MS:
		return Vector2.ZERO
	return input.get("direction", Vector2.ZERO)


## 先检查整包，再让显示层应用，防止半包污染；地图坐标不再使用等候室矩形范围。
func accept_snapshot(entries: Array, batch: int, tick: int) -> bool:
	if batch != ticket or ticket <= 0 or tick <= received_tick or entries.size() != inputs.size():
		return false
	var seen: Dictionary = {}
	for raw: Variant in entries:
		if not raw is Dictionary or not _valid_entry(raw):
			return false
		var id: int = int(raw["peer_id"])
		if seen.has(id) or not inputs.has(id):
			return false
		seen[id] = true
	received_tick = tick
	return true


func _valid_entry(entry: Dictionary) -> bool:
	if typeof(entry.get("peer_id")) != TYPE_INT or typeof(entry.get("facing")) != TYPE_INT:
		return false
	if not entry.get("position") is Vector2 or not entry.get("velocity") is Vector2:
		return false
	var position: Vector2 = entry["position"]
	var velocity: Vector2 = entry["velocity"]
	if entry.has("sliding") and typeof(entry["sliding"]) != TYPE_BOOL:
		return false
	var ordinary: float = float(speed_limits.get(int(entry["peer_id"]), MOVE_SPEED))
	# 这是已验证来源的房主快照，不是客户端输入；临时状态可合法改变移动速度。
	if entry.has("move_speed"):
		var amount: Variant = entry["move_speed"]
		if not typeof(amount) in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(amount)) or float(amount) < 0.0 or float(amount) > 10000.0: return false
		ordinary = float(amount)
	var speed_limit: float = maxf(CoopSidestepState.SLIDE_SPEED, ordinary) if bool(entry.get("sliding", false)) else ordinary
	return position.is_finite() and velocity.is_finite() and position.abs().x <= POSITION_LIMIT and position.abs().y <= POSITION_LIMIT and velocity.length() <= speed_limit + 0.1 and int(entry["facing"]) in [-1, 1]
