extends Panel

var alerts := preload("res://scripts/ui/combat_alerts.gd").new()

@onready var character_name: Label = $CharacterName
@onready var portrait: TextureRect = $Badge/Rim/Portrait
@onready var life: ProgressBar = $PackVitals/Life
@onready var energy: ProgressBar = $PackVitals/Energy


func setup(player: Player) -> void:
	if not is_instance_valid(player):
		return
	get_parent().add_child(alerts)
	alerts.actor = player
	EventBus.combat_item_triggered.connect(alerts.notify_item)
	if player.character != null and not player.character.character_name.is_empty():
		character_name.text = player.character.character_name
	_set_portrait(player.animated_sprite, player.character_visual_data)
	_update_health(player.current_health, player.max_health)
	_update_energy(player.current_energy, player.max_energy)
	EventBus.player_health_changed.connect(_update_health)
	EventBus.player_energy_changed.connect(_update_energy)


func _exit_tree() -> void:
	if EventBus.player_health_changed.is_connected(_update_health):
		EventBus.player_health_changed.disconnect(_update_health)
	if EventBus.player_energy_changed.is_connected(_update_energy):
		EventBus.player_energy_changed.disconnect(_update_energy)


## Use the standing frame rather than drawing the live attack or movement animation.
func _set_portrait(sprite: AnimatedSprite2D, visual: CharacterVisualData) -> void:
	if sprite != null and sprite.sprite_frames != null:
		var frames := sprite.sprite_frames
		var animation: StringName = &"idle" if frames.has_animation(&"idle") else sprite.animation
		if frames.has_animation(animation) and frames.get_frame_count(animation) > 0:
			portrait.texture = frames.get_frame_texture(animation, 0)
			portrait.flip_h = sprite.flip_h
	if portrait.texture == null and visual != null:
		portrait.texture = visual.portrait


func _update_health(current: float, maximum: float) -> void:
	alerts.health(current, maximum)
	TravelerPackStyle.update_meter(life, "生命", current, maximum)


func _update_energy(current: float, maximum: float) -> void:
	TravelerPackStyle.update_meter(energy, "能量", current, maximum)
