
extends Node


func _ready() -> void:
	if Engine.is_editor_hint(): return
	# 只读监听既有单人战斗事件，不影响事件发送或结算顺序。
	add_child((load("res://scripts/vfx/pixelfx_combat_observer.gd") as GDScript).new())



## 当前是否处于战斗正式开始后的阶段。
## 进场触发类效果会用它兜底，避免因为节点 ready / 遗物刷新顺序稍晚而错过 battle_started 信号。
var is_battle_active = false

#施法信号
signal play_cast_ability(ability: Ability)
## 投射物完成初始化后发出；不包含抛射物与近战特效。
signal projectile_launched(projectile: Node2D, context: AbilityContext, direction: Vector2)
## 投射物首次命中或物理飞行结束时发出一次；切场景、来源死亡等清理不发出。
signal projectile_resolved(projectile: ProjectileManifest, reason: StringName)
#玩家生命值变化信号
signal player_health_changed(current_health: float,max_health:float)
#玩家能量变化信号
signal player_energy_changed(current_energy: float,max_energy:float)
#游戏暂停信号
signal game_paused(paused: bool)
#场景变更信号
signal  scene_changed(scene: String)
#战斗胜利信号
signal battle_win()
# 地图结束点请求提前结束战斗。由 PlayScene 统一执行结算，避免地图物体绕过奖励与生命同步。
signal battle_end_requested(source: Node, skip_level_up: bool)
# 结束点选择直接进入修整期时使用；不跳过战斗结算，只跳过升级奖励界面。
signal battle_win_direct_to_rest()
# 当前层 Boss 胜利，由 Run 决定继续下一层还是整局通关。
signal boss_battle_won()
# 最终层通关才执行胜利界面、仓库回收与删档。
signal game_victory()
# 战斗正式开始信号。PlayScene 初始化完玩家、装备和 UI 后发出，供“进场触发”的遗物/被动使用。
signal battle_started()
## 统一扣血后发出真实生命损失，用于只读统计；不含闪避、无敌和过量伤害。
signal combat_damage_resolved(damage_data: DamageData, health_lost: float)
## 不经过伤害结算的生命代价，与承伤分开记录，不改变原效果的触发规则。
signal direct_health_lost(entity: Entity, amount: float, reason: StringName)
## 敌人完成基础初始化后发出；包括Boss增援，不包含玩家召唤物和地图物件。
signal enemy_spawned(enemy: Entity)
# 敌人死亡归属信号。用于击杀奖励类效果，不让具体遗物去扫描敌人节点。
signal enemy_killed(enemy: Entity, killer: Entity)
# 敌人韧性归零时发出。breaker 是直接造成破韧的实体，damage_data 保留本次攻击的完整上下文。
signal enemy_poise_broken(enemy: Entity, breaker: Entity, damage_data: DamageData)
# 战斗胜利结算信号。会在切换升级/修整场景前触发，供被动技能处理吞噬装备、升级装备等局内结算。
signal battle_rewards_resolving()
#战斗失败信号
# 悬赏精英怪被击杀时发出。PlayScene 负责把 bounty_gold 发到本局 RunStats。
signal bounty_enemy_killed(enemy: Entity, killer: Entity, bounty_gold: int)
signal battle_lost()
#打开背包信号 
signal change_bag()
#背包库存更新信号，背包库存数据发生变化时，发送这个信号，通知UI同步更新
signal inventory_update()
#装备更新信号，当装备栏数据发生变化时，发送这个信号，通知UI同步更新
signal equipment_update()
#商店库存更新信号，商店库存数据发生变化时，发送这个信号，通知UI同步更新
signal shop_inventory_update()
# 商店完成一次真实刷新后发出，给优惠券、折扣类套装效果修改刚刷出的商品。
signal shop_refreshed(shop: Shop)
#玩家属性发生变更信号，发送这个信号，通知属性面板UI同步更新
signal attribute_update() 
#金币变化信号，发送这个信号通知UI同步更新
signal gold_changed()
#装备购买信号,传递这个装备
signal buy_equipment(equipment:Relic)
# 商店真正把遗物放进背包前发出，允许套装效果先修改本次购买的遗物。
signal relic_purchase_preprocess(relic: Relic)
# 商店购买完成后发出，适合返利、老板对话、购买计数这类“已成交”效果。
signal relic_purchased(relic: Relic)
# 玩家构筑实际收到一件永久遗物后发出。地图拾取、商店购买、事件奖励都会走 PlayerBuild.add_relic。
signal relic_added(relic: Relic, receiver: PlayerBuild)
signal combat_item_triggered(actor: Node, item: Relic)
## 装备从未升级变成升级态，包括合成和直接强化；不负责免费三选一奖励。
signal relic_upgraded(relic: Relic, receiver: PlayerBuild)
# 玩家出售遗物后通知 UI/商店老板播放对应反馈。
signal relic_sold(relic: Relic)
# 遗物被使用、售卖、销毁或消耗时发出，reason 用于区分 "used" / "sold" / "destroyed" / "consumed"。
# 注意："used" 表示触发了使用行为，不一定代表物品已经被移除；"consumed" 表示被用具/技能作为材料消耗。
signal relic_removed(relic: Relic, reason: String)
# 战斗中使用消耗品后发出，给消耗品套装、被动技能等做触发点。
signal consumable_used(relic: Relic, user: Entity)
# 遗物合成升级信号。只在“多件未升级同 id 遗物合成”时发出，用来发放免费三选一机会。
signal relic_merged_to_levelup(upgraded_relic: Relic)
# 免费遗物三选一机会变化信号，商店 UI 用它切入/继续奖励选择。
signal free_relic_choice_changed()
# 升级奖励刷新次数变化信号，升级奖励界面用它刷新按钮状态。
signal level_up_reward_refresh_changed()
# 商店免费刷新次数变化信号，商店 UI 用它刷新价格与次数显示。
signal shop_free_refresh_changed()
signal shop_refresh_state_changed()
# 进入修整期并初始化商店 UI 后发出，供“本次修整期开始”类套装效果重置计数或改造商店。
signal rest_period_started()
# 状态被成功添加或刷新时发出。触发型遗物/被动可以用它监听“敌人进入某状态”。
signal status_applied(target: Node, status_id: StringName, source: Node, stacks: int)
# 战斗地图物件被摧毁时发出。后续可用于任务、地图事件、遗物联动。
signal map_object_destroyed(map_object: Node, killer: Entity)
## 地图物体成功生成后发出，供“出现某类物体时触发”的效果监听。
signal map_object_spawned(map_object: Node)
# 地图拾取物被实体拾取时发出。后续可用于统计、音效、套装效果。
signal map_pickup_collected(pickup: Node, collector: Entity)
# 玩家启用/停用“影响战斗地图生成的标签”时发出，后续标签配置 UI 和地图预览 UI 可监听它刷新。
signal map_tag_selection_changed()
# 当前天气、环境或剩余房间数变化时通知地图 UI 刷新。
signal world_condition_changed()
# 玩家在背包技能面板调整主动技能携带状态后，通知运行时技能栏与存档刷新。
signal skill_loadout_changed()


#退出地图信号，进入传入的房间的场景
signal map_exited(room: Room)
#离开事件房间信号，进入战斗
signal event_room_exited()
