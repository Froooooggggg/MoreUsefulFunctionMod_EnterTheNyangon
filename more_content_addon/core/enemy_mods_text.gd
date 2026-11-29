extends RefCounted

## 三个新增 ENEMY MOD 的本地化文本。
##
## 显示规则与「后勤缺陷」一致（ui/gamemode_type.gd）：
##   名称 = tr(game_mode_name + "_id") / 描述 = tr(game_mode_name + "_description")
## 所以 GameMode 资源的 game_mode_name 必须是键前缀，中文由 ModAPI.add_translation 注入。

const Tuning := preload("res://mods/more_content_addon/core/tuning.gd")

## key = game_mode_name（= GameMode id），value = [显示名, 描述]
const TEXTS := {
	"more_content_addon_muscle_weakness": [
		"肌无力",
		"角色跳跃的冷却时间+3秒(临战爱丽丝)且飞行消耗能量增加",
	],
	"more_content_addon_evolution": [
		"进化",
		"赫赛德强化了自身，敌方单位质量增加且会提前出现，行动也更智能了",
	],
	"more_content_addon_blindness": [
		"失明",
		"无名众神对场地的干扰导致信号失真严重，视野降低了",
	],
}


func register() -> void:
	var locales: Array[String] = ["zh_CN", "en"]
	var current := TranslationServer.get_locale()
	if current != "" and not locales.has(current):
		locales.append(current)
	for key in TEXTS.keys():
		var pair: Array = TEXTS[key]
		for locale in locales:
			ModAPI.add_translation(locale, str(key) + "_id", str(pair[0]))
			ModAPI.add_translation(locale, str(key) + "_description", str(pair[1]))
	print("[more_content_addon] 新增 ENEMY MOD 文本已注册，共 %d 条 × %d 语言" % [TEXTS.size(), locales.size()])
