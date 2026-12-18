## 共斗HUD只读取本轮、指定peer的数据；复用单人视觉资源，不绑定EventBus的全局玩家。
class_name CoopBattleHUD
extends Control

var alerts := preload("res://scripts/ui/combat_alerts.gd").new()

signal consumable_requested(slot: int, revision: int)
signal skill_requested(slot: int, pressed: bool)

const HEALTH_SCENE: PackedScene = preload("res://scenes/ui/player_health_bar.tscn")
const ENERGY_SCENE: PackedScene = preload("res://scenes/ui/player_energy_bar.tscn")
const ATTACK_SCENE: PackedScene = preload("res://scenes/ui/basic_attack_button_ui.tscn")
const SKILL_SCENE: PackedScene = preload("res://scenes/ui/spell_button_ui.tscn")
const KEYWORDS: KeywordDatabase = preload("res://custom_resource/default_keyword_database.tres")
const FONT: Font = preload("res://assets/字体/LanaPixel.ttf")
const BASIC_ICON: Texture2D = preload("res://assets/Free - Raven Fantasy Icons/Separated Files/16x16/fa838.png")
const STANDARD_SLOTS: int = 5
const SLOT_PITCH: float = 120.0
const SLOT_LEFT: float = 24.0
## 允许编辑器隔离检查及语言切换注入词库，默认保持游戏资源。
var keyword_database: KeywordDatabase = KEYWORDS
var world: CoopDepartureWorld
var session: CoopLobbySession
var local_bar: TextureProgressBar
var team_bar: TextureProgressBar
var local_energy: TextureProgressBar
var team_energy: TextureProgressBar
var attack: TextureButton
var skill: TextureButton
var refresh_elapsed: float = 0.0
var local_loadout: Dictionary = CoopSkillCatalog.default_loadout()
var maximum_health: Dictionary = {}
var maximum_energy: Dictionary = {}
var consumables: CoopConsumableHUD
var rescue_hint: Label
var rescue_progress: ProgressBar
var extra_slots: Dictionary = {}
var skill_frame: Panel
var team_cards: Array[Dictionary] = []
@onready var local_name: Label = %LocalName
@onready var team_name: Label = %TeamName
@onready var team_state: Label = %TeamState
@onready var portrait: TextureRect = %Portrait
@onready var goal: Label = %Goal
@onready var downed_notice: Label = %DownedNotice
@onready var result_panel: PanelContainer = %ResultPanel
@onready var result_label: Label = %ResultLabel
@onready var info_panel: PanelContainer = %InfoPanel
@onready var help_button: Button = %HelpButton


func _ready() -> void:
	add_child(alerts)
	_setup_rescue_ui()
	_setup_team_cards()
	local_bar = _make_health(%LocalHealth, 18)
	team_bar = _make_health(%TeamHealth, 15)
	local_energy = _make_bar(ENERGY_SCENE, %EnergyBar, 18)
	team_energy = _make_bar(ENERGY_SCENE, %TeamEnergyBar, 15)
	attack = _make_skill_icon(%AttackHost, CoopSkillCatalog.BASIC_SLOT)
	skill = _make_skill_icon(%SkillHost, CoopSkillCatalog.ACTIVE_SLOT)
	_setup_extra_slots()
	_setup_skill_frame()
	consumables = CoopConsumableHUD.new()
	%ConsumableHost.add_child(consumables)
	consumables.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	consumables.requested.connect(func(slot: int, revision: int) -> void: consumable_requested.emit(slot, revision))
	help_button.toggled.connect(func(value: bool) -> void: info_panel.visible = value)
	refresh_skill({}, 0, true)


func _setup_skill_frame() -> void:
	skill_frame = Panel.new()
	skill_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color("#1a1321e8")
	style.border_color = Color("#ab8f5e")
	style.set_border_width_all(2)
	style.set_corner_radius_all(5)
	style.shadow_color = Color("#140d1d95")
	style.shadow_size = 4
	skill_frame.add_theme_stylebox_override("panel", style)
	add_child(skill_frame)
	move_child(skill_frame, 0)
	skill_frame.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	skill_frame.offset_left = SLOT_LEFT - 8.0
	skill_frame.offset_top = -162.0
	skill_frame.offset_bottom = -9.0
	_fit_skill_frame(STANDARD_SLOTS - 1)


func _fit_skill_frame(last_slot: int) -> void:
	skill_frame.offset_right = SLOT_LEFT + SLOT_PITCH * last_slot + 120.0


## 保留原队友卡片的美术，额外两张使用相同血条、能量条及布局。
func _setup_team_cards() -> void:
	var template: Control = get_node("TeamCard") as Control
	for index: int in range(1, CoopLobbyRules.MAX_PLAYERS - 1):
		var card: Control = template.duplicate(0) as Control
		card.name = "TeamCard%d" % (index + 1)
		add_child(card)
		card.position.y = template.position.y + index * 144.0
		card.size.y = 138.0
		var health_host: Control = card.get_node("Column/TeamHealth") as Control
		var energy_host: Control = card.get_node("Column/TeamEnergyBar") as Control
		team_cards.append({"card": card, "health": _make_health(health_host, 15), "energy": _make_bar(ENERGY_SCENE, energy_host, 15),
			"name": card.get_node("Column/TeamName"), "state": card.get_node("Column/TeamState")})
		card.hide()
	template.size.y = 138.0


func _refresh_team(players: Dictionary, local_id: int, members: Dictionary) -> void:
	var ids: Array = members.keys()
	ids.sort()
	ids.erase(local_id)
	var compact: bool = size.y < 850.0 and ids.size() > 1
	var factor: float = 0.8 if compact else 1.0
	var gap: float = 116.0 if compact else 144.0
	(get_node("TeamCard") as Control).scale = Vector2.ONE * factor
	for index: int in range(team_cards.size()):
		var card: Control = team_cards[index]["card"]
		card.scale = Vector2.ONE * factor
		card.position.y = 184.0 + (index + 1) * gap
	(get_node("TeamCard") as Control).visible = not ids.is_empty()
	for row: Dictionary in team_cards: row["card"].hide()
	for index: int in range(ids.size()):
		var id: int = ids[index]
		var name_label: Label = team_name if index == 0 else team_cards[index - 1]["name"]
		var state_label: Label = team_state if index == 0 else team_cards[index - 1]["state"]
		var bar: TextureProgressBar = team_bar if index == 0 else team_cards[index - 1]["health"]
		if index > 0: team_cards[index - 1]["card"].show()
		var health: float = float(players.get(id, 0.0))
		name_label.text = str(members[id].get("name", "队友")) + " · 队友"
		_update_health(bar, health, float(maximum_health.get(id, 0.0)))
		state_label.text = "已倒地" if health <= 0.0 else "战斗中"
		state_label.modulate = Color(1, 0.48, 0.4) if health <= 0.0 else Color(0.8, 0.88, 0.8)
	var host: Control = %ConsumableHost
	host.position = Vector2(350, 184) if compact else Vector2(24, 184.0 + maxi(ids.size(), 1) * gap + 12.0)


func _refresh_team_energy(data: Dictionary, local_id: int) -> void:
	var ids: Array = data.get("energy", {}).keys()
	ids.sort()
	ids.erase(local_id)
	for index: int in range(ids.size()):
		var id: int = ids[index]
		var bar: TextureProgressBar = team_energy if index == 0 else team_cards[index - 1]["energy"]
		_set_energy_value(bar, float(data["energy"][id]), float(maximum_energy.get(id, -1.0)))


func _make_skill_icon(host: Control, slot: int) -> TextureButton:
	var button: TextureButton = (ATTACK_SCENE if slot == CoopSkillCatalog.BASIC_SLOT else SKILL_SCENE).instantiate() as TextureButton
	_strip_single_player_logic(button)
	button.custom_minimum_size = Vector2(112, 112)
	button.ignore_texture_size = true
	button.stretch_mode = TextureButton.STRETCH_SCALE
	button.set_meta("slot", slot)
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	button.button_down.connect(func() -> void: skill_requested.emit(slot, true))
	button.button_up.connect(func() -> void: skill_requested.emit(slot, false))
	host.add_child(button)
	button.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var entry: CoopSkillDefinition = CoopSkillCatalog.slot_definition(slot)
	var source: Resource = entry.source_data() if entry != null else null
	(button.get_node("MarginContainer/TextureRect") as TextureRect).texture = source.get("icon") as Texture2D if source != null else BASIC_ICON
	for name: String in ["CooldownLabel", "KeybindLabel"]:
		var label: Label = button.get_node(NodePath(name)) as Label
		label.label_settings = null
		label.add_theme_font_override("font", FONT)
		label.add_theme_font_size_override("font_size", 25 if name == "CooldownLabel" else 16)
		label.add_theme_color_override("font_outline_color", Color("#130b17"))
		label.add_theme_constant_override("outline_size", 6 if name == "CooldownLabel" else 4)
	var countdown: Label = button.get_node("CooldownLabel") as Label
	countdown.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	countdown.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	countdown.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var keys: Label = button.get_node("KeybindLabel") as Label
	keys.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	keys.offset_left = 6.0
	keys.offset_right = -6.0
	keys.offset_top = 7.0
	keys.offset_bottom = 29.0
	keys.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	keys.clip_text = true
	keys.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var progress: TextureProgressBar = button.get_node("TextureProgressBar") as TextureProgressBar
	progress.step = 0.001
	progress.tint_progress = Color(0.12, 0.05, 0.17, 0.77)
	return button


func _setup_extra_slots() -> void:
	for slot: int in range(2, CoopSkillCatalog.MAX_SLOTS):
		var host: Control = Control.new()
		add_child(host)
		host.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
		host.offset_left = SLOT_LEFT + slot * SLOT_PITCH
		host.offset_right = host.offset_left + 112
		host.offset_top = -154
		host.offset_bottom = -42
		var button: TextureButton = _make_skill_icon(host, slot)
		var title_label: Label = Label.new()
		title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		title_label.add_theme_font_size_override("font_size", 14)
		title_label.clip_text = true
		title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		host.add_child(title_label)
		title_label.position = Vector2(0, 117)
		title_label.size = Vector2(112, 22)
		extra_slots[slot] = {"host": host, "button": button, "title": title_label}
		host.visible = slot < STANDARD_SLOTS
		_set_empty_slot(button, title_label)


## 必须在入树前移除脚本，避免_enter_tree提前连接单人信号；按钮也不再触发全局施法。
func _strip_single_player_logic(node: Node) -> void:
	if node is BaseButton:
		for connection: Dictionary in node.get_signal_connection_list("pressed"):
			node.disconnect("pressed", connection["callable"])
		(node as BaseButton).shortcut = null
		(node as BaseButton).focus_mode = Control.FOCUS_NONE
	node.set_script(null)
	if node is Control:
		(node as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child: Node in node.get_children():
		_strip_single_player_logic(child)


func _make_health(host: Control, font_size: int) -> TextureProgressBar:
	return _make_bar(HEALTH_SCENE, host, font_size)


func _make_bar(scene: PackedScene, host: Control, font_size: int) -> TextureProgressBar:
	var bar: TextureProgressBar = scene.instantiate() as TextureProgressBar
	_strip_single_player_logic(bar)
	host.add_child(bar)
	bar.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var label: Label = bar.get_node("Label") as Label
	label.label_settings = null
	label.add_theme_font_override("font", FONT)
	label.add_theme_font_size_override("font_size", font_size)
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.text = "同步中"
	return bar


func bind_battle(owner_world: CoopDepartureWorld, owner_session: CoopLobbySession, description: String) -> void:
	world = owner_world
	session = owner_session
	%InfoText.text = description
	var entry: Dictionary = session.state.players.get(session.local_peer_id(), {})
	var character: Character = CoopLobbyRules.get_character(str(entry.get("character_id", "scount"))) as Character
	if character != null:
		portrait.texture = character.background as Texture2D
	configure_character(str(entry.get("character_id", "scount")))


func configure_character(character_id: String) -> void:
	local_loadout = CoopSkillCatalog.character_loadout(character_id)
	%SkillHost.show()
	var title: Label = get_node("SkillTitle") as Label
	var initial: CoopSkillDefinition = CoopSkillCatalog.definition(local_loadout.get(1, &""))
	if initial == null: _set_empty_slot(skill, title)
	else: _update_slot(skill, initial, 0.0, INF, false, false)
	var basic: CoopSkillDefinition = CoopSkillCatalog.definition(local_loadout.get(0, &""))
	if basic != null:
		_update_slot(attack, basic, 0.0, INF, false, false)


func _process(delta: float) -> void:
	if not visible or not is_instance_valid(world) or world.combat == null or session == null:
		return
	refresh_elapsed -= delta
	if refresh_elapsed > 0:
		return
	refresh_elapsed = 0.05
	bind_maximums(world.combat.state.player_max_health, world.combat.state.skills.max_energy)
	refresh_data(world.combat.state.players, world.combat.state.enemies, world.combat.state.cooldowns, world.combat.state.result, session.local_peer_id(), session.state.players)
	_refresh_waves(world.combat.state)
	var encounter := world.combat.boss_view
	goal.get_parent().visible = not (is_instance_valid(encounter) and encounter.visible)
	var local_id: int = session.local_peer_id()
	maximum_energy[local_id] = world.combat.state.skills.maximum_energy(local_id)
	refresh_loadout(world.combat.state.skill_snapshot(), local_id, float(world.combat.state.players.get(local_id, 0.0)) <= 0.0 or not world.combat.state.result.is_empty())
	_refresh_rescue(world.combat.state, local_id)


func _refresh_waves(model: CoopCombatState) -> void:
	if model.wave_info.is_empty(): return
	var info: Dictionary = model.wave_info
	var alive: int = model.required_enemies_alive()
	goal.text = "%s第%d/%d波\n在场%d · 待生成%d" % ["预演 · " if info["preview"] else "", info["wave"], info["count"], alive, info["pending"]]
	for id: int in model.bounty_enemies:
		if float(model.enemies.get(id, 0.0)) > 0.0:
			goal.text += "\n悬赏精英 · 可选挑战"
			break
	goal.tooltip_text = "原阵容中仍有尚未接入的敌人，本关使用明确标记的预演配置，不代表原Boss战。" if info["preview"] else "按原战斗配置生成，清空全部波次后才能胜利。"


func _setup_rescue_ui() -> void:
	rescue_hint = Label.new()
	rescue_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rescue_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(rescue_hint)
	rescue_hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	rescue_hint.offset_left = -300
	rescue_hint.offset_right = 300
	rescue_hint.offset_top = -260
	rescue_hint.offset_bottom = -226
	rescue_hint.hide()
	rescue_progress = ProgressBar.new()
	rescue_progress.max_value = 1.0
	rescue_progress.show_percentage = false
	rescue_progress.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(rescue_progress)
	rescue_progress.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	rescue_progress.offset_left = -180
	rescue_progress.offset_right = 180
	rescue_progress.offset_top = -224
	rescue_progress.offset_bottom = -208
	rescue_progress.hide()


func _refresh_rescue(model: CoopCombatState, id: int) -> void:
	rescue_hint.hide()
	rescue_progress.hide()
	if not model.result.is_empty(): return
	for row: Dictionary in model.rescue_rows:
		if int(row["rescuer"]) != id and int(row["target"]) != id: continue
		rescue_hint.text = "正在救援队友……" if int(row["rescuer"]) == id else "队友正在救援你……"
		rescue_progress.value = float(row["progress"])
		rescue_progress.show()
		rescue_hint.show()
		return
	for other: int in model.players:
		if other != id and float(model.players[other]) <= 0.0 and float(model.players.get(id, 0.0)) > 0.0:
			rescue_hint.text = "靠近倒地队友，按住 %s 救援" % action_label(&"ui_accept")
			rescue_hint.show()


func refresh_data(players: Dictionary, enemies: Dictionary, cooldowns: Dictionary, result: String, local_id: int, members: Dictionary) -> void:
	if not players.has(local_id):
		return
	local_name.text = str(members.get(local_id, {}).get("name", "旅人")) + " · 你"
	_update_health(local_bar, float(players[local_id]), float(maximum_health.get(local_id, 0.0)))
	alerts.health(float(players[local_id]) if result.is_empty() else 0.0, float(maximum_health.get(local_id, 0.0)))
	consumables.blocked = float(players[local_id]) <= 0.0 or not result.is_empty()
	var local_down: bool = float(players[local_id]) <= 0
	_refresh_team(players, local_id, members)
	var remaining: int = 0
	for health: float in enemies.values():
		remaining += int(health > 0)
	goal.text = "剩余敌人  %d / %d" % [remaining, CoopCombatState.ENEMY_COUNT]
	downed_notice.visible = local_down and result.is_empty()
	result_panel.visible = not result.is_empty()
	result_label.text = "共斗" + result
	(get_node("ResultPanel/Column/ReturnHint") as Label).text = "正在进入战后整备" if result == "胜利" else "即将返回等候室"
	result_label.modulate = Color(1, 0.84, 0.48) if result == "胜利" else Color(1, 0.48, 0.4)
	_update_attack(float(cooldowns.get(local_id, 0)), local_down or not result.is_empty())


func _update_health(bar: TextureProgressBar, health: float, maximum: float = 0.0) -> void:
	bar.value = lerpf(bar.min_value, bar.max_value, clampf(health / maximum, 0, 1) if maximum > 0.0 else 0.0)
	(bar.get_node("Label") as Label).text = "%d/%d" % [ceili(health), ceili(maximum)] if maximum > 0.0 else "同步中"
	bar.modulate = Color(0.55, 0.55, 0.55) if health <= 0 else Color.WHITE


func _update_attack(cooldown: float, blocked: bool) -> void:
	var entry: CoopSkillDefinition = CoopSkillCatalog.definition(local_loadout.get(0, &""))
	if entry != null:
		_update_slot(attack, entry, cooldown, INF, blocked, false)


func refresh_skill(rows: Dictionary, local_id: int, blocked: bool) -> void:
	var row: Dictionary = rows.get(local_id, {})
	var energy: float = float(row.get("energy", 0.0))
	var cooldown: float = float(row.get("cooldown", 0.0))
	var busy: bool = not str(row.get("phase", "")).is_empty()
	_update_energy(energy, not row.is_empty(), float(maximum_energy.get(local_id, -1.0)))
	_update_slot(skill, CoopSkillCatalog.slot_definition(CoopSkillCatalog.ACTIVE_SLOT), cooldown, energy, blocked, busy)


## HUD只解释统一槽位快照，不再识别侧身快枪的专用网络字段。
func refresh_loadout(data: Dictionary, local_id: int, blocked: bool) -> void:
	var rows: Dictionary = data.get("slots", {}).get(local_id, {})
	var energy: float = float(data.get("energy", {}).get(local_id, 0.0))
	maximum_energy = data.get("max_energy", maximum_energy)
	_update_energy(energy, not rows.is_empty(), float(maximum_energy.get(local_id, -1.0)))
	_refresh_team_energy(data, local_id)
	var last_slot: int = STANDARD_SLOTS - 1
	for slot: int in range(CoopSkillCatalog.MAX_SLOTS):
		var row: Dictionary = rows.get(slot, {})
		var entry: CoopSkillDefinition = CoopSkillCatalog.definition(StringName(row.get("skill_id", &"")))
		var button: TextureButton = (attack if slot == 0 else skill) if slot < 2 else extra_slots[slot]["button"]
		var host: Control = (%AttackHost if slot == 0 else %SkillHost) if slot < 2 else extra_slots[slot]["host"]
		var title: Label = (get_node("AttackTitle" if slot == 0 else "SkillTitle") as Label) if slot < 2 else extra_slots[slot]["title"]
		host.visible = entry != null or slot < STANDARD_SLOTS
		if entry == null:
			_set_empty_slot(button, title)
			continue
		last_slot = maxi(last_slot, slot)
		_update_slot(button, entry, float(row["cooldown"]), energy, blocked, not str(row["phase"]).is_empty())
	_fit_skill_frame(last_slot)


func _set_empty_slot(button: TextureButton, title: Label) -> void:
	button.remove_meta("skill_id")
	button.disabled = true
	button.self_modulate = Color(0.60, 0.55, 0.63)
	button.get_node("MarginContainer/TextureRect").hide()
	button.get_node("CooldownLabel").hide()
	button.get_node("TextureProgressBar").hide()
	button.get_parent().tooltip_text = ""
	button.tooltip_text = ""
	title.text = ""
	(button.get_node("KeybindLabel") as Label).text = action_label(CoopSkillCatalog.input_action(int(button.get_meta("slot"))))


func _update_energy(energy: float, _ready_data: bool, maximum: float = -1.0) -> void:
	var displayed: float = 0.0 if maximum == 0.0 else energy
	(%EnergyBar as ProgressBar).value = displayed
	_set_energy_value(local_energy, displayed, maximum)
	%EnergyText.text = "能量 %d / %d" % [int(displayed), int(maximum)] if maximum >= 0.0 else "能量同步中"


## -1表示尚未收到上限，0是合法属性；零能量条留空，不能除零或伪造上限1。
func _set_energy_value(bar: TextureProgressBar, amount: float, maximum: float = -1.0) -> void:
	bar.value = lerpf(bar.min_value, bar.max_value, clampf(amount / maximum, 0, 1) if maximum > 0.0 else 0.0)
	var displayed: float = 0.0 if maximum == 0.0 else amount
	(bar.get_node("Label") as Label).text = "%d/%d" % [int(displayed), int(maximum)] if maximum >= 0.0 else "同步中"


func _update_slot(button: TextureButton, entry: CoopSkillDefinition, cooldown: float, energy: float, blocked: bool, busy: bool) -> void:
	if StringName(button.get_meta("skill_id", &"")) != entry.skill_id:
		button.set_meta("skill_id", entry.skill_id)
		var source: Resource = entry.source_data()
		(button.get_node("MarginContainer/TextureRect") as TextureRect).texture = source.get("icon") as Texture2D if source != null else BASIC_ICON
		var basic: bool = entry.is_basic
		var slot: int = int(button.get_meta("slot", 0 if basic else 1))
		if slot < 2: (get_node("AttackTitle" if basic else "SkillTitle") as Label).text = entry.display_name
		else: (extra_slots[slot]["title"] as Label).text = entry.display_name
		var host: Control = (%AttackHost if basic else %SkillHost) if slot < 2 else extra_slots[slot]["host"]
		host.tooltip_text = _skill_hint(entry)
	var progress: TextureProgressBar = button.get_node("TextureProgressBar") as TextureProgressBar
	button.get_node("MarginContainer/TextureRect").show()
	var dimmed: bool = blocked or busy or cooldown > 0.01 or energy < entry.cost()
	progress.max_value = maxf(entry.cooldown_seconds(), 0.001)
	progress.value = cooldown
	progress.visible = cooldown > 0.01
	var label: Label = button.get_node("CooldownLabel") as Label
	label.visible = dimmed
	label.text = "不可用" if blocked else ("释放中" if busy else ("%.1f" % cooldown if cooldown > 0.01 else "能量不足"))
	label.add_theme_color_override("font_color", Color("#ffe9a6") if cooldown > 0.01 and not blocked and not busy else Color.WHITE)
	button.disabled = blocked or (not busy and (cooldown > 0.01 or energy < entry.cost()))
	button.self_modulate = Color(0.71, 0.64, 0.76) if dimmed else Color.WHITE
	(button.get_node("KeybindLabel") as Label).text = action_label(CoopSkillCatalog.input_action(int(button.get_meta("slot", 0 if entry.is_basic else 1))))


func _skill_hint(entry: CoopSkillDefinition) -> String:
	var source: Resource = entry.source_data()
	var description: String = str(source.get("desc")) if source != null else ""
	var text: String = KeywordTextFormatter.format_text_plain(description, keyword_database).strip_edges()
	return "%s\n%s\n冷却 %.2f 秒 · 消耗 %.2f 能量" % [entry.display_name, text, entry.cooldown_seconds(), entry.cost()]


static func action_label(action: StringName) -> String:
	if not InputMap.has_action(action):
		return "未绑定"
	var names: PackedStringArray = PackedStringArray()
	for event: InputEvent in InputMap.action_get_events(action):
		var name: String = event.as_text()
		if event is InputEventKey:
			var key: Key = event.physical_keycode if event.physical_keycode != 0 else event.keycode
			if key != 0: name = OS.get_keycode_string(key)
		if event is InputEventMouseButton:
			name = {MOUSE_BUTTON_LEFT: "左键", MOUSE_BUTTON_RIGHT: "右键", MOUSE_BUTTON_MIDDLE: "中键"}.get(event.button_index, name)
		if not names.has(name):
			names.append(name)
	return " / ".join(names) if not names.is_empty() else "未绑定"


func blocks_pointer(point: Vector2) -> bool:
	for row: Dictionary in extra_slots.values():
		if row["host"].visible and row["host"].get_global_rect().has_point(point): return true
	return help_button.get_global_rect().has_point(point) or (info_panel.visible and info_panel.get_global_rect().has_point(point)) or %AttackHost.get_global_rect().has_point(point) or (%SkillHost.visible and %SkillHost.get_global_rect().has_point(point)) or %ConsumableHost.get_global_rect().has_point(point)


## 可由父级独立刷新，也支持战斗快照内的真实上限字典。
func bind_maximums(health: Dictionary, energy: Dictionary) -> void:
	maximum_health = health.duplicate()
	maximum_energy = energy.duplicate()


func bind_consumable_catalog(relics: Dictionary, statuses: Dictionary = {}, icons: Dictionary = {}) -> void:
	consumables.bind_catalog(relics, statuses, icons)


func refresh_consumables(data: Dictionary) -> void:
	consumables.refresh(data)
