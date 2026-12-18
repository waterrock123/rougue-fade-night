extends "res://scripts/utils/guiren_basic_attack_editor_check.gd"

const ALERTS := preload("res://scripts/ui/combat_alerts.gd")


func _run() -> void:
	if not Engine.is_editor_hint():
		quit(1)
		return
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning():
		await process_frame
	for path in ["scripts/vfx/combat_burst", "scripts/ui/battle_vitals_card", "scripts/ui/coop_battle_hud",
			"scripts/ui/coop_damage_feedback_presenter", "scripts/scenes/play_scene", "scripts/hub/coop_combat_enemy",
			"scripts/autoload/float_text", "scripts/entity/enemy", "scripts/entity/entity",
			"scripts/entity/enemy_poise_feedback_controller", "scripts/relic/ability_cast_summon_runner",
			"relic_effect/poise_break_relic_effect", "relic_effect/poise_break_damage_effect",
			"relic_effect/poise_break_area_damage_effect", "relic_effect/poise_break_apply_status_effect",
			"relic_effect/solar_bombardment_effect", "relic_effect/prevent_death_once_effect",
			"relic_effect/kill_permanent_crit_effect", "relic_effect/battle_start_equipment_status_effect"]:
		var script := load("res://" + path + ".gd") as Script
		_check(script != null and script.reload(true) == OK, path)
	var ui := ALERTS.new()
	root.add_child(ui)
	ui.actor = root
	ui.health(25, 100)
	_check(not ui.edges.visible, "阈值")
	ui.health(24, 100)
	var pulse := ui.pulse
	ui.health(12, 100)
	_check(ui.edges.visible and pulse != null and pulse == ui.pulse, "同步不重启呼吸")
	ui.health(0, 100)
	_check(not ui.edges.visible and ui.pulse == null, "倒地清理")
	var item := load("res://relics/level_5/211_星之环.tres") as Resource
	ui.notify_item(ui, item)
	_check(ui.notices.get_child_count() == 0, "忽略其他角色")
	ui.notify_item(root, item)
	ui.notify_item(root, item)
	_check(ui.notices.get_child_count() == 1, "同件装备限频")
	await create_timer(1.7).timeout
	_check(ui.notices.get_child_count() == 0, "清理提示")
	ui.finish()
	ui.health(5, 100)
	_check(not ui.edges.visible, "战后不重播")
	ui.free()
	print("COMBAT_ALERT_CHECK checks=", checks, " failures=", failures)
	quit(0 if failures == 0 else 1)
