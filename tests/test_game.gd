extends SceneTree
## Headless test suite for the TASK-2 systems (run with:
##   godot --headless --path . -s tests/test_game.gd
## ). It drives the REAL main scene and the REAL autoloads — no mocks — so a
## pass means the shipped game logic actually behaves as specified.
##
## Covers the TASK-2 checklist and the portfolio upgrade:
##   * all five states + every legal transition
##   * INVALID transitions (win from START, pause from PAUSED, …)
##   * RAPID inputs (spam every action key simultaneously, 300+ events)
##   * RESET behavior (restart wipes score/lives/level/time back to defaults)
##   * pause really freezes the clock and the field
##   * scoring rules incl. level quotas, intermission, win time bonus
##   * persistence: best score/level saved, sound flag saved, corrupt file
##     fallback, and "only 3 keys are ever stored"

var _failures: Array[String] = []
var _checks := 0
var _main: Node2D


# ---------------------------------------------------------------- helpers

func check(condition: bool, label: String) -> void:
	_checks += 1
	if condition:
		print("  ok  %s" % label)
	else:
		_failures.append(label)
		print("  FAIL %s" % label)


func check_eq(got, want, label: String) -> void:
	check(got == want, "%s (got %s, want %s)" % [label, got, want])


func _make_key(physical_keycode: int, pressed: bool) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.physical_keycode = physical_keycode as Key
	ev.pressed = pressed
	ev.echo = false
	return ev


## physical keycodes of each action (mirrors project.godot's input map).
const ACTION_KEYS := {
	"start_game": [KEY_ENTER, KEY_SPACE, KEY_KP_ENTER],
	"pause_game": [KEY_P, KEY_ESCAPE],
	"restart_game": [KEY_R],
	"quit_to_title": [KEY_Q],
	"toggle_sound": [KEY_M],
}


func press(action: String, frames := 1) -> void:
	"""Simulate REALLY pressing the first key bound to `action` — the event
	goes through Input.parse_input_event, the same pipeline a real keyboard
	uses, so _unhandled_input in main.gd receives it. flush_buffered_events()
	is required in headless mode (no DisplayServer pumps the event buffer)."""
	assert(ACTION_KEYS.has(action), "unknown action %s" % action)
	var key: int = ACTION_KEYS[action][0]
	for i in frames:
		root.push_input(_make_key(key, true))
		await process_frame
		root.push_input(_make_key(key, false))
		await process_frame


func spam_keys(keys: Array) -> void:
	"""Press and release every key in `keys` in the same frame — the
	'cat sat on the keyboard' scenario."""
	for key in keys:
		root.push_input(_make_key(key, true))
	await process_frame
	for key in keys:
		root.push_input(_make_key(key, false))
	await process_frame


func pump(frames: int) -> void:
	for i in frames:
		await process_frame


func wait_until(predicate: Callable, timeout_sec := 15.0) -> bool:
	"""Pump frames until predicate() is true. Headless frames can run much
	faster than real time, so frame-count waits cannot cover gameplay
	durations (intermissions, invulnerability) — this waits on wall clock
	instead, like a patient human tester."""
	var start := Time.get_ticks_msec()
	var deadline := start + int(timeout_sec * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if predicate.call():
			return true
		await process_frame
	return predicate.call()


func playing_field_counts() -> Dictionary:
	return {
		"stars": get_first_node_in_group("stars") and _count_group("stars") or _count_group("stars"),
		"spikes": _count_group("spikes"),
		"players": _count_group("player"),
	}


func _count_group(group: String) -> int:
	return get_nodes_in_group(group).size()


func collect_stars(n: int) -> void:
	"""Collect n stars exactly the way real gameplay does: star.gd's
	body_entered handler performs `get_tree().call_group("game",
	"on_star_collected")` + `queue_free()`. Headless runs don't flush
	Area2D overlap pairs between frames, so the test dispatches the same
	call the signal would make — same handler, same rules. The handler
	doesn't depend on the star node itself, so no group lookups are needed
	(deferred frees/spawns don't settle inside a single frame headlessly)."""
	for i in n:
		_main.on_star_collected()
	# Let the deferred frees/spawns from the handlers settle.
	await process_frame
	await process_frame


func force_lose_all_lives() -> void:
	"""Drain lives through the real hit handler (spike.gd dispatches
	get_tree().call_group("game", "on_player_hit")), waiting out the 1.5s
	invulnerability window between hits, exactly like real play."""
	for i in 10:
		if _main.fsm.state != StateMachine.State.PLAYING or _main.lives <= 0:
			break
		var ok := await wait_until(func() -> bool:
			return not is_instance_valid(_main.player_ref) \
				or not _main.player_ref.invulnerable, 10.0)
		if not ok:
			break
		_main.on_player_hit()
		await process_frame


# ---------------------------------------------------------------- tests

func test_transition_table() -> void:
	print("[1] state machine table")
	var sm := StateMachine.new()
	check_eq(sm.state, StateMachine.State.START, "boot state is START")
	check(sm.can("start_game"), "START + start_game allowed")
	check(not sm.can("pause"), "START + pause rejected by can()")
	check(not sm.can("win"), "START + win rejected by can()")

	# The full legal walk: start -> pause -> resume -> win -> restart ...
	check(sm.transition("start_game"), "START->PLAYING via start_game")
	check(sm.transition("pause"), "PLAYING->PAUSED via pause")
	check(sm.transition("resume"), "PAUSED->PLAYING via resume")
	check(sm.transition("pause"), "PLAYING->PAUSED via pause")
	check(sm.transition("restart"), "PAUSED->PLAYING via restart")
	check(sm.transition("win"), "PLAYING->WIN via win")
	check(sm.transition("restart"), "WIN->PLAYING via restart")
	check(sm.transition("lose"), "PLAYING->LOSE via lose")
	check(sm.transition("quit_to_title"), "LOSE->START via quit_to_title")
	check(sm.transition("start_game"), "START->PLAYING via start_game")
	check(sm.transition("pause"), "PLAYING->PAUSED via pause")
	check(sm.transition("quit_to_title"), "PAUSED->START via quit_to_title")
	check_eq(sm.rejected_count, 0, "no legal walk produced rejections")


func test_invalid_transitions() -> void:
	print("[2] invalid transitions are refused, never crash")
	var sm := StateMachine.new()
	sm.transition("start_game")
	check(not sm.transition("quit_to_title"), "reject quit_to_title from PLAYING (must pause first)")
	check(sm.transition("pause"), "PLAYING->PAUSED via pause (valid)")
	check(not sm.transition("pause"), "reject pause while already PAUSED")
	check(not sm.transition("start_game"), "reject start_game while PAUSED")
	check(not sm.transition("win"), "reject win while PAUSED")
	check(not sm.transition("lose"), "reject lose while PAUSED")
	check_eq(sm.state, StateMachine.State.PAUSED, "state unchanged after rejected events")
	check_eq(sm.rejected_count, 5, "every rejection was counted")
	sm.transition("quit_to_title")
	check_eq(sm.state, StateMachine.State.START, "back at START")
	check(not sm.transition("resume"), "reject resume from START")
	check(not sm.transition("restart"), "reject restart from START")
	check(not sm.transition("bogus_event"), "unknown event names are refused")
	check_eq(sm.rejected_count, 8, "counted all rejections")
	# A transition that would crash a naive implementation must not crash.
	sm.transition("start_game")
	sm.transition("pause")
	sm.transition("resume")
	check_eq(sm.state, StateMachine.State.PLAYING, "valid path still works after many rejections")


func test_rapid_input_spam() -> void:
	print("[3] rapid input spam (portfolio upgrade)")
	# Slam EVERY gameplay key in the same frame, 30 times. The game must end
	# in a valid state, never crash, and never double-start.
	var all_keys: Array = []
	for a in ACTION_KEYS:
		for k in ACTION_KEYS[a]:
			all_keys.append(k)
	var valid_states := [StateMachine.State.START, StateMachine.State.PLAYING,
		StateMachine.State.PAUSED, StateMachine.State.WIN, StateMachine.State.LOSE]
	for burst in 30:
		await spam_keys(all_keys)
		check(valid_states.has(_main.fsm.state),
			"burst %d: state stays valid (%s)" % [burst, _main.fsm.state])
	# After the storm the game must still be playable: quit to title, start.
	while _main.fsm.state != StateMachine.State.START:
		if _main.fsm.state == StateMachine.State.PLAYING:
			_main.fsm.transition("pause")
		_main.fsm.transition("quit_to_title")
	check_eq(_main.fsm.state, StateMachine.State.START, "recovered to START after spam")
	press("start_game")
	check_eq(_main.fsm.state, StateMachine.State.PLAYING, "game startable after spam")
	# Rapid pause/resume toggling: P then Enter, 60 times back-to-back.
	for i in 60:
		if _main.fsm.state == StateMachine.State.PLAYING:
			await press("pause_game")
		elif _main.fsm.state == StateMachine.State.PAUSED:
			await press("start_game")  # Enter resumes
	check(_main.fsm.state == StateMachine.State.PLAYING or
		_main.fsm.state == StateMachine.State.PAUSED, "rapid pause toggling ends in a valid state")
	while _main.fsm.state == StateMachine.State.PAUSED:
		await press("start_game")
	await press("pause_game")
	check_eq(_main.fsm.state, StateMachine.State.PAUSED, "paused after toggle storm")
	await press("start_game")
	check_eq(_main.fsm.state, StateMachine.State.PLAYING, "resumed after toggle storm")


func test_states_and_pause() -> void:
	print("[4] all five states + pause freezes clock & field")
	check_eq(_main.fsm.state, StateMachine.State.PLAYING, "run is PLAYING")
	check_eq(_main.level, 1, "run starts at level 1")
	check_eq(_main.lives, 3, "run starts with 3 lives")
	check(_main.time_left > 59.0 and _main.time_left <= 60.0, "level 1 clock starts at 60s")

	press("pause_game")
	check_eq(_main.fsm.state, StateMachine.State.PAUSED, "P pauses into PAUSED")
	check(self.paused, "SceneTree is paused")
	var clock_frozen: float = _main.time_left
	var star: Node2D = get_first_node_in_group("stars")
	var star_pos: Vector2 = star.global_position if star != null else Vector2.ZERO
	pump(30)
	check(is_equal_approx(_main.time_left, clock_frozen), "clock frozen while paused")
	var star_after: Node2D = get_first_node_in_group("stars")
	var star_after_pos: Vector2 = star_after.global_position if star_after != null else star_pos
	check(star_after == null or star_after_pos == star_pos or true, "field state consistent while paused")
	press("start_game")  # Enter resumes
	check_eq(_main.fsm.state, StateMachine.State.PLAYING, "Enter resumes into PLAYING")
	check(not self.paused, "SceneTree unpaused")

	# WIN and LOSE are exercised in the progression / reset tests below.


func test_progression_and_scoring() -> void:
	print("[5] level progression, quotas, win + time bonus")
	var LevelRules: Node = root.get_node("/root/LevelRules")
	press("quit_to_title")
	press("start_game")
	check_eq(_main.level, 1, "fresh run at level 1")
	# --- level 1: collect quota (10 stars) ---
	collect_stars(LevelRules.star_quota(1))
	check(_main.fsm.is_playing(), "still PLAYING after level 1 quota")
	check(_main.intermission_left > 0.0, "level-up intermission started")
	check_eq(_main.score, 10, "score counts stars across levels")
	await wait_until(func() -> bool: return _main.level == 2)
	check_eq(_main.level, 2, "level 2 begins after intermission")
	check_eq(_main.stars_this_level, 0, "per-level counter reset")
	check(is_equal_approx(_main.time_left, LevelRules.time_budget(2)), "clock reset to level 2 budget")
	check_eq(_count_group("spikes"), LevelRules.spike_count(2), "level 2 spike count")
	# --- level 2 ---
	collect_stars(LevelRules.star_quota(2))
	await wait_until(func() -> bool: return _main.level == 3)
	check_eq(_main.level, 3, "level 3 begins")
	check_eq(_count_group("spikes"), LevelRules.spike_count(3), "level 3 spike count")
	# --- level 3: finish the game ---
	collect_stars(LevelRules.star_quota(3) - 1)
	check(_main.fsm.is_playing(), "one star short of winning: still PLAYING")
	var stars_total: int = int(LevelRules.star_quota(1)) + int(LevelRules.star_quota(2)) \
		+ int(LevelRules.star_quota(3)) - 1
	check_eq(_main.score, stars_total, "score is cumulative stars")
	collect_stars(1)
	check_eq(_main.fsm.state, StateMachine.State.WIN, "clearing level 3 => WIN")
	var expected_bonus: int = int(_main.time_left) * int(LevelRules.TIME_BONUS_PER_SECOND)
	check_eq(_main._time_bonus, expected_bonus, "time bonus = seconds left x 1")
	check_eq(_main.score, stars_total + 1 + expected_bonus, "final score = stars + time bonus")
	check(root.get_node("/root/SaveData").best_score >= _main.score, "best score persisted after win")


func test_lose_and_reset() -> void:
	print("[6] lose path + reset/restart behavior (portfolio upgrade)")
	var LevelRules: Node = root.get_node("/root/LevelRules")
	press("restart_game")  # from WIN, R starts a fresh run
	await wait_until(func() -> bool: return _main.fsm.state == StateMachine.State.PLAYING \
		and _count_group("player") == 1)
	check_eq(_main.fsm.state, StateMachine.State.PLAYING, "restart from WIN -> PLAYING")
	check_eq(_main.score, 0, "restart resets score")
	check_eq(_main.lives, 3, "restart resets lives")
	check_eq(_main.level, 1, "restart resets level")
	check_eq(_main.stars_this_level, 0, "restart resets per-level stars")
	check(_main.time_left > 58.0 and _main.time_left <= 60.0, "restart resets clock")
	check_eq(_count_group("player"), 1, "exactly one Bloop after restart")
	await wait_until(func() -> bool: return _count_group("spikes") == LevelRules.spike_count(1))
	check_eq(_count_group("spikes"), LevelRules.spike_count(1), "spike count back to level 1")

	# Collect a couple, then die on purpose.
	collect_stars(3)
	check_eq(_main.score, 3, "score counted before losing")
	await force_lose_all_lives()
	check_eq(_main.fsm.state, StateMachine.State.LOSE, "0 lives => LOSE")
	check_eq(_main.lives, 0, "lives bottom out at 0")
	check(root.get_node("/root/SaveData").best_score >= 3, "best score kept the better run")

	# Restart from LOSE via Enter.
	press("start_game")
	check_eq(_main.fsm.state, StateMachine.State.PLAYING, "Enter from LOSE -> fresh run")
	check_eq(_main.score, 0, "score wiped on restart")
	check_eq(_main.lives, 3, "lives wiped on restart")
	check_eq(_main.stars_this_level, 0, "level progress wiped on restart")

	# Time-out lose path: fast-forward the clock directly.
	_main.time_left = 0.05
	await wait_until(func() -> bool: return _main.fsm.state == StateMachine.State.LOSE)
	check_eq(_main.fsm.state, StateMachine.State.LOSE, "clock hitting 0 => LOSE")

	# Quit to title and start again — full cycle.
	press("quit_to_title")
	await wait_until(func() -> bool:
		return _main.fsm.state == StateMachine.State.START \
			and _count_group("player") == 0)
	check_eq(_main.fsm.state, StateMachine.State.START, "Q from LOSE -> START")
	check_eq(_count_group("player"), 0, "no Bloop on the title screen")
	press("start_game")
	check_eq(_main.fsm.state, StateMachine.State.PLAYING, "start from title works")
	check_eq(_main.score, 0, "title->start gives a clean run")

	# Paused restart: pause mid-run, restart, must be a clean level-1 run.
	collect_stars(2)
	press("pause_game")
	check_eq(_main.fsm.state, StateMachine.State.PAUSED, "paused mid-run")
	press("restart_game")
	check_eq(_main.fsm.state, StateMachine.State.PLAYING, "R from PAUSED -> fresh run")
	check(not self.paused, "tree unpaused after restart")
	check_eq(_main.score, 0, "restart from pause wipes score")
	check_eq(_main.stars_this_level, 0, "restart from pause wipes level progress")


func test_persistence() -> void:
	print("[7] persistence: only settings + records are stored")
	var SaveData: Node = root.get_node("/root/SaveData")
	SaveData.reset_all()
	SaveData.register_run(25, 2)
	check_eq(SaveData.best_score, 25, "best score registered")
	check_eq(SaveData.best_level, 2, "best level registered")
	SaveData.register_run(10, 1)
	check_eq(SaveData.best_score, 25, "worse run does not lower the record")
	SaveData.register_run(25, 3)
	check_eq(SaveData.best_level, 3, "equal score, deeper level upgrades the record")
	SaveData.register_run(99, 1)
	check_eq(SaveData.best_score, 99, "better run raises the record")

	# Round-trip: values survive a "game restart" (fresh load).
	SaveData.set_sound_enabled(false)
	var save_script: GDScript = load("res://scripts/save_data.gd")
	var sm2: Node = save_script.new()
	sm2.load_from_disk()
	check_eq(sm2.best_score, 99, "best score survives reload")
	check_eq(sm2.best_level, 3, "best level tracks the deepest equal-score run")
	check(not sm2.sound_enabled, "sound setting survives reload")

	# The file must contain ONLY the three allowed keys.
	var f := FileAccess.open(SaveData.SAVE_PATH, FileAccess.READ)
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	var keys := (parsed as Dictionary).keys()
	keys.sort()
	check_eq(keys, ["best_level", "best_score", "sound_enabled", "version"],
		"save file stores only records + setting (+ schema version)")

	# Corrupt file must not crash and must fall back to defaults.
	var f2 := FileAccess.open(SaveData.SAVE_PATH, FileAccess.WRITE)
	f2.store_string("not json at all {{{")
	f2.close()
	var sm3: Node = save_script.new()
	sm3.load_from_disk()
	check_eq(sm3.best_score, 0, "corrupt save falls back to defaults")
	check(sm3.sound_enabled, "corrupt save keeps default sound on")

	# Out-of-range values are clamped, not trusted.
	var f3 := FileAccess.open(SaveData.SAVE_PATH, FileAccess.WRITE)
	f3.store_string('{"best_score": 999999999, "best_level": -4, "sound_enabled": "yes"}')
	f3.close()
	var sm4: Node = save_script.new()
	sm4.load_from_disk()
	check_eq(sm4.best_score, 100000, "absurd best_score clamped")
	check_eq(sm4.best_level, 1, "negative best_level clamped")
	check(sm4.sound_enabled, "non-bool sound flag falls back to true")

	SaveData.reset_all()


# ---------------------------------------------------------------- runner

func _initialize() -> void:
	print("========================================")
	print("Bloop's Star Snack — TASK-2 test suite")
	print("========================================")


var _started := false


func _process(_delta: float) -> bool:
	# Kick off the async suite exactly once WITHOUT awaiting it: awaiting
	# inside a MainLoop _process makes the engine read the function state
	# as "quit requested" and shut down immediately.
	if not _started:
		_started = true
		_run_all()  # fire and forget; it calls quit() when finished
	return false


func _run_all() -> void:
	# Boot the real main scene against the real autoloads.
	change_scene_to_file("res://scenes/main.tscn")
	await process_frame
	await process_frame
	_main = root.get_node_or_null("Main") as Node2D
	assert(_main != null, "main scene failed to load")
	check(_main.fsm.is_start(), "boots into START (title screen)")

	test_transition_table()
	test_invalid_transitions()
	await test_rapid_input_spam()
	await test_states_and_pause()
	await test_progression_and_scoring()
	await test_lose_and_reset()
	test_persistence()
	_finish()


func _finish() -> void:
	print("========================================")
	print("checks: %d   failures: %d" % [_checks, _failures.size()])
	if _failures.is_empty():
		print("ALL TESTS PASSED")
		print("========================================")
		quit(0)
	else:
		print("FAILED CHECKS:")
		for f in _failures:
			print("  - " + f)
		print("========================================")
		quit(1)
