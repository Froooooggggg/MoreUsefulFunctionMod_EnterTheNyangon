extends RefCounted

## 新增藏品的本地化文本。
##
## 本体藏品卡显示的是**翻译键**（ui/ability_upgrade_card.gd:79 → upgrade.id + "_name"），
## 所以 Mod 道具必须在运行时注册 <id>_name / _description / _forward / _negative，
## 否则卡面会显示成 more_content_addon_xxx_name 这样的原始键。

const TEXTS := {
	"more_content_addon_gaming_coupon": {
		"name": "游戏机抵扣券",
		"description": "小桃买wsitch2用的优惠券!\n最大持有4个",
		"forward": "刷新花费-7.5%",
		"negative": "",
	},
	"more_content_addon_pressurized_coffee_machine": {
		"name": "工程部造的加压咖啡机",
		"description": "工程部造的加压咖啡机，据说能把人从瞌睡里直接炸醒。\n独特",
		"forward": "每次刷新20%抽到咖啡，使得下回合造成伤害+20%（每回合最多5次）",
		"negative": "",
	},
}


func register() -> void:
	var locales: Array[String] = ["zh_CN", "en"]
	var current := TranslationServer.get_locale()
	if current != "" and not locales.has(current):
		locales.append(current)
	for id in TEXTS.keys():
		var fields: Dictionary = TEXTS[id]
		for field in fields.keys():
			var value := str(fields[field])
			if value == "":
				continue
			for locale in locales:
				ModAPI.add_translation(locale, str(id) + "_" + str(field), value)
	print("[more_content_addon] 新增藏品文本已注册，共 %d 件 × %d 语言" % [TEXTS.size(), locales.size()])
