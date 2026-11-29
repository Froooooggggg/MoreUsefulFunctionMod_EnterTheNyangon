extends Node

## Mod 自身设置。独立存 user://mods/more_content_addon/settings.json，
## 不写进本体存档（避免版本迁移污染、也不依赖本体字段）。
##
## 目前只有一项：
##   support_enhance —— 辅助角色增强（Kei / 芹奈 / 绫音）。关闭后完全恢复原版支援机制。

signal support_enhance_changed(on: bool)

const PATH := "user://mods/more_content_addon/settings.json"
const KEY := "support_enhance"

var support_enhance: bool = true


func _ready() -> void:
	# 供其它模块在不依赖兄弟节点顺序的情况下找到本节点
	add_to_group("mca_mod_settings")
	_load()
	print("[more_content_addon] 设置：辅助角色增强 = %s" % ("开" if support_enhance else "关"))


func set_support_enhance(on: bool) -> void:
	if support_enhance == on:
		return
	support_enhance = on
	_save()
	support_enhance_changed.emit(on)
	print("[more_content_addon] 设置变更：辅助角色增强 = %s" % ("开" if on else "关"))


func _load() -> void:
	if not FileAccess.file_exists(PATH):
		return
	var f := FileAccess.open(PATH, FileAccess.READ)
	if f == null:
		return
	var txt := f.get_as_text()
	f.close()
	var data = JSON.parse_string(txt)
	if data is Dictionary and data.has(KEY):
		support_enhance = bool(data[KEY])


func _save() -> void:
	var dir := PATH.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	if f == null:
		push_warning("[more_content_addon] 设置写入失败：%s" % PATH)
		return
	f.store_string(JSON.stringify({KEY: support_enhance}, "\t"))
	f.close()
