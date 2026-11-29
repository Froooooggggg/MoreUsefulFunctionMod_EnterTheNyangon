extends "res://scenes/item/medical_kit.gd"

## 芹奈专用医疗包：治疗量、净化、音效、联机通知全部沿用本体，
## 只把「满血时给的金币」从 ceil(20 × coin_mult) 改成固定 10。
##
## 为什么复制整个 _on_pickup_complete：
##   金币数值写在函数体里（medical_kit.gd:13），没有导出字段可改，
##   而 mod 不能覆盖本体文件，所以只能继承后重写这一个函数。

const Tuning := preload("res://mods/more_content_addon/core/tuning.gd")


func _on_pickup_complete(p) -> void:
	if has_meta("coop_medkit_consumed"):
		return
	set_meta("coop_medkit_consumed", true)
	if p != null:
		# 医疗包同时净化腐化：按基础上限的 10%（至少 1 点）
		p.stats.purify_corruption(max(1, int(round(p.stats.max_hp * 0.1))))
		if p.stats.hp >= p.stats.get_effective_max_hp():
			var coin_value: int = Tuning.SERINA_MEDKIT_COIN
			p.stats.coin += coin_value

			var ins = PoolManager.get_pool("floating_text")
			if ins == null or ins.is_idle == 0:
				ins = floating.instantiate() as Node2D
				get_tree().get_first_node_in_group("ForegroundLayer").add_child(ins)

			ins.global_position = global_position + (Vector2.UP * randf_range(5, 15)) + (Vector2.RIGHT * randf_range(-15, 15))
			ins.set_style(Color(1, 1, 1), 24)
			ins.play_anim(Color(1, 1, 1), Color(0.986, 0.638, 0.855))
			ins.start("+" + str(coin_value))
			SoundManager.play_sfx("CoinSounds")
			GameEvents.emit_player_coins_get(coin_value)
		else:
			var health_hp = max(20, p.stats.max_hp * 0.2)
			HealData.fill(p.health_component.heal_data, {
				"amount": health_hp,
				"source": GameTags.MAP,
				"node": self,
			})
			p.health_component.take_damage(p.health_component.heal_data)
		GameEvents.emit_player_taken_medkit(self.global_position)
	# 联机：通知 mod 广播该医疗箱已被拾取（host 集中处理 ayane 额外生成）
	ExtensionHooks.notify_named("on_medkit_taken", [self])
	$AnimationPlayer.play("pick_anim")
