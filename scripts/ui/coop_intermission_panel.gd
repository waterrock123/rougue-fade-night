## 联机战后控制器：复用单人界面，仅提交本人操作；阶段与物品均以房主回执为准。
class_name CoopIntermissionPanel
extends Control

signal rest_entered
var last_phase: String = ""

var keyword_database: KeywordDatabase = preload("res://custom_resource/default_keyword_database.tres")
var session: CoopLobbySession
var data: Dictionary = {}
var catalog: Dictionary = {}
var catalog_provider: Callable
var visual: CoopIntermissionView
# 保留对界面检查和外部调用的引用，实际控件来自复用场景。
var rewards: HBoxContainer
var ready_button: Button
var next_button: Button


func _ready() -> void:
	visual = CoopIntermissionView.new()
	visual.controller = self
	add_child(visual)
	rewards = visual.rewards
	ready_button = visual.leave_button
	next_button = ready_button


func bind_session(value: CoopLobbySession) -> void:
	session = value
	var items: Array = catalog_provider.call() if catalog_provider.is_valid() else CoopJourneyCatalog.all_relics()
	for item: Relic in items: catalog[item.id] = item
	var character: Character = CoopLobbyRules.get_character(str(session.state.players[session.local_peer_id()]["character_id"])) as Character
	var keeper: ShopKeeper = character.start_shop.shopkeeper if character.start_shop != null else null
	if keeper == null and not character.shop_keeper_pool.is_empty(): keeper = character.shop_keeper_pool[0]
	if keeper != null:
		if not catalog_provider.is_valid():
			for item: Relic in keeper.get_available_relics(99): catalog[item.id] = item
		(visual.shop.get_node("VBoxContainer/BuyContainer/ShowContainer/MoneyToken/PanelContainer/VBoxContainer/HBoxContainer2/ShopKeeperTexture") as TextureRect).texture = keeper.texture
	for source: Resource in [character.start_inventory, character.start_equipment]:
		if source == null: continue
		var slots: Array = source.get("slots") if source is Inventory else source.get("equip_slots")
		for slot: Slot in slots:
			if slot != null and slot.item != null: catalog[slot.item.id] = slot.item
	session.journey_changed.connect(refresh)
	refresh(session.journey_snapshot)


func refresh(snapshot: Dictionary) -> void:
	if snapshot.is_empty(): return
	data = snapshot
	visual.refresh(snapshot)
	var entering: bool = snapshot["phase"] == "rest" and not snapshot.get("opening", false) and last_phase != "rest"
	last_phase = snapshot["phase"]
	if entering: rest_entered.emit()


func request(operation: String, index: int = 0, other: int = -1) -> void:
	if session == null or data.is_empty(): return
	session.request_journey_action(operation, index, int(data["version"]), other)


func _exit_tree() -> void:
	if is_instance_valid(session) and session.journey_changed.is_connected(refresh):
		session.journey_changed.disconnect(refresh)

func _skill_resource(key: String) -> Resource:
	if key.begins_with("passive:"): return CoopSkillProgression.passive(key.trim_prefix("passive:"))
	if key.begins_with("active:"):
		var entry: CoopSkillDefinition = CoopSkillCatalog.definition(StringName(key.trim_prefix("active:")))
		return entry.source_data() if entry != null else null
	return null

func _replacement_hint(key: String) -> String:
	if not key.begins_with("passive:"): return ""
	var target: String = key.trim_prefix("passive:")
	var current: Array = data.get("skills", {}).get("passives", [])
	for id: String in current:
		var original: Resource = CoopSkillProgression.passive(id)
		for upgrade: Resource in original.get("upgrade_options"):
			if str(upgrade.get("id")) == target: return "\n将替换：" + str(original.get("skill_name"))
	if current.size() >= 2: return "\n将替换最早取得的被动：" + str(CoopSkillProgression.passive(current[0]).get("skill_name"))
	return ""

func _stat_name(key: String) -> String:
	return KeywordTextFormatter.format_text_plain("{" + key + "}", keyword_database)
