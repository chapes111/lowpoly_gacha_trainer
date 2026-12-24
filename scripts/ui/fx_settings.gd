class_name FxSettings
extends RefCounted
## Visual-effects preferences, stored in user://settings.cfg under [graphics] (not in the save game).
## reduced_effects: no sparks or particles, no chasing or flashing lights (steady glows / soft fades instead),
##   shorter summon cinematics. Toggle in the F1 panel.
## skip_summon_cinematics: summons go straight to the result rows. Toggle in the shrine menu or F1.
## outlines: a thin dark outline round characters (the painted look; off by default). Toggle in Settings.
## AudioManager writes [audio] to the same file; each side keeps the other's section.

const SECTION: String = "graphics"

## Where settings are read and written. Tests point this somewhere else.
static var settings_path: String = "user://settings.cfg"
static var _reduced: bool = false
static var _skip_cinematics: bool = false
static var _outlines: bool = false
static var _loaded: bool = false


static func is_reduced() -> bool:
	if not _loaded:
		load_settings()
	return _reduced


static func set_reduced(on: bool) -> void:
	if not _loaded:
		load_settings()
	_reduced = on
	_save("reduced_effects", on)


static func skips_summon_cinematics() -> bool:
	if not _loaded:
		load_settings()
	return _skip_cinematics


static func set_skip_summon_cinematics(on: bool) -> void:
	if not _loaded:
		load_settings()
	_skip_cinematics = on
	_save("skip_summon_cinematics", on)


static func outlines() -> bool:
	if not _loaded:
		load_settings()
	return _outlines


static func set_outlines(on: bool) -> void:
	if not _loaded:
		load_settings()
	_outlines = on
	_save("outlines", on)


static func load_settings() -> void:
	var cfg := ConfigFile.new()
	var ok: bool = cfg.load(settings_path) == OK
	_reduced = ok and bool(cfg.get_value(SECTION, "reduced_effects", false))
	_skip_cinematics = ok and bool(cfg.get_value(SECTION, "skip_summon_cinematics", false))
	_outlines = ok and bool(cfg.get_value(SECTION, "outlines", false))
	_loaded = true


static func _save(key: String, value: bool) -> void:
	var cfg := ConfigFile.new()
	cfg.load(settings_path)  # keep any other sections
	cfg.set_value(SECTION, key, value)
	cfg.save(settings_path)
