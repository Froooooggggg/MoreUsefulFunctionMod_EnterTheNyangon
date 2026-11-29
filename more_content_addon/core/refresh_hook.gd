extends Node

## 刷新相关道具：
##   1) 游戏机抵扣券：刷新花费 -5%/件（上限 3 件，最低 50%）
##   2) 工程部造的加压咖啡机：每次刷新 20% 抽到咖啡（静默生效）
##
## 依据（均已实测/读码确认）：
##   · 刷新按钮：ui/UpgradeScreen.gd:203 校验 usable_coin < coin_cost，:209 按 coin_cost 扣费并 emit refresh_coin_cost
##   · 刷新价格：scenes/manager/round_manager.gd:91 计算后 emit refresh_cost_count
##   · 每次刷新都会新建一个 UpgradeScreen（upgrade_manager.gd:136 add_upgrade_card），旧的自毁
##   · 咖啡的增伤走 PlayerData.global_damage_mult（player.stats.global_damage = base * mult * ability_mult）

const Tuning := preload("res://mods/more_content_addon/core/tuning.gd")
const MOBILE_NOTICE_SCENE := "res://ui/mobile_notice.tscn"

## 本回合已叠的咖啡层数（每回合重置）
var _stacks_this_round: int = 0
## 待在下个回合生效的层数
var _pending_stacks: int = 0
## 已乘进 global_damage_mult 的倍率（1.0 = 未生效）
var _applied_mult: float = 1.0

var _notice_layer: CanvasLayer = null
var _notice: Node = null


func _ready() -> void:
	GameEvents.refresh_cost_count.connect(_on_refresh_cost)
	GameEvents.refresh_coin_cost.connect(_on_refresh_paid)
	GameEvents.round_start.connect(_on_round_start)


# ---------------- 抵扣券 ----------------

## 本体的刷新价先算完，我们再改显示值与实扣值。
## 必须延后一帧：UpgradeScreen 是后连的信号，先连的我们会在它之前跑，那时 coin_cost 还是旧值。
func _on_refresh_cost(base_cost: int) -> void:
	var count := _owned_count(Tuning.COUPON_ID)
	if count <= 0:
		return
	_apply_coupon.call_deferred(base_cost, mini(count, Tuning.COUPON_MAX))


func _apply_coupon(base_cost: int, count: int) -> void:
	var screen := _find_screen()
	if screen == null or not is_instance_valid(screen):
		return
	var ratio := maxf(Tuning.COUPON_MIN_RATIO, 1.0 - Tuning.COUPON_DISCOUNT * float(count))
	var new_cost := maxi(1, int(floor(float(base_cost) * ratio)))
	screen.set("coin_cost", new_cost)
	_relabel(screen, base_cost, new_cost)


## 只改「显示原价的那个 Label」，找不到就不动 UI（实扣值仍然生效）。
func _relabel(node: Node, base_cost: int, new_cost: int) -> void:
	if node is Label:
		var label := node as Label
		if label.text == "-" + str(base_cost):
			label.text = "-" + str(new_cost)
			return
	for child in node.get_children():
		_relabel(child, base_cost, new_cost)


func _find_screen() -> Node:
	return _find_with_method(get_tree().root, "set_ability_upgrades")


func _find_with_method(node: Node, method: String) -> Node:
	if node == null:
		return null
	if node.has_method(method):
		return node
	for child in node.get_children():
		var hit := _find_with_method(child, method)
		if hit != null:
			return hit
	return null


# ---------------- 咖啡 ----------------

## 刷新扣费瞬间触发：这是「每次刷新」唯一可靠的一次性锚点。
func _on_refresh_paid(_cost: int) -> void:
	if not _owned(Tuning.COFFEE_MACHINE_ID):
		return
	if _stacks_this_round >= Tuning.COFFEE_MAX_STACKS:
		return
	if randf() >= Tuning.COFFEE_CHANCE:
		return
	_stacks_this_round += 1
	_pending_stacks += 1
	SoundManager.play_sfx("CoinSounds")
	_show_notice("获得咖啡：下回合造成伤害 +%d%%" % int(round(Tuning.COFFEE_DAMAGE_BONUS * 100.0)))


func _on_round_start() -> void:
	# 先回退上一回合的加成，再按待生效层数重新乘（只影响紧接着的一个回合）
	if not is_equal_approx(_applied_mult, 1.0):
		PlayerData.global_damage_mult /= _applied_mult
		_applied_mult = 1.0
	if _pending_stacks > 0:
		_applied_mult = 1.0 + Tuning.COFFEE_DAMAGE_BONUS * float(_pending_stacks)
		PlayerData.global_damage_mult *= _applied_mult
		_pending_stacks = 0
		# 玩家还没生成时不要触发重算（PlayerData.player 为空会报 Nil.stats）
		if PlayerData.player != null:
			PlayerData.update_player_ability()
	_stacks_this_round = 0


# ---------------- 提示窗 ----------------

func _show_notice(text: String) -> void:
	if _notice_layer == null or not is_instance_valid(_notice_layer):
		_notice_layer = CanvasLayer.new()
		_notice_layer.layer = 25
		_notice_layer.name = "MoreContentNoticeLayer"
		get_tree().root.add_child(_notice_layer)
	if _notice == null or not is_instance_valid(_notice):
		var scene: PackedScene = load(MOBILE_NOTICE_SCENE)
		if scene == null:
			return
		_notice = scene.instantiate()
		_notice_layer.add_child(_notice)
	_notice.call("notice", text)


# ---------------- 工具 ----------------

func _owned(id: String) -> bool:
	return PlayerData.current_upgrades.has(id)


func _owned_count(id: String) -> int:
	if not PlayerData.current_upgrades.has(id):
		return 0
	var entry = PlayerData.current_upgrades.get(id)
	if entry is Dictionary:
		return int(entry.get("quantity", 0))
	return 0
