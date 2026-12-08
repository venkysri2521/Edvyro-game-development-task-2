extends Area2D
## A patrolling hazard. Touching it costs one heart.

var speed := 60.0
var dir := 1.0
var axis := Vector2.RIGHT
var origin := Vector2.ZERO
var patrol_range := 90.0


func _ready() -> void:
	add_to_group("spikes")
	origin = position
	axis = [Vector2.RIGHT, Vector2.DOWN][randi() % 2]
	body_entered.connect(_on_body_entered)


func _process(delta: float) -> void:
	position += axis * speed * dir * delta
	if (position - origin).length() > patrol_range:
		dir *= -1.0


func _on_body_entered(body: Node2D) -> void:
	if body.is_in_group("player"):
		get_tree().call_group("game", "on_player_hit")
