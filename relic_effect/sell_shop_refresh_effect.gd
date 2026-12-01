## 兑换券出售效果。
## 未升级时立即免费刷新当前商店；升级态时获得可储存的免费商店刷新次数。
class_name SellShopRefreshEffect
extends RelicEffect


## 升级态出售时获得的可储存免费刷新次数。
@export var refresh_count: int = 1


## 兑换券出售效果：
## 未升级时立即免费刷新当前商店；升级态时改为获得可储存的免费刷新次数。
func on_sold(relic_context: RelicContext, _effect_key) -> void:
	if relic_context == null or relic_context.own_relic == null:
		return

	var shop: RelicShopAccess = relic_context.get_shop_access()
	if shop == null:
		return

	# 升级规则只由装备效果决定，不关心商店来自哪个模式。
	if relic_context.own_relic.leveltip == Relic.LevelTip.LEVELUP:
		shop.add_free_refreshes(refresh_count)
	else:
		shop.refresh_now()
