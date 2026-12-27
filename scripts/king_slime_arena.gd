extends Node2D
class_name KingSlimeArena
## Phòng boss King Slime: người chơi bước vào vùng kích hoạt thì cổng sau lưng
## sập xuống, camera khoá trong phòng, WARNING hiện lên rồi boss nhảy xuống. Hạ boss xong cổng mở
## lại và cửa sang màn kế tiếp mới hiện ra.

const TILE_TEXTURE := preload("res://assets/sprites/mapp32.png")
const GATE_SOUND := preload("res://assets/sounds/move_boulder.ogg")
const GATE_SLAM_SOUND := preload("res://assets/sounds/boulder_drop.ogg")
const TILE := 32.0

@export var boss_path: NodePath
@export var door_path: NodePath
## Vùng kích hoạt, toạ độ local của node này.
@export var trigger_rect := Rect2(0, -96, 64, 96)
## Tâm đáy cổng chặn lối về (local). Cổng thu lên trần khi mở.
@export var gate_position := Vector2.ZERO
@export_range(1, 8, 1) var gate_tiles := 3
## Khoá mép trái camera trong lúc đánh boss (toạ độ toàn cục, < 0 để bỏ qua).
@export var camera_limit_left := -1

var _boss: Node2D
var _door: Node2D
var _gate: StaticBody2D
var _gate_shape: CollisionShape2D
var _started := false
var _camera: Camera2D
var _old_limit_left := 0


func _ready() -> void:
	_boss = get_node_or_null(boss_path) as Node2D
	_door = get_node_or_null(door_path) as Node2D
	_build_trigger()
	_build_gate()
	if _door != null:
		_door.visible = false
		_door.process_mode = Node.PROCESS_MODE_DISABLED
	if _boss != null and _boss.has_signal(&"defeated"):
		_boss.defeated.connect(_on_boss_defeated)


func _physics_process(_delta: float) -> void:
	# Dự phòng cho vùng kích hoạt: người chơi đã vào hẳn trong phòng (kể cả
	# khi nhảy/lướt qua trên vùng kích hoạt) thì vẫn bắt đầu trận đấu.
	if _started:
		set_physics_process(false)
		return
	var start_x := global_position.x + trigger_rect.position.x
	for player in get_tree().get_nodes_in_group(&"player"):
		var body := player as CharacterBody2D
		if body == null or body.collision_layer & 2 == 0:
			continue
		if body.global_position.x >= start_x \
				and absf(body.global_position.y - global_position.y) < 480.0:
			_on_trigger_body_entered(body)
			return


func _build_trigger() -> void:
	var area := Area2D.new()
	area.name = "Trigger"
	area.collision_layer = 0
	area.collision_mask = 2
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = trigger_rect.size
	shape.shape = rect
	shape.position = trigger_rect.position + trigger_rect.size * 0.5
	area.add_child(shape)
	add_child(area)
	area.body_entered.connect(_on_trigger_body_entered)


func _build_gate() -> void:
	_gate = StaticBody2D.new()
	_gate.name = "Gate"
	_gate.collision_layer = 1
	_gate.collision_mask = 0
	# Vẽ sau địa hình: khi thu lên, cổng nằm khuất sau khối đá trên trần.
	_gate.z_index = -1
	var height := gate_tiles * TILE
	for i in gate_tiles:
		var piece := Sprite2D.new()
		piece.texture = TILE_TEXTURE
		piece.region_enabled = true
		piece.region_rect = Rect2(4 * TILE, 0, TILE, TILE) if i == 0 \
			else Rect2(3 * TILE, TILE, TILE, TILE)
		piece.position = Vector2(0.0, -height + TILE * (i + 0.5))
		_gate.add_child(piece)
	_gate_shape = CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(TILE, height)
	_gate_shape.shape = rect
	_gate_shape.position = Vector2(0.0, -height * 0.5)
	_gate_shape.disabled = true
	_gate.add_child(_gate_shape)
	_gate.position = gate_position + Vector2(0.0, -height)
	add_child(_gate)


func _on_trigger_body_entered(body: Node2D) -> void:
	if _started or not body.is_in_group(&"player") or GameState.is_game_over():
		return
	if _boss == null or _boss.get("is_dead"):
		return
	_started = true
	_close_gate()
	_lock_camera()
	if _boss.has_method("start_fight"):
		_boss.start_fight()


func _close_gate() -> void:
	_gate_shape.set_deferred("disabled", false)
	var tween := create_tween()
	tween.tween_property(_gate, "position", gate_position, 0.25) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_callback(_play_sound.bind(GATE_SLAM_SOUND, 0.8))


func _open_gate() -> void:
	_play_sound(GATE_SOUND, 1.0)
	var tween := create_tween()
	tween.tween_property(_gate, "position", gate_position + Vector2(0.0, -gate_tiles * TILE), 1.0) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_callback(_gate_shape.set_deferred.bind("disabled", true))


func _lock_camera() -> void:
	if camera_limit_left < 0:
		return
	_camera = get_viewport().get_camera_2d()
	if _camera == null:
		return
	_old_limit_left = _camera.limit_left
	_camera.limit_smoothed = true
	_camera.limit_left = camera_limit_left


func _unlock_camera() -> void:
	var camera := get_viewport().get_camera_2d()
	if camera == null or camera_limit_left < 0:
		return
	camera.limit_left = _old_limit_left


func _on_boss_defeated() -> void:
	await get_tree().create_timer(0.8, false).timeout
	_unlock_camera()
	_open_gate()
	_reveal_door()


func _reveal_door() -> void:
	if _door == null:
		return
	_door.process_mode = Node.PROCESS_MODE_INHERIT
	_door.visible = true
	_door.modulate.a = 0.0
	var tween := create_tween()
	tween.tween_property(_door, "modulate:a", 1.0, 0.8)


func _play_sound(stream: AudioStream, pitch: float) -> void:
	var player := AudioStreamPlayer2D.new()
	player.stream = stream
	player.bus = &"SFX"
	player.pitch_scale = pitch
	add_child(player)
	player.global_position = to_global(gate_position)
	player.finished.connect(player.queue_free)
	player.play()
