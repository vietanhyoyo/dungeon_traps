extends Area2D
## Mảnh pha lê văng ra khi pha lê cộng hưởng nổ.
## Giết người chơi, gây sát thương cho quái, phá vật "breakable" rồi biến mất.

const WORLD_PLAYER_ENEMY_MASK := 7
const FADE_RANGE_RATIO := 0.25
const SHARD_POINTS := [
	Vector2(7.0, 0.0), Vector2(0.0, 2.5), Vector2(-5.0, 0.0), Vector2(0.0, -2.5),
]

var _velocity := Vector2.ZERO
var _max_range := 200.0
var _range_left := 200.0
var _source: Node
var _color := Color.WHITE
var _spent := false


func _init() -> void:
	collision_layer = 0
	collision_mask = WORLD_PLAYER_ENEMY_MASK
	z_index = 4
	var shape := CircleShape2D.new()
	shape.radius = 4.0
	var collision := CollisionShape2D.new()
	collision.shape = shape
	add_child(collision)
	body_entered.connect(_on_body_entered)


## Gọi sau khi mảnh đã được add vào scene.
func launch(
		origin: Vector2,
		direction: Vector2,
		speed: float,
		max_range: float,
		source: Node,
		color: Color
	) -> void:
	global_position = origin
	_velocity = direction.normalized() * speed
	_max_range = max_range
	_range_left = max_range
	_source = source
	_color = color
	rotation = direction.angle()
	queue_redraw()


func _physics_process(delta: float) -> void:
	if _spent:
		return
	var step := _velocity * delta
	global_position += step
	_range_left -= step.length()
	modulate.a = clampf(_range_left / (_max_range * FADE_RANGE_RATIO), 0.0, 1.0)
	if _range_left <= 0.0:
		_vanish()


func _on_body_entered(body: Node2D) -> void:
	if _spent or body == _source:
		return

	if body.is_in_group(&"player"):
		var game_state := get_node_or_null("/root/GameState")
		if game_state != null and game_state.has_method("trigger_game_over"):
			game_state.trigger_game_over(body)
	elif body.is_in_group(&"breakable") and body.has_method("break_apart"):
		body.break_apart()
	elif body.is_in_group(&"enemy"):
		if body.has_method("take_damage"):
			body.take_damage(1)
		elif body.has_method("die"):
			body.die()
	_vanish()


func _vanish() -> void:
	_spent = true
	set_deferred("monitoring", false)
	queue_free()


func _draw() -> void:
	draw_colored_polygon(PackedVector2Array(SHARD_POINTS), _color)
	draw_line(Vector2(-4.0, 0.0), Vector2(6.0, 0.0), Color(1.0, 1.0, 1.0, 0.85), 1.0)
