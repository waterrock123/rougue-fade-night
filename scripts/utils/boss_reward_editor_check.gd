extends SceneTree

var checks: int = 0
var failures: int = 0
var rules: GDScript


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	if not Engine.is_editor_hint():
		quit(1)
		return
	await create_timer(2.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning():
		await process_frame
	rules = load("res://scripts/run/boss_reward_progress.gd") as GDScript
	if rules == null or not rules.can_instantiate():
		printerr("Boss 奖励规则无法加载")
		quit(1)
		return
	_check_options_and_save()
	_check_all_choices()
	_check_gloves_full_bag()
	_check_shop_bonus()
	_check_forced_test_options()
	_check_test_save_isolation()
	_check_test_floor_entry()
	_check_reward_history()
	_check_floor_feedback_scene()
	print("Boss 奖励编辑器检查：%d 项，失败 %d 项；未启动游戏或访问真实存档。" % [checks, failures])
	quit(1 if failures > 0 or checks < 40 else 0)


func _check_forced_test_options() -> void:
	for key: String in rules.get_script_constant_map()["REWARDS"]:
		var rng := RandomNumberGenerator.new()
		rng.seed = 654321
		var progress: RefCounted = rules.new()
		var build: Resource = _build()
		_check(progress.prepare_floor(0, build.player_inventory, rng, key), "指定奖励建立 Boss 结算：" + key)
		var seen: Dictionary = {}
		for option: String in progress.options:
			seen[option] = true
		_check(seen.size() == 5 and seen.has(key), "只保证指定奖励出现，不自动领奖：" + key)
		var restored: RefCounted = rules.new()
		restored.restore(JSON.parse_string(JSON.stringify(progress.get_save_data())))
		_check(restored.options == progress.options and restored.has_pending_choice(0), "测试续档保留指定选项和未领取状态：" + key)


func _check_test_save_isolation() -> void:
	var suffix: String = str(Time.get_ticks_usec())
	var formal_path: String = "user://boss_slot_%s_formal.json" % suffix
	var test_path: String = "user://boss_slot_%s_test.json" % suffix
	var source: String = "@tool\nextends RefCounted\nconst SAVE_PATH = %s\nconst BOSS_REWARD_TEST_SAVE_PATH = %s\nvar _cached_save_data: Dictionary = {}\n" % [var_to_str(formal_path), var_to_str(test_path)]
	for method: String in ["_run_save_path", "has_continue_save", "delete_save", "_write_save_data", "load_save_data", "save_debug_battle_map_override"]:
		source += _method_source("res://scripts/autoload/save_manager.gd", method)
	var fixture := GDScript.new()
	fixture.source_code = source
	if fixture.reload() != OK:
		_check(false, "独立存档路由可校验")
		return
	var manager: RefCounted = fixture.new()
	_check(manager.call("_write_save_data", {"gold": 37}), "正式存档沿用原路径")
	_check(manager.call("_write_save_data", {"boss_reward_test": true, "gold": 10}, true), "测试存档写入另一文件")
	_check(not manager.call("_write_save_data", {"boss_reward_test": true}), "阻止将测试存档误写到正式槽")
	_check(manager.call("load_save_data")["gold"] == 37 and manager.call("load_save_data", true)["gold"] == 10, "读取分别走各自的存档槽")
	_check(manager.call("save_debug_battle_map_override", "test_map.tscn", true), "测试地图覆盖也使用测试槽")
	_check(not manager.call("load_save_data").has("debug_next_battle_map_template_path"), "正式档没有被追加测试地图覆盖")
	manager.call("delete_save", true)
	_check(manager.call("has_continue_save") and not manager.call("has_continue_save", true), "删除测试档不删除正式档")
	manager.call("delete_save")


func _check_test_floor_entry() -> void:
	var source: String = "@tool\nextends RefCounted\nvar boss_reward_test = true\nvar map\nvar current_room\nvar boss_finished = false\nfunc _get_runtime_stats_controller():\n\treturn null\nfunc _on_boss_battle_won():\n\tboss_finished = true\n"
	source += _method_source("res://scripts/run/run.gd", "_begin_boss_reward_test").replace("var stats: StatsController", "var stats: Variant").replace("run_stats.player_build.current_energy", "0.0")
	var fixture := GDScript.new()
	fixture.source_code = source
	if fixture.reload() != OK:
		_check(false, "测试入口使用正式 Boss 胜利方法")
		return
	var room: Resource = load("res://scripts/map/room.gd").new()
	var boss_type: int = room.get_script().get_script_constant_map()["Type"]["BOSS"]
	room.set("type", boss_type)
	room.set("row", 5)
	var model: RefCounted = fixture.new()
	model.set("map", {"map_data": [[room]], "last_room": null, "floors_climbed": 0})
	_check(model.call("_begin_boss_reward_test") and model.get("boss_finished"), "定位 Boss 房间后转交正式胜利流程")
	_check(room.get("selected") and model.get("current_room") == room and model.get("map")["floors_climbed"] == 6, "对齐房间及层内进度，修整结束可继续换层")


func _method_source(path: String, method: String) -> String:
	var source: String = FileAccess.get_file_as_string(path)
	var start: int = source.find("func " + method + "(")
	var end: int = source.find("\nfunc ", start + 1)
	return source.substr(start, end - start if end >= 0 else -1).strip_edges() + "\n\n"


func _check_reward_history() -> void:
	var rng := RandomNumberGenerator.new()
	var build: Resource = _build()
	var progress: RefCounted = rules.new()
	_check(progress.prepare_floor(0, build.player_inventory, rng, "gem") and progress.claimed_choices.is_empty(), "生成待选项不等于领取")
	_check(not progress.apply_choice("gem", build, null, rng).has("error"), "可以领取远古宝石")
	var restored: RefCounted = rules.new()
	var snapshot: Dictionary = JSON.parse_string(JSON.stringify(progress.get_save_data()))
	restored.restore(snapshot)
	_check(restored.claimed_choices == {"0": {"key": "gem"}}, "可回看实际领取的楼层与奖励，续档保留")
	snapshot.erase("claimed_choices")
	restored.restore(snapshot)
	_check(restored.claimed_choices == {"0": {"key": "gem"}}, "能确定来源的旧奖励兼容显示")
	snapshot["extra_battle_refreshes"] = 0
	restored.restore(snapshot)
	_check(restored.claimed_choices.is_empty(), "旧存档无法判定奖励时不编造记录")
	restored.restore({"settled_floors": [0], "pending_floor": 0, "options": ["gem"], "claimed_choices": {"0": {"key": "gem"}}})
	_check(restored.claimed_choices.is_empty() and restored.has_pending_choice(0), "仍待领取的楼层不显示伪造收据")


func _check_floor_feedback_scene() -> void:
	var packed := load("res://scenes/ui/run_floor_feedback.tscn") as PackedScene
	if packed == null:
		_check(false, "楼层反馈场景可加载")
		return
	var view := packed.instantiate() as Control
	var banner: PanelContainer = view.get_node("%FloorBanner") as PanelContainer
	var history: ScrollContainer = view.get_node("%HistoryScroll") as ScrollContainer
	_check(not banner.visible and banner.mouse_filter == Control.MOUSE_FILTER_IGNORE and view.mouse_filter == Control.MOUSE_FILTER_IGNORE, "换层提示默认隐藏、不拦截选房")
	_check(history.is_ancestor_of(view.get_node("%HistoryList")), "长奖励记录可以滚动回看")
	view.free()
	var run_source: String = "res://scripts/run/run.gd"
	_check(_method_source(run_source, "_advance_floor_after_boss").contains(".announce_floor(") and not _method_source(run_source, "_restore_saved_flow_view").contains(".announce_floor("), "提示由真实换层触发，读档不重播")


func _check_options_and_save() -> void:
	var build: Resource = _build()
	var progress: RefCounted = rules.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 654321
	_check(progress.prepare_floor(0, build.player_inventory, rng), "首次击败楼层 Boss")
	_check(_unlocked(build.player_inventory) == 4, "固定奖励解锁三个背包格")
	_check(progress.options.size() == 5, "抽取五个选项")
	var seen: Dictionary = {}
	for key: String in progress.options:
		seen[key] = true
		var card: Resource = rules.make_card(key)
		_check(card.id == StringName(key) and not card.title.is_empty() and card.icon != null, "选项卡有对应信息和图标")
	_check(seen.size() == 5, "选项不重复")
	var restored: RefCounted = rules.new()
	restored.restore(JSON.parse_string(JSON.stringify(progress.get_save_data())))
	_check(restored.options == progress.options and restored.has_pending_choice(0), "续档保持原选项及顺序")
	_check(not restored.prepare_floor(0, build.player_inventory, rng) and _unlocked(build.player_inventory) == 4, "续档不会再次解锁")
	var unauthorised: String = ""
	for key: String in rules.get_script_constant_map()["REWARDS"]:
		if not restored.options.has(key):
			unauthorised = key
			break
	_check(restored.apply_choice(unauthorised, build, null, rng).has("error") and restored.has_pending_choice(0), "拒绝不在牌面上的奖励")


func _check_all_choices() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 654321
	var constants: Dictionary = rules.get_script_constant_map()
	var character: Resource = load(constants["CHARACTER_PATHS"][0])
	for key: String in constants["REWARDS"]:
		var build: Resource = _build()
		var starting_skill: Resource = load("res://scripts/skill/skill_entry.gd").new()
		build.owned_active_skills.append(starting_skill)
		var before: Dictionary = {}
		for stat: String in PrimaryStatRewardRules.KEYS:
			before[stat] = build.player_stats.get(stat)
		var progress: RefCounted = _one_choice(key)
		var result: Dictionary = progress.apply_choice(key, build, character, rng)
		_check(not result.has("error"), "可领取奖励：" + key)
		_check(progress.apply_choice(key, build, character, rng).has("error"), "不能重复领取：" + key)
		match key:
			"gem":
				_check(progress.extra_battle_refreshes == 1 and progress.battle_refreshes_remaining == 0, "远古宝石只补以后每场的刷新额度")
			"bag":
				_check(_unlocked(build.player_inventory) == 7, "超大背包额外解锁六格")
			"hand":
				_check(build.player_equipment.equip_slots.size() == 8, "第三只手增加一个装备位")
			"gloves":
				_check(build.player_equipment.equip_slots.size() == 5 and progress.extra_rest_refreshes == 5, "置换手套扣两个装备位、每期多五次刷新")
			"gold":
				_check(progress.pending_rest_gold == 10, "一大袋钱给下一次修整期排入十金币")
			"pill":
				for stat: String in before:
					_check(build.player_stats.get(stat) == before[stat] + 2, "仙丹提高本局基础属性：" + stat)
			"deer":
				_check(progress.ignore_route_connections, "长腿鹿打开同列选路规则")
			"double":
				var next_character: Resource = result.get("character") as Resource
				_check(next_character != null and next_character.id != character.id, "替身灵切换到另一名角色")
				_check(build.owned_active_skills[0] == starting_skill and build.player_stats.strength == before["strength"], "替身灵保留当前构筑")


func _check_gloves_full_bag() -> void:
	var build: Resource = _build()
	var relic_script: GDScript = load("res://custom_resource/relic.gd") as GDScript
	var first: Resource = relic_script.new()
	var second: Resource = relic_script.new()
	build.player_equipment.equip_slots[5].item = first
	build.player_equipment.equip_slots[6].item = second
	var progress: RefCounted = _one_choice("gloves")
	var rng := RandomNumberGenerator.new()
	_check(progress.apply_choice("gloves", build, null, rng).has("error"), "可用格不足时拒绝失去装备栏位")
	_check(build.player_equipment.equip_slots.size() == 7 and build.player_equipment.equip_slots[6].item == second, "失败不移动或删除任何装备")
	rules.unlock_bag(build.player_inventory, 1)
	_check(not progress.apply_choice("gloves", build, null, rng).has("error"), "出让栏位前可整理背包再选")
	_check(build.player_inventory.slots[0].item == first and build.player_inventory.slots[1].item == second, "原装备按顺序移入永久背包格")


func _check_shop_bonus() -> void:
	var source := FileAccess.get_file_as_string("res://scripts/run/run_stats.gd")
	var fixture := GDScript.new()
	fixture.source_code = source.replace("class_name RunStats", "@tool").replace("if EventBus != null:", "if not Engine.is_editor_hint() and EventBus != null:")
	if fixture.reload() != OK:
		_check(false, "修整期规则可单独校验")
		return
	var stats: Resource = fixture.new()
	var progress: RefCounted = stats.get("boss_rewards")
	progress.extra_rest_refreshes = 5
	progress.pending_rest_gold = 10
	stats.set("shop_free_refresh_count", 2)
	stats.call("begin_rest_period")
	_check(stats.call("get_shop_free_refresh_count") == 7, "本期免费刷新与可储存刷新分别累计")
	_check(stats.call("spend_shop_free_refresh_count") and progress.rest_refreshes_remaining == 4 and stats.get("shop_free_refresh_count") == 2, "优先消耗即将过期的刷新机会")
	_check(stats.call("grant_rest_period_gold") == 16 and progress.pending_rest_gold == 0, "十金币只奖励一次")
	stats.call("begin_rest_period")
	_check(stats.call("get_shop_free_refresh_count") == 7, "下一期手套刷新不叠加")
	_check(stats.call("grant_rest_period_gold") == 7, "后续修整期不再发额外金币")


func _build() -> Resource:
	var build: Resource = load("res://custom_resource/player_bulid.gd").new()
	build.player_stats = load("res://custom_resource/stats_data.gd").new()
	build.player_inventory = load("res://scripts/package_system/inventory.gd").new()
	build.player_equipment = load("res://scripts/package_system/equipment.gd").new()
	var slot_script: GDScript = load("res://scripts/package_system/slot.gd") as GDScript
	for index: int in range(18):
		var slot: Resource = slot_script.new()
		slot.is_locked = index > 0
		build.player_inventory.slots.append(slot)
	for index: int in range(7):
		build.player_equipment.equip_slots.append(slot_script.new())
	return build


func _one_choice(key: String) -> RefCounted:
	var progress: RefCounted = rules.new()
	progress.pending_floor = 0
	progress.options.append(key)
	return progress


func _unlocked(inventory: Resource) -> int:
	var result: int = 0
	for slot: Resource in inventory.slots:
		if not slot.is_locked:
			result += 1
	return result


func _check(passed: bool, message: String) -> void:
	checks += 1
	if not passed:
		failures += 1
		printerr("[失败] " + message)
