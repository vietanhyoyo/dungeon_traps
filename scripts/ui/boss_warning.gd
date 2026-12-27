extends CanvasLayer
class_name BossWarning
## Dải WARNING dạo đầu trận boss: hai vạch sọc cảnh báo chạy ngược chiều, chữ
## nhấp nháy và viền màn hình ửng đỏ. Tự xoá khi chạy xong.

const HUD_FONT := preload("res://assets/fonts/PixelOperator8-Bold.ttf")
const ALARM_SOUND := preload("res://assets/sounds/boss_warning.wav")
const DURATION := 2.0
const BAND_HEIGHT := 132.0
const STRIPE_HEIGHT := 16.0
const STRIPE_WIDTH := 24.0
const STRIPE_SPEED := 70.0
## Nhịp nháy (lần mỗi giây). Giữ dưới 3 để không gây khó chịu cho mắt.
const PULSE_RATE := 1.5
const RED := Color(0.9, 0.12, 0.2)
const YELLOW := Color(1.0, 0.78, 0.18)
const DARK := Color(0.07, 0.01, 0.04)

var boss_name := ""

var _canvas: Control
var _time := 0.0
## 0..1: độ mở của dải theo chiều dọc.
var _open := 0.0


func _ready() -> void:
	layer = 11
	_canvas = Control.new()
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.draw.connect(_draw_warning)
	add_child(_canvas)

	var alarm := AudioStreamPlayer.new()
	alarm.stream = ALARM_SOUND
	alarm.bus = &"SFX"
	alarm.volume_db = -6.0
	add_child(alarm)
	alarm.play()

	var tween := create_tween()
	tween.tween_property(self, "_open", 1.0, 0.2) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_interval(DURATION - 0.4)
	tween.tween_property(self, "_open", 0.0, 0.2) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_callback(queue_free)


func _process(delta: float) -> void:
	_time += delta
	_canvas.queue_redraw()


func _draw_warning() -> void:
	var view := _canvas.size
	var pulse := 0.5 + 0.5 * cos(_time * TAU * PULSE_RATE)
	_draw_edge_glow(view, (0.2 + 0.25 * pulse) * _open)

	var height := BAND_HEIGHT * _open
	if height < 2.0:
		return
	var center_y := roundf(view.y * 0.36)
	var top := center_y - height * 0.5
	_canvas.draw_rect(Rect2(0.0, top, view.x, height), Color(DARK, 0.85))
	_draw_stripes(top, view.x, 1.0)
	_draw_stripes(top + height - STRIPE_HEIGHT, view.x, -1.0)
	if _open < 0.95:
		return
	_draw_text("WARNING", center_y + 12.0, 48, RED.lerp(YELLOW, pulse))
	if not boss_name.is_empty():
		_draw_text(boss_name, center_y + 38.0, 16, Color(1.0, 0.92, 0.88))


func _draw_text(text: String, baseline: float, font_size: int, color: Color) -> void:
	for pass_index in 2:
		var shadow := pass_index == 0
		var offset := Vector2(3, 3) if shadow else Vector2.ZERO
		_canvas.draw_string(HUD_FONT, Vector2(0.0, baseline) + offset, text,
			HORIZONTAL_ALIGNMENT_CENTER, _canvas.size.x, font_size,
			Color(0, 0, 0, 0.8) if shadow else color)


func _draw_stripes(y: float, width: float, direction: float) -> void:
	_canvas.draw_rect(Rect2(0.0, y, width, STRIPE_HEIGHT), YELLOW)
	var step := STRIPE_WIDTH * 2.0
	var x := fposmod(_time * STRIPE_SPEED * direction, step) - step
	while x < width + step:
		_canvas.draw_colored_polygon(PackedVector2Array([
			Vector2(x + STRIPE_HEIGHT, y),
			Vector2(x + STRIPE_HEIGHT + STRIPE_WIDTH, y),
			Vector2(x + STRIPE_WIDTH, y + STRIPE_HEIGHT),
			Vector2(x, y + STRIPE_HEIGHT),
		]), DARK)
		x += step


func _draw_edge_glow(view: Vector2, alpha: float) -> void:
	var depth := 90.0
	var edge := Color(RED, alpha)
	var clear := Color(RED, 0.0)
	var colors := PackedColorArray([edge, edge, clear, clear])
	var tl := Vector2.ZERO
	var top_right := Vector2(view.x, 0.0)
	var bl := Vector2(0.0, view.y)
	var inset_tl := Vector2(depth, depth)
	var inset_tr := Vector2(view.x - depth, depth)
	var inset_bl := Vector2(depth, view.y - depth)
	var inset_br := view - Vector2(depth, depth)
	_canvas.draw_polygon(PackedVector2Array([tl, top_right, inset_tr, inset_tl]), colors)
	_canvas.draw_polygon(PackedVector2Array([top_right, view, inset_br, inset_tr]), colors)
	_canvas.draw_polygon(PackedVector2Array([view, bl, inset_bl, inset_br]), colors)
	_canvas.draw_polygon(PackedVector2Array([bl, tl, inset_tl, inset_bl]), colors)
