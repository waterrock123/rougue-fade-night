## 首批公共事件配置；网络只传稳定事件编号，不接收客户端资源路径。
@tool
class_name CoopPublicEventConfig
extends Resource

@export var enabled: bool = true
@export_range(0.0, 1.0) var room_chance: float = 0.18
@export var title: String = "无人看守的宝藏"
@export_multiline var description: String = "旅途中发现了一处宝藏。全队商议后决定是否带走金币。"
@export var gold_reward: int = 6
@export_file("*.tscn") var visual_scene: String = "res://event_room/treasure_room.tscn"
