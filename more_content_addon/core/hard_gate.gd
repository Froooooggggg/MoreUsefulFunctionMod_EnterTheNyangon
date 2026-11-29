extends Node

## 「辅助功能」的**硬门槛**实现。
##
## 需求：本角色概率提升 ≥2 件、或概率降低 ≥3 件时，浩劫的 ENEMY MOD 需求 +1。
## 后勤缺陷启用时撤销这次加成（它自己作为一个 EnemyMod 正常计 1 点）。
##
## 为什么不用「改显示」：
##   ui/level_select.gd:306 在点击关卡时会用 `level.havoc_min_enemy_mods` **重新算**
##   min_mods 并校验 `get_selected_enemy_mod_count() < min_mods`，
##   任何只改 `_required_enemy_mods` 的写法都会在这一行被覆盖 → 只改到显示，拦不住。
##
## 做法（已实测，见 mods/_probe/hardgate_scene.gd）：
##   `load("res://resources/level/x.tres")` 与关卡按钮持有的 Level 是**同一实例**
##   （ResourceLoader 按路径缓存），所以直接把该实例的 havoc_min_enemy_mods 调高，
##   本体的预览显示与进关校验都会自动跟着变，无需碰任何 UI 逻辑。
##   离开浩劫 / 开后勤缺陷 / 换角色时还原为原始基数。
##
## 不写死任何东西：
##   - 关卡资源从 res://resources/level/ 目录枚举（游戏新增关卡自动收录）
##   - 运行时新增的关卡按钮也会通过 node_added 登记（Mod 关卡同样生效）
##   - 用「有没有 havoc_min_enemy_mods 字段」判断是不是关卡，不认类名

const Tuning := preload("res://mods/more_content_addon/core/tuning.gd")
const UserItemData := preload("res://mods/more_content_addon/core/user_item_data.gd")

const LEVEL_DIR := "res://resources/level"
## 原始基数记在关卡资源自身的 metadata 上（见 _register_level）
const META_BASE := "_mca_havoc_base"
## 轮询间隔：本体只在选关/切关时读这个字段，0.2s 足够且开销可忽略。
const POLL_INTERVAL := 0.2
## 目标节点丢失后的重扫间隔：全树遍历不便宜，对局里选关 UI 已销毁，
## 每 0.2s 扫两遍整棵树是纯浪费；降到 1s 一次，菜单里重入仍有 node_added 兜底。
const RESCAN_INTERVAL := 1.0

## Level 实例 -> 原始基数（不含我们加的 +1）
var _bases: Dictionary = {}
## 保持引用，避免 Resource 被回收后字典键失效
var _levels: Array = []
## 当前已应用的加成量（0 或 REQUIREMENT_ADD）
var _applied: int = -1
## 新登记了关卡 → 需要重新同步一次
var _dirty: bool = true

var _polled: float = 0.0
var _scanned: bool = false
## 全树重扫冷却（见 RESCAN_INTERVAL）：目标节点失效时限制重扫频率
var _rescan_cd: float = 0.0
## 当前选中角色的场景路径（由 GameEvents.player_card_id 写入）
var _player_scene: String = ""
## 需求显示节点（有 set_enemy_mod_requirement 的节点），仅在需要调显示时查找
var _panel: Node = null
## 选关界面（有 prepare_level_selection 的节点），缓存避免每帧全树遍历
var _level_select: Node = null


func _ready() -> void:
	get_tree().node_added.connect(_on_node_added)
	GameEvents.player_card_id.connect(_on_player_card_id)
	_scan_level_dir()
	# 入口是 ModManager 用 call_deferred 创建的，创建时机晚于自动加载；
	# 若此时树里已经有芯片卡（直接进某个带选关界面的场景），先补连一次。
	# 正常启动时菜单还没建，卡片会由 node_added 接住。
	_connect_chip_cards(get_tree().root, true)


func _process(delta: float) -> void:
	_polled += delta
	if _rescan_cd > 0.0:
		_rescan_cd -= delta
	if _polled < POLL_INTERVAL:
		return
	_polled = 0.0
	_sync()


# ---------------- 事件 ----------------

func _on_node_added(node: Node) -> void:
	if node == null:
		return
	_register_level(node.get("level"))
	_connect_chip_cards(node, false)


## 给芯片卡接上 selection_changed。
## 卡片可能在 Mod 入口创建前就存在（见 _ready），所以这里既要能补连，
## 也要能处理运行期新建的卡片（node_added）。
func _connect_chip_cards(root: Node, count_log: bool) -> int:
	if root == null:
		return 0
	var added := 0
	if root.has_method("add_game_mode") and root.has_signal("selection_changed"):
		if not root.is_connected("selection_changed", _on_chip_selection_changed):
			root.connect("selection_changed", _on_chip_selection_changed)
			added += 1
	for child in root.get_children():
		added += _connect_chip_cards(child, false)
	if count_log and added > 0:
		print("[more_content_addon] 已接入 %d 张芯片卡（启动时已存在的）" % added)
	return added


func _on_chip_selection_changed(id: String, selected: bool) -> void:
	if id == Tuning.DEFECT_ID:
		print("[more_content_addon] 后勤缺陷%s → 重算门槛" % ("已勾选" if selected else "已取消"))
	_sync()


func _on_player_card_id(scene_path: String) -> void:
	# 换角色 → 触发条件可能变，立刻重算
	_player_scene = scene_path
	_sync()


# ---------------- 登记 ----------------

## 从目录枚举所有关卡资源。游戏更新加关卡时自动收录，不需要改代码。
func _scan_level_dir() -> void:
	if _scanned:
		return
	_scanned = true
	if not DirAccess.dir_exists_absolute(LEVEL_DIR):
		return
	for file in DirAccess.get_files_at(LEVEL_DIR):
		var file_name := str(file)
		# 导出后可能带 .remap 后缀，剥掉再试
		if file_name.ends_with(".remap"):
			file_name = file_name.substr(0, file_name.length() - 6)
		if not (file_name.ends_with(".tres") or file_name.ends_with(".res")):
			continue
		_register_level(load(LEVEL_DIR + "/" + file_name))
	if _bases.is_empty():
		push_warning("[more_content_addon] %s 下没有找到关卡资源，硬门槛不会生效。" % LEVEL_DIR)
	else:
		print("[more_content_addon] 硬门槛已接管 %d 个关卡资源" % _bases.size())


## 只认「有 havoc_min_enemy_mods 字段的 Resource」，不认类名，避免本体改名就失效。
##
## 原始基数存在资源自身的 metadata 里，而不是只放在本节点的字典里：
## 这样即使同时存在两个实例（热重载 / 探针 / 将来多入口），
## 后创建的那个也不会把「已经 +1 过的值」当成基数再叠一次。
func _register_level(v: Variant) -> void:
	if not (v is Resource):
		return
	if v.get("havoc_min_enemy_mods") == null:
		return
	if _bases.has(v):
		return
	var base := 0
	if v.has_meta(META_BASE):
		base = int(v.get_meta(META_BASE))
	else:
		base = int(v.get("havoc_min_enemy_mods"))
		v.set_meta(META_BASE, base)
	_bases[v] = base
	_levels.append(v)
	_dirty = true


# ---------------- 同步 ----------------

func _sync() -> void:
	var desired := Tuning.REQUIREMENT_ADD if should_add_requirement() else 0
	var prev := _applied
	if _dirty or desired != _applied:
		if _applied < 0:
			_applied = 0

		for level in _levels:
			if not is_instance_valid(level):
				continue
			var base := int(_bases.get(level, -1))
			if base < 0:
				continue
			var target := base + desired
			var cur := int(level.get("havoc_min_enemy_mods"))
			if cur == target:
				continue
			level.set("havoc_min_enemy_mods", target)
			print("[more_content_addon] 门槛同步 %s: %d -> %d"
				% [str(level.resource_path).get_file(), cur, target])

		if _applied != desired:
			print("[more_content_addon] ENEMY MOD 需求加成 = +%d" % desired)
		_applied = desired
		_dirty = false

	# 每次都对齐显示（幂等）：即使这次数值没变化，也把标题拉回与关卡一致。
	# 之前只在 _applied 变化时更新，导致「门槛已回退、标题还停在 /4」。
	_refresh_preview_requirement(prev, desired)


## 让 `ENEMY MOD (n/需求)` 与关卡资源保持一致（幂等，可重复调用）。
func _refresh_preview_requirement(prev: int, desired: int) -> void:
	if _panel == null or not is_instance_valid(_panel):
		# 全树遍历限流：找不到时最多 1s 扫一次（对局里选关 UI 已销毁，扫也是白扫）
		if _rescan_cd > 0.0:
			return
		_rescan_cd = RESCAN_INTERVAL
		_panel = _find_method_node(get_tree().root, "set_enemy_mod_requirement")
		if _panel != null:
			# 面板是新找到的：把它下面的卡片补连一次（防止网格被重建过）
			_connect_chip_cards(_panel, false)
	if _panel == null:
		return
	var shown := int(_panel.get("_required_enemy_mods"))
	if shown <= 0:
		# 本体已清空需求（未开浩劫 / 已确认进关），不硬塞。
		return

	var need := -1
	var lv = _previewed_level()
	if lv != null:
		# 首选：直接取当前预览关卡的**真实值**（幂等，多个实例重复调用也不会漂）
		need = maxi(1, int(lv.get("havoc_min_enemy_mods")))
	elif prev >= 0 and prev != desired:
		# 兜底：拿不到预览关卡（预览已关掉）时按增量补偿
		need = maxi(1, shown - prev + desired)
	if need < 0 or shown == need:
		return
	_panel.set_enemy_mod_requirement(need)


## 当前正在预览的关卡（本体在 _on_level_previewed 里把按钮记在 _open_level_button）。
func _previewed_level() -> Variant:
	if _level_select == null or not is_instance_valid(_level_select):
		# 与 _refresh_preview_requirement 共用重扫冷却，两处遍历合计最多 1s 一次
		if _rescan_cd > 0.0:
			return null
		_rescan_cd = RESCAN_INTERVAL
		_level_select = _find_method_node(get_tree().root, "prepare_level_selection")
	if _level_select == null:
		return null
	var btn = _level_select.get("_open_level_button")
	if btn == null or not is_instance_valid(btn):
		return null
	return btn.get("level")


func _find_method_node(root: Node, method: StringName) -> Node:
	if root == null:
		return null
	if root.has_method(method):
		return root
	for child in root.get_children():
		var hit := _find_method_node(child, method)
		if hit != null:
			return hit
	return null


## 是否要为当前角色加需求。
## 三个条件同时成立：① 浩劫已启用 ② 未启用后勤缺陷 ③ 本角色配置达到触发阈值。
func should_add_requirement() -> bool:
	if not _havoc_enabled():
		return false
	# 后勤缺陷启用时撤销这次加成（它自己作为一个 EnemyMod 正常计 1 点）。
	if _defect_enabled():
		return false
	var char_id := _current_char_id()
	if char_id == "":
		return false
	var entry := UserItemData.get_character(UserItemData.load_all(), char_id)
	return UserItemData.triggers_defect(entry)


# ---------------- 状态读取 ----------------

func _havoc_enabled() -> bool:
	if PlayerData == null:
		return false
	var modes = PlayerData.get("game_mode")
	if modes is Array:
		return modes.has(GameMode.HAVOC_ID)
	return false


func _defect_enabled() -> bool:
	if PlayerData == null:
		return false
	var modes = PlayerData.get("game_mode")
	if modes is Array:
		return modes.has(Tuning.DEFECT_ID)
	return false


## 把「选角时记下的场景路径」映射成 PlayerCard.id。
## 走 ModAPI 的公开列表，本体角色与 Mod 角色都能命中，不写死任何角色 id。
func _current_char_id() -> String:
	var scene_path := str(_player_scene)
	if scene_path == "":
		return ""
	for card in ModAPI.get_base_characters():
		if card != null and str(card.scene_path) == scene_path:
			return str(card.id)
	for card in ModAPI.get_characters():
		if card != null and str(card.scene_path) == scene_path:
			return str(card.id)
	return ""
