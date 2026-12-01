## 玩家回能的共享规则；单人与房主读取同一资源，不再依赖场景覆盖值。
@tool
class_name EnergyRecoveryRules
extends Resource

@export_range(0.01, 60.0, 0.01) var interval: float = 5.0
