class_name BattleStatisticsPanel
extends Control

## 展示与采集分离，每秒最多刷新四次；折叠后仍记录数据，不暂停战斗。
@onready var panel: PanelContainer = $Panel
@onready var toggle_button: Button = $Panel/Margin/Column/ToggleButton
@onready var body: VBoxContainer = $Panel/Margin/Column/Body
@onready var context_label: Label = $Panel/Margin/Column/Body/ContextLabel
@onready var summary_label: Label = $Panel/Margin/Column/Body/SummaryLabel
@onready var skills_label: RichTextLabel = $Panel/Margin/Column/Body/SkillsLabel
@onready var copy_button: Button = $Panel/Margin/Column/Body/CopyButton

var model: BattleStatisticsModel
var refresh_timer: float = 0.0


func _ready() -> void:
	visible = OS.is_debug_build()
	set_process(visible)
	toggle_button.toggled.connect(_on_toggled)
	copy_button.pressed.connect(_on_copy_pressed)
	_refresh()


func bind_model(data: BattleStatisticsModel) -> void:
	model = data
	if is_node_ready():
		_refresh()


func _process(delta: float) -> void:
	refresh_timer -= delta
	if refresh_timer <= 0.0:
		refresh_timer = 0.25
		_refresh()


func _on_toggled(expanded: bool) -> void:
	body.visible = expanded
	_refresh()
	panel.reset_size.call_deferred()


func _refresh() -> void:
	var result: String = model.outcome if model != null and model.has_record else "等待开战"
	toggle_button.text = "战斗统计 · %s %s" % [result, "-" if toggle_button.button_pressed else "+"]
	copy_button.disabled = model == null or not model.has_record
	if not body.visible:
		return
	if model == null or not model.has_record:
		context_label.text = "进入战斗后自动开始记录"
		summary_label.text = "暂停不计时，结算后保留上一场数据。"
		skills_label.text = "暂无技能记录"
		return
	_refresh_details(model.get_snapshot())


func _refresh_details(data: Dictionary) -> void:
	var details: Dictionary = data["context"]
	context_label.text = "%s · %s\n%s · %s" % [details.get("character", ""), details.get("floor", ""), details.get("room", ""), details.get("battle", "")]
	summary_label.text = "有效时间  %.1f秒    波次  %d/%d\n本体输出  %.1f\n召唤输出  %.1f    DPS  %.1f\n实际承伤  %.1f\n敌人  在场%d / 累计%d\n已击杀  %d（玩家侧%d）\n普攻  %d次    主动技能  %d次" % [data["elapsed"], data["wave"], details.get("wave_count", 1), data["direct_damage"], data["summon_damage"], data["dps"], data["damage_taken"], data["alive"], data["spawned"], data["killed"], data["player_kills"], data["basic_casts"], data["active_casts"]]
	var lines: Array[String] = []
	summary_label.text += "\n额外生命流失  %.1f" % float(data.get("health_loss", 0.0))
	for row: Dictionary in data["skills"].values():
		lines.append("%s  ×%d" % [row["name"], row["count"]])
	var text: String = "\n".join(lines) if not lines.is_empty() else "尚未成功释放技能"
	if skills_label.text != text:
		skills_label.text = text


func _on_copy_pressed() -> void:
	if model != null and model.has_record:
		DisplayServer.clipboard_set(model.get_report())
