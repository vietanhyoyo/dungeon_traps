extends CharacterBody2D

const SPEED = 180.0
const TELEPORT_EFFECT := preload("res://nodes/effects/character_transform_effect.tscn")
const TRANSFORM_MOMENTUM_DECELERATION := 900.0
const JUMP_VELOCITY = -320.0
const WALL_SLIDE_SPEED = 80.0
const SLIDE_SPEED = 240.0
const SLIDE_DURATION = 0.4
# Tốc độ giữ lại trong lúc slide_attack. Thấp hơn lúc lướt thường để đòn chém
# không đẩy nhân vật đi quá xa, nhưng vẫn đủ để cú lướt chém liền mạch.
const SLIDE_ATTACK_SPEED = 170.0
const SLIDE_COLLISION_HEIGHT = 34.0
# Kỹ năng Wall Double Jump: cú nhảy thêm khi đang bám tường. Bật đúng bằng cú
# nhảy từ mặt đất, yếu hơn là người chơi thấy ngay cú thứ hai bị hụt.
const WALL_JUMP_VELOCITY = JUMP_VELOCITY
# Khung bụi 32x32 vẽ luồng bụi thổi ra từ một góc dưới của ô, nên phải dịch tâm
# sprite đi nửa ô thì góc đó mới nằm đúng chỗ bụi cần bốc lên.
const DUST_HALF_SIZE = 16.0
# Mặt tường cách tâm nhân vật đúng bán kính capsule va chạm.
const WALL_DUST_REACH = 17.0
# Bụi nhảy tường bốc ngang hông, thấp hơn tâm người một chút.
const WALL_DUST_HEIGHT = 4.0
const AIR_SLIDE_SPRITE_OFFSET_Y = -16.0
const LANDING_DUST_MIN_SPEED = 180.0
const DEATH_JUMP_VELOCITY = -420.0
const GAME_OVER_CAMERA_DROP = 40.0
const GAME_OVER_CAMERA_DROP_DURATION = 0.4
# Bỏ qua đoạn đầu file tiếng chém để tiếng khớp sớm hơn với lúc vung kiếm
const ATTACK_SOUND_OFFSET = 0.2
# Attack3 cần tiếng chém cao hơn, gần với tiếng báo trước của Devi Slime.
const ATTACK3_SOUND_PITCH := 1.4
# Khoảng thời gian nối đòn sau khi animation attack/attack2 kết thúc.
const GROUND_ATTACK_COMBO_WINDOW := 1.0
# Thời gian giữ animation "hust" trước khi chuyển sang animation chết
const HURT_DURATION = 0.4
# Trên không vẫn cho phép nối đòn sau khi vùng sát thương bật đủ số bước
# physics; khi đứng đất, đòn phải chạy hết animation mới được chém tiếp.
# Physics server trả kết quả va chạm ở bước kế tiếp sau khi bật shape, nên
# phải chờ vài bước để đòn trên không bị cắt ngang kịp gây sát thương.
const ATTACK_ACTIVE_STEPS = 3
const ATTACK_DAMAGE := 5
const ATTACK3_DAMAGE := 8
# Lớp vật có thể bị chém, dùng chung với thùng gỗ và decor crystal.
const HITTABLE_COLLISION_LAYER := 3
# Khung bất tử ngay đầu mỗi đòn đánh. Đòn chém là lúc nhân vật phải lao vào sát
# bẫy/quái, nên cho người chơi một nhịp ngắn để "đánh đổi" mà không chết oan vì
# chạm phải hitbox của mục tiêu ngay khi vung kiếm.
const ATTACK_INVULNERABLE_DURATION = 0.5
# Khoảng cách tối thiểu giữa hai lần được hưởng khung bất tử, tính từ lúc đòn
# trước kích hoạt nó. Không có cooldown thì người chơi chỉ cần bấm chém liên tục
# là bất tử vĩnh viễn, vì đòn mới được phép cắt ngang đòn cũ.
const ATTACK_INVULNERABLE_COOLDOWN = 1.0
# Độ sáng chung của nhân vật ở mọi màn. Đặt trong script thay vì để riêng từng
# level scene, vì override modulate trên instance rất dễ bị ghi đè khi lưu scene.
const BODY_MODULATE = Color(0.5449743, 0.54497427, 0.54497427, 1.0)
# Các animation đánh, dùng để nhận ra lúc một đòn vừa kết thúc.
const ATTACK_ANIMATIONS = ["attack", "attack2", "attack3", "slide_attack", "jump_attack", "jump_attack2"]
const JUMP_ATTACK_ANIM = "jump_attack"
const SPIN_ATTACK_ANIM = "jump_attack2"
const ATTACK3_ACTIVE_FRAME := 3

@onready var animated_sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var running_sound: AudioStreamPlayer2D = $RunningSound
@onready var attack_sound: AudioStreamPlayer2D = $AttackSound
@onready var slide_sound: AudioStreamPlayer2D = $SlideSound
@onready var wall_slide_sound: AudioStreamPlayer2D = $WallSlideSound
@onready var attack_hitbox: Area2D = $AttackHitbox
@onready var attack_shape_high: CollisionShape2D = $AttackHitbox/HighShape
@onready var attack_shape_low: CollisionShape2D = $AttackHitbox/LowShape
@onready var attack_shape_slide: CollisionShape2D = $AttackHitbox/SlideShape
@onready var attack_shape_jump: CollisionShape2D = $AttackHitbox/JumpShape
@onready var attack_shape_spin: CollisionShape2D = $AttackHitbox/SpinShape
@onready var body_collision: CollisionShape2D = $CollisionShape2D
@onready var wall_slide_detector: Area2D = $WallSlideDetector
@onready var dust_scene = preload("res://nodes/effects/landing_dust.tscn")
@onready var hit_effect_scene = preload("res://nodes/effects/hit_effect.tscn")
## Hiệu ứng trúng đòn mạnh: to hơn, có vệt chém chéo và sóng xung kích hai vòng.
@onready var heavy_hit_effect_scene = preload("res://nodes/effects/hit2_effect.tscn")

var is_attacking = false
var attack_active_steps = 0
# Mốc thời gian (msec) hết khung bất tử của đòn đánh. Dùng đồng hồ thay vì đếm
# ngược mỗi frame vì _physics_process có nhiều nhánh return sớm.
var attack_invulnerable_until_msec = 0
# Mốc thời gian (msec) sớm nhất mà một đòn đánh lại được cấp khung bất tử.
var attack_invulnerable_ready_msec = 0
var is_sliding = false
var is_hurt = false
## Khung bất tử sau khi trúng đòn mà còn máu (xem GameState.player_health).
var hit_invulnerable_until_msec := 0
var _hit_blink_tween: Tween
var is_dead = false
var movement_locked = false
var is_controlled := true
var _preserving_transform_momentum := false
# Hai đòn đầu của combo đổi thứ tự ngẫu nhiên; đòn cuối luôn là attack3.
var ground_attack_combo_step := 0
var ground_attack_next_anim := ""
var ground_attack_combo_deadline_msec := 0
var was_on_floor = false
var last_fall_speed = 0.0
var slide_direction = 1.0
var slide_time_left = 0.0
var air_slide_used = false
var spin_attack_used = false
var wall_jump_used = false
var was_on_wall = false
var normal_collision_height = 0.0
var normal_collision_position = Vector2.ZERO
var normal_sprite_position = Vector2.ZERO

# Vùng sát thương đang dùng cho đòn hiện tại. Mỗi kiểu đòn có một CollisionShape2D
# riêng trong AttackHitbox để chỉnh trực tiếp trong editor 2D:
# attack -> HighShape, attack2 -> LowShape, slide_attack -> SlideShape,
# jump_attack -> JumpShape, jump_attack2 -> SpinShape.
var attack_shape: CollisionShape2D = null
var hit_enemies: Array[Node] = []

func _ready() -> void:
	modulate = BODY_MODULATE
	var wall_slide_stream := wall_slide_sound.stream as AudioStreamWAV
	if wall_slide_stream:
		wall_slide_stream.loop_begin = 0
		wall_slide_stream.loop_end = roundi(
			wall_slide_stream.mix_rate * wall_slide_stream.get_length()
		)
		wall_slide_stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	# Shape là Resource nên cần bản riêng trước khi thay đổi kích thước lúc chạy.
	body_collision.shape = body_collision.shape.duplicate()
	# Giữ mask đồng bộ với layer của các vật có thể bị chém.
	attack_hitbox.set_collision_mask_value(HITTABLE_COLLISION_LAYER, true)
	var capsule := body_collision.shape as CapsuleShape2D
	if capsule:
		normal_collision_height = capsule.height
	normal_collision_position = body_collision.position
	normal_sprite_position = animated_sprite.position
	clear_attack_hitbox()
	_play_spawn_effect()


func _play_spawn_effect() -> void:
	if not is_visible_in_tree():
		return
	var effect: CharacterTransformEffect = TELEPORT_EFFECT.instantiate()
	add_child(effect)
	effect.play(self)


func _physics_process(delta: float) -> void:
	if is_dead:
		reset_ground_attack_combo()
		velocity += get_gravity() * delta
		position += velocity * delta
		running_sound.stop()
		wall_slide_sound.stop()
		return

	if movement_locked:
		reset_ground_attack_combo()
		velocity = Vector2.ZERO
		running_sound.stop()
		wall_slide_sound.stop()
		return

	if not is_controlled:
		reset_ground_attack_combo()
		velocity.x = 0.0
		wall_slide_sound.stop()
		if not is_on_floor():
			velocity += get_gravity() * delta
		move_and_slide()
		return

	update_ground_attack_combo()

	# Chạm đất sẽ hồi lại một lần lướt trên không và một cú lộn vòng cho cú nhảy
	# tiếp theo.
	if is_on_floor():
		air_slide_used = false
		wall_jump_used = false
		spin_attack_used = false

	# Mỗi lần bám vào tường được thêm một cú nhảy tường, nên nhân vật có thể leo
	# nối tiếp qua nhiều mặt tường. is_on_wall() đọc kết quả move_and_slide của
	# frame trước, đủ chính xác cho việc bật/tắt kỹ năng.
	var touching_wall := is_on_wall() and not is_on_floor()
	if touching_wall and not was_on_wall:
		wall_jump_used = false
	was_on_wall = touching_wall

	# Khi đang lướt, giữ nguyên hướng nhìn và vận tốc cho đến hết animation.
	if is_sliding:
		wall_slide_sound.stop()
		# Một lần nhấn trái/phải mới sẽ hủy slide ngay. Dùng just_pressed để
		# người chơi vẫn có thể giữ hướng chạy khi bắt đầu slide.
		var cancel_slide := Input.is_action_just_pressed("move_left") or \
			Input.is_action_just_pressed("move_right")
		if cancel_slide:
			stop_slide()
		else:
			# Lướt trên không nối sang jump attack; chỉ cú lướt dưới đất mới dùng
			# animation và vùng chém SlideShape riêng.
			if Input.is_action_just_pressed("attack") and can_start_attack():
				if not is_on_floor():
					if try_start_jump_attack():
						stop_slide(true)
						return
				else:
					start_attack("slide_attack")

			slide_time_left -= delta
			# Đang chém thì vẫn lao tới: slide_attack là đòn lướt chém, đứng khựng
			# lại giữa chừng vừa xấu vừa làm hụt tầm với của vùng chém.
			var speed := SLIDE_ATTACK_SPEED if is_attacking else SLIDE_SPEED
			velocity.x = slide_direction * speed
			# Giữ nhân vật trên cùng độ cao trong suốt cú lướt, kể cả ngoài không trung.
			velocity.y = 0.0
			if is_attacking:
				update_attack_hitbox()
			move_and_slide()

			# Đòn slide attack được phát trọn vẹn rồi callback animation mới kết thúc
			# trạng thái lướt. Nếu đụng tường, chỉ dừng chuyển động trong lúc chém.
			if is_on_wall() and is_attacking:
				slide_direction = 0.0
			elif (slide_time_left <= 0.0 or is_on_wall()) and not is_attacking:
				stop_slide()
			return

	# Add the gravity.
	if not is_on_floor():
		velocity += get_gravity() * delta
		last_fall_speed = velocity.y

	# Lướt mặt đất không giới hạn; trên không chỉ được dùng một lần trước khi tiếp đất.
	var can_slide := is_on_floor() or not air_slide_used
	if Input.is_action_just_pressed("slide") and not is_attacking and can_slide:
		start_slide()
		return
		
	# Attack input
	if Input.is_action_just_pressed("attack") and can_start_attack():
		# Nếu đang trên không thì dùng jump_attack
		if not is_on_floor():
			try_start_jump_attack()
		else:
			match ground_attack_combo_step:
				0:
					start_attack("attack" if randi_range(0, 1) == 0 else "attack2")
				1:
					start_attack(ground_attack_next_anim)
				_:
					start_attack("attack3")

	# Trong lúc attack thì không override animation
	if is_attacking:
		# Jump attack dùng cùng điều khiển ngang như lúc nhảy thường: giữ hướng
		# để tiếp tục bay, thả hướng thì giảm vận tốc ngang về 0.
		if is_jump_attack():
			update_horizontal_movement(delta)
		else:
			_preserving_transform_momentum = false
			velocity.x = 0
		running_sound.stop()
		update_attack_hitbox()
		move_and_slide()
		wall_slide_sound.stop()

		# Kiểm tra vừa chạm đất trong lúc attack
		if not was_on_floor and is_on_floor() and last_fall_speed > LANDING_DUST_MIN_SPEED:
			spawn_landing_dust()
			last_fall_speed = 0.0
			
		was_on_floor = is_on_floor()
		return

	# Handle jump
	if Input.is_action_just_pressed("jump"):
		if is_on_floor():
			velocity.y = JUMP_VELOCITY
		elif can_wall_jump():
			start_wall_jump()

	var direction := update_horizontal_movement(delta)
	if is_wall_sliding(direction):
		velocity.y = minf(velocity.y, WALL_SLIDE_SPEED)

	move_and_slide()
	# Cả cú chạm tường đầu tiên cũng cần giới hạn vận tốc rơi cho frame sau.
	var wall_sliding := is_wall_sliding(direction)
	if wall_sliding:
		velocity.y = minf(velocity.y, WALL_SLIDE_SPEED)
	# Đang nhảy lên mà chạm tường thì vẫn là jump_up, chỉ trượt tường khi đã rơi xuống.
	wall_sliding = wall_sliding and velocity.y >= 0.0
	_sync_wall_slide_sound(wall_sliding)

	# Đứng dưới đất mà tì vào mặt bên của hộp thì đẩy hộp đi theo. Nhảy lên đâm
	# vào hộp giữa không trung không tính là đẩy.
	if is_on_floor() and direction != 0.0:
		PushableCrate.push_touching(self, direction)

	# Vừa chạm đất sau khi rơi
	if not was_on_floor and is_on_floor() and last_fall_speed > LANDING_DUST_MIN_SPEED:
		spawn_landing_dust()
		last_fall_speed = 0.0

	was_on_floor = is_on_floor()

	# Play animations
	var animation_direction := direction
	if animation_direction == 0.0 and _preserving_transform_momentum:
		animation_direction = signf(velocity.x)
	if is_on_floor():
		if animation_direction == 0.0:
			animated_sprite.play("idle")
			running_sound.stop()
		else:
			animated_sprite.play("run")
			if not running_sound.playing:
				running_sound.play()
	else:
		if wall_sliding:
			animated_sprite.play("wall_slide")
		elif velocity.y < 0:
			animated_sprite.play("jump_up")
		else:
			animated_sprite.play("jump_down")
		running_sound.stop()


func is_wall_sliding(direction: float) -> bool:
	return not is_on_floor() and is_on_wall() \
		and direction * get_wall_normal().x < -0.5 \
		and wall_slide_detector.has_overlapping_bodies()


func _sync_wall_slide_sound(wall_sliding: bool) -> void:
	if wall_sliding:
		if not wall_slide_sound.playing:
			wall_slide_sound.play()
	else:
		wall_slide_sound.stop()


## Điều khiển ngang dùng chung cho trạng thái di chuyển và jump attack.
func update_horizontal_movement(delta: float) -> float:
	var direction := Input.get_axis("move_left", "move_right")

	if direction > 0:
		animated_sprite.flip_h = false
	elif direction < 0:
		animated_sprite.flip_h = true

	if direction:
		velocity.x = direction * SPEED
		_preserving_transform_momentum = false
	elif _preserving_transform_momentum:
		velocity.x = move_toward(velocity.x, 0.0, TRANSFORM_MOMENTUM_DECELERATION * delta)
		if is_zero_approx(velocity.x):
			_preserving_transform_momentum = false
	else:
		velocity.x = move_toward(velocity.x, 0, SPEED)

	return direction


func set_controlled(value: bool, preserve_momentum := false) -> void:
	is_controlled = value
	if value:
		_preserving_transform_momentum = preserve_momentum
		add_to_group(&"player")
		return

	_preserving_transform_momentum = false
	remove_from_group(&"player")
	running_sound.stop()
	slide_sound.stop()
	wall_slide_sound.stop()
	attack_sound.stop()
	if is_sliding:
		stop_slide()
	is_attacking = false
	clear_attack_hitbox()
	velocity.x = 0.0
	animated_sprite.play("idle")


# Đòn trên không được phép cắt ngang đòn đang chạy sau khi đòn đó đã kịp vung ra.
# Khi đứng trên sàn, phải chờ animation hiện tại kết thúc.
func can_start_attack() -> bool:
	if not is_attacking:
		return true
	if is_on_floor():
		return false
	return attack_active_steps >= ATTACK_ACTIVE_STEPS


func start_attack(anim: String) -> void:
	match anim:
		"attack":
			ground_attack_combo_step += 1
			ground_attack_next_anim = "attack2"
			ground_attack_combo_deadline_msec = 0
		"attack2":
			ground_attack_combo_step += 1
			ground_attack_next_anim = "attack"
			ground_attack_combo_deadline_msec = 0
		_:
			# Attack3 hoàn tất combo; các đòn trên không và slide cũng ngắt chuỗi.
			reset_ground_attack_combo()

	is_attacking = true
	attack_active_steps = 0
	grant_attack_invulnerability()
	attack_sound.pitch_scale = ATTACK3_SOUND_PITCH if anim == "attack3" else 1.0
	attack_sound.play(ATTACK_SOUND_OFFSET)
	animated_sprite.play(anim)
	# play() không tua lại animation đang chạy, nên phải tự đưa về frame lấy đà
	# thì đòn nối mới hiện đủ động tác.
	animated_sprite.set_frame_and_progress(0, 0.0)

	hit_enemies.clear()
	# Tắt vùng chém của đòn trước, kể cả khi đòn mới dùng lại đúng shape đó, để
	# không gây sát thương ngay ở frame lấy đà.
	disable_attack_shapes()
	attack_shape = get_attack_shape(anim)

	# Lật vùng sát thương theo hướng nhân vật đang quay. Phải đặt trước khi bật
	# shape, vì physics server chỉ đọc transform mới ở bước kế tiếp.
	var facing := -1.0 if animated_sprite.flip_h else 1.0
	attack_shape.position.x = absf(attack_shape.position.x) * facing


# Chọn vùng sát thương tương ứng với animation đang chém.
func get_attack_shape(anim: String) -> CollisionShape2D:
	match anim:
		"attack2":
			return attack_shape_low
		"slide_attack":
			return attack_shape_slide
		JUMP_ATTACK_ANIM:
			return attack_shape_jump
		SPIN_ATTACK_ANIM:
			return attack_shape_spin
		_:
			return attack_shape_high


func update_ground_attack_combo() -> void:
	if ground_attack_combo_step == 0:
		return

	var combo_expired := ground_attack_combo_deadline_msec > 0 \
		and Time.get_ticks_msec() >= ground_attack_combo_deadline_msec
	var moved_before_next_attack := not is_attacking and (
		Input.is_action_pressed("move_left")
		or Input.is_action_pressed("move_right")
		or Input.is_action_just_pressed("jump")
		or Input.is_action_just_pressed("slide")
	)
	if combo_expired or moved_before_next_attack:
		reset_ground_attack_combo()


func reset_ground_attack_combo() -> void:
	ground_attack_combo_step = 0
	ground_attack_next_anim = ""
	ground_attack_combo_deadline_msec = 0


## Đòn chém trên không. Mở rương kỹ năng ở level 3 thì đổi sang cú lộn vòng:
## animation jump_attack2 và vùng sát thương SpinShape rộng hơn hẳn.
func get_jump_attack_anim() -> String:
	if GameState.has_skill(Skills.SPIN_JUMP_ATTACK):
		return SPIN_ATTACK_ANIM

	return JUMP_ATTACK_ANIM


## Bắt đầu đòn trên không cho cả trạng thái nhảy thường lẫn air slide.
func try_start_jump_attack() -> bool:
	var jump_anim := get_jump_attack_anim()
	if jump_anim != SPIN_ATTACK_ANIM:
		start_attack(jump_anim)
		return true
	elif not spin_attack_used:
		# Cú lộn vòng chỉ được một lần mỗi lần rời mặt đất, không bấm
		# liên tiếp giữa không trung được nữa.
		spin_attack_used = true
		start_attack(jump_anim)
		return true

	return false

## Nhảy tường chỉ dùng được sau khi mở rương kỹ năng ở level 4.
func can_wall_jump() -> bool:
	return not wall_jump_used and is_on_wall() and not is_on_floor() \
		and GameState.has_skill(Skills.WALL_DOUBLE_JUMP)


func start_wall_jump() -> void:
	wall_jump_used = true
	velocity.y = WALL_JUMP_VELOCITY

	# Quay mặt ra khỏi tường. Không hất ngang: velocity.x luôn bị đoạn xử lý
	# direction bên dưới ghi đè lại ngay trong cùng frame nên người chơi giữ
	# trọn quyền điều khiển hướng bay.
	var wall_normal := get_wall_normal()
	if not is_zero_approx(wall_normal.x):
		animated_sprite.flip_h = wall_normal.x < 0.0
		spawn_wall_dust(wall_normal)

	animated_sprite.play("jump_up")


## Đám bụi bật ra khỏi mặt tường ngay lúc đạp tường nhảy tiếp.
func spawn_wall_dust(wall_normal: Vector2) -> void:
	# wall_side = +1 khi tường nằm bên phải nhân vật.
	var wall_side := -signf(wall_normal.x)
	var dust: AnimatedSprite2D = dust_scene.instantiate()
	# Luồng bụi thổi ngược ra xa mặt tường.
	dust.flip_h = wall_side > 0.0
	get_parent().add_child(dust)
	dust.global_position = global_position + Vector2(
		wall_side * (WALL_DUST_REACH - DUST_HALF_SIZE),
		WALL_DUST_HEIGHT - DUST_HALF_SIZE
	)


func start_slide() -> void:
	reset_ground_attack_combo()
	wall_slide_sound.stop()
	_preserving_transform_momentum = false
	var started_in_air := not is_on_floor()
	if started_in_air:
		air_slide_used = true
	is_sliding = true
	slide_time_left = SLIDE_DURATION
	slide_direction = -1.0 if animated_sprite.flip_h else 1.0
	velocity = Vector2(slide_direction * SLIDE_SPEED, 0.0)
	running_sound.stop()
	slide_sound.play()
	set_slide_collision(true)
	set_air_slide_sprite_offset(started_in_air)
	animated_sprite.play("slide")
	if not started_in_air:
		spawn_landing_dust()


func stop_slide(keep_horizontal_velocity := false) -> void:
	is_sliding = false
	slide_time_left = 0.0
	if not keep_horizontal_velocity:
		velocity.x = 0.0
	set_slide_collision(false)
	set_air_slide_sprite_offset(false)
	# Không ghi đè slide_attack nếu người chơi hủy slide giữa lúc đang chém.
	if not is_attacking:
		animated_sprite.play("idle")


func is_jump_attack() -> bool:
	return animated_sprite.animation == JUMP_ATTACK_ANIM \
		or animated_sprite.animation == SPIN_ATTACK_ANIM


func set_slide_collision(enabled: bool) -> void:
	var capsule := body_collision.shape as CapsuleShape2D
	if not capsule:
		return

	if enabled:
		capsule.height = SLIDE_COLLISION_HEIGHT
		# Dịch tâm xuống một nửa phần chiều cao bị cắt để đáy capsule giữ nguyên.
		body_collision.position.y = normal_collision_position.y + \
			(normal_collision_height - SLIDE_COLLISION_HEIGHT) * 0.5
	else:
		capsule.height = normal_collision_height
		body_collision.position = normal_collision_position


func set_air_slide_sprite_offset(enabled: bool) -> void:
	animated_sprite.position = normal_sprite_position
	if enabled:
		# Khung slide 96px đặt phần đầu thấp hơn khung jump 64px khoảng 12px.
		animated_sprite.position.y += AIR_SLIDE_SPRITE_OFFSET_Y


func update_attack_hitbox() -> void:
	if attack_shape == null:
		return

	# Attack3 có ba khung lấy đà; chỉ hai khung vung kiếm cuối mới gây sát thương.
	var first_active_frame := ATTACK3_ACTIVE_FRAME if animated_sprite.animation == "attack3" else 1
	if animated_sprite.frame < first_active_frame:
		return

	attack_shape.disabled = false
	attack_active_steps += 1

	# Quét trực tiếp hình chém trong physics step để bắt cả StaticBody2D như
	# decor crystal ngay từ lúc shape được bật, không phụ thuộc danh sách overlap
	# Area2D vừa cập nhật hay chưa.
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = attack_shape.shape
	query.transform = attack_shape.global_transform
	query.collision_mask = attack_hitbox.collision_mask
	query.collide_with_bodies = true
	query.collide_with_areas = false
	query.exclude = [get_rid()]
	for result in get_world_2d().direct_space_state.intersect_shape(query, 32):
		hit_enemy(result["collider"])

	# Mũi tên của bẫy là Area2D thay vì PhysicsBody2D, nên dò riêng các vùng
	# projectile có thể bị chém để Asura phá được tên đang bay tới.
	for area in attack_hitbox.get_overlapping_areas():
		if not area.is_in_group(&"slashable_projectile"):
			continue
		if area.has_method("hit_by_attack"):
			var facing := -1.0 if animated_sprite.flip_h else 1.0
			area.hit_by_attack(Vector2(facing, -0.25).normalized())


func hit_enemy(body: Node) -> void:
	if body in hit_enemies:
		return
	# Xích chặn đường (AsuraChainBarrier) chỉ Asura chém đứt được. Hiệu ứng chém
	# đặt ở đúng mắt xích trúng đòn thay vì gốc node trên trần.
	if body.is_in_group(&"asura_cuttable") and body.has_method("cut_by_asura"):
		hit_enemies.append(body)
		var facing := -1.0 if animated_sprite.flip_h else 1.0
		var cut_point: Vector2 = body.cut_by_asura(global_position, facing)
		spawn_hit_effect_at(cut_point)
		return
	# Vật bọc sắt (hộp sắt) chém không vỡ: tự toé lửa, kêu "keng" và rung ở
	# đúng mặt bị chém, nên không dùng hiệu ứng chém thường.
	if body.is_in_group(&"armored") and body.has_method("deflect_hit"):
		hit_enemies.append(body)
		# Lấy hoành độ của Asura và tung độ của nhát chém: tia lửa toé ở mặt hộp
		# phía Asura đứng, đúng tầm cao lưỡi kiếm (chém từ trên xuống thì toé
		# trên nóc).
		var swing_y := attack_shape.global_position.y if attack_shape else global_position.y
		var hit_from := Vector2(global_position.x, swing_y)
		body.deflect_hit(hit_from)
		return
	# Vật phá được (hộp gỗ) cũng ăn đòn chém, nhưng không phải quái nên không die().
	if body.is_in_group("breakable"):
		hit_enemies.append(body)
		spawn_hit_effect(body)
		body.break_apart()
		return
	if not body.is_in_group("enemy"):
		return

	hit_enemies.append(body)
	spawn_hit_effect(body)
	if body.has_method("take_damage"):
		body.take_damage(get_current_attack_damage())
	elif body.has_method("die"):
		body.die()


## Đòn gây sát thương lớn (từ ATTACK3_DAMAGE trở lên) dùng hiệu ứng hit2.
func is_heavy_hit() -> bool:
	return get_current_attack_damage() >= ATTACK3_DAMAGE


func get_current_attack_damage() -> int:
	return ATTACK3_DAMAGE if animated_sprite.animation == "attack3" else ATTACK_DAMAGE


func spawn_hit_effect(body: Node2D) -> void:
	spawn_hit_effect_at(body.global_position)


func spawn_hit_effect_at(at: Vector2) -> void:
	# Gắn vào cha của nhân vật chứ không vào mục tiêu: quái và hộp bị queue_free
	# ngay sau đòn chém, hiệu ứng làm con của chúng sẽ biến mất giữa chừng.
	var heavy := is_heavy_hit()
	var scene: PackedScene = heavy_hit_effect_scene if heavy else hit_effect_scene
	var effect: AnimatedSprite2D = scene.instantiate()
	# Vệt chém của hit2 vẽ cho đòn vung sang phải; quay trái thì lật lại.
	if heavy:
		effect.flip_h = animated_sprite.flip_h
	get_parent().add_child(effect)
	effect.global_position = at


func disable_attack_shapes() -> void:
	# set_deferred vì hàm có thể được gọi từ trong callback va chạm (die)
	for shape in [
		attack_shape_high,
		attack_shape_low,
		attack_shape_slide,
		attack_shape_jump,
		attack_shape_spin,
	]:
		shape.set_deferred("disabled", true)


func clear_attack_hitbox() -> void:
	attack_shape = null
	hit_enemies.clear()
	disable_attack_shapes()


func spawn_landing_dust() -> void:
	# Một đám bụi toả ngược hướng nhân vật đang quay và đặt lệch về phía sau
	# lưng. Sprite bụi 32x32 vẽ sát đáy ô nên tâm phải nằm cao hơn chân nhân vật
	# đúng nửa ô (16px) thì đáy mới chạm đất.
	var facing := -1 if animated_sprite.flip_h else 1
	var dust: AnimatedSprite2D = dust_scene.instantiate()
	dust.flip_h = not animated_sprite.flip_h
	get_parent().add_child(dust)
	dust.global_position = global_position + Vector2(-facing * 10, 16)


## Chỉ đòn đánh đầu tiên sau mỗi chu kỳ cooldown mới được cấp khung bất tử.
func grant_attack_invulnerability() -> void:
	var now := Time.get_ticks_msec()
	if now < attack_invulnerable_ready_msec:
		return

	attack_invulnerable_until_msec = now + int(ATTACK_INVULNERABLE_DURATION * 1000.0)
	attack_invulnerable_ready_msec = now + int(ATTACK_INVULNERABLE_COOLDOWN * 1000.0)


## Đang trong khung bất tử đầu đòn đánh thì hazard bỏ qua sát thương.
func is_invulnerable() -> bool:
	if is_hit_invulnerable():
		return true
	return not is_dead and not is_hurt \
		and Time.get_ticks_msec() < attack_invulnerable_until_msec


# Player trúng đòn (slime, bẫy...): khoá điều khiển và giữ animation "hust"
# một nhịp ngắn trước khi hazard xử lý tiếp (thường là game over).
func take_hit() -> void:
	if is_dead or is_hurt or is_hit_invulnerable():
		return

	attack_invulnerable_until_msec = 0
	reset_ground_attack_combo()
	is_hurt = true
	is_attacking = false
	is_sliding = false
	set_slide_collision(false)
	set_air_slide_sprite_offset(false)
	clear_attack_hitbox()
	running_sound.stop()
	wall_slide_sound.stop()
	movement_locked = true
	velocity = Vector2.ZERO

	if animated_sprite.sprite_frames.has_animation("hust"):
		animated_sprite.play("hust")

	await get_tree().create_timer(HURT_DURATION).timeout


## Còn máu sau khi trúng đòn (GameState gọi): điều khiển lại được, bất tử
## `invulnerable_time` giây và nhấp nháy để người chơi biết.
func recover_from_hit(invulnerable_time: float) -> void:
	if is_dead:
		return
	hit_invulnerable_until_msec = Time.get_ticks_msec() + int(invulnerable_time * 1000.0)
	is_hurt = false
	movement_locked = false
	var facing := -1.0 if animated_sprite.flip_h else 1.0
	velocity = Vector2(-facing * 120.0, -220.0)
	animated_sprite.play("idle")
	if _hit_blink_tween:
		_hit_blink_tween.kill()
	var blinks := maxi(int(invulnerable_time / 0.12), 1)
	_hit_blink_tween = create_tween().set_loops(blinks)
	_hit_blink_tween.tween_property(animated_sprite, "modulate:a", 0.25, 0.06)
	_hit_blink_tween.tween_property(animated_sprite, "modulate:a", 1.0, 0.06)
	_hit_blink_tween.finished.connect(func() -> void: animated_sprite.modulate.a = 1.0)


func is_hit_invulnerable() -> bool:
	return not is_dead and Time.get_ticks_msec() < hit_invulnerable_until_msec


func die() -> void:
	if is_dead:
		return

	is_dead = true
	_detach_camera_for_game_over()
	is_attacking = false
	is_sliding = false
	set_slide_collision(false)
	set_air_slide_sprite_offset(false)
	clear_attack_hitbox()
	running_sound.stop()
	wall_slide_sound.stop()
	velocity = Vector2(0.0, DEATH_JUMP_VELOCITY)
	collision_layer = 0
	collision_mask = 0

	var collision_shape := get_node_or_null("CollisionShape2D") as CollisionShape2D
	if collision_shape:
		collision_shape.set_deferred("disabled", true)

	if animated_sprite.sprite_frames.has_animation("death"):
		animated_sprite.play("death")
	else:
		animated_sprite.play("jump_up")


func _detach_camera_for_game_over() -> void:
	var camera := get_node_or_null("Camera2D") as Camera2D
	var current_scene := get_tree().current_scene
	if not camera or not current_scene:
		return

	# Camera không tiếp tục rơi theo player sau khi chết. Tách nó khỏi player,
	# rồi chỉ hạ nhẹ một đoạn để giữ chuyển động game-over vừa đủ.
	camera.reparent(current_scene, true)
	camera.position_smoothing_enabled = false
	var target_y := camera.global_position.y + GAME_OVER_CAMERA_DROP
	var camera_tween := camera.create_tween()
	camera_tween.set_trans(Tween.TRANS_SINE)
	camera_tween.set_ease(Tween.EASE_OUT)
	camera_tween.tween_property(
		camera,
		"global_position:y",
		target_y,
		GAME_OVER_CAMERA_DROP_DURATION
	)


func lock_movement() -> void:
	reset_ground_attack_combo()
	movement_locked = true
	wall_slide_sound.stop()
	is_sliding = false
	set_slide_collision(false)
	set_air_slide_sprite_offset(false)
	velocity = Vector2.ZERO


func _on_animated_sprite_2d_animation_finished():
	if animated_sprite.animation in ATTACK_ANIMATIONS:
		if animated_sprite.animation == "attack" or animated_sprite.animation == "attack2":
			ground_attack_combo_deadline_msec = Time.get_ticks_msec() \
				+ int(GROUND_ATTACK_COMBO_WINDOW * 1000.0)
		var finished_slide_attack := animated_sprite.animation == "slide_attack"
		is_attacking = false
		clear_attack_hitbox()
		if finished_slide_attack:
			stop_slide()
		else:
			animated_sprite.play("idle")
