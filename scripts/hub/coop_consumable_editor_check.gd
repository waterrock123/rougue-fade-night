## 在脚本编辑器中手动运行；不启动主场景、不访问存档或网络。
@tool
extends EditorScript

var checks: int = 0
var failures: int = 0


func _run() -> void:
	_check_resources()
	_check_inventory_and_authority()
	_check_reusable()
	_check_atomic_rejection()
	_check_hud_maximums()
	_check_snapshot_validation()
	_check_catalog()
	_check_status_cache()
	_check_skill_description()
	print("消耗品隔离检查：%d 项，失败 %d 项" % [checks, failures])


func _fixture() -> CoopAuthorityEntity:
	var entity: CoopAuthorityEntity = CoopAuthorityEntity.new()
	var stats: StatsController = StatsController.new()
	stats.name = "StatsController"
	stats.global_events_enabled = false
	stats.resource_sync_enabled = false
	stats.final_stats = {"max_health": 100.0, "max_energy": 80.0}
	entity.add_child(stats)
	entity.stats_controller = stats
	entity.current_health = 20.0
	entity.max_energy = 80.0
	entity.current_energy = 10.0
	var statuses: StatusController = StatusController.new()
	statuses.name = "StatusController"
	statuses.global_events_enabled = false
	entity.add_child(statuses)
	entity.status_controller = statuses
	return entity


func _equipment(relic: Relic) -> Equipment:
	var equipment: Equipment = Equipment.new()
	var slot: Slot = Slot.new()
	slot.item = relic
	equipment.equip_slots.append(slot)
	return equipment


func _check_inventory_and_authority() -> void:
	var first: CoopAuthorityEntity = _fixture()
	var second: CoopAuthorityEntity = _fixture()
	var source: Relic = load("res://relics/level_2/097_法力药水.tres") as Relic
	var equipment: Equipment = _equipment(source)
	var host: CoopConsumableRuntime = CoopConsumableRuntime.new()
	var client: CoopConsumableRuntime = CoopConsumableRuntime.new()
	host.configure(first, equipment, true)
	client.configure(second, equipment, false)
	_check(not bool(client.try_use(0, client.revision)["ok"]), "客户端不能执行效果")
	var old_revision: int = host.revision
	_check(bool(host.try_use(0, old_revision)["ok"]), "主机执行真实法力药水效果")
	_check(is_equal_approx(first.current_energy, 50.0), "读取本机实体80能量上限，恢复40")
	_check(second.current_energy == 10.0, "队友能量不串线")
	_check(equipment.equip_slots[0].item == source, "未修改角色模板")
	_check(host.equipment.equip_slots[0].item == null, "一次性道具实际移除")
	_check(not bool(host.try_use(0, old_revision)["ok"]), "拒绝请求重放")
	_check(not bool(host.try_use(-1, host.revision)["ok"]), "拒绝非法槽位")
	first.free()
	second.free()


func _check_reusable() -> void:
	var entity: CoopAuthorityEntity = _fixture()
	var source: Relic = load("res://relics/level_5/128_压缩菊花茶.tres") as Relic
	var runtime: CoopConsumableRuntime = CoopConsumableRuntime.new()
	runtime.configure(entity, _equipment(source), true)
	_check(bool(runtime.try_use(0, runtime.revision)["ok"]), "可重复道具执行原生治疗")
	_check(entity.current_health > 20.0, "治疗修改真实Entity生命")
	_check(runtime.equipment.equip_slots[0].item != null, "可重复道具保留库存")
	_check(not bool(runtime.try_use(0, runtime.revision)["ok"]), "主机拒绝冷却期使用")
	runtime.tick(30.0)
	_check(bool(runtime.try_use(0, runtime.revision)["ok"]), "主机推进冷却后可再次使用")
	runtime.active = false
	_check(not bool(runtime.try_use(0, runtime.revision)["ok"]), "结算后拒绝使用")
	entity.free()


func _check_resources() -> void:
	var entity: CoopAuthorityEntity = _fixture()
	var runtime: CoopConsumableRuntime = CoopConsumableRuntime.new()
	runtime.configure(entity, null, true)
	_check((runtime.snapshot()["slots"] as Array).is_empty(), "未配置起始装备时诚实为空")
	var potion: Relic = load("res://relics/level_1/057_劣质治疗药水.tres") as Relic
	_check(runtime.unsupported_reason(potion).is_empty(), "安全加权回血分支可复用")
	var stone: Relic = load("res://relics/level_1/018_石头.tres") as Relic
	_check(not runtime.unsupported_reason(stone).is_empty(), "未接权威Manifest链不能静默消耗")
	var character: Character = Character.new()
	runtime.configure_character(entity, character, true)
	_check((runtime.snapshot()["slots"] as Array).is_empty(), "角色没有起始装备时不补发物品")
	entity.free()


func _check(condition: bool, description: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(description)


func _check_atomic_rejection() -> void:
	var entity: CoopAuthorityEntity = _fixture()
	var relic: Relic = Relic.new()
	relic.is_consumable = true
	relic.id = "test_only"
	var heal: UseHealEffect = UseHealEffect.new()
	heal.heal_amount = 10.0
	var unsupported: UsePermanentStatsEffect = UsePermanentStatsEffect.new()
	relic.effects = [heal, unsupported]
	var runtime: CoopConsumableRuntime = CoopConsumableRuntime.new()
	runtime.configure(entity, _equipment(relic), true)
	var revision: int = runtime.revision
	_check(not bool(runtime.try_use(0, revision)["ok"]), "复合效果包含不支持分支时整件拒绝")
	_check(entity.current_health == 20.0, "不会先执行回血再拒绝")
	_check(runtime.equipment.equip_slots[0].item != null and runtime.revision == revision, "拒绝不扣库存、不推进版本")
	entity.free()


func _check_hud_maximums() -> void:
	var hud: CoopBattleHUD = CoopBattleHUD.new()
	var bar: TextureProgressBar = TextureProgressBar.new()
	bar.max_value = 100.0
	var label: Label = Label.new()
	label.name = "Label"
	bar.add_child(label)
	hud.bind_maximums({1: 120.0, 22: 64.0}, {1: 80.0, 22: 45.0})
	hud._update_health(bar, 60.0, float(hud.maximum_health[1]))
	_check(label.text == "60/120" and is_equal_approx(bar.value, 50.0), "HUD读取真实生命上限")
	hud._set_energy_value(bar, 15.0, float(hud.maximum_energy[22]))
	_check(label.text == "15/45", "HUD读取指定peer能量上限，不固定30")
	hud._set_energy_value(bar, 15.0)
	_check(label.text == "同步中", "缺失上限时不伪造显示")
	hud._set_energy_value(bar, 0.0, 0.0)
	_check(label.text == "0/0" and is_equal_approx(bar.value, bar.min_value), "合法零上限显示0/0且不除零")
	hud._set_energy_value(bar, 15.0, 0.0)
	_check(label.text == "0/0", "零上限不会显示残留能量")
	bar.free()
	hud.free()


func _valid_packet() -> Dictionary:
	return {"revision": 1, "active": true, "slots": [{"slot": 0, "id": "097", "upgraded": false,
		"cooldown": 0.0, "reusable": false, "unsupported": ""}], "statuses": [{"id": "adrenaline",
		"name": "肾上腺素", "desc": "测试", "stacks": 1, "duration": 20.0, "icon": ""}]}


func _check_snapshot_validation() -> void:
	_check(CoopConsumableRuntime.valid_snapshot(_valid_packet()), "接受完整标量快照")
	_check(not CoopConsumableRuntime.valid_snapshot(null), "拒绝非字典载荷")
	for value: Variant in [true, 1.5, -1, 2147483648, "1", null]:
		var packet: Dictionary = _valid_packet()
		packet["revision"] = value
		_check(not CoopConsumableRuntime.valid_snapshot(packet), "拒绝非法版本类型或范围")
	for value: Variant in [NAN, INF, -0.1, 600.1, true, "0", []]:
		var packet: Dictionary = _valid_packet()
		packet["slots"][0]["cooldown"] = value
		_check(not CoopConsumableRuntime.valid_snapshot(packet), "拒绝非法冷却类型或范围")
	for value: Variant in [-2.0, -0.5, INF, NAN, 604801.0]:
		var packet: Dictionary = _valid_packet()
		packet["statuses"][0]["duration"] = value
		_check(not CoopConsumableRuntime.valid_snapshot(packet), "拒绝非法状态时间")
	var packet: Dictionary = _valid_packet()
	packet["slots"].append(packet["slots"][0].duplicate())
	_check(not CoopConsumableRuntime.valid_snapshot(packet), "拒绝重复槽位")
	packet = _valid_packet()
	packet["statuses"].append(packet["statuses"][0].duplicate())
	_check(not CoopConsumableRuntime.valid_snapshot(packet), "拒绝重复状态ID")
	packet = _valid_packet()
	packet["statuses"][0]["icon"] = "res://untrusted.png"
	_check(not CoopConsumableRuntime.valid_snapshot(packet), "网络图标不能传资源路径")
	packet = _valid_packet()
	packet["extra"] = Resource.new()
	_check(not CoopConsumableRuntime.valid_snapshot(packet), "拒绝未知字段与对象")
	packet = _valid_packet()
	packet["statuses"][0]["stacks"] = true
	_check(not CoopConsumableRuntime.valid_snapshot(packet), "布尔值不能冒充层数")
	packet = _valid_packet()
	packet["active"] = 1
	_check(not CoopConsumableRuntime.valid_snapshot(packet), "整数不能冒充活动标记")


func _check_catalog() -> void:
	var character: Character = Character.new()
	var relic: Relic = load("res://relics/level_3/096_肾上腺素.tres") as Relic
	character.start_equipment = _equipment(relic)
	var source: StatusData = load("res://status/adrenaline.tres") as StatusData
	var dynamic: StatusData = StatusData.new()
	dynamic.id = &"dynamic_test"
	dynamic.icon = source.icon
	var instance: StatusInstance = StatusInstance.new(dynamic, null, null)
	var catalog: Dictionary = CoopConsumableRuntime.catalog(character, {dynamic.id: instance})
	_check(catalog["relics"].get("096") == relic, "目录只引用真实起始装备")
	_check(catalog["statuses"].has("adrenaline") and catalog["statuses"].has("tenacity"), "收集基础和升级效果状态")
	_check(catalog["statuses"].get("dynamic_test") == dynamic, "收集运行时状态实例")
	var key: String = CoopConsumableCatalog.icon_key(source.icon)
	_check(catalog["icons"].get(key) == source.icon, "图标键只映射到可信本地纹理")
	var packet: Dictionary = _valid_packet()
	packet["statuses"][0]["icon"] = key
	_check(CoopConsumableRuntime.valid_snapshot(packet), "可信图标键符合网络格式")


func _check_status_cache() -> void:
	var hud: CoopConsumableHUD = CoopConsumableHUD.new()
	var view: StatusUI = CoopConsumableHUD.STATUS_SCENE.instantiate() as StatusUI
	view.status_icon = view.get_node("StatusIcon") as TextureRect
	view.stack_label = view.get_node("StatusIcon/StackLabel") as Label
	view.duration_label = view.get_node("DurationLabel") as Label
	var fallback: Label = Label.new()
	fallback.name = "UnknownName"
	view.add_child(fallback)
	view.setup(StatusInstance.new(StatusData.new(), null, null))
	var row: Dictionary = _valid_packet()["statuses"][0]
	hud._refresh_status_row(view, row)
	var instance: StatusInstance = view.status_instance
	var resource: StatusData = instance.status_data
	row["stacks"] = 3
	row["duration"] = 19.5
	hud._refresh_status_row(view, row)
	_check(view.status_instance == instance and instance.status_data == resource, "数字刷新不重建实例或资源")
	_check(instance.stacks == 3 and instance.remaining_duration == 19.5, "复用缓存仍更新层数与时间")
	row["name"] = "新名称"
	hud._refresh_status_row(view, row)
	_check(view.status_instance == instance and resource.status_name == "新名称", "静态签名变化复用实例并更新内容")
	view.free()
	hud.free()


func _check_skill_description() -> void:
	var hud: CoopBattleHUD = CoopBattleHUD.new()
	var entry: CoopSkillDefinition = CoopSkillCatalog.definition(&"fireball")
	var source: Resource = entry.source_data()
	var expected: String = KeywordTextFormatter.format_text_plain(str(source.get("desc")), CoopBattleHUD.KEYWORDS)
	_check(hud._skill_hint(entry).contains(expected.strip_edges()), "技能提示来自真实资源并格式化关键词")
	_check(not hud._skill_hint(entry).contains("暂不计算智力加成"), "移除HUD旧参数断言")
	hud.free()
