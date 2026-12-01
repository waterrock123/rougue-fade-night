## 侧身快枪的联机纯状态：能量、冷却、输入去重和动作时序，不访问单人属性或存档。
@tool
class_name CoopSidestepState
extends RefCounted

const MAX_ENERGY: float = 30.0
const SLIDE_DISTANCE: float = 90.0
const SLIDE_SECONDS: float = 0.2
const SLIDE_SPEED: float = SLIDE_DISTANCE / SLIDE_SECONDS
const INVULNERABLE_SECONDS: float = 0.15
const SHOT_INTERVAL: float = 0.07
const BULLET_DAMAGE: float = 8.0
const BULLET_SPEED: float = 440.0
const BULLET_RANGE: float = 480.0
var runtime: CoopSkillRuntime = CoopSkillRuntime.new()
var energy: Dictionary:
	get: return runtime.energy
var cooldowns: Dictionary:
	get: return runtime.times(CoopSkillCatalog.ACTIVE_SLOT)
var sequences: Dictionary:
	get: return runtime.serials(CoopSkillCatalog.ACTIVE_SLOT)
var casts: Dictionary = {}
var remote_visuals: Dictionary = {}


## 延迟到实际使用时读取，避免编辑器扫描尚未注册自动加载时递归预加载整个单人技能系统。
static func get_data() -> Resource:
	return CoopSkillCatalog.slot_definition(CoopSkillCatalog.ACTIVE_SLOT).source_data()


static func energy_cost() -> float:
	return CoopSkillCatalog.slot_definition(CoopSkillCatalog.ACTIVE_SLOT).cost()


static func cooldown_seconds() -> float:
	return CoopSkillCatalog.slot_definition(CoopSkillCatalog.ACTIVE_SLOT).cooldown_seconds()


func begin(ids: Array) -> void:
	runtime.begin(ids)
	reset_casts()


func reset_casts() -> void:
	casts.clear()
	remote_visuals.clear()


func tick(delta: float) -> void:
	runtime.tick(delta)


func request(id: int, sequence: int, aim: Vector2, movement: Vector2) -> bool:
	return request_at_slot(id, CoopSkillCatalog.ACTIVE_SLOT, sequence, aim, movement)


func request_at_slot(id: int, slot: int, sequence: int, aim: Vector2, movement: Vector2) -> bool:
	if not runtime.enqueue(id, slot, sequence, aim, movement, casts.has(id)):
		return false
	var input: Dictionary = runtime.consume(id, slot)
	if input.is_empty():
		return false
	var move: Vector2 = input["movement"]
	var direction: Vector2 = SkillInputSnapshot.resolve_direction(move, input["aim"], Vector2.RIGHT)
	casts[id] = {"slot": slot, "direction": direction, "aim": input["aim"], "slide_left": SLIDE_SECONDS, "invulnerable_left": INVULNERABLE_SECONDS, "shots_left": 3, "shot_timer": 0.0}
	return true


## 返回本帧的位移和开枪事件；实际碰撞与伤害仍交给房主执行器。
func advance(id: int, delta: float) -> Dictionary:
	if not casts.has(id):
		return {}
	var cast: Dictionary = casts[id]
	var step: float = maxf(delta, 0.0)
	var slide_step: float = minf(step, float(cast["slide_left"]))
	var motion: Vector2 = (cast["direction"] as Vector2) * SLIDE_SPEED * slide_step
	cast["slide_left"] = maxf(float(cast["slide_left"]) - step, 0.0)
	cast["invulnerable_left"] = maxf(float(cast["invulnerable_left"]) - step, 0.0)
	var shots: int = 0
	if float(cast["slide_left"]) <= 0.000001:
		cast["slide_left"] = 0.0
		cast["shot_timer"] = float(cast["shot_timer"]) - (step - slide_step)
		while int(cast["shots_left"]) > 0 and float(cast["shot_timer"]) <= 0.000001:
			shots += 1
			cast["shots_left"] = int(cast["shots_left"]) - 1
			cast["shot_timer"] = float(cast["shot_timer"]) + SHOT_INTERVAL
	if int(cast["shots_left"]) == 0:
		casts.erase(id)
	return {"motion": motion, "shots": shots, "aim": cast["aim"]}


func stop_slide(id: int) -> void:
	if casts.has(id):
		casts[id]["slide_left"] = 0.0


func cancel(id: int) -> void:
	casts.erase(id)
	remote_visuals.erase(id)


func phase(id: int) -> String:
	if casts.has(id):
		return "slide" if float(casts[id]["slide_left"]) > 0.0 else "shoot"
	return str(remote_visuals.get(id, {}).get("phase", ""))


func is_invulnerable(id: int) -> bool:
	if casts.has(id):
		return float(casts[id]["invulnerable_left"]) > 0.000001
	return bool(remote_visuals.get(id, {}).get("invulnerable", false))


func snapshot() -> Dictionary:
	var rows: Dictionary = {}
	for id: int in energy.keys():
		rows[id] = {"energy": energy[id], "cooldown": cooldowns[id], "phase": phase(id), "invulnerable": is_invulnerable(id)}
	return rows


func apply_snapshot(rows: Dictionary) -> void:
	remote_visuals = rows.duplicate(true)
	for id: int in rows.keys():
		energy[id] = float(rows[id]["energy"])
		cooldowns[id] = float(rows[id]["cooldown"])


static func valid_snapshot(rows: Variant, ids: Array) -> bool:
	if not rows is Dictionary or rows.size() != ids.size():
		return false
	for id: int in ids:
		var row: Variant = rows.get(id)
		if not row is Dictionary:
			return false
		for field: String in ["energy", "cooldown"]:
			var value: Variant = row.get(field)
			var maximum: float = MAX_ENERGY if field == "energy" else cooldown_seconds()
			if not typeof(value) in [TYPE_FLOAT, TYPE_INT] or not is_finite(float(value)) or float(value) < 0.0 or float(value) > maximum:
				return false
		if typeof(row.get("phase")) != TYPE_STRING or not row["phase"] in ["", "slide", "shoot"] or typeof(row.get("invulnerable")) != TYPE_BOOL:
			return false
	return true
