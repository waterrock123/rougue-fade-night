## 共享商店卡片的联机适配，显示房主下发的货架价格，不修改局内资源。
class_name CoopShopCard
extends "res://scripts/rest_period/shop_card_view.gd"

var relic: Relic
var row: Dictionary
var frozen := false
var free_choice := false
var wallet := 0


func _ready() -> void:
	super._ready()
	var price := int(row.get("price", 0))
	var original_price := relic.get_shop_original_price() if relic != null else price
	display_item(relic, price, original_price, free_choice)
	set_frozen(frozen)
	update_wallet(wallet)


func update_wallet(gold: int) -> void:
	wallet = gold
	set_payment(int(row.get("price", 0)) - wallet if relic != null and not free_choice else 0)
