extends CharacterBody2D
class_name KingSlime
## Boss King Slime (level 10). Gốc node đặt ở giữa đáy (chân) boss, trên mặt sàn.
##
## Ngủ (mắt nhắm) cho tới khi KingSlimeArena gọi start_fight(). Sau đó luân
## phiên 4 đòn, đòn nào cũng có nhịp báo trước (rung người / bóng đổ):
##   - Hop: nhảy liên tiếp đè về phía người chơi.
##   - Royal Slam: bật cao bám theo người chơi, dậm xuống tạo sóng chấn động
##     chạy dọc sàn hai phía, phải nhảy qua.
##   - King's Slime Burst: phun một quạt giọt slime bay vòng cung (chém vỡ được).
##   - Slime Drop: gọi slime nhỏ rơi từ trần xuống chỗ có bóng đổ.
## Còn nửa máu thì sang phase 2: nhanh hơn, nhảy nhiều hơn, sóng/đạn dày hơn.

signal defeated
signal health_changed(current: int, maximum: int)

const SHEET_FRAME_SIZE := Vector2(180, 160)
## Tên animation -> [hàng trong sheet, số khung, fps, lặp].
const ANIMS := {
	&"idle": [0, 4, 6.0, true],
	&"prepare": [1, 3, 12.0, false],
	&"jump": [2, 2, 8.0, true],
	&"land": [3, 3, 14.0, false],
	&"sleep": [4, 2, 1.5, true],
	&"hurt": [4, 2, 14.0, false],
	&"death": [5, 7, 6.0, false],
}
const HALF_WIDTH := 66.0
const BULLET_SCENE := preload("res://nodes/enemies/king_slime_bullet.tscn")
const SHOCKWAVE_SCENE := preload("res://nodes/enemies/king_slime_shockwave.tscn")
const MINION_SCENE := preload("res://nodes/enemies/slime.tscn")
const HUD_FONT := preload("res://assets/fonts/PixelOperator8-Bold.ttf")
const SHEET_TEXTURE := preload("res://assets/sprites/enemies/king-slime.png")

const JUMP_SOUND := preload("res://assets/sounds/jump.wav")
const LAND_SOUND := preload("res://assets/sounds/boulder_drop.ogg")
const SLAM_SOUND := preload("res://assets/sounds/explosion.wav")
const ROAR_SOUND := preload("res://assets/sounds/devi_slime_attack.wav")
const SPIT_SOUND := preload("res://assets/sounds/spitter_slime_fire.wav")
const DEFEAT_SOUND := preload("res://assets/sounds/freesound_community-poof-80161.mp3")

const HIT_FLASH_COUNT := 2
const HIT_FLASH_ON := 0.05
const HIT_FLASH_OFF := 0.04
const PHASE2_TINT := Color(1.3, 0.7, 0.95)

@export_range(1, 1000, 1) var max_health := 200
## Mép trong tường trái/phải của phòng boss (toạ độ x toàn cục).
@export var arena_left := 5152.0
@export var arena_right := 6048.0
## Mép dưới trần phòng boss (toạ độ y toàn cục): slime nhỏ rơi từ đây.
@export var ceiling_y := 768.0
@export_range(0, 8, 1) var max_minions := 4

var current_health := 0
var phase := 1
var is_dead := false
var is_fighting := false

var _floor_y := 0.0
var _anim: StringName = &""
var _anim_frame := 0
var _anim_time := 0.0
var _anim_done := false
var _sprite_base_position := Vector2.ZERO
var _sprite_shake_left := 0.0
var _sprite_shake_strength := 0.0
var _hit_flash_generation := 0
var _last_attack: StringName = &""
var _minions: Array[Node2D] = []
var _markers: Array[Node2D] = []
var _move_tween: Tween

var _hud_layer: CanvasLayer
var _hud_root: Control
var _hp_bar: ProgressBar
var _hp_trail: ProgressBar
var _hp_fill: StyleBoxFlat

@onready var sprite: Sprite2D = $Sprite2D
@onready var collision_shape: CollisionShape2D = $CollisionShape2D
@onready var killzone: Area2D = $Killzone
@onready var glow: PointLight2D = $Glow


func _ready() -> void:
	current_health = max_health
	_floor_y = global_position.y
	_sprite_base_position = sprite.position
	if sprite.material:
		sprite.material = sprite.material.duplicate()
	_play(&"sleep")
	_build_hud()


func _process(delta: float) -> void:
	_advance_animation(delta)
	if _sprite_shake_left > 0.0:
		_sprite_shake_left -= delta
		sprite.position = _sprite_base_position + Vector2(
			randf_range(-1.0, 1.0) * _sprite_shake_strength, 0.0
		).round()
		if _sprite_shake_left <= 0.0:
			sprite.position = _sprite_base_position
	if not is_dead:
		glow.energy = 0.9 + 0.15 * sin(Time.get_ticks_msec() * 0.004)


# --------------------------------------------------------------------------
# Animation thủ công trên Sprite2D (sheet 7 cột x 6 hàng).

func _play(anim: StringName, restart := true) -> void:
	if _anim == anim and not restart:
		return
	_anim = anim
	_anim_frame = 0
	_anim_time = 0.0
	_anim_done = false
	_apply_frame()


func _advance_animation(delta: float) -> void:
	if _anim_done or not ANIMS.has(_anim):
		return
	var data: Array = ANIMS[_anim]
	_anim_time += delta
	var frame_duration := 1.0 / float(data[2])
	while _anim_time >= frame_duration:
		_anim_time -= frame_duration
		_anim_frame += 1
		if _anim_frame >= int(data[1]):
			if data[3]:
				_anim_frame = 0
			else:
				_anim_frame = int(data[1]) - 1
				_anim_done = true
				break
	_apply_frame()


func _apply_frame() -> void:
	var data: Array = ANIMS[_anim]
	sprite.frame = int(data[0]) * sprite.hframes + _anim_frame


func _wait_anim() -> void:
	while not _anim_done and not is_dead:
		await get_tree().process_frame


# --------------------------------------------------------------------------
# Trận đấu.

func start_fight() -> void:
	if is_fighting or is_dead:
		return
	is_fighting = true
	_fight_loop()


func _fight_loop() -> void:
	# Mở mắt, gầm lên, thanh máu hiện ra.
	_play(&"prepare")
	_shake_sprite(0.9, 2.0)
	_play_sound(ROAR_SOUND, 0.55, 2.0)
	_shake_camera(5.0, 0.6)
	_show_hud()
	await _wait(1.1)
	if is_dead:
		return
	_play(&"idle")
	await _wait(0.4)

	while not is_dead:
		var attack := _choose_attack()
		_last_attack = attack
		match attack:
			&"hop":
				await _attack_hop()
			&"slam":
				await _attack_slam()
			&"burst":
				await _attack_burst()
			&"drop":
				await _attack_drop()
		if is_dead:
			return
		_play(&"idle")
		await _wait(0.85 if phase == 1 else 0.5)


func _choose_attack() -> StringName:
	if _last_attack == &"":
		return &"hop"
	var options := {&"hop": 3, &"burst": 2, &"slam": 2}
	if _alive_minion_count() < max_minions:
		options[&"drop"] = 1 if phase == 1 else 2
	# Không lặp lại đòn lớn hai lần liền.
	if _last_attack != &"hop":
		options.erase(_last_attack)
	var total := 0
	for weight in options.values():
		total += weight
	var roll := randi() % total
	for key in options:
		roll -= options[key]
		if roll < 0:
			return key
	return &"hop"


func _attack_hop() -> void:
	var hops := 2 if phase == 1 else 3
	for i in hops:
		_play(&"prepare")
		_shake_sprite(0.25, 1.0)
		await _wait(0.42 if phase == 1 else 0.3)
		if is_dead:
			return
		var target_x := _clamp_x(_player_x())
		target_x = clampf(target_x, global_position.x - 280.0, global_position.x + 280.0)
		_play(&"jump")
		_play_sound(JUMP_SOUND, 0.55, -2.0)
		await _jump_arc(target_x, 125.0, 0.62 if phase == 1 else 0.52)
		if is_dead:
			return
		_land(3.0, false)
		await _wait(0.32 if phase == 1 else 0.22)
		if is_dead:
			return


func _attack_slam() -> void:
	_play(&"prepare")
	_shake_sprite(0.7, 2.0)
	_play_sound(ROAR_SOUND, 0.7, -2.0)
	await _wait(0.7 if phase == 1 else 0.5)
	if is_dead:
		return

	# Bật lên cao trên đầu người chơi.
	_play(&"jump")
	_play_sound(JUMP_SOUND, 0.45, 0.0)
	var rise_x := _clamp_x(_player_x())
	var peak := Vector2(lerpf(global_position.x, rise_x, 0.7), _floor_y - 250.0)
	_move_tween = create_tween()
	_move_tween.tween_property(self, "global_position", peak, 0.45) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	await _move_tween.finished
	if is_dead:
		return

	# Lơ lửng bám theo người chơi, khoá vị trí ngay trước khi dậm.
	var marker := _spawn_marker(global_position.x, 70.0)
	var hang := 0.6 if phase == 1 else 0.45
	var t := 0.0
	while t < hang:
		await get_tree().physics_frame
		if is_dead:
			return
		if get_tree().paused:
			continue
		var dt := get_physics_process_delta_time()
		t += dt
		if t < hang - 0.18:
			global_position.x = move_toward(global_position.x, _clamp_x(_player_x()), 230.0 * dt)
		marker.global_position.x = global_position.x

	_move_tween = create_tween()
	_move_tween.tween_property(self, "global_position:y", _floor_y, 0.2) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	await _move_tween.finished
	_free_marker(marker)
	if is_dead:
		return
	_land(8.0, true)
	_spawn_shockwaves()
	if phase == 2:
		await _wait(0.55)
		if is_dead:
			return
		_play(&"land")
		_shake_camera(4.0, 0.25)
		_play_sound(LAND_SOUND, 0.8, -2.0)
		_spawn_shockwaves()
	await _wait(0.7)


func _attack_burst() -> void:
	_play(&"prepare")
	_shake_sprite(0.5, 1.5)
	await _wait(0.55 if phase == 1 else 0.4)
	if is_dead:
		return
	var volleys := 1 if phase == 1 else 2
	for v in volleys:
		var count := 7 if v == 0 else 6
		for i in count:
			var u := (float(i) + (0.5 if v == 1 else 0.0)) / float(count - 1 + (1 if v == 1 else 0))
			var angle := deg_to_rad(lerpf(-160.0, -20.0, u))
			var speed := randf_range(300.0, 380.0)
			_spawn_bullet(Vector2.RIGHT.rotated(angle) * speed)
		_play_sound(SPIT_SOUND, 0.75, 0.0)
		_squash_pulse()
		_play(&"prepare")
		_anim_frame = 2
		_apply_frame()
		await _wait(0.5)
		if is_dead:
			return
	await _wait(0.3)


func _attack_drop() -> void:
	_play(&"prepare")
	_shake_sprite(0.5, 1.5)
	_play_sound(ROAR_SOUND, 0.9, -3.0)
	await _wait(0.45)
	if is_dead:
		return
	_play(&"land")
	_shake_camera(4.0, 0.3)
	_play_sound(LAND_SOUND, 0.7, -2.0)

	var count := mini(2 if phase == 1 else 3, max_minions - _alive_minion_count())
	var xs: Array[float] = []
	var player_x := _player_x()
	for i in count:
		var x := 0.0
		for attempt in 12:
			if i == 0:
				x = player_x + randf_range(-50.0, 50.0)
			else:
				x = randf_range(arena_left + 40.0, arena_right - 40.0)
			x = clampf(x, arena_left + 30.0, arena_right - 30.0)
			var ok := absf(x - global_position.x) > HALF_WIDTH + 20.0
			for other in xs:
				if absf(other - x) < 90.0:
					ok = false
			if ok:
				break
		xs.append(x)

	var markers: Array[Node2D] = []
	for x in xs:
		markers.append(_spawn_marker(x, 18.0))
	await _wait(0.9)
	for m in markers:
		_free_marker(m)
	if is_dead:
		return
	for x in xs:
		_spawn_minion(x)
	await _wait(0.5)


# --------------------------------------------------------------------------
# Di chuyển và hiệu ứng.

func _jump_arc(target_x: float, height: float, duration: float) -> void:
	var start_x := global_position.x
	_move_tween = create_tween()
	_move_tween.tween_method(func(t: float) -> void:
		global_position = Vector2(
			lerpf(start_x, target_x, t), _floor_y - 4.0 * height * t * (1.0 - t)
		), 0.0, 1.0, duration)
	await _move_tween.finished


func _land(shake: float, heavy: bool) -> void:
	global_position.y = _floor_y
	_play(&"land")
	_shake_camera(shake, 0.35 if heavy else 0.2)
	if heavy:
		_play_sound(SLAM_SOUND, 0.7, 0.0)
	_play_sound(LAND_SOUND, 1.0 if heavy else 1.25, -2.0 if heavy else -5.0)


func _spawn_shockwaves() -> void:
	for dir in [-1, 1]:
		var wave := SHOCKWAVE_SCENE.instantiate()
		wave.direction = dir
		wave.speed = 280.0 if phase == 1 else 330.0
		wave.min_x = arena_left + 12.0
		wave.max_x = arena_right - 12.0
		get_parent().add_child(wave)
		wave.global_position = Vector2(global_position.x + dir * (HALF_WIDTH - 10.0), _floor_y)


func _spawn_bullet(initial_velocity: Vector2) -> void:
	var bullet := BULLET_SCENE.instantiate()
	get_parent().add_child(bullet)
	bullet.launch(global_position + Vector2(0.0, -70.0), initial_velocity)


func _spawn_minion(x: float) -> void:
	var minion := MINION_SCENE.instantiate() as Node2D
	get_parent().add_child(minion)
	minion.global_position = Vector2(x, ceiling_y + 24.0)
	minion.set("direction", 1 if randf() < 0.5 else -1)
	_minions.append(minion)


func _alive_minion_count() -> int:
	var alive: Array[Node2D] = []
	for m in _minions:
		if is_instance_valid(m) and not m.get("is_dead"):
			alive.append(m)
	_minions = alive
	return _minions.size()


func _spawn_marker(x: float, radius: float) -> Node2D:
	# Bóng đổ elip nhấp nháy trên sàn: báo chỗ boss / slime nhỏ sắp rơi xuống.
	var marker := Node2D.new()
	marker.z_index = 4
	marker.draw.connect(func() -> void:
		marker.draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.22))
		marker.draw_circle(Vector2.ZERO, radius, Color(0.02, 0.0, 0.08, 0.55))
		marker.draw_circle(Vector2.ZERO, radius * 0.6, Color(0.35, 0.6, 1.0, 0.35)))
	get_parent().add_child(marker)
	marker.global_position = Vector2(x, _floor_y - 1.0)
	marker.scale = Vector2(0.3, 0.3)
	var tween := marker.create_tween()
	tween.tween_property(marker, "scale", Vector2.ONE, 0.3)
	tween.tween_property(marker, "modulate:a", 0.55, 0.15)
	tween.tween_property(marker, "modulate:a", 1.0, 0.15)
	tween.set_loops(0)
	_markers.append(marker)
	return marker


func _free_marker(marker: Node2D) -> void:
	_markers.erase(marker)
	if is_instance_valid(marker):
		marker.queue_free()


func _squash_pulse() -> void:
	var tween := create_tween()
	tween.tween_property(sprite, "scale", Vector2(1.08, 0.9), 0.06)
	tween.tween_property(sprite, "scale", Vector2.ONE, 0.12)


func _shake_sprite(duration: float, strength: float) -> void:
	_sprite_shake_left = duration
	_sprite_shake_strength = strength


func _shake_camera(strength: float, duration: float) -> void:
	var camera := get_viewport().get_camera_2d()
	if camera == null:
		return
	var tween := camera.create_tween()
	var steps := maxi(2, int(duration / 0.04))
	for i in steps:
		var falloff := 1.0 - float(i) / float(steps)
		var offset := Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * strength * falloff
		tween.tween_property(camera, "offset", offset, 0.04)
	tween.tween_property(camera, "offset", Vector2.ZERO, 0.04)


func _play_sound(stream: AudioStream, pitch := 1.0, volume_db := 0.0, from := 0.0) -> void:
	var scene := get_tree().current_scene
	if scene == null:
		return
	var player := AudioStreamPlayer2D.new()
	player.stream = stream
	player.bus = &"SFX"
	player.pitch_scale = pitch
	player.volume_db = volume_db
	player.max_distance = 1400.0
	scene.add_child(player)
	player.global_position = global_position
	player.finished.connect(player.queue_free)
	player.play(from)


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, false).timeout


func _player_x() -> float:
	var player := get_tree().get_first_node_in_group(&"player") as Node2D
	return player.global_position.x if player != null else global_position.x


func _clamp_x(x: float) -> float:
	return clampf(x, arena_left + HALF_WIDTH, arena_right - HALF_WIDTH)


# --------------------------------------------------------------------------
# Nhận sát thương / chết.

func take_damage(amount: int = 1) -> void:
	if is_dead or not is_fighting or amount <= 0:
		return
	current_health = maxi(current_health - amount, 0)
	health_changed.emit(current_health, max_health)
	_update_hud()
	if current_health == 0:
		die()
		return
	_play_hit_flash()
	if phase == 1 and current_health <= max_health / 2:
		_enter_phase_two()


func _enter_phase_two() -> void:
	phase = 2
	sprite.self_modulate = PHASE2_TINT
	glow.color = Color(0.75, 0.45, 1.0)
	if _hp_fill:
		_hp_fill.bg_color = Color(0.78, 0.12, 0.42)
	_shake_sprite(0.5, 2.0)
	_play_sound(ROAR_SOUND, 0.5, 0.0)
	_shake_camera(4.0, 0.4)


func die() -> void:
	if is_dead:
		return
	is_dead = true
	is_fighting = false
	remove_from_group(&"enemy")
	if _move_tween and _move_tween.is_valid():
		_move_tween.kill()
	collision_shape.set_deferred("disabled", true)
	killzone.set_deferred("monitoring", false)
	for marker in _markers.duplicate():
		_free_marker(marker)
	for minion in _minions:
		if is_instance_valid(minion) and minion.has_method("die"):
			minion.die()
	_minions.clear()
	# Sóng chấn động còn đang chạy tan luôn.
	for node in get_parent().get_children():
		if node.has_method("dissipate"):
			node.dissipate()

	_sprite_shake_left = 0.0
	sprite.position = _sprite_base_position
	sprite.scale = Vector2.ONE
	_play_sound(SLAM_SOUND, 0.6, 0.0)
	_play_sound(DEFEAT_SOUND, 0.7, 2.0, 0.5)
	_shake_camera(7.0, 0.7)

	# Rơi về sàn nếu đang lơ lửng.
	if global_position.y < _floor_y - 1.0:
		var fall := create_tween()
		fall.tween_property(self, "global_position:y", _floor_y, 0.25) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		await fall.finished
	await _play_hit_flash()
	_play(&"death")
	await _wait_anim_any()
	var glow_tween := create_tween()
	glow_tween.tween_property(glow, "energy", 0.0, 0.8)
	_hide_hud()
	defeated.emit()


func _wait_anim_any() -> void:
	while not _anim_done:
		await get_tree().process_frame


func _play_hit_flash() -> void:
	if not sprite.material is ShaderMaterial:
		return
	var mat := sprite.material as ShaderMaterial
	_hit_flash_generation += 1
	var generation := _hit_flash_generation
	for i in HIT_FLASH_COUNT:
		if generation != _hit_flash_generation:
			return
		mat.set_shader_parameter("flash_amount", 1.0)
		await get_tree().create_timer(HIT_FLASH_ON, false).timeout
		if generation != _hit_flash_generation:
			return
		mat.set_shader_parameter("flash_amount", 0.0)
		await get_tree().create_timer(HIT_FLASH_OFF, false).timeout


# --------------------------------------------------------------------------
# Thanh máu boss ở đỉnh màn hình.

func _build_hud() -> void:
	_hud_layer = CanvasLayer.new()
	_hud_layer.layer = 5
	add_child(_hud_layer)

	_hud_root = Control.new()
	_hud_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hud_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.modulate.a = 0.0
	_hud_root.visible = false
	_hud_layer.add_child(_hud_root)

	var panel := PanelContainer.new()
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.05, 0.03, 0.12, 0.82)
	panel_style.border_color = Color(0.86, 0.66, 0.2)
	panel_style.set_border_width_all(2)
	panel_style.set_corner_radius_all(3)
	panel_style.content_margin_left = 10
	panel_style.content_margin_right = 12
	panel_style.content_margin_top = 6
	panel_style.content_margin_bottom = 6
	panel.add_theme_stylebox_override("panel", panel_style)
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.offset_left = -230.0
	panel.offset_right = 230.0
	panel.offset_top = 12.0
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(panel)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	panel.add_child(row)

	var crown := TextureRect.new()
	var crown_tex := AtlasTexture.new()
	crown_tex.atlas = SHEET_TEXTURE
	crown_tex.region = Rect2(60, 38, 60, 46)
	crown.texture = crown_tex
	crown.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	crown.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	crown.custom_minimum_size = Vector2(40, 32)
	row.add_child(crown)

	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 4)
	row.add_child(column)

	var title := Label.new()
	title.text = "KING SLIME"
	title.add_theme_font_override("font", HUD_FONT)
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_color_override("font_color", Color(1.0, 0.88, 0.5))
	title.add_theme_color_override("font_outline_color", Color(0.1, 0.05, 0.15))
	title.add_theme_constant_override("outline_size", 4)
	column.add_child(title)

	var bars := Control.new()
	bars.custom_minimum_size = Vector2(0, 14)
	column.add_child(bars)

	_hp_trail = _make_bar(Color(1.0, 0.92, 0.75), true)
	bars.add_child(_hp_trail)
	_hp_bar = _make_bar(Color(0.86, 0.14, 0.2), false)
	_hp_fill = _hp_bar.get_theme_stylebox("fill") as StyleBoxFlat
	bars.add_child(_hp_bar)


func _make_bar(fill_color: Color, with_background: bool) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.set_anchors_preset(Control.PRESET_FULL_RECT)
	bar.show_percentage = false
	bar.max_value = max_health
	bar.value = max_health
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg := StyleBoxFlat.new()
	if with_background:
		bg.bg_color = Color(0.12, 0.06, 0.1)
		bg.border_color = Color(0.02, 0.0, 0.04)
		bg.set_border_width_all(2)
	else:
		bg.bg_color = Color(0, 0, 0, 0)
	var fill := StyleBoxFlat.new()
	fill.bg_color = fill_color
	fill.border_color = Color(0, 0, 0, 0)
	fill.set_border_width_all(2)
	fill.draw_center = true
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fill)
	return bar


func _show_hud() -> void:
	_hud_root.visible = true
	_hp_bar.value = 0
	_hp_trail.value = 0
	var tween := create_tween()
	tween.tween_property(_hud_root, "modulate:a", 1.0, 0.3)
	tween.parallel().tween_property(_hp_bar, "value", current_health, 0.9)
	tween.parallel().tween_property(_hp_trail, "value", current_health, 0.9)


func _update_hud() -> void:
	if _hp_bar == null:
		return
	_hp_bar.value = current_health
	var tween := create_tween()
	tween.tween_interval(0.35)
	tween.tween_property(_hp_trail, "value", current_health, 0.4)


func _hide_hud() -> void:
	var tween := create_tween()
	tween.tween_interval(1.0)
	tween.tween_property(_hud_root, "modulate:a", 0.0, 0.6)
	tween.tween_callback(_hud_root.hide)
