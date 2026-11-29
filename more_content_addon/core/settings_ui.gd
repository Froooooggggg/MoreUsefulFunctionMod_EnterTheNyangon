extends Node

## 把「辅助角色增强」开关注入本体的游戏设置页（ui/game_option.tscn）。
##
## 不改本体文件：运行时复制设置页里已有的 RowScreenFilters 行（Label + 像素开关），
## 改文案、清掉 unique 名、挂到同一列末尾，再把开关接到 ModSettings。

const TITLE_KEY := "mca_option_support_enhance"
const DESC_KEY := "mca_option_support_enhance_desc"
const ROW_SRC := "%RowScreenFilters"

var _settings: Node = null


func _ready() -> void:
	_register_text()
	_settings = get_parent().get_node_or_null("ModSettings")
	if _settings == null and is_inside_tree():
		_settings = get_tree().get_first_node_in_group("mca_mod_settings")
	if _settings == null:
		push_warning("[more_content_addon] 设置模块缺失，开关不会出现")
		return
	get_tree().node_added.connect(_on_node_added)


func _register_text() -> void:
	# 设置行的 Label 列宽只有 126px，18 个字会被自动缩到 7px（比其它行小一半）。
	# 所以行内只放主名，来源与说明放悬浮提示。
	var title := "辅助角色增强"
	var desc := "来自「更多内容附加」\n关闭后恢复原版支援角色机制"
	for locale in ["zh_CN", "en"]:
		ModAPI.add_translation(locale, TITLE_KEY, title)
		ModAPI.add_translation(locale, DESC_KEY, desc)


func _on_node_added(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	var scr = node.get_script()
	if scr == null or not str(scr.resource_path).ends_with("game_option.gd"):
		return
	_inject.call_deferred(node)


func _inject(opt: Node) -> void:
	if opt == null or not is_instance_valid(opt):
		return
	if opt.has_meta("mca_option_row"):
		return
	var row := opt.get_node_or_null(ROW_SRC)
	if row == null or row.get_parent() == null:
		return
	opt.set_meta("mca_option_row", true)

	var dup := row.duplicate()
	dup.name = "RowSupportEnhance"
	_clear_unique(dup)

	var label := dup.get_node_or_null("Label")
	if label != null:
		label.text = TITLE_KEY
		label.tooltip_text = tr(DESC_KEY)

	row.get_parent().add_child(dup)

	# 开关的 @onready 在 add_child 时才就绪，所以 set_on 必须放在之后
	var toggle := dup.get_node_or_null("ScreenFilters")
	if toggle == null:
		push_warning("[more_content_addon] 设置行复制失败：找不到开关节点")
		return
	toggle.name = "SupportEnhanceToggle"
	toggle.set_on(bool(_settings.support_enhance), false)
	toggle.toggled.connect(func(on: bool):
		if _settings != null:
			_settings.set_support_enhance(on)
	)
	print("[more_content_addon] 设置页已注入「辅助角色增强」开关")


func _clear_unique(node: Node) -> void:
	if node is Control:
		(node as Control).unique_name_in_owner = false
	for child in node.get_children():
		_clear_unique(child)
