extends CharacterBody2D
## Bloop - the player character. Move with the arrow keys.

var speed := 240.0
var invulnerable := false


func _ready() -> void:
	add_to_group("player")


func _physics_process(_delta: float) -> void:
	var input_dir := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	velocity = input_dir * speed
	move_and_slide()

	# Keep Bloop inside the screen.
	var rect := get_viewport_rect()
	position.x = clampf(position.x, 26.0, rect.size.x - 26.0)
	position.y = clampf(position.y, 26.0, rect.size.y - 26.0)

	# Face the direction of travel.
	if input_dir.x != 0.0:
		$Sprite2D.flip_h = input_dir.x < 0.0


func start_invulnerability(duration := 1.5) -> void:
	invulnerable = true
	var loops := int(duration / 0.2)
	var tween := create_tween().set_loops(loops)
	tween.tween_property($Sprite2D, "modulate:a", 0.25, 0.1)
	tween.tween_property($Sprite2D, "modulate:a", 1.0, 0.1)
	# SceneTreeTimer with process_always=false so the invulnerability does
	# not silently run down while the game is paused.
	await get_tree().create_timer(duration, false).timeout
	invulnerable = false
	$Sprite2D.modulate.a = 1.0
