## 普攻音效读取原技能的配置；每端按动作序号各播放一次，不重新运行伤害组件。
class_name CoopBasicSoundPresenter
extends RefCounted

var swings: Dictionary = {}
var impacts: Dictionary = {}
var sound_receiver: Callable
var configs: Dictionary = {}


func push(actions: Dictionary, actors: Dictionary) -> void:
	for id: int in actions:
		var row: Dictionary = actions[id]
		if row["skill_id"] != "warrior_slash" or float(row["remaining"]) <= 0.0: continue
		var actor: Variant = actors.get(id)
		if not is_instance_valid(actor): continue
		var serial: int = row["serial"]
		if serial > int(swings.get(id, 0)):
			swings[id] = serial
			_play("swing", actor.global_position)
		if row.get("impact", false) and serial > int(impacts.get(id, 0)):
			impacts[id] = serial
			_play("impact", actor.global_position)


func _play(kind: String, position: Vector2) -> void:
	if configs.is_empty():
		var source: Node = (load("res://scenes/ability/slash_ability.tscn") as PackedScene).instantiate()
		configs["swing"] = source.get_node("PlaySound").get("audio_config")
		configs["impact"] = source.get_node("DealDamageGroup/AbilityDealDamage/PlayImpactSound").get("audio_config")
		source.free()
	if sound_receiver.is_valid(): sound_receiver.call(configs[kind], position)
	elif not Engine.is_editor_hint(): AudioController.play(configs[kind], position)
