## 原生布局与房主原子交换回归；不启动主游戏，不写入单人存档。
extends "res://scripts/utils/coop_route_editor_check.gd"


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	_check_scripts()
	var scope: Node = Node.new()
	root.add_child(scope)
	var session: Node = (load("res://scripts/hub/coop_lobby_session.gd") as Script).new()
	scope.add_child(session)
	session.set("mode", CoopLobbySession.Mode.HOSTING)
	for id: int in [1, 22]:
		session.get("state").add_player(id, str(id), "warrior")
		session.get("state").set_ready(id, true)
	session.get("departure").begin(session.get("state"), 76543, 0)
	session.get("departure").phase = CoopDepartureState.Phase.ROUTE
	var journey: Node = (load("res://scripts/hub/coop_journey.gd") as Script).new()
	session.add_child(journey)
	session.set("journey", journey)
	journey.set("resource_cloner", _copy_resource)
	_check(journey.call("configure", session.get("departure").payload["players"], 76543), "创建双人私有资料")
	_check_atomic_moves(session, journey)
	await _check_native_layout(scope, session)
	_check(checks >= 34, "事务与布局专项均完整执行，不能将脚本中断视作通过")
	scope.free()
	resources.clear()
	print("联机原生背包布局与交换检查：%d项，失败%d项。" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _request_move(session: Node, member: RefCounted, operation: String, index: int, other: int) -> bool:
	return session.call("_accept_bag_action", 1, session.get("departure").ticket, operation, index, member.get("version"), other)


func _check_atomic_moves(session: Node, journey: Node) -> void:
	var member: RefCounted = journey.call("get_member", 1)
	var peer: RefCounted = journey.call("get_member", 22)
	member.call("refresh_stock")
	var item: Resource
	for slot: Resource in member.get("shop").current_slot:
		if slot.item != null and not slot.item.is_consumable: item = slot.item; break
	_check(item != null, "有可穿戴的审核装备")
	if item == null: return
	var bag: Array = member.get("inventory").slots
	var gear: Array = member.get("equipment").equip_slots
	for slot: Resource in gear: slot.item = null
	for index: int in range(4): bag[index].is_locked = false; bag[index].item = null
	var first: Resource = _copy_resource(item)
	var second: Resource = _copy_resource(item)
	bag[0].item = first
	bag[1].item = second
	var peer_version: int = peer.get("version")
	var version: int = member.get("version")
	_check(_request_move(session, member, "bag_swap", 0, 1) and bag[0].item == second and bag[1].item == first, "背包格原子交换")
	_check(not session.call("_accept_bag_action", 1, 1, "bag_swap", 0, version, 1), "旧版本拖放不能重复提交")
	_check(_request_move(session, member, "equip", 1, 0) and gear[0].item == first and bag[1].item == null, "拖放穿戴到指定格")
	_check(_request_move(session, member, "equipment_swap", 0, 1) and gear[1].item == first, "装备栏内移动")
	_check(_request_move(session, member, "unequip_to", 1, 2) and bag[2].item == first and gear[1].item == null, "卸装到指定普通背包格")
	bag[3].is_locked = true
	version = member.get("version")
	_check(not _request_move(session, member, "bag_swap", 2, 3) and bag[2].item == first and member.get("version") == version, "拒绝向锁格放入且不改物品和版本")
	bag[3].item = second
	bag[0].item = null
	_check(_request_move(session, member, "bag_swap", 3, 0) and bag[0].item == second and bag[3].item == null, "锁格溢出装备可移到普通空格")
	bag[3].item = first
	bag[2].item = null
	_check(not _request_move(session, member, "bag_swap", 3, 0), "锁格来源不能通过交换接收另一件装备")
	_check(not _request_move(session, member, "bag_swap", -1, 0), "非法来源下标安全拒绝")
	_check(peer.get("version") == peer_version, "本人整理不改变队友资料")
	session.get("departure").phase = CoopDepartureState.Phase.ACTIVE
	_check(not _request_move(session, member, "bag_swap", 0, 1), "战斗阶段房主拒绝整理")
	session.get("departure").phase = CoopDepartureState.Phase.ROUTE
	_check_reverse_swap(session, member, first, second)


func _check_reverse_swap(session: Node, member: RefCounted, first: Resource, second: Resource) -> void:
	var bag: Array = member.get("inventory").slots
	var gear: Array = member.get("equipment").equip_slots
	for slot: Resource in gear: slot.item = null
	for index: int in range(3): bag[index].item = null
	gear[0].item = first
	bag[1].item = second
	_check(_request_move(session, member, "unequip_to", 0, 1) and gear[0].item == second and bag[1].item == first, "指定卸装遇到已有物品时通过原穿戴校验交换")
	var version: int = member.get("version")
	_check(not _request_move(session, member, "unequip_to", 0, 3) and member.get("version") == version, "卸装同样不能主动放入锁格")
	var tag: Resource = (load("res://custom_resource/tag.gd") as Script).new()
	tag.set("tag_name", "lookup_test_blocked")
	first.tags.append(tag)
	bag[0].limit_tag.assign(["lookup_test_blocked"])
	_check(not _request_move(session, member, "bag_swap", 1, 0) and bag[1].item == first, "普通背包交换保留标签限制")
	bag[0].limit_tag.clear()
	_check(_request_move(session, member, "equip", 1, 1) and _request_move(session, member, "equipment_swap", 0, 1) and gear[0].item == first and gear[1].item == second, "两个已穿戴装备可以原子交换位置")


func _check_native_layout(scope: Node, session: Node) -> void:
	var parent: Control = Control.new()
	parent.size = Vector2(1920, 1080)
	scope.add_child(parent)
	var panel: Control = (load("res://scripts/ui/coop_bag_panel.gd") as Script).new()
	panel.set("session", session)
	panel.set("catalog_provider", func() -> Array: return [])
	panel.set("keyword_database", _executable_value(load("res://custom_resource/default_keyword_database.tres")))
	parent.add_child(panel)
	panel.call("open")
	await process_frame
	await process_frame
	_check(panel.get("equipment") is HBoxContainer and panel.get("grid").columns == 7, "保留原装备行与七列背包容器")
	var bag_rect: Rect2 = panel.get("visual").get_global_rect()
	var stats_rect: Rect2 = panel.get("attributes").get_global_rect()
	var skill_rect: Rect2 = panel.get("skills_visual").get_global_rect()
	_check(stats_rect.end.x < bag_rect.position.x and bag_rect.end.x < skill_rect.position.x, "属性、背包和技能保持分栏")
	_check(bag_rect.end.y <= 750, "背包不占满商店下方区域")
	var snapshot: Dictionary = session.get("bag_snapshot").duplicate(true)
	snapshot["can_sell"] = true
	panel.call("refresh", snapshot)
	_check(not panel.get("blocker").visible and panel.mouse_filter == Control.MOUSE_FILTER_IGNORE, "修整期取消全屏遮罩并允许点击外部商店")
	var card: Control = panel.get("grid").get_child(0)
	var payload: Dictionary = {"kind": "coop_item", "owner": panel.get_instance_id(), "version": snapshot["version"], "location": "equipment", "index": 0}
	_check(card.call("_can_drop_data", Vector2.ZERO, payload), "本人当前版本拖放可被接受")
	payload["owner"] = -1
	_check(not card.call("_can_drop_data", Vector2.ZERO, payload), "拒绝其他背包界面的拖放")
	payload["owner"] = panel.get_instance_id()
	payload["version"] -= 1
	_check(not card.call("_can_drop_data", Vector2.ZERO, payload), "界面也拒绝过期拖放")
	snapshot["locked"] = true
	panel.call("refresh", snapshot)
	card = panel.get("grid").get_child(0)
	payload["version"] = snapshot["version"]
	_check(not card.call("_can_drop_data", Vector2.ZERO, payload), "只读或准备期间界面也禁止拖放")
	for dimensions: Vector2 in [Vector2(1920, 1080), Vector2(1280, 720)]:
		parent.size = dimensions
		await process_frame
		await process_frame
		_check(Rect2(Vector2.ZERO, dimensions).encloses(panel.get("visual").get_global_rect()), "背包比例适配：%s" % dimensions)
	parent.free()
