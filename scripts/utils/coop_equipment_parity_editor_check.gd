## 编辑器内验证交易、来源技能、原场景投掷和图标拖放；不启动主游戏或写入存档。
extends "res://scripts/utils/coop_journey_editor_check.gd"


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	_check_compile()
	var scope: Node = Node.new()
	root.add_child(scope)
	var journey: Node = (load("res://scripts/hub/coop_journey.gd") as Script).new()
	journey.set("resource_cloner", _copy_resource)
	scope.add_child(journey)
	journey.call("configure", [{"peer_id": 1, "character_id": "warrior", "name": "A"}, {"peer_id": 22, "character_id": "wizard", "name": "B"}], 3241)
	_check_single_vouchers()
	_check_vouchers(journey)
	_check_granted_skills(journey)
	_check_damage_modifier(journey)
	_check_unequip_tag_limit(journey)
	_check_merge(journey)
	await _check_projectiles()
	await _check_ice_fan()
	_check_aim()
	_check_freeze_restore()
	await _check_graphical_bag(scope, journey)
	scope.free()
	resources.clear()
	print("联机装备与技能体验检查：%d项，失败%d项。" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_compile() -> void:
	for path: String in ["coop_manifest_runtime", "coop_shared_ability_runtime", "coop_manifest_presenter", "coop_combat_controller", "coop_departure_panel"]:
		var script: GDScript = load("res://scripts/hub/" + path + ".gd") as GDScript
		_check(script != null and script.reload() == OK, "编译生产脚本：" + path)
	for path: String in ["coop_skill_card", "coop_aim_preview", "coop_consumable_hud", "coop_bag_panel", "coop_battle_hud"]:
		var script: GDScript = load("res://scripts/ui/" + path + ".gd") as GDScript
		_check(script != null and script.reload() == OK, "编译界面脚本：" + path)


func _check_vouchers(journey: Node) -> void:
	var first: RefCounted = journey.call("get_member", 1)
	var second: RefCounted = journey.call("get_member", 22)
	var voucher: Resource = _copy_resource(load("res://relics/level_1/005_兑换券.tres"))
	var transactions: RefCounted = (load("res://scripts/hub/coop_rest_transactions.gd") as Script).new()
	var policy: Script = load("res://scripts/hub/coop_relic_policy.gd")
	_check(policy.call("supports", voucher, first.get("preview")), "真实兑换券进入安全支持链")
	first.get("inventory").slots[0].item = voucher
	first.set("gold", 0)
	second.call("refresh_stock")
	var other_stock: Resource = second.get("shop").current_slot[0].item
	var other_rng: int = second.get("random").state
	first.set("free_refresh_count", 1)
	_check(transactions.call("apply", first, "sell", 0, 0) == "", "普通兑换券可以出售")
	_check(first.get("gold") == voucher.call("get_effective_sell_price") and first.get("free_refresh_count") == 1, "普通券只出售得金币，不消耗已有免费次数")
	_check(first.get("shop").current_slot[0].item != null, "普通兑换券产生真实货架")
	_check(second.get("shop").current_slot[0].item == other_stock and second.get("random").state == other_rng, "普通券不改队友货架及随机状态")
	voucher = _copy_resource(voucher)
	voucher.set("leveltip", 1)
	voucher.get("effects")[0].set("refresh_count", 2)
	first.get("inventory").slots[0].item = voucher
	var stock: Resource = first.get("shop").current_slot[0].item
	transactions.call("apply", first, "sell", 0, 0)
	_check(first.get("free_refresh_count") == 3 and second.get("free_refresh_count") == 0, "升级券读取原效果资源次数且不影响队友")
	_check(first.get("shop").current_slot[0].item == stock, "升级券出售不会立即刷新货架")
	var gold: int = first.get("gold")
	first.call("leave_rest")
	_check(first.get("free_refresh_count") == 3 and first.call("refresh_price") == 0, "免费刷新跨修整保存且价格为零")
	_check(transactions.call("apply", first, "refresh", 0, -1) == "" and first.get("free_refresh_count") == 2 and first.get("gold") == 0, "刷新仅扣一次免费次数")
	first.set("free_refresh_count", 0)
	first.set("gold", gold)


func _check_single_vouchers() -> void:
	var probe_script: GDScript = GDScript.new()
	# 仅隔离实际刷新后的场景及存档副作用；仍调用原 ShopController.refresh_for_free。
	probe_script.source_code = "extends \"res://scripts/rest_period/shop_controller.gd\"\nvar rolls: int = 0\nfunc _do_refresh_shop_slots() -> void:\n\trolls += 1\n"
	var compiled: bool = probe_script.reload() == OK
	_check(compiled, "单机商店入口可隔离编译")
	if not compiled: return
	var shop: Node = probe_script.new()
	_check(is_instance_valid(shop), "单机商店测试实例实际创建")
	if shop == null: return
	var run_stats: Resource = _single_voucher_run_stats()
	if run_stats == null:
		shop.free()
		return
	shop.set("run_stats", run_stats)
	var character: Resource = CoopLobbyRules.get_character("warrior")
	shop.set("shop", character.get("start_shop"))
	var package: Node = (load("res://scripts/package_system/package_ui.gd") as Script).new()
	package.set("run_stats", run_stats)
	var sell_target: Control = Control.new()
	shop.add_child(sell_target)
	package.set("sell_target", sell_target)
	var voucher: Resource = _copy_resource(load("res://relics/level_1/005_兑换券.tres"))
	run_stats.set("shop_free_refresh_count", 1)
	voucher.call("sell_relic", package, null, "solo_normal")
	_check(shop.get("rolls") == 1 and run_stats.get("shop_free_refresh_count") == 1, "单机背包出售普通券只调用一次原刷新")
	voucher.set("leveltip", 1)
	voucher.get("effects")[0].set("refresh_count", 2)
	voucher.call("sell_relic", package, null, "solo_upgraded")
	_check(shop.get("rolls") == 1 and run_stats.get("shop_free_refresh_count") == 3, "单机与联机执行相同的升级券规则")
	var settlement_owner: Node = Node.new()
	shop.add_child(settlement_owner)
	voucher.call("sell_relic", settlement_owner, null, "solo_settlement")
	_check(run_stats.get("shop_free_refresh_count") == 5, "单机旧出售入口仍能从父节点访问局内数据")
	package.free()
	shop.free()


func _single_voucher_run_stats() -> Resource:
	# 编辑器占位 EventBus 没有运行时信号；在实例边界只记录入口收到的次数。
	var script: GDScript = GDScript.new()
	script.source_code = "extends \"res://scripts/run/run_stats.gd\"\nfunc add_shop_free_refresh_count(amount: int = 1) -> void:\n\tshop_free_refresh_count += amount\n"
	var compiled: bool = script.reload() == OK
	_check(compiled, "单机次数入口可隔离校验")
	if not compiled: return null
	var run_stats: Resource = script.new()
	_check(run_stats != null, "单机次数测试实例实际创建")
	return run_stats


func _check_granted_skills(journey: Node) -> void:
	var first: RefCounted = journey.call("get_member", 1)
	var second: RefCounted = journey.call("get_member", 22)
	var star: Resource = _copy_resource(load("res://relics/level_2/011_极寒之星.tres"))
	var policy: Script = load("res://scripts/hub/coop_relic_policy.gd")
	_check(policy.call("supports", star, first.get("preview")), "极寒之星基础与升级效果均支持")
	var gear: Array = first.get("equipment").equip_slots
	gear[0].item = star
	first.call("refresh_preview")
	var skills: RefCounted = first.get("skill_progression")
	_check(skills.get("extra") == ["ice_piton"] and not skills.get("owned").has("ice_piton"), "额外技能不占永久技能上限")
	_check(skills.call("layout").get(5) == &"ice_piton" and second.get("skill_progression").get("extra").is_empty(), "额外技能在本人额外槽不串队友")
	gear[1].item = _copy_resource(star)
	first.call("refresh_preview")
	_check(skills.get("extra").size() == 1, "同技能多个装备来源不重复显示")
	gear[0].item = null
	first.call("refresh_preview")
	_check(skills.get("extra").size() == 1, "卸下一件不会移除另一件的技能")
	gear[1].item = null
	first.call("refresh_preview")
	_check(skills.get("extra").is_empty() and not skills.call("layout").has(5), "卸下最后来源后立即移除")
	skills.call("acquire", "active:ice_piton")
	gear[0].item = star
	first.call("refresh_preview")
	gear[0].item = null
	first.call("refresh_preview")
	_check(skills.get("owned").has("ice_piton"), "卸下装备保留永久学会的同技能")
	skills.call("configure", "warrior")


func _check_projectiles() -> void:
	var fixture: Dictionary = _fixture()
	var runtime: Node = fixture["runtime"]
	var model: CoopCombatState = fixture["model"]
	var inventory: RefCounted = runtime.get("consumables")[1]
	var stone: Resource = _copy_resource(load("res://relics/level_1/018_石头.tres"))
	var gear: Resource = (load("res://scripts/package_system/equipment.gd") as Script).new()
	var entry: Resource = (load("res://scripts/package_system/slot.gd") as Script).new()
	entry.set("item", stone)
	gear.get("equip_slots").append(entry)
	inventory.call("configure", runtime.get("players")[1], gear, true)
	_executable_gear(inventory)
	await physics_frame
	await physics_frame
	var before: float = model.enemies[0]
	var revision: int = inventory.get("revision")
	_check(inventory.call("unsupported_reason", inventory.get("equipment").equip_slots[0].item) == "", "石头支持整条使用链")
	_check_launch_rejection(runtime, inventory, revision)
	_check(runtime.call("use_consumable", 1, 0, revision, Vector2(100, 0)).get("ok", false), "石头成功发射才消耗")
	_check(inventory.get("equipment").equip_slots[0].item == null and model.enemies[0] == before, "发射时未提前结算命中")
	_check(not runtime.call("use_consumable", 1, 0, revision, Vector2(100, 0)).get("ok", false), "重复请求不多发也不重复消耗")
	runtime.call("tick_consumables", 0.1)
	_check(model.enemies[0] < before, "石头使用原伤害与真实碰撞命中敌人")
	_check(model.players[22] == runtime.get("players")[22].current_health, "伤害不作用队友")
	var packets: Array = runtime.get("manifests").call("snapshot", runtime.get("players"))
	_check(CoopManifestProfile.valid_snapshot(packets, [1, 22]), "真实飞行快照合法")
	var bad: Array = packets.duplicate(true)
	if not bad.is_empty():
		bad[0]["owner"] = 666
		_check(not CoopManifestProfile.valid_snapshot(bad, [1, 22]), "伪造来源被拒绝")
	await _check_snow(fixture, inventory, gear)
	model.close_execution()
	fixture["viewport"].free()


func _check_snow(fixture: Dictionary, inventory: RefCounted, gear: Resource) -> void:
	var runtime: Node = fixture["runtime"]
	var model: CoopCombatState = fixture["model"]
	runtime.get("manifests").get("rows").clear()
	gear.get("equip_slots")[0].item = _copy_resource(load("res://relics/level_1/010_雪球.tres"))
	inventory.call("configure", runtime.get("players")[1], gear, true)
	_executable_gear(inventory)
	model.enemies[0] = 100.0
	runtime.call("synchronize")
	await physics_frame
	await physics_frame
	var before: float = model.enemies[0]
	_check(runtime.call("use_consumable", 1, 0, inventory.get("revision"), Vector2(1000, 0)).get("ok", false), "雪球可以远点投掷")
	var manifest: RefCounted = runtime.get("manifests")
	var row: Dictionary = manifest.get("rows").values()[0]
	_check((row["target"] as Vector2).is_equal_approx(Vector2(120, 0)), "房主按原Manifest最大距离限制落点")
	# 编辑器下移动CharacterBody不推进其物理同步；保留原出生点另测真实落地碰撞。
	manifest.get("rows").clear()
	inventory.call("configure", runtime.get("players")[1], gear, true)
	_executable_gear(inventory)
	_check(runtime.call("use_consumable", 1, 0, inventory.get("revision"), Vector2(20, 0)).get("ok", false), "雪球朝真实目标落点发射")
	runtime.call("tick_consumables", 0.44)
	_check(model.enemies[0] == before, "雪球未落地不造成伤害")
	runtime.call("tick_consumables", 0.02)
	_check(model.enemies[0] < before, "雪球落地后才结算范围伤害")
	_check(runtime.get("targets")[0].status_controller.statuses.has(&"frost_slow"), "雪球命中附加原减速状态")
	model.close_execution()
	runtime.call("tick_consumables", 0.01)
	_check(manifest.get("rows").is_empty(), "战斗取消清理未完成实体")


func _check_ice_fan() -> void:
	var fixture: Dictionary = _fixture()
	var runtime: Node = fixture["runtime"]
	var model: CoopCombatState = fixture["model"]
	var definition: CoopSkillDefinition = CoopSkillCatalog.definition(&"ice_piton")
	definition.cached_source = _executable_value(definition.source_data())
	model.skills.loadouts[1][5] = &"ice_piton"
	model.skills.times(5)[1] = 0.0
	model.skills.serials(5)[1] = -1
	_check(model.request_action(1, 5, 1, Vector2.DOWN, Vector2.ZERO), "装备额外槽运行原冰锥组件树")
	var rows: Dictionary = runtime.get("manifests").get("rows")
	_check(rows.size() == 5, "原扇形组件产生五根冰锥")
	if rows.size() == 5:
		_check((rows.values()[2]["direction"] as Vector2).is_equal_approx(Vector2.DOWN), "发射方向来自玩家输入而非房主鼠标")
		# 此用例只测发射和存活；清空状态资源，避免幸运补正仍触发编辑器无法播放的特效。
		for row: Dictionary in rows.values(): row["profile"]["on_hit_status"] = null
	await process_frame
	runtime.call("tick_consumables", 0.01)
	_check(rows.size() == 5, "原技能完成释放后飞行实体继续存在")
	model.close_execution()
	fixture["viewport"].free()


func _executable_gear(inventory: RefCounted) -> void:
	for entry: Resource in inventory.get("equipment").equip_slots:
		if entry.item != null: entry.item = _executable_value(entry.item)


func _check_launch_rejection(runtime: Node, inventory: RefCounted, revision: int) -> void:
	var rows: Dictionary = runtime.get("manifests").get("rows")
	for index: int in range(64): rows[index] = {}
	var result: Dictionary = runtime.call("use_consumable", 1, 0, revision, Vector2(100, 0))
	_check(not result.get("ok", true), "实体容量不足时拒绝生成")
	var item: Resource = inventory.get("equipment").equip_slots[0].item
	_check(item != null and inventory.get("revision") == revision, "生成失败不消耗物品或推进版本")
	_check(inventory.get("cooldowns").get_remaining(item) == 0.0, "生成失败不产生冷却")
	rows.clear()


func _check_damage_modifier(journey: Node) -> void:
	var member: RefCounted = journey.call("get_member", 1)
	var item: Resource = _copy_resource(load("res://relics/level_2/011_极寒之星.tres"))
	item.set("leveltip", 1)
	member.get("equipment").equip_slots[0].item = item
	member.call("refresh_preview")
	member.call("refresh_preview")
	var modifiers: Dictionary = member.get("preview").stats_controller.outgoing_damage_bonus_modifiers
	_check(modifiers.size() == 1, "重复装备快照不重复叠加出伤修饰器")
	member.get("equipment").equip_slots[0].item = null
	member.call("refresh_preview")
	_check(modifiers.is_empty(), "卸下装备清除原来源出伤修饰器")


func _check_unequip_tag_limit(journey: Node) -> void:
	var member: RefCounted = journey.call("get_member", 1)
	var bag: Array = member.get("inventory").slots
	var saved_first: Resource = bag[0].item
	var saved_second: Resource = bag[1].item
	var limits: Array = bag[0].limit_tag.duplicate()
	var item: Resource = _copy_resource(load("res://relics/level_2/011_极寒之星.tres"))
	bag[0].item = null
	bag[1].item = null
	bag[0].limit_tag.append(item.tags[0].tag_name)
	member.get("equipment").equip_slots[0].item = item
	var transactions: RefCounted = (load("res://scripts/hub/coop_rest_transactions.gd") as Script).new()
	_check(transactions.call("apply", member, "unequip", 0, -1) == "", "卸装找到可接收的背包格")
	_check(bag[0].item == null and bag[1].item == item, "卸装跳过禁止装备标签的空格")
	bag[0].limit_tag.assign(limits)
	bag[0].item = saved_first
	bag[1].item = saved_second


func _check_fixed_choices(member: RefCounted) -> void:
	var underlying: Array = member.get("shop").current_slot
	var original: Resource = underlying[0].item
	var visible: Array = member.call("visible_stock")
	for index: int in range(3):
		_check(visible[index].item == member.get("free_choices")[0]["items"][index], "三选一连续占用前三个货架格")
	_check(underlying[0].item == original, "奖励展示不改写底层普通商品")
	super._check_fixed_choices(member)


func _check_freeze_restore() -> void:
	var fixture: Dictionary = _fixture()
	var actor: Node = fixture["target"]
	var sprite: AnimatedSprite2D = AnimatedSprite2D.new()
	sprite.speed_scale = 1.25
	sprite.self_modulate = Color(0.9, 0.8, 0.7)
	actor.set("animated_sprite", sprite)
	var presenter: Node = (load("res://scripts/hub/coop_enemy_feedback_presenter.gd") as Script).new()
	presenter.set("proxy", actor)
	presenter.set("sprite", sprite)
	actor.call("_pause_animation_from_source", "test_freeze")
	presenter.call("_refresh_freeze")
	_check(sprite.speed_scale == 0.0, "房主冰冻期间维持原生动画暂停")
	actor.call("_resume_animation_from_source", "test_freeze")
	presenter.call("_refresh_freeze")
	_check(sprite.speed_scale == 1.25, "房主解冻不被表现器重新置零")
	presenter.set("owns_proxy", true)
	presenter.set("remote_frozen", true)
	presenter.call("_refresh_freeze")
	_check(sprite.speed_scale == 0.0, "客户端冻结快照只暂停表现")
	presenter.set("remote_frozen", false)
	presenter.call("_refresh_freeze")
	_check(sprite.speed_scale == 1.25 and sprite.self_modulate == Color(0.9, 0.8, 0.7), "客户端解冻恢复原速和原色")
	actor.set("animated_sprite", null)
	presenter.free()
	sprite.free()
	fixture["model"].close_execution()
	fixture["viewport"].free()


func _check_aim() -> void:
	var script: Script = load("res://scripts/ui/coop_aim_preview.gd")
	var preview: Node2D = script.new()
	var item: Resource = _copy_resource(load("res://relics/level_1/010_雪球.tres"))
	preview.call("configure_consumable", item.get("effects")[0])
	preview.set("aim", Vector2(1000, 0))
	_check((preview.call("target_offset") as Vector2).is_equal_approx(Vector2(120, 0)), "小圆UI和实际最大投掷距离一致")
	preview.free()


func _check_graphical_bag(scope: Node, journey: Node) -> void:
	var script: Script = load("res://scripts/ui/coop_bag_panel.gd")
	var bag: Control = script.new()
	var session: Node = (load("res://scripts/hub/coop_lobby_session.gd") as Script).new()
	scope.add_child(session)
	bag.set("session", session)
	bag.set("catalog_provider", func() -> Array: return [])
	bag.set("keyword_database", _executable_value(load("res://custom_resource/default_keyword_database.tres")))
	scope.add_child(bag)
	bag.show()
	var member: RefCounted = journey.call("get_member", 1)
	var skills: RefCounted = member.get("skill_progression")
	skills.call("acquire", "active:ice_piton")
	var packet: Dictionary = journey.call("bag_for", 1, false)
	packet["message"] = ""
	bag.call("refresh", packet)
	await process_frame
	var row: Control = bag.get("skill_list").get_child(1)
	_check(row.get_child_count() == 4, "携带区有四个图标位置")
	var card: Control = row.get_child(0)
	_check(card.has_method("_get_drag_data") and not card.tooltip_text.is_empty(), "图形技能图标有拖放和格式化描述")
	var own: Array = skills.get("owned")
	_check(journey.call("edit_bag", 1, member.get("version"), "skill_move", own.find("ice_piton"), 0) == "", "房主接收图标位置交换")
	_check(skills.get("equipped")[0] == "ice_piton", "携带顺序真正影响下关技能槽")
	packet["locked"] = true
	bag.call("refresh", packet)
	card = bag.get("skill_list").get_child(1).get_child(0)
	_check(card.call("_get_drag_data", Vector2.ZERO) == null, "战斗锁定时无法拖出技能")
	_check(not card.call("_can_drop_data", Vector2.ZERO, {"kind": "coop_skill", "owner": bag.get_instance_id(), "index": 0}), "战斗锁定时无法交换技能")
