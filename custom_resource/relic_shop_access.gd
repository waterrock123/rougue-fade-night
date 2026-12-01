## 装备访问持有者商店的入口；回调由当前运行环境提供，不存入装备资源。
class_name RelicShopAccess
extends RefCounted

var _refresh_now: Callable
var _add_free_refreshes: Callable


func _init(refresh_now: Callable, add_free_refreshes: Callable) -> void:
	_refresh_now = refresh_now
	_add_free_refreshes = add_free_refreshes


func refresh_now() -> void:
	if _refresh_now.is_valid():
		_refresh_now.call()
	else:
		push_warning("装备出售效果未找到持有者当前的商店，无法立即免费刷新。")


func add_free_refreshes(amount: int) -> void:
	if amount > 0 and _add_free_refreshes.is_valid():
		_add_free_refreshes.call(amount)


## 保留单机背包出售与战斗结算出售的原有查找范围。
static func from_single_player(owner: Node) -> RelicShopAccess:
	var node: Node = owner
	var run_stats: RunStats
	var shop: ShopController
	while node != null:
		if "run_stats" in node:
			run_stats = node.get("run_stats") as RunStats
			break
		node = node.get_parent()
	if run_stats == null:
		return null
	if owner.has_method("get_sell_shop_controller"):
		shop = owner.call("get_sell_shop_controller") as ShopController
	else:
		node = owner
		while node != null and not node is ShopController:
			node = node.get_parent()
		shop = node as ShopController
	var refresh: Callable = shop.refresh_for_free if is_instance_valid(shop) else Callable()
	return RelicShopAccess.new(refresh, run_stats.add_shop_free_refresh_count)
