## 加载界面保留在大厅的独立视口内，不切换根场景，因此全局联机会话与退出入口始终存在。
class_name CoopDeparturePanel
extends Control

var session: CoopLobbySession
var batch: int = 0
var loading: bool = false
var map_ready: bool = false
var input_elapsed: float = 0.0
var last_input: Vector2 = Vector2.INF
var attack_elapsed: float = 0.0
var local_loadout: Dictionary = CoopSkillCatalog.default_loadout()
var preview: CoopAimPreview
var aiming_slot: int = -1
var hud_aiming: bool = false
var intermission: CoopIntermissionPanel
var rescue_elapsed: float = 0.0
var rescue_held: bool = false
var map_path: String = CoopDepartureState.MAP_PATH
var bag: CoopBagPanel
var bag_button: Button
var consumable_aim_slot: int = -1
var consumable_aim_revision: int = -1
var consumable_pointer: bool = false
var audio_listener: AudioListener2D
const INTERMISSION_SCENE: PackedScene = preload("res://scenes/hub/coop_intermission_panel.tscn")
@onready var status: Label = %LoadingStatus
@onready var details: Label = %MapDetails
@onready var return_button: Button = %ReturnButton
@onready var viewport: SubViewport = %TestViewport
@onready var world: CoopDepartureWorld = %TestWorld
@onready var hud: CoopBattleHUD = %BattleHUD


func _ready() -> void:
	# 全局音效播放器位于主视口；监听位置需跟随独立战斗视口中的本地角色。
	audio_listener = AudioListener2D.new()
	add_child(audio_listener)
	audio_listener.make_current()
	AudioController.play_bg_music("battle")
	viewport.world_2d = World2D.new()
	world.bind_session(session)
	session.departure_changed.connect(refresh)
	return_button.pressed.connect(_return)
	batch = session.departure.ticket
	map_path = str(CoopRouteState.MAPS.get(session.departure.payload.get("map_id"), CoopDepartureState.MAP_PATH))
	local_loadout = CoopSkillCatalog.member_loadouts(session.departure.payload["players"])[session.local_peer_id()]
	details.text = "共斗第 %d 关 · 种子 %s\n支持2至4人，各自领奖、购物和调整技能。全员结束修整后共同返回路线图。当前仅开放已适配内容，不写单人存档。" % [int(session.departure.payload.get("round", 1)), str(session.departure.payload["seed"])]
	details.text += "\n当前楼层：" + CoopCampaignRules.floor_name(session.departure.payload.get("floor_index", 0))
	hud.bind_battle(world, session, details.text)
	hud.consumable_requested.connect(_consumable_requested)
	hud.consumables.aim_requested.connect(_aim_consumable)
	hud.skill_requested.connect(_hud_skill)
	_bind_item_catalog()
	_setup_bag()
	_begin_loading.call_deferred()
	refresh()


func _begin_loading() -> void:
	if not is_inside_tree() or session.departure.phase != CoopDepartureState.Phase.LOADING:
		return
	# 返回后立即重试可复用上一轮尚未结束的只读加载，不重复申请相同路径。
	var existing: ResourceLoader.ThreadLoadStatus = ResourceLoader.load_threaded_get_status(map_path)
	if existing in [ResourceLoader.THREAD_LOAD_IN_PROGRESS, ResourceLoader.THREAD_LOAD_LOADED]:
		loading = true
		return
	var error: Error = ResourceLoader.load_threaded_request(map_path, "PackedScene")
	loading = error == OK
	if not loading:
		session.report_map_loaded(batch, false)
	refresh()


func _setup_bag() -> void:
	bag_button = CoopSceneVisual.extract("res://scenes/run/run.tscn", ^"TopBar/PackageButton") as Button
	bag_button.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bag_button)
	bag_button.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	bag_button.offset_left = -511
	bag_button.offset_right = -327
	bag_button.offset_top = 40
	bag_button.offset_bottom = 115
	bag = CoopBagPanel.new()
	bag.session = session
	add_child(bag)
	bag_button.pressed.connect(func() -> void:
		_cancel_preview()
		session.request_rescue(false)
		bag.open()
		move_child(bag, get_child_count() - 1))


func _process(_delta: float) -> void:
	var avatar: Node2D = world.avatars.get(session.local_peer_id()) as Node2D
	if is_instance_valid(avatar): audio_listener.global_position = avatar.global_position
	if map_ready and world.combat != null:
		hud.refresh_consumables(world.combat.consumable_rows.get(session.local_peer_id(), {}))
	if not loading:
		return
	var state: ResourceLoader.ThreadLoadStatus = ResourceLoader.load_threaded_get_status(map_path)
	if state == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		return
	loading = false
	if state != ResourceLoader.THREAD_LOAD_LOADED:
		session.report_map_loaded(batch, false)
		return
	var map_scene: PackedScene = ResourceLoader.load_threaded_get(map_path) as PackedScene
	if map_scene == null or not world.build_map(map_scene, session.departure.payload["players"], session.local_peer_id()):
		session.report_map_loaded(batch, false)
		return
	# 角色、相机和地图进入树后再回执，不能把收到出发消息等同于地图加载完成。
	await get_tree().physics_frame
	await get_tree().process_frame
	if not is_inside_tree() or session.departure.ticket != batch or session.departure.phase != CoopDepartureState.Phase.LOADING:
		return
	if not world.finish_loading():
		session.report_map_loaded(batch, false)
		return
	map_ready = true
	session.report_map_loaded(batch, true)
	refresh()


func refresh() -> void:
	var active: bool = session.departure.phase == CoopDepartureState.Phase.ACTIVE
	var resting: bool = session.departure.phase == CoopDepartureState.Phase.INTERMISSION
	if resting:
		if is_instance_valid(bag_button) and not bag_button.has_meta(ShopButtonSkin.ACTIVE_META):
			ShopButtonSkin.apply(bag_button, ShopButtonSkin.Icon.BAG)
		_cancel_preview()
		world.process_mode = Node.PROCESS_MODE_DISABLED
		if not is_instance_valid(intermission):
			intermission = INTERMISSION_SCENE.instantiate() as CoopIntermissionPanel
			add_child(intermission)
			intermission.rest_entered.connect(func() -> void:
				bag.open()
				move_child(bag, get_child_count() - 1))
			intermission.bind_session(session)
		# 返回入口保持在战后面板上方，允许随时结束整次共斗。
		move_child(return_button, get_child_count() - 1)
		# 背包关闭后入口仍在整备视口之上；不能被新创建的全屏面板盖住。
		move_child(bag_button, get_child_count() - 1)
	else:
		ShopButtonSkin.restore(bag_button)
	(viewport.get_parent() as Control).visible = not resting
	status.visible = not active
	if resting: status.hide()
	if is_instance_valid(hud):
		hud.visible = active
	status.text = "全员已就绪 · 共同出发成功" if active else ("本机加载完成，等待队友……" if map_ready else "正在加载地图……")
	return_button.text = "返回等候室" if session.mode == CoopLobbySession.Mode.HOSTING else "离开房间"
	return_button.tooltip_text = "结束本次共斗，全队返回等候室" if session.mode == CoopLobbySession.Mode.HOSTING else "离开房间，其余队员返回等候室"
	if session.mode == CoopLobbySession.Mode.HOSTING and not active:
		status.text += "  %d / %d" % [session.departure.loaded.size(), session.departure.payload["players"].size()]


func _physics_process(delta: float) -> void:
	if not map_ready or session.departure.phase != CoopDepartureState.Phase.ACTIVE:
		return
	if not bag.visible:
		_update_combat_input(delta)
	else:
		_basic_armed = false
	var direction: Vector2 = Vector2.ZERO
	var focus: Control = get_viewport().gui_get_focus_owner()
	if not bag.visible and get_window().has_focus() and not focus is LineEdit and not focus is TextEdit:
		direction = Input.get_vector(&"leftmove", &"rightmove", &"upmove", &"downmove")
	input_elapsed += delta
	if direction == last_input and input_elapsed < CoopLobbyRules.SYNC_SECONDS:
		return
	input_elapsed = 0.0
	last_input = direction
	session.submit_map_input(direction)


var _basic_armed := false


func _update_combat_input(delta: float) -> void:
	# Any UI/aiming early return disarms held fire until a new world press.
	var was_armed := _basic_armed
	_basic_armed = false
	if _update_rescue_input(delta):
		_cancel_preview()
		return
	if world.combat != null and not world.combat.state.result.is_empty():
		_cancel_preview()
		status.text = "胜利 · 正在进入战后整备" if world.combat.state.result == "胜利" else "共斗失败 · 3秒后返回等候室"
		return
	attack_elapsed = maxf(attack_elapsed - delta, 0.0)
	var focus: Control = get_viewport().gui_get_focus_owner()
	if not get_window().has_focus() or focus is LineEdit or focus is TextEdit:
		_cancel_preview()
		return
	var actor: CoopMapPlayer = world.avatars.get(session.local_peer_id()) as CoopMapPlayer
	if actor == null or actor.downed:
		_cancel_preview()
		return
	var pointer: Vector2 = get_global_mouse_position()
	if _update_consumable_input(actor): return
	if hud_aiming:
		if is_instance_valid(preview):
			preview.position = actor.render_position
			preview.aim = _current_aim(actor)
			preview.queue_redraw()
		return
	if bag_button.get_global_rect().has_point(pointer) or return_button.get_global_rect().has_point(pointer) or (is_instance_valid(hud) and hud.blocks_pointer(pointer)):
		_cancel_preview()
		return
	var container: SubViewportContainer = viewport.get_parent() as SubViewportContainer
	var aim: Vector2 = aim_from_view(container.get_local_mouse_position(), container.size, Vector2(viewport.size), viewport.canvas_transform, actor.position)
	if aim.is_zero_approx():
		_cancel_preview()
		return
	var basic: CoopSkillDefinition = CoopSkillCatalog.definition(local_loadout[CoopSkillCatalog.BASIC_SLOT])
	_basic_armed = Input.is_action_pressed(basic.input_action) and (was_armed or Input.is_action_just_pressed(basic.input_action))
	if _request_active_input(aim):
		return
	if not _basic_armed or attack_elapsed > 0.0:
		return
	# 这里只节流长按采样，实际冷却由房主按真实属性决定，不能被客户端基础CD限制。
	attack_elapsed = minf(basic.cooldown_seconds(), 0.05)
	session.request_combat_action(CoopSkillCatalog.BASIC_SLOT, aim)


func _update_rescue_input(delta: float) -> bool:
	rescue_elapsed += delta
	var held: bool = false
	if world.combat != null and world.combat.state.result.is_empty() and get_window().has_focus():
		var id: int = session.local_peer_id()
		var health: Dictionary = world.combat.state.players
		if float(health.get(id, 0.0)) > 0.0:
			for other: int in health:
				if other != id and float(health[other]) <= 0.0: held = Input.is_action_pressed(&"ui_accept")
		var focus: Control = get_viewport().gui_get_focus_owner()
		if focus is LineEdit or focus is TextEdit or return_button.get_global_rect().has_point(get_global_mouse_position()) or hud.blocks_pointer(get_global_mouse_position()): held = false
	# 仅读条期间续发心跳；平时不为空救援发送额外网络包
	if held != rescue_held or (held and rescue_elapsed >= 0.15):
		session.request_rescue(held)
		rescue_held = held
		rescue_elapsed = 0.0
	return held


func _request_active_input(aim: Vector2) -> bool:
	for slot: int in local_loadout.keys():
		if slot == CoopSkillCatalog.BASIC_SLOT:
			continue
		var entry: CoopSkillDefinition = CoopSkillCatalog.definition(local_loadout[slot])
		var action: StringName = CoopSkillCatalog.input_action(slot)
		if entry.executor_key == &"area_skill" or entry.aim_preview:
			if Input.is_action_just_pressed(action):
				_cancel_preview()
				aiming_slot = slot
				preview = CoopAimPreview.new()
				preview.configure_skill(entry)
				preview.z_index = -5
				world.add_child(preview)
			if aiming_slot != slot: continue
			if is_instance_valid(preview):
				preview.position = (world.avatars[session.local_peer_id()] as CoopMapPlayer).render_position
				preview.aim = aim
				preview.queue_redraw()
			if Input.is_action_just_released(action):
				session.request_combat_action(slot, aim)
				_cancel_preview()
			elif not Input.is_action_pressed(action):
				_cancel_preview()
			return true
		if Input.is_action_just_pressed(action):
			var movement: Vector2 = Input.get_vector(&"leftmove", &"rightmove", &"upmove", &"downmove")
			session.request_combat_action(slot, aim, movement)
			return true
	return false


func _consumable_requested(slot: int, revision: int) -> void:
	if is_instance_valid(bag) and bag.visible: return
	var actor: CoopMapPlayer = world.avatars.get(session.local_peer_id()) as CoopMapPlayer
	if actor != null: session.request_consumable(slot, revision, actor.global_position)


func _aim_consumable(slot: int, revision: int, pressed: bool) -> void:
	if bag.visible or session.departure.phase != CoopDepartureState.Phase.ACTIVE: return
	var actor: CoopMapPlayer = world.avatars.get(session.local_peer_id()) as CoopMapPlayer
	if actor == null or actor.downed or hud.consumables.blocked or not hud.consumables.active: return
	if pressed:
		var effect: UseSpawnManifestEffect = hud.consumables.aim_effect(slot)
		if effect == null: return
		_cancel_preview()
		consumable_aim_slot = slot
		consumable_aim_revision = revision
		consumable_pointer = true
		preview = CoopAimPreview.new()
		preview.configure_consumable(effect)
		preview.z_index = -5
		world.add_child(preview)
	elif consumable_aim_slot == slot and consumable_aim_revision == revision and is_instance_valid(preview):
		preview.aim = _current_aim(actor)
		session.request_consumable(slot, revision, actor.global_position + preview.target_offset())
		_cancel_preview()


func _update_consumable_input(actor: CoopMapPlayer) -> bool:
	if consumable_aim_slot >= 0:
		if hud.consumables.revision != consumable_aim_revision or not hud.consumables.active:
			_cancel_preview()
			return true
		if is_instance_valid(preview):
			preview.position = actor.render_position
			preview.aim = _current_aim(actor)
			preview.queue_redraw()
		if not consumable_pointer and Input.is_action_just_released(&"use_consumable"):
			_aim_consumable(consumable_aim_slot, consumable_aim_revision, false)
		return true
	if Input.is_action_just_pressed(&"use_consumable") and not hud.consumables.rows.is_empty():
		var slot: int = hud.consumables.rows[0]["slot"]
		if hud.consumables.aim_effect(slot) != null:
			_aim_consumable(slot, hud.consumables.revision, true)
			consumable_pointer = false
			return true
	return false


## HUD点击与键盘走同一权威入口，瞄准型技能按下预览、抬起提交。
func _hud_skill(slot: int, pressed: bool) -> void:
	if is_instance_valid(bag) and bag.visible: return
	var entry: CoopSkillDefinition = CoopSkillCatalog.definition(local_loadout.get(slot, &""))
	var actor: CoopMapPlayer = world.avatars.get(session.local_peer_id()) as CoopMapPlayer
	if entry == null or actor == null or actor.downed: return
	var aim: Vector2 = _current_aim(actor)
	if aim.is_zero_approx(): aim = Vector2.RIGHT
	if entry.executor_key == &"area_skill" or entry.aim_preview:
		if pressed:
			_cancel_preview()
			hud_aiming = true
			aiming_slot = slot
			preview = CoopAimPreview.new()
			preview.configure_skill(entry)
			preview.z_index = -5
			world.add_child(preview)
		elif hud_aiming and aiming_slot == slot and is_instance_valid(preview):
			session.request_combat_action(slot, aim)
			_cancel_preview()
	elif pressed:
		session.request_combat_action(slot, aim, Input.get_vector(&"leftmove", &"rightmove", &"upmove", &"downmove"))


func _bind_item_catalog() -> void:
	var character: Character = CoopLobbyRules.get_character(str(session.state.players[session.local_peer_id()]["character_id"])) as Character
	var catalog: Dictionary = CoopConsumableCatalog.from_character(character)
	# 从可信本地资源库登记图标，允许下一关显示本轮购入的消耗品，不按网络路径加载。
	for relic: Relic in CoopJourneyCatalog.all_relics():
		catalog["relics"][relic.id] = relic
		if not relic.is_consumable: continue
		var extra: Dictionary = CoopConsumableCatalog.from_equipment(_catalog_equipment(relic))
		for key: String in ["relics", "statuses", "icons"]: catalog[key].merge(extra[key])
	hud.bind_consumable_catalog(catalog["relics"], catalog["statuses"], catalog["icons"])


func _catalog_equipment(relic: Relic) -> Equipment:
	var result: Equipment = Equipment.new()
	var slot: Slot = Slot.new()
	slot.item = relic
	result.equip_slots.append(slot)
	return result


func _current_aim(actor: CoopMapPlayer) -> Vector2:
	var container: SubViewportContainer = viewport.get_parent() as SubViewportContainer
	return aim_from_view(container.get_local_mouse_position(), container.size, Vector2(viewport.size), viewport.canvas_transform, actor.position)


func _cancel_preview() -> void:
	consumable_aim_slot = -1
	consumable_aim_revision = -1
	consumable_pointer = false
	aiming_slot = -1
	hud_aiming = false
	if is_instance_valid(preview): preview.queue_free()
	preview = null


## 不依赖子视口接收鼠标事件，显式换算拉伸后的视口和相机坐标。
static func aim_from_view(mouse: Vector2, display_size: Vector2, view_size: Vector2, canvas: Transform2D, source: Vector2) -> Vector2:
	if display_size.x <= 0 or display_size.y <= 0 or not Rect2(Vector2.ZERO, display_size).has_point(mouse):
		return Vector2.ZERO
	return canvas.affine_inverse() * (mouse * view_size / display_size) - source


func _return() -> void:
	if session.mode == CoopLobbySession.Mode.HOSTING:
		session.cancel_departure()
	else:
		session.leave_room("已离开测试地图，可重新加入房间。")


func _exit_tree() -> void:
	if is_instance_valid(session) and session.departure_changed.is_connected(refresh):
		session.departure_changed.disconnect(refresh)
