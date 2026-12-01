## 每个玩家独占一个实例；仅主机执行效果，不连接单人 EventBus。
class_name CoopConsumableRuntime
extends RefCounted

signal used(slot: int, relic_id: String)

var entity: Entity
var equipment: Equipment
var authoritative: bool = false
var active: bool = true
var revision: int = 0
var cooldowns: ConsumableCooldowns = ConsumableCooldowns.new()
var _using: bool = false
var manifest_executor: Callable


## 深复制装备，避免两个 peer 或角色模板共享单件冷却与库存。
func configure(owner_entity: Entity, source: Equipment = null, is_authority: bool = false) -> void:
	entity = owner_entity
	equipment = source.duplicate(true) as Equipment if source != null else Equipment.new()
	authoritative = is_authority
	active = true
	revision += 1
	cooldowns = ConsumableCooldowns.new()


func configure_character(owner_entity: Entity, character: Character, is_authority: bool = false) -> void:
	configure(owner_entity, character.start_equipment if character != null else null, is_authority)


func tick(delta: float) -> void:
	if authoritative and active and is_finite(delta) and delta > 0.0:
		cooldowns.tick(delta)


## revision 同时防止重复包、陈旧槽位请求和可重复道具的重放。
func try_use(slot: int, expected_revision: int, aim_position: Vector2 = Vector2.ZERO) -> Dictionary:
	var reason: String = _rejection(slot, expected_revision, aim_position)
	if not reason.is_empty():
		return {"ok": false, "reason": reason, "revision": revision}
	var relic: Relic = equipment.equip_slots[slot].item
	var projectile: bool = false
	for effect: RelicEffect in relic.effects:
		if effect is UseSpawnManifestEffect: projectile = true
	if projectile and (not manifest_executor.is_valid() or not manifest_executor.call(relic, aim_position)):
		return {"ok": false, "reason": "manifest_unavailable", "revision": revision}
	_using = true
	revision += 1
	cooldowns.start(relic)
	var key: String = "coop_consumable_%d_%d" % [entity.get_instance_id(), revision]
	if not projectile: relic.use_consumable(entity, null, key, aim_position)
	if not relic.reusable_consumable:
		equipment.equip_slots[slot].item = null
	_using = false
	used.emit(slot, relic.id)
	return {"ok": true, "revision": revision}


func _rejection(slot: int, expected_revision: int, aim: Vector2) -> String:
	if not authoritative: return "not_authority"
	if not active or _using: return "inactive"
	if not is_instance_valid(entity) or entity.is_dead or not entity.can_act(): return "cannot_act"
	if entity.is_inside_tree() and entity.get_tree().paused: return "paused"
	if expected_revision != revision: return "stale_revision"
	if not aim.is_finite(): return "invalid_aim"
	if equipment == null or slot < 0 or slot >= equipment.equip_slots.size(): return "invalid_slot"
	var entry: Slot = equipment.equip_slots[slot]
	if entry == null or entry.item == null or not entry.item.is_consumable: return "empty"
	if cooldowns.get_remaining(entry.item) > 0.0: return "cooldown"
	return unsupported_reason(entry.item)


## 先验证整条链；不支持的升级/随机分支也不能偷偷跳过。
func unsupported_reason(relic: Relic) -> String:
	if relic == null or not relic.is_consumable: return "not_consumable"
	if not is_instance_valid(entity) or entity.stats_controller == null: return "missing_stats"
	if entity.is_in_group("player"): return "single_player_entity"
	if entity.stats_controller.global_events_enabled: return "global_stats_events"
	var effects: Array[RelicEffect] = relic.effects.duplicate()
	if relic.leveltip == Relic.LevelTip.LEVELUP: effects.append_array(relic.great_effects)
	if effects.is_empty(): return "no_use_effects"
	return _check_effects(effects, relic, 0)


func _check_effects(effects: Array[RelicEffect], relic: Relic, depth: int) -> String:
	if depth > 8: return "effect_recursion"
	for effect: RelicEffect in effects:
		if effect == null: continue
		var path: String = (effect.get_script() as Script).resource_path
		if effect is UseSpawnManifestEffect:
			if CoopManifestProfile.kind(effect.manifest_scene) < 0: return "unsupported_manifest"
			if depth > 0 or relic.effects.size() != 1 or not relic.effects[0] is UseSpawnManifestEffect: return "unsupported_manifest_chain"
			if effects.size() != 1 or effect.set_as_child or effect.target_mode != UseSpawnManifestEffect.TargetMode.MOUSE_POSITION: return "unsupported_manifest_chain"
		elif effect is UseWeightedRandomEffect:
			var found: bool = false
			for option: WeightedRelicEffectOption in effect.options:
				if option == null or option.weight <= 0.0: continue
				if option.require_levelup and relic.leveltip != Relic.LevelTip.LEVELUP: continue
				found = true
				var reason: String = _check_effects(option.effects, relic, depth + 1)
				if not reason.is_empty(): return reason
			if not found: return "empty_random_options"
		elif not _supported_paths().has(path):
			return "unsupported_effect:" + path.get_file()
		if effect is UseAddStatusEffect:
			var reason: String = _check_status(effect.status_data)
			if not reason.is_empty(): return reason
		if effect is UseRemoveRandomNegativeStatusEffect and effect.fallback_status_data != null:
			var reason: String = _check_status(effect.fallback_status_data)
			if not reason.is_empty(): return reason
		if effect is UseRandomPrimaryStatStatusEffect or effect is UseRemoveRandomNegativeStatusEffect:
			var controller: StatusController = entity.get_node_or_null("StatusController") as StatusController
			if controller == null or controller.global_events_enabled: return "missing_isolated_status_controller"
		if effect is UseTimedOutgoingDamageBonusEffect and not entity.is_inside_tree(): return "missing_runtime_tree"
	return ""


func _check_status(data: StatusData) -> String:
	var controller: StatusController = entity.get_node_or_null("StatusController") as StatusController
	if controller == null or controller.global_events_enabled: return "missing_isolated_status_controller"
	if data == null or data.id == &"": return "invalid_status"
	for effect: StatusEffect in data.effects:
		if effect == null: continue
		if not effect is StatusAddStatEffect and not effect is StatusAddStatsEffect:
			return "unsupported_status_effect:" + (effect.get_script() as Script).resource_path.get_file()
	return ""


func _supported_paths() -> PackedStringArray:
	return PackedStringArray([
		"res://relic_effect/use_heal_effect.gd", "res://relic_effect/use_random_heal_effect.gd",
		"res://relic_effect/use_heal_max_health_percent_effect.gd",
		"res://relic_effect/use_heal_missing_health_percent_effect.gd",
		"res://relic_effect/use_restore_energy_effect.gd", "res://relic_effect/use_restore_energy_percent_effect.gd",
		"res://relic_effect/use_add_stats_effect.gd", "res://relic_effect/use_add_derived_stats_effect.gd",
		"res://relic_effect/use_add_status_effect.gd", "res://relic_effect/use_remove_random_negative_status_effect.gd",
		"res://relic_effect/use_random_primary_stat_status_effect.gd",
		"res://relic_effect/use_timed_outgoing_damage_bonus_effect.gd",
		"res://relic_effect/use_self_damage_effect.gd", "res://relic_effect/fresh_vegetable_consumable_effect.gd",
	])


## 网络仅传稳定ID/数值，不接受客户端资源路径或资源对象。
func snapshot() -> Dictionary:
	var rows: Array[Dictionary] = []
	if equipment != null:
		for index: int in range(equipment.equip_slots.size()):
			var slot: Slot = equipment.equip_slots[index]
			if slot == null or slot.item == null or not slot.item.is_consumable: continue
			var relic: Relic = slot.item
			rows.append({"slot": index, "id": relic.id, "upgraded": relic.leveltip == Relic.LevelTip.LEVELUP,
				"cooldown": cooldowns.get_remaining(relic), "reusable": relic.reusable_consumable,
				"unsupported": unsupported_reason(relic)})
	return {"revision": revision, "slots": rows, "statuses": status_snapshot(), "active": active}


func status_snapshot() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	if not is_instance_valid(entity): return rows
	var controller: StatusController = entity.get_node_or_null("StatusController") as StatusController
	if controller == null: return rows
	for instance: StatusInstance in controller.statuses.values():
		if instance == null or instance.status_data == null: continue
		var data: StatusData = instance.status_data
		rows.append({"id": String(data.id), "name": data.status_name, "desc": data.desc,
			"stacks": instance.stacks, "duration": instance.remaining_duration,
			"icon": CoopConsumableCatalog.icon_key(data.icon)})
	return rows


## 只校验单个peer的载荷；发送者身份和peer集合由父级协议校验。
static func valid_snapshot(data: Variant) -> bool:
	return CoopConsumableSnapshot.valid(data)


## 参数必须来自已加载的可信角色与本地StatusController，不能传网络反序列化资源。
static func catalog(character: Character, statuses: Dictionary = {}) -> Dictionary:
	return CoopConsumableCatalog.from_character(character, statuses)
