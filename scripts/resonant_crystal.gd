extends "res://scripts/decor_crystal.gd"
## Pha lê cộng hưởng: trông như pha lê nhỏ trang trí (chỉ hơi ngả tím), nhưng người
## chơi chạm vào là nó bị kích hoạt: nạp năng lượng rồi nổ, bắn mảnh ra 6 hướng.
## Đã kích hoạt thì không dừng lại được, kể cả khi người chơi đã rời đi.
## Chém vào cũng kích nổ sau một nhịp ngắn.
## Mảnh vỡ giết được quái và kích nổ dây chuyền các pha lê khác.

const SHARD_SCRIPT := preload("res://scripts/resonant_crystal_shard.gd")
const TICK_SOUND := preload("res://assets/sounds/tap.wav")
const EXPLOSION_SOUND := preload("res://assets/sounds/explosion.wav")

const CALM_GLOW_COLOR := Color(0.74, 0.42, 1.0)
const CHARGED_GLOW_COLOR := Color(1.0, 0.2, 0.28)
const CALM_SPRITE_TINT := Color(1.0, 0.84, 1.0)
const CHARGED_SPRITE_TINT := Color(1.5, 0.7, 0.75)
const FLASH_SPRITE_TINT := Color(2.2, 2.2, 2.2)
const FUSE_BLINK_INTERVAL := 0.06
const SHAKE_AMPLITUDE := 1.6
## Hai mảnh ngang bay thấp (nhảy qua được), bốn mảnh còn lại toả lên trên.
const LOW_SHARD_ANGLES := [0.0, 180.0]
const HIGH_SHARD_ANGLES := [-45.0, -75.0, -105.0, -135.0]
const LOW_SHARD_OFFSET := Vector2(0.0, -4.0)
const HIGH_SHARD_OFFSET := Vector2(0.0, -12.0)

## Thời gian từ lúc người chơi chạm vào đến lúc pha lê nạp đầy.
@export var charge_time := 1.1
## Nhịp chớp trắng báo trước khi nổ vì nạp đầy.
@export var fuse_time := 0.3
## Nhịp chớp trắng báo trước khi nổ vì bị chém / bị mảnh khác bắn trúng.
@export var struck_fuse_time := 0.45
@export var shard_speed := 430.0
@export var shard_range := 210.0

@onready var resonance_sensor: Area2D = $ResonanceSensor

var _charge := 0.0
var _triggered := false
var _fuse_left := 0.0
var _fuse_elapsed := 0.0
var _detonated := false
var _tick_left := 0.0
var _sprite_rest := Vector2.ZERO
var _tick_player: AudioStreamPlayer2D


func _ready() -> void:
	_sprite_rest = sprite.position
	sprite.modulate = CALM_SPRITE_TINT
	glow.color = CALM_GLOW_COLOR

	_tick_player = AudioStreamPlayer2D.new()
	_tick_player.stream = TICK_SOUND
	_tick_player.bus = &"SFX"
	_tick_player.volume_db = -8.0
	add_child(_tick_player)


func _physics_process(delta: float) -> void:
	if _is_broken or _detonated:
		return

	if _fuse_left > 0.0:
		_process_fuse(delta)
		return

	if not _triggered:
		if not _is_player_touching():
			return
		_triggered = true

	_charge = minf(1.0, _charge + delta / maxf(charge_time, 0.01))
	if _charge >= 1.0:
		_start_fuse(fuse_time)
	else:
		_show_charge(delta)


## Bị chém hoặc bị mảnh khác bắn trúng: không vỡ ngay mà châm ngòi nổ.
func break_apart() -> void:
	if _is_broken or _detonated or _fuse_left > 0.0:
		return
	_start_fuse(struck_fuse_time)


func _is_player_touching() -> bool:
	for body in resonance_sensor.get_overlapping_bodies():
		if body.is_in_group(&"player"):
			return true
	return false


func _show_charge(delta: float) -> void:
	if glow_animation.is_playing():
		glow_animation.stop()
	glow.color = CALM_GLOW_COLOR.lerp(CHARGED_GLOW_COLOR, _charge)
	glow.energy = lerpf(0.35, 1.5, _charge)
	glow.texture_scale = lerpf(1.0, 1.9, _charge)
	sprite.modulate = CALM_SPRITE_TINT.lerp(CHARGED_SPRITE_TINT, _charge)
	sprite.position = _sprite_rest + _random_shake(_charge * SHAKE_AMPLITUDE)

	# Tiếng lách cách dồn dập dần: tín hiệu để người chơi kịp bỏ chạy.
	_tick_left -= delta
	if _tick_left <= 0.0:
		_tick_left = lerpf(0.3, 0.07, _charge)
		_tick_player.pitch_scale = lerpf(0.9, 1.8, _charge)
		_tick_player.play()


func _start_fuse(duration: float) -> void:
	_fuse_left = maxf(duration, 0.01)
	_fuse_elapsed = 0.0
	_charge = 1.0
	if glow_animation.is_playing():
		glow_animation.stop()
	glow.color = CHARGED_GLOW_COLOR
	glow.energy = 1.8
	glow.texture_scale = 2.1
	_tick_player.pitch_scale = 2.2
	_tick_player.play()


func _process_fuse(delta: float) -> void:
	_fuse_left -= delta
	_fuse_elapsed += delta
	var blink_on := int(_fuse_elapsed / FUSE_BLINK_INTERVAL) % 2 == 0
	sprite.modulate = FLASH_SPRITE_TINT if blink_on else CHARGED_SPRITE_TINT
	sprite.position = _sprite_rest + _random_shake(SHAKE_AMPLITUDE * 1.5)
	if _fuse_left <= 0.0:
		_detonate()


func _detonate() -> void:
	_detonated = true
	_fuse_left = 0.0
	sprite.position = _sprite_rest
	sprite.modulate = Color.WHITE
	_spawn_shards()
	_play_explosion_sound()
	super.break_apart()


func _spawn_shards() -> void:
	var scene_root := get_tree().current_scene
	if scene_root == null:
		scene_root = get_parent()
	for angle: float in LOW_SHARD_ANGLES:
		_spawn_shard(scene_root, LOW_SHARD_OFFSET, angle)
	for angle: float in HIGH_SHARD_ANGLES:
		_spawn_shard(scene_root, HIGH_SHARD_OFFSET, angle)


func _spawn_shard(scene_root: Node, offset: Vector2, angle_degrees: float) -> void:
	var shard := SHARD_SCRIPT.new() as Area2D
	scene_root.add_child(shard)
	shard.launch(
		global_position + offset,
		Vector2.RIGHT.rotated(deg_to_rad(angle_degrees)),
		shard_speed,
		shard_range,
		self,
		CALM_GLOW_COLOR.lerp(Color.WHITE, 0.45)
	)


func _play_explosion_sound() -> void:
	var scene_root := get_tree().current_scene
	if scene_root == null:
		return
	var sound_player := AudioStreamPlayer2D.new()
	sound_player.stream = EXPLOSION_SOUND
	sound_player.bus = &"SFX"
	sound_player.volume_db = -10.0
	sound_player.pitch_scale = 1.35
	scene_root.add_child(sound_player)
	sound_player.global_position = global_position
	sound_player.finished.connect(sound_player.queue_free)
	sound_player.play()


func _random_shake(amplitude: float) -> Vector2:
	return Vector2(
		randf_range(-amplitude, amplitude),
		randf_range(-amplitude, amplitude)
	)
