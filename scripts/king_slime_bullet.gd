extends CharacterBody2D
## Giọt slime King Slime phun ra (đòn King's Slime Burst): bay vòng cung theo
## trọng lực, vỡ khi chạm địa hình. Nằm ở layer enemy nên Asura chém vỡ được.

const GRAVITY := 520.0
const LIFETIME := 5.0
const TERRAIN_MASK := 1
const FRAME_TIME := 0.08
const POP_SOUND := preload("res://assets/sounds/freesound_community-poof-80161.mp3")
const POP_SOUND_OFFSET := 0.5

var is_dead := false
var _age := 0.0

@onready var sprite: Sprite2D = $Sprite2D
@onready var killzone: Area2D = $Killzone
@onready var glow: PointLight2D = $Glow


func launch(from: Vector2, initial_velocity: Vector2) -> void:
	global_position = from
	velocity = initial_velocity


func _physics_process(delta: float) -> void:
	if is_dead:
		return
	_age += delta
	if _age >= LIFETIME:
		_pop(false)
		return
	sprite.frame = int(_age / FRAME_TIME) % sprite.hframes
	velocity.y += GRAVITY * delta
	var motion := velocity * delta
	var query := PhysicsRayQueryParameters2D.create(global_position, global_position + motion)
	query.collision_mask = TERRAIN_MASK
	var hit := get_world_2d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		global_position += motion
		return
	global_position = hit["position"]
	_pop(false)


func on_player_touched(_player: Node2D) -> void:
	_pop(false)


## Asura chém trúng giọt slime.
func die() -> void:
	_pop(true)


func _pop(with_sound: bool) -> void:
	if is_dead:
		return
	is_dead = true
	velocity = Vector2.ZERO
	killzone.set_deferred("monitoring", false)
	$CollisionShape2D.set_deferred("disabled", true)
	if with_sound:
		_play_pop_sound()
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(sprite, "scale", Vector2(1.8, 0.5), 0.12)
	tween.tween_property(sprite, "modulate:a", 0.0, 0.14)
	tween.tween_property(glow, "energy", 0.0, 0.14)
	tween.chain().tween_callback(queue_free)


func _play_pop_sound() -> void:
	var scene := get_tree().current_scene
	if scene == null:
		return
	var player := AudioStreamPlayer2D.new()
	player.stream = POP_SOUND
	player.bus = &"SFX"
	player.volume_db = -6.0
	scene.add_child(player)
	player.global_position = global_position
	player.finished.connect(player.queue_free)
	player.play(POP_SOUND_OFFSET)
