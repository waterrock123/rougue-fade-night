## 单人和房主共享的纯恢复算法，不产生信号、不操作实体或存档。
@tool
class_name EnergyRegeneration
extends RefCounted


static func tick_value(base: float, intelligence: float) -> float:
	return base + intelligence


static func advance(current: float, maximum: float, elapsed: float, delta: float, period: float, amount: float) -> Dictionary:
	if not is_finite(delta) or delta < 0.0 or not is_finite(period) or period <= 0.0 or not is_finite(amount) or amount <= 0.0:
		return {"energy": current, "elapsed": elapsed}
	if current >= maximum:
		return {"energy": maximum, "elapsed": 0.0}
	var total: float = elapsed + delta
	var ticks: int = floori((total + 0.000000001) / period)
	var energy: float = clampf(current + float(ticks) * amount, 0.0, maximum)
	return {"energy": energy, "elapsed": 0.0 if energy >= maximum else maxf(total - float(ticks) * period, 0.0)}
