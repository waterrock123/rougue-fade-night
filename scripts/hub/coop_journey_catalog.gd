## 只读资源索引每个进程建立一次，避免每次打开战后面板都遍历装备目录。
class_name CoopJourneyCatalog
extends RefCounted

static var cached: Array[Relic] = []
static var initialized: bool = false


static func all_relics() -> Array[Relic]:
	if not initialized:
		var pool: RelicPool = load("res://relic_pools/all_relic_pool.tres") as RelicPool
		cached = pool.get_relics_up_to_level(99)
		var luck: Relic = load(CoopLuckRelic.PATH) as Relic
		if luck != null and not cached.any(func(item: Relic) -> bool: return item.id == CoopLuckRelic.ID):
			cached.append(luck)
		initialized = true
	return cached
