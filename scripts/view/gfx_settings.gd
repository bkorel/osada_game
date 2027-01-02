class_name GfxSettings
extends RefCounted
## Три уровня графики из CONCEPT: густота травы и деревьев, тени, дальность,
## сглаживание, масштаб, SSAO/glow и ночные огни. Выбор — в user://settings.cfg.
## «Высокий» — ровно то, что было до настроек.
## Громкость музыки — отдельный ключ, не связана с уровнем графики.

const PATH := "user://settings.cfg"

const LOW := 0
const MED := 1
const HIGH := 2

## Дистанция тени солнца на низком: короче прежних 120 м, тень у героя ещё читается.
const LOW_SUN_SHADOW_DIST := 70.0
const HIGH_SHADOW_SIZE := 4096
const LOW_SHADOW_SIZE := 2048

## Действует сразу после смены, до конца запуска.
static var level := LOW if OS.has_feature("android") else HIGH

## Линейная громкость музыки 0…1; ноль — тишина.
static var music_volume := 0.55

## grass/trees — доля видимых пучков и деревьев; far — дальность камеры;
## scale — масштаб картинки; enemy_shadow — тени огоньков врагов;
## night_lights — сколько огоньков врагов горят сразу (−1 = без потолка);
## fire_mul — множитель числа искр и языков у факела.
const LEVELS := {
	LOW: {
		"grass": 0.35, "trees": 0.45, "sun_shadow": false, "enemy_shadow": false,
		"far": 300.0, "msaa": Viewport.MSAA_DISABLED, "scale": 0.75,
		"ssao": false, "glow": false, "soft_shadows": false,
		"shadow_size": LOW_SHADOW_SIZE, "sun_shadow_dist": LOW_SUN_SHADOW_DIST,
		"night_lights": 6, "fire_mul": 0.4,
	},
	MED: {
		"grass": 0.7, "trees": 1.0, "sun_shadow": true, "enemy_shadow": false,
		"far": 360.0, "msaa": Viewport.MSAA_2X, "scale": 0.85,
		"ssao": true, "glow": true, "soft_shadows": true,
		"shadow_size": HIGH_SHADOW_SIZE, "sun_shadow_dist": 120.0,
		"night_lights": -1, "fire_mul": 1.0,
	},
	HIGH: {
		"grass": 1.0, "trees": 1.0, "sun_shadow": true, "enemy_shadow": true,
		"far": 420.0, "msaa": Viewport.MSAA_2X, "scale": 1.0,
		"ssao": true, "glow": true, "soft_shadows": true,
		"shadow_size": HIGH_SHADOW_SIZE, "sun_shadow_dist": 120.0,
		"night_lights": -1, "fire_mul": 1.0,
	},
}


static func load_from_disk() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) == OK:
		level = clampi(int(cfg.get_value("gfx", "level", level)), LOW, HIGH)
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


## Теневая карта и мягкость — настройки рендера, не узла света.
## На низком 2048 и жёсткий край; на среднем/высоком — как в project.godot (4096, soft medium).
static func apply_render() -> void:
	var cfg: Dictionary = LEVELS[level]
	var size: int = int(cfg["shadow_size"])
	RenderingServer.directional_shadow_atlas_set_size(size, true)
	var quality: int = (
		RenderingServer.SHADOW_QUALITY_HARD
		if not bool(cfg["soft_shadows"])
		else RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM
	)
	RenderingServer.directional_soft_shadow_filter_set_quality(quality)
	RenderingServer.positional_soft_shadow_filter_set_quality(quality)


## SSAO и bloom/glow окружения: на низком выключены и в партии, и на заставке.
static func apply_environment(env: Environment) -> void:
	if env == null:
		return
	var cfg: Dictionary = LEVELS[level]
	var ssao := bool(cfg["ssao"])
	env.ssao_enabled = ssao
	if ssao:
		env.ssao_radius = 1.6
		env.ssao_intensity = 2.2
	var glow := bool(cfg["glow"])
	env.glow_enabled = glow
	if glow:
		# Числа те же, что раньше в game.gd / title_scene.gd; вызывающий может переписать.
		if env.glow_intensity <= 0.0:
			env.glow_intensity = 0.4
		if env.glow_bloom <= 0.0:
			env.glow_bloom = 0.04


## Мягкость и дальность тени солнца на самом источнике.
static func apply_sun(sun: DirectionalLight3D) -> void:
	if sun == null:
		return
	var cfg: Dictionary = LEVELS[level]
	sun.directional_shadow_max_distance = float(cfg["sun_shadow_dist"])
	sun.shadow_blur = 1.4 if bool(cfg["soft_shadows"]) else 0.0


static func grass_density() -> float:
	return LEVELS[level]["grass"]


static func tree_density() -> float:
	return LEVELS[level]["trees"]


static func sun_shadow() -> bool:
	return LEVELS[level]["sun_shadow"]


static func enemy_shadow() -> bool:
	return LEVELS[level]["enemy_shadow"]


static func cam_far() -> float:
	return LEVELS[level]["far"]


## Сколько огоньков врагов одновременно (−1 = все).
static func night_lights() -> int:
	return int(LEVELS[level]["night_lights"])


static func fire_mul() -> float:
	return float(LEVELS[level]["fire_mul"])
