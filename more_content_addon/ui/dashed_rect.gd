extends Control

## 虚线矩形描边（Godot 的 StyleBoxFlat 不支持虚线，只能自己画）。
## 用法：作为 Button 的子节点，锚点铺满，mouse_filter = IGNORE，不挡点击。

@export var line_color := Color(1, 1, 1, 0.95)
## 深色描边：保证虚线在浅色（橙/红稀有度底）和深色（空格）上都看得清
@export var shadow_color := Color(0, 0, 0, 0.85)
@export var dash := 5.0
@export var gap := 3.0
@export var line_width := 1.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


func _draw() -> void:
	if size.x <= 1.0 or size.y <= 1.0:
		return
	var r := Rect2(Vector2(0.5, 0.5), size - Vector2(1.0, 1.0))
	_dash_edge(r.position, Vector2(r.end.x, r.position.y))
	_dash_edge(Vector2(r.end.x, r.position.y), r.end)
	_dash_edge(r.end, Vector2(r.position.x, r.end.y))
	_dash_edge(Vector2(r.position.x, r.end.y), r.position)


func _dash_edge(a: Vector2, b: Vector2) -> void:
	var total := a.distance_to(b)
	if total <= 0.0:
		return
	var dir := (b - a) / total
	var t := 0.0
	while t < total:
		var seg := minf(dash, total - t)
		# 先画粗一点的深色底，再画细的亮色虚线
		draw_line(a + dir * t, a + dir * (t + seg), shadow_color, line_width + 2.0)
		draw_line(a + dir * t, a + dir * (t + seg), line_color, line_width)
		t += dash + gap
