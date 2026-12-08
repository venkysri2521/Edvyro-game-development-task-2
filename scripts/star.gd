extends Area2D
## A collectible star. Spinning slowly; collected on touch.


func _ready() -> void:
	add_to_group("stars")
	body_entered.connect(_on_body_entered)


func _process(delta: float) -> void:
	rotation += delta * 1.5


func _on_body_entered(body: Node2D) -> void:
	if body.is_in_group("player"):
		get_tree().call_group("game", "on_star_collected")
		queue_free()
