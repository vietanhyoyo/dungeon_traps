class_name PushableCrate
extends CharacterBody2D

## Hộp đẩy được. Hộp nằm trên layer 1 (world) nên nhân vật đứng lên nóc như mặt
## đất, còn slime và đạn cũng coi nó là tường. Nhân vật tì vào mặt bên để đẩy.
##
## Scene nào có node con "FireSensor" (Area2D) thì hộp dập tắt fire trap khi được
## đẩy qua — dùng cho hộp sắt.
##
## Hộp armored (hộp sắt) chém không vỡ: đòn chém hay mũi tên trúng vào chỉ làm
## toé lửa, kêu "keng", hộp rung và loé sáng một nhịp.

const DEBRIS_SOUND := preload("res://assets/sounds/freesound_community-poof-80161.mp3")
# File nguồn có khoảng nửa giây yên lặng ở đầu, bỏ qua để tiếng vỡ khớp cú chém.
const DEBRIS_SOUND_OFFSET := 0.5
const DEBRIS_FLY_DURATION := 0.45
# Mỗi mảnh vỡ văng ngang ra xa tâm hộp bấy nhiêu px.
const DEBRIS_SPREAD := 18.0
# Độ cao đỉnh cung bay của mảnh vỡ.
const DEBRIS_RISE := 14.0
# Mảnh vỡ rơi thấp hơn chỗ xuất phát bấy nhiêu px ở cuối cung bay.
const DEBRIS_DROP := 20.0
# Chỉ tính là đẩy khi tì vào mặt gần thẳng đứng. Chạm mép nóc hộp cho ra normal
# xiên, không lọc thì đứng trên góc hộp cũng đẩy được chính cái hộp đó.
const PUSH_NORMAL_MIN := 0.7
# Layer 3 là lớp vật có thể bị tấn công; AttackHitbox và mũi tên của Serelyn
# đều mask lớp này.
const HITTABLE_LAYER := 3
# Layer của nhân vật điều khiển (Asura, Serelyn).
const PLAYER_LAYER := 2
# Khoảng hở giữa đáy hộp và đầu nhân vật khi hộp đè lên. Phải lớn hơn
# safe_margin của nhân vật (0.08) để nhân vật đi ngang không bị hộp cản.
const PLAYER_GAP := 0.5
const STEEL_HIT_EFFECT := preload("res://nodes/effects/steel_hit_effect.tscn")
# Hộp rung bao nhiêu px và trong bao lâu khi bị chém trúng (hộp armored).
const HIT_SHAKE_AMOUNT := 2.0
const HIT_SHAKE_DURATION := 0.18
# Độ loé sáng của hộp lúc bị chém (nhân vào màu sprite).
const HIT_FLASH_BRIGHTNESS := 2.2
const HIT_FLASH_DURATION := 0.14

## Tốc độ hộp trượt ngang lúc bị đẩy.
@export var push_speed := 120.0
## Bật lên thì nhân vật chém vỡ được hộp (hộp gỗ).
@export var breakable := false
## Bật lên cho hộp sắt: chém trúng chỉ toé lửa, kêu "keng" chứ không vỡ.
@export var armored := false
## Giữ hộp đứng yên khi đang được dây treo; bỏ giữ thì hộp rơi theo trọng lực.
@export var suspended := false

@onready var sprite: Sprite2D = $Sprite2D
@onready var collision_shape: CollisionShape2D = $CollisionShape2D
@onready var fire_sensor := get_node_or_null("FireSensor") as Area2D
## Scene nào có "BreakSprite" (AnimatedSprite2D, animation "break") thì vỡ bằng
## animation vẽ sẵn; không có thì dùng mảnh vỡ cắt từ ảnh hộp như cũ.
@onready var break_sprite := get_node_or_null("BreakSprite") as AnimatedSprite2D

# Hướng bị đẩy trong frame vừa rồi, reset sau mỗi bước physics.
var _push_direction := 0.0
var _is_broken := false
# Shape query dùng để dò nhân vật bên dưới, tạo một lần rồi dùng lại.
var _player_query: PhysicsShapeQueryParameters2D
var _hit_tween: Tween


func _ready() -> void:
	_player_query = PhysicsShapeQueryParameters2D.new()
	_player_query.shape = collision_shape.shape
	_player_query.collision_mask = 1 << (PLAYER_LAYER - 1)

	if breakable:
		# Đứng trên layer 3 thì đòn cận chiến và mũi tên mới quét trúng hộp.
		set_collision_layer_value(HITTABLE_LAYER, true)
		add_to_group(&"breakable")
	elif armored:
		# Cũng đứng trên layer 3 để đòn chém quét trúng, nhưng vào nhóm armored
		# nên chỉ toé lửa chứ không vỡ.
		set_collision_layer_value(HITTABLE_LAYER, true)
		add_to_group(&"armored")

	if fire_sensor:
		fire_sensor.area_entered.connect(_on_fire_sensor_area_entered)


func _physics_process(delta: float) -> void:
	if suspended:
		velocity = Vector2.ZERO
		return

	if not is_on_floor():
		velocity += get_gravity() * delta

	# Hộp chỉ trượt trong bước được đẩy; người chơi buông tay là hộp đứng lại
	# ngay chứ không trôi tiếp.
	var direction := _push_direction
	_push_direction = 0.0

	if _stop_above_player(delta):
		# Đang nằm trên đầu nhân vật thì đứng yên hẳn, không gọi move_and_slide():
		# bước gỡ chồng lấn trong đó sẽ để hộp phía trên ép hộp này lún xuyên qua
		# nhân vật.
		velocity = Vector2.ZERO
		return

	velocity.x = direction * push_speed
	move_and_slide()

	# Hộp đang bị đẩy mà tì vào hộp khác thì đẩy luôn hộp đó.
	if direction != 0.0:
		push_touching(self, direction)


## Hộp rơi trúng nhân vật thì dừng lại nằm trên đầu, nhân vật bước ra thì hộp
## rơi tiếp.
##
## Hộp không va chạm vật lý với nhân vật (mask không có layer 2) mà tự dò bằng
## shape cast. Nếu để hai CharacterBody2D chạm nhau thì hộp, nhất là cả chồng
## hộp, lún vào đầu nhân vật; nhân vật tự đẩy mình ra khỏi chỗ lún nên bị ép
## vào tường hoặc lún xuống sàn và kẹt cứng. Ở đây hộp luôn dừng cách đầu
## nhân vật PLAYER_GAP nên hai bên không bao giờ chồng lên nhau.
##
## Trả về true khi hộp đang nằm trên đầu nhân vật.
func _stop_above_player(delta: float) -> bool:
	var fall := velocity.y * delta
	if fall <= 0.0:
		return false

	# Dò xa thêm PLAYER_GAP để hộp đang nằm sát đầu vẫn thấy nhân vật bên dưới.
	var cast_length := fall + PLAYER_GAP
	_player_query.transform = collision_shape.global_transform
	_player_query.motion = Vector2(0.0, cast_length)
	var result := get_world_2d().direct_space_state.cast_motion(_player_query)
	var safe_distance := result[0] * cast_length
	if safe_distance >= cast_length:
		return false

	# Rơi tới sát đầu nhân vật (chừa PLAYER_GAP) rồi dừng.
	var drop := safe_distance - PLAYER_GAP
	if drop > 0.0:
		move_and_collide(Vector2(0.0, drop))
	return true


## Đẩy mọi hộp mà body vừa tì vào mặt bên theo hướng direction. Gọi ngay sau
## move_and_slide() của body; dùng chung cho nhân vật lẫn hộp đẩy hộp.
static func push_touching(body: CharacterBody2D, direction: float) -> void:
	for i in body.get_slide_collision_count():
		var collision := body.get_slide_collision(i)
		var crate := collision.get_collider() as PushableCrate
		if crate == null:
			continue
		# Normal chỉ từ hộp ra phía body, nên hộp nằm phía trước thì normal.x
		# ngược dấu với hướng đẩy.
		if collision.get_normal().x * direction > -PUSH_NORMAL_MIN:
			continue
		crate.push(direction)


func push(direction: float) -> void:
	# Hộp đang rơi thì không đẩy ngang được, tránh "ném" hộp bay qua hố.
	if _is_broken or suspended or not is_on_floor():
		return

	_push_direction = signf(direction)


## Đòn tấn công trúng hộp. Hộp không breakable (hộp sắt) thì không hề hấn gì.
func break_apart() -> void:
	if _is_broken or not breakable:
		return

	_is_broken = true
	# Tắt va chạm ngay: nhân vật đang đứng trên nóc rơi xuống luôn, không phải
	# đợi mảnh vỡ bay xong. set_deferred vì hàm được gọi giữa lúc quét va chạm.
	collision_shape.set_deferred("disabled", true)
	set_physics_process(false)
	sprite.visible = false
	_play_break_sound()

	if break_sprite:
		break_sprite.visible = true
		break_sprite.play(&"break")
		await break_sprite.animation_finished
	else:
		await _play_debris()
	queue_free()


## Đòn chém hoặc mũi tên trúng hộp sắt. from_position là vị trí người chém
## (hoặc điểm trúng tên): tia lửa toé ra ở mặt hộp gần phía đó nhất và văng
## ngược về hướng ấy. Hộp không hề hấn gì, chỉ rung và loé sáng.
func deflect_hit(from_position: Vector2) -> void:
	if _is_broken:
		return

	var half := _half_size()
	var local := to_local(from_position)
	# Điểm trên viền hộp gần người chém nhất. Người chém ở trong hộp (đòn chém
	# trùm lên hộp) thì đẩy ra mặt bên phía họ đứng.
	var contact := Vector2(clampf(local.x, -half.x, half.x), clampf(local.y, -half.y, half.y))
	if absf(local.x) <= half.x and absf(local.y) <= half.y:
		contact.x = half.x * (signf(local.x) if local.x != 0.0 else 1.0)
	var outward := local - contact
	if outward.length_squared() < 0.01:
		outward = Vector2(signf(contact.x), 0.0)

	var effect: Node2D = STEEL_HIT_EFFECT.instantiate()
	effect.set("spray_direction", outward.normalized())
	var host: Node = get_tree().current_scene if get_tree().current_scene else get_parent()
	host.add_child(effect)
	effect.global_position = to_global(contact)

	_play_hit_feedback(-signf(outward.x) if outward.x != 0.0 else 1.0)


func _half_size() -> Vector2:
	var rect := collision_shape.shape as RectangleShape2D
	if rect:
		return rect.size * 0.5
	return sprite.texture.get_size() * 0.5


## Hộp giật nhẹ theo hướng bị chém rồi rung tắt dần, kèm loé sáng.
func _play_hit_feedback(push_sign: float) -> void:
	if _hit_tween and _hit_tween.is_valid():
		_hit_tween.kill()
	sprite.position = Vector2.ZERO
	var bright := Color.WHITE * HIT_FLASH_BRIGHTNESS
	bright.a = 1.0
	sprite.self_modulate = bright

	_hit_tween = create_tween().set_parallel()
	_hit_tween.tween_property(sprite, "self_modulate", Color.WHITE, HIT_FLASH_DURATION)
	var steps := 4
	var step_time := HIT_SHAKE_DURATION / (steps + 1)
	for i in steps:
		var amount := HIT_SHAKE_AMOUNT * (1.0 - float(i) / steps)
		var side := push_sign if i % 2 == 0 else -push_sign
		_hit_tween.tween_property(sprite, "position", Vector2(side * amount, 0.0), step_time).set_delay(step_time * i)
	_hit_tween.tween_property(sprite, "position", Vector2.ZERO, step_time).set_delay(step_time * steps)


func _play_break_sound() -> void:
	# Không gắn player âm thanh làm con của hộp vì hộp bị queue_free ngay khi
	# mảnh vỡ bay xong, tiếng vỡ sẽ bị ngắt giữa chừng.
	var sound_player := AudioStreamPlayer2D.new()
	sound_player.stream = DEBRIS_SOUND
	sound_player.bus = &"SFX"
	sound_player.global_position = global_position
	get_tree().current_scene.add_child(sound_player)
	sound_player.finished.connect(sound_player.queue_free)
	sound_player.play(DEBRIS_SOUND_OFFSET)


## Cắt ảnh hộp thành bốn góc rồi cho từng góc văng theo cung parabol ra bốn phía.
func _play_debris() -> void:
	var half_size := sprite.texture.get_size() * 0.5
	var tween := create_tween().set_parallel()

	for column in 2:
		for row in 2:
			# side = (-1|+1, -1|+1): góc này nằm phía nào so với tâm hộp.
			var side := Vector2(column * 2 - 1, row * 2 - 1)
			var piece := Sprite2D.new()
			piece.texture = sprite.texture
			piece.region_enabled = true
			piece.region_rect = Rect2(Vector2(column, row) * half_size, half_size)
			var start := side * half_size * 0.5
			piece.position = start
			add_child(piece)

			tween.tween_method(
				func(t: float) -> void:
					piece.position = start + Vector2(
						side.x * DEBRIS_SPREAD * t,
						DEBRIS_DROP * t * t - DEBRIS_RISE * 4.0 * t * (1.0 - t)
					),
				0.0, 1.0, DEBRIS_FLY_DURATION
			)
			tween.tween_property(piece, "rotation", side.x * PI * 0.5, DEBRIS_FLY_DURATION)
			tween.tween_property(piece, "modulate:a", 0.0, DEBRIS_FLY_DURATION) \
				.set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)

	await tween.finished


func _on_fire_sensor_area_entered(area: Area2D) -> void:
	if area.has_method("extinguish"):
		area.extinguish()
