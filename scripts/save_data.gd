extends Node
## SaveData (autoload singleton) — ALL persistence for the game.
##
## Design rule (TASK-2: "persist only appropriate local settings or high
## scores"): we store ONLY
##   * best_score      — the highest star total ever reached in one run
##   * best_level      — the deepest level reached in that best run
##   * sound_enabled   — a pure local preference
## and NOTHING else. No run-in-progress snapshots, no per-level checkpoints,
## no analytics, no cloud data. A run is meant to be ~2 minutes; losing it
## on purpose keeps every restart honest ("one run = one score attempt").
##
## Storage: a single JSON file in user://save.json (on web exports this is
## the browser's localStorage, so data survives page reloads but not the
## user clearing site data — the correct scope for a small arcade game).

const SAVE_PATH := "user://save.json"

signal sound_changed(enabled: bool)

var best_score := 0
var best_level := 1
var sound_enabled := true


func _ready() -> void:
	load_from_disk()


# ---------- public API ----------

func register_run(score: int, level: int) -> bool:
	"""Called once when a run ends. Updates records if the run beat them.
	Returns true when a NEW best score was set."""
	if score > best_score:
		best_score = score
		best_level = max(best_level, level)
		save_to_disk()
		return true
	# Same score on a deeper level also counts as progress.
	if score == best_score and level > best_level:
		best_level = level
		save_to_disk()
	return false


func set_sound_enabled(enabled: bool) -> void:
	if sound_enabled == enabled:
		return
	sound_enabled = enabled
	save_to_disk()
	sound_changed.emit(enabled)


func reset_all() -> void:
	"""Wipe saved data (used by tests and the 'reset records' option)."""
	best_score = 0
	best_level = 1
	sound_enabled = true
	save_to_disk()
	sound_changed.emit(true)


# ---------- disk I/O ----------

func save_to_disk() -> void:
	var data := {
		"version": 1,
		"best_score": best_score,
		"best_level": best_level,
		"sound_enabled": sound_enabled,
	}
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		push_warning("SaveData: cannot write save file (%s)" % error_string(FileAccess.get_open_error()))
		return
	f.store_string(JSON.stringify(data, "\t"))
	f.close()


func load_from_disk() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("SaveData: save file corrupted, ignoring it")
		return
	# Validate every field: a corrupt or hand-edited file must never crash
	# the game, it just falls back to defaults.
	best_score = _safe_int(parsed.get("best_score"), 0, 0, 100000)
	best_level = _safe_int(parsed.get("best_level"), 1, 1, 100)
	sound_enabled = _safe_bool(parsed.get("sound_enabled"), true)


static func _safe_int(value, fallback: int, lo: int, hi: int) -> int:
	if typeof(value) != TYPE_FLOAT and typeof(value) != TYPE_INT:
		return fallback
	var v := int(value)
	return clampi(v, lo, hi)


static func _safe_bool(value, fallback: bool) -> bool:
	return value if typeof(value) == TYPE_BOOL else fallback
