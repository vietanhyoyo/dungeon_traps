extends Node2D

## Hiệu ứng chém trúng vật bằng sắt (hộp sắt): chớp tia lửa ở điểm chạm, một
## chùm hạt lửa văng ngược về phía người chém rồi rơi xuống, kèm tiếng "keng".
## Tự xoá khi tiếng và hạt lửa đã xong. Gắn vào scene của màn chứ không gắn vào
## vật bị chém, để không bị ngắt giữa chừng nếu vật đó biến mất.

## Hướng văng chính của hạt lửa (thường là từ mặt bị chém hướng ra người chém).
var spray_direction := Vector2.UP

@onready var spark: AnimatedSprite2D = $Spark
@onready var flash: Sprite2D = $Flash
@onready var particles: CPUParticles2D = $SparkParticles
@onready var clang_sound: AudioStreamPlayer2D = $ClangSound


func _ready() -> void:
	spark.rotation = randf() * TAU
	spark.play(&"spark")
	spark.animation_finished.connect(spark.hide)

	# Hạt lửa toả theo hình nón quanh spray_direction, hơi chếch lên trên.
	var dir := (spray_direction.normalized() + Vector2(0.0, -0.35)).normalized()
	particles.direction = dir
	particles.restart()

	# Chớp trắng rất nhanh ở điểm chạm cho cảm giác va đập cứng.
	flash.scale = Vector2.ONE * 0.6
	var tween := create_tween().set_parallel()
	tween.tween_property(flash, "scale", Vector2.ONE * 1.4, 0.08)
	tween.tween_property(flash, "modulate:a", 0.0, 0.1)

	clang_sound.pitch_scale = randf_range(0.93, 1.08)
	clang_sound.play()

	await get_tree().create_timer(maxf(particles.lifetime, 0.6) + 0.1).timeout
	queue_free()
