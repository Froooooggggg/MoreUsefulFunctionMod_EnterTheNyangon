extends Node

## 把「本局出战角色的抽选配置」挂到当前场景的权重管理器上。
##
## 不写死任何节点名与场景路径：靠「谁有这些方法」来定位——
##   UpgradeManager  = 有 apply_upgrade() 的节点
##   ItemWeightManager = 有 calculate_item_weight() 的节点
## 本体将来改节点名/挪场景，这里仍然能找到。
##
## 注册时机：每局 first_round_add。因为 UpgradeManager 是 main.tscn 的场景节点，
## 每进一次关卡都会重建，只在启动注册一次会丢。

const Tuning := preload("res://mods/more_content_addon/core/tuning.gd")
const UserItemData := preload("res://mods/more_content_addon/core/user_item_data.gd")

## 用运行时 load 而非 preload：weight_modifier.gd 继承的是本体的全局类
## ItemWeightManager.WeightModifier，preload 会在类缓存就绪前解析而失败。
const MODIFIER_PATH := "res://mods/more_content_addon/core/weight_modifier.gd"
const RUN_STATE_PATH := "res://mods/more_content_addon/core/run_state.gd"

## 最近一次注册的快照，供 UI/调试读取。
var last_char_id: String = ""
var last_boost: Array[String] = []
var last_reduce: Array[String] = []
var last_defect: bool = false
var last_registered: bool = false

var _modifier_script: GDScript = null
## 本局的回合/弱化状态（run_state.gd），修饰器在 apply() 时实时读它
var _state = null


func _ready() -> void:
	_modifier_script = load(MODIFIER_PATH)
	if _modifier_script == null:
		push_error("[more_content_addon] 无法加载权修饰器：%s" % MODIFIER_PATH)
	var state_script: GDScript = load(RUN_STATE_PATH)
	if state_script == null:
		push_error("[more_content_addon] 无法加载 run_state：%s" % RUN_STATE_PATH)
	else:
		_state = state_script.new()
	GameEvents.first_round_add.connect(_on_first_round_add)
	GameEvents.round_num_changed.connect(_on_round_num_changed)
	GameEvents.ability_upgrade_added.connect(_on_ability_upgrade_added)


func _on_round_num_changed(now_round_num: int) -> void:
	if _state == null:
		return
	_state.current_round = now_round_num
	print("[more_content_addon] 第 %d 回合 · 提升倍率：%s" % [now_round_num, _state.describe()])


## 本局拿到道具时：如果它属于提升池，开启 3 回合弱化（含本回合）。
func _on_ability_upgrade_added(upgrade, _current_upgrade: Dictionary) -> void:
	if upgrade == null or _state == null:
		return
	var id := str(upgrade.id)
	if not last_boost.has(id):
		return
	_state.note_boost_acquired(_state.current_round)
	print("[more_content_addon] 拿到提升池装备 %s（第 %d 回合）→ 提升降为 ×%.1f，持续 %d 回合"
		% [id, _state.current_round, Tuning.BOOST_WEAK_MULT, Tuning.BOOST_WEAK_ROUNDS])


func _on_first_round_add() -> void:
	# 新一局：清掉上一局留下的弱化计时
	if _state != null:
		_state.reset_run()
	# 延后一帧：确保 main.tscn 的 UpgradeManager / Player 都已 _ready 完毕。
	apply_for_current_run.call_deferred()


## 供外部（UI 改完配置后）主动重挂。
func apply_for_current_run() -> void:
	var data := UserItemData.load_all()
	var char_id := get_current_character_id()
	var entry := UserItemData.get_character(data, char_id)
	register(char_id, entry)


## 把一份配置注册到当前场景的权重管理器。返回是否成功。
func register(char_id: String, entry: Dictionary) -> bool:
	var wm := _find_node_with_method(get_tree().root, "calculate_item_weight", 0)
	if wm == null:
		# 选角界面等非战斗场景没有权重管理器，属正常情况。
		return false

	var defect := is_defect_enabled()
	var boost: Array[String] = []
	var reduce: Array[String] = []
	if defect:
		# 需求：后勤缺陷启用后，禁用用户的概率提升与降低。
		boost = []
		reduce = []
	else:
		boost = UserItemData.get_slot(entry, UserItemData.SLOT_BOOST)
		reduce = UserItemData.get_slot(entry, UserItemData.SLOT_REDUCE)

	# 注意：GDScript.new() 的返回是 Variant，这里不能用 := 推断类型
	# （本项目把「从 Variant 推断类型」的警告当作错误，会直接导致脚本加载失败）。
	var mod = _modifier_script.new() if _modifier_script != null else null
	if mod == null:
		push_error("[more_content_addon] 修饰器实例化失败，本次未挂载。")
		return false
	mod.boost_ids = boost
	mod.reduce_ids = reduce
	mod.rarity_mult = Tuning.DEFECT_RARITY_MULT if defect else {}
	mod.state = _state

	wm.add_weight_modifier(Tuning.MODIFIER_KEY, mod)

	last_char_id = char_id
	last_boost = boost
	last_reduce = reduce
	last_defect = defect
	last_registered = true

	print("[more_content_addon] 权重已挂载 char=%s defect=%s boost=%s reduce=%s 倍率=%s"
		% [char_id, defect, str(boost), str(reduce), _state.describe() if _state != null else "?"])
	return true


## 本局出战角色 id。取 Player 节点上的 player_card 资源 id（分支形态各自独立）。
func get_current_character_id() -> String:
	for p in get_tree().get_nodes_in_group("Player"):
		var card = p.get("player_card")
		if card != null:
			var id := str(card.get("id"))
			if id != "":
				return id
	return ""


## 后勤缺陷是否启用（读本体的 game_mode 列表，不写死字符串以外的假设）。
func is_defect_enabled() -> bool:
	if PlayerData == null:
		return false
	var modes = PlayerData.get("game_mode")
	if modes is Array:
		return modes.has(Tuning.DEFECT_ID)
	return false


## 触发「ENEMY MOD 计数 -1」的条件是否成立（仅在缺陷未启用时才有意义）。
func should_penalize(entry: Dictionary) -> bool:
	if is_defect_enabled():
		return false
	var boost_n := UserItemData.get_slot(entry, UserItemData.SLOT_BOOST).size()
	var reduce_n := UserItemData.get_slot(entry, UserItemData.SLOT_REDUCE).size()
	return boost_n >= Tuning.TRIGGER_BOOST_MIN or reduce_n >= Tuning.TRIGGER_REDUCE_MIN


# ---------------- 内部 ----------------

## 广度优先找第一个具备指定方法的节点。max_depth 防止极端场景下遍历整棵树。
func _find_node_with_method(root: Node, method: StringName, max_depth: int) -> Node:
	if root == null:
		return null
	if root.has_method(method):
		return root
	if max_depth > 12:
		return null
	for child in root.get_children():
		var hit := _find_node_with_method(child, method, max_depth + 1)
		if hit != null:
			return hit
	return null
