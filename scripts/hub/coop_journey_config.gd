## 联机小闭环的可调配置，不改变单人存档或关卡规则。
class_name CoopJourneyConfig
extends Resource

@export var reward_count: int = 5
@export var primary_reward_amount: float = 1.0
@export var base_rest_gold: int = 6
@export var rest_gold_growth: int = 1
@export_range(0.0, 1.0) var revive_health_fraction: float = 0.5
@export var clear_gold_on_departure: bool = true
