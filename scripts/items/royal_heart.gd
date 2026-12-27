extends Area2D
class_name RoyalHeart
## Trái tim hoàng gia đặt trước phòng boss. Nhặt được thì người chơi có thanh máu
## (GameState.grant_player_health) cho tới hết màn hoặc tới khi chết: trúng đòn
## chỉ mất một ô máu thay vì chết ngay.

const PICKUP_SOUND := preload("res://assets/sounds/freesound_gamestudio-gameplay-recover-hp-384936.mp3")
const POPUP_FONT := preload("res://assets/fonts/PixelOperator8-Bold.ttf")
const FLY_DURATION := 0.6
const FLYING_Z_INDEX := 50

## Số ô máu được cấp.
@export_range(1, 10, 1) var health_amount := 5

@onready var heart: Sprite2D = $Heart
@onready var halo: Sprite2D = $Halo
@onready var light: PointLight2D = $Light
@onready var sparkles: CPUParticles2D = $Sparkles

var _time := 0.0
var _collected := false


func _ready() -> void:
	body_entered.connect(_on_body_entered)


func _process(delta: float) -> void:
	if _collected:
		return
	_time += delta
	var pulse := 0.5 + 0.5 * sin(_time * 3.0)
	heart.position.y = -2.0 + sin(_time * 2.4) * 2.0
	# Nhịp đập: phồng nhanh rồi xẹp.
	var beat := pow(maxf(sin(_time * 4.0), 0.0), 6.0)
	heart.scale = Vector2.ONE * (1.0 + 0.12 * beat)
	halo.scale = Vector2.ONE * (0.9 + 0.25 * pulse)
	halo.modulate.a = 0.45 + 0.3 * pulse
	light.energy = 0.6 + 0.35 * pulse


func _on_body_entered(body: Node2D) -> void:
	if _collected or not body.is_in_group(&"player"):
		return
	_collected = true
	set_deferred("monitoring", false)
	GameState.grant_player_health(health_amount)
	_play_sound()
	_show_popup()
	_fly_to_hud()


func _fly_to_hud() -> void:
	z_index = FLYING_Z_INDEX
	sparkles.local_coords = false
	halo.visible = false
	var hud := get_tree().get_first_node_in_group(&"player_health_hud") as PlayerHealthHUD
	var start := global_position
	var start_scale := scale.x
	var tween := create_tween()
	tween.tween_property(self, "scale", Vector2.ONE * start_scale * 1.8, 0.2) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if hud != null:
		tween.tween_method(func(t: float) -> void:
			var target := hud.get_heart_world_position()
			var control := (start + target) * 0.5 + Vector2(0.0, -60.0)
			var eased := ease(t, -1.8)
			global_position = start.lerp(control, eased).lerp(control.lerp(target, eased), eased)
			scale = Vector2.ONE * lerpf(start_scale * 1.8, start_scale * 0.8, eased)
			light.energy = lerpf(0.9, 0.0, eased), 0.0, 1.0, FLY_DURATION)
	else:
		tween.tween_property(self, "modulate:a", 0.0, 0.3)
	await tween.finished
	queue_free()


func _show_popup() -> void:
	var label := Label.new()
	label.text = "MAX HP +%d" % health_amount
	label.add_theme_font_override("font", POPUP_FONT)
	label.add_theme_font_size_override("font_size", 8)
	label.add_theme_color_override("font_color", Color(1.0, 0.55, 0.65))
	label.add_theme_color_override("font_outline_color", Color(0.15, 0.02, 0.08))
	label.add_theme_constant_override("outline_size", 3)
	label.z_index = FLYING_Z_INDEX
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.size = Vector2(120, 12)
	get_parent().add_child(label)
	label.global_position = global_position + Vector2(-60, -34)
	var tween := label.create_tween()
	tween.tween_property(label, "position:y", label.position.y - 22.0, 0.9) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(label, "modulate:a", 0.0, 0.5).set_delay(0.5)
	tween.tween_callback(label.queue_free)


func _play_sound() -> void:
	var player := AudioStreamPlayer.new()
	player.stream = PICKUP_SOUND
	player.bus = &"SFX"
	get_tree().current_scene.add_child(player)
	player.finished.connect(player.queue_free)
	player.play()
