extends Node2D
## Game manager for "Bloop's Star Snack" — TASK-2 edition.
##
## All game flow goes through `fsm` (a StateMachine instance): the game is
## always in exactly one of START / PLAYING / PAUSED / WIN / LOSE, and every
## change is a named event validated against the transition table in
## state_machine.gd. Restart is modelled as a transition (an event that
## resets the run and re-enters PLAYING), not a separate state, because the
## app is never *in* "restarting" — it is a guarded edge from PAUSED/WIN/LOSE.
##
## Pause implementation: gameplay nodes (player, stars, spikes) live under
## `world`, which is PROCESS_MODE_PAUSABLE. This node stays ALWAYS so the
## pause key, sound toggle and menu keys keep working while the tree is
## paused; the FSM guards stop the clock and all gameplay events.

const PlayerScene := preload("res://scenes/player.tscn")
const StarScene := preload("res://scenes/star.tscn")
const SpikeScene := preload("res://scenes/spike.tscn")
const BgTexture := preload("res://art/background.png")

## Stars kept on the field at once (a new one spawns for each one collected).
const FIELD_STARS := 6
## Spikes never spawn closer than this to Bloop (fair restarts and levels).
const SPIKE_SPAWN_CLEARANCE := 180.0

var fsm := StateMachine.new()

# ----- run state (everything a restart resets) -----
var score := 0
var lives := LevelRules.START_LIVES
var level := 1
var stars_this_level := 0
var time_left := 0.0
## Countdown of the "Level Up!" intermission between levels. The FSM state
## stays PLAYING; this is a sub-phase during which the clock does not tick.
var intermission_left := 0.0
var _message_expiry := 0.0
var _new_best := false
var _time_bonus := 0
var _lose_reason := ""

# ----- scene refs -----
var world: Node2D
## Direct reference to the current run's Bloop. Group lookups can return a
## node that is queue_free()d during the same frame (restarts), so gameplay
## code uses this instead and checks is_instance_valid().
var player_ref: CharacterBody2D
var score_label: Label
var lives_label: Label
var time_label: Label
var message_label: Label
var flash_rect: ColorRect
var overlay_layer: CanvasLayer
var overlay_title: Label
var overlay_body: Label
var overlay_hints: Label
var _overlay_mode := ""


func _ready() -> void:
	add_to_group("game")
	randomize()
	# ALWAYS so input and the state machine keep running while paused.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_background()
	world = Node2D.new()
	world.name = "World"
	# Everything under `world` freezes when get_tree().paused is true.
	world.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(world)
	_build_hud()
	_build_overlay()
	_show_start_screen()


func _process(delta: float) -> void:
	if _message_expiry != 0.0 and Time.get_ticks_msec() > _message_expiry:
		message_label.text = ""
		_message_expiry = 0.0
	if not fsm.is_playing():
		return
	if intermission_left > 0.0:
		intermission_left = maxf(0.0, intermission_left - delta)
		if intermission_left <= 0.0:
			_begin_level(level + 1)
		return
	time_left = maxf(0.0, time_left - delta)
	_update_hud()
	if time_left <= 0.0:
		_lose("The clock ran out!")


func _unhandled_input(event: InputEvent) -> void:
	# Sound toggle works in every state — it is a pure local preference.
	if event.is_action_pressed("toggle_sound"):
		SaveData.set_sound_enabled(not SaveData.sound_enabled)
		SoundManager.ui()
		_refresh_overlay()
		return
	if event.is_action_pressed("pause_game"):
		_toggle_pause()
		return
	if event.is_action_pressed("start_game"):
		match fsm.state:
			StateMachine.State.START:
				_start_run("start_game")
			StateMachine.State.PAUSED:
				_resume()
			StateMachine.State.WIN, StateMachine.State.LOSE:
				_start_run("restart")
		return
	if event.is_action_pressed("restart_game"):
		# R only restarts from PAUSED / WIN / LOSE — never mid-run; a run is
		# abandoned deliberately through the pause menu, not by a stray key.
		if fsm.is_paused() or fsm.is_win() or fsm.is_lose():
			_start_run("restart")
		return
	if event.is_action_pressed("quit_to_title"):
		if fsm.is_paused() or fsm.is_win() or fsm.is_lose():
			_quit_to_title()
		return


# ---------- run lifecycle ----------

func _start_run(event_name: String) -> void:
	"""Start a fresh run (from START or as a restart). Every run variable is
	reset here, so restarts can never leak state from the previous run."""
	if not fsm.transition(event_name):
		return
	get_tree().paused = false
	score = 0
	lives = LevelRules.START_LIVES
	_new_best = false
	_time_bonus = 0
	_lose_reason = ""
	intermission_left = 0.0
	_clear_field(true)
	_spawn_player()
	_begin_level(1)
	_hide_overlay()


func _quit_to_title() -> void:
	if not fsm.transition("quit_to_title"):
		return
	get_tree().paused = false
	intermission_left = 0.0
	_clear_field(true)
	_show_start_screen()


func _toggle_pause() -> void:
	if fsm.is_playing():
		if not fsm.transition("pause"):
			return
		get_tree().paused = true
		SoundManager.pause_ui()
		_show_pause_screen()
	elif fsm.is_paused():
		_resume()


func _resume() -> void:
	if not fsm.transition("resume"):
		return
	get_tree().paused = false
	SoundManager.pause_ui()
	_hide_overlay()


func _begin_level(new_level: int) -> void:
	level = new_level
	stars_this_level = 0
	time_left = LevelRules.time_budget(level)
	_clear_field()
	_spawn_field()
	_update_hud()
	_show_message(
		"Level %d — %d stars, %d seconds!" % [
			level, LevelRules.star_quota(level), int(LevelRules.time_budget(level))],
		2.2)


# ---------- spawning ----------

func _spawn_player() -> void:
	var player := PlayerScene.instantiate()
	player.position = get_viewport_rect().size / 2.0
	world.add_child(player)
	player_ref = player


func _spawn_field() -> void:
	if is_instance_valid(player_ref):
		player_ref.speed = LevelRules.player_speed(level)
	for i in FIELD_STARS:
		_spawn_star()
	for i in LevelRules.spike_count(level):
		_spawn_spike()


func _random_pos(margin := 60.0) -> Vector2:
	var rect := get_viewport_rect()
	return Vector2(
		randf_range(margin, rect.size.x - margin),
		randf_range(margin + 20.0, rect.size.y - margin)
	)


func _spawn_star() -> void:
	var star := StarScene.instantiate()
	star.position = _random_pos()
	world.add_child(star)


func _spawn_spike() -> void:
	var spike := SpikeScene.instantiate()
	spike.speed = LevelRules.spike_speed(level)
	# Keep spikes away from Bloop so a fresh level never opens with a hit.
	var player_pos: Vector2 = player_ref.position if is_instance_valid(player_ref) \
		else get_viewport_rect().size / 2.0
	var pos := _random_pos()
	for attempt in 10:
		pos = _random_pos()
		if pos.distance_to(player_pos) > SPIKE_SPAWN_CLEARANCE:
			break
	spike.position = pos
	world.add_child(spike)


func _clear_field(include_player := false) -> void:
	for node in get_tree().get_nodes_in_group("stars"):
		node.queue_free()
	for node in get_tree().get_nodes_in_group("spikes"):
		node.queue_free()
	if include_player:
		for node in get_tree().get_nodes_in_group("player"):
			node.queue_free()
		player_ref = null


# ---------- HUD & feedback ----------

func _build_background() -> void:
	var bg := Sprite2D.new()
	bg.texture = BgTexture
	bg.centered = false
	bg.z_index = -100
	add_child(bg)


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)

	score_label = Label.new()
	score_label.position = Vector2(12, 8)
	layer.add_child(score_label)

	lives_label = Label.new()
	lives_label.position = Vector2(12, 32)
	layer.add_child(lives_label)

	time_label = Label.new()
	time_label.position = Vector2(get_viewport_rect().size.x - 130.0, 8)
	layer.add_child(time_label)

	message_label = Label.new()
	message_label.position = Vector2(get_viewport_rect().size.x / 2.0 - 240.0, get_viewport_rect().size.y / 2.0 - 80.0)
	message_label.size.x = 480.0
	message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	message_label.add_theme_font_size_override("font_size", 34)
	layer.add_child(message_label)

	flash_rect = ColorRect.new()
	flash_rect.size = get_viewport_rect().size
	flash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	flash_rect.modulate.a = 0.0
	layer.add_child(flash_rect)


func _update_hud() -> void:
	score_label.text = "Stars: %d/%d    Level: %d/%d" % [
		stars_this_level, LevelRules.star_quota(level), level, LevelRules.LEVEL_COUNT]
	lives_label.text = "Lives: %s    Best: %d" % [
		"♥".repeat(lives) if lives > 0 else "—", SaveData.best_score]
	time_label.text = "Time: %ds" % int(ceil(time_left))


func _show_message(text: String, duration := 0.9) -> void:
	message_label.text = text
	if duration <= 0.0:
		_message_expiry = 0.0
	else:
		_message_expiry = Time.get_ticks_msec() + duration * 1000.0


func _flash(color: Color) -> void:
	flash_rect.color = color
	flash_rect.modulate.a = 1.0
	var tween := create_tween()
	tween.tween_property(flash_rect, "modulate:a", 0.0, 0.45)


# ---------- overlay screens ----------

func _build_overlay() -> void:
	overlay_layer = CanvasLayer.new()
	overlay_layer.layer = 10
	add_child(overlay_layer)

	overlay_title = Label.new()
	overlay_title.position = Vector2(0, 130)
	overlay_title.size = Vector2(get_viewport_rect().size.x, 70)
	overlay_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	overlay_title.add_theme_font_size_override("font_size", 52)
	overlay_layer.add_child(overlay_title)

	overlay_body = Label.new()
	overlay_body.position = Vector2(0, 250)
	overlay_body.size = Vector2(get_viewport_rect().size.x, 200)
	overlay_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	overlay_body.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	overlay_body.add_theme_font_size_override("font_size", 21)
	overlay_layer.add_child(overlay_body)

	overlay_hints = Label.new()
	overlay_hints.position = Vector2(0, 505)
	overlay_hints.size = Vector2(get_viewport_rect().size.x, 60)
	overlay_hints.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	overlay_hints.add_theme_font_size_override("font_size", 16)
	overlay_layer.add_child(overlay_hints)

	var dim := ColorRect.new()
	dim.size = get_viewport_rect().size
	dim.color = Color(0.07, 0.05, 0.16, 0.88)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay_layer.add_child(dim)
	overlay_layer.move_child(dim, 0)

	overlay_layer.visible = false


func _show_overlay(mode: String, title: String, title_color: Color, body: String, hints: String) -> void:
	_overlay_mode = mode
	overlay_title.text = title
	overlay_title.add_theme_color_override("font_color", title_color)
	overlay_body.text = body
	overlay_hints.text = hints
	_show_message("")
	overlay_layer.visible = true


func _hide_overlay() -> void:
	_overlay_mode = ""
	overlay_layer.visible = false


func _refresh_overlay() -> void:
	"""Re-render the current overlay (used after the sound setting changes)."""
	match _overlay_mode:
		"start":
			_show_start_screen()
		"pause":
			_show_pause_screen()
		"win":
			_show_win_screen()
		"lose":
			_show_lose_screen()


func _sound_state() -> String:
	return "on" if SaveData.sound_enabled else "off"


func _show_start_screen() -> void:
	var best_line := "Best so far: none yet — set the first record!"
	if SaveData.best_score > 0:
		best_line = "Best so far: %d  (reached Level %d)" % [SaveData.best_score, SaveData.best_level]
	_show_overlay(
		"start",
		"BLOOP'S STAR SNACK",
		Color(1.0, 0.84, 0.30),
		"Bloop is hungry! Collect each level's star quota before the timer\n" +
		"runs out, dodge the spikes, and clear all %d levels to win.\n\n" % LevelRules.LEVEL_COUNT +
		"3 lives · clock resets every level · spikes get faster\n" +
		best_line,
		"ENTER / SPACE — start      arrow keys — move\n" +
		"P / ESC — pause      M — sound: %s" % _sound_state())


func _show_pause_screen() -> void:
	var progress := "Level %d · %d/%d stars · %s · %ds left" % [
		level, stars_this_level, LevelRules.star_quota(level),
		"♥".repeat(lives) if lives > 0 else "—", int(ceil(time_left))]
	if intermission_left > 0.0:
		progress = "Level %d cleared — Level %d starting…" % [level, level + 1]
	_show_overlay(
		"pause",
		"PAUSED",
		Color(0.85, 0.9, 1.0),
		progress + "\n\nThe clock is stopped. Nothing moves until you come back.",
		"ENTER / P — resume      R — restart run      Q — title\nM — sound: %s" % _sound_state())


func _show_win_screen() -> void:
	var best_line := "Best: %d" % SaveData.best_score
	if _new_best:
		best_line = "NEW BEST! %d" % SaveData.best_score
	_show_overlay(
		"win",
		"★ YOU WIN! ★",
		Color(1.0, 0.84, 0.30),
		"Bloop is stuffed! You cleared all %d levels.\n\n" % LevelRules.LEVEL_COUNT +
		"Stars: %d      Time bonus: +%d      Final score: %d\n%s" % [score - _time_bonus, _time_bonus, score, best_line],
		"ENTER — play again      Q — title      M — sound: %s" % _sound_state())


func _show_lose_screen() -> void:
	var best_line := "Best: %d" % SaveData.best_score
	if _new_best:
		best_line = "NEW BEST! %d" % SaveData.best_score
	_show_overlay(
		"lose",
		"GAME OVER",
		Color(1.0, 0.42, 0.42),
		"%s\n\n" % _lose_reason +
		"You reached Level %d and collected %d star%s.\n%s" % [level, score, "s" if score != 1 else "", best_line],
		"ENTER — try again      Q — title      M — sound: %s" % _sound_state())


# ---------- game events (called by stars / spikes via the "game" group) ----------

func on_star_collected() -> void:
	if not fsm.is_playing() or intermission_left > 0.0:
		return
	stars_this_level += 1
	score += 1
	SoundManager.collect()
	_update_hud()
	if stars_this_level >= LevelRules.star_quota(level):
		if LevelRules.is_last_level(level):
			_win()
		else:
			_level_cleared()
		return
	_show_message("+1 ★")
	# We are inside a physics signal right now, so creating a new Area2D
	# must wait until the flush is over.
	_spawn_star.call_deferred()


func on_player_hit() -> void:
	if not fsm.is_playing() or intermission_left > 0.0:
		return
	var player := player_ref if is_instance_valid(player_ref) else null
	if player != null and player.invulnerable:
		return
	lives -= 1
	_flash(Color(1.0, 0.25, 0.25, 0.4))
	SoundManager.hit()
	if lives <= 0:
		_update_hud()
		_lose("Bloop got pricked one time too many!")
	else:
		if player != null:
			player.start_invulnerability(1.5)
		_show_message("Ouch!  −1 ♥", 1.2)
	_update_hud()


func _level_cleared() -> void:
	SoundManager.level_up()
	_clear_field()
	intermission_left = LevelRules.INTERMISSION
	_show_message(
		"LEVEL %d CLEARED!\nGet ready for Level %d…" % [level, level + 1],
		LevelRules.INTERMISSION)


func _win() -> void:
	if not fsm.transition("win"):
		return
	_time_bonus = int(time_left) * LevelRules.TIME_BONUS_PER_SECOND
	score += _time_bonus
	_new_best = SaveData.register_run(score, level)
	SoundManager.win()
	_show_win_screen()


func _lose(reason: String) -> void:
	if not fsm.is_playing():
		return
	if not fsm.transition("lose"):
		return
	_lose_reason = reason
	_new_best = SaveData.register_run(score, level)
	SoundManager.lose()
	_show_lose_screen()
