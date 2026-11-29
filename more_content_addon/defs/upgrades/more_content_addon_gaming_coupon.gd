extends EquipItem

## 游戏机抵扣券：效果完全由 core/refresh_hook.gd 读取持有数量实现，
## 这里不需要做任何事（重复获取时本体自动累加 quantity）。

func _apply_effect(_quantity: int) -> void:
	pass
