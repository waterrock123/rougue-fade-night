## 房主的投射/抛射环境适配。组件决定数量方向，原Manifest提供规则，所有命中仍走Entity.apply_damage。
class_name CoopManifestRuntime
extends RefCounted

const LIMIT: int = CoopManifestProfile.NORMAL_LIMIT
const InjectionImpact = preload("res://scripts/hub/coop_injection_impact.gd")
var rows: Dictionary = {}
var serial: int = 0
var targets: Dictionary = {}
var players: Dictionary = {}
var player_protected: Callable
var profile_factory: Callable
var sound_rows: Array[Dictionary] = []
var sound_serial: int = 0


func normal_count() -> int:
	return rows.size() - _spore_count()


func _spore_count() -> int:
	var count: int = 0
	for row: Dictionary in rows.values():
		if row.get("profile", {}).get("kind", -1) in [CoopManifestProfile.RING_SPORE, CoopManifestProfile.LANDING_SPORE]: count += 1
	return count


func launch(scene: PackedScene, context: AbilityContext, origin: Vector2, direction: Vector2, multiplier: float = 1.0, overrides: Dictionary = {}, prepared_profile: Dictionary = {}, locked_target: Variant = null) -> bool:
	if not context.is_caster_action_valid(): return false
	var profile: Dictionary = prepared_profile if not prepared_profile.is_empty() else CoopManifestProfile.build(scene, overrides, multiplier, profile_factory)
	if profile.is_empty(): return false
	if profile["kind"] in [CoopManifestProfile.RING_SPORE, CoopManifestProfile.LANDING_SPORE]:
		if _spore_count() >= CoopManifestProfile.SPORE_LIMIT: return false
	elif normal_count() >= LIMIT: return false
	if profile["kind"] in [7, CoopManifestProfile.INJECTION_KIND] and not context.caster.is_player_side(): return false
	if profile["kind"] in CoopManifestProfile.ENEMY_ONLY and not context.caster.is_enemy_side(): return false
	if profile["kind"] == 4 and not profile.has("animation_duration"): return false
	var target: Vector2 = context.get_target_positon(0) if not context.targets.is_empty() else context.get_aim_position()
	if locked_target is Vector2: target = locked_target
	var offset: Vector2 = target - origin
	if profile["kind"] == 1: target = origin + offset.limit_length(maxf(profile.get("max_range", 0.0), 0.0))
	var flight: AbilityContext = AbilityContext.new(context.caster, null)
	flight.bind_execution_scope(context.execution_scope)
	flight.execution_version = context.execution_version
	flight.caster_action_version = context.caster_action_version
	flight.element_tags = context.element_tags.duplicate()
	flight.cast_record = context.cast_record
	flight.projectile_damage_multiplier = context.projectile_damage_multiplier
	serial += 1
	rows[serial] = {"profile": profile, "context": flight, "start": origin, "target": target,
		"position": origin, "direction": direction.normalized(), "elapsed": 0.0, "distance": 0.0, "phase": "fly", "hits": {},
		"ability_id": context.ability.id if is_instance_valid(context.ability) else &"", "slot": context.ability.runtime_slot_index if is_instance_valid(context.ability) else -1}
	return true


func launch_ring(scene: PackedScene, context: AbilityContext, radius: float, directions: Array[Vector2], factory: Callable) -> void:
	var profile: Dictionary = CoopManifestProfile.build(scene, {}, 1.0, factory)
	if profile.get("kind", -1) != CoopManifestProfile.RING_SPORE: return
	var origin: Vector2 = context.caster.global_position
	var space: PhysicsDirectSpaceState2D = context.caster.get_world_2d().direct_space_state
	for direction: Vector2 in directions:
		var point: Vector2 = origin + direction * radius
		var ray: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(origin, point, profile.get("world_collision_mask", 1))
		ray.hit_from_inside = true
		if space.intersect_ray(ray).is_empty(): launch(scene, context, point, direction, 1.0, {}, profile)


func tick(delta: float) -> void:
	for index: int in range(sound_rows.size() - 1, -1, -1):
		sound_rows[index]["elapsed"] += maxf(delta, 0.0)
		if sound_rows[index]["elapsed"] >= 0.5: sound_rows.remove_at(index)
	for id: int in rows.keys():
		var row: Dictionary = rows[id]
		var context: AbilityContext = row["context"]
		# 飞出的实体不依赖已完成/释放的Ability节点，但仍受战斗作用域和施法者死亡限制。
		if not is_instance_valid(context.caster) or context.caster.is_dead or (context.execution_scope != null and not context.execution_scope.allows(context.execution_version)):
			rows.erase(id)
			continue
		row["elapsed"] += delta
		if row["profile"]["kind"] == CoopManifestProfile.LANDING_SPORE:
			_step_landing(id, row, delta)
			continue
		if row["phase"] == "hit":
			if row["elapsed"] >= row["profile"].get("hit_duration", 0.2): rows.erase(id)
			continue
		if row["profile"]["kind"] == 1: _step_arc(id, row)
		elif row["profile"]["kind"] == 4: _step_hitbox(id, row)
		else: _step_projectile(id, row, delta)


func _step_landing(id: int, row: Dictionary, delta: float) -> void:
	var p: Dictionary = row["profile"]
	var context: AbilityContext = row["context"]
	var impact: bool = row["phase"] == "fly"
	if impact:
		if not context.is_caster_action_valid():
			rows.erase(id)
			return
		var progress: float = clampf(row["elapsed"] / maxf(p["flight_time"], 0.01), 0.0, 1.0)
		row["position"] = (row["start"] as Vector2).lerp(row["target"], progress)
		if progress < 1.0: return
		row["phase"] = "hit"
		row["elapsed"] = 0.0
	else:
		if row["elapsed"] >= p["area_duration"]:
			rows.erase(id)
			return
		row["status_wait"] = float(row.get("status_wait", 0.0)) - delta
		if row["status_wait"] > 0.0: return
	row["status_wait"] = maxf(p["status_interval"], 0.05)
	for target: Entity in _overlaps(row, row["position"]):
		if impact: _damage(row, target)
		if not target.is_dead and p["status_data"] != null:
			target.status_controller.add_status(p["status_data"], context.caster, "coop_landing_%d" % id, 1, p["status_duration"])


## 各判定帧重新查询真实碰撞；单帧去重，多帧仍可命中同一人，卡帧不会漏掉判定。
func _step_hitbox(id: int, row: Dictionary) -> void:
	var profile: Dictionary = row["profile"]
	for index: int in range(profile["damage_times"].size()):
		if row["hits"].has(index) or float(row["elapsed"]) < float(profile["damage_times"][index]): continue
		row["hits"][index] = true
		var overlaps: Array[Entity] = _overlaps(row, row["position"])
		for target: Entity in overlaps: _damage(row, target)
		if not overlaps.is_empty(): _record_hit_sound(row, row["position"])
	if float(row["elapsed"]) >= float(profile["animation_duration"]): rows.erase(id)


func _step_arc(_id: int, row: Dictionary) -> void:
	var progress: float = clampf(row["elapsed"] / maxf(row["profile"].get("flight_time", 0.45), 0.01), 0, 1)
	row["position"] = (row["start"] as Vector2).lerp(row["target"], progress)
	if progress < 1: return
	for target: Entity in _overlaps(row, row["position"]): _damage(row, target)
	row["phase"] = "hit"
	row["elapsed"] = 0.0


func _step_projectile(id: int, row: Dictionary, delta: float) -> void:
	var profile: Dictionary = row["profile"]
	var length: float = minf(maxf(profile.get("speed", 0.0), 0.0) * delta, maxf(profile.get("max_distance", 0.0) - row["distance"], 0.0))
	var start: Vector2 = row["position"]
	var end: Vector2 = start + row["direction"] * length
	var source: Entity = row["context"].caster
	var blocked: bool = false
	if profile.get("blocked_by_world", true) and source.is_inside_tree():
		var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(start, end, profile.get("world_collision_mask", 1))
		if profile["kind"] == CoopManifestProfile.INJECTION_KIND: query.hit_from_inside = true
		var collision: Dictionary = source.get_world_2d().direct_space_state.intersect_ray(query)
		if not collision.is_empty():
			end = collision["position"]
			blocked = true
	# 按原碰撞形状分段扫掠；只有注射弹可以命中存活队友。
	var steps: int = maxi(ceili(start.distance_to(end) / 4.0), 1)
	for step: int in range(steps + 1):
		var point: Vector2 = start.lerp(end, float(step) / steps)
		for target: Entity in _overlaps(row, point):
			if row["hits"].has(target.get_instance_id()): continue
			row["hits"][target.get_instance_id()] = true
			if profile["kind"] == CoopManifestProfile.INJECTION_KIND:
				InjectionImpact.apply(source, target as CoopAuthorityEntity, profile)
				rows.erase(id)
				return
			_damage(row, target)
			_record_hit_sound(row, point)
			if not profile.get("is_penetrate", false):
				row["position"] = point
				row["phase"] = "hit"
				row["elapsed"] = 0.0
				return
	row["position"] = end
	row["distance"] += start.distance_to(end)
	# 动画投射物撞墙播放原命中收尾；仅到达最远距离仍直接消失。
	if blocked and profile.get("animated_projectile", false):
		row["phase"] = "hit"
		row["elapsed"] = 0.0
	elif blocked or row["distance"] >= profile.get("max_distance", 0.0): rows.erase(id)


func _overlaps(row: Dictionary, position: Vector2) -> Array[Entity]:
	var result: Array[Entity] = []
	var context: AbilityContext = row["context"]
	if not is_instance_valid(context.caster) or not context.caster.is_inside_tree(): return result
	var profile: Dictionary = row["profile"]
	var query: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
	query.shape = profile["shape"]
	query.transform = Transform2D((row["direction"] as Vector2).angle() if profile["kind"] != 1 else 0.0, position) * profile["shape_transform"]
	var enemy_source: bool = not context.caster.is_player_side()
	var injection: bool = profile["kind"] == CoopManifestProfile.INJECTION_KIND
	query.collision_mask = 6 if injection else (2 if enemy_source else 4)
	var candidates: Dictionary = players if enemy_source else targets
	var hits: Array[Dictionary] = context.caster.get_world_2d().direct_space_state.intersect_shape(query, 64)
	if injection:
		var matches: Array[Entity] = _resolve_overlaps(hits, players, row, position, false)
		matches.append_array(_resolve_overlaps(hits, targets, row, position, false))
		matches.sort_custom(func(a: Entity, b: Entity) -> bool:
			return a.global_position.distance_squared_to(position) < b.global_position.distance_squared_to(position)
		)
		return matches
	return _resolve_overlaps(hits, candidates, row, position, enemy_source)


## 本次查询临时建立身体索引，保持物理命中顺序；不跨帧缓存，避免召唤/释放后串线。
func _resolve_overlaps(hits: Array[Dictionary], candidates: Dictionary, row: Dictionary, position: Vector2, enemy_source: bool) -> Array[Entity]:
	var result: Array[Entity] = []
	if hits.is_empty(): return result
	var index: Dictionary = {}
	for hit: Dictionary in hits:
		var collider: Variant = hit.get("collider")
		if is_instance_valid(collider): index[collider.get_instance_id()] = []
	if index.is_empty(): return result
	for id: int in candidates:
		var raw: Variant = candidates[id]
		if not is_instance_valid(raw) or not raw is CoopAuthorityEntity: continue
		if not is_instance_valid(raw.body): continue
		var key: int = raw.body.get_instance_id()
		if index.has(key): index[key].append(id)
	var seen: Dictionary = {}
	for hit: Dictionary in hits:
		var collider: Variant = hit.get("collider")
		if not is_instance_valid(collider): continue
		for id: int in index.get(collider.get_instance_id(), []):
			var raw: Variant = candidates.get(id)
			if not is_instance_valid(raw) or not raw is CoopAuthorityEntity: continue
			var target: CoopAuthorityEntity = raw
			if seen.has(target.get_instance_id()) or target.body != collider: continue
			if enemy_source and player_protected.is_valid() and player_protected.call(id): continue
			if row["profile"]["kind"] == CoopManifestProfile.INJECTION_KIND:
				if target == row["context"].caster or target.is_dead or target.health_loss_blocked or target.current_health <= 0.0: continue
				if target.is_enemy_side() and not target.can_be_targeted(): continue
			elif not target.can_be_targeted(): continue
			if _hit_visible(row, position, target):
				seen[target.get_instance_id()] = true
				result.append(target)
	return result


## 弹体中心先撞墙时，宽碰撞盒不能透过墙面命中另一侧的目标。
func _hit_visible(row: Dictionary, point: Vector2, target: Entity) -> bool:
	var profile: Dictionary = row["profile"]
	if profile["kind"] in [1, 4, CoopManifestProfile.LANDING_SPORE] or not profile.get("blocked_by_world", true): return true
	var source: Entity = row["context"].caster
	var ray: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(point, target.global_position, profile.get("world_collision_mask", 1))
	ray.hit_from_inside = true
	return source.get_world_2d().direct_space_state.intersect_ray(ray).is_empty()


func _damage(row: Dictionary, target: Entity) -> void:
	var context: AbilityContext = row["context"]
	var p: Dictionary = row["profile"]
	var ability_id: StringName = row["ability_id"]
	var slot: int = row["slot"]
	var event: DamageData = DamageData.create(p["damage"] * context.projectile_damage_multiplier, p["damage_types"], p["tags"], context.caster, target, p["can_crit"], p.get("scaling_rule"), ability_id, slot, p["poise_damage"])
	context.stamp_damage_elements(event)
	target.apply_damage(event)
	if target.is_dead: return
	var arc: bool = p["kind"] == 1
	var status: StatusData = p.get("impact_status" if arc else "on_hit_status") as StatusData
	var chance: float = 1.0 if arc else clampf(p.get("on_hit_status_chance", 0.0) + context.caster.stats_controller.get_stat("luck") * p.get("luck_chance_bonus_per_point", 0.0), 0, 1)
	if status != null and randf() < chance:
		target.status_controller.add_status(status, context.caster, "coop_manifest", p.get("impact_status_stacks" if arc else "on_hit_status_stacks", 1), p.get("impact_status_duration_override" if arc else "on_hit_status_duration_override", INF))


func snapshot(player_entities: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for id: int in rows:
		var row: Dictionary = rows[id]
		var owner_id: Variant = player_entities.find_key(row["context"].caster)
		if owner_id == null:
			var enemy: Variant = targets.find_key(row["context"].caster)
			if enemy == null: continue
			owner_id = -int(enemy) - 1
		var peer: int = int(owner_id)
		var p: Dictionary = row["profile"]
		result.append({"id": id, "owner": peer, "kind": p["kind"], "position": row["position"], "direction": row["direction"], "phase": row["phase"], "elapsed": row["elapsed"], "scale": p["scale"]})
		if p["kind"] == CoopManifestProfile.LANDING_SPORE: result.back()["target"] = row["target"]
	return result


## 保留已发生的命中声音，即使穿透弹本帧到达最远距离也不会丢失反馈。
func _record_hit_sound(row: Dictionary, point: Vector2) -> void:
	if row["profile"].get("hit_sound") == null or sound_rows.size() >= 32: return
	sound_serial += 1
	sound_rows.append({"id": sound_serial, "kind": row["profile"]["kind"], "position": point, "elapsed": 0.0})


func sound_snapshot() -> Array[Dictionary]:
	return sound_rows.duplicate(true)


