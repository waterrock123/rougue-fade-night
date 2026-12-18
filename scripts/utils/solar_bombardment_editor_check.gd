extends "res://scripts/utils/celestial_relics_editor_check.gd"


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	_check_resources()
	_check_targets()
	_check_bombardment()
	_check_kill_growth()
	_check_solar_radius()
	_check_visual_clock()
	print("SOLAR: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_solar_radius() -> void:
	var scene: PackedScene = load("res://scenes/ability/manifest/solar_bombardment_manifest.tscn")
	var zone: Node = scene.instantiate()
	_check(zone.get("radius") == 96.0 and zone.get("field_radius") == 72.0, "轰击96，余晖72")
	_check(zone.has_node("SolarVisual"), "生产场景已接入特效")
	zone.free()
	var query: GDScript = _fixture("@tool\nextends RefCounted\nvar last_radius: float = 0.0\nfunc nearby_enemies(_source, _point, radius):\n\tlast_radius = radius\n\treturn []\nfunc nearby_allies(_source, _point, radius):\n\tlast_radius = radius\n\treturn []\n")
	var header: String = "@tool\nextends RefCounted\nvar radius: float = 96.0\nvar field_radius: float = 72.0\nvar source = null\nvar global_position: Vector2 = Vector2.ZERO\nvar TARGETS: RefCounted\nfunc _battle_is_live() -> bool:\n\treturn true\nfunc _source_stat(_key) -> float:\n\treturn 5.0\n"
	var code: String = header + _function_source(SUN, "damage_radius") + "\n" + _function_source(SUN, "_damage_enemies") + "\n" + _function_source(SUN, "_apply_field_tick")
	var script: GDScript = _fixture(code)
	if script != null and query != null:
		var live: RefCounted = script.new()
		var targets: RefCounted = query.new()
		live.set("TARGETS", targets)
		live.call("_damage_enemies", 10.0, false)
		_check(targets.get("last_radius") == 96.0, "实际轰击查询保留96")
		live.call("_damage_enemies", 10.0, true)
		_check(targets.get("last_radius") == 72.0, "实际持续伤害查询72")
		live.call("_apply_field_tick")
		_check(targets.get("last_radius") == 72.0, "领域每跳使用72")
		_check(FileAccess.get_file_as_string(SUN).contains("nearby_allies(source, global_position, field_radius)"), "治疗共用领域半径")
	for key: String in ["solar_smite", "solar_crown"]:
		var frames: SpriteFrames = PixelfxLibrary.frames(key)
		_check(frames != null and frames.get_frame_count(&"default") >= 40, key + " 原生图集加载")
	_check((load("res://scripts/vfx/solar_bombardment_visual.gd") as GDScript).reload() == OK, "生产表现编译")
	_check(load("res://scenes/ability/solar_bombardment_preview.tscn") != null, "独立预览加载")


func _check_visual_clock() -> void:
	var script: GDScript = _fixture("@tool\nextends Node2D\nvar elapsed: float = 0.0\nvar warning_time: float = 0.35\nvar radius: float = 96.0\nvar field_radius: float = 72.0\nvar field_seconds: int = 5\n")
	var host: Node2D = script.new()
	root.add_child(host)
	var visual: Node2D = (load("res://scripts/vfx/solar_bombardment_visual.gd") as GDScript).new()
	host.add_child(visual)
	host.set("elapsed", 0.2)
	visual.call("_process", 0.0)
	_check(visual.get("smite").visible and visual.get("crown").visible, "预警实际展示太阳和落点")
	var before: int = visual.get("smite").frame
	host.set("elapsed", 0.4)
	visual.call("_process", 0.0)
	_check(visual.get("smite").frame > before, "越过原0.35秒按时采样轰击")
	host.set("elapsed", 3.0)
	visual.call("_process", 0.0)
	_check(not visual.get("smite").visible and not visual.get("crown").visible, "冲击结束仅保留领域")
	_check(host.get("field_radius") == 72.0 and host.get("elapsed") == 3.0, "表现不修改业务时钟或作用范围")
	host.free()
