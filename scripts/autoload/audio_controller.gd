extends Node

const AUDIO_SETTINGS_PATH := "user://audio_settings.cfg"
const VOLUME_BUSES: Array[StringName] = [&"music", &"sfx"]

var volume_levels: Dictionary = {}
var default_bus_volumes: Dictionary = {}
var save_timer: Timer
#音频控制器
#音频流缓冲区
var buffer_size = 5
var available_players: Array[AudioStreamPlayer2D] = []
var bg_music_player: AudioStreamPlayer = null

var home_bg_music: AudioStream = preload("res://assets/Music/cc0_homestead.mp3")
var event_bg_music: AudioStream = preload("res://assets/Music/cc0_fairy_lights.mp3")
var battle_bg_music: AudioStream = preload("res://assets/Music/drams_battle.mp3")

var get_item_sound: AudioStream = preload("res://assets/Sound/get_item.mp3")
var level_up_item_sound: AudioStream = preload("res://assets/Sound/level_up_item.mp3")
var lock_item_sound: AudioStream = preload("res://assets/Sound/lock_item.mp3")
var sell_item_sound: AudioStream = preload("res://assets/Sound/sell_item.mp3")


var bg_music: Dictionary = {"home": home_bg_music, "event": event_bg_music, "battle":battle_bg_music}
var ui_sounds: Dictionary = {
	"get_item": get_item_sound,
	"level_up_item": level_up_item_sound,
	"lock_item": lock_item_sound,
	"sell_item": sell_item_sound,
}

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_volume_settings()
	save_timer = Timer.new()
	save_timer.one_shot = true
	save_timer.wait_time = 0.25
	save_timer.timeout.connect(save_volume_settings)
	add_child(save_timer)
	_setup_audio_players()
	# 背景音乐不应随角色坐标衰减；空间定位只用于技能音效。
	bg_music_player = AudioStreamPlayer.new()
	bg_music_player.name = "BGMusicPlayer"
	add_child(bg_music_player)


func get_volume_percent(bus: StringName) -> int:
	return int(volume_levels.get(bus, 100))


func set_volume_percent(bus: StringName, percent: int) -> void:
	if not VOLUME_BUSES.has(bus):
		return
	percent = clampi(percent, 0, 100)
	if get_volume_percent(bus) == percent:
		return
	volume_levels[bus] = percent
	_apply_bus_volume(bus)
	save_timer.start()


func _load_volume_settings() -> void:
	var config := ConfigFile.new()
	config.load(AUDIO_SETTINGS_PATH)
	for bus: StringName in VOLUME_BUSES:
		var index := AudioServer.get_bus_index(bus)
		if index < 0:
			continue
		default_bus_volumes[bus] = AudioServer.get_bus_volume_db(index)
		volume_levels[bus] = clampi(int(config.get_value("volume", String(bus), 100)), 0, 100)
		_apply_bus_volume(bus)


func _apply_bus_volume(bus: StringName) -> void:
	var index := AudioServer.get_bus_index(bus)
	if index < 0:
		return
	var percent: int = get_volume_percent(bus)
	AudioServer.set_bus_mute(index, percent == 0)
	if percent > 0:
		AudioServer.set_bus_volume_db(index, float(default_bus_volumes.get(bus, 0.0)) + linear_to_db(percent / 100.0))


func save_volume_settings() -> void:
	var config := ConfigFile.new()
	for bus: StringName in VOLUME_BUSES:
		config.set_value("volume", String(bus), get_volume_percent(bus))
	if config.save(AUDIO_SETTINGS_PATH) != OK:
		push_warning("Could not save audio settings.")
	
func _setup_audio_players():
	for i in range(buffer_size):
		var audio_player = AudioStreamPlayer2D.new()
		available_players.push_back(audio_player)
		add_child(audio_player)


func _get_avaiable_player():
	var player_idx = available_players.find_custom(func(player:AudioStreamPlayer2D):
		return not player.playing	
	)
	
	if player_idx > -1:
		return available_players[player_idx]
	else: return null

func play_bg_music(clip_name: String):
	var clip = bg_music.get(clip_name)
	if clip == null or bg_music_player == null: return
	if bg_music_player.stream == clip and bg_music_player.playing: return
	bg_music_player.stop()
	bg_music_player.bus = "music"
	bg_music_player.volume_db = -12
	bg_music_player.stream = clip
	if clip is AudioStreamMP3: clip.loop = true
	bg_music_player.play()
	


func play(clip_config: AudiioConfig,global_pos = Vector2.INF):
	if clip_config == null:
		return
	var audio_streams = clip_config.audio_streams
	if audio_streams.is_empty(): return
	
	var audio_player = _get_avaiable_player()
	
	if audio_player == null:
		_setup_audio_players() 
		audio_player = _get_avaiable_player()
	
	var random_idx = randi() % clip_config.audio_streams.size()
	
	audio_player.stop()
	
	if global_pos != Vector2.INF:
		audio_player.global_position = global_pos
	
	audio_player.volume_db = clip_config.volume_db
	audio_player.max_distance = clip_config.max_distance
	audio_player.stream = clip_config.audio_streams[random_idx]
	audio_player.bus = &"sfx" if clip_config.bus == &"Master" else clip_config.bus
	audio_player.play()
	
	return audio_player 


func play_ui_sound(sound_name: StringName) -> void:
	var stream := ui_sounds.get(String(sound_name)) as AudioStream
	if stream == null:
		return

	var audio_config := AudiioConfig.new()
	audio_config.audio_streams = [stream]
	audio_config.bus = "sfx"
	play(audio_config)
	
	
	
	
	
