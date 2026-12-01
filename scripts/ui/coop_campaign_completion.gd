## 复用单人结算外观，区分流程验证与真实Boss通关。
class_name CoopCampaignCompletion
extends Control

var session: CoopLobbySession


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var visual: Control = CoopSceneVisual.create("res://scenes/ui/victory_screen.tscn")
	add_child(visual)
	(visual.get_node("Background") as ColorRect).color.a = 1.0
	(visual.get_node("CenterContainer/VBoxContainer/TitleLabel") as Label).text = "联机流程验证完成"
	var label: Label = visual.get_node("CenterContainer/VBoxContainer/SubtitleLabel") as Label
	label.label_settings = label.label_settings.duplicate() as LabelSettings
	label.label_settings.font_size = 24
	label.custom_minimum_size.x = 900
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.text = "%d人完成草原与冰原两层流程。\n当前仍为联机流程验证，不发放正式通关奖励或修改单人存档。" % session.state.players.size()
	var preset: int = int(session.departure.payload.get("qa_preset", 0))
	if preset != 0:
		label.text = "%s：已抵达联机结算。\n验收局不发放正式通关奖励，不修改存档。" % CoopAcceptancePresets.title(preset)
	var button: Button = Button.new()
	button.text = "返回等候室" if session.mode == CoopLobbySession.Mode.HOSTING else "等待房主返回等候室"
	button.disabled = session.mode != CoopLobbySession.Mode.HOSTING
	button.pressed.connect(func() -> void: session.cancel_departure("本次流程验证结束，可重新准备出发。"))
	visual.get_node("CenterContainer/VBoxContainer").add_child(button)
