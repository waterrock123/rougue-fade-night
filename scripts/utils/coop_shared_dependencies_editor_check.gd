## 共享输入、恢复算法与房主回能回归，不启动游戏，不接触存档。
extends "res://scripts/utils/coop_reuse_editor_check.gd"


func _check_combat() -> void:
	super._check_combat()
	_check_regeneration()
	_check_shared_input()
	_check_single_regeneration()


func _check_regeneration() -> void:
	var profiles: Dictionary = CoopSkillCatalog.regeneration_profiles([{ "peer_id": 1, "character_id": "warrior" }, {"peer_id": 22, "character_id": "wizard"}])
	_check(profiles[1]["amount"] == 8.0 and profiles[22]["amount"] == 18.0, "角色回能复用基础回能加智力公式")
	var model: CoopCombatState = _model()
	model.skills.regen_profiles = profiles
	model.skills.energy[1] = 0.0
	model.skills.energy[22] = 0.0
	model.regenerate_energy(4.99)
	_check(model.skills.energy[1] == 0.0, "恢复间隔前不提前回能")
	model.regenerate_energy(0.01)
	_check(model.skills.energy[1] == 8.0 and model.skills.energy[22] == 18.0, "房主按与单人相同的5秒周期恢复")
	model.regenerate_energy(10.0)
	_check(model.skills.energy[1] == 24.0 and model.skills.energy[22] == 30.0, "较大时间步补足周期且不超过上限")
	model.skills.energy[1] = 0.0
	model.tick(2.0)
	_check(model.skills.energy[1] == 0.0, "客户端使用的普通冷却tick不会自行回能")
	model.apply_damage(true, 1, 30.0)
	model.regenerate_energy(1.0)
	_check(model.skills.energy[1] == 0.0, "倒地角色不会恢复能量")
	model.apply_damage(true, 22, 30.0)
	model.skills.energy[22] = 0.0
	model.regenerate_energy(3.0)
	_check(model.skills.energy[22] == 0.0, "结算后不继续恢复")
	model.begin([1, 22])
	_check(model.skills.regen_elapsed.is_empty() and model.skills.regen_profiles.is_empty(), "重开清空旧恢复计时和角色配置")
	var result: Dictionary = EnergyRegeneration.advance(29, 30, 0, 0.5, 0.5, 18)
	_check(result["energy"] == 30.0 and result["elapsed"] == 0.0, "满能量不积累下一次爆发恢复")
	result = EnergyRegeneration.advance(2, 30, 0, NAN, 0.5, 18)
	_check(result["energy"] == 2.0, "异常时间步不会污染资源")


func _check_shared_input() -> void:
	var input: SkillInputSnapshot = SkillInputSnapshot.from_directions(Vector2(10, 20), Vector2(9, 0), Vector2(0, -10))
	_check(input.aim_position == Vector2(11, 20) and input.movement == Vector2.UP, "输入快照正规化联机方向")
	_check(SkillInputSnapshot.resolve_direction(input.movement, Vector2.RIGHT, Vector2.LEFT) == Vector2.UP, "移动优先的规则共享")
	_check(SkillInputSnapshot.resolve_direction(Vector2.ZERO, Vector2.RIGHT, Vector2.LEFT) == Vector2.RIGHT, "无移动输入时按瞄准方向")
	_check(SkillInputSnapshot.resolve_direction(Vector2.ZERO, Vector2.ZERO, Vector2.LEFT) == Vector2.LEFT, "无瞄准时回退角色朝向")
	var script: GDScript = GDScript.new()
	script.source_code = "@tool\nextends RefCounted\nvar input_snapshot: SkillInputSnapshot\nvar caster: Node2D\n" + _source("res://scripts/ability/core/ability_context.gd", "get_aim_position") + "\n\n" + _source("res://scripts/ability/core/ability_context.gd", "get_movement_direction")
	_check(script.reload() == OK, "实际AbilityContext输入适配方法可隔离编译")
	var context: RefCounted = script.new()
	context.set("input_snapshot", input)
	_check(context.call("get_aim_position") == Vector2(11, 20), "注入输入后不需要本机相机或施法实体即可取得瞄准")
	_check(context.call("get_movement_direction", &"unused_a", &"unused_b", &"unused_c", &"unused_d") == Vector2.UP, "注入输入不读取本机InputMap")
	var actor: Node2D = Node2D.new()
	actor.position = Vector2(100, 100)
	context.set("caster", actor)
	_check(context.call("get_aim_position") == Vector2(101, 100), "方向快照不会因施法者位移而反转瞄准")
	actor.free()


func _check_single_regeneration() -> void:
	var script: GDScript = GDScript.new()
	var code: String = "@tool\nextends RefCounted\nvar current_energy: float = 0.0\nvar max_energy: float = 30.0\nvar energy_timer: float = 0.0\nvar energy_region_freq: float = 0.5\nvar energy_region_tick_value: float = 8.0\nvar stats_controller: Node\nvar notices: int = 0\nfunc notify_energy(_a: float, _b: float) -> void:\n\tnotices += 1\n"
	var source: String = FileAccess.get_file_as_string("res://scripts/entity/player.gd")
	code += "var energy_recovery_rules: EnergyRecoveryRules = preload(\"res://custom_resource/player_energy_recovery.tres\")\n"
	var start: int = source.find("func _handle_region_energy(")
	var end: int = source.find("func toggle_bag(", start)
	code += source.substr(start, end - start).replace("EventBus.player_energy_changed.emit", "notify_energy")
	script.source_code = code
	_check(script.reload() == OK, "实际单人恢复方法可隔离编译")
	if not script.can_instantiate(): return
	var player: RefCounted = script.new()
	player.call("_handle_region_energy", 4.99)
	_check(player.get("current_energy") == 0.0 and player.get("notices") == 0, "单人不足周期不恢复也不多发UI通知")
	player.call("_handle_region_energy", 0.01)
	_check(player.get("current_energy") == 8.0 and player.get("notices") == 1, "单人通过共享算法恢复并保留UI通知")
	player.call("_handle_region_energy", 20.0)
	_check(player.get("current_energy") == 30.0, "单人大时间步补足恢复但不溢出")
