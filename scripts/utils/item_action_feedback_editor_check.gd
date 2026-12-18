extends "res://scripts/utils/guiren_basic_attack_editor_check.gd"

const FX := preload("res://scripts/ui/item_action_feedback.gd")


func _run() -> void:
	if not Engine.is_editor_hint():
		quit(1)
		return
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning():
		await process_frame
	for path in ["res://scripts/package_system/package_ui.gd", "res://scripts/rest_period/shop_keeper_card.gd"]:
		var script := load(path) as Script
		_check(script != null and script.reload(true) == OK, path)
	var label := Label.new()
	var slot := Button.new()
	root.add_child(label)
	root.add_child(slot)
	FX.update_wallet(label, 0, false)
	FX.update_wallet(label, 10, true)
	_check(label.get_child_count() == 0, "首次绑定不提示")
	FX.update_wallet(label, 7, true)
	var popup := label.get_node_or_null("GoldChange") as Label
	_check(popup != null and popup.text == "-3" and label.text == "7", "支出")
	FX.update_wallet(label, 7, true)
	_check(label.get_node_or_null("GoldChange") == popup, "重复通知不重播")
	FX.update_wallet(label, 9, true)
	_check(label.get_child_count() == 1 and label.get_child(0).get("text") == "+2", "收入替换支出")
	FX.flash(slot)
	FX.flash(slot, true)
	_check(slot.get_child_count() == 1 and slot.get_child(0).get("mouse_filter") == Control.MOUSE_FILTER_IGNORE, "高亮不拦截输入")
	await create_timer(1.1).timeout
	_check(slot.get_child_count() + label.get_child_count() == 0, "动画释放")
	slot.free()
	label.free()
	print("ITEM_ACTION_CHECK checks=", checks, " failures=", failures)
	quit(0 if failures == 0 else 1)
