extends RefCounted

## 「后勤缺陷」的本地化文本。
##
## 本体 ui/gamemode_type.gd 的显示规则（实测）：
##   名称   = tr(game_mode_name + "_id")
##   描述   = tr(game_mode_name + "_description")   ← 悬浮提示框，支持任意长文本
## 所以 GameMode 资源里的 game_mode_name 必须是「键前缀」，不能直接写中文，
## 否则界面会显示成「后勤缺陷_id」。文本通过 ModAPI.add_translation 注入。

const KEY_PREFIX := "more_content_addon_logistics_defect"
const DISPLAY_NAME := "后勤缺陷"
## 用户指定的描述文本。
const DESCRIPTION := "稀有物品的概率降低，而且无法使用工程部的装备支援，并且升级消耗增加了"


func register() -> void:
	var locales: Array[String] = ["zh_CN", "en"]
	var current := TranslationServer.get_locale()
	if current != "" and not locales.has(current):
		locales.append(current)
	for locale in locales:
		ModAPI.add_translation(locale, KEY_PREFIX + "_id", DISPLAY_NAME)
		ModAPI.add_translation(locale, KEY_PREFIX + "_description", DESCRIPTION)
	print("[more_content_addon] 后勤缺陷文本已注册，语言数 = %d" % locales.size())
