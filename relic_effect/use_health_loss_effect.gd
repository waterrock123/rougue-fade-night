## 使用消耗品时直接流失生命，不参与闪避、护甲与减伤判定，也不伪造造成伤害事件。
## 这是生命代价而非攻击；仍同步构筑、生命条并走统一死亡/复活入口。
class_name UseHealthLossEffect
extends RelicEffect

@export var health_loss: float = 5.0


func on_use(context: RelicContext, _effect_key) -> void:
	if context == null or not is_instance_valid(context.owner) or not (context.owner is Entity):
		return
	var entity: Entity = context.owner as Entity
	if entity.is_dead or entity.health_loss_blocked:
		return
	entity.apply_health_loss(health_loss, &"consumable_health_cost")
	entity._handle_damage_callback(null)
	if entity.current_health <= 0.0:
		entity._die()
