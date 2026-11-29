extends Node

## ENEMY MOD「失明」：只显示玩家身边一圈，其余全黑。
##
## 层级依据（scenes/main/main.tscn）：
##   · 世界层 BackLayer / FloorLayer / YSort / EquipLayer / SELayer / ForegroundLayer 都在默认 canvas（layer 0）
##   · GameUI、ChipHud 是 CanvasLayer layer 1
##   · 准星与箭头在 CanvasLayer2（layer 2）
## 本模块在 Mod 启动时就建好 CanvasLayer(layer = 1)，比关卡内的 UI 更早创建，
## 因此：盖住全部世界层，但盖不住 HUD 与准星（同层后创建的在上，2 层的永远在上）。
##
## 尺寸不写死 640×360：每帧用 viewport 的 canvas_transform 反推
## （world → viewport 像素的缩放与平移），自动适配相机 zoom / 镜头缓动 / canvas_items 拉伸。

const Tuning := preload("res://mods/more_content_addon/core/tuning.gd")

const LAYER := 1

const SHADER_CODE := """
shader_type canvas_item;
render_mode unshaded;

uniform vec2 rect_size = vec2(640.0, 360.0);
uniform vec2 hole_center = vec2(320.0, 180.0);
uniform float radius = 320.0;
uniform float feather = 10.0;

void fragment() {
	vec2 px = UV * rect_size;
	float d = distance(px, hole_center);
	float a = smoothstep(radius, radius + max(feather, 0.001), d);
	COLOR = vec4(0.0, 0.0, 0.0, a);
}
"""

var _layer: CanvasLayer = null
var _rect: ColorRect = null
var _mat: ShaderMaterial = null
var _shown := false


func _ready() -> void:
	_build()


func _build() -> void:
	_layer = CanvasLayer.new()
	_layer.name = "BlindnessOverlay"
	_layer.layer = LAYER
	add_child(_layer)

	var shader := Shader.new()
	shader.code = SHADER_CODE
	_mat = ShaderMaterial.new()
	_mat.shader = shader

	_rect = ColorRect.new()
	_rect.name = "Fog"
	# 绝不能吃鼠标事件：本作靠鼠标瞄准
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.material = _mat
	_rect.visible = false
	_layer.add_child(_rect)


func _process(_delta: float) -> void:
	if not _enabled():
		if _shown:
			_shown = false
			_rect.visible = false
		return

	var player := get_tree().get_first_node_in_group("Player")
	var show := player != null and is_instance_valid(player)
	if show != _shown:
		_shown = show
		_rect.visible = show
	if not show:
		return

	var ct := get_viewport().get_canvas_transform()
	var vp: Vector2 = get_viewport().get_visible_rect().size
	var screen_scale: float = maxf(0.0001, ct.get_scale().x)
	# 圆心：玩家在世界里的位置 → viewport 像素
	var center: Vector2 = ct * player.global_position
	# 半径：世界像素 → 屏幕像素（相机 zoom 变了也跟着变）
	var radius: float = Tuning.BLIND_RADIUS_PX * screen_scale
	var feather: float = Tuning.BLIND_FEATHER_PX * screen_scale

	_rect.size = vp
	_mat.set_shader_parameter("rect_size", vp)
	_mat.set_shader_parameter("hole_center", center)
	_mat.set_shader_parameter("radius", radius)
	_mat.set_shader_parameter("feather", feather)


func _enabled() -> bool:
	var modes = PlayerData.get("game_mode")
	return modes is Array and modes.has(Tuning.MOD_BLINDNESS_ID)
