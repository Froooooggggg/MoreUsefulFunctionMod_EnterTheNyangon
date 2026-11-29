extends Node

## 支援角色增强（全部零改本体）：
##
##   芹奈：每个医疗包生成时复制一个隐形包（= 获取量翻倍）
##   Kei ：EX 范围 ×(1+0.015x)、继承子弹伤害 +0.015x、子弹 +2 穿透、
##         EX 结束按记录伤害结算、彩蛋道具
##   绫音：EX 额外继承玩家子弹伤害（向上取整）、每回合送 EX 充能、
##         拾取医疗包改为「计数 + 每 8 秒投放一个」（原「拾取即补」被拦掉）；
##         计数不跨回合，回合结束清零。
##
## 依据：
##   · SupportData.set_ex_modifiers / get_ex_range_mult（script/support_data.gd:91/159）
##   · Kei 光环半径：scenes/player_support/kei/kei_as.gd:42
##   · Kei 继承比例：scenes/player_support/kei/luminous_nova.gd:11 player_damage_mult=0.5
##   · Kei 穿透：同文件 :121 bullet_body.penetrate = p.stats.bullet_penetrate
##   · 绫音爆炸伤害：scenes/player_support/ayane/ayane_as.gd:89（base + bullet_damage*0.6）
##   · EX 起止：script/support_as.gd:54 emit_support_ex_active，结束 emit_support_ex_end
##   · 医疗包生成：scenes/manager/pick_item_manager.gd:104 on_medkit_spawned(ins)
##   · 医疗包生成闸门：pick_item_manager.gd:52 intercept_named("medkit_spawn_gate")
##   · 绫音「拾取即补」：scenes/player_support/ayane/ayane.gd:9 → add_medical_kit
##   · 首回合顺序：scenes/main/main.gd:90 first_round_start() → :92 game_add_support()
##     （round_start 早于 EX 费用初始化，所以充能必须延后到 ex_cost > 0 再发）

const Tuning := preload("res://mods/more_content_addon/core/tuning.gd")

const KEI_GUN_SCRIPT := "luminous_nova.gd"
const KEI_BODY_SCRIPT := "kei_summoned.gd"
const AYANE_AS_SCRIPT := "ayane_as.gd"
const MEDKIT_CLONE_META := "mca_medkit_clone"
const MEDKIT_SERINA_SCENE := "res://mods/more_content_addon/defs/scenes/medical_kit_serina.tscn"
const EX_MODIFIER_KEY := "mca_kei"

var _player_scene: String = ""

var _kei_gun: Node = null
var _kei_gun_base: float = 0.5
var _ayane_as: Node = null
var _ayane_as_base: int = 500

## Kei EX 期间记录的玩家侧总伤害
var _recording: bool = false
var _recorded: float = 0.0

## 彩蛋每局只发一次
var _egg_granted: bool = false

## 芹奈：医疗包场景是否已换成专用版
var _medkit_swapped: bool = false
var _medkit_original: PackedScene = null

## 绫音：欠玩家的医疗包数量（拾取 +1，每 8 秒 -1 并投放一个）
var _ayane_pending: int = 0
## 本次拾取要拦掉「拾取即补」的那一次生成
var _ayane_block_next: bool = false
var _ayane_timer: Timer = null
## 充能发放是否已在等待（避免同一回合重复排程）
var _energy_pending: bool = false

## Mod 设置（兄弟节点 ModSettings）；缺失时按「开启」处理
var _settings: Node = null


func _ready() -> void:
	get_tree().node_added.connect(_on_node_added)
	GameEvents.player_card_id.connect(_on_player_card)
	GameEvents.support_ex_active.connect(_on_ex_active)
	GameEvents.support_ex_end.connect(_on_ex_end)
	GameEvents.enemy_damage_taken.connect(_on_enemy_damage)
	GameEvents.round_start.connect(_on_round_start)
	GameEvents.round_end.connect(_on_round_end)
	# Boss 回合只发 boss_round_end，不会走 round_end（GameEvents.gd:286），单独接一次
	GameEvents.boss_round_end.connect(_on_round_end)
	GameEvents.player_taken_medkit.connect(_on_medkit_taken)
	SupportData.support_lv_up.connect(_on_lv_up)
	ExtensionHooks.on_medkit_spawned = Callable(self, "_on_medkit_spawned")
	_settings = get_parent().get_node_or_null("ModSettings")
	if _settings != null:
		_settings.support_enhance_changed.connect(_on_setting_changed)
	# 生成闸门：只用来拦掉绫音「拾取即补」那一次，其它生成一律放行。
	# 这个槽位是单 Callable，被别的 Mod 占用时不抢。
	ExtensionHooks.medkit_spawn_gate = Callable(self, "_on_medkit_gate")
	_ensure_ayane_timer()


## 设置模块（ModSettings）解析。不依赖 _ready 时的兄弟节点顺序：
## 找不到就延后到每次 _enabled() 时再找，找到后补上信号连接。
func _settings_node() -> Node:
	if _settings != null and is_instance_valid(_settings):
		return _settings
	_settings = null
	var parent := get_parent()
	if parent != null:
		_settings = parent.get_node_or_null("ModSettings")
	if _settings == null and is_inside_tree():
		_settings = get_tree().get_first_node_in_group("mca_mod_settings")
	if _settings != null \
			and not _settings.support_enhance_changed.is_connected(_on_setting_changed):
		_settings.support_enhance_changed.connect(_on_setting_changed)
	return _settings


## 开关关掉就完全走原版：所有强化入口都过这个判断。
func _enabled() -> bool:
	var st := _settings_node()
	return st == null or bool(st.support_enhance)


func _on_setting_changed(on: bool) -> void:
	if on:
		_refresh_all()
		_sync_medkit_scene()
		_seed_equip_cards()
		return
	# 关闭：还原所有被改写过的状态
	_recording = false
	_recorded = 0.0
	_energy_pending = false
	SupportData.clear_ex_modifiers(EX_MODIFIER_KEY)
	_apply_kei_gun_bonus()
	_sync_medkit_scene()
	if _ayane_as != null and is_instance_valid(_ayane_as):
		_ayane_as.set("explosion_damage", _ayane_as_base)
	_ayane_pending = 0
	_ayane_block_next = false
	if _ayane_timer != null:
		_ayane_timer.stop()
	print("[more_content_addon] 已恢复原版支援机制")


func _on_node_added(node: Node) -> void:
	if node == null:
		return
	var script := _script_file(node)
	if script == KEI_GUN_SCRIPT:
		_bind_kei_gun(node)
	elif script == AYANE_AS_SCRIPT:
		_ayane_as = node
		_ayane_as_base = int(node.get("explosion_damage"))
	# 芹奈：装备卡出现在场景里时补一次起始档位（节点此时可能还没 _ready）
	if node.get("equip_card") != null:
		_seed_equip_card.call_deferred(node)


func _on_player_card(player: String) -> void:
	_player_scene = player


func _on_round_start() -> void:
	_refresh_all()
	_sync_medkit_scene()
	_seed_equip_cards()
	_grant_round_energy()
	_maybe_easter_egg()
	if PlayerData.now_round > 1:
		_egg_granted = false


## 计数器不跨回合：回合结束直接清零，欠的包不带进下一回合。
## （场地里已经投放的医疗包由本体 item_clear_unit() 回收 —— medical_kit 根节点在 HealthItem 组）
func _on_round_end() -> void:
	_ayane_pending = 0
	_ayane_block_next = false
	if _ayane_timer != null:
		_ayane_timer.stop()


func _on_lv_up(_lv: int) -> void:
	_refresh_all()


func _refresh_all() -> void:
	if not _enabled():
		SupportData.clear_ex_modifiers(EX_MODIFIER_KEY)
		_apply_kei_gun_bonus()
		return
	var sid := _support_id()
	if sid == Tuning.KEI_SCENE:
		var lv := mini(_support_level(), Tuning.KEI_LV_CAP)
		SupportData.set_ex_modifiers(EX_MODIFIER_KEY, {
			"range_mult": 1.0 + Tuning.KEI_RANGE_PER_LV * float(lv),
		})
		_apply_kei_gun_bonus()
	elif SupportData.ex_modifier_sources.has(EX_MODIFIER_KEY):
		SupportData.clear_ex_modifiers(EX_MODIFIER_KEY)


# ---------------- Kei ----------------

func _bind_kei_gun(gun: Node) -> void:
	if gun == null:
		return
	var body := _kei_ancestor(gun)
	if body == null:
		return
	if _kei_gun != gun:
		_kei_gun = gun
		_kei_gun_base = float(gun.get("player_damage_mult"))
		if not gun.is_connected("shoot_bullet", _on_kei_shot):
			gun.connect("shoot_bullet", _on_kei_shot)
	_apply_kei_gun_bonus()


## 继承子弹伤害 +0.015x：直接改 Kei 那把枪的继承比例（默认 0.5）。
func _apply_kei_gun_bonus() -> void:
	if _kei_gun == null or not is_instance_valid(_kei_gun):
		return
	if not _enabled() or _support_id() != Tuning.KEI_SCENE:
		_kei_gun.set("player_damage_mult", _kei_gun_base)
		return
	var lv := mini(_support_level(), Tuning.KEI_LV_CAP)
	_kei_gun.set("player_damage_mult",
		_kei_gun_base + Tuning.KEI_DAMAGE_PER_LV * float(lv))


## shoot_bullet 在 bullet_hit_damage 之后触发（同一次 emit 的连接顺序），
## 所以这里加穿透不会被本体覆盖。
func _on_kei_shot(bullet_body) -> void:
	if bullet_body == null or not is_instance_valid(bullet_body):
		return
	if not _enabled() or _support_id() != Tuning.KEI_SCENE:
		return
	bullet_body.set("penetrate", int(bullet_body.get("penetrate")) + Tuning.KEI_PENETRATE_BONUS)


func _on_ex_active() -> void:
	if not _enabled():
		return
	if _support_id() == Tuning.AYANE_SCENE:
		_apply_ayane_inherit()
	if _support_id() != Tuning.KEI_SCENE:
		return
	_recording = true
	_recorded = 0.0


func _on_enemy_damage(final_damage: int, damage_data, _body_path) -> void:
	if not _enabled() or not _recording or damage_data == null:
		return
	# 只统计玩家侧来源，避免把敌方自伤/环境伤害算进来
	if str(damage_data.source) == GameTags.ENEMY:
		return
	_recorded += float(final_damage)


func _on_ex_end() -> void:
	if not _enabled() or not _recording:
		return
	_recording = false
	var total := _recorded
	_recorded = 0.0
	if total <= 0.0 or _support_id() != Tuning.KEI_SCENE:
		return
	var ratio := _kei_execute_ratio()
	if ratio <= 0.0:
		return
	var target := _highest_hp_enemy()
	if target == null:
		return
	var stats = target.get("stats")
	if stats == null:
		return
	var max_hp := int(stats.get("max_hp"))
	if max_hp <= 0:
		return
	var amount := int(min(total * ratio, float(max_hp) * Tuning.KEI_EXECUTE_CAP_RATIO))
	if amount <= 0:
		return
	ExtraDamage.request(target, DamageData.true_hit(amount, GameTags.EQUIP, self))
	print("[more_content_addon] Kei EX 结算：记录 %.0f，对 %s 造成 %d（上限 %d）"
		% [total, str(target.name), amount, int(float(max_hp) * Tuning.KEI_EXECUTE_CAP_RATIO)])


func _kei_execute_ratio() -> float:
	var lv := _support_level()
	if lv >= 30:
		return float(Tuning.KEI_EXECUTE_RATIOS[30])
	if lv >= 20:
		return float(Tuning.KEI_EXECUTE_RATIOS[20])
	if lv >= 10:
		return float(Tuning.KEI_EXECUTE_RATIOS[10])
	return 0.0


func _highest_hp_enemy() -> Node:
	var best: Node = null
	var best_hp := -1
	for e in get_tree().get_nodes_in_group("Enemy"):
		if e == null or not is_instance_valid(e) or e.is_queued_for_deletion():
			continue
		if e.get("is_idle") == 1:
			continue
		var stats = e.get("stats")
		if stats == null:
			continue
		if int(stats.get("hp")) <= 0:
			continue
		var mhp := int(stats.get("max_hp"))
		if mhp > best_hp:
			best_hp = mhp
			best = e
	return best


# ---------------- 绫音 ----------------

## EX 额外继承：本体公式是 (explosion_damage + bullet_damage*0.6) * ...，
## 这里把增量塞进 explosion_damage，等价于加进同一个括号；向上取整后误差为正。
func _apply_ayane_inherit() -> void:
	if _ayane_as == null or not is_instance_valid(_ayane_as):
		return
	var lv := mini(_support_level(), Tuning.AYANE_LV_CAP)
	if lv <= 0:
		return
	var player := _player()
	if player == null:
		return
	var pd := float(player.stats.bullet_damage)
	var power := maxf(0.01, SupportData.get_ex_power_mult())
	var extra := ceili(Tuning.AYANE_INHERIT_PER_LV * float(lv) * pd / power)
	_ayane_as.set("explosion_damage", _ayane_as_base + int(extra))


func _grant_round_energy() -> void:
	if not _enabled() or _energy_pending:
		return
	if _support_id() != Tuning.AYANE_SCENE:
		return
	var lv := mini(_support_level(), Tuning.AYANE_ENERGY_LV_CAP)
	if lv <= 0:
		return
	_energy_pending = true
	var amount := maxi(Tuning.AYANE_ENERGY_BASE, Tuning.AYANE_ENERGY_PER_LV * lv)
	_apply_round_energy.call_deferred(amount)


## 首回合的 round_start 早于 SupportData.game_add_support()（main.gd:90 → :92），
## 那时 ex_cost 还是 0，add_ex_charge() 会直接丢弃。所以等费用就绪再发。
func _apply_round_energy(amount: int) -> void:
	for _i in 180:
		if SupportData.ex_cost > 0:
			break
		await get_tree().process_frame
	_energy_pending = false
	if SupportData.ex_cost <= 0:
		return
	if _support_id() != Tuning.AYANE_SCENE:
		return
	SupportData.add_ex_charge(float(amount))
	print("[more_content_addon] 绫音回合充能 +%d（%d/%d）"
		% [amount, SupportData.now_cost, SupportData.ex_cost])


## 绫音（削弱）：拾取不再立刻补一个，改成「欠账」；
## 每 8 秒计数器 -1 并向场地投放一个，多次拾取共用同一条节拍。
func _ensure_ayane_timer() -> void:
	if _ayane_timer != null:
		return
	_ayane_timer = Timer.new()
	_ayane_timer.name = "AyaneMedkitTimer"
	_ayane_timer.wait_time = Tuning.AYANE_MEDKIT_INTERVAL
	_ayane_timer.one_shot = false
	# 过场/商店时整棵树暂停，节拍也应该停住，不要在那时往场地里塞医疗包
	_ayane_timer.process_mode = Node.PROCESS_MODE_PAUSABLE
	_ayane_timer.timeout.connect(_on_ayane_medkit_tick)
	add_child(_ayane_timer)


func _on_medkit_taken(_taken_position: Vector2) -> void:
	if not _enabled() or _support_id() != Tuning.AYANE_SCENE:
		return
	# 联机由 host 统一聚合生成，本端不重复计数（与 ayane.gd 的 _special_effect 同条件）
	if ExtensionHooks.intercept_named("is_lan_session", []):
		return
	# 拦掉 ayane.gd 紧接着发起的那次「拾取即补」
	_ayane_block_next = true
	_clear_ayane_block.call_deferred()
	_ayane_pending += 1
	if _ayane_timer != null and _ayane_timer.is_stopped():
		_ayane_timer.start()
	print("[more_content_addon] 绫音医疗包计数 = %d" % _ayane_pending)


func _clear_ayane_block() -> void:
	_ayane_block_next = false


func _on_medkit_gate(_manager, _spawn_position) -> bool:
	if not _ayane_block_next:
		return false
	_ayane_block_next = false
	return true


func _on_ayane_medkit_tick() -> void:
	if _ayane_timer == null:
		return
	if _support_id() != Tuning.AYANE_SCENE:
		_ayane_pending = 0
		_ayane_timer.stop()
		return
	if _ayane_pending <= 0:
		_ayane_timer.stop()
		return
	var manager := get_tree().get_first_node_in_group("PickManager")
	if manager == null or not bool(manager.get("can_spawn")):
		# 回合外 / 过场：不扣计数，下个节拍再看
		return
	_ayane_pending -= 1
	manager.call("add_medical_kit", Vector2.ZERO)
	if _ayane_pending <= 0:
		_ayane_timer.stop()
	print("[more_content_addon] 绫音投放医疗包，剩余计数 = %d" % _ayane_pending)


# ---------------- 芹奈 ----------------

## 每个医疗包生成时复制一个隐形包：拾取效果走本体同一套逻辑，等于「捡到两个」。
func _on_medkit_spawned(ins) -> void:
	if not _enabled() or _support_id() != Tuning.SERINA_SCENE:
		return
	if ins == null or not is_instance_valid(ins):
		return
	if ins.has_meta(MEDKIT_CLONE_META):
		return
	var parent = ins.get_parent()
	if parent == null:
		return
	var clone = ins.duplicate()
	if clone == null:
		return
	clone.set_meta(MEDKIT_CLONE_META, true)
	parent.add_child(clone)
	if clone is Node2D and ins is Node2D:
		(clone as Node2D).global_position = (ins as Node2D).global_position
	# 只隐藏渲染，不影响 Area2D 的拾取判定
	clone.modulate = Color(1, 1, 1, 0)


# ---------------- 彩蛋 ----------------

## 芹奈：把 PickManager 的医疗包场景换成「金币固定 10」的版本（只在她出战时）。
func _sync_medkit_scene() -> void:
	var manager := get_tree().get_first_node_in_group("PickManager")
	if manager == null:
		return
	if not _enabled():
		if _medkit_swapped and _medkit_original != null:
			manager.set("medical_kit", _medkit_original)
			_medkit_swapped = false
		return
	if _support_id() == Tuning.SERINA_SCENE:
		if _medkit_swapped:
			return
		var scene: PackedScene = load(MEDKIT_SERINA_SCENE)
		if scene == null:
			push_warning("[more_content_addon] 芹奈医疗包场景加载失败：%s" % MEDKIT_SERINA_SCENE)
			return
		_medkit_original = manager.get("medical_kit")
		manager.set("medical_kit", scene)
		_medkit_swapped = true
	elif _medkit_swapped and _medkit_original != null:
		manager.set("medical_kit", _medkit_original)
		_medkit_swapped = false


## 芹奈：支援等级 10/20/30 → 装备卡起始档位 T1/T2/T3。
## 每回合都检查一次，只往上补（玩家自己升过级的不会被降回去）。
func _seed_equip_cards() -> void:
	if not _enabled():
		return
	var tier := _serina_equip_tier()
	if tier <= 0:
		return
	_seed_cards_recursive(get_tree().root, tier)


func _seed_cards_recursive(node: Node, tier: int) -> void:
	if node == null:
		return
	if node.get("equip_card") != null:
		_ensure_equip_tier(node, tier)
	for child in node.get_children():
		_seed_cards_recursive(child, tier)


func _seed_equip_card(card: Node) -> void:
	await get_tree().process_frame
	if card == null or not is_instance_valid(card):
		return
	_ensure_equip_tier(card, _serina_equip_tier())


func _ensure_equip_tier(card: Node, tier: int) -> void:
	if tier <= 0 or card == null or not is_instance_valid(card):
		return
	if card.get("t_num") == null:
		return
	var old_tier := int(card.get("t_num"))
	if old_tier >= tier:
		return
	# 价格随档位走：本体每次升级 cost_mult += 0.3，这里补上被跳过的级数
	var cost_mult = card.get("cost_mult")
	if cost_mult != null:
		card.set("cost_mult", float(cost_mult) + Tuning.EQUIP_COST_STEP * float(tier - old_tier))
	card.set("t_num", tier)
	# 与本体 item_upgrade 一致：先截断再取整（t_num 2 → T1、3 → T2）
	var icon_num: int = int(float(tier + 1) / 2.0)
	card.set("icon_num", icon_num)
	var equip = card.get("equip_card")
	var tex_rect = card.get("texture_rect")
	if tex_rect != null and equip != null and icon_num >= 0 and icon_num < equip.icon.size():
		tex_rect.texture = equip.icon[icon_num]
	var label = card.get("label")
	if label != null:
		label.text = "T" + str(icon_num)
	if card.has_method("cost_count"):
		card.call("cost_count")
	card.call("item_text_get")
	card.call("item_text_count")


func _serina_equip_tier() -> int:
	if _support_id() != Tuning.SERINA_SCENE:
		return 0
	var lv := _support_level()
	var tier := 0
	for req in Tuning.SERINA_EQUIP_LEVELS.keys():
		if lv >= int(req):
			tier = maxi(tier, int(Tuning.SERINA_EQUIP_LEVELS[req]))
	return tier


func _maybe_easter_egg() -> void:
	if not _enabled() or _egg_granted or PlayerData.now_round > 1:
		return
	if _support_id() != Tuning.KEI_SCENE:
		return
	var char_id := _player_scene.get_file().get_basename()
	if not Tuning.KEI_EASTER_EGG_CHARS.has(char_id):
		return
	var manager := _find_upgrade_manager()
	if manager == null:
		return
	_egg_granted = true
	for id in Tuning.KEI_EASTER_EGG_ITEMS:
		var res = load("res://resources/upgrades/%s.tres" % str(id))
		if res != null:
			manager.call("apply_upgrade", res)
			print("[more_content_addon] 彩蛋：获得 %s" % str(id))


# ---------------- 工具 ----------------

func _support_id() -> String:
	if SupportData == null:
		return ""
	var card = SupportData.game_support
	if card == null:
		return ""
	return str(card.support_id)


func _support_level() -> int:
	if SupportData == null:
		return 0
	return int(SupportData.now_lv)


func _player() -> Node:
	return get_tree().get_first_node_in_group("Player")


func _script_file(node: Node) -> String:
	var scr = node.get_script()
	if scr == null:
		return ""
	return str(scr.resource_path).get_file()


func _kei_ancestor(node: Node) -> Node:
	var cur := node.get_parent()
	while cur != null:
		if _script_file(cur) == KEI_BODY_SCRIPT:
			return cur
		cur = cur.get_parent()
	return null


func _find_upgrade_manager() -> Node:
	return _find_with_method(get_tree().root, "apply_upgrade")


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
