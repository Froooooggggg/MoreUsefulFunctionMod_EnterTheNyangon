extends Node

## 「更多内容附加」入口。
## 由 ModManager 在启动时实例化（mod.json 的 entry 字段），此处只做装配，不写业务逻辑。
##
## 用运行时 load 而不是 preload：下面这些脚本依赖本体的全局类，
## 用 preload 会在类缓存就绪前解析失败（实测：静默退出）。

const DRAW_HOOK_PATH := "res://mods/more_content_addon/core/draw_hook.gd"
const HARD_GATE_PATH := "res://mods/more_content_addon/core/hard_gate.gd"
const CARD_ICON_LAYER_PATH := "res://mods/more_content_addon/ui/card_icon_layer.gd"
const PICK_PANEL_PATH := "res://mods/more_content_addon/ui/pick_panel.gd"
const DEFECT_TEXT_PATH := "res://mods/more_content_addon/core/defect_text.gd"
const ENEMY_MOD_TEXT_PATH := "res://mods/more_content_addon/core/enemy_mods_text.gd"
const ITEM_TEXT_PATH := "res://mods/more_content_addon/core/item_text.gd"
const REFRESH_HOOK_PATH := "res://mods/more_content_addon/core/refresh_hook.gd"
const ENEMY_MODS_PATH := "res://mods/more_content_addon/core/enemy_mods.gd"
const SUPPORT_ENHANCE_PATH := "res://mods/more_content_addon/core/support_enhance.gd"
const DEFECT_COSTS_PATH := "res://mods/more_content_addon/core/defect_costs.gd"
const BLINDNESS_PATH := "res://mods/more_content_addon/core/blindness.gd"
const MOD_SETTINGS_PATH := "res://mods/more_content_addon/core/mod_settings.gd"
const SETTINGS_UI_PATH := "res://mods/more_content_addon/core/settings_ui.gd"
const SUPPORT_TEXT_PATH := "res://mods/more_content_addon/core/support_text.gd"
const DEFECT_ICON_PATH := "res://mods/more_content_addon/assets/defect_icon.png"
## 新增 ENEMY MOD 的正式图标（放进去就自动生效，缺文件时回退灰块）。
const MOD_ICON_FILES := {
	"more_content_addon_muscle_weakness": "res://mods/more_content_addon/assets/mod_muscle_weakness_icon.png",
	"more_content_addon_evolution": "res://mods/more_content_addon/assets/mod_evolution_icon.png",
	"more_content_addon_blindness": "res://mods/more_content_addon/assets/mod_blindness_icon.png",
}
## 新增藏品的正式图标（放进去就自动生效；缺文件时沿用本体素材占位）。
const ITEM_ICON_FILES := {
	"more_content_addon_gaming_coupon": [
		"res://mods/more_content_addon/assets/item_gaming_coupon.png",
		"res://sprites/update_item/yuzu_ticket.png",
	],
	"more_content_addon_pressurized_coffee_machine": [
		"res://mods/more_content_addon/assets/item_coffee_machine.png",
		"res://sprites/update_item/machine_part.png",
	],
}
const Tuning := preload("res://mods/more_content_addon/core/tuning.gd")

## 灰块占位图尺寸（设计像素）。正式素材存在时优先用 PNG。
const PLACEHOLDER_ICON_SIZE := 32

var draw_hook: Node
var hard_gate: Node
var card_icon_layer: Node
var refresh_hook: Node
var enemy_mods: Node
var support_enhance: Node
var defect_costs: Node
var blindness: Node
var mod_settings: Node
var settings_ui: Node
var support_text: Node


func _ready() -> void:
	print("[more_content_addon] entry ready, ModAPI.VERSION = ", ModAPI.VERSION)

	_register_defect_text()
	_register_enemy_mod_text()
	_register_item_text()
	draw_hook = _spawn(DRAW_HOOK_PATH, "DrawHook")
	hard_gate = _spawn(HARD_GATE_PATH, "HardGate")
	card_icon_layer = _spawn(CARD_ICON_LAYER_PATH, "CardIconLayer")
	refresh_hook = _spawn(REFRESH_HOOK_PATH, "RefreshHook")
	enemy_mods = _spawn(ENEMY_MODS_PATH, "EnemyMods")
	# ModSettings 必须先建：SupportEnhance / SettingsUI 的 _ready 都要找这个兄弟节点
	mod_settings = _spawn(MOD_SETTINGS_PATH, "ModSettings")
	support_enhance = _spawn(SUPPORT_ENHANCE_PATH, "SupportEnhance")
	defect_costs = _spawn(DEFECT_COSTS_PATH, "DefectCosts")
	blindness = _spawn(BLINDNESS_PATH, "Blindness")
	settings_ui = _spawn(SETTINGS_UI_PATH, "SettingsUI")
	support_text = _spawn(SUPPORT_TEXT_PATH, "SupportText")

	_apply_mode_icons()
	_apply_item_icons()
	_warm_pool_cache()


## 启动时预热道具池：首次点剑图标打开面板无需再等 130 个资源实例化
## （实测真实菜单下首次 155ms，预热后首次点开只剩面板自身构建）。
func _warm_pool_cache() -> void:
	var script: GDScript = load(PICK_PANEL_PATH)
	if script == null:
		return
	var t0 := Time.get_ticks_msec()
	var warmer = script.new()
	warmer.warm_cache()
	warmer.free()
	print("[more_content_addon] 道具池预热完成，耗时 %d ms" % (Time.get_ticks_msec() - t0))


func _register_defect_text() -> void:
	var script: GDScript = load(DEFECT_TEXT_PATH)
	if script == null:
		push_error("[more_content_addon] 无法加载后勤缺陷文本：%s" % DEFECT_TEXT_PATH)
		return
	var helper = script.new()
	helper.register()


func _spawn(path: String, node_name: String) -> Node:
	var script: GDScript = load(path)
	if script == null:
		push_error("[more_content_addon] 无法加载脚本：%s" % path)
		return null
	var n: Node = script.new()
	n.name = node_name
	add_child(n)
	return n


func _register_item_text() -> void:
	var script: GDScript = load(ITEM_TEXT_PATH)
	if script == null:
		push_error("[more_content_addon] 无法加载藏品文本：%s" % ITEM_TEXT_PATH)
		return
	var helper = script.new()
	helper.register()


func _register_enemy_mod_text() -> void:
	var script: GDScript = load(ENEMY_MOD_TEXT_PATH)
	if script == null:
		push_error("[more_content_addon] 无法加载 ENEMY MOD 文本：%s" % ENEMY_MOD_TEXT_PATH)
		return
	var helper = script.new()
	helper.register()


## 四个 ENEMY MOD 的图标：后勤缺陷优先用 assets/defect_icon.png，
## 其余三个（肌无力/进化/智慧）在素材到位前用代码生成的灰块占位。
func _apply_mode_icons() -> void:
	var ids := [
		Tuning.DEFECT_ID,
		Tuning.MOD_MUSCLE_ID,
		Tuning.MOD_EVOLUTION_ID,
		Tuning.MOD_BLINDNESS_ID,
	]
	var seen: Dictionary = {}
	for mode in ModAPI.get_content("game_modes"):
		if mode == null:
			continue
		var id := str(mode.get("game_mode_id"))
		if not ids.has(id) or seen.has(id):
			continue
		seen[id] = true
		if mode.get("game_mode_icon") != null:
			continue
		if id == Tuning.DEFECT_ID:
			var tex := _load_png(DEFECT_ICON_PATH)
			if tex != null:
				mode.set("game_mode_icon", tex)
				print("[more_content_addon] 后勤缺陷图标已加载：assets/defect_icon.png")
				continue
		elif MOD_ICON_FILES.has(id):
			var mod_tex := _load_png(str(MOD_ICON_FILES[id]))
			if mod_tex != null:
				mode.set("game_mode_icon", mod_tex)
				print("[more_content_addon] %s 图标已加载" % id)
				continue
		mode.set("game_mode_icon", _make_gray_texture(PLACEHOLDER_ICON_SIZE))
		print("[more_content_addon] %s 使用灰块占位图标 %d×%d"
			% [id, PLACEHOLDER_ICON_SIZE, PLACEHOLDER_ICON_SIZE])
	for id in ids:
		if not seen.has(id):
			push_warning("[more_content_addon] 未找到 GameMode 注册项（id=%s）" % id)


## 新增藏品的图标：优先用 assets/ 下的正式图，缺文件时沿用本体素材占位。
## 这样素材到位后只要丢文件，不需要改 .tres。
func _apply_item_icons() -> void:
	if ITEM_ICON_FILES.is_empty():
		return
	for item in ModAPI.get_content("upgrades"):
		if item == null:
			continue
		var id := str(item.get("id"))
		if not ITEM_ICON_FILES.has(id):
			continue
		var paths: Array = ITEM_ICON_FILES[id]
		# 第一项是 Mod 内的裸 PNG（打包后仍可解码）；第二项是本体素材，走 import 资源加载。
		var tex: Texture2D = _load_png(str(paths[0]))
		if tex == null and paths.size() > 1:
			tex = load(str(paths[1])) as Texture2D
		if tex != null:
			item.set("icon", tex)


## 裸 PNG 运行时解码：打包器只把文件原样写进 pck，不生成 .ctex。
func _load_png(path: String) -> Texture2D:
	if not FileAccess.file_exists(path):
		return null
	var img := Image.load_from_file(path)
	if img == null or img.is_empty():
		push_warning("[more_content_addon] 图标解码失败：%s" % path)
		return null
	return ImageTexture.create_from_image(img)


func _make_gray_texture(size_px: int) -> ImageTexture:
	var img := Image.create(size_px, size_px, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.45, 0.45, 0.45, 0.85))
	# 1px 深灰描边，方便在深色面板上看清边界
	for i in size_px:
		img.set_pixel(i, 0, Color(0.2, 0.2, 0.2, 1.0))
		img.set_pixel(i, size_px - 1, Color(0.2, 0.2, 0.2, 1.0))
		img.set_pixel(0, i, Color(0.2, 0.2, 0.2, 1.0))
		img.set_pixel(size_px - 1, i, Color(0.2, 0.2, 0.2, 1.0))
	return ImageTexture.create_from_image(img)
