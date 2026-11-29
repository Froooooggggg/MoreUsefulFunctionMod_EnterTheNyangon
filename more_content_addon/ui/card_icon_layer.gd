extends CanvasLayer

## 选人界面：悬浮在角色卡上时，在卡片左上角显示一个「剑」按钮，点击打开配置面板。
##
## 为什么用「单实例覆盖层」而不是给每张卡插一个节点：
##   ① 同一时刻只会悬浮一张卡，一个图标就够；
##   ② 卡片根是 PanelContainer，容器会强制布局子节点（实测会被拉伸成 135×340）；
##   ③ 完全不碰卡片原有节点树，不会影响原有排版与动画。
##
## 图标显隐严格跟随鼠标是否在卡片矩形内（用户要求：不常驻、只在悬浮时出现）。

const UserItemData := preload("res://mods/more_content_addon/core/user_item_data.gd")
const THEME_PATH := "res://fonts/theme.tres"
const PICK_PANEL_PATH := "res://mods/more_content_addon/ui/pick_panel.gd"

## 角色卡脚本路径后缀：本体 ui/player_card.gd 及其子类（含 mod 角色卡）都命中。
const CARD_SCRIPT_SUFFIX := "/ui/player_card.gd"

## 设计像素。常态 32，悬浮 36（用户 2026-11-29 裁定：0.1 秒内放大到 36×36）。
const ICON_SIZE := 32.0
const ICON_HOVER_SIZE := 36.0
const ICON_HOVER_SCALE := ICON_HOVER_SIZE / ICON_SIZE
const ICON_HOVER_SECONDS := 0.1
const ICON_LEAVE_SECONDS := 0.08
## 相对卡片左上角的微调（贴边会压住描边，默认往里挪 2px）。
const ICON_OFFSET := Vector2(2, 2)

const SWORD_ICON_PATH := "res://mods/more_content_addon/assets/sword_icon.png"

const SFX_HOVER := "ButtonSounds2"

var _cards: Array = []
var _icon_root: Control = null
var _icon_bg: ColorRect = null
var _hovered_card: Control = null
var _icon_hovered := false
var _tween: Tween = null
var _panel: Control = null
var _modal_layer: CanvasLayer = null
var _theme_res: Theme = null


func _ready() -> void:
	layer = 10
	_theme_res = load(THEME_PATH) if ResourceLoader.exists(THEME_PATH) else null
	_build_icon()
	get_tree().node_added.connect(_on_node_added)
	_collect_existing()


func _process(_delta: float) -> void:
	_purge_cards()
	# 面板打开期间若选人菜单被切走（卡片全部销毁），把面板一起收掉，
	# 否则它挂在自动加载节点下会跨场景残留——这是用户实测到的问题。
	if _panel != null and is_instance_valid(_panel) and _cards.is_empty():
		_panel.queue_free()
		_panel = null
		_release_modal_layer()

	var card := _find_hovered_card()

	if card != _hovered_card:
		_hovered_card = card
		if card == null:
			_reset_icon_hover()

	_update_icon_visibility()


# ---------------- 卡片发现 ----------------

func _on_node_added(node: Node) -> void:
	if _is_player_card(node):
		_cards.append(node)
		_update_icon_visibility()


func _collect_existing() -> void:
	for card in _find_cards(get_tree().root, 0):
		_cards.append(card)


func _find_cards(root: Node, depth: int) -> Array:
	var out: Array = []
	if root == null or depth > 14:
		return out
	if _is_player_card(root):
		out.append(root)
	for child in root.get_children():
		out.append_array(_find_cards(child, depth + 1))
	return out


## 沿脚本继承链匹配，避免依赖节点名；本体改目录也只需改一个后缀常量。
func _is_player_card(node: Node) -> bool:
	if not (node is Control):
		return false
	var s = node.get_script()
	var guard := 0
	while s != null and guard < 8:
		if str(s.resource_path).ends_with(CARD_SCRIPT_SUFFIX):
			return true
		s = s.get_base_script()
		guard += 1
	return false


func _purge_cards() -> void:
	var alive: Array = []
	for c in _cards:
		if is_instance_valid(c) and c.is_inside_tree():
			alive.append(c)
	_cards = alive


func _find_hovered_card() -> Control:
	if _panel != null and is_instance_valid(_panel):
		return null
	for card in _cards:
		var c: Control = card
		if not c.is_visible_in_tree():
			continue
		# 本体在关闭输入时把 mouse_filter 设为 IGNORE，此时不该响应悬浮。
		if c.mouse_filter == Control.MOUSE_FILTER_IGNORE:
			continue
		var local := c.get_local_mouse_position()
		if Rect2(Vector2.ZERO, c.size).has_point(local):
			return c
	return null


# ---------------- 图标 ----------------

func _build_icon() -> void:
	_icon_root = Control.new()
	_icon_root.name = "MoreContentSwordIcon"
	_icon_root.custom_minimum_size = Vector2(ICON_SIZE, ICON_SIZE)
	_icon_root.size = Vector2(ICON_SIZE, ICON_SIZE)
	_icon_root.pivot_offset = Vector2(ICON_SIZE, ICON_SIZE) * 0.5
	_icon_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_icon_root.visible = false
	if _theme_res != null:
		_icon_root.theme = _theme_res
	add_child(_icon_root)

	# 灰块占位：半透明灰底 + 1px 浅色描边
	_icon_bg = ColorRect.new()
	_icon_bg.color = Color(0.35, 0.35, 0.35, 0.55)
	_icon_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_icon_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_icon_root.add_child(_icon_bg)

	# 正式素材：assets/sword_icon.png（32×32，透明底白色剑）。
	# 用运行时解码而不是 .ctex —— 见 MOD_MORE_CONTENT_SPEC.md 的素材/打包说明。
	var sword := _load_sword_texture()
	if sword != null:
		# 正式素材自带浅色底板与深色描边，关掉代码占位的灰底，避免双层
		_icon_bg.visible = false
		var tex_rect := TextureRect.new()
		tex_rect.texture = sword
		tex_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tex_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		tex_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_icon_root.add_child(tex_rect)
	else:
		# 占位「剑」形：刀身 + 护手 + 握柄，全部用 1px 对齐的色块，正式素材到位后整组删除
		_add_bar(_icon_root, Rect2(14, 4, 4, 18), Color(1, 1, 1, 0.95))    # 刀身
		_add_bar(_icon_root, Rect2(9, 21, 14, 2), Color(1, 1, 1, 0.95))    # 护手
		_add_bar(_icon_root, Rect2(14, 23, 4, 5), Color(0.8, 0.8, 0.8, 0.95)) # 握柄

	# 白色描边只是占位期的边框；正式素材自带描边时不再叠加
	if sword == null:
		var border := ReferenceRect.new()
		border.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		border.border_color = Color(1, 1, 1, 0.5)
		border.border_width = 1.0
		# ReferenceRect 默认只在编辑器可见，必须关掉才能在游戏里画出来
		border.editor_only = false
		border.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_icon_root.add_child(border)

	_icon_root.mouse_entered.connect(_on_icon_mouse_entered)
	_icon_root.mouse_exited.connect(_on_icon_mouse_exited)
	_icon_root.gui_input.connect(_on_icon_gui_input)


func _add_bar(parent: Control, rect: Rect2, color: Color) -> void:
	var bar := ColorRect.new()
	bar.color = color
	bar.position = rect.position
	bar.size = rect.size
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(bar)


## 直接从 mod 目录读裸 PNG 并解码：PCK 里存原始字节也能读，
## 不依赖编辑器的 .ctex 导入产物（build_local_mod.ps1 不做导入）。
func _load_sword_texture() -> Texture2D:
	if not FileAccess.file_exists(SWORD_ICON_PATH):
		print("[more_content_addon] 剑图标素材未就位，使用代码占位：", SWORD_ICON_PATH)
		return null
	var img := Image.load_from_file(SWORD_ICON_PATH)
	if img == null or img.is_empty():
		push_warning("[more_content_addon] 剑图标解码失败：%s" % SWORD_ICON_PATH)
		return null
	print("[more_content_addon] 剑图标已加载 %d×%d" % [img.get_width(), img.get_height()])
	return ImageTexture.create_from_image(img)


func _update_icon_visibility() -> void:
	if _icon_root == null:
		return
	var should_show := _hovered_card != null
	if should_show:
		var origin: Vector2 = _hovered_card.get_global_transform_with_canvas().origin
		_icon_root.position = origin + ICON_OFFSET
	_icon_root.visible = should_show


func _on_icon_mouse_entered() -> void:
	_icon_hovered = true
	SoundManager.play_sfx(SFX_HOVER)
	_scale_icon(ICON_HOVER_SCALE, ICON_HOVER_SECONDS)


func _on_icon_mouse_exited() -> void:
	_icon_hovered = false
	_scale_icon(1.0, ICON_LEAVE_SECONDS)


func _reset_icon_hover() -> void:
	if _icon_hovered:
		_icon_hovered = false
	_scale_icon(1.0, ICON_LEAVE_SECONDS)


func _scale_icon(target_scale: float, seconds: float) -> void:
	if _icon_root == null:
		return
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = create_tween()
	_tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_tween.tween_property(_icon_root, "scale", Vector2(target_scale, target_scale), seconds)


func _on_icon_gui_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	if not mb.pressed or mb.button_index != MOUSE_BUTTON_LEFT:
		return
	# self 是 CanvasLayer（不是 Control），必须让图标控件吞掉这次点击，
	# 否则事件会落到下层卡片上、直接触发「选角进关」。
	_icon_root.accept_event()
	_open_panel()


# ---------------- 面板 ----------------

func _open_panel() -> void:
	if _panel != null and is_instance_valid(_panel):
		return
	if _hovered_card == null:
		return
	var card_res = _hovered_card.get("player_card")
	if card_res == null:
		return
	var char_id := str(card_res.get("id"))
	if char_id == "":
		return

	var script: GDScript = load(PICK_PANEL_PATH)
	if script == null:
		push_error("[more_content_addon] 无法加载配置面板：%s" % PICK_PANEL_PATH)
		return

	# 面板挂到 root 的独立 CanvasLayer（最后加入 → 最先收到 _input）。
	# 这样 Esc 一定先被面板拿到并消费，底层选人菜单的 _unhandled_input 不会响应。
	if _modal_layer == null or not is_instance_valid(_modal_layer):
		_modal_layer = CanvasLayer.new()
		_modal_layer.name = "MoreContentModal"
		_modal_layer.layer = 20
		get_tree().root.add_child(_modal_layer)

	var panel: Control = script.new()
	panel.set("char_id", char_id)
	_modal_layer.add_child(panel)
	_panel = panel
	panel.tree_exited.connect(_on_panel_closed)


func _release_modal_layer() -> void:
	if _modal_layer != null and is_instance_valid(_modal_layer):
		_modal_layer.queue_free()
	_modal_layer = null


func _on_panel_closed() -> void:
	_panel = null
	_release_modal_layer()
