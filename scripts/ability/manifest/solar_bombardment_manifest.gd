extends AbilityManifest

const TARGETS := preload("res://scripts/relic/combat_relic_targets.gd")
const FLASH_TIME := 0.28

@export_range(12.0, 400.0, 1.0) var radius: float = 96.0
## 余晖领域独立于首次轰击；治疗与持续伤害共同使用此半径。
@export_range(12.0, 400.0, 1.0) var field_radius: float = 72.0
@export_range(0.0, 2.0, 0.01) var warning_time: float = 0.35
@export_range(1, 20, 1) var field_seconds: int = 5
@export var base_damage: float = 50.0
@export var strength_multiplier: float = 2.0
@export var intelligence_multiplier: float = 2.0

var source: Entity
var elapsed: float = 0.0
var ticks: int = 0
var impacted: bool = false
var impact_damage: float = 0.0


func activate(context: AbilityContext) -> void:
	source = context.caster
	impact_damage = bombardment_damage(_source_stat(&"strength"), _source_stat(&"intelligence"))
	queue_redraw()


func bombardment_damage(strength: float, intelligence: float) -> float:
	return base_damage + strength * strength_multiplier + intelligence * intelligence_multiplier


func _physics_process(delta: float) -> void:
	if not _battle_is_live():
		queue_free()
		return
	elapsed += delta
	var field_age := elapsed - warning_time
	if field_age >= 0.0 and not impacted:
		impacted = true
		_damage_enemies(impact_damage, false)
	while ticks < field_seconds and field_age >= float(ticks + 1) and _battle_is_live():
		ticks += 1
		_apply_field_tick()
	if field_age >= float(field_seconds) or not _battle_is_live():
		queue_free()
		return
	queue_redraw()


func _apply_field_tick() -> void:
	var healing := _source_stat(&"intelligence")
	if healing > 0.0:
		for ally: Entity in TARGETS.nearby_allies(source, global_position, field_radius):
			if is_instance_valid(ally):
				ally.apply_heal(healing)
	_damage_enemies(_source_stat(&"strength"), true)


func _damage_enemies(amount: float, periodic: bool) -> void:
	if amount <= 0.0 or not _battle_is_live():
		return
	var tags: Array[String] = ["relic", "aoe", "fire", "solar_bombardment"]
	if periodic:
		tags.append("periodic")
	for enemy: Entity in TARGETS.nearby_enemies(source, global_position, damage_radius(periodic)):
		if not _battle_is_live():
			break
		if not is_instance_valid(enemy) or enemy.is_queued_for_deletion() or not enemy.can_be_targeted():
			continue
		var hit := DamageData.create(amount, [DamageData.DamageType.FIRE], tags, source, enemy, false)
		hit.allow_skill_procs = false
		enemy.apply_damage(hit)


func _source_stat(stat: StringName) -> float:
	return source.stats_controller.get_stat(stat) if is_instance_valid(source) and is_instance_valid(source.stats_controller) else 0.0


func damage_radius(periodic: bool) -> float:
	return field_radius if periodic else radius


func _battle_is_live() -> bool:
	return EventBus.is_battle_active and is_instance_valid(source) and source.is_inside_tree() \
		and not source.is_dead and not source.is_queued_for_deletion()


func _draw() -> void:
	if has_node("SolarVisual") and PixelfxLibrary.enabled("solar_smite"): return
	var field_age := elapsed - warning_time
	if field_age < 0.0:
		var windup := clampf(elapsed / maxf(warning_time, 0.01), 0.0, 1.0)
		draw_circle(Vector2.ZERO, radius, Color(1.0, 0.64, 0.19, 0.09 + windup * 0.11))
		draw_arc(Vector2.ZERO, radius, 0.0, TAU, 42, Color("#ffd681"), 2.0, true)
		return
	var flash := clampf(1.0 - field_age / FLASH_TIME, 0.0, 1.0)
	draw_circle(Vector2.ZERO, field_radius, Color(1.0, 0.54, 0.12, 0.15 + flash * 0.40))
	draw_arc(Vector2.ZERO, field_radius, 0.0, TAU, 42, Color(1.0, 0.71, 0.25, 0.72 + flash * 0.28), 2.0, true)
	if flash > 0.0:
		draw_line(Vector2(0.0, -radius * 1.8), Vector2.ZERO, Color(1.0, 0.61, 0.12, flash * 0.70), 28.0, true)
		draw_line(Vector2(0.0, -radius * 1.8), Vector2.ZERO, Color(1.0, 0.97, 0.73, flash), 9.0, true)
		draw_circle(Vector2.ZERO, radius * 0.28, Color(1.0, 0.96, 0.76, flash))
