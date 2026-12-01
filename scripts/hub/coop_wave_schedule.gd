## 将原BattleStats转换为确定性生成计划。只负责时序，不创建节点、不查询全局随机数。
@tool
class_name CoopWaveSchedule
extends RefCounted

const MAX_ENEMIES: int = 256
const MAX_WAVES: int = 32
const FRAME_BUDGET: int = 12
var waves: Array[Dictionary] = []
var total: int = 0
var emitted: int = 0
var wave_index: int = 0
var group_index: int = 0
var group_emitted: int = 0
var spawn_timer: float = 0.0
var wait_timer: float = 0.0
var finished: bool = false


func configure(battle: Resource, seed_value: int) -> bool:
	waves.clear()
	total = 0
	emitted = 0
	wave_index = 0
	group_index = 0
	group_emitted = 0
	spawn_timer = 0.0
	wait_timer = 0.0
	finished = false
	if battle == null: return false
	var source: Array = battle.get("waves")
	if source.is_empty(): source = [battle]
	if source.size() > MAX_WAVES: return false
	var random: RandomNumberGenerator = RandomNumberGenerator.new()
	random.seed = seed_value
	for data: Resource in source:
		if data == null or not _append_wave(data, random):
			waves.clear()
			return false
	return total > 0


func _append_wave(data: Resource, random: RandomNumberGenerator) -> bool:
	var groups: Array[Dictionary] = []
	var fixed: Variant = data.get("fixed_spawns") if "fixed_spawns" in data else []
	for entry: Resource in fixed:
		if entry == null or entry.get("enemy_scene") == null or int(entry.get("count")) <= 0: continue
		if not _append_group(groups, entry, [entry.get("enemy_scene")], int(entry.get("count")), entry, random): return false
	var pool: Array = data.get("packed_enemies")
	var valid_pool: Array = []
	for scene: PackedScene in pool:
		if scene != null: valid_pool.append(scene)
	var count: int = maxi(int(data.get("max_enemies")), 0)
	if count > 0 and not valid_pool.is_empty():
		if not _append_group(groups, data, valid_pool, count, null, random): return false
	var delay: float = float(data.get("next_wave_delay"))
	var mode: int = int(data.get("advance_mode"))
	if not is_finite(delay) or delay < 0.0 or mode not in [0, 1]: return false
	waves.append({"groups": groups, "delay": delay, "mode": mode})
	return true


func _append_group(groups: Array[Dictionary], data: Resource, pool: Array, count: int, entry: Resource, random: RandomNumberGenerator) -> bool:
	if count > MAX_ENEMIES - total: return false
	var interval: float = float(data.get("spawn_interval"))
	var batch: int = int(data.get("spawn_batch_size"))
	if not is_finite(interval) or interval < 0.0 or batch <= 0: return false
	var rows: Array[Dictionary] = []
	for index: int in range(count):
		# 预抽阵容，后续帧率、击杀顺序和其他系统随机不会改变本场敌人种类。
		rows.append({"id": total + index, "scene": pool[random.randi_range(0, pool.size() - 1)], "entry": entry})
	groups.append({"rows": rows, "interval": interval, "batch": batch})
	total += count
	return true


## TIME允许波次重叠；CLEAR_PREVIOUS等待全场已生成敌人清空后才开始波间延迟。
func advance(delta: float, alive: int) -> Array[Dictionary]:
	var due: Array[Dictionary] = []
	if finished or waves.is_empty() or not is_finite(delta) or delta < 0.0: return due
	var wave: Dictionary = waves[wave_index]
	if group_index >= wave["groups"].size():
		if wave_index == waves.size() - 1:
			finished = true
			return due
		if int(wave["mode"]) == 1 and alive > 0: return due
		wait_timer += delta
		if wait_timer < float(wave["delay"]): return due
		wave_index += 1
		group_index = 0
		group_emitted = 0
		wait_timer = 0.0
		spawn_timer = 0.0
		return due
	spawn_timer += delta
	while group_index < wave["groups"].size() and due.size() < FRAME_BUDGET:
		var group: Dictionary = wave["groups"][group_index]
		var interval: float = group["interval"]
		if interval > 0.0 and spawn_timer < interval: break
		# 大批次跨帧拆分，只有完成一批才消费一次间隔。
		var batch_left: int = int(group["batch"]) - group_emitted % int(group["batch"])
		var count: int = mini(mini(batch_left, group["rows"].size() - group_emitted), FRAME_BUDGET - due.size())
		for index: int in range(count): due.append(group["rows"][group_emitted + index])
		group_emitted += count
		emitted += count
		if group_emitted >= group["rows"].size():
			group_index += 1
			group_emitted = 0
			spawn_timer = 0.0
		elif group_emitted % int(group["batch"]) == 0:
			spawn_timer = maxf(spawn_timer - interval, 0.0)
	return due


func snapshot(preview: bool) -> Dictionary:
	return {"total": total, "pending": total - emitted, "wave": wave_index + 1, "count": waves.size(), "preview": preview}


static func valid_snapshot(value: Variant) -> bool:
	if not value is Dictionary or value.size() != 5: return false
	return CoopJourneySnapshot.integer(value.get("total"), 1, MAX_ENEMIES) and CoopJourneySnapshot.integer(value.get("pending"), 0, value["total"]) and CoopJourneySnapshot.integer(value.get("count"), 1, MAX_WAVES) and CoopJourneySnapshot.integer(value.get("wave"), 1, value["count"]) and value.get("preview") is bool
