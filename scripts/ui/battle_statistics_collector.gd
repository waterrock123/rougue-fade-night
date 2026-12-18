class_name BattleStatisticsCollector
extends Node

## 只监听战斗事件。收集器随PlayScene销毁，数据模型留在Run供结算后查看。
var model: BattleStatisticsModel
var battlefield: Node
var player: Entity
var ability_controller: AbilityController
var enemy_spawner: EnemySpawner


func start(data: BattleStatisticsModel, scene: Node, actor: Entity, spawner: EnemySpawner, details: Dictionary) -> void:
	if model != null:
		return
	model = data
	battlefield = scene
	player = actor
	enemy_spawner = spawner
	model.begin(details)
	EventBus.combat_damage_resolved.connect(_on_damage_resolved)
	EventBus.direct_health_lost.connect(_on_direct_health_lost)
	EventBus.enemy_spawned.connect(_on_enemy_spawned)
	EventBus.enemy_killed.connect(_on_enemy_killed)
	EventBus.enemy_poise_broken.connect(_on_break)
	if is_instance_valid(player):
		ability_controller = player.get_node_or_null("AbilityController") as AbilityController
		if ability_controller != null:
			ability_controller.cast_prepared.connect(_on_cast_prepared)
	if is_instance_valid(enemy_spawner):
		model.current_wave = maxi(enemy_spawner.current_wave_index + 1, 1)
		enemy_spawner.wave_started.connect(_on_wave_started)
	# 只在进场扫描一次，后续生成的怪物走信号，不逐帧遍历场景树。
	for enemy: Node in get_tree().get_nodes_in_group("enemy"):
		if enemy is Entity:
			_on_enemy_spawned(enemy as Entity)


func _process(delta: float) -> void:
	if model != null and not get_tree().paused:
		model.advance(delta)


func finish(result: String) -> void:
	if model != null:
		model.finish(result)
	set_process(false)


func _exit_tree() -> void:
	finish("中途离开")
	if EventBus.enemy_poise_broken.is_connected(_on_break):
		EventBus.enemy_poise_broken.disconnect(_on_break)
	if EventBus.combat_damage_resolved.is_connected(_on_damage_resolved):
		EventBus.combat_damage_resolved.disconnect(_on_damage_resolved)
	if EventBus.direct_health_lost.is_connected(_on_direct_health_lost):
		EventBus.direct_health_lost.disconnect(_on_direct_health_lost)
	if EventBus.enemy_spawned.is_connected(_on_enemy_spawned):
		EventBus.enemy_spawned.disconnect(_on_enemy_spawned)
	if EventBus.enemy_killed.is_connected(_on_enemy_killed):
		EventBus.enemy_killed.disconnect(_on_enemy_killed)
	if is_instance_valid(ability_controller) and ability_controller.cast_prepared.is_connected(_on_cast_prepared):
		ability_controller.cast_prepared.disconnect(_on_cast_prepared)
	if is_instance_valid(enemy_spawner) and enemy_spawner.wave_started.is_connected(_on_wave_started):
		enemy_spawner.wave_started.disconnect(_on_wave_started)


func _belongs_to_battle(node: Variant) -> bool:
	return is_instance_valid(node) and is_instance_valid(battlefield) and battlefield.is_ancestor_of(node)


func _on_damage_resolved(data: DamageData, health_lost: float) -> void:
	if model == null or not model.running or data == null or not _belongs_to_battle(data.target):
		return
	if data.target == player:
		model.record_received(health_lost)
		if health_lost > 0 and player.current_health <= 0:
			model.fatal_hit = _fatal_description(data)
	if not data.target.is_in_group("enemy") or data.target.is_player_side():
		return
	if data.source == player and is_instance_valid(player):
		model.record_output(health_lost)
	elif _is_owned_summon(data.source):
		model.record_output(health_lost, true)


func _on_direct_health_lost(actor: Entity, amount: float, reason: StringName) -> void:
	if model != null and model.running and is_instance_valid(actor) and actor == player:
		model.record_health_loss(amount, str(reason))
		if amount > 0 and actor.current_health <= 0:
			model.fatal_hit = "生命流失"


func _on_break(enemy: Entity, breaker: Entity, _data: DamageData) -> void:
	if model.running and _belongs_to_battle(enemy) and (breaker == player or _is_owned_summon(breaker)):
		model.poise_breaks += 1


func _fatal_description(data: DamageData) -> String:
	var source := data.source
	if not is_instance_valid(source):
		return "伤害来源不明"
	var label := "敌方单位" if source.is_enemy_side() else "其他伤害"
	if source == player:
		label = "自身伤害"
	elif source.stats_controller != null and source.stats_controller.stats_data != null:
		var enemy_name := source.stats_controller.stats_data.entity_name
		if not enemy_name.is_empty():
			label = enemy_name
	var controller := source.get_node_or_null("AbilityController") as AbilityController
	if controller != null and data.source_ability_id != &"":
		for ability: Ability in controller.abilities:
			if is_instance_valid(ability) and ability.id == data.source_ability_id and not ability.ability_name.is_empty():
				return "%s · %s" % [label, ability.ability_name]
	return label


## 沿召唤者链追溯到本玩家，不把地图动物、其他友军或敌人自伤记作玩家输出。
func _is_owned_summon(source: Variant) -> bool:
	var current: Variant = source
	var visited: Dictionary = {}
	for depth: int in range(8):
		if not is_instance_valid(current) or visited.has(current.get_instance_id()):
			return false
		if current == player:
			return depth > 0
		visited[current.get_instance_id()] = true
		if not current.has_method("get_summoner"):
			return false
		var summoner: Variant = current.call("get_summoner")
		if not is_instance_valid(summoner):
			return false
		current = summoner
	return false


func _on_enemy_spawned(enemy: Entity) -> void:
	if model == null or not model.running or not _belongs_to_battle(enemy) or enemy.is_player_side():
		return
	var id: int = enemy.get_instance_id()
	if model.enemies.has(id):
		return
	model.record_enemy_spawn(id)
	enemy.tree_exiting.connect(_on_enemy_left.bind(id), CONNECT_ONE_SHOT)


func _on_enemy_killed(enemy: Entity, killer: Entity) -> void:
	if not _belongs_to_battle(enemy) or model == null or not model.running:
		return
	_on_enemy_spawned(enemy)
	var by_player: bool = is_instance_valid(player) and killer == player
	model.record_enemy_killed(enemy.get_instance_id(), by_player or _is_owned_summon(killer))


func _on_enemy_left(id: int) -> void:
	if model != null:
		model.record_enemy_left(id)


func _on_cast_prepared(context: AbilityContext) -> void:
	if model == null or not model.running or context == null or context.caster != player:
		return
	var ability: Ability = context.ability
	if not is_instance_valid(ability):
		return
	var key: String = str(ability.id)
	if key.is_empty():
		key = ability.scene_file_path if not ability.scene_file_path.is_empty() else str(ability.name)
	var label: String = ability.ability_name if not ability.ability_name.is_empty() else str(ability.name)
	model.record_cast(key, label, context.cast_record.is_basic_attack)


func _on_wave_started(index: int) -> void:
	if model != null and model.running:
		model.current_wave = index + 1
