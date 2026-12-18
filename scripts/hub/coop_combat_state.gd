## 联机测试战斗的纯数据判定，不引用单人存档或全局击杀信号。
@tool
class_name CoopCombatState
extends RefCounted

signal ability_committed(peer_id: int, slot: int)
signal basic_released(peer_id: int, aim: Vector2)
var axe_stock: Dictionary = {}
var formations: Dictionary = {}

const PLAYER_HP: float = 30.0
const ENEMY_HP: float = 25.0
const ENEMY_COUNT: int = 3
const ATTACK_COOLDOWN: float = 0.2
const ATTACK_BUFFER_SECONDS: float = 0.1
var players: Dictionary = {}
var player_max_health: Dictionary = {}
var enemies: Dictionary = {}
var enemy_max_health: Dictionary = {}
var skills: CoopSkillRuntime = CoopSkillRuntime.new()
var expected_loadouts: Dictionary = {}
var basic: CoopBasicAttackState = CoopBasicAttackState.new()
var area: CoopAreaSkillState = CoopAreaSkillState.new()
var cooldowns: Dictionary:
	get: return skills.times(CoopSkillCatalog.BASIC_SLOT)
	set(value): skills.cooldowns[CoopSkillCatalog.BASIC_SLOT] = value
var sequences: Dictionary:
	get: return skills.serials(CoopSkillCatalog.BASIC_SLOT)
var shots: Dictionary = {}
var pending_attacks: Dictionary:
	get: return skills.inputs(CoopSkillCatalog.BASIC_SLOT)
var sidestep: CoopSidestepState = CoopSidestepState.new()
var handlers: Dictionary = {}
var cancellers: Dictionary = {}
var presenters: Dictionary = {}
var receivers: Dictionary = {}
var result: String = ""
var execution_scopes: Dictionary = {}
## 仅房主从冻结的角色名单建立，每个编号独立；不是从客户端包读取的属性。
var formula_stats: Dictionary = {}
var rescuing: Dictionary = {}
var rescue_rows: Array = []
var revive_grace: Dictionary = {}
## 空字典保留旧隔离测试；真实战斗由房主登记待生成数量，不能清空第一批就提前结算。
var wave_info: Dictionary = {}
## 各实体真实控制状态的同步投影，不依赖携带了哪一种技能执行器。
var controls: Dictionary = {}
var external_enemy_count: int = 0
var bounty_enemies: Dictionary = {}


func _init() -> void:
	sidestep.runtime = skills
	register_executor(&"basic_shot", _accept_basic)
	register_executor(&"area_skill", _accept_area, area.cancel, area.visual)
	register_executor(&"warrior_slash", _accept_basic, basic.cancel, basic.visual)
	register_executor(&"magic_missiles", _accept_basic, basic.cancel, basic.visual)
	register_executor(&"sidestep_shot", _accept_sidestep, sidestep.cancel, _sidestep_visual, _receive_sidestep_visual)


func register_executor(key: StringName, request: Callable, cancel: Callable = Callable(), present: Callable = Callable(), receive: Callable = Callable()) -> bool:
	if key == &"" or not request.is_valid() or handlers.has(key):
		return false
	handlers[key] = request
	cancellers[key] = cancel
	presenters[key] = present
	receivers[key] = receive
	return true


func begin(ids: Array, layouts: Dictionary = {}, authoritative: bool = true) -> void:
	formations.clear()
	axe_stock.clear()
	# 关闭旧作用域，而非仅清空引用；外部延迟动作仍持有旧作用域时也会失效。
	for scope: SkillExecutionScope in execution_scopes.values(): scope.close()
	execution_scopes.clear()
	formula_stats.clear()
	rescuing.clear()
	rescue_rows.clear()
	revive_grace.clear()
	wave_info.clear()
	controls.clear()
	external_enemy_count = 0
	bounty_enemies.clear()
	players.clear()
	player_max_health.clear()
	enemies.clear()
	enemy_max_health.clear()
	shots.clear()
	expected_loadouts = layouts.duplicate(true)
	skills.begin(ids, expected_loadouts)
	basic.actions.clear()
	area.clear()
	sidestep.reset_casts()
	result = ""
	for id: int in ids:
		var scope: SkillExecutionScope = SkillExecutionScope.new()
		scope.authoritative = authoritative
		execution_scopes[id] = scope
		players[id] = PLAYER_HP
		shots[id] = 0
	for id: int in range(ENEMY_COUNT):
		enemies[id] = ENEMY_HP


func begin_waves(info: Dictionary) -> bool:
	if not CoopWaveSchedule.valid_snapshot(info) or info["pending"] != info["total"]: return false
	enemies.clear()
	enemy_max_health.clear()
	wave_info = info.duplicate()
	return true


func register_enemy(id: int, health: float, external: bool = false) -> bool:
	if not result.is_empty() or wave_info.is_empty() or id != enemies.size(): return false
	if external and int(wave_info["total"]) >= CoopWaveSchedule.MAX_ENEMIES: return false
	if not external and int(wave_info["pending"]) <= 0: return false
	if not is_finite(health) or health <= 0.0: return false
	enemies[id] = health
	enemy_max_health[id] = health
	if external:
		external_enemy_count += 1
		wave_info["total"] += 1
	else: wave_info["pending"] -= 1
	return true


func tick(delta: float) -> void:
	for id: int in revive_grace: revive_grace[id] = maxf(float(revive_grace[id]) - maxf(delta, 0.0), 0.0)
	skills.tick(delta)
	for id: int in players.keys():
		if float(players[id]) <= 0.0 or not result.is_empty():
			cancel_actions(id)


func regenerate_energy(delta: float) -> void:
	if not result.is_empty(): return
	var alive: Array = []
	for id: int in players.keys():
		if float(players[id]) > 0.0: alive.append(id)
	skills.regenerate(delta, alive)


## 房主统一入口：按服务器携带表解析执行器，不能通过客户端指定任意技能或资源路径。
func request_action(id: int, slot: int, sequence: int, aim: Vector2, movement: Vector2) -> bool:
	skills.last_rejection = ""
	if slot != CoopSkillCatalog.BASIC_SLOT and presentation(id).get("phase", "") == "cast":
		skills.last_rejection = "busy"
		return false
	if not can_execute(id):
		skills.last_rejection = "inactive"
		return false
	if not CoopSkillCatalog.valid_input(slot, sequence, aim, movement):
		skills.last_rejection = "invalid_input"
		return false
	var entry: CoopSkillDefinition = skills.definition(id, slot)
	if entry == null or not handlers.has(entry.executor_key):
		skills.last_rejection = "unknown_executor"
		return false
	var accepted: bool = bool((handlers[entry.executor_key] as Callable).call(id, slot, sequence, aim, movement))
	if accepted and not entry.is_basic and execution_scopes.has(id) and execution_scopes[id].authoritative:
		ability_committed.emit(id, slot)
	return accepted


func _accept_basic(id: int, _slot: int, sequence: int, aim: Vector2, _movement: Vector2) -> bool:
	return queue_attack(id, sequence, aim)


func _accept_area(id: int, slot: int, sequence: int, aim: Vector2, movement: Vector2) -> bool:
	return area.request(id, slot, sequence, aim, movement, skills)


func _accept_sidestep(id: int, slot: int, sequence: int, aim: Vector2, movement: Vector2) -> bool:
	if not can_execute(id):
		return false
	if not sidestep.request_at_slot(id, slot, sequence, aim, movement):
		return false
	pending_attacks.erase(id)
	return true


func _sidestep_visual(id: int, _slot: int) -> Dictionary:
	var phase: String = sidestep.phase(id)
	var cast: Dictionary = sidestep.casts.get(id, {})
	var facing: Vector2 = cast.get("direction" if phase == "slide" else "aim", Vector2.ZERO)
	return {"phase": phase, "invulnerable": sidestep.is_invulnerable(id), "blocks_movement": phase == "slide", "blocks_basic": phase == "slide", "facing": facing}


func _receive_sidestep_visual(id: int, _slot: int, row: Dictionary) -> void:
	sidestep.remote_visuals[id] = row.duplicate()


func request_attack(id: int, sequence: int, aim: Vector2) -> bool:
	return queue_attack(id, sequence, aim) and not consume_attack(id).is_zero_approx()


func request_skill(id: int, sequence: int, aim: Vector2, movement: Vector2) -> bool:
	return _accept_sidestep(id, CoopSkillCatalog.ACTIVE_SLOT, sequence, aim, movement)


## 每人仅保留最新一次短输入缓冲，吸收网络抖动；不会积压多次攻击或提前扣冷却。
func queue_attack(id: int, sequence: int, aim: Vector2) -> bool:
	if bool(presentation(id).get("blocks_basic", false)):
		skills.last_rejection = "busy"
		return false
	if not can_execute(id):
		skills.last_rejection = "inactive"
		return false
	return skills.enqueue(id, CoopSkillCatalog.BASIC_SLOT, sequence, aim, Vector2.ZERO)


## 只由房主在实际能生成子弹时消费，仍严格遵守完整冷却。
func consume_attack(id: int) -> Vector2:
	if bool(presentation(id).get("blocks_basic", false)):
		return Vector2.ZERO
	if not pending_attacks.has(id):
		return Vector2.ZERO
	if not can_execute(id):
		pending_attacks.erase(id)
		return Vector2.ZERO
	var event: Dictionary = skills.consume(id, CoopSkillCatalog.BASIC_SLOT)
	if event.is_empty():
		return Vector2.ZERO
	shots[id] = int(shots[id]) + 1
	if execution_scopes[id].authoritative: basic_released.emit(id, event["aim"])
	return event["aim"]


func cancel_actions(id: int) -> void:
	var scope: SkillExecutionScope = execution_scopes.get(id)
	if scope != null:
		if not result.is_empty() or float(players.get(id, 0.0)) <= 0.0: scope.close()
		else: scope.cancel()
	for callback: Callable in cancellers.values():
		if callback.is_valid():
			callback.call(id)
	skills.cancel(id)


func can_execute(id: int) -> bool:
	var scope: SkillExecutionScope = execution_scopes.get(id)
	return not bool(controls.get(id, {}).get("action", false)) and result.is_empty() and float(players.get(id, 0.0)) > 0.0 and scope != null and scope.allows(scope.version)


## 新建作用域而非重新打开旧作用域，避免倒地前的延迟伤害随复活重新生效。
func revive_player(id: int, fraction: float = 0.3) -> bool:
	if not is_finite(fraction) or not result.is_empty() or not players.has(id) or float(players[id]) > 0.0: return false
	var previous: SkillExecutionScope = execution_scopes.get(id)
	if previous == null or not previous.authoritative: return false
	previous.close()
	execution_scopes[id] = SkillExecutionScope.new()
	players[id] = maxf(float(player_max_health.get(id, PLAYER_HP)) * clampf(fraction, 0.01, 1.0), 1.0)
	revive_grace[id] = 2.0
	return true


func close_execution() -> void:
	for id: int in execution_scopes.keys():
		cancel_actions(id)
		execution_scopes[id].close()


func damage_submission(id: int) -> SkillDamageSubmission:
	var submission: SkillDamageSubmission = SkillDamageSubmission.new()
	submission.scope = execution_scopes.get(id)
	submission.version = submission.scope.version if submission.scope != null else -1
	submission.action_guard = can_execute.bind(id)
	submission.receiver = _submit_skill_damage.bind(id)
	return submission


## 固定伤害与共享成长均只在房主提交；缺失属性或未知规则必须拒绝。
func _submit_skill_damage(request: SkillDamageRequest, caster_id: int) -> bool:
	if not can_execute(caster_id) or typeof(request.source) != TYPE_INT or request.source != caster_id: return false
	if typeof(request.target) != TYPE_INT or not enemies.has(request.target): return false
	if float(enemies[request.target]) <= 0.0: return false
	var bonus: float = 0.0
	if request.scaling_rule != null:
		if not request.scaling_rule is DamageFormulaSpec: return false
		var stats: SkillStatSnapshot = formula_stats.get(caster_id)
		if stats == null: return false
		bonus = (request.scaling_rule as DamageFormulaSpec).get_bonus_from_snapshot(stats, request.base_damage, request.base_damage, request.damage_types)
	var amount: float = (request.base_damage + bonus) * request.damage_multiplier
	if not is_finite(amount): return false
	apply_damage(false, request.target, amount)
	return true


func skill_snapshot() -> Dictionary:
	for id: int in players.keys():
		skills.visuals[id] = {}
		for slot: int in skills.loadouts.get(id, {}).keys():
			skills.visuals[id][slot] = _slot_visual(id, slot)
	return skills.snapshot()


func apply_skill_snapshot(data: Dictionary) -> bool:
	# 房主首帧可能早于客户端首次物理步到达；先验证，再初始化，不能卡在永远未建好的槽位表。
	if skills.loadouts.is_empty():
		if not CoopSkillRuntime.valid_snapshot(data, players.keys(), expected_loadouts):
			return false
		skills.begin(players.keys(), expected_loadouts)
	if not skills.apply_snapshot(data):
		return false
	for id: int in players.keys():
		for slot: int in skills.loadouts.get(id, {}).keys():
			var callback: Callable = receivers.get(skills.definition(id, slot).executor_key, Callable())
			if callback.is_valid():
				callback.call(id, slot, data["slots"][id][slot])
	return true


func _slot_visual(id: int, slot: int) -> Dictionary:
	var entry: CoopSkillDefinition = skills.definition(id, slot)
	var callback: Callable = presenters.get(entry.executor_key, Callable()) if entry != null else Callable()
	return callback.call(id, slot) if callback.is_valid() else skills.visuals.get(id, {}).get(slot, {})


## 共通表现/行动限制从执行器获取，玩家与会话层不判断具体技能名称。
func presentation(id: int) -> Dictionary:
	var merged: Dictionary = {"phase": "", "invulnerable": false, "blocks_movement": false, "blocks_basic": false, "facing": Vector2.ZERO}
	for slot: int in skills.loadouts.get(id, {}).keys():
		var row: Dictionary = _slot_visual(id, slot)
		for flag: String in ["invulnerable", "blocks_movement", "blocks_basic"]:
			merged[flag] = bool(merged[flag]) or bool(row.get(flag, false))
		if not str(row.get("phase", "")).is_empty():
			merged["phase"] = row["phase"]
			merged["facing"] = row.get("facing", Vector2.ZERO)
	if rescuing.has(id):
		merged["blocks_movement"] = true
		merged["blocks_basic"] = true
	merged["invulnerable"] = bool(merged["invulnerable"]) or float(revive_grace.get(id, 0.0)) > 0.0
	var control: Dictionary = controls.get(id, {})
	merged["blocks_movement"] = bool(merged["blocks_movement"]) or bool(control.get("movement", false)) or bool(control.get("action", false))
	merged["blocks_basic"] = bool(merged["blocks_basic"]) or bool(control.get("action", false))
	merged["frozen"] = bool(control.get("frozen", false))
	return merged


## 测试战斗唯一扣血入口。倒地后不能再次扣血，结束后所有伤害冻结。
func apply_damage(to_player: bool, id: int, amount: float) -> float:
	if to_player and bool(presentation(id).get("invulnerable", false)):
		return 0.0
	var pool: Dictionary = players if to_player else enemies
	if not result.is_empty() or not pool.has(id) or not is_finite(amount) or amount <= 0.0:
		return 0.0
	var before: float = float(pool[id])
	pool[id] = maxf(before - amount, 0.0)
	if _all_down(players):
		result = "失败"
	elif (wave_info.is_empty() or int(wave_info["pending"]) == 0) and required_enemies_alive() == 0:
		result = "胜利"
	for player_id: int in players.keys():
		if float(players[player_id]) <= 0.0 or not result.is_empty():
			cancel_actions(player_id)
	return before - float(pool[id])


func required_enemies_alive() -> int:
	var count: int = 0
	for id: int in enemies:
		if not bounty_enemies.has(id) and float(enemies[id]) > 0.0: count += 1
	return count


func _all_down(pool: Dictionary) -> bool:
	if pool.is_empty():
		return false
	for value: float in pool.values():
		if value > 0.0:
			return false
	return true


static func valid_snapshot(data: Dictionary, ids: Array, layouts: Dictionary = {}) -> bool:
	if data.has("boss_intro") and not _health_valid(data["boss_intro"], 10.0):
		return false
	if data.has("pickups"):
		var items: Variant = data["pickups"]
		if not items is Dictionary or items.size() > 2: return false
		for kind: Variant in items:
			if not kind is int or kind not in [0, 1] or not _point_valid(items[kind]): return false
	if data.has("axe_stock") and not CoopAxeStockSnapshot.valid(data["axe_stock"], ids): return false
	if data.has("formations") and not CoopFormationSnapshot.valid(data["formations"], ids): return false
	if data.has("controls") and not _valid_controls(data["controls"], ids): return false
	if data.has("waves") and not CoopWaveSchedule.valid_snapshot(data["waves"]): return false
	if data.has("rescue") and not CoopRescueState.valid_snapshot(data["rescue"], ids): return false
	if data.has("revive_grace"):
		if not data["revive_grace"] is Dictionary: return false
		for id: Variant in data["revive_grace"]:
			if not id is int or not ids.has(id) or not _health_valid(data["revive_grace"][id], 2.0): return false
	if data.has("player_max_health") and (not data["player_max_health"] is Dictionary or data["player_max_health"].size() != ids.size()): return false
	if data.has("area") and not CoopAreaSkillState.valid_snapshot(data["area"], ids, layouts): return false
	if data.has("attacks") and not CoopBasicAttackState.valid_snapshot(data["attacks"], ids, layouts):
		return false
	if data.has("skills") and not CoopSkillRuntime.valid_snapshot(data["skills"], ids, layouts):
		return false
	if data.has("sidestep") and not CoopSidestepState.valid_snapshot(data["sidestep"], ids):
		return false
	if data.has("cooldowns"):
		if not data["cooldowns"] is Dictionary or data["cooldowns"].size() != ids.size():
			return false
		for id: int in ids:
			if not _health_valid(data["cooldowns"].get(id), 0.2):
				return false
	if not data.get("players") is Dictionary or not data.get("enemies") is Array or not data.get("bullets") is Dictionary:
		return false
	if typeof(data.get("result")) != TYPE_STRING or not str(data["result"]) in ["", "胜利", "失败"]:
		return false
	var enemy_count: int = int(data["waves"]["total"]) - int(data["waves"]["pending"]) if data.has("waves") else ENEMY_COUNT
	if data["players"].size() != ids.size() or data["enemies"].size() != enemy_count or data["bullets"].size() > 64:
		return false
	if data.has("waves") and data["result"] == "胜利" and int(data["waves"]["pending"]) > 0: return false
	for id: int in ids:
		if data.has("player_max_health") and not data["player_max_health"].has(id): return false
		var maximum: Variant = data.get("player_max_health", {}).get(id, PLAYER_HP)
		if not _health_valid(maximum, 1000000.0) or float(maximum) <= 0.0: return false
		if not _health_valid(data["players"].get(id), float(maximum)):
			return false
	if not _valid_enemy_rows(data, enemy_count, ids): return false
	if data.has("consumables"):
		if not data["consumables"] is Dictionary or data["consumables"].size() != ids.size(): return false
		for id: int in ids:
			if not CoopConsumableSnapshot.valid(data["consumables"].get(id)): return false
	for id: Variant in data["bullets"]:
		var row: Variant = data["bullets"][id]
		if typeof(id) != TYPE_INT or not row is Dictionary or not _point_valid(row.get("position")) or not _point_valid(row.get("direction")):
			return false
		if row.has("kind") and (typeof(row["kind"]) != TYPE_INT or not int(row["kind"]) in [0, 1, 2, 3]):
			return false
	return true


## 敌人编号、原型与弹丸来源一起验证；不允许弹丸引用尚未生成的敌人。
static func _valid_enemy_rows(data: Dictionary, enemy_count: int, ids: Array) -> bool:
	var seen: Dictionary = {}
	for row: Variant in data["enemies"]:
		if not row is Dictionary or typeof(row.get("id")) != TYPE_INT: return false
		var id: int = int(row["id"])
		var maximum: Variant = row.get("max_health", ENEMY_HP)
		if not _health_valid(maximum, 1000000.0) or float(maximum) <= 0.0: return false
		if id < 0 or id >= enemy_count or seen.has(id) or not _point_valid(row.get("position")) or not _health_valid(row.get("health"), float(maximum)): return false
		if data.has("waves") and not CoopJourneySnapshot.integer(row.get("kind"), 0, CoopEnemyCatalog.SCENES.size() - 1): return false
		if row.has("bounty") and (row["bounty"] != true or row.get("kind") != CoopEnemyCatalog.BOUNTY_KNIGHT): return false
		if data.has("waves") and data["result"] == "胜利" and not row.has("bounty") and float(row["health"]) > 0.0: return false
		if typeof(row.get("animation")) != TYPE_STRING or str(row["animation"]).is_empty() or str(row["animation"]).length() > 64 or typeof(row.get("left")) != TYPE_BOOL: return false
		if row.has("feedback") and not CoopEnemyFeedbackSnapshot.valid_snapshot(row["feedback"]): return false
		if row.has("frozen") and not row["frozen"] is bool: return false
		if row.has("guarded") and not row["guarded"] is bool: return false
		if row.has("impact_seq") and not CoopJourneySnapshot.integer(row["impact_seq"], 0, 2147483647): return false
		if row.has("teleport_seq") and not CoopJourneySnapshot.integer(row["teleport_seq"], 0, 2147483647): return false
		if row.has("cues") and not CoopEnemyCueState.valid(row["cues"]): return false
		seen[id] = true
	if data.has("manifest_sounds") and not CoopManifestProfile.valid_sound_snapshot(data["manifest_sounds"]): return false
	if data.has("status_vfx") and not PixelfxStatusSnapshot.valid(data["status_vfx"], ids, seen.keys()): return false
	if data.has("damage_feedback") and not CoopDamageFeedbackState.valid(data["damage_feedback"], ids, seen.keys()): return false
	if data.has("manifest_shots"):
		if not CoopManifestProfile.valid_snapshot(data["manifest_shots"], ids): return false
		for row: Dictionary in data["manifest_shots"]:
			if int(row["owner"]) < 0 and not seen.has(-int(row["owner"]) - 1): return false
	return true


static func _health_valid(value: Variant, maximum: float) -> bool:
	return typeof(value) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(value)) and float(value) >= 0.0 and float(value) <= maximum


static func _valid_controls(value: Variant, ids: Array) -> bool:
	if not value is Dictionary or value.size() > ids.size(): return false
	for id: Variant in value:
		if not id is int or not ids.has(id) or not value[id] is Dictionary: return false
		for key: String in ["action", "movement", "frozen"]:
			if not value[id].get(key) is bool: return false
	return true


static func _point_valid(value: Variant) -> bool:
	return value is Vector2 and value.is_finite() and value.length_squared() < 1000000000000.0
