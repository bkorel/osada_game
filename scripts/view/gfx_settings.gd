class_name GfxSettings
extends RefCounted
## Три уровня графики из CONCEPT: густота травы, тени, дальность прорисовки,
## сглаживание и масштаб картинки. Выбор запоминается в user://settings.cfg.
## «Высокий» — ровно то, что было до настроек.
## Громкость музыки — отдельный ключ, не связана с уровнем графики.

const PATH := "user://settings.cfg"

const LOW := 0
const MED := 1
const HIGH := 2

## Действует сразу после смены, до конца запуска.
static var level := HIGH

## Линейная громкость музыки 0…1; ноль — тишина.
static var music_volume := 0.55

## grass — доля видимых пучков; far — дальность камеры; scale — масштаб картинки;
## enemy_shadow — тени огоньков врагов, самые дорогие.
const LEVELS := {
	LOW: {"grass": 0.35, "sun_shadow": false, "enemy_shadow": false, "far": 300.0, "msaa": Viewport.MSAA_DISABLED, "scale": 0.75},
	MED: {"grass": 0.7, "sun_shadow": true, "enemy_shadow": false, "far": 360.0, "msaa": Viewport.MSAA_2X, "scale": 0.85},
	HIGH: {"grass": 1.0, "sun_shadow": true, "enemy_shadow": true, "far": 420.0, "msaa": Viewport.MSAA_2X, "scale": 1.0},
}


static func load_from_disk() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) == OK:
		level = clampi(int(cfg.get_value("gfx", "level", HIGH)), LOW, HIGH)
		music_volume = clampf(float(cfg.get_value("audio", "music", 0.55)), 0.0, 1.0)


## Выбор в меню: действует сразу и пишется на диск.
static func set_level(value: int) -> void:
	level = clampi(value, LOW, HIGH)
	_save()


## Ползунок музыки: сразу и на диск. Ноль выключает.
static func set_music_volume(value: float) -> void:
	music_volume = clampf(value, 0.0, 1.0)
	_save()


static func _save() -> void:
	var cfg := ConfigFile.new()
	cfg.load(PATH)
	cfg.set_value("gfx", "level", level)
	cfg.set_value("audio", "music", music_volume)
	cfg.save(PATH)


## Ключ запуска gfx=… — для проверки, на диск не пишется.
static func set_level_key(key: String) -> void:
	match key:
		"low":
			level = LOW
		"med":
			level = MED
		"high":
			level = HIGH


## Сглаживание и масштаб картинки живут во вьюпорте, партия для них не нужна.
## Ставим только при смене значения: запись scaling_3d_scale = 1.0 до первого
## кадра на Metal вешает ход кадров, если дерево сразу встало на паузу.
static func apply_viewport(vp: Viewport) -> void:
	var cfg: Dictionary = LEVELS[level]
	if vp.msaa_3d != int(cfg["msaa"]):
		vp.msaa_3d = cfg["msaa"]
	var scale: float = float(cfg["scale"])
	if not is_equal_approx(vp.scaling_3d_scale, scale):
		vp.scaling_3d_scale = scale


static func grass_density() -> float:
	return LEVELS[level]["grass"]


static func sun_shadow() -> bool:
	return LEVELS[level]["sun_shadow"]


static func enemy_shadow() -> bool:
	return LEVELS[level]["enemy_shadow"]


static func cam_far() -> float:
	return LEVELS[level]["far"]
