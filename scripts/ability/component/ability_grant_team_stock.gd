## Only the injected battle authority may grant team projectile stock.
class_name AbilityGrantTeamStock
extends AbilityComponent


func _activate(context: AbilityContext) -> void:
	if context.is_caster_action_valid() and context.team_stock_receiver.is_valid(): context.team_stock_receiver.call()
