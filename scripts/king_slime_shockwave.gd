extends Node2D
## Sóng chấn động chạy dọc mặt đất sau đòn Royal Slam. Không chém được: người
## chơi phải nhảy qua. Tự tan khi tới giới hạn phòng boss.

const FRAME_TIME := 0.07

@export var speed := 300.0
## Hướng chạy: 1 sang phải, -1 sang trái.
@export var direction := 1
## Toạ độ x toàn cục sóng tan (mép tường phòng boss).
@export var min_x := -INF
@export var max_x := INF

var is_dead := false
var _age := 0.0

@onready var sprite: Sprite2D = $Sprite2D
@onready var killzone: Area2D = $Killzone


func _ready() -> void:
	sprite.flip_h = direction < 0
	if direction < 0:
		# Sprite và vùng sát thương vẽ cho sóng chạy sang phải: lật cả hai.
		var shape := killzone.get_node("CollisionShape2D") as Node2D
		shape.position.x = -shape.position.x
		$Glow.position.x = -$Glow.position.x
	scale = Vector2(0.2, 0.2)
	create_tween().tween_property(self, "scale", Vector2.ONE, 0.12)


func _physics_process(delta: float) -> void:
	if is_dead:
		return
	_age += delta
	sprite.frame = int(_age / FRAME_TIME) % sprite.hframes
	global_position.x += direction * speed * delta
	if global_position.x <= min_x or global_position.x >= max_x:
		dissipate()


func dissipate() -> void:
	if is_dead:
		return
	is_dead = true
	killzone.set_deferred("monitoring", false)
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(self, "scale:y", 0.0, 0.18)
	tween.tween_property(self, "modulate:a", 0.0, 0.18)
	tween.chain().tween_callback(queue_free)
