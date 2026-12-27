extends CanvasLayer
class_name PlayerHealthHUD
## Thanh máu của người chơi ở góc dưới bên trái. Ẩn cho tới khi người chơi nhặt
## Royal Heart (GameState.grant_player_health). Mỗi ô là một lần trúng đòn.

const HEART_TEXTURE := preload("res://assets/sprites/items/royal_heart.png")
const HUD_FONT := preload("res://assets/fonts/PixelOperator8-Bold.ttf")
const SEGMENT_SIZE := Vector2(18, 12)
const SEGMENT_GAP := 3.0
const FILL_COLOR := Color(0.89, 0.2, 0.34)
const FILL_LIGHT := Color(1.0, 0.5, 0.59)
const EMPTY_COLOR := Color(0.16, 0.05, 0.1, 0.85)
const BORDER_COLOR := Color(0.06, 0.01, 0.04, 1.0)

var _root: Control
var _heart: TextureRect
var _bar: Control
var _current := 0
var _maximum := 0
## 0..1: ô vừa mất loé trắng rồi tắt dần.
var _lost_flash := 0.0
var _lost_index := -1


func _ready() -> void:
	layer = 10
	add_to_group(&"player_health_hud")
	_build()
	GameState.player_health_changed.connect(_on_health_changed)
	if GameState.has_player_health():
		_on_health_changed(GameState.player_health, GameState.player_max_health)
	else:
		_root.visible = false


func _process(delta: float) -> void:
	if _lost_flash > 0.0:
		_lost_flash = maxf(_lost_flash - delta * 2.5, 0.0)
		_bar.queue_redraw()


func _build() -> void:
	_root = Control.new()
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.anchor_top = 1.0
	_root.anchor_bottom = 1.0
	_root.offset_left = 12.0
	_root.offset_top = -48.0
	_root.offset_right = 260.0
	_root.offset_bottom = -12.0
	add_child(_root)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(row)

	_heart = TextureRect.new()
	_heart.texture = HEART_TEXTURE
	_heart.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_heart.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_heart.custom_minimum_size = Vector2(34, 32)
	_heart.pivot_offset = Vector2(17, 16)
	row.add_child(_heart)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 2)
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(column)

	var title := Label.new()
	title.text = "HP"
	title.add_theme_font_override("font", HUD_FONT)
	title.add_theme_font_size_override("font_size", 10)
	title.add_theme_color_override("font_color", Color(1.0, 0.85, 0.88))
	title.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	title.add_theme_constant_override("shadow_offset_x", 1)
	title.add_theme_constant_override("shadow_offset_y", 1)
	column.add_child(title)

	_bar = Control.new()
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar.draw.connect(_draw_bar)
	column.add_child(_bar)


func _draw_bar() -> void:
	for i in _maximum:
		var pos := Vector2(i * (SEGMENT_SIZE.x + SEGMENT_GAP), 0.0)
		var rect := Rect2(pos, SEGMENT_SIZE)
		_bar.draw_rect(rect.grow(1.0), BORDER_COLOR)
		if i < _current:
			_bar.draw_rect(rect, FILL_COLOR)
			_bar.draw_rect(Rect2(pos + Vector2(1, 1), Vector2(SEGMENT_SIZE.x - 2, 3)), FILL_LIGHT)
		else:
			_bar.draw_rect(rect, EMPTY_COLOR)
			if i == _lost_index and _lost_flash > 0.0:
				_bar.draw_rect(rect, Color(1, 1, 1, _lost_flash))


func _on_health_changed(current: int, maximum: int) -> void:
	var previous := _current
	var was_visible := _root.visible
	_current = current
	_maximum = maximum
	_bar.custom_minimum_size = Vector2(
		maxi(maximum, 1) * (SEGMENT_SIZE.x + SEGMENT_GAP), SEGMENT_SIZE.y + 2.0
	)
	_bar.queue_redraw()

	if maximum <= 0:
		_root.visible = false
		return
	_root.visible = true
	if not was_visible or current > previous:
		_pop_heart()
	elif current < previous:
		_lost_index = current
		_lost_flash = 1.0
		_shake()


func _pop_heart() -> void:
	_heart.scale = Vector2.ONE * 1.6
	var tween := create_tween()
	tween.tween_property(_heart, "scale", Vector2.ONE, 0.35) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _shake() -> void:
	var tween := create_tween()
	for offset in [6.0, -5.0, 3.0, -2.0, 0.0]:
		tween.tween_property(_root, "offset_left", 12.0 + offset, 0.04)
	_heart.modulate = Color(1, 0.4, 0.4)
	tween.parallel().tween_property(_heart, "modulate", Color.WHITE, 0.25)


## Toạ độ thế giới của biểu tượng tim (cho vật phẩm bay vào HUD).
func get_heart_world_position() -> Vector2:
	var screen_pos := _heart.get_global_rect().get_center()
	return get_viewport().get_canvas_transform().affine_inverse() * screen_pos
