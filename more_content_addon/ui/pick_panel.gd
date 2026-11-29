extends Control

## 抽选权重配置面板。
##
## 视觉基准全部取自本体：
##   · 道具图标：AbilityUpgrade.icon（32×32），格底用 RARITY_COLORS 着色
##     —— 与 ui/test_item_card.gd（测试房 ARTIFACT 网格）同一套做法；
##   · 长描述：HoverTooltipBinding + ui/hover_tooltip.tscn
##     —— 与道具卡悬浮说明同一套宿主，支持任意长文本。
##
## 交互：
##   点空槽 → 图标网格选道具；点已填槽 → 清空。
##   Esc：先关网格，再关面板，且不让底层选人菜单响应（在 _input 消费）。
##
## 所有文案集中在 TEXT 里，等用户给正文后替换（见交付说明的「文本槽位表」）。

const UserItemData := preload("res://mods/more_content_addon/core/user_item_data.gd")
const Tuning := preload("res://mods/more_content_addon/core/tuning.gd")

const THEME_PATH := "res://fonts/theme.tres"
const UPGRADE_MANAGER_SCENE := "res://scenes/manager/upgrade_manager.tscn"
const DASHED_RECT_PATH := "res://mods/more_content_addon/ui/dashed_rect.gd"

const SLOT_SIZE := Vector2(48, 48)
const CELL_SIZE := Vector2(40, 40)
const ICON_PX := 32.0
const PICKER_COLUMNS := 12
const PANEL_WIDTH := 600.0
const PICKER_WIDTH := 600.0
const PICKER_HEIGHT := 320.0

## 用户 2026-11-29 裁定：面板不透明度 80%（即 20% 透明），保证文字可读。
const FILL_COLOR := Color(0.04, 0.055, 0.09, 0.8)
const BORDER_COLOR := Color(0.72, 0.76, 0.84, 0.9)
const EMPTY_FILL := Color(0.14, 0.15, 0.20, 0.95)

## 文本槽位。文案 1–4 为用户给定原文，不要改写。
const TEXT := {
	"title": "工程部的装备支援！",
	"boost_hint": "提升池 装备出现概率大幅上升(首回合不会触发，若局内获取到了选中装备，该池内其余装备在获取回合在内的三回合内提升效果将会暂时弱化)",
	"reduce_hint": "排除池 装备出现概率大幅下降",
	"footnote": "如果用了虚线格以外的格，将会使得浩劫芯片所需的总数+1 (若启用浩劫芯片的话)",
	"picker_title": "选择一件物品",
	"empty_slot": "点击添加",
	"tap_clear": "点击删除",
	"close": "×",
}

var char_id: String = ""

var _entry: Dictionary = {}
var _data: Dictionary = {}
var _theme_res: Theme = null
var _pool: Array = []
var _pool_loaded := false

var _slot_row_boost: HBoxContainer
var _slot_row_reduce: HBoxContainer
var _picker: Control = null
var _picker_slot: String = ""
var _tooltip_bindings: Array = []

## 道具池缓存（脚本级）。面板每次打开都会 new 一个新实例，
## 若不缓存，每次都要实例化 upgrade_manager 并读 130 个资源（实测 100ms+）。
static var _pool_cache: Array = []
static var _pool_cached := false


func _ready() -> void:
	_data = UserItemData.load_all()
	_entry = UserItemData.get_character(_data, char_id)

	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_theme_res = load(THEME_PATH) if ResourceLoader.exists(THEME_PATH) else null
	if _theme_res != null:
		theme = _theme_res

	_ensure_pool()
	_build()
	_refresh_slots()


# ---------------- 输入 ----------------

## 用 _input（早于所有 _unhandled_input）抢 Esc：
## 实测本体选人菜单的 Esc 在 menu_screen.gd 的 _unhandled_input("pause") 里，
## 这里消费后它就不会收到，面板关闭时菜单不会被一起关掉。
func _input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return
	if key.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		if _picker != null and is_instance_valid(_picker):
			_close_picker()
		else:
			_close_panel()
		return
	# 模态：挡掉底层菜单的方向键/确认键，避免面板开着时切换社团或选角。
	for action in ["ui_left", "ui_right", "ui_up", "ui_down", "ui_accept"]:
		if key.is_action_pressed(action):
			get_viewport().set_input_as_handled()
			return


# ---------------- 构建 ----------------

func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(PANEL_WIDTH, 0)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.add_theme_stylebox_override("panel", _panel_style())
	center.add_child(panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	panel.add_child(margin)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	margin.add_child(col)

	# 标题行
	var title_row := HBoxContainer.new()
	col.add_child(title_row)
	var title := _make_label(TEXT["title"], 18)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(title)
	var close_btn := Button.new()
	close_btn.text = TEXT["close"]
	close_btn.custom_minimum_size = Vector2(24, 24)
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.pressed.connect(_close_panel)
	title_row.add_child(close_btn)

	# 提升区
	col.add_child(_make_label(TEXT["boost_hint"], 16))
	_slot_row_boost = HBoxContainer.new()
	_slot_row_boost.add_theme_constant_override("separation", 8)
	col.add_child(_slot_row_boost)

	# 降低区
	col.add_child(_make_label(TEXT["reduce_hint"], 16))
	_slot_row_reduce = HBoxContainer.new()
	_slot_row_reduce.add_theme_constant_override("separation", 8)
	col.add_child(_slot_row_reduce)

	# 底部说明
	var note := _make_label(TEXT["footnote"], 14)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(note)


func _make_label(text: String, font_size: int) -> Label:
	var l := Label.new()
	l.text = text
	# 超长时换行而不是溢出面板；正常长度仍按实测字数上限排一行。
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", font_size)
	return l


func _panel_style() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = FILL_COLOR
	sb.border_color = BORDER_COLOR
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(2)
	sb.set_content_margin_all(2)
	return sb


# ---------------- 稀有度 / 图标 ----------------

## 与 ui/test_item_card.gd 的格底算法一致：同色相压饱和压亮度。
func _rarity_box(rare: int, hover: bool) -> StyleBoxFlat:
	var colors: Array = AbilityUpgrade.RARITY_COLORS
	var idx := clampi(rare, 0, colors.size() - 1)
	var base: Color = colors[idx]
	var bg := base.from_hsv(base.h, 0.65, 0.7)
	if hover:
		bg = bg.lightened(0.16)
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(2)
	sb.set_border_width_all(1)
	sb.border_color = bg.from_hsv(bg.h, 0.9, 0.9).lightened(0.35)
	return sb


func _empty_box(hover: bool) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = EMPTY_FILL.lightened(0.12) if hover else EMPTY_FILL
	sb.set_corner_radius_all(2)
	sb.set_border_width_all(1)
	sb.border_color = Color(0.55, 0.58, 0.66, 0.9)
	return sb


## 32×32 图标居中放进按钮，NEAREST 采样保持像素锐利（格底由按钮样式画）。
func _make_icon(tex: Texture2D) -> TextureRect:
	var t := TextureRect.new()
	t.texture = tex
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	t.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	t.set_anchors_preset(Control.PRESET_CENTER, true)
	t.offset_left = -ICON_PX * 0.5
	t.offset_top = -ICON_PX * 0.5
	t.offset_right = ICON_PX * 0.5
	t.offset_bottom = ICON_PX * 0.5
	return t


# ---------------- 槽位 ----------------

func _refresh_slots() -> void:
	_tooltip_bindings.clear()
	_rebuild_row(_slot_row_boost, UserItemData.SLOT_BOOST, UserItemData.MAX_BOOST)
	_rebuild_row(_slot_row_reduce, UserItemData.SLOT_REDUCE, UserItemData.MAX_REDUCE)


func _rebuild_row(row: HBoxContainer, slot: String, cap: int) -> void:
	if row == null:
		return
	for c in row.get_children():
		row.remove_child(c)
		c.queue_free()
	var ids := UserItemData.get_slot(_entry, slot)
	for i in cap:
		var id := ids[i] if i < ids.size() else ""
		var btn := _make_slot(slot, i, id)
		row.add_child(btn)
		_bind_slot_tooltip(btn, slot, id)


func _make_slot(slot: String, index: int, item_id: String) -> Button:
	var btn := Button.new()
	btn.custom_minimum_size = SLOT_SIZE
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.clip_text = true

	if item_id == "":
		btn.text = "+"
		btn.add_theme_font_size_override("font_size", 22)
		btn.add_theme_color_override("font_color", Color(0.62, 0.66, 0.74, 1.0))
		btn.add_theme_stylebox_override("normal", _empty_box(false))
		btn.add_theme_stylebox_override("hover", _empty_box(true))
		btn.add_theme_stylebox_override("pressed", _empty_box(true))
		btn.pressed.connect(_on_empty_slot_pressed.bind(slot, index))
	else:
		# _find_item 返回无类型值，不能用 := 推断（项目把该警告当错误）
		var item = _find_item(item_id)
		var rare := int(item.rare) if item != null else 0
		btn.add_theme_stylebox_override("normal", _rarity_box(rare, false))
		btn.add_theme_stylebox_override("hover", _rarity_box(rare, true))
		btn.add_theme_stylebox_override("pressed", _rarity_box(rare, true))
		if item != null and item.icon != null:
			btn.add_child(_make_icon(item.icon))
		else:
			btn.text = str(item.name) if item != null else item_id
			btn.add_theme_font_size_override("font_size", 9)
		btn.pressed.connect(_on_filled_slot_pressed.bind(slot, item_id))
	# 虚线格 = 免费格：只填这些格子不触发 ENEMY MOD 需求 +1
	if _is_free_slot(slot, index):
		btn.add_child(_make_dashed_overlay())
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return btn


func _is_free_slot(slot: String, index: int) -> bool:
	if slot == UserItemData.SLOT_BOOST:
		return index < Tuning.FREE_BOOST_SLOTS
	if slot == UserItemData.SLOT_REDUCE:
		return index < Tuning.FREE_REDUCE_SLOTS
	return false


func _make_dashed_overlay() -> Control:
	var script: GDScript = load(DASHED_RECT_PATH)
	if script == null:
		return Control.new()
	var d: Control = script.new()
	d.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	d.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return d


func _bind_slot_tooltip(btn: Button, _slot: String, item_id: String) -> void:
	var item = _find_item(item_id) if item_id != "" else null
	if item_id == "":
		_tooltip_bindings.append(HoverTooltipBinding.bind(
			btn, func(): return _plain_tooltip(TEXT["empty_slot"]), func(): return true))
	else:
		_tooltip_bindings.append(HoverTooltipBinding.bind(
			btn, func(): return _item_tooltip(item, TEXT["tap_clear"]), func(): return true))


# ---------------- 交互 ----------------

func _on_empty_slot_pressed(slot: String, _index: int) -> void:
	_open_picker(slot)


func _on_filled_slot_pressed(slot: String, item_id: String) -> void:
	UserItemData.unassign(_entry, slot, item_id)
	_commit()


func _commit() -> void:
	UserItemData.set_character(_data, char_id, _entry)
	UserItemData.save_all(_data)
	_refresh_slots()


func _close_panel() -> void:
	SoundManager.play_sfx("UISounds2")
	queue_free()


# ---------------- 物品池 ----------------

## 全物品来源：upgrade_manager.tscn 的导出数组（本体池）+ ModManager 注册的 Mod 道具。
## 不走 ModAPI.get_content("upgrades") 单取——那只含 Mod 内容，会漏掉本体 130 件。
func _ensure_pool() -> void:
	if _pool_loaded:
		return
	_pool_loaded = true
	if not _pool_cached:
		_pool_cache = _build_base_pool()
		_pool_cached = true
		print("[more_content_addon] 道具池已缓存：%d 件" % _pool_cache.size())
	_pool = _pool_cache.duplicate()
	# 运行期新增的 Mod 道具（正常在启动时注册完，这里兜底且不重复）
	for item in ModAPI.get_content("upgrades"):
		if item != null and not _pool.has(item):
			_pool.append(item)
			_pool_cache.append(item)


## 供 entry 在启动时预热（不建 UI）。静态缓存对后续所有面板实例生效。
func warm_cache() -> void:
	_ensure_pool()


## 本体池 + Mod 道具。独立成静态函数，方便只构建一次。
static func _build_base_pool() -> Array:
	var pool: Array = []
	var ps: PackedScene = load(UPGRADE_MANAGER_SCENE)
	if ps != null:
		var inst := ps.instantiate()
		var base_pool = inst.get("upgrade_pool")
		if base_pool is Array:
			for item in base_pool:
				if item != null:
					pool.append(item)
		inst.free()
	for item in ModAPI.get_content("upgrades"):
		if item != null and not pool.has(item):
			pool.append(item)
	return pool


func _find_item(item_id: String):
	for item in _pool:
		if item != null and str(item.id) == item_id:
			return item
	return null


# ---------------- 道具网格 ----------------

func _open_picker(slot: String) -> void:
	if _picker != null and is_instance_valid(_picker):
		return
	_picker_slot = slot

	var layer := Control.new()
	layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.mouse_filter = Control.MOUSE_FILTER_STOP
	if _theme_res != null:
		layer.theme = _theme_res
	add_child(layer)
	_picker = layer

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.82)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.gui_input.connect(_on_picker_bg_input)
	layer.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(PICKER_WIDTH, PICKER_HEIGHT)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.add_theme_stylebox_override("panel", _panel_style())
	center.add_child(panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	panel.add_child(margin)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	margin.add_child(col)

	var head := HBoxContainer.new()
	col.add_child(head)
	var title := _make_label(TEXT["picker_title"], 16)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var close_btn := Button.new()
	close_btn.text = TEXT["close"]
	close_btn.custom_minimum_size = Vector2(22, 22)
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.pressed.connect(_close_picker)
	head.add_child(close_btn)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(0, PICKER_HEIGHT - 44)
	col.add_child(scroll)

	var grid := GridContainer.new()
	grid.columns = PICKER_COLUMNS
	grid.add_theme_constant_override("h_separation", 3)
	grid.add_theme_constant_override("v_separation", 3)
	scroll.add_child(grid)

	for item in _sorted_pool():
		var cell := _make_cell(item)
		grid.add_child(cell)
		_tooltip_bindings.append(HoverTooltipBinding.bind(
			cell, func(): return _item_tooltip(item, TEXT["empty_slot"]), func(): return true))


func _make_cell(item) -> Button:
	var btn := Button.new()
	btn.custom_minimum_size = CELL_SIZE
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var rare := int(item.rare)
	btn.add_theme_stylebox_override("normal", _rarity_box(rare, false))
	btn.add_theme_stylebox_override("hover", _rarity_box(rare, true))
	btn.add_theme_stylebox_override("pressed", _rarity_box(rare, true))
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	if item.icon != null:
		btn.add_child(_make_icon(item.icon))
	btn.pressed.connect(_on_item_chosen.bind(_picker_slot, str(item.id)))
	return btn


func _sorted_pool() -> Array:
	var out: Array = []
	for item in _pool:
		if item != null:
			out.append(item)
	out.sort_custom(func(a, b) -> bool:
		if int(a.rare) != int(b.rare):
			return int(a.rare) < int(b.rare)
		return str(a.id) < str(b.id)
	)
	return out


# ---------------- 提示框内容 ----------------

func _plain_tooltip(text: String) -> Array:
	return [{"text": text, "translated": true}]


## 直接使用 AbilityUpgrade 上的中文原文，标 translated=true 让宿主跳过翻译查表
## （Mod 道具没有本体 CSV 条目，查表会回退成键名）。
func _item_tooltip(item, extra: String) -> Array:
	if item == null:
		return []
	var out: Array = [{
		"text": _localized(item, "name"),
		"role": "title",
		"translated": true,
	}]
	var desc := _localized(item, "description")
	if desc != "":
		out.append({"text": desc, "translated": true})
	var forward := _localized(item, "forward")
	if forward != "":
		out.append({"text": forward, "role": "positive", "translated": true})
	var negative := _localized(item, "negative")
	if negative != "":
		out.append({"text": negative, "role": "negative", "translated": true})
	if extra != "":
		out.append({"text": extra, "role": "muted", "translated": true})
	return out


## 优先用 <id>_<field> 的翻译（Mod 藏品文本在 core/item_text.gd 注册），
## 没有条目时回退 AbilityUpgrade 上的同名字段，避免两处文案漂移。
func _localized(item, field: String) -> String:
	var id := str(item.get("id"))
	var key := id + "_" + field
	var value := tr(key)
	if value != "" and value != key:
		return value
	return str(item.get(field))


# ---------------- 网格关闭 ----------------

func _on_item_chosen(slot: String, item_id: String) -> void:
	if UserItemData.assign(_entry, slot, item_id):
		_commit()
	SoundManager.play_sfx("ButtonSounds")
	_close_picker()


func _on_picker_bg_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		_close_picker()


func _close_picker() -> void:
	if _picker != null and is_instance_valid(_picker):
		_picker.queue_free()
	_picker = null
	# 重建槽位时会重新绑定提示框，旧绑定随节点销毁自动解绑。
	_refresh_slots()
