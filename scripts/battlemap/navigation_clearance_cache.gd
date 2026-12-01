## 地图共享的体型导航缓存。半格精度保留窄通道，不给每只怪物单独复制一张网格。
@tool
class_name NavigationClearanceCache
extends RefCounted

const RESOLUTION: int = 2
const MAX_PROFILES: int = 6
var profiles: Dictionary = {}
var overflow_profile: Vector2i = Vector2i(-1, -1)


func clear() -> void:
	profiles.clear()
	overflow_profile = Vector2i(-1, -1)


func get_grid(base: AStarGrid2D, half_extents: Vector2) -> AStarGrid2D:
	# 向上按一像素归并，相同体型复用；不会为了省缓存把大身体当小身体。
	var key: Vector2i = Vector2i(ceili(maxf(half_extents.x, 0.0)), ceili(maxf(half_extents.y, 0.0)))
	if profiles.has(key):
		return profiles[key] as AStarGrid2D
	if profiles.size() >= MAX_PROFILES:
		# 超过预算只让一个备用体型向上扩张，不能在多种怪物轮询时反复淘汰/重建网格。
		if overflow_profile.x < 0:
			overflow_profile = profiles.keys()[profiles.size() - 1]
		key = overflow_profile.max(key)
		if profiles.has(key):
			return profiles[key] as AStarGrid2D
		profiles.erase(overflow_profile)
		overflow_profile = key
	var grid: AStarGrid2D = _build_grid(base, Vector2(key))
	profiles[key] = grid
	return grid


func _build_grid(base: AStarGrid2D, half_extents: Vector2) -> AStarGrid2D:
	var grid: AStarGrid2D = AStarGrid2D.new()
	grid.region = Rect2i(base.region.position * RESOLUTION, base.region.size * RESOLUTION)
	grid.cell_size = base.cell_size / float(RESOLUTION)
	grid.offset = grid.cell_size
	grid.diagonal_mode = base.diagonal_mode
	grid.update()
	var bounds: Rect2 = Rect2(Vector2(base.region.position) * base.cell_size, Vector2(base.region.size) * base.cell_size)
	for y: int in range(grid.region.position.y, grid.region.end.y):
		for x: int in range(grid.region.position.x, grid.region.end.x):
			var cell: Vector2i = Vector2i(x, y)
			# 保留原瓦片格心，再插入半格点；一格宽、身体确实能通过的路不会被采样丢掉。
			var center: Vector2 = (Vector2(cell) + Vector2.ONE) * grid.cell_size
			var coarse: Vector2i = Vector2i((center / base.cell_size).floor()).min(base.region.end - Vector2i.ONE)
			var inside: bool = center.x - half_extents.x >= bounds.position.x and center.y - half_extents.y >= bounds.position.y
			inside = inside and center.x + half_extents.x <= bounds.end.x and center.y + half_extents.y <= bounds.end.y
			grid.set_point_solid(cell, not inside or base.is_point_solid(coarse))
			grid.set_point_weight_scale(cell, base.get_point_weight_scale(coarse))
	for y: int in range(base.region.position.y, base.region.end.y):
		for x: int in range(base.region.position.x, base.region.end.x):
			if base.is_point_solid(Vector2i(x, y)):
				_stamp_clearance(grid, Vector2i(x, y), base.cell_size, half_extents)
	return grid


## 身体中心不能进入“障碍形状＋半个身体”的范围；附近再提高代价，减少贴边。
func _stamp_clearance(grid: AStarGrid2D, cell: Vector2i, cell_size: Vector2, half_extents: Vector2) -> void:
	var obstacle: Rect2 = Rect2(Vector2(cell) * cell_size, cell_size)
	var margin: Vector2 = half_extents + cell_size * 0.5
	var begin: Vector2i = Vector2i((obstacle.position - margin) / grid.cell_size).max(grid.region.position)
	var end: Vector2i = Vector2i((obstacle.end + margin) / grid.cell_size).min(grid.region.end - Vector2i.ONE)
	for y: int in range(begin.y, end.y + 1):
		for x: int in range(begin.x, end.x + 1):
			var point: Vector2i = Vector2i(x, y)
			var center: Vector2 = (Vector2(point) + Vector2.ONE) * grid.cell_size
			var overlaps: bool = center.x + half_extents.x > obstacle.position.x + 0.001 and center.x - half_extents.x < obstacle.end.x - 0.001
			overlaps = overlaps and center.y + half_extents.y > obstacle.position.y + 0.001 and center.y - half_extents.y < obstacle.end.y - 0.001
			if overlaps:
				grid.set_point_solid(point, true)
			else:
				grid.set_point_weight_scale(point, maxf(grid.get_point_weight_scale(point), 2.0))


func get_path(base: AStarGrid2D, start: Vector2, target: Vector2, half_extents: Vector2, search_radius: int, partial: bool) -> PackedVector2Array:
	var grid: AStarGrid2D = get_grid(base, half_extents)
	var first: Variant = _resolve_cell(grid, Vector2i((start * RESOLUTION - Vector2.ONE).round()), search_radius * RESOLUTION)
	var last: Variant = _resolve_cell(grid, Vector2i((target * RESOLUTION - Vector2.ONE).round()), search_radius * RESOLUTION)
	if not first is Vector2i or not last is Vector2i:
		return PackedVector2Array()
	var ids: Array[Vector2i] = grid.get_id_path(first, last, partial)
	var result: PackedVector2Array = PackedVector2Array()
	for cell: Vector2i in ids:
		result.append((Vector2(cell) + Vector2.ONE) / float(RESOLUTION))
	return result


func _resolve_cell(grid: AStarGrid2D, origin: Vector2i, radius: int) -> Variant:
	for ring: int in range(maxi(radius, 0) + 1):
		var best: Variant = null
		var best_distance: int = 2147483647
		for y: int in range(-ring, ring + 1):
			for x: int in range(-ring, ring + 1):
				if ring > 0 and absi(x) != ring and absi(y) != ring:
					continue
				var cell: Vector2i = origin + Vector2i(x, y)
				if grid.is_in_boundsv(cell) and not grid.is_point_solid(cell) and x * x + y * y < best_distance:
					best = cell
					best_distance = x * x + y * y
		if best != null:
			return best
	return null
