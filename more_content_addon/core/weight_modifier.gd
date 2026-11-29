extends ItemWeightManager.WeightModifier

## 抽选权重修饰器。
##
## 由 ItemWeightManager.calculate_item_weight 的第 6 步调用，
## 位置在「六步连乘之后、最终 clampf(0, weight_max) 之前」（item_weight_manager.gd:113-117）。
##
## 只做三件事：
##   1) boost 列表里的道具权重 ×当前倍率
##      （倍率由 run_state 决定：首回合 1.0 / 弱化 2.5 / 正常 7.5）
##   2) reduce 列表里的道具权重 ÷REDUCE_DIV
##   3) 后勤缺陷启用时，按稀有度再乘一次降权系数
##
## 注意：后勤缺陷启用时，调用方必须把 boost/reduce 传空（见 draw_hook.gd），
## 因为需求是「启用后勤缺陷后禁用用户的概率提升与降低」。
##
## 状态是**实时读**的：calculate_item_weight 每次抽卡都会重算，
## 所以"获取当回合就弱化"不需要额外的刷新时序配合。

const Tuning := preload("res://mods/more_content_addon/core/tuning.gd")

var boost_ids: Array[String] = []
var reduce_ids: Array[String] = []
var rarity_mult: Dictionary = {}
## run_state.gd 实例；为空时退回默认倍率（供独立测试用）
var state = null


func apply(item, current_weight: float) -> float:
	if item == null:
		return current_weight
	if current_weight <= 0.0:
		# 权重已被本体判为 0（防御门控/已拥有清零等），修饰器不应把它救活。
		return current_weight

	var w := current_weight
	var id := str(item.id)

	# 唯一 / 持有上限：达到上限后直接从池里隐去（权重 0），避免重复塞给玩家。
	# 读的是实时持有量，所以不需要在获取时重新注册修饰器。
	if id == Tuning.COFFEE_MACHINE_ID and PlayerData.current_upgrades.has(id):
		return 0.0
	if id == Tuning.COUPON_ID and _owned_quantity(id) >= Tuning.COUPON_MAX:
		return 0.0

	if boost_ids.has(id):
		w *= _boost_mult()
	elif reduce_ids.has(id):
		w /= Tuning.REDUCE_DIV

	if not rarity_mult.is_empty():
		var rare := int(item.rare)
		if rarity_mult.has(rare):
			w *= float(rarity_mult[rare])

	return w


func _boost_mult() -> float:
	if state != null:
		return state.boost_mult()
	# 没有状态对象（测试/异常）时按"正常倍率"处理，宁可强也别静默失效。
	return Tuning.BOOST_MULT


func _owned_quantity(id: String) -> int:
	if not PlayerData.current_upgrades.has(id):
		return 0
	var entry = PlayerData.current_upgrades.get(id)
	if entry is Dictionary:
		return int(entry.get("quantity", 0))
	return 0
