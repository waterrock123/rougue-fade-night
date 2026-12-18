@tool
class_name BattleStatisticsModel
extends RefCounted

## 只保存当前场战斗的数值和文本，不持有实体引用，不写入局内或局外存档。
var has_record: bool = false
var running: bool = false
var context: Dictionary = {}
var outcome: String = ""
var elapsed_seconds: float = 0.0
var direct_damage: float = 0.0
var summon_damage: float = 0.0
var damage_taken: float = 0.0
var health_loss: float = 0.0
var health_loss_reasons: Dictionary = {}
var basic_casts: int = 0
var active_casts: int = 0
var current_wave: int = 1
var skills: Dictionary = {}
var enemies: Dictionary = {}
var killed_enemies: int = 0
var player_kills: int = 0
var departed_enemies: int = 0
var poise_breaks := 0
var fatal_hit := ""


func begin(details: Dictionary) -> void:
	has_record = true
	running = true
	context = details.duplicate(true)
	outcome = "战斗中"
	elapsed_seconds = 0.0
	direct_damage = 0.0
	summon_damage = 0.0
	damage_taken = 0.0
	health_loss = 0.0
	health_loss_reasons.clear()
	basic_casts = 0
	active_casts = 0
	current_wave = 1
	skills.clear()
	enemies.clear()
	killed_enemies = 0
	player_kills = 0
	departed_enemies = 0
	poise_breaks = 0
	fatal_hit = ""


func advance(delta: float) -> void:
	if running and is_finite(delta) and delta > 0.0:
		elapsed_seconds += delta


func finish(result: String) -> void:
	if not running:
		return
	running = false
	outcome = result


func record_output(amount: float, from_summon: bool = false) -> void:
	if not running or not is_finite(amount) or amount <= 0.0:
		return
	if from_summon:
		summon_damage += amount
	else:
		direct_damage += amount


func record_received(amount: float) -> void:
	if running and is_finite(amount) and amount > 0.0:
		damage_taken += amount


func record_health_loss(amount: float, reason: String) -> void:
	if not running or not is_finite(amount) or amount <= 0.0:
		return
	health_loss += amount
	health_loss_reasons[reason] = float(health_loss_reasons.get(reason, 0.0)) + amount


func record_cast(key: String, label: String, is_basic: bool) -> void:
	if not running:
		return
	var row: Dictionary = skills.get(key, {"name": label, "count": 0, "basic": is_basic})
	row["count"] = int(row["count"]) + 1
	skills[key] = row
	if is_basic:
		basic_casts += 1
	else:
		active_casts += 1


func record_enemy_spawn(id: int) -> void:
	if running and not enemies.has(id):
		enemies[id] = &"alive"


func record_enemy_killed(id: int, by_player: bool) -> void:
	if not running or enemies.get(id) != &"alive":
		return
	enemies[id] = &"killed"
	killed_enemies += 1
	if by_player:
		player_kills += 1


func record_enemy_left(id: int) -> void:
	if not running or enemies.get(id) != &"alive":
		return
	enemies[id] = &"departed"
	departed_enemies += 1


func get_snapshot() -> Dictionary:
	var total_damage: float = direct_damage + summon_damage
	return {
		"has_record": has_record, "running": running, "context": context.duplicate(true),
		"outcome": outcome, "elapsed": elapsed_seconds, "direct_damage": direct_damage,
		"summon_damage": summon_damage, "damage_taken": damage_taken,
		"health_loss": health_loss, "health_loss_reasons": health_loss_reasons.duplicate(true),
		"dps": total_damage / elapsed_seconds if elapsed_seconds > 0.0 else 0.0,
		"basic_casts": basic_casts, "active_casts": active_casts, "skills": skills.duplicate(true),
		"spawned": enemies.size(), "killed": killed_enemies, "player_kills": player_kills,
		"departed": departed_enemies, "alive": enemies.size() - killed_enemies - departed_enemies,
		"wave": current_wave,
	}


func get_report() -> String:
	if not has_record:
		return "尚无战斗统计，请先进入一场战斗。"
	var data: Dictionary = get_snapshot()
	var lines: Array[String] = ["战斗统计（仅开发测试，不计入存档）"]
	var labels: Dictionary = {"character": "角色", "floor": "楼层", "room": "房间", "seed": "种子", "battle": "战斗", "map": "地图"}
	for field: String in ["character", "floor", "room", "seed", "battle", "map"]:
		lines.append("%s：%s" % [labels[field], str(context.get(field, "未记录"))])
	lines.append("结果：%s；有效战斗时间：%.1f秒（不含暂停）" % [outcome, elapsed_seconds])
	lines.append("输出：本体 %.1f，召唤物 %.1f；平均DPS %.1f" % [direct_damage, summon_damage, data["dps"]])
	lines.append("玩家实际承伤：%.1f；普攻 %d次，非基础主动 %d次" % [damage_taken, basic_casts, active_casts])
	lines.append("额外生命流失：%.1f（不计入承伤）" % health_loss)
	var reason_labels: Dictionary = {"battle_start_self_damage": "进场自伤", "consumable_health_cost": "消耗品代价", "health_cost": "生命代价"}
	for reason: String in health_loss_reasons:
		lines.append("- %s：%.1f" % [reason_labels.get(reason, reason), health_loss_reasons[reason]])
	lines.append("敌人：生成%d，击杀%d（玩家侧%d），在场%d，其他离场%d" % [data["spawned"], killed_enemies, player_kills, data["alive"], departed_enemies])
	for row: Dictionary in skills.values():
		lines.append("- %s：%d次" % [row["name"], row["count"]])
	return "\n".join(lines)
