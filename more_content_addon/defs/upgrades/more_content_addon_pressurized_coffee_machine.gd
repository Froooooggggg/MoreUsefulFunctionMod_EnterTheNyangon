extends EquipItem

## 工程部造的加压咖啡机（独特）：效果由 core/refresh_hook.gd 读取持有状态实现。
## 本体不做「唯一性」限制，因此唯一性在权重修饰器里做（持有后权重归零）。

func _apply_effect(_quantity: int) -> void:
	pass
