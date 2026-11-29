extends Node

## 支援技能文本重写（仅本 Mod 的三位支援）。
##
## 本体支援商店用两个普通 Label 显示 tr(<id>_ps / <id>_ex)，无法分段变色。
## 这里在运行时给它们各盖一个 RichTextLabel（位置/字号/描边都照抄），
## 只在本 Mod 的支援上启用；其它支援原样显示。
##
## 颜色规则（按需求）：
##   · 会随等级变化的数字 → 蓝
##   · 已经到顶不再变化 → 白
##   · 等级不够、尚未解锁 → 灰「提升到10级启用」

const Tuning := preload("res://mods/more_content_addon/core/tuning.gd")

const PS_PATH := "Node2D/Node2D2/support_shop/skill/Node2D2/ps"
const EX_PATH := "Node2D/Node2D2/support_shop/skill/Node2D/ex_skill"

const COLOR_CHANGING := "#6FB6E8"   # 蓝
const COLOR_MAXED := "#FFFFFF"      # 白
const COLOR_LOCKED := "#8E8E8E"     # 灰

const POLL := 0.15
## 未绑定时重新全树查找的间隔。商店节点不在树里时（对局中）每 0.15s
## 走一遍整棵树是纯浪费；1s 一次足够，回到菜单还有 node_added 立即兜底。
const REBIND_INTERVAL := 1.0

## 被动区 Label 只有 20px 高（两行封顶），新文本要放三行，RTL 需要加高。
## 可用空间：ps 顶部(241) 到 EX 头部(277) ≈ 36px；实测三行内容高 33px，取 34 留 1px 余量。
const PS_RTL_HEIGHT := 34.0

var _ps: Label = null
var _ex: Label = null
var _ps_rtl: RichTextLabel = null
var _ex_rtl: RichTextLabel = null
var _accum := 0.0
## 距上次全树重绑的时长（未绑定期间才累计）
var _rebind_age: float = REBIND_INTERVAL


func _ready() -> void:
	get_tree().node_added.connect(_on_node_added)
	_bind.call_deferred()


func _on_node_added(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	if node.name == "ps" or node.name == "ex_skill":
		_bind.call_deferred()


func _bind() -> void:
	if _ps == null:
		var n := _find_shop_label("ps")
		if n != null:
			_ps = n
			_ps_rtl = _make_rtl(n)
	if _ex == null:
		var n2 := _find_shop_label("ex_skill")
		if n2 != null:
			_ex = n2
			_ex_rtl = _make_rtl(n2)


func _find_shop_label(target: String) -> Label:
	var root := get_tree().root
	var hit := _walk(root, target, 0)
	return hit


func _walk(node: Node, target: String, depth: int) -> Label:
	if node == null or depth > 24:
		return null
	if node.name == target and node is Label:
		var p := node.get_parent()
		var gp := p.get_parent() if p != null else null
		if p != null and gp != null and gp.name == "skill":
			return node
	for c in node.get_children():
		var h := _walk(c, target, depth + 1)
		if h != null:
			return h
	return null


func _make_rtl(src: Label) -> RichTextLabel:
	var rtl := RichTextLabel.new()
	rtl.name = "McaSkillText"
	rtl.bbcode_enabled = true
	rtl.scroll_active = false
	rtl.fit_content = false
	rtl.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	rtl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rtl.position = src.position
	rtl.size = src.size
	var font := src.get_theme_font("font")
	var fsize := src.get_theme_font_size("font_size")
	if font != null:
		rtl.add_theme_font_override("normal_font", font)
	rtl.add_theme_font_size_override("normal_font_size", fsize)
	rtl.add_theme_constant_override("line_separation", 0)
	rtl.add_theme_constant_override("outline_size", 5)
	rtl.add_theme_color_override("font_outline_color", Color(0.212, 0.212, 0.212))
	rtl.add_theme_constant_override("shadow_offset_x", 2)
	rtl.add_theme_constant_override("shadow_offset_y", 2)
	rtl.add_theme_color_override("font_shadow_color", Color(0.212, 0.212, 0.212))
	rtl.add_theme_color_override("default_color", Color(1, 1, 1))
	rtl.visible = false
	src.get_parent().add_child(rtl)
	return rtl


func _process(delta: float) -> void:
	_accum += delta
	if _accum < POLL:
		return
	_accum = 0.0
	if _ps == null or not is_instance_valid(_ps):
		# 商店不在树里（对局中）：限制全树重绑频率，别每 0.15s 走一遍整棵树
		_rebind_age += POLL
		if _rebind_age < REBIND_INTERVAL:
			return
		_rebind_age = 0.0
		_ps = null
		_ps_rtl = null
		_bind()
		return
	_rebind_age = 0.0
	_sync_one(_ps, _ps_rtl, true)
	if _ex != null and is_instance_valid(_ex):
		_sync_one(_ex, _ex_rtl, false)


func _sync_one(label: Label, rtl: RichTextLabel, is_ps: bool) -> void:
	if rtl == null or not is_instance_valid(rtl):
		return
	var key := str(label.text)
	var suffix := "_ps" if is_ps else "_ex"
	var sid := ""
	if key.ends_with(suffix):
		sid = key.substr(0, key.length() - suffix.length())
	if not _managed(sid):
		if rtl.visible:
			rtl.visible = false
			label.visible = true
		return
	var lv := _level(sid)
	var bb := _ps_text(sid, lv) if is_ps else _ex_text(sid, lv)
	rtl.position = label.position
	rtl.size = label.size
	if is_ps:
		# 原 Label 只有 20px 高（两行封顶）；三行文本需要加高，且不越到 EX 头部
		rtl.size.y = PS_RTL_HEIGHT
	if rtl.text != bb:
		rtl.text = bb
	if not rtl.visible:
		rtl.visible = true
		label.visible = false


func _managed(sid: String) -> bool:
	return sid == Tuning.SERINA_SCENE or sid == Tuning.KEI_SCENE or sid == Tuning.AYANE_SCENE


func _level(sid: String) -> int:
	var data = SupportData.support_data.get(sid, {})
	if data is Dictionary:
		return int(data.get("LV", 0))
	return 0


## 0 = 还会变（蓝）  1 = 到顶（白）  2 = 未解锁（灰）
## 百分比数字：整数就显示整数，否则保留一位小数
func _num(v: float) -> String:
	if is_equal_approx(v, roundf(v)):
		return str(int(roundf(v)))
	return "%.1f" % v


func _c(text: String, state: int) -> String:
	var col := COLOR_CHANGING
	if state == 1:
		col = COLOR_MAXED
	elif state == 2:
		col = COLOR_LOCKED
	return "[color=%s]%s[/color]" % [col, text]


func _ps_text(sid: String, lv: int) -> String:
	if sid == Tuning.SERINA_SCENE:
		var tier := 0
		if lv >= 30:
			tier = 3
		elif lv >= 20:
			tier = 2
		elif lv >= 10:
			tier = 1
		var line2 := ""
		if tier <= 0:
			line2 = _c("提升到10级启用", 2)
		else:
			line2 = "开局所有装备升级到 Lv." + _c(str(tier), 1 if tier >= 3 else 0)
		return "医疗箱生成量翻倍且必落脚下，每个医疗箱治疗量翻倍（金币仍然是20个），治疗量溢出50%时奖励10金币。\n" + line2
	if sid == Tuning.KEI_SCENE:
		var cap := mini(lv, Tuning.KEI_LV_CAP)
		var inherit := 50.0 + Tuning.KEI_DAMAGE_PER_LV * 100.0 * float(cap)
		var st := 1 if lv >= Tuning.KEI_LV_CAP else 0
		return "作为召唤物登场，继承" + _c("%.0f%%" % inherit, st) + "子弹伤害。\n" \
			+ "若前排角色为爱丽丝，开局额外获得「小小凯伊」和「扫地机器人」。"
	# ayane
	return "拾取医疗包后计数" + _c("+1", 1) + "，每" + _c("8", 1) + "秒消耗一层并投放一个。\n" \
		+ "回合结束清空计数。"


func _ex_text(sid: String, lv: int) -> String:
	if sid == Tuning.SERINA_SCENE:
		return "8s内治疗效果" + _c("+50%", 1) + "，每秒回复" + _c("5%", 1) + "最大生命，\n" \
			+ "期间溢出的治疗量转化为临时生命。"
	if sid == Tuning.KEI_SCENE:
		var cap := mini(lv, Tuning.KEI_LV_CAP)
		var range_pct := Tuning.KEI_RANGE_PER_LV * 100.0 * float(cap)
		var range_st := 1 if lv >= Tuning.KEI_LV_CAP else 0
		var head := "8s内继承玩家子弹射速，范围内玩家子弹伤害+120%、召唤物+25%，光环范围" \
			+ _c("+%s%%" % _num(range_pct), range_st) + "。\n"
		if lv < 10:
			return head + _c("EX结束时结算记录伤害：提升到10级启用", 2)
		var ratio := 0.0
		if lv >= 30:
			ratio = float(Tuning.KEI_EXECUTE_RATIOS[30])
		elif lv >= 20:
			ratio = float(Tuning.KEI_EXECUTE_RATIOS[20])
		else:
			ratio = float(Tuning.KEI_EXECUTE_RATIOS[10])
		var st := 1 if lv >= 30 else 0
		return head + "EX持续期间记录玩家造成的伤害，结束后对全场血量上限最高的敌人造成记录伤害的" \
			+ _c("%d%%" % int(ratio * 100.0), st) + "（最大不超过敌人血量上限30%）。"
	# ayane
	var cap2 := mini(lv, Tuning.AYANE_LV_CAP)
	var inherit2 := Tuning.AYANE_INHERIT_PER_LV * 100.0 * float(cap2)
	var st2 := 1 if lv >= Tuning.AYANE_LV_CAP else 0
	return "全图轰炸" + _c("50", 1) + "发，每发" + _c("500", 1) + "基础爆炸伤害。\n" \
		+ "额外继承" + _c("%s%%" % _num(inherit2), st2) + "子弹伤害。\n" \
		+ "每回合开始回复" + _c(str(Tuning.AYANE_ENERGY_BASE), 1) + "点EX能量。"
