extends Node
## Autoload "AudioManager": sound effects and (optional) music.
## - Buses "SFX" and "Music" (created under Master if the project has none).
## - SFX are loaded from assets/audio/sfx/*.ogg by file name: play_sfx(&"coin") plays coin.ogg.
##   A missing file or folder is a silent no-op (print_verbose only), so the game runs fine without audio.
## - Optional music loop: assets/audio/music/village.ogg (not shipped yet).
## - Volume and mute live in user://settings.cfg (ConfigFile), not in the save game. M toggles mute.

## Volume or mute changed (any writer: M key, F1 panel, Settings panel). Open panels re-read.
signal settings_changed

const SFX_DIR: String = "res://assets/audio/sfx/"
const MUSIC_PATH: String = "res://assets/audio/music/village.ogg"
const BUS_SFX: StringName = &"SFX"
const BUS_MUSIC: StringName = &"Music"
const POOL_SIZE: int = 8
const DEFAULT_VOLUME: Dictionary = {&"SFX": 0.8, &"Music": 0.5}

## Where settings are read and written. Tests point this somewhere else.
var settings_path: String = "user://settings.cfg"
## Every id passed to play_sfx (played or not), newest last. Tests and debugging read it; capped.
var recent_ids: Array[StringName] = []

var _streams: Dictionary = {}
var _pool: Array[AudioStreamPlayer] = []
var _next: int = 0
var _music: AudioStreamPlayer
var _muted: bool = false
var _volumes: Dictionary = DEFAULT_VOLUME.duplicate()
var _last_played: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_bus(BUS_SFX)
	_ensure_bus(BUS_MUSIC)
	for i: int in POOL_SIZE:
		var player := AudioStreamPlayer.new()
		player.bus = BUS_SFX
		add_child(player)
		_pool.append(player)
	_music = AudioStreamPlayer.new()
	_music.bus = BUS_MUSIC
	add_child(_music)
	reload(SFX_DIR)
	load_settings()
	_start_music()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"mute", false, true):
		toggle_mute()
		GameManager.toast("Sound off (Shift+M)" if _muted else "Sound on (Shift+M)")
		get_viewport().set_input_as_handled()


# --- SFX ----------------------------------------------------------------------

## (Re)loads every .ogg/.wav in `dir`, keyed by file name without extension. Returns how many loaded.
func reload(dir: String) -> int:
	_streams.clear()
	if not DirAccess.dir_exists_absolute(dir):
		print_verbose("AudioManager: no sfx folder at %s (running silent)." % dir)
		return 0
	for file_name: String in ResourceLoader.list_directory(dir):
		var ext: String = file_name.get_extension().to_lower()
		if ext != "ogg" and ext != "wav":
			continue
		var stream := load(dir.path_join(file_name)) as AudioStream
		if stream != null:
			_streams[StringName(file_name.get_basename())] = stream
	return _streams.size()


func has_sfx(id: StringName) -> bool:
	return _streams.has(id)


func get_sfx_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for id: StringName in _streams:
		out.append(id)
	return out


## Plays a sound effect. Unknown ids do nothing (print_verbose only). Sounds overlap via a small pool.
func play_sfx(id: StringName, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	recent_ids.append(id)
	if recent_ids.size() > 64:
		recent_ids.remove_at(0)
	var stream: AudioStream = _streams.get(id)
	if stream == null:
		print_verbose("AudioManager: no sound '%s'." % id)
		return
	var player: AudioStreamPlayer = _pool[_next]
	_next = (_next + 1) % _pool.size()
	player.stream = stream
	player.volume_db = volume_db
	player.pitch_scale = maxf(0.05, pitch)
	player.play()


## Plays `id` unless it already played less than `min_interval` seconds ago. Returns true if it played.
func play_sfx_limited(id: StringName, min_interval: float, volume_db: float = 0.0, pitch: float = 1.0) -> bool:
	var now: float = Time.get_ticks_msec() / 1000.0
	if now - float(_last_played.get(id, -1000.0)) < min_interval:
		return false
	_last_played[id] = now
	play_sfx(id, volume_db, pitch)
	return true


# --- Volume / mute ------------------------------------------------------------

func is_muted() -> bool:
	return _muted


func set_muted(muted: bool) -> void:
	_muted = muted
	AudioServer.set_bus_mute(0, muted)
	save_settings()
	settings_changed.emit()


func toggle_mute() -> void:
	set_muted(not _muted)


## Linear volume 0..1 for &"SFX" or &"Music".
func get_volume(bus: StringName) -> float:
	return float(_volumes.get(bus, 1.0))


func set_volume(bus: StringName, linear: float) -> void:
	_volumes[bus] = clampf(linear, 0.0, 1.0)
	_apply_volume(bus)
	save_settings()
	settings_changed.emit()


# --- Music ----------------------------------------------------------------------

## True when a music track ships with the game (the Settings panel shows a Music slider only then).
func has_music() -> bool:
	return ResourceLoader.exists(MUSIC_PATH)


## Starts the music loop if there is one and it is not playing (called from a user click, which is
## what lets a browser start audio). No track: nothing happens.
func ensure_music() -> void:
	if _music.playing:
		return
	if _music.stream == null:
		_start_music()
	elif not _music.playing:
		_music.play()


func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(settings_path) == OK:
		for bus: StringName in DEFAULT_VOLUME:
			_volumes[bus] = clampf(float(cfg.get_value("audio", String(bus).to_lower(), DEFAULT_VOLUME[bus])), 0.0, 1.0)
		_muted = bool(cfg.get_value("audio", "muted", false))
	else:
		_volumes = DEFAULT_VOLUME.duplicate()
		_muted = false
	for bus: StringName in _volumes:
		_apply_volume(bus)
	AudioServer.set_bus_mute(0, _muted)


func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.load(settings_path)  # keep any other sections
	for bus: StringName in _volumes:
		cfg.set_value("audio", String(bus).to_lower(), _volumes[bus])
	cfg.set_value("audio", "muted", _muted)
	cfg.save(settings_path)


# --- Internals ----------------------------------------------------------------

func _apply_volume(bus: StringName) -> void:
	var index: int = AudioServer.get_bus_index(bus)
	if index >= 0:
		AudioServer.set_bus_volume_db(index, linear_to_db(maxf(get_volume(bus), 0.0001)))


func _ensure_bus(bus: StringName) -> void:
	if AudioServer.get_bus_index(bus) >= 0:
		return
	AudioServer.add_bus()
	var index: int = AudioServer.bus_count - 1
	AudioServer.set_bus_name(index, bus)
	AudioServer.set_bus_send(index, &"Master")


func _start_music() -> void:
	if not ResourceLoader.exists(MUSIC_PATH):
		print_verbose("AudioManager: no music at %s." % MUSIC_PATH)
		return
	var stream := load(MUSIC_PATH) as AudioStream
	if stream == null:
		return
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	_music.stream = stream
	_music.play()
