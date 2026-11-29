extends Node

## 「后勤缺陷」的商店涨价：
##   · 特殊武器（PS 卡）升到 2/3/4 级额外 +50 / +200 / +500 金币
##   · 装备卡升级花费 ×1.1
##
## 依据：
##   · PS 卡价格写死在 ui/ability_shop_ps_card.gd:18-26（t_num 0/1/2 → 150/800/2000），
##     界面与实扣都读同一个 coin_cost（ui/ability_shop_card_base.gd:81/85）
##   · 装备卡价格：ui/ability_shop_item_card.gd:44 cost_mult 的多项式，同样只写 coin_cost
##   · 两类卡都有 t_num（基类 ui/ability_shop_card_base.gd:13），装备卡另有 equip_card
##
## 因为价格是「每次升级后重算」，这里用 0.2s 轮询：发现 coin_cost 与上次写入的不同，
## 就认为是本体新算的值，按规则加价并记住原值；关掉后勤缺陷时还原。

const Tuning := preload("res://mods/more_content_addon/core/tuning.gd")

const META_BASE := "_mca_cost_base"
const META_PATCHED := "_mca_cost_patched"

var _cards: Array = []
var _seen: Dictionary = {}
var _polled: float = 0.0


func _ready() -> void:
	get_tree().node_added.connect(_on_node_added)


func _on_node_added(node: Node) -> void:
	if node == null:
		return
	_register.call_deferred(node)


func _register(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	# 等一帧让 @onready 变量就位
	await get_tree().process_frame
	if node == null or not is_instance_valid(node):
		return
	var is_equip := node.get("equip_card") != null
	var is_ps := node.get("t_num_l") != null
	if not is_equip and not is_ps:
		return
	var key := node.get_instance_id()
	if _seen.has(key):
		return
	_seen[key] = true
	_cards.append(node)


func _process(delta: float) -> void:
	_polled += delta
	if _polled < 0.2:
		return
	_polled = 0.0
	if _cards.is_empty():
		return
	var on := _defect_enabled()
	for i in range(_cards.size() - 1, -1, -1):
		var card = _cards[i]
		if card == null or not is_instance_valid(card):
			_cards.remove_at(i)
			continue
		_patch(card, on)


func _patch(card: Node, on: bool) -> void:
	var cur := int(card.get("coin_cost"))
	var patched := int(card.get_meta(META_PATCHED, -1))
	var base := int(card.get_meta(META_BASE, -1))

	# 本体刚重算过价格（创建/升级）：记录原值
	if base < 0 or (patched >= 0 and cur != patched) or (patched < 0 and base != cur):
		base = cur
		card.set_meta(META_BASE, base)
		patched = -1
		card.set_meta(META_PATCHED, -1)

	if cur <= 0:
		# FREE / 测试房
		return

	if not on:
		if patched >= 0:
			card.set("coin_cost", base)
			card.set_meta(META_PATCHED, -1)
			_set_label(card, cur, base)
		return

	var target := _target_cost(card, base)
	if target <= 0 or target == cur:
		return
	card.set("coin_cost", target)
	card.set_meta(META_PATCHED, target)
	_set_label(card, cur, target)


func _target_cost(card: Node, base: int) -> int:
	if card.get("equip_card") != null:
		return maxi(1, int(round(float(base) * Tuning.DEFECT_EQUIP_COST_MULT)))
	var t = card.get("t_num")
	if t != null and Tuning.DEFECT_PS_COST_ADD.has(int(t)):
		return base + int(Tuning.DEFECT_PS_COST_ADD[int(t)])
	return base


## 只改显示价格的那个 Label（PS 卡是 Coin，装备卡是 Label），按文本匹配，避免写死节点路径。
func _set_label(node: Node, from_cost: int, to_cost: int) -> void:
	if node is Label:
		var label := node as Label
		if label.text == str(from_cost):
			label.text = str(to_cost)
			return
	for child in node.get_children():
		_set_label(child, from_cost, to_cost)


func _defect_enabled() -> bool:
	var modes = PlayerData.get("game_mode")
	return modes is Array and modes.has(Tuning.DEFECT_ID)
