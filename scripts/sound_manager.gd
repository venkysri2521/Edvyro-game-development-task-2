extends Node
## SoundManager (autoload singleton) — plays sound effects through a small
## pool of AudioStreamPlayers so overlapping effects never cut each other
## off. Respects SaveData.sound_enabled; mutes instantly when it changes.

const SfxCollect := preload("res://sfx/collect.wav")
const SfxHit := preload("res://sfx/hit.wav")
const SfxWin := preload("res://sfx/win.wav")
const SfxLose := preload("res://sfx/lose.wav")
const SfxLevelUp := preload("res://sfx/levelup.wav")
const SfxPause := preload("res://sfx/pause.wav")
const SfxUi := preload("res://sfx/ui.wav")

const POOL_SIZE := 6

var _pool: Array[AudioStreamPlayer] = []
var _next := 0


func _ready() -> void:
	for i in POOL_SIZE:
		var p := AudioStreamPlayer.new()
		p.bus = "Master"
		add_child(p)
		_pool.append(p)
	SaveData.sound_changed.connect(_on_sound_changed)
	_apply_mute()


func play(stream: AudioStream, pitch := 1.0) -> void:
	if not SaveData.sound_enabled or stream == null:
		return
	var p := _pool[_next]
	_next = (_next + 1) % POOL_SIZE
	p.stream = stream
	p.pitch_scale = pitch
	p.play()


func collect() -> void:
	play(SfxCollect)


func hit() -> void:
	play(SfxHit)


func win() -> void:
	play(SfxWin)


func lose() -> void:
	play(SfxLose)


func level_up() -> void:
	play(SfxLevelUp)


func pause_ui() -> void:
	play(SfxPause)


func ui() -> void:
	play(SfxUi)


func _on_sound_changed(enabled: bool) -> void:
	_apply_mute()


func _apply_mute() -> void:
	AudioServer.set_bus_mute(0, not SaveData.sound_enabled)
