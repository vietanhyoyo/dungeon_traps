extends Node
class_name GameStateManager

signal game_over_started(player: Node2D)
signal restart_countdown_changed(seconds_left: int)
signal checkpoint_activated(scene_path: String, spawn_position: Vector2)
## Phát khi người chơi nhặt hoặc dùng một chìa khoá trong màn hiện tại.
signal keys_changed
## Phát khi thanh máu của người chơi thay đổi (nhận máu, trúng đòn, mất máu).
## maximum = 0 nghĩa là người chơi không có thanh máu (chết ngay khi trúng đòn).
signal player_health_changed(current: int, maximum: int)

enum KeyState {
	HELD,
	USED,
}

enum State {
	PLAYING,
	GAME_OVER,
}

const DEFAULT_RESTART_SCENE_PATH := "res://nodes/scenes/level_1.tscn"
const COUNTDOWN_FONT := preload("res://assets/fonts/PixelOperator8-Bold.ttf")
const GAME_OVER_SOUND := preload("res://assets/sounds/game_over.mp3")
const RESTART_DELAY_SECONDS := 5
## Thời gian giữ tư thế trúng đòn trước khi nhân vật điều khiển lại được.
const PLAYER_HURT_SECONDS := 0.4
## Khung bất tử sau khi trúng đòn mà vẫn còn máu (tính sau PLAYER_HURT_SECONDS).
const PLAYER_INVULNERABLE_SECONDS := 1.2

var state: State = State.PLAYING
var _respawn_as_serelyn := false
var _respawn_character_pending := false

var _is_counting_down := false
var _restart_scene_path := DEFAULT_RESTART_SCENE_PATH
var _countdown_layer: CanvasLayer
var _countdown_label: Label
var _game_over_sound_player: AudioStreamPlayer
var _checkpoint_scene_path := ""
var _checkpoint_position := Vector2.ZERO
## scene_path -> { star_id: true }. Giữ ngoài scene để sao đã ăn không mất
## khi chết và hồi sinh ở save point.
var _collected_stars := {}
## scene_path -> { chest_id: true }, giữ rương đã mở khi hồi sinh.
var _opened_chests := {}
## skill_id -> scene_path đã mở khoá kỹ năng đó **trong phiên chơi này** nhưng
## chưa đi hết màn nên chưa được ghi ra file. Lưu kèm màn để khi xoá tiến độ của
## màn nào thì kỹ năng nhận trong màn đó cũng bị khoá lại theo, và để
## complete_level() biết màn vừa qua đã mở được những gì.
var _unlocked_skills := {}
## skill_id -> true cho kỹ năng đã hoàn thành màn và được ghi vào file save. Nạp
## lại ở mỗi lần mở game nên màn nào cũng dùng được, kể cả chơi lại từ level 1.
var _saved_skills := {}
## scene_path -> { key_id: KeyState }. Giữ chìa đã nhặt / đã tra vào cửa khi
## chết và hồi sinh ở save point, giống sao và rương.
var _level_keys := {}
## Thành viên đã gia nhập đội, lưu trong file save ngay sau hội thoại.
var _party_members := {}
## Thanh máu của người chơi. Bình thường không có (0): trúng đòn là chết như cũ.
## Vật phẩm Royal Heart (trước phòng boss) cấp máu cho riêng màn hiện tại.
var player_health := 0
var player_max_health := 0
var _health_scene_path := ""
var _hit_invulnerable_until_msec := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

	for skill_id in SaveGame.load_skills():
		_saved_skills[skill_id] = true
	for member_id in SaveGame.load_party_members():
		_party_members[member_id] = true

	_game_over_sound_player = AudioStreamPlayer.new()
	_game_over_sound_player.stream = GAME_OVER_SOUND
	_game_over_sound_player.bus = &"SFX"
	_game_over_sound_player.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_game_over_sound_player)


func _unhandled_input(event: InputEvent) -> void:
	if not _is_counting_down:
		return

	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode in [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER]:
			_restart_now()


func trigger_game_over(player: Node2D) -> void:
	if state == State.GAME_OVER:
		return
	if _absorb_hit(player):
		return

	_respawn_as_serelyn = player != null and player.name == &"Serelyn"
	_respawn_character_pending = true
	state = State.GAME_OVER
	_restart_scene_path = _get_current_scene_path()
	game_over_started.emit(player)
	_game_over_sound_player.play()

	if not _is_counting_down:
		_is_counting_down = true
		_run_restart_countdown()

	# Cho player kịp phát animation chịu đòn rồi mới chuyển sang animation chết
	if player and player.has_method("take_hit"):
		await player.take_hit()

	if player and player.has_method("die"):
		player.die()


# --------------------------------------------------------------------------
# Thanh máu người chơi.

## Cấp thanh máu đầy `amount` cho người chơi, chỉ có hiệu lực trong màn hiện tại.
func grant_player_health(amount: int) -> void:
	player_max_health = maxi(amount, 1)
	player_health = player_max_health
	_health_scene_path = _get_current_scene_path()
	player_health_changed.emit(player_health, player_max_health)


func has_player_health() -> bool:
	return player_max_health > 0 and _health_scene_path == _get_current_scene_path()


## Đang trong khung bất tử sau khi trúng đòn (chỉ khi có thanh máu).
func is_player_hit_invulnerable() -> bool:
	return has_player_health() and Time.get_ticks_msec() < _hit_invulnerable_until_msec


func _clear_player_health() -> void:
	var had_health := player_max_health > 0
	player_health = 0
	player_max_health = 0
	_health_scene_path = ""
	_hit_invulnerable_until_msec = 0
	if had_health:
		player_health_changed.emit(0, 0)


## Có thanh máu thì đòn chí mạng chỉ trừ 1 máu: trả về true nếu người chơi sống
## sót (không game over). Hết máu thì trả về false để chết như bình thường.
func _absorb_hit(player: Node2D) -> bool:
	if not has_player_health():
		if player_max_health > 0:
			_clear_player_health()
		return false
	# Trùng đòn trong khung bất tử: bỏ qua, không mất thêm máu.
	if Time.get_ticks_msec() < _hit_invulnerable_until_msec:
		return true
	player_health -= 1
	player_health_changed.emit(player_health, player_max_health)
	if player_health <= 0:
		_clear_player_health()
		return false
	_hit_invulnerable_until_msec = Time.get_ticks_msec() \
		+ int((PLAYER_HURT_SECONDS + PLAYER_INVULNERABLE_SECONDS) * 1000.0)
	_recover_player_after_hit(player)
	return true


func _recover_player_after_hit(player: Node2D) -> void:
	# Hazard có thể đã gọi take_hit() trước khi báo game over; gọi lại cũng vô hại
	# (take_hit tự bỏ qua khi đang chịu đòn).
	if player and player.has_method("take_hit"):
		player.take_hit()
	await get_tree().create_timer(PLAYER_HURT_SECONDS, false).timeout
	if state == State.GAME_OVER or not is_instance_valid(player):
		return
	if player.has_method("recover_from_hit"):
		player.recover_from_hit(PLAYER_INVULNERABLE_SECONDS)


func is_game_over() -> bool:
	return state == State.GAME_OVER


func consume_respawn_as_serelyn() -> bool:
	if not _respawn_character_pending:
		return false

	_respawn_character_pending = false
	var respawn_as_serelyn := _respawn_as_serelyn
	_respawn_as_serelyn = false
	return respawn_as_serelyn


func activate_checkpoint(spawn_position: Vector2) -> void:
	_checkpoint_scene_path = _get_current_scene_path()
	_checkpoint_position = spawn_position
	checkpoint_activated.emit(_checkpoint_scene_path, _checkpoint_position)


func is_checkpoint_active(spawn_position: Vector2) -> bool:
	return _checkpoint_scene_path == _get_current_scene_path() and \
		_checkpoint_position.is_equal_approx(spawn_position)


func collect_star(star_id: String) -> void:
	var scene_path := _get_current_scene_path()
	if not _collected_stars.has(scene_path):
		_collected_stars[scene_path] = {}
	_collected_stars[scene_path][star_id] = true


func is_star_collected(star_id: String) -> bool:
	return _stars_of_current_scene().has(star_id)


func get_collected_star_count() -> int:
	return _stars_of_current_scene().size()


func mark_chest_opened(chest_id: String) -> void:
	var scene_path := _get_current_scene_path()
	if not _opened_chests.has(scene_path):
		_opened_chests[scene_path] = {}
	_opened_chests[scene_path][chest_id] = true


func is_chest_opened(chest_id: String) -> bool:
	var opened: Dictionary = _opened_chests.get(_get_current_scene_path(), {})
	return opened.has(chest_id)


func collect_key(key_id: String) -> void:
	var scene_path := _get_current_scene_path()
	if not _level_keys.has(scene_path):
		_level_keys[scene_path] = {}
	if _level_keys[scene_path].has(key_id):
		return
	_level_keys[scene_path][key_id] = KeyState.HELD
	keys_changed.emit()


func use_key(key_id: String) -> void:
	if not has_key(key_id):
		return
	_level_keys[_get_current_scene_path()][key_id] = KeyState.USED
	keys_changed.emit()


## Đã nhặt chìa này trong màn hiện tại (kể cả khi đã dùng).
func is_key_collected(key_id: String) -> bool:
	return _keys_of_current_scene().has(key_id)


## Đang cầm chìa trong người, chưa tra vào cửa.
func has_key(key_id: String) -> bool:
	return int(_keys_of_current_scene().get(key_id, -1)) == KeyState.HELD


func is_key_used(key_id: String) -> bool:
	return int(_keys_of_current_scene().get(key_id, -1)) == KeyState.USED


func _keys_of_current_scene() -> Dictionary:
	return _level_keys.get(_get_current_scene_path(), {})


## Mở khoá một kỹ năng trong Skills.CATALOG cho nhân vật. Dùng được ngay, nhưng
## chỉ thành của mình vĩnh viễn sau khi đi hết màn — xem complete_level().
func unlock_skill(skill_id: String) -> void:
	if _saved_skills.has(skill_id):
		return

	_unlocked_skills[skill_id] = _get_current_scene_path()


func has_skill(skill_id: String) -> bool:
	return _saved_skills.has(skill_id) or _unlocked_skills.has(skill_id)


func recruit_party_member(member_id: String) -> void:
	if _party_members.has(member_id):
		return
	_party_members[member_id] = true
	SaveGame.save_party_members(_party_members.keys())


func has_party_member(member_id: String) -> bool:
	return _party_members.has(member_id)


## Người chơi đi hết một màn (qua được cửa). Kỹ năng nhặt trong màn đó bây giờ
## mới được ghi ra file, nên nhặt xong rồi chết hoặc thoát giữa chừng thì không
## tính: phần thưởng là của người chơi hết màn.
func complete_level() -> void:
	var scene_path := _get_current_scene_path()
	var has_new_skill := false

	# keys() trả về một mảng mới nên xoá trong lúc lặp là an toàn.
	for skill_id in _unlocked_skills.keys():
		if _unlocked_skills[skill_id] != scene_path:
			continue

		# Chuyển hẳn sang danh sách đã lưu: từ đây clear_level_progress() của màn
		# này không khoá kỹ năng lại được nữa.
		_unlocked_skills.erase(skill_id)
		if not _saved_skills.has(skill_id):
			_saved_skills[skill_id] = true
			has_new_skill = true

	if has_new_skill:
		SaveGame.save_skills(_saved_skills.keys())


## Xoá tiến độ (sao + rương + kỹ năng + save point) của một màn để chơi lại từ
## đầu. Kỹ năng đã ghi vào file save thì không bị khoá lại: chơi lại một màn cũ
## không phải là lý do để mất kỹ năng đã kiếm được.
##
## Bỏ trống scene_path thì xoá tiến độ của tất cả các màn, kể cả file save.
func clear_level_progress(scene_path := "") -> void:
	if scene_path.is_empty():
		_collected_stars.clear()
		_opened_chests.clear()
		_level_keys.clear()
		_unlocked_skills.clear()
		_saved_skills.clear()
		SaveGame.save_skills([])
		_party_members.clear()
		SaveGame.save_party_members([])
		_checkpoint_scene_path = ""
		_checkpoint_position = Vector2.ZERO
		return

	_collected_stars.erase(scene_path)
	_opened_chests.erase(scene_path)
	_level_keys.erase(scene_path)
	for skill_id in _unlocked_skills.keys():
		if _unlocked_skills[skill_id] == scene_path:
			_unlocked_skills.erase(skill_id)
	if _checkpoint_scene_path == scene_path:
		_checkpoint_scene_path = ""
		_checkpoint_position = Vector2.ZERO


func _stars_of_current_scene() -> Dictionary:
	return _collected_stars.get(_get_current_scene_path(), {})


func reset_to_playing() -> void:
	state = State.PLAYING
	_clear_player_health()
	_is_counting_down = false
	_restart_scene_path = DEFAULT_RESTART_SCENE_PATH
	_hide_countdown()


func _run_restart_countdown() -> void:
	_show_countdown(RESTART_DELAY_SECONDS)

	for seconds_left in range(RESTART_DELAY_SECONDS, 0, -1):
		# Kiểm tra nếu đã restart sớm (nhấn Space/Enter)
		if not _is_counting_down:
			return
		_update_countdown(seconds_left)
		restart_countdown_changed.emit(seconds_left)
		await get_tree().create_timer(1.0).timeout

	# Có thể đã restart sớm trong lúc chờ timer cuối
	if not _is_counting_down:
		return

	_restart_now()


func _restart_now() -> void:
	if not _is_counting_down:
		return

	var scene_path := _restart_scene_path
	var should_restore_checkpoint := _checkpoint_scene_path == scene_path
	var checkpoint_position := _checkpoint_position
	reset_to_playing()

	var error := get_tree().change_scene_to_file(scene_path)
	if error != OK:
		push_error("Could not reload scene %s: %s" % [scene_path, error])
	elif should_restore_checkpoint:
		_restore_checkpoint_after_scene_change(checkpoint_position)


func _restore_checkpoint_after_scene_change(spawn_position: Vector2) -> void:
	# change_scene_to_file thay scene ở cuối frame; chờ player mới vào SceneTree
	# rồi mới gán vị trí. Thử vài frame để ổn định cả khi scene tải chậm.
	for attempt in 3:
		await get_tree().process_frame
		var player: CharacterBody2D
		for candidate in get_tree().get_nodes_in_group(&"player"):
			if candidate is CharacterBody2D:
				player = candidate
				break
		if player:
			player.global_position = spawn_position
			player.velocity = Vector2.ZERO
			return

	push_warning("Checkpoint could not find a player after scene reload")


func _get_current_scene_path() -> String:
	var current_scene := get_tree().current_scene
	if current_scene and not current_scene.scene_file_path.is_empty():
		return current_scene.scene_file_path

	return DEFAULT_RESTART_SCENE_PATH


func _show_countdown(seconds_left: int) -> void:
	if _countdown_layer:
		_update_countdown(seconds_left)
		return

	_countdown_layer = CanvasLayer.new()
	_countdown_layer.layer = 100
	_countdown_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_countdown_layer)

	var shade := ColorRect.new()
	shade.color = Color(0.0, 0.0, 0.0, 0.45)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_countdown_layer.add_child(shade)

	_countdown_label = Label.new()
	_countdown_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_countdown_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_countdown_label.add_theme_font_override("font", COUNTDOWN_FONT)
	_countdown_label.add_theme_font_size_override("font_size", 22)
	_countdown_label.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0))
	_countdown_label.anchor_left = 0.5
	_countdown_label.anchor_top = 0.5
	_countdown_label.anchor_right = 0.5
	_countdown_label.anchor_bottom = 0.5
	_countdown_label.offset_left = -180.0
	_countdown_label.offset_top = -60.0
	_countdown_label.offset_right = 180.0
	_countdown_label.offset_bottom = 60.0
	_countdown_layer.add_child(_countdown_label)

	_update_countdown(seconds_left)


func _update_countdown(seconds_left: int) -> void:
	if not _countdown_label:
		return

	_countdown_label.text = "GAME OVER\nRestarting in %s" % seconds_left


func _hide_countdown() -> void:
	if not _countdown_layer:
		return

	_countdown_layer.queue_free()
	_countdown_layer = null
	_countdown_label = null
