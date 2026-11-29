extends RefCounted

## 单局运行时状态：只影响"这一局"的权重，不落盘。
##
## 两条规则（用户 2026-11-29 裁定）：
##   1) 首回合不生效：第 1 回合提升池完全不加成，第 2 回合起才 ×7.5。
##   2) 防雪球：本局一旦抽到提升池里的装备，从**获取当回合**起的 3 个回合内，
##      该池其余装备的提升降到 ×2.5。
##
## 为什么单独抽出来：权重是在每次 get_triple_choice() 里实时算的
## （upgrade_manager.gd:357 _refresh_candidates），只有让修饰器在 apply() 时
## 读这份实时状态，才能保证"获取当回合立刻弱化"，不依赖刷新顺序。

const Tuning := preload("res://mods/more_content_addon/core/tuning.gd")

## 当前回合号（来自 GameEvents.round_num_changed；未开局时为 0）
var current_round: int = 0
## 最近一次拿到提升池装备的回合；-1 表示本局还没拿到过
var weak_since: int = -1


## 新一局开始：清掉弱化计时。不动 current_round——它由回合信号驱动，
## 这里若清 0 反而可能把已经进入的第 2 回合误判成"首回合"。
func reset_run() -> void:
	weak_since = -1


## 当前提升倍率。首回合 / 弱化窗口内会返回不同的值。
func boost_mult() -> float:
	if current_round < Tuning.BOOST_START_ROUND:
		return 1.0
	if weak_since >= 0 and current_round - weak_since < Tuning.BOOST_WEAK_ROUNDS:
		return Tuning.BOOST_WEAK_MULT
	return Tuning.BOOST_MULT


## 拿到提升池装备时调用。同一局多次拿到会以最近一次为准重新计时。
func note_boost_acquired(at_round: int) -> void:
	weak_since = at_round


## 供测试/日志用：当前处于哪种状态
func describe() -> String:
	if current_round < Tuning.BOOST_START_ROUND:
		return "首回合·提升不生效"
	if weak_since >= 0 and current_round - weak_since < Tuning.BOOST_WEAK_ROUNDS:
		return "弱化 ×%.1f（第 %d 回合获取）" % [Tuning.BOOST_WEAK_MULT, weak_since]
	return "正常 ×%.1f" % Tuning.BOOST_MULT
