class_name PlayerBuildProxy
extends Node

@export var player_build: PlayerBuild

@onready var stats_controller: StatsController = $StatsController
@onready var relic_controller: RelicController = $RelicController
@onready var skill_controller: SkillController = $SkillController
@onready var status_controller: StatusController = $StatusController


func _ready() -> void:
	_resolve_player_build()
	if player_build == null:
		return

	bind_player_build(player_build)


func bind_player_build(new_player_build: PlayerBuild, resource_snapshot: Dictionary = {}) -> void:
	player_build = new_player_build
	if player_build == null:
		return

	if not resource_snapshot.is_empty():
		set_resource_sync_enabled(false)
	if stats_controller != null:
		stats_controller.bind_player_build(player_build)

	if relic_controller != null:
		relic_controller.player_build = player_build
		relic_controller.equipment_inventory = player_build.player_equipment
		relic_controller.refresh_all()

	if skill_controller != null:
		skill_controller.bind_player_build(player_build)
	if not resource_snapshot.is_empty():
		_restore_battle_resources(resource_snapshot)


func set_resource_sync_enabled(enabled: bool) -> void:
	if is_instance_valid(stats_controller):
		stats_controller.resource_sync_enabled = enabled


## 先完整重建常驻装备/被动，再按最终上限交接一次，不能保存重建中间的卸装状态。
func _restore_battle_resources(snapshot: Dictionary) -> void:
	if not is_instance_valid(stats_controller):
		return
	var maximum: float = float(snapshot.get("max_health", 0.0))
	var health: float = float(snapshot.get("health", 0.0))
	var ratio: float = clampf(health / maximum, 0.0, 1.0) if maximum > 0.0 else 0.0
	var restored_health: float = stats_controller.get_stat(&"max_health") * ratio
	stats_controller.restore_resource_snapshot(restored_health, float(snapshot.get("energy", 0.0)))
	set_resource_sync_enabled(true)
	stats_controller.sync_runtime_resources()


func get_stats_controller() -> StatsController:
	return stats_controller


func get_skill_controller() -> SkillController:
	return skill_controller


func get_status_controller() -> StatusController:
	return status_controller


# 优先向上查找带 run_stats 的父节点，兼容 Run 和 RestPeriod 两种挂载方式。
func _resolve_player_build() -> void:
	var node := get_parent()
	while node != null:
		if "run_stats" in node:
			var resolved_run_stats = node.run_stats
			if resolved_run_stats != null and resolved_run_stats.player_build != null:
				player_build = resolved_run_stats.player_build
				return
		node = node.get_parent()
