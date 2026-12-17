class_name FxSettings
extends RefCounted
## Visual-effects preferences, stored in user://settings.cfg under [graphics] (not in the save game).
## reduced_effects: no sparks, no chasing or flashing lights (steady glows instead). Toggle in the F1 panel.
## AudioManager writes [audio] to the same file; each side keeps the other's section.

const SECTION: String = "graphics"

## Where settings are read and written. Tests point this somewhere else.
static var settings_path: String = "user://settings.cfg"
static var _reduced: bool = false
static var _loaded: bool = false


static func is_reduced() -> bool:
	if not _loaded:
		load_settings()
	return _reduced


static func set_reduced(on: bool) -> void:
	_reduced = on
	_loaded = true
	var cfg := ConfigFile.new()
	cfg.load(settings_path)  # keep any other sections
	cfg.set_value(SECTION, "reduced_effects", on)
	cfg.save(settings_path)


static func load_settings() -> void:
	var cfg := ConfigFile.new()
	_reduced = cfg.load(settings_path) == OK and bool(cfg.get_value(SECTION, "reduced_effects", false))
	_loaded = true
