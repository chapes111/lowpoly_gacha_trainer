class_name MapSettings
extends RefCounted
## Minimap preferences, stored in the same settings file as FxSettings (FxSettings.settings_path) under [map]:
## show_minimap (on by default), rotate_minimap (off: north up) and minimap_zoom (an index into ZOOM_METRES).
## The Settings panel and the minimap's own buttons write them; the minimap reads them a few times a second.

const SECTION: String = "map"
## Metres across the minimap at each zoom step.
const ZOOM_METRES: Array[float] = [80.0, 130.0, 200.0, 300.0]
const DEFAULT_ZOOM: int = 1

static var _show: bool = true
static var _rotate: bool = false
static var _zoom: int = DEFAULT_ZOOM
static var _loaded: bool = false


static func shows_minimap() -> bool:
	_ensure()
	return _show


static func set_show_minimap(on: bool) -> void:
	_ensure()
	_show = on
	_save("show_minimap", on)


static func rotates() -> bool:
	_ensure()
	return _rotate


static func set_rotate(on: bool) -> void:
	_ensure()
	_rotate = on
	_save("rotate_minimap", on)


static func zoom() -> int:
	_ensure()
	return _zoom


## Clamped to the zoom steps; returns the new step.
static func set_zoom(step: int) -> int:
	_ensure()
	_zoom = clampi(step, 0, ZOOM_METRES.size() - 1)
	_save("minimap_zoom", _zoom)
	return _zoom


static func zoom_metres() -> float:
	return ZOOM_METRES[zoom()]


static func load_settings() -> void:
	var cfg := ConfigFile.new()
	var ok: bool = cfg.load(FxSettings.settings_path) == OK
	_show = not ok or bool(cfg.get_value(SECTION, "show_minimap", true))
	_rotate = ok and bool(cfg.get_value(SECTION, "rotate_minimap", false))
	_zoom = clampi(int(cfg.get_value(SECTION, "minimap_zoom", DEFAULT_ZOOM)) if ok else DEFAULT_ZOOM, 0, ZOOM_METRES.size() - 1)
	_loaded = true


static func _ensure() -> void:
	if not _loaded:
		load_settings()


static func _save(key: String, value: Variant) -> void:
	var cfg := ConfigFile.new()
	cfg.load(FxSettings.settings_path)  # keep the other sections
	cfg.set_value(SECTION, key, value)
	cfg.save(FxSettings.settings_path)
