@tool
extends RefCounted

const IDLE_LIMIT := 5.0
var elapsed := 0.0
var idle := 0.0
var total := 0.0
var peak := 0.0
var largest := 0.0
var hits := 0
var crits := 0
var breaks := 0
var sources := {}
var _window: Array[Vector2] = []
var _window_damage := 0.0


func advance(delta: float) -> void:
	if hits == 0 or idle >= IDLE_LIMIT:
		return
	var step := minf(delta, IDLE_LIMIT - idle)
	elapsed += step
	idle += step
	# Keep only the trailing second, even when resuming after an idle pause.
	while not _window.is_empty() and elapsed - _window.front().x >= 1.0:
		_window_damage -= _window.pop_front().y


func record(amount: float, critical: bool, category: String) -> void:
	if amount <= 0.0:
		return
	idle = 0.0
	hits += 1
	crits += int(critical)
	total += amount
	largest = maxf(largest, amount)
	sources[category] = float(sources.get(category, 0.0)) + amount
	_window.append(Vector2(elapsed, amount))
	_window_damage += amount
	peak = maxf(peak, _window_damage)


func average() -> float:
	return total / maxf(1.0, elapsed)


func state_text() -> String:
	if hits == 0:
		return "等待命中"
	return "已暂停" if idle >= IDLE_LIMIT else "统计中"
