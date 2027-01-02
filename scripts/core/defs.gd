class_name Defs
## Числа и таблицы игры. Всё, что балансируется, лежит здесь.

# Номер этой сборки. Кооп пускает только тех, у кого строка та же.
const VERSION := "0.8.0"


# Пустая строка не равна даже такой же пустой: версии нет — значит, не совпала.
static func versions_match(a: String, b: String) -> bool:
	return a != "" and a == b


# Удалённая новее местной. Куски через точку — числа, недостающий кусок как ноль:
# «0.2» новее «0.1», «0.1.1» новее «0.1». Равные и пустая строка — не новее.
static func version_newer(remote: String, local: String) -> bool:
	if remote == "" or local == "":
		return false
	var ra := remote.split(".")
	var la := local.split(".")
	var n := maxi(ra.size(), la.size())
	for i in n:
		var rs := "0"
		var ls := "0"
		if i < ra.size():
			rs = ra[i]
		if i < la.size():
			ls = la[i]
		# «+1» и «2-beta» — не номер. Пустой кусок тоже.
		if not rs.is_valid_int() or not ls.is_valid_int():
			return false
		if rs.begins_with("+") or rs.begins_with("-") or ls.begins_with("+") or ls.begins_with("-"):
			return false
		var rv := int(rs)
		var lv := int(ls)
		if rv == lv:
			continue
		return rv > lv
	return false


const CELL := 2.0          # размер клетки сетки, м
const GRID := 192          # клеток по стороне карты
const HALF := 192.0        # половина стороны карты, м
const TICK := 1.0 / 30.0   # шаг симуляции
# Сколько симуляции кадр может задолжать. Обычный кадр ~12 мс, хвост плюс кадр
# помещается в два шага. Дальше один долгий поиск ставил бы в этот же кадр ещё несколько.
const TICK_DEBT := TICK * 2.0
const FIELD_CELLS := 3400  # клеток обхода поля врагов за тик; от часов ход не зависит
const WOOD_CELLS := 640    # клеток обхода поля огненных лучников за тик; клетка тут дороже (8 соседей с проверками)

# Замок. Наружная стена идёт по линии ±WALL, цитадель — по линии ±KEEP.
const WALL := 25.0
const KEEP := 11.0
const WALL_TOP := 4.44
const WALL2_TOP := 6.66
const WALL2_CREST := WALL2_TOP + 1.6  # гребень над боевым ходом
# Внешнее кольцо. Линия дальше башен (их клетки доходят до 27) и внутри круга,
# который замок уже очистил: места не зависят от зерна и не сдвигают рощи.
const RING := 29.0
# За северным рвом оставляем проход для рабочих и свободный выход от ворот.
const FARM_CENTERS := [Vector2(-20, -41), Vector2(20, -41)]
const FARM_HALF := Vector2(4, 3)
const RING_HP := 640.0
const RING_GATE_HP := 260.0
# Дороже целого сегмента нынешней стены: тот чинится тридцатью камнями (900 / 30).
const RING_COST := {"stone": 80, "wood": 40}
const RING_MOAT_SLOW := 0.5
const RING_MOAT_DEPTH := 2
const RING_SHALLOWS_COST := {"wood": 20, "stone": 25}
const RING_CLIFF_COST := {"wood": 30, "stone": 45}
const RING_CLEAR_COST := {"wood": 5, "stone": 8}
const RING_SHALLOWS := 0.62      # метров от поверхности поля до дна
const RING_CLIFF := 3.2
const RING_LOADS := 8            # корзин земли до сквозной переправы
const RING_LOAD_TIME := 1.25
const MASON_LOAD_FACTOR := 2.0
const MASON_REACH := 2.4
const MASON_LIP := 1.0
const RING_WORK_REACH := 1.65
const RING_WORK_SEEK := 8.0
const RING_BREACH_PEN := 330     # уже отсыпанный проход к целой стене
# Выше обхода к пустой стороне: иначе враг бьёт ворота кольца, хотя сбоку дыра.
const RING_GATE_PEN := 1400
const TOWER_TOP := 8.5
const GATE_TOWER_TOP := 9.92
const DISMOUNT_DISTANCE := 5.2
const SANCTUARY := Vector3(0, 0, 2)
const HERO_SPAWN := Vector3(0, 0, 7.5)
const HERO_SPAWN_OFFSET := 1.4  # от оси ворот, с запасом для плеч обоих героев

const RES := ["wood", "stone", "iron", "crystal", "food"]
const RES_NAME := {"wood": "Дерево", "stone": "Камень", "iron": "Железо", "crystal": "Кристаллы", "food": "Еда"}
const RES_COLOR := {"wood": Color(0.72, 0.5, 0.28), "stone": Color(0.72, 0.72, 0.7), "iron": Color(0.55, 0.62, 0.72), "crystal": Color(0.45, 0.9, 1.0), "food": Color(0.95, 0.78, 0.28)}
# Стартового запаса хватает на командира и пятерых мечников даже без урожая.
const START_STOCK := {"wood": 30, "stone": 20, "iron": 0, "crystal": 0, "food": 26}
# За обычный день с двумя полями получаем 39 еды, с одним — 26. Огород даёт 13, хватит вернуть командира и мечника.
const FOOD_EVERY := 10.0
const GARDEN_FOOD := 1
const FARM_FOOD := 1
const BERRY_PER_SIDE := 2
const BERRY_FOOD := 6
const MEAL_COST := {"food": 40}
const HEARTY_HP_BONUS := 0.20
const SOUP_EVERY := 5.0
const SOUP_HEAL := 0.02
const FARM_RESTORE := {"wood": 4}
const FARM_FIRE_REACH := 1.5
const FARM_FIRE := {"time": 4.0, "dps": 40.0}

# Сутки
const FIRST_DAY := 100.0
const DAY_LEN := 130.0
const SCOUT_REPORT := 28.0     # доклад дозора: когда до конца дня осталось столько секунд
const BELL_BEFORE := 20.0      # колокол, когда до ночи осталось столько секунд
const HORN_BEFORE := 6.0       # столько секунд остаётся до ночи после рога
const NIGHT_MIN := 25.0
const NIGHT_MAX := 300.0       # предел ночи: неубитые отступают на базу и вернутся завтра
const NIGHTS := 20

# Четыре главы по пять дней. Все подарки поступают на склад только за завершённое дело.
const CHAPTER_DAYS := 5
const TALE_REACH := 6.0
const TALE_WALL_GUARD := 10
const TALE_GATE_GUARD := 20
const TALE_REWARDS := [
	[{"food": 16}, {"wood": 18}],
	[{"iron": 8}, {"stone": 18}],
	[{"food": 30}, {"crystal": 3}],
	[{"crystal": 4}, {"iron": 15}],
]
const ENCOUNTER_START := 2
const ENCOUNTER_SPAN := 2
const ENCOUNTER_REWARDS := [
	[{"wood": 15}, {"food": 12}],
	[{"stone": 12}, {"crystal": 2}],
	[{"iron": 6}, {"wood": 14}],
	[{"food": 16}, {"stone": 14}],
]

# Обоз. Груз зависит от решения в главе, состав засады — от дороги.
const ESCORT_SPEED := 2.6
const ESCORT_REACH := 5.0
const ESCORT_BYPASS := 5  # клеток от места схода с дороги
const ESCORT_HP := 140.0
const ESCORT_RADIUS := 0.8
const ESCORT_ATTACK_FROM := 5.0
const ESCORT_GOODS := [
	[{"food": 10}, {"wood": 10}],
	[{"iron": 5}, {"stone": 12}],
	[{"food": 14}, {"iron": 6}],
	[{"wood": 16}, {"crystal": 2}],
]
const ESCORT_RAIDERS := [
	[["goblin", "goblin", "goblin"], ["goblin"]],
	[["knight", "torchbearer", "torchbearer"], ["torchbearer", "torchbearer"]],
	[["wolf", "wolf", "wolf", "wolf"], ["wolf", "wolf"]],
	[["zombie", "skeleton", "skeleton", "skeleton"], ["skeleton", "skeleton", "skeleton"]],
]
const CORPSE_TIME := 30.0      # труп лежит и может встать, секунд

# Герой
const HERO_HP := 120.0
# Лесные дела. Клетки ищем в существующих дальних рощах, без новых преград.
const WILD_ROUTE_CELLS := 192  # верхняя граница поиска подхода за тик
const WILD_REACH := 2.5
const WILD_TREE_RANGE := 10.0
const WILD_CLEARING := 5.5     # предпочитаем просветы между кронами
const WILD_CANOPY := 4.5
const WILD_TRAIL_OFFSETS := [[0.77, 0.0, -0.77], [0.0], [0.85, -0.85]]
const WILD_MIN_TREES := 3
const WILD_DEPTH := 0.86
const WILD_TRAIL_MIN := 9.0
const WILD_ALTAR_MIN := 18.0
const WILD_SPAWN := 5.0
const WILD_ARENA := 18.0
const WILD_HEART_HP := 108.0
const WILD_HEART_RADIUS := 0.85
const WILD_PACK := [["wolf"], ["goblin", "goblin", "goblin"]]
const WILD_WALK := 10
const WILD_STEP_LIMIT := 7.0  # с запасом на рывок и несколько сетевых шагов за тик
const WILD_SWORD := 6.0
const WILD_BOLT := 6.0
const WILD_HEALTH := 24.0
const WILD_DODGE := 0.25
const WILD_GUARD := 10
const WILD_REGEN := 2.0

const FLAG_BASE := 2
const FLAG_POST := Vector3(157, 0, -15)
const FLAG_SITE := Vector3(135, 0, -3)
const FLAG_REACH := 2.5
const FLAG_SIGHT := 8.0
const FLAG_FOOT := ["knight", "crossbowman"]
const FLAG_LIMIT := 3
const FLAG_SHARE := 0.5
const FLAG_DEPLOY := 3.5
const FLAG_WAIT := 9.0
const FLAG_TIMEOUT := 25.0

# Один трофей на двоих. Между героем и осью остаётся длина оглобель.
const TROPHY_GUARDS := ["knight", "crossbowman", "knight"]
const BELL_CAP := 2
const BELL_GUARDS := 2
const BELL_REACH := 2.5
const BELL_GAP := 4.0
const BELL_OFFSET := 4.0
const TROPHY_REACH := 2.5
const TROPHY_SHAFT := 1.6
const TROPHY_RADIUS := 4.5
const TROPHY_CLEARANCE := 7.0   # при гибели орудия на стене ищем обломки за рвом

const HERO_SPEED := 8.2
const HERO_RADIUS := 0.45
const HERO_DETOUR := 4.0      # до края ближайшей преграды, м
const HERO_GATE_SLIDE := 0.15   # максимальная боковая поправка у косяка, м
const HERO_SIGHT_DAY := 24.0
const HERO_SIGHT_NIGHT := 15.0
const HERO_SIGHT_MOUNT := 2.0     # у орудия круг обзора во столько раз шире
const HERO_CARRY := 30
const HERO_CARRY_STORE := 60
const DEPOT_NEAR := 8.0           # от центра до дерева, валуна или залежи камня и железа
const DEPOT_GAP := 10.0           # в том числе до руин
const DEPOT_RESTORE := {"wood": 6}
const HERO_RESPAWN := 9.0
const INFIRMARY_RESPAWN_MUL := 0.5 # лазарет: множитель времени возрождения
const REVIVE_REACH := 2.2          # «рядом» для подъёма лежащего напарника, м
const REVIVE_MUL := 4.0            # во столько раз быстрее идёт таймер, пока живой герой держит E рядом с лежащим
const HERO_REGEN := 4.0           # в замке, ед/с
const INFIRMARY_REGEN_MUL := 3.0  # лазарет: множитель лечения в замке
const SWORD_DMG := 26.0
const FORGE_DMG_MUL := 1.4        # кузница: множитель урона героя (меч и арбалет)
# Оружие войска в кузнице: три ветки × 2 уровня, независимы от ножей.
# Индекс 0 — без покупки; 1 и 2 — купленные ступени. Растёт только урон роли.
# Pierce мушкета и урон героя / магов / расчёта не трогаем.
const FORGE_ARMS_MUL := [1.0, 1.25, 1.5]
const FORGE_ARMS := {
	"sword": [
		{"wood": 25, "iron": 15},
		{"wood": 40, "stone": 20, "iron": 25},
	],
	"bow": [
		{"wood": 20, "iron": 12},
		{"wood": 35, "stone": 15, "iron": 20},
	],
	"musket": [
		{"wood": 15, "iron": 18},
		{"wood": 25, "stone": 10, "iron": 30},
	],
}
const FORGE_ARMS_NAME := {
	"sword": "Мечи",
	"bow": "Луки",
	"musket": "Мушкеты",
}
const SWORD_RANGE := 2.9
const SWORD_ARC := 0.25           # косинус половины дуги удара
const SWORD_CD := 0.42
const SWORD_LIFT := 3.6          # выше этой высоты над землёй меч не достаёт
const BOLT_DMG := 20.0
const BOLT_CD := 0.8
const BOLT_SPEED := 38.0
const BOLT_RANGE := 26.0
# За каждый метр превышения опоры ещё метр по земле, в пределах трети дальности.
const BOW_HEIGHT_GAIN := 1.0
const BOW_HEIGHT_CAP := 0.33
const BOW_HEIGHT_MIN := 0.25     # неровности тропы не должны сбивать прицел
const SHOT_MARGIN := 0.75         # допуск к радиусу цели при наведении и попадании
const SHOT_LIFT := 4.0           # выше этой высоты снаряд не задевает того, кто не летун
# Снаряды. air — летуна в воздухе этот вид достаёт: высота не мешает, путь считается по карте.
# false — как катапульта: выше SWORD_LIFT летун не задет. Чужие снаряды ключ не читают.
# Новый вид оружия — одна строка здесь.
const SHOTS := {
	"yard_ball": {"air": true},
	"bolt": {"air": true},
	"arrow": {"air": true},
	"boulder": {"air": false},
	"fire_arrow": {"air": false},
	# Шар мага летит навесом и летуна в воздухе не задевает.
	"fireball": {"air": false},
	"musket": {"air": true},
	"blob": {"air": false},
	# Импульс заморозки: видимый полёт, chill уже наложен в _loose_frost.
	"frost": {"air": false},
	# Облако лича висит и бьёт людей. Летуна в воздухе не задевает.
	"cloud": {"air": false},
}
const SPLASH_FALLOFF := 0.55     # доля урона взрыва, которая теряется к краю радиуса
const DODGE_CD := 1.6
const DODGE_TIME := 0.28
const DODGE_SPEED := 22.0

# Восемь повышений дают два открытия и по два усиления трёх приёмов.
const HERO_XP_KILL := 10
const HERO_XP_ASSIST := 5
const HERO_LEVEL_XP := [0, 40, 100, 180, 280, 400, 540, 700, 880,
	1100, 1350, 1625, 1925, 2250, 2600, 2975, 3375, 3800]
const HERO_TRAINING_LIMIT := 9
const HERO_POINTS_PER_LEVEL := 1
const MASTERY_POINTS_PER_LEVEL := 1
const MASTERY_NIGHTS := 5  # одно личное очко за столько отражённых штурмов после победы
# Индексы в снимке героя. Шаг ветки — в процентах от базового значения.
const MASTERY := {
	"health": {"index": 0, "title": "Здоровье", "step": 5},
	"damage": {"index": 1, "title": "Урон", "step": 4},
	# Даже с «Порывом» остаётся около двух секунд между веерами.
	"recovery": {"index": 2, "title": "Восстановление приёмов", "step": 6, "limit": 15},
}
const ABILITY_COST := 1
const HERO_GEAR_COST := {"wood": 20, "iron": 12}
const HERO_GEAR := {
	"hero_meshy": ["shield", "blade"],
	"hero_red": ["speed", "power"],
}
const SHIELD_REDUCTION := 0.20
const BLADE_BONUS := 0.25
const SHOT_HASTE := 0.25
const SHOT_BONUS := 0.25

# Личные находки. Опыт позволяет открыть III ступень на ночь раньше.
const RELIC_NIGHTS := [3, 5]
const RELIC_LEVEL := [3, 5]
const RELIC_BRIDGE_OFFSET := 5.0   # от середины к ближнему берегу, в радиусе подбора даже без моста
const RELIC_SPIN_RADIUS := 0.6
const RELIC_COMBO_WINDOW := 0.35
const RELIC_FAN_PAIRS := 1
const RELIC_BOLT_TIME := 0.08
# Значения без дара и на ступенях II–IV. Испытание начинается при выборе дара.
const RELIC_GROUP_HITS := 2   # «Порыв» и «Ливень» считают залпы по группе
const RELIC_GIFTS := {
	"repel": {"title": "Отбой", "text": "Отталкивание круговым ударом · бонус +%s м", "steps": [0.0, 1.0, 1.6, 2.2],
		"goal": 12, "task": "Оттолкни врага круговым ударом"},
	"heart": {"title": "Второе дыхание", "text": "Попадание круговым ударом лечит на %s за взмах", "steps": [0, 6, 10, 14],
		"goal": 6, "task": "Восстанови здоровье круговым ударом"},
	"anvil": {"title": "Наковальня", "text": "Третий удар меча наносит на %s больше урона", "steps": [0, 10, 16, 22],
		"goal": 8, "task": "Попади по врагу третьим ударом меча"},
	"echo": {"title": "Перезвон", "text": "Попади третьим ударом, чтобы сократить откат кругового на %s с", "steps": [0.0, 0.6, 1.0, 1.4],
		"goal": 6, "task": "Сократи откат кругового третьим ударом меча"},
	"barb": {"title": "Шипы", "text": "Каждая стрела веера наносит на %s больше базового урона", "steps": [0, 4, 7, 10],
		"goal": 18, "task": "Попади во врага стрелой веера"},
	"flurry": {"title": "Порыв", "text": "Базовая пауза между веерами короче на %s с", "steps": [0.0, 0.8, 1.3, 1.8],
		"goal": 5, "task": "Задень двух врагов одним веером"},
	"spring": {"title": "Заячья тропа", "text": "Базовая пауза между отскоками короче на %s с", "steps": [0.0, 1.5, 2.5, 3.5],
		"goal": 6, "task": "Попади во врага выстрелом при отскоке"},
	"shower": {"title": "Ливень", "text": "Радиус дождя стрел больше на %s м", "steps": [0.0, 0.8, 1.3, 1.8],
		"goal": 8, "task": "Задень двух врагов одним залпом дождя стрел"},
}

# Личные чары и заряд на ближайшую ночь. Лёд продлевает тот же холод, что у мага.
const ENCHANT_COST := {"crystal": 5}
const SPELL_COST := {"crystal": 8}
const ENCHANT_FIRE_RADIUS := 2.5
const ENCHANT_FIRE_DAMAGE := 10.0
const ENCHANT_ICE_TIME := 2.0
const VOLLEY_LIMIT := 3
const VOLLEY_TIME := 5.0
const VOLLEY_POWER := 0.6       # доля урона огня или длительности холода на стреле лучника
const SPELL_RADIUS := {"meteor": 8.0, "heal": 8.0}
const METEOR_DAMAGE := 160.0
const SPELL_HEAL := 60.0

# Серия и приёмы героев. Место в тройке — номер клавиши минус один.
const COMBO_WINDOW := 0.85
const COMBO_DAMAGE := [1.0, 1.0, 1.5]
const COMBO_PUSH := 0.85
const SWING_DELAY := 0.14
const ABILITY_LOCK := 0.35
const ABILITY_POWER := [0.0, 1.0, 1.1, 1.2]   # урон приёма или ускорение от клича по рангу
const KNIGHT_CD := [5.0, 8.0, 24.0]
const RANGER_CD := [5.0, 8.0, 24.0]
const SPIN_RADIUS := 4.0
const SPIN_DAMAGE := 42.0
const SPIN_PUSH := 1.4
const SHIELD_RANGE := 6.0
const SHIELD_RADIUS := 1.15
const SHIELD_DAMAGE := 34.0
const SHIELD_PUSH := 1.8
const AURA_RADIUS := 9.0
const AURA_TIME := 6.0
const AURA_HASTE := 0.25
const FAN_COUNT := 5
const FAN_ANGLE := 48.0   # полный угол веера в градусах
const FAN_DAMAGE := 18.0
const BACKSTEP_RANGE := 4.5
const BACKSTEP_DAMAGE := 36.0
const RAIN_RANGE := 24.0
const RAIN_RADIUS := 4.5
const RAIN_WAVES := 5
const RAIN_INTERVAL := 0.45
const RAIN_DAMAGE := 16.0
const RAIN_TIME := RAIN_WAVES * RAIN_INTERVAL

# Автоприменение проверяет обстановку перед отправкой обычной команды.
const AUTO_SPIN_MIN := 2
const AUTO_FAN_MIN := 2
const AUTO_RAIN_MIN := 3
const AUTO_DASH_DOT := 0.8660254  # сектор по 30° от направления шага
const AUTO_THREAT_RANGE := 4.0
const AUTO_STEP_HEIGHT := 1.0   # допустимый перепад земли относительно старта

const REACH := 4.2                # дальность взаимодействия
const GATHER_REACH := 3.4         # дальность удара по дереву или залежи
const REPAIR_RATE := 90.0         # ед. прочности в секунду
const REPAIR_PER_RES := 30.0      # ед. прочности за единицу ресурса

# Воронки от взрывов. Глубокая непроходима, работяги засыпают по приказу героя.
const CRATER_UPHILL := 0.8       # скорость пешего при выходе из воронки
const CRATER_AVOID := 0.06       # средняя глубина по девяти отсчётам клетки для обхода, м
const CRATER_PEN := 24           # цена входа при обычном шаге 10
const CRATER_DEEP := 4.0          # глубина в центре клетки, с которой она непроходима, м
const CRATER_FILL_TO := 3.0       # засыпают, пока не станет мельче: запас к порогу проходимости
const CRATER_SHOVEL := 0.3        # сколько земли кидает работяга за черпак, м
const CRATER_SHOVEL_EVERY := 1.2  # секунд между черпаками
const CRATER_FILL_R := 2.0        # радиус засыпки за черпак, м
const CRATER_DIG_REACH := 3.4     # с какого расстояния работяга кидает землю в воронку, м
const CRATER_ORDER_REACH := 4.0   # с какого расстояния от края герой велит засыпать, м

# Орудия на башнях
const GUN_COST := {"wood": 30, "stone": 65, "iron": 24}
const FIELD_COST := {"wood": 22, "iron": 14}
const FIELD_GATE_DEPTH := 10.0
const FIELD_GATE_SIDE := 9.0
const FIELD_SCALE := 0.68
const GRAPE_RANGE := 12.0
const GRAPE_SIDE := 3
const GRAPE_STEP := 7.0
const GRAPE_DAMAGE := 0.75
const BREECH_RETAIN := 0.7
const CANNONS := ["yard_cannon", "field_cannon"]
const GUN_SITES := ["gun_platform", "field_gun"]
const WEAPONS := {
	"field_cannon": {"name": "Полевая пушка", "cost": FIELD_COST, "cd": 2.4, "dmg": 100.0, "speed": 78.0, "range": 28.0, "min": 1.5},
	"yard_cannon": {"name": "Пушка", "cost": GUN_COST, "cd": 3.2, "dmg": 280.0, "speed": 78.0, "range": 72.0, "min": 5.0},
	"ballista": {"name": "Баллиста", "cost": {"wood": 20, "iron": 8}, "cd": 1.1, "dmg": 75.0, "speed": 62.0, "range": 60.0, "pierce": 3},
	# own — с скольких своих в радиусе взрыва расчёт сдвигает точку; shift — длина сдвига, м.
	"catapult": {"name": "Катапульта", "cost": {"wood": 25, "stone": 15, "iron": 10}, "cd": 3.0, "dmg": 110.0, "radius": 4.6, "min": 10.0, "range": 64.0, "own": 2, "shift": 3.2},
}
# Расчёт слабее героя у того же орудия: дольше ждёт и сильнее мажет.
const CREW_CD := 1.8             # во сколько раз дольше перезарядка
const CREW_SPREAD := 2.5         # градусы разброса баллисты в обе стороны
const CREW_SCATTER := 2.5        # метры разброса точки падения катапульты
const CREW_ASIDE := 1.55         # м от центра площадки, когда к орудию встал герой
const AIM_LEAD := 1.0            # доля упреждения своих стрелков: 1 — полное, скорость цели на время полёта

# Строения.
# top — верх для прямых выстрелов, м. Стены и башни его не задают: у стены верх
# зависит от яруса, у башни это площадка. Мост выстрелам не мешает.
const STRUCT := {
	"wall": {"name": "Стена", "hp": 900.0, "repair": "stone"},
	"cwall": {"name": "Стена цитадели", "hp": 1000.0, "repair": "stone"},
	# Слабее наружной стены. Второго яруса нет: это не kind wall, смола и площадки сюда не цепляются.
	"rwall": {"name": "Секция кольца", "hp": RING_HP, "repair": "stone", "cost": RING_COST, "hint": "стена без рва, затем можно выкопать ров", "top": WALL_TOP},
	"rgate": {"name": "Ворота кольца", "hp": RING_GATE_HP, "repair": "wood", "top": 4.2},
	"gate": {"name": "Ворота", "hp": 1500.0, "repair": "wood", "top": 4.7},
	"cdoor": {"name": "Врата цитадели", "hp": 1100.0, "repair": "wood", "top": 4.44},
	"tower": {"name": "Башня", "hp": 0.0},
	"gatetower": {"name": "Надвратная башня", "hp": 0.0},
	"turret": {"name": "Башенка", "hp": 0.0, "top": 10.1},
	"keep": {"name": "Донжон", "hp": 0.0, "top": 18.5},
	# Гнездо на крыше донжона. hp 0 — как сам донжон, враги его не ломают.
	# В начале партии чаши нет. Кристаллы нужны на гнездо, сам грифон стоит еды.
	# cap 1: пока грифон жив, второго нет. every — срок следующего, не пачка за один тик.
	"griffin_nest": {"name": "Гнездо грифона", "hp": 0.0, "cost": {"crystal": 6}, "hint": "один грифон на замок", "train": ["griffin"], "cap": 1, "every": 28.0},
	"sanctuary": {"name": "Камень души", "hp": 1500.0, "top": 4.6},
	"farm": {"name": "Ферма", "hp": 120.0, "repair": "wood"},
	"bridge": {"name": "Мост", "hp": 160.0, "repair": "wood"},
	"workshop": {"name": "Мастерская", "hp": 300.0, "repair": "wood", "cost": {"wood": 40, "stone": 20}, "hint": "открывает орудия на башнях", "top": 4.8},
	# upgrade — ножи работягам, вкладка «Войско». Ярус становится 2 и не сбрасывается, если кузницу разрушили.
	"forge": {"name": "Кузница", "hp": 300.0, "repair": "wood", "cost": {"wood": 30, "stone": 30, "iron": 10}, "hint": "урон героя +40%, второй ярус стен", "top": 4.0, "upgrade": {"wood": 30, "iron": 20}},
	# upgrade — покупка у целого лазарета, клавиша F, один раз. Ярус становится 2
	# и не сбрасывается, если лазарет разрушили и восстановили.
	# train — доктора. До улучшения предел нулевой, круг подготовки пуст.
	# Сколько живых готовить, считает GameState.train_cap: двое на отряд мечников.
	# cap: 0 — до улучшения никого; ключ нужен общему коду слотов, живой предел он не задаёт.
	"infirmary": {"name": "Лазарет", "hp": 300.0, "repair": "wood", "cost": {"wood": 30, "stone": 10, "crystal": 2}, "hint": "возрождение, лечение и доктора после улучшения", "top": 4.2, "train": ["doctor"], "cap": 0, "every": 20.0, "upgrade": {"wood": 40, "stone": 25, "crystal": 1}},
	"storehouse": {"name": "Склад", "hp": 300.0, "repair": "wood", "cost": {"wood": 30}, "hint": "герой несёт вдвое больше", "top": 4.0, "upgrade": {"wood": 40, "stone": 20, "iron": 10}},
	"field_gun": {"name": "Полевая пушка", "hp": 420.0, "repair": "wood", "cost": FIELD_COST, "hint": "у южных ворот сбоку от дороги. С затвором бьёт картечью", "top": 0.18},
	"gun_platform": {"name": "Пушка на помосте", "hp": 780.0, "repair": "stone", "cost": GUN_COST, "hint": "тяжёлое ядро бьёт первую цель. E — за орудие, C — назначить лучника", "top": 9.5},
	"depot": {"name": "Мини-склад", "hp": 160.0, "repair": "wood", "cost": {"wood": 25, "stone": 10}, "hint": "принимает дерево, камень и железо", "top": 2.5},
	# Прочность 350: вышка крепче прежней (было 200) и по-прежнему чинится деревом.
	# upgrade — лёгкий самострел, клавиша F у целой вышки, один раз. Нужна живая
	# мастерская игрока, не мастерская лагеря. Ярус становится 2 и не сбрасывается
	# починкой: покупка лежит на самой вышке. Обзор этой вышки после покупки —
	# WATCH_BOW_SIGHT, у остальных остаётся WATCH_SIGHT.
	"watchtower": {"name": "Дозорная вышка", "hp": 350.0, "repair": "wood", "cost": {"wood": 20}, "hint": "открывает обзор вокруг", "top": 7.8, "upgrade": {"wood": 20, "iron": 10}},
	# Дополнительные роли отдельно от train, чтобы штатный лучник не стал командиром.
	# train — кого готовит, по порядку: первый вид ведёт отряд, пока в этом отряде нет живого.
	# cap — размер одного отряда и предел казармы до улучшения. cap2 — предел после.
	# upgrade — покупка у целой казармы. tier при этом становится 2 и не сбрасывается,
	# если строение разрушили и восстановили: улучшение лежит на самом строении.
	"barracks_sword": {"name": "Казарма мечников", "hp": 400.0, "repair": "wood", "cost": {"wood": 40, "stone": 30}, "hint": "готовит мечников и командира", "top": 4.5, "train": ["commander", "swordsman"], "specialties": ["guardian", "greatsword"], "cap": 6, "cap2": 12, "upgrade": {"wood": 60, "stone": 40, "iron": 15}, "every": 18.0},
	# У лучников два улучшения подряд: cap → cap2 → cap3, upgrade2 — вторая покупка, ярус 3.
	"barracks_bow": {"name": "Казарма лучников", "hp": 350.0, "repair": "wood", "cost": {"wood": 40, "stone": 20}, "hint": "готовит лучников", "top": 5.0, "train": ["archer"], "specialties": ["longbow"], "cap": 6, "cap2": 12, "cap3": 18, "upgrade": {"wood": 50, "stone": 30, "iron": 10}, "upgrade2": {"wood": 80, "stone": 50, "iron": 20}, "every": 18.0},
	# cap без шпиля и с ним один: на шпиль встаёт один из этих трёх, четвёртого нет.
	# upgrade — шпиль, клавиша F, с первого дня. Ярус становится 2 и не сбрасывается,
	# если башню разрушили. Кристаллы — порог: стартового склада на покупку не хватает.
	"mage_tower": {"name": "Башня магов", "hp": 320.0, "repair": "wood", "cost": {"wood": 40, "stone": 20, "crystal": 5}, "hint": "готовит магов", "top": 5.7, "train": ["mage"], "cap": 3, "every": 20.0, "upgrade": {"wood": 20, "stone": 10, "crystal": 4}},
	"barracks_musket": {"name": "Казарма мушкетёров", "hp": 350.0, "repair": "wood", "cost": {"wood": 40, "stone": 15, "iron": 12}, "hint": "готовит мушкетёров, залп прошивает строй", "top": 4.6, "train": ["musketeer"], "cap": 6, "cap2": 10, "upgrade": {"wood": 40, "stone": 20, "iron": 16}, "every": 18.0},
	# cap2 и upgrade — покупка у целой хижины, клавиша F. Ярус становится 2 и не сбрасывается,
	# если хижину разрушили и восстановили: улучшение лежит на самом строении.
	# cap3 и upgrade2 — вторая такая же покупка при ярусе 2, ярус становится 3.
	# forester — четвёртая покупка, та же клавиша, только при ярусе 3. Ярус становится 4
	# и тоже лежит на строении. Дороже первого улучшения: лес возвращает дерево медленно.
	"hut": {"name": "Хижина работяг", "hp": 250.0, "repair": "wood", "cost": {"wood": 30, "stone": 10}, "hint": "работяги носят дерево и камень и чинят стены", "top": 2.4, "train": ["worker"], "cap": 3, "cap2": 6, "cap3": 9, "upgrade": {"wood": 40, "stone": 25}, "upgrade2": {"wood": 60, "stone": 40}, "forester": {"wood": 60, "stone": 35}, "every": 25.0},
	# hp 0 — breakable() ложно: враги не целятся, не жгут и не рушат. blocks площадка не включает, путь не меняется.
	"quarry": {"name": "Каменоломня", "hp": 0.0, "cost": {"wood": 40}, "hint": "камень не кончается, работяги носят его на склад"},
	# Как каменоломня: hp 0 и blocks false — враги не целятся и путь к камню души не меняется.
	"mine": {"name": "Шахта", "hp": 0.0, "cost": {"wood": 50}, "hint": "железо не кончается, работяги носят его на склад"},
	# Постройки баз фракций. Ставит их сама база за свой склад (base_stock):
	# рассвет заканчивает одну с начала списка, днём дома растут параллельно.
	# Герой может только сломать мечом. Поэтому repair и hint нет: чинить их некому,
	# а без repair: "wood" поджигатели и драконы не видят в них деревянную цель.
	"camp_barracks": {"name": "Казарма лагеря", "hp": 400.0, "cost": {"wood": 40, "stone": 25}, "top": 3.2},
	"camp_workshop": {"name": "Мастерская лагеря", "hp": 350.0, "cost": {"wood": 30, "stone": 20, "iron": 15}, "top": 3.0},
	"camp_palisade": {"name": "Частокол", "hp": 250.0, "cost": {"wood": 20}, "top": 2.6},
	# Барак носильщиков кормит склад: каждый живой добавляет CAMP_HAUL_EXTRA носильщиков.
	# Дозорная башня лагеря — не вышка замка: она добавляет волне лёгких стрелков, см. CAMP_BONUS.
	# Дом строителя сам бойцов не даёт: каждый живой прибавляет CAMP_BUILD_EXTRA к дневным стройкам.
	"camp_hauler": {"name": "Барак носильщиков", "hp": 280.0, "cost": {"wood": 25, "stone": 10}, "top": 2.4},
	"camp_watch": {"name": "Дозорная башня лагеря", "hp": 320.0, "cost": {"wood": 25, "stone": 10}, "top": 5.2},
	"camp_builder": {"name": "Дом строителя", "hp": 300.0, "cost": {"wood": 30, "stone": 15}, "top": 2.8},
}
const WALL2_COST := {"stone": 12, "wood": 6, "iron": 4}
const WALL2_HP := 2000.0
# Маг на шпиле. Внешняя грань клетки стены — WALL + 1 (клетка 2 м по линии WALL).
# Точка в 16 м за восточной гранью на широте башни (8, −21) — в 34 м от неё.
# 36 м достаёт эту точку и летуна в воздухе там же. Дворовый маг остаётся на своём range.
const MAGE_SPIRE_RANGE := 36.0
# Палуба над крышей: выше кристалла самой башни (top 5.7), маг читается на шпиле.
const MAGE_SPIRE_TOP := 8.6
const BRIDGE_COST := {"wood": 20}
const BRIDGE_MUSTER := 6.0         # от поломки или гибели обоих до выхода новой пары
const BRIDGE_SIDES := [-1, 1]      # два места по бокам от оси моста
const BRIDGE_BANK := 8.0           # северная кромка моста
const BRIDGE_PLANKS := 16          # досок в проломе, до последней мост закрыт
const BRIDGE_HAMMER := 1.5         # секунд на доску у одного скелета
const BRIDGE_REACH := 9.0          # от середины моста до сухого берега
const BRIDGE_REPATH := 2.0         # повтор, если воронки перекрыли подход
# Готовую стену можно один раз прорубить воротами. Запись — центр сегмента, цена,
# портал на его место и текст подсказки. Створки южных ворот без надвратных башен
# не закрывают сегмент: портал цитадели как раз шириной в один сегмент, 4 м.
const GATE_CUTS := [
	{"at": Vector3(0, 0, -WALL), "cost": {"wood": 60, "stone": 40, "iron": 15}, "model": "cgate", "title": "северные ворота"},
]
const SOUL_HEAL_COST := {"crystal": 1}
const SOUL_HEAL := 300.0
const WATCH_SIGHT := 30.0
# Лёгкий самострел на вышке. Не баллиста замка: один болт, без пробивания и без разлёта.
const WATCH_BOW_SIGHT := 40.0     # обзор этой вышки после покупки, чтобы болт не уходил в туман
const WATCH_BOW_DMG := 40.0
const WATCH_BOW_CD := 2.4         # пауза между выстрелами, с
const WATCH_BOW_RANGE := 40.0
const WATCH_BOW_SPEED := 40.0     # м/с; у баллисты замка 62, это не она
# Кромка, где маска дороги уже гаснет: дальше этого враг не на дороге вышки.
const WATCH_ROAD := 4.6
const TOWER_SIGHT := 30.0         # угловая и надвратная башня замка
const SOLDIER_SIGHT := 14.0       # живой свой солдат или работяга
const CASTLE_SIGHT_DAY := 42.0    # круг из центра замка
const CASTLE_SIGHT_NIGHT := 37.0

# Ресурсные точки: сколько ударов выдерживает, сколько даёт за удар
# и радиус преграды в метрах при масштабе 1 (у конкретной залежи умножается на её масштаб).
# При нулевом радиусе проход свободен. Пролесок даёт добычу только последним
# ударом, саженец лесника до превращения в дерево вообще не рубят.
const NODES := {
	"tree": {"res": "wood", "hits": 5, "gain": 5, "r": 0.50},
	"tree_thin": {"res": "wood", "hits": 3, "gain": 2, "r": 0.0},
	"sapling": {"res": "wood", "hits": 1, "gain": 0, "r": 0.0},
	"stone": {"res": "stone", "hits": 6, "gain": 3, "r": 1.00},
	"rock": {"res": "stone", "hits": 2, "gain": 2, "r": 0.90}, # валуны по всей карте: камня мало, зато рядом
	"iron": {"res": "iron", "hits": 6, "gain": 2, "r": 1.05},
	"crystal": {"res": "crystal", "hits": 3, "gain": 1, "r": 0.85},
	# Домики хуторов дальнего пояса: укрытия, которые герой разбирает мечом, как рубит
	# дерево. За удар дают два ресурса: необязательные res2/gain2 читают только меч
	# героя и подсказка. Работяги и носильщики домики не трогают: их виды перечислены
	# по именам, а не по таблице. name — для подсказки «Разобрать».
	"izba": {"name": "Изба", "res": "wood", "gain": 2, "res2": "stone", "gain2": 1, "hits": 5, "r": 2.10},
	"shed": {"name": "Сарай", "res": "wood", "gain": 2, "res2": "stone", "gain2": 1, "hits": 4, "r": 1.60},
	"barn": {"name": "Амбар", "res": "wood", "gain": 2, "res2": "stone", "gain2": 1, "hits": 6, "r": 2.50},
	# Новые домики хутора (Meshy): тот же разбор на дерево и камень.
	"cottage": {"name": "Хата", "res": "wood", "gain": 2, "res2": "stone", "gain2": 1, "hits": 5, "r": 2.00},
	"smokehouse": {"name": "Коптильня", "res": "wood", "gain": 2, "res2": "stone", "gain2": 1, "hits": 4, "r": 1.70},
	"granary": {"name": "Житница", "res": "wood", "gain": 2, "res2": "stone", "gain2": 1, "hits": 6, "r": 2.30},
}

const THIN_GROUPS := 2       # до двух групп на рощу
const THIN_GROUP_SIZE := 3   # где тесно, оставляем пару

# Лесник. Два саженца в сутки и клетка пропуска между ними: взрослые стволы
# не смыкаются в стену. Створ ворот шире дороги — плечи выхода тоже свободны.
# Ближний край полосы — сразу за толщей стены (±26), дальний — ещё на десяток метров.
const SAPLING_SCALE := 0.35
const PLANTED_SCALE := 1.0
const PLANT_EVERY := 16.0
const PLANT_CAP := 2
const PLANT_NEAR := 26.5
const PLANT_FAR := 38.0
const PLANT_GATE := 8.0
const PLANT_GAP := 3.6
const PLANT_MODELS := ["tree_oak_a", "tree_oak_b", "tree_birch", "tree_pine_a", "tree_pine_b", "tree_willow", "tree_apple"]

# Расчёты бьют слабее по щиту до первой схватки и по наземной Орде у знамени.
# Ручной выстрел героя из того же орудия проходит целиком.
const SHIELD_BEARER_REDUCTION := 0.65
const BANNER_RADIUS := 8.0
const BANNER_REDUCTION := 0.45

# Враги.
#  move: ground — идёт по земле и ломает преграды; climb — перелезает стены; fly — летит.
#  role: melee — бьёт вблизи; hunter — охотится на героев; siege — стреляет по строениям издали;
#        shooter — стреляет по героям; bomber — подрывает преграду и гибнет;
#        healer — держится позади бойцов и лечит раненых союзников;
#        mage — идёт с бойцами и держится позади, как лекарь. Вплотную (не дальше reach
#        плюс радиус цели) не бьёт и не идёт в драку. Дальше этого и до range бросает
#        сгусток навесом по герою, солдату и человеку на башне: стена выстрел не держит.
#        Строения не цель и урона по ним нет.
#        incendiary — жжёт ближайшее живое деревянное строение в range горящей стрелой
#        по дуге. Мосты не цель: по ним идут свои. Нет деревянной цели в range — идёт
#        к замку по полю путей. Деревянных не осталось или путь к ним закрыт — стреляет
#        по героям, как shooter. Герой ближе close и деревянной цели в range нет — тоже по нему.
#  burn — горение: dps (прочности в секунду), time (секунд).
#        Новое попадание ставит срок заново на time, урон в секунду не складывается.
#        Пока горит, dps берётся у того, кто зажёг последним: стрела поджигателя или дыхание дракона.
#  close — дистанция, с которой incendiary стреляет по герою, если деревянной цели в range нет.
#  drake — летун над замком. range — с какой дистанции дышит; scorch — пятно огня вокруг
#        точки прицела: люди и постройки в нём получают удар, деревянное (не мост) ещё горит.
#        perch — садится каждый такой заход, не на каждый; sit — секунд грызёт, потом взлетает.
#        lap — насколько дальше range уходит между заходами; dive — набор и сброс высоты, м/с.
#        Во дворе садится на землю, на гребне стены его достаёт меч с боевого хода.
#  deploy — осадная башня: сама не бьёт ни героев, ни строения. Едет к замку и стыкуется
#        с первой живой наружной стеной на пути (ворота не цель). Если стена уже разрушена
#        и во двор можно въехать, встаёт на линии стен.
#        Цеппелин — тот же role, но летит (move fly, alt). Пока не пересёк наружную стену,
#        сбрасывает бомбы: урон struct, перезарядка cd после сброса, не дальше range, взрыв splash.
#        Снаряд выходит в долю hit анимации attack — кадр, где бочка срывается с борта.
#        За стеной высадка drop. Сбит снаружи — отряд не появляется.
#  drop — высадка башни. crew — кто выходит, по одному в этом порядке; wait — секунд после стыковки
#        до первого; every — секунд между бойцами; leave — секунд после последнего, затем пустая
#        башня разваливается и ночь больше не держит. Пока башня жива, невысаженные сидят внутри:
#        разбитая в пути или во время высадки никого больше не выпускает. Высаженные — обычные
#        враги волны, рассвет ждёт и их.
#  heal — лечение лекаря: hp за раз, range (м), every (с). Нет раненых в радиусе — заряд не тратится.
#  rear — ждёт, если в этом радиусе нет бойца ближе к цели; gap — не подходит к переднему ближе, м;
#        lone — секунд без своего дела, после которых идёт сам, но не обгоняет переднего.
#        Лекарю дело — раненый рядом, и дальше он бьёт сам. Магу — цель в range, и дальше он только догоняет строй.
#  light — свой свет на кости: bone, off (смещение от кости в осях фигуры: вверх +Y, вперёд −Z; поворачивается вместе с ней), color, range,
#          atten, day и night (яркость), flick (hz, base, a, b, k: base + a·sin(ωt) + b·sin(k·ωt)).
#          shadow: false — тень этому свету не нужна (огонёк у самого тела: тень от своей же фигуры съест половину пятна).
#          fire — необязательный огонь в тех же осях, что off. kind: "flame" — языки и искры, "sparks" — только искры (фитиль).
#          at — точки, где горит.
#  bar — полоска здоровья видна всегда, ещё до первого попадания.
#  big — крупный: на подходе держит боковой зазор WAVE_SEP_BIG, чтобы валун катапульты
#        не накрывал двоих сразу. У стены и во дворе строй гаснет, зазор не держится.
#  struct — урон строениям за удар, dmg — урон героям, hit — доля анимации атаки, когда наносится удар.
#  swarm — радиус круга стаи вокруг цели, м. Нет ключа — летун идёт прямо в цель.
#        Виверна этот ключ не берёт: круг у цели съел бы удар. Её разводит WYVERN_GAP.
#  per_dir — вид есть в составе ночи: по одному в каждое направление волны, эти места забираются из бюджета раньше случайного набора.
#  lob — глыба летит навесом через стену, не прямой наводкой. В range сначала человек
#        на стене или башне, иначе первая преграда на пути, как у тролля без этого ключа.
#        Ближе reach — обычный удар, броска нет. Рост полоски и фигуры — поле h, не отдельное число.
#  crystals — сколько кристаллов остаётся на земле, когда существо убито. Нет ключа — ничего.
#        Циклоп — 3, дракон — 5, ледяной дракон — 4.
#  vamp — пьёт людей и лечится долей выпитого (sip). К человеку за стеной летит мышью:
#        bat — скорость, alt и dive — высота, land — садится, когда уже близко. Стены не грызёт.
#  wolf — вурдалак. speed — волчий бег, reach — меч стоя. wolf.reach короче, пока бежит.
#  back — стрелок не лезет в стену, если она уже в range: стоит и стреляет.
#  lich — маг сзади. cloud: dps по людям, hang секунд висит, splash радиус. Стену не бьёт и не жжёт.
#  raiser — некромант не дерётся. raise: range, every, cap живых поднятых, big из них крупных, p шанс крупного.
#        mob и rare — кем встаёт обычный и крупный труп. Окно подъёма — CORPSE_TIME.
#  frost — холод ледяного дракона: slow доля скорости, time секунд. Дерево не загорается.
#  raise: "never" — этот труп не встаёт. Нет ключа — обычный. Крупный — у кого есть кристаллы.
# Цвет и мерцание факела общие: гоблин, факелоносец и осадные машины.
const TORCH_COLOR := Color(1.0, 0.6, 0.26)
const TORCH_FLICK := {"hz": 13.0, "base": 0.86, "a": 0.1, "b": 0.06, "k": 2.7}
# Носильщики лагерей. Одна фигура на все базы. Ночь склад не тратит,
# недостающих восполняет следующее утро. Дальше HAUL_REACH от ворот не ищем:
# иначе дорога ведёт через замок.
const HAULERS := 3
# Живой барак носильщиков. Складывается: два барака — это +4 к утреннему пополнению.
const CAMP_HAUL_EXTRA := 2
const HAUL_CARRY := 8
const HAUL_WOOD_GAIN := 3  # темп снабжения баз не зависит от рубки героев и работяг
const HAUL_STRIKE := 1.8
const HAUL_REACH := 120.0
const HAUL_PIT := 18.0
const HAUL_CAMP := 20.0
# Осадный в толпе: столько секунд без метра хода — и он бросает в ближайшую постройку.
const SIEGE_STALL := 3.0
const ENEMY_BALL_SPEED := 46.0
const ENEMY_BALL_STEP := 0.25    # четыре пробы на метр сетки высот
const CANNON_MUZZLE_HEIGHT := 1.55
const CANNON_MUZZLE_FRONT := 2.2
const CANNON_TURN := 1.65        # радиан в секунду при наводке
const CANNON_SEEK := 0.35        # интервал поиска новой линии огня на марше
# Полная телега — залп всей батареи. Рыцари входят в бюджет ночи.
const POWDER_GUARDS := 2
const POWDER_TRAIL := 4.8
const POWDER_ESCORT := 2.4
const POWDER_PATROL := 1.6     # обход от передка до задней оси
const POWDER_CIRCUIT := 8.0
const POWDER_CHASE := 1.85
const POWDER_TOW := 0.65
const POWDER_BODY := 1.05
const POWDER_RADIUS := 3.2
const POWDER_DAMAGE := 36.0
const POWDER_CRATER := 2.8
const POWDER_DEPTH := 0.85
const POWDER_MAX := 3
const POWDER_RELOAD := 0.10

const BATTERY_MIN := 2
const BATTERY_MAX := 3
const BATTERY_GAP := 4.2
const BATTERY_SEARCH := 6        # радиус поиска свободного выхода, в клетках
const BURROW_DIG := 6.0          # окно перехвата, пока сколопендра ещё на поверхности
const BURROW_TRAVEL := 3.0
const BURROW_DEPTH := 3.5
const BURROW_WINDOW := 8.0
const BURROW_INTERVAL := 1.65
const BURROW_PACK := 2
const BURROW_SPREAD := 6.6
const BURROW_TRAIL := 3.0
const BURROW_WAIT := 0.6
const BURROW_SEEK := 10.0
const BURROW_RETRY := 0.7
const BURROW_TIMEOUT := 8.0
const BURROW_TOUCH := 1.25
const BURROW_OUT := 4.0
const BURROW_IN := 4.0
const BURROW_REACH := 3.0
# Подход волны. Пешие melee/shooter/incendiary (не machine) держат зазор больше тела,
# чтобы взмах меча и валун не накрывали всю пачку. Машины, летуны и тыл (rear) — как раньше.
const WAVE_SEP := 2.2          # желаемый зазор между центрами пеших соседей сбоку, м
# Зазор крупных (ключ big) на подходе, тоже боковой. Радиус взрыва катапульты 4.6:
# больше — и валун, упавший по одному, центр соседа не цепляет. Строй на подходе
# тянет к воротам, держим равновесие с запасом.
const WAVE_SEP_BIG := 6.5
const WAVE_PACE_RAD := 28.0    # радиус, в котором «свои» считаются для темпа, м
const WAVE_PACE_LEAD := 8.0    # опережение хвоста, с которого передний тормозит, м
const WAVE_PACE_MIN := 0.55    # доля скорости при полном опережении (не ноль)
const WAVE_FLANK_MIN := 6      # с стольких пеших в направлении часть уходит к соседней стороне
const WAVE_FLANK_SPAN := 12.0  # смещение точки подхода вдоль стены, м
const WAVE_FORM_RING := 8.0    # ближе этого к кольцу стены строй гаснет: удар и боковой шаг
const WAVE_TAIL := 4           # первых пеших волны на героя снаружи стен
# Виверны в воздухе, не пеший WAVE_SEP. Без зазора пачка сходится в точку, и болт
# баллисты (пробивает троих) задевает всех сразу. Центры соседних на подходе, м.
const WYVERN_GAP := 4.5
const WYVERN_ADVANCE := 0.35   # сохраняем сближение даже на дальнем краю стаи
const OATH_RESCUES := 3
const OATH_REACH := 3.0
const WEB_TIME := 6.0
const WEB_CD := 9.0
const WEB_GRACE := 3.0
const WEB_RANGE := 7.0
const WEB_RADIUS := 0.8
const PHOENIX_NEST_RADIUS := 1.5
const PHOENIX_FALL := 0.8
const PHOENIX_HATCH := 8.0
const PHOENIX_EGG_HP := 96.0
const PHOENIX_RISE := 0.55
const PHOENIX_HEAT := 8.0
const PHOENIX_SEEK := 0.35
const PHOENIX_CLIMB := 8.0
const DECOY_COST := {"wood": 15}
const DECOY_POS := Vector3(-0.8, 0, 17)
const DECOY_REACH := 2.8
const DECOY_BURN := 8.0
const DECOY_HOLD := 5.0

const ENEMIES := {
	"goblin": {"h": 1.3, "name": "Гоблин", "faction": "horde", "hp": 34.0, "speed": 5.4, "r": 0.4, "dmg": 6.0, "struct": 5.0, "cd": 0.85, "reach": 1.5, "hit": 0.43, "alen": 0.45, "pace": 2.0, "move": "ground", "role": "melee", "cost": 1.0, "wood_bonus": 1.6, "light": {"bone": "hand_l", "off": Vector3(0, 0.45, 0), "color": TORCH_COLOR, "range": 9.0, "atten": 1.3, "day": 0.5, "night": 2.4, "flick": TORCH_FLICK, "fire": {"kind": "flame", "at": [Vector3(0, 0.45, 0)]}}},
	"orc": {"h": 2.1, "name": "Орк", "faction": "horde", "hp": 100.0, "speed": 3.5, "r": 0.55, "dmg": 14.0, "struct": 16.0, "cd": 1.2, "reach": 1.9, "hit": 0.5, "alen": 0.67, "pace": 1.7, "move": "ground", "role": "melee", "cost": 2.5},
	"troll": {"h": 3.0, "name": "Тролль", "faction": "horde", "hp": 280.0, "speed": 2.5, "r": 0.9, "dmg": 26.0, "struct": 60.0, "cd": 4.2, "reach": 2.6, "hit": 0.5, "alen": 1.27, "pace": 2.07, "move": "ground", "role": "siege", "range": 24.0, "shot": "boulder", "splash": 2.6, "cost": 8.0, "big": true, "anim_attack": "throw", "bar": true, "crystals": 1},
	"ogre": {"h": 3.9, "name": "Огр", "faction": "horde", "hp": 560.0, "speed": 2.0, "r": 1.2, "dmg": 40.0, "struct": 95.0, "cd": 2.3, "reach": 3.0, "hit": 0.5, "alen": 1.13, "pace": 1.48, "move": "ground", "role": "melee", "cost": 14.0, "big": true, "bar": true, "crystals": 2},
	"cyclops": {"h": 5.5, "name": "Циклоп", "faction": "horde", "hp": 900.0, "speed": 1.6, "r": 1.35, "dmg": 34.0, "struct": 100.0, "cd": 5.0, "reach": 3.5, "hit": 32.0 / 48.0, "alen": 1.6, "pace": 1.2, "move": "ground", "role": "siege", "range": 36.0, "shot": "boulder", "splash": 3.2, "lob": true, "cost": 26.0, "big": true, "anim_attack": "throw", "bar": true, "crystals": 3},
	"shaman": {"h": 1.9, "name": "Шаман", "faction": "horde", "hp": 70.0, "speed": 3.4, "r": 0.45, "dmg": 8.0, "struct": 4.0, "cd": 1.2, "reach": 1.7, "hit": 0.5, "alen": 0.67, "pace": 1.7, "move": "ground", "role": "healer", "cost": 5.0, "heal": {"hp": 16.0, "range": 7.0, "every": 3.0}, "rear": 10.0, "gap": 4.0, "lone": 8.0, "light": {"bone": "hand_r", "shadow": false, "off": Vector3(0, 1.05, -0.2), "color": Color(0.28, 0.95, 0.38), "range": 7.0, "atten": 1.6, "day": 0.3, "night": 1.6, "flick": {"hz": 1.6, "base": 0.92, "a": 0.08, "b": 0.0, "k": 2.0}}},
	"wolf": {"h": 1.3, "name": "Лютоволк", "faction": "beasts", "hp": 48.0, "speed": 7.6, "r": 0.55, "dmg": 9.0, "struct": 3.0, "cd": 0.85, "reach": 1.8, "hit": 0.6, "alen": 0.55, "pace": 3.5, "move": "ground", "role": "hunter", "cost": 1.5},
	"spider": {"h": 1.5, "name": "Паук", "faction": "beasts", "hp": 75.0, "speed": 4.8, "r": 0.8, "dmg": 12.0, "struct": 10.0, "cd": 1.1, "reach": 2.1, "hit": 0.58, "alen": 0.7, "pace": 2.0, "move": "climb", "role": "melee", "cost": 3.0},
	"wyvern": {"h": 2.0, "name": "Виверна", "faction": "beasts", "hp": 170.0, "speed": 6.5, "r": 1.3, "dmg": 16.0, "struct": 22.0, "cd": 2.2, "reach": 3.0, "hit": 0.5, "alen": 0.8, "pace": 6.5, "move": "fly", "role": "hunter", "cost": 9.0, "alt": 7.0, "bar": true, "crystals": 1},
	"bat": {"h": 0.9, "name": "Нетопырь", "faction": "beasts", "hp": 18.0, "speed": 8.5, "r": 0.4, "dmg": 4.0, "struct": 1.0, "cd": 0.9, "reach": 1.6, "hit": 0.45, "alen": 0.45, "pace": 3.5, "move": "fly", "role": "hunter", "cost": 0.8, "alt": 4.0, "swarm": 2.0},
	"dragon": {"h": 3.6, "name": "Дракон", "faction": "beasts", "hp": 2400.0, "speed": 7.2, "r": 1.9, "dmg": 30.0, "struct": 40.0, "cd": 2.2, "reach": 4.2, "hit": 20.0 / 42.0, "alen": 42.0 / 30.0, "pace": 7.2, "move": "fly", "role": "drake", "cost": 80.0, "alt": 11.0, "range": 16.0, "scorch": 8.0, "perch": 3, "sit": 9.0, "lap": 14.0, "dive": 8.0, "burn": {"dps": 6.0, "time": 6.0}, "bar": true, "crystals": 5},
	"knight": {"h": 2.0, "name": "Рыцарь", "faction": "humans", "hp": 130.0, "speed": 3.1, "r": 0.5, "dmg": 16.0, "struct": 13.0, "cd": 1.15, "reach": 1.9, "hit": 0.45, "alen": 0.67, "pace": 1.16, "move": "ground", "role": "melee", "cost": 3.0, "armor": 0.5},
	"crossbowman": {"h": 1.9, "name": "Арбалетчик", "faction": "humans", "hp": 58.0, "speed": 3.3, "r": 0.45, "dmg": 9.0, "struct": 5.0, "cd": 2.3, "reach": 1.6, "hit": 0.33, "alen": 1.0, "pace": 1.11, "move": "ground", "role": "shooter", "range": 19.0, "shot": "arrow", "cost": 2.5},
	"fire_archer": {"h": 1.9, "name": "Огненный лучник", "faction": "humans", "hp": 55.0, "speed": 3.3, "r": 0.45, "dmg": 8.0, "struct": 10.0, "cd": 2.8, "reach": 1.6, "hit": 16.0 / 30.0, "alen": 1.15, "pace": 1.11, "move": "ground", "role": "incendiary", "range": 24.0, "shot": "fire_arrow", "close": 8.0, "burn": {"dps": 4.0, "time": 5.0}, "cost": 3.5, "light": {"bone": "hand_r", "off": Vector3(0.01, -0.05, -0.64), "color": TORCH_COLOR, "range": 5.0, "atten": 1.45, "day": 0.28, "night": 1.4, "flick": TORCH_FLICK, "fire": {"kind": "flame", "at": [Vector3(0.01, -0.05, -0.64)]}}},
	"torchbearer": {"h": 1.8, "name": "Факелоносец", "faction": "humans", "hp": 50.0, "speed": 3.2, "r": 0.45, "dmg": 7.0, "struct": 6.0, "cd": 1.0, "reach": 1.6, "hit": 0.33, "alen": 1.0, "pace": 1.06, "move": "ground", "role": "melee", "cost": 1.5, "wood_bonus": 1.6, "per_dir": true, "light": {"bone": "hand_l", "off": Vector3(0, 0.45, 0), "color": TORCH_COLOR, "range": 9.0, "atten": 1.3, "day": 0.5, "night": 2.4, "flick": TORCH_FLICK, "fire": {"kind": "flame", "at": [Vector3(0, 0.45, 0)]}}},
	"sapper": {"h": 1.7, "name": "Сапёр", "faction": "humans", "hp": 42.0, "speed": 5.6, "r": 0.45, "dmg": 30.0, "struct": 240.0, "cd": 1.2, "reach": 1.8, "hit": 0.35, "alen": 1.13, "pace": 3.0, "move": "ground", "role": "bomber", "splash": 3.6, "cost": 4.0, "light": {"bone": "keg", "shadow": false, "off": Vector3(0.15, 0.28, -0.04), "color": Color(1.0, 0.28, 0.05), "range": 5.0, "atten": 1.8, "day": 0.35, "night": 2.8, "flick": {"hz": 32.0, "base": 0.5, "a": 0.38, "b": 0.25, "k": 4.5}, "fire": {"kind": "sparks", "at": [Vector3(0.15, 0.28, -0.04)]}}},
	"trebuchet": {"h": 6.3, "name": "Требушет", "faction": "humans", "hp": 320.0, "speed": 1.4, "r": 1.8, "dmg": 30.0, "struct": 130.0, "cd": 7.0, "reach": 3.0, "hit": 0.3, "alen": 1.4, "pace": 1.0, "move": "ground", "role": "siege", "range": 48.0, "shot": "boulder", "splash": 3.6, "cost": 16.0, "machine": true, "bar": true, "light": {"bone": "frame", "off": Vector3(0, 0.90, -1.86), "color": TORCH_COLOR, "range": 11.0, "atten": 1.3, "day": 0.5, "night": 2.6, "flick": TORCH_FLICK, "fire": {"kind": "flame", "at": [Vector3(0.80, 0.90, -1.86), Vector3(-0.80, 0.90, -1.86)]}}},
	"ram": {"h": 3.6, "name": "Таран", "faction": "humans", "hp": 400.0, "speed": 1.9, "r": 1.5, "dmg": 20.0, "struct": 80.0, "cd": 2.4, "reach": 3.2, "hit": 0.57, "alen": 1.0, "pace": 0.85, "move": "ground", "role": "melee", "cost": 10.0, "machine": true, "bar": true, "light": {"bone": "frame", "off": Vector3(0, 1.92, -2.42), "color": TORCH_COLOR, "range": 11.0, "atten": 1.3, "day": 0.5, "night": 2.6, "flick": TORCH_FLICK, "fire": {"kind": "flame", "at": [Vector3(0.78, 1.92, -2.42), Vector3(-0.78, 1.92, -2.42)]}}},
	"siege_tower": {"h": 7.0, "name": "Осадная башня", "faction": "humans", "hp": 3800.0, "speed": 1.3, "r": 1.8, "dmg": 0.0, "struct": 0.0, "cd": 1.2, "reach": 2.2, "hit": 0.55, "alen": 1.2, "pace": 0.9, "move": "ground", "role": "deploy", "cost": 16.0, "machine": true, "bar": true, "drop": {"crew": ["knight", "knight", "knight", "crossbowman", "crossbowman"], "wait": 2.0, "every": 1.2, "leave": 3.0}, "light": {"bone": "frame", "off": Vector3(0, 4.78, -1.36), "color": TORCH_COLOR, "range": 11.0, "atten": 1.3, "day": 0.5, "night": 2.6, "flick": TORCH_FLICK, "fire": {"kind": "flame", "at": [Vector3(1.02, 4.78, -1.36), Vector3(-1.02, 4.78, -1.36)]}}},
	"zeppelin": {"h": 5.0, "name": "Цеппелин", "faction": "humans", "hp": 1400.0, "speed": 4.8, "r": 3.2, "dmg": 0.0, "struct": 170.0, "cd": 1.6, "reach": 2.0, "hit": 16.0 / 30.0, "alen": 1.0, "pace": 4.8, "move": "fly", "role": "deploy", "range": 20.0, "shot": "boulder", "splash": 2.4, "cost": 22.0, "alt": 12.0, "machine": true, "bar": true, "drop": {"crew": ["knight", "knight", "knight", "knight"], "wait": 1.2, "every": 0.55, "leave": 2.0}},
	# Удар модели — 24 кадра, выпуск на 12-м. Быстрее рыцаря: сзади его держит роль, а не ноги.
	"dark_mage": {"h": 1.9, "name": "Тёмный маг", "faction": "humans", "hp": 70.0, "speed": 3.6, "r": 0.45, "dmg": 22.0, "struct": 0.0, "cd": 3.4, "reach": 1.6, "hit": 12.0 / 24.0, "alen": 24.0 / 30.0, "pace": 1.2, "move": "ground", "role": "mage", "range": 28.0, "shot": "blob", "cost": 6.0, "rear": 10.0, "gap": 4.0, "lone": 8.0},
	"skeleton": {"h": 1.75, "name": "Скелет", "faction": "necropolis", "hp": 45.0, "speed": 4.6, "r": 0.36, "dmg": 5.0, "struct": 8.0, "cd": 0.75, "reach": 1.45, "hit": 0.45, "alen": 0.5, "pace": 2.2, "move": "ground", "role": "melee", "cost": 1.2, "raise": "never"},
	"skel_archer": {"h": 1.75, "name": "Скелет-лучник", "faction": "necropolis", "hp": 36.0, "speed": 3.5, "r": 0.36, "dmg": 7.0, "struct": 4.0, "cd": 1.9, "reach": 1.4, "range": 18.0, "hit": 0.4, "alen": 0.9, "pace": 1.2, "move": "ground", "role": "shooter", "shot": "arrow", "cost": 1.8, "back": true, "raise": "never"},
	"zombie": {"h": 1.85, "name": "Зомби", "faction": "necropolis", "hp": 320.0, "speed": 1.6, "r": 0.5, "dmg": 12.0, "struct": 48.0, "cd": 1.55, "reach": 1.7, "hit": 0.5, "alen": 1.1, "pace": 1.1, "move": "ground", "role": "melee", "cost": 5.0, "bar": true},
	"ghoul": {"h": 1.9, "name": "Вурдалак", "faction": "necropolis", "hp": 96.0, "speed": 6.5, "r": 0.48, "dmg": 15.0, "struct": 12.0, "cd": 1.0, "reach": 2.7, "hit": 0.48, "alen": 0.55, "pace": 2.6, "move": "ground", "role": "melee", "cost": 5.2, "bar": true, "wolf": {"reach": 1.4}},
	"vampire": {"h": 1.9, "name": "Вампир", "faction": "necropolis", "hp": 120.0, "speed": 5.2, "r": 0.42, "dmg": 18.0, "struct": 0.0, "cd": 1.15, "reach": 1.65, "hit": 0.42, "alen": 0.55, "pace": 2.0, "move": "ground", "role": "vamp", "cost": 7.5, "bar": true, "seek": 36.0, "alt": 6.2, "dive": 9.0, "sip": 0.55, "bat": 8.4, "land": 1.7},
	"lich": {"h": 1.95, "name": "Лич", "faction": "necropolis", "hp": 78.0, "speed": 3.0, "r": 0.4, "dmg": 0.0, "struct": 0.0, "cd": 3.4, "reach": 1.5, "range": 32.0, "hit": 0.55, "alen": 1.05, "pace": 1.2, "move": "ground", "role": "lich", "cost": 10.0, "bar": true, "rear": 11.0, "gap": 4.5, "cloud": {"dps": 9.0, "hang": 4.0, "splash": 7.5}},
	"necromancer": {"h": 1.9, "name": "Некромант", "faction": "necropolis", "hp": 64.0, "speed": 3.2, "r": 0.4, "dmg": 0.0, "struct": 0.0, "cd": 1.2, "reach": 1.4, "hit": 0.5, "alen": 0.8, "pace": 1.2, "move": "ground", "role": "raiser", "cost": 9.0, "bar": true, "rear": 11.0, "gap": 4.5, "raise": {"range": 10.0, "every": 4.5, "cap": 4, "big": 1, "p": 0.3, "mob": {"skeleton": 3, "skel_archer": 2, "zombie": 2}, "rare": {"lich": 1, "vampire": 1}}},
	"ice_dragon": {"h": 3.6, "name": "Ледяной дракон", "faction": "necropolis", "hp": 2200.0, "speed": 6.8, "r": 1.85, "dmg": 28.0, "struct": 36.0, "cd": 2.4, "reach": 4.0, "hit": 20.0 / 42.0, "alen": 42.0 / 30.0, "pace": 6.8, "move": "fly", "role": "drake", "cost": 78.0, "alt": 12.0, "range": 16.0, "scorch": 8.0, "perch": 9, "sit": 6.0, "lap": 16.0, "dive": 7.0, "frost": {"slow": 0.45, "time": 4.0}, "bar": true, "crystals": 4, "raise": "never"},
	# Одна модель на все базы: hauler.glb. Клип работы — work. В волну не входит и не дерётся.
	"hauler": {"h": 1.7, "name": "Носильщик", "faction": "all", "hp": 40.0, "speed": 4.6, "r": 0.42, "dmg": 0.0, "struct": 0.0, "cd": HAUL_STRIKE, "reach": 1.4, "hit": 14.0 / 24.0, "alen": 24.0 / 30.0, "pace": 4.6, "move": "ground", "role": "hauler", "cost": 1.0, "anim_attack": "work", "raise": "never"},
	# Номера видов в снимке зависят от порядка ключей. Новые виды только в конце.
	"shieldbearer": {"h": 2.0, "name": "Щитоносец", "hint": "Щит защищает от орудий расчёта до первого ближнего боя.", "faction": "humans", "hp": 130.0, "speed": 3.1, "r": 0.5, "dmg": 16.0, "struct": 13.0, "cd": 1.15, "reach": 1.9, "hit": 0.45, "alen": 0.67, "pace": 1.16, "move": "ground", "role": "melee", "cost": 4.0},
	"banner_orc": {"h": 2.1, "name": "Орк-знаменосец", "hint": "Защищает себя и наземных бойцов Орды рядом от орудий расчёта.", "faction": "horde", "hp": 100.0, "speed": 3.5, "r": 0.55, "dmg": 14.0, "struct": 16.0, "cd": 1.2, "reach": 1.9, "hit": 0.5, "alen": 0.67, "pace": 1.7, "move": "ground", "role": "melee", "cost": 5.0},
	"cannon": {"h": 2.5, "name": "Пушка", "hint": "Бьёт прямой наводкой по первой преграде. Ближайший свободный отряд выходит к батарее.", "faction": "humans", "hp": 210.0, "speed": 2.7, "r": 1.4, "dmg": 0.0, "struct": 110.0, "cd": 4.0, "reach": 2.5, "hit": 0.55, "alen": 1.4, "pace": 1.0, "move": "ground", "role": "siege", "range": 34.0, "shot": "enemy_ball", "cost": 12.0, "machine": true, "bar": true},
	# Пушка не занимает клип атаки. Цикл walk за 1,6 с выносит слона вперёд на 2 м.
	"elephant": {"h": 7.0, "name": "Боевой слон", "hint": "Бьёт бивнями. Пушка в будке стреляет по постройкам прямо на ходу.",
		"faction": "humans", "hp": 1350.0, "speed": 1.75, "pace": 1.25, "r": 1.75, "dmg": 55.0, "struct": 110.0,
		"cd": 2.1, "reach": 4.0, "hit": 0.55, "alen": 1.6, "move": "ground", "role": "melee", "cost": 38.0,
		"big": true, "bar": true, "crystals": 3, "howdah": {"muzzle": Vector3(0, 5.5, -3.65), "reach": 34.0, "damage": 85.0, "reload": 4.2, "seek": 0.18}},
	"archlich": {"h": 6.5, "name": "Великий Лич", "hint": "Поднимает павших против замка. Выйдите из круга или укройтесь за стеной.", "faction": "necropolis",
		"hp": 1850.0, "speed": 2.8, "r": 0.95, "dmg": 36.0, "struct": 145.0, "cd": 2.0, "reach": 2.6, "range": 19.0, "splash": 6.6, "hit": 0.72, "alen": 2.0, "pace": 3.6, "move": "ground", "role": "archlich", "cost": 48.0, "bar": true, "crystals": 4,
		"raise": {"range": 22.0, "every": 3.0, "cap": 8, "big": 2, "p": 0.5, "mob": {"skeleton": 3, "skel_archer": 2, "zombie": 2}, "rare": {"lich": 1, "vampire": 1}},
		"light": {"bone": "hand_r", "shadow": false, "local": true, "off": Vector3(-0.06, -0.11, 0.59), "color": Color(0.32, 1.0, 0.66), "range": 9.0, "atten": 1.3, "day": 0.35, "night": 2.6, "flick": {"hz": 2.2, "base": 0.9, "a": 0.1, "b": 0.0, "k": 2.0}}},
	"cursed_swordsman": {"h": 1.95, "name": "Проклятый мечник", "hint": "Павший защитник. Теперь сражается за Некрополис.", "faction": "necropolis", "hp": 95.0, "speed": 3.6, "r": 0.46, "dmg": 14.0, "struct": 16.0, "cd": 1.15, "reach": 1.9, "hit": 0.45, "alen": 0.75, "pace": 1.7, "move": "ground", "role": "melee", "cost": 3.0, "raise": "never"},
	"cursed_archer": {"h": 1.85, "name": "Проклятый лучник", "hint": "Павший защитник. Стреляет в бывших товарищей.", "faction": "necropolis", "hp": 55.0, "speed": 3.5, "r": 0.42, "dmg": 10.0, "struct": 4.0, "cd": 1.7, "reach": 1.4, "range": 19.0, "hit": 0.58, "alen": 0.8, "pace": 1.3, "move": "ground", "role": "shooter", "shot": "arrow", "cost": 2.5, "back": true, "raise": "never"},
	"broodmother": {"h": 3.8, "name": "Паучиха", "faction": "beasts", "hp": 740.0, "speed": 3.7, "r": 1.45, "dmg": 26.0, "struct": 42.0, "cd": 1.1, "reach": 2.0, "hit": 0.58, "alen": 0.7, "pace": 5.0, "move": "climb", "role": "melee", "cost": 32.0, "big": true, "crystals": 2},
	"centipede": {"h": 2.9, "name": "Мохнатая сколопендра", "hint": "Роет ход под стеной. У входа или выхода обрушь его клавишей E.", "faction": "beasts", "hp": 1450.0, "speed": 3.25, "r": 1.25, "dmg": 32.0, "struct": 62.0, "cd": 1.3, "reach": 2.6, "hit": 0.48, "alen": 0.88, "move": "ground", "role": "melee", "cost": 35.0, "big": true, "bar": true, "crystals": 3},
	"phoenix": {"h": 2.35, "name": "Феникс", "faction": "horde", "hp": 610.0, "speed": 8.2, "r": 1.04, "dmg": 30.0, "struct": 52.0, "cd": 1.6, "reach": 2.65, "hit": 0.5, "alen": 0.84, "pace": 8.2, "move": "fly", "role": "phoenix", "cost": 35.0, "alt": 7.6, "bar": true, "big": true, "crystals": 3, "light": {"bone": "", "off": Vector3.ZERO, "color": Color(1.0, 0.39, 0.075), "range": 15.8, "atten": 1.15, "day": 0.0, "night": 5.3, "flick": TORCH_FLICK}},
}

const FACTION_NAME := {"horde": "Орда", "beasts": "Чудовища", "humans": "Осаждающие", "necropolis": "Некрополис", "all": "Все силы врага"}

# Опыт по фактической потере или прибавке здоровья. За само добивание премии нет.
const XP_DAMAGE := 1.0
const XP_HEAL := 1.0
const XP_ASSIST := 5
const VETERAN_XP := 200
const VETERAN_HP_BONUS := 0.05

# Одинаковая цена двух путей одной постройки оставляет выбор за игроками.
const WORKSHOP_PATH_COST := {"wood": 40, "stone": 30, "iron": 10}
const BARRACKS_PATH_COST := {"wood": 35, "stone": 20, "iron": 8}
const FORTIFICATION_HP := 1.2
const ARTILLERY_CD := 0.8
const WORKSHOP_UPGRADES := {
	"repair": {"path": "", "text": "Скорость ремонта героями и работягами", "bonus": 0.30,
		"cost": {"wood": 35, "stone": 25, "iron": 8}},
	"fill": {"path": "", "text": "Скорость засыпки воронок", "bonus": 0.40,
		"cost": {"wood": 25, "stone": 20, "iron": 5}},
	"masonry": {"path": "fortifications", "text": "Скорость ремонта стен и ворот ещё", "bonus": 0.25,
		"cost": {"wood": 30, "stone": 35, "iron": 10}},
	"gates": {"path": "fortifications", "text": "Прочность всех ворот, в том числе будущих", "bonus": 0.25,
		"cost": {"wood": 45, "stone": 30, "iron": 15}},
	"range": {"path": "artillery", "text": "Дальность башенных орудий", "bonus": 0.15,
		"cost": {"wood": 40, "stone": 25, "iron": 10}},
	"damage": {"path": "artillery", "text": "Урон башенных орудий", "bonus": 0.15,
		"cost": {"wood": 35, "stone": 40, "iron": 15}},
}
const RECRUIT_PLACES := 1
const ELITE_VETERAN_HP_BONUS := 0.15

# Свои солдаты. Числа отдельно от врагов: циклы их не смешивают.
# cost — со склада, когда казарма готовит. hit и alen — как у врагов: доля замаха и его длина.
# Порядок ключей — номер вида в снимке. Договорённый: swordsman, commander, archer, worker, doctor, mage, musketeer, griffin.
# Новые виды в конце, чтобы прежние номера в снимке не сдвинулись.
# griffin: alt — высота охоты, м; dive — набор и сброс, м/с; talon — пике, ниже потолка меча.
# march: false — за ворота не выходит. range и shot — навесной выстрел, в ближнем бою не дерётся.
# heal — лечение доктора: hp за раз, range (м), every (с). Нет раненых в радиусе — заряд не тратится.
# У мага shot — урон огненного шара, splash — радиус, в котором шар задевает толпу.
# ball_cd и frost_cd — свои сроки двух заклинаний. slow — доля скорости замороженного, slow_time — секунд.
# line — прямая пуля: идёт с отрядом мечников, пробивает pierce целей подряд, своих не задевает.
const ARMY_ROLES := ["commander", "swordsman", "archer", "musketeer", "mage", "doctor", "griffin"]
const SWORD_ROLES := ["swordsman", "commander", "guardian", "greatsword"]
const LONGBOW_PRIORITY := ["shooter", "incendiary", "mage", "healer", "raiser", "lich", "archlich"]
const GUARDIAN_LEAD := 1.5       # щит на посту перед командиром
const GUARDIAN_REDUCTION := 0.5
const GUARDIAN_FRONT := 0.5      # косинус половины сектора в 120°
const GUARDIAN_COVER := 4.5      # за щитом помещается и первая шеренга
const GUARDIAN_SIDE := 1.65      # полуширина прикрытия
const GREATSWORD_FRONT := 0.26   # сектор взмаха около 150°

const SPECIALTY_DAYS := [8, 11, 14]
const SPECIALTY_ROLES := ["guardian", "greatsword", "longbow"]
const SPECIALTY_PLACES := 2
const DOCTORS_PER_SQUAD := 2
# Прежние статьи цены оставлены нулевыми для прямого чтения по ключу.
# У бойцов списывается только еда. Работяги по-прежнему стоят дерева.
const SOLDIERS := {
	"swordsman": {"name": "Мечник", "hp": 90.0, "speed": 4.6, "dmg": 14.0, "cd": 0.9, "reach": 1.7, "r": 0.45, "h": 1.85, "cost": {"food": 4, "wood": 0, "stone": 0}, "hit": 0.45, "alen": 0.55},
	"commander": {"name": "Командир", "hp": 150.0, "speed": 4.6, "dmg": 18.0, "cd": 0.9, "reach": 1.8, "r": 0.45, "h": 1.95, "cost": {"food": 6, "wood": 0, "stone": 0}, "hit": 0.45, "alen": 0.6},
	"archer": {"name": "Лучник", "hp": 60.0, "speed": 4.6, "dmg": 0.0, "cd": 1.6, "reach": 0.0, "r": 0.45, "h": 1.85, "cost": {"food": 4, "wood": 0, "stone": 0}, "hit": 14.0 / 24.0, "alen": 24.0 / 30.0, "march": false, "range": 26.0, "shot": 9.0},
	"worker": {"name": "Работяга", "hp": 40.0, "speed": 4.4, "dmg": 0.0, "cd": 1.6, "reach": 1.5, "r": 0.4, "h": 1.75, "cost": {"wood": 8}, "hit": 0.5, "alen": 1.6, "march": false},
	# alen — взмах кадила, 24 кадра. dmg и reach нулевые: доктор не бьёт и к врагу не идёт.
	"doctor": {"name": "Доктор", "hp": 55.0, "speed": 4.6, "dmg": 0.0, "cd": 4.0, "reach": 0.0, "r": 0.45, "h": 2.0, "cost": {"food": 5}, "hit": 0.5, "alen": 0.8, "heal": {"hp": 14.0, "range": 6.0, "every": 4.0}},
	"mage": {"name": "Маг", "hp": 40.0, "speed": 4.2, "dmg": 0.0, "cd": 1.0, "reach": 0.0, "r": 0.4, "h": 1.8, "cost": {"food": 7, "crystal": 0}, "hit": 0.5, "alen": 0.8, "march": false, "range": 24.0, "shot": 22.0, "splash": 3.2, "ball_cd": 5.0, "frost_cd": 5.0, "slow": 0.5, "slow_time": 4.0},
	# Залп — кадр 14 из 30. dmg 0: в упор беспомощен, прикладом не бьёт.
	"musketeer": {"name": "Мушкетёр", "hp": 55.0, "speed": 4.6, "dmg": 0.0, "cd": 2.8, "reach": 0.0, "r": 0.45, "h": 1.9, "cost": {"food": 5, "wood": 0, "iron": 0}, "hit": 14.0 / 30.0, "alen": 1.0, "march": true, "range": 18.0, "shot": 22.0, "pierce": 3, "line": true},
	# Удар атаки — 12-й кадр из 24, клип 0.8 с.
	"griffin": {"name": "Грифон", "hp": 480.0, "speed": 9.2, "dmg": 22.0, "cd": 2.4, "reach": 2.6, "r": 1.15, "h": 2.6, "cost": {"food": 12, "crystal": 0, "iron": 0}, "hit": 0.5, "alen": 0.8, "march": false, "alt": 9.0, "dive": 12.0, "talon": 1.4},
	"guardian": {"name": "Щитник", "hp": 170.0, "speed": 4.5, "dmg": 9.0, "cd": 1.2, "reach": 1.8, "r": 0.5, "h": 2.0, "cost": {"food": 7, "wood": 0, "stone": 0}, "hit": 0.45, "alen": 0.65},
	"greatsword": {"name": "Двуручник", "hp": 105.0, "speed": 4.6, "dmg": 24.0, "cd": 1.7, "reach": 2.45, "r": 0.48, "h": 1.94, "cost": {"food": 7, "wood": 0, "stone": 0}, "hit": 0.60, "alen": 1.05},
	"longbow": {"name": "Стрелок", "hp": 55.0, "speed": 4.6, "dmg": 0.0, "cd": 2.35, "reach": 0.0, "r": 0.45, "h": 1.87, "cost": {"food": 6, "wood": 0, "stone": 0}, "hit": 14.0 / 24.0, "alen": 24.0 / 30.0, "march": false, "range": 36.0, "shot": 24.0},
}

# Работяги. Удар по залежи — как у героя, только реже; починка — то же правило, вдвое медленнее.
# Спрятаться можно, дойдя до хижины. К стоянке не подходят ближе, чем агро твари (14) плюс запас.
const WORKER_TREE_STEPS := 6  # насколько дальше пролеска идём за взрослым деревом
const WORKER_STRIKE := 1.6
const WORKER_CARRY := 12
const DEPOT_CART_CAP := 30
const DEPOT_WORK_RADIUS := 16.0  # приоритетные залежи вокруг мини-склада, м
const WORKER_REPAIR_MUL := 0.5
const WORKER_CAMP_CLEAR := 20.0
const WORKER_HIDE := 4.8
# Работяга подходит к наземной жаровне. У ворот это сухая полоса между стеной и
# линией кольца. Остальные места свободны даже с большой хижиной и всеми казармами.
const CASTLE_TORCHES: Array[Vector3] = [
	# Южная надвратная башня глубже своих клеток. Чаши по краям проёма.
	Vector3(-1.4, 0, 27), Vector3(1.4, 0, 27),
	Vector3(-21, 0, 21), Vector3(21, 0, 21),
	Vector3(-21, 0, -21), Vector3(21, 0, -21),
	Vector3(-3, 0, -27), Vector3(3, 0, -27),
	Vector3(-3, 0, 21), Vector3(3, 0, 21),
	Vector3(-3, 0, -21), Vector3(3, 0, -21),
	Vector3(-13, 0, 23), Vector3(13, 0, 23),
	Vector3(-13, 0, -23), Vector3(13, 0, -23),
	Vector3(-23, 0, -7), Vector3(-23, 0, 7),
	Vector3(23, 0, -7), Vector3(23, 0, 7),
	Vector3(-13, 0, 5), Vector3(13, 0, 5),
	Vector3(-3, 0, -13), Vector3(3, 0, -13),
]
const CASTLE_TORCH_SECTION := 7.0  # дальность до держателя своего участка
const CASTLE_TORCH_REACH := 1.6
const CASTLE_TORCH_LIGHT_TIME := 0.7
const CASTLE_TORCH_RANGE := 9.0         # как у гоблина / факелоносца
const CASTLE_TORCH_ENERGY := 2.4
# Мерцание жаровен замка: медленнее и глубже TORCH_FLICK (факелы врагов не трогаем).
const CASTLE_TORCH_FLICK := {"hz": 2.8, "base": 0.62, "a": 0.28, "b": 0.18, "k": 2.3}
# Россыпь с убитого врага. Днём свободный работяга берёт её раньше добычи, если по пути
# от двери хижины не дальше этого. Шаг пути — клетка: прямой и диагональный считаются за CELL.
const CRYSTAL_HAUL := 45.0
# Ножи покупаются у кузницы один раз. Работяга сам врага не ищет: бьёт, только если тот подошёл
# или ударил в упор. Выше SWORD_LIFT нож не достаёт — летун в воздухе остаётся безнаказанным.
# alen и hit — выпад модели worker_knife: 0.5 с, удар на 8-м кадре из 15.
const KNIFE_HP := 55.0
const KNIFE_DMG := 6.0
const KNIFE_CD := 1.2
const KNIFE_REACH := 1.3
const KNIFE_ALEN := 0.5
const KNIFE_HIT := 8.0 / 15.0
# Круг режимов хижины. «Железо» встаёт после «камня», только когда шахта построена.
# Названия — не только для подсказки: по ним Sim._worker_res выбирает ресурс выхода.
const HUT_MODE := ["дерево", "камень", "камень и дерево", "все ресурсы"]
const HUT_IRON := "железо"
const QUARRY_GAIN := 1           # камня за удар: у залежи stone 3, у валуна 2; здесь медленнее, зато запас не кончается
const MINE_GAIN := 1             # железа за удар: у залежи iron 2; здесь медленнее, запас не кончается
const QUARRY_CAMP := 22.0        # метров от стоянки до площадки, иначе работяги сами её обойдут
# Бесконечный источник: ресурс и добыча за удар. Оба вида — одно правило в правилах и в подсказке.
const PITS := {
	"quarry": {"res": "stone", "gain": QUARRY_GAIN},
	"mine": {"res": "iron", "gain": MINE_GAIN},
}

# Охрана двора: враг ближе aggro к площадке перед казармой — идут бить.
# Дальше leash от площадки себя не уводят; цель потеряна — обратно в строй.
const YARD_AGGRO := 12.0
const YARD_LEASH := 16.0

# Вылазка. Командир сам выбирает направление, мечники держатся за ним.
# Место встречи — на пути врага, в 6–8 м снаружи стены; 7 м попадает в середину.
const SORTIE_REVIEW := 4.0        # секунд между пересмотрами направления до выхода врагов
const SORTIE_ETA_MARGIN := 1.5    # при разнице до полутора секунд держим выбранный фронт
const SORTIE_BIAS := 1.5          # во столько раз тяжелее другое направление — бросить своё
const SORTIE_MEET := 7.0          # метров снаружи стены или ворот, точка на пути врага
const SORTIE_ASIDE := 6.0         # второй отряд на той же стороне встаёт вдоль стены; не ближе 4 м к первому
const SORTIE_POST := 4.0          # командир не отходит дальше от места встречи, пока держит его
const SORTIE_AGGRO := 12.0        # враг ближе этого к командиру — бьют
const SORTIE_LEASH := 16.0        # дальше этого от командира в бою не отходят
const SORTIE_REPLY := 5.0         # перезарядка, замах и полёт до попадания по обидчику
const SORTIE_WAIT := 12.0         # командир ждёт, если свой мечник отстал дальше
const SORTIE_COLUMNS := 10       # широкая шеренга оставила бы крайних дальше SORTIE_WAIT
const SORTIE_ROW_GAP := 1.1
const SORTIE_FORM_BACK := 2.6     # метры шеренги позади командира
const SORTIE_FORM_SIDE := 1.55    # шаг шеренги в стороны
const SORTIE_PATH_EVERY := 1.0    # секунд между пересчётами пути одного отряда
const SORTIE_HEAL := 3.0          # лечение раненого на площадке, если лазарет построен, ед/с
const SORTIE_BACK_FIGHT := 3.2    # без командира отбиваются в упор и не гонятся дальше
const MELEE_GAP := 1.25           # метры между своими, бьющими одного врага
const MELEE_INSET := 0.30         # насколько ближе дистанции удара встаёт первый ряд
const MELEE_ARC := 1.75           # полуширина дуги со стороны подхода, радианы
const MELEE_ROW := 1.25           # второй ряд позади первого, метры
const MELEE_PUSH := 0.70          # насколько можно отодвинуть место, если в нём стена
const MELEE_AT := 0.04            # ближе этого до своего места шаг уже не нужен

# С какого расстояния враг замечает героя или солдата, м.
const AGGRO := 7.5
const AGGRO_CAMP := 14.0         # стоянка диких тварей
const AGGRO_HUNTER := 30.0
const AGGRO_FLY := 60.0          # летающий охотник
const AGGRO_SIEGE := 4.5
const CLIMB_UP := 6.5            # лазающий набирает высоту, м/с
const CLIMB_DOWN := 9.0          # и сбрасывает её, м/с
# Уже на гребне наружной стены: вдоль неё, пока камень души дальше этого по оси стороны.
# Ближе — сходит внутрь, как раньше, в точке подъёма.
const WALL_ALONG := 1.6
# Приставная лестница гарнизона. Отступы в метрах от центра участка.
const LADDER_RUNGS := 16
const LADDER_SPEED := 3.5  # метров вдоль тетивы в секунду
const LADDER_BASE := 1.95
const LADDER_LIP := 1.10
const LADDER_OFFSET := 1.05  # выход сбоку от жаровни
# Лестница во двор от внутренней грани стены. Полуширина — вдоль сегмента, на всю его клетку.
const STAIR_RUN := 2.6
const STAIR_HALF := 2.0

# Второй игрок: волна толще и враги крепче. При одном игроке добавка нулевая.
const PARTY_BUDGET := 0.65
const PARTY_HP := 0.35

# Лучники и маги у стены отряда стоят во дворе. Живой второй ярус забирает их на площадку, по одному на сегмент.
const ARCHER_HIT := 1.2           # м от точки прицела в момент падения: дальше — промах
const STONE_ALERT := 10.0       # видимая угроза у Камня меняет цель свободных лучников
const ARCHER_NEAR := 4.0         # ближе этого отходят к площадке и не стреляют
const ARCHER_INSET := 5.0        # м от внутренней стороны стены, середина промежутка 4–6
const ARCHER_GAP := 2.2          # шаг шеренги вдоль стены, чтобы не стояли кучей
const ARCHER_AT := 0.85          # м до своего места, откуда уже стреляют
const ARCHER_FLIGHT := 0.42      # секунд полёта плюс добавка на метр
const ARCHER_FLIGHT_M := 0.055
const ARCHER_ARC := 8.0          # высота дуги, м, плюс добавка на метр: поверх стены
const ARCHER_ARC_M := 0.08
const MUSKET_SPEED := 52.0       # м/с прямой пули
const MUSKET_NEAR := 2.8         # ближе этого отходит за мечников и сам не стреляет
const MUSKET_BACK := 2.2         # метры за спиной мечника, дальше шеренги мечей
# Жаровня на втором ярусе. Смолой бьёт только после улучшения казармы лучников.
# Это не пожар постройки: burn не зажигается, свои и сама стена урона не получают.
const PITCH_DMG := 12.0          # урон одного плеска врагу у внешней кромки
const PITCH_EVERY := 1.0         # секунд между плесками
const PITCH_REACH := 3.2         # м от середины внешней кромки сегмента

# Ночи: фракция, бюджет, из кого набирается волна (тип: вес).
# Круг: орда, чудовища, осаждающие, некрополис. Каждая пятая — все фракции, бюджет выше обеих соседних.
# Состав поздних ночей смещён к дорогим, чтобы набор не упирался в потолок 110 голов.
# Циклоп — вес 1 в ночах орды 11 и 16. Дракон — в ночах чудовищ 12 и 17.
# Цеппелин и тёмный маг — вес 1 в ночах осаждающих 13 и 18.
# Ледяной дракон — вес 1 в ночах некрополиса 14 и 19, на общих ночах 15 и 20 вес 0.35.
# Ночь 4 — только скелеты, скелеты-лучники и зомби. Вампир и вурдалак с ночи 9. Лич с ночи 14.
# Некромант гарантирован ключом sure (штуки на ночь из бюджета, вне случайного набора):
# 2 на ночях 4 и 9, 3 на 14 и 19, 1 в ночи всех сил; весом в mix его больше нет.
# Щитоносцы и знаменосцы тоже идут из бюджета sure, каждый в свои ночи.
const NIGHT_PLAN := [
	{"faction": "horde", "budget": 22.0, "mix": {"goblin": 5, "orc": 1}, "dirs": 1},
	{"faction": "beasts", "budget": 30.0, "mix": {"wolf": 4, "spider": 1, "bat": 3}, "dirs": 2},
	{"faction": "humans", "budget": 42.0, "mix": {"knight": 3, "crossbowman": 2, "torchbearer": 2}, "dirs": 2},
	{"faction": "necropolis", "budget": 72.0, "mix": {"skeleton": 8, "skel_archer": 3, "zombie": 2}, "sure": {"necromancer": 2}, "dirs": 2},
	{"faction": "all", "budget": 120.0, "mix": {"orc": 2, "wolf": 3, "spider": 1, "knight": 2, "crossbowman": 2, "torchbearer": 1, "skeleton": 5, "skel_archer": 2, "zombie": 2}, "sure": {"necromancer": 1, "shieldbearer": 4}, "dirs": 3},
	{"faction": "horde", "budget": 88.0, "mix": {"goblin": 4, "orc": 3, "troll": 1, "shaman": 1}, "sure": {"banner_orc": 1}, "dirs": 2},
	{"faction": "beasts", "budget": 104.0, "mix": {"wolf": 4, "spider": 3, "wyvern": 1}, "dirs": 3},
	{"faction": "humans", "budget": 124.0, "mix": {"knight": 3, "crossbowman": 3, "sapper": 2, "ram": 1, "torchbearer": 2, "fire_archer": 2}, "sure": {"cannon": 2, "knight": POWDER_GUARDS, "shieldbearer": 5}, "dirs": 2},
	{"faction": "necropolis", "budget": 148.0, "mix": {"skel_archer": 3, "zombie": 3, "vampire": 2, "ghoul": 3}, "sure": {"necromancer": 2}, "dirs": 3},
	{"faction": "all", "budget": 200.0, "mix": {"orc": 2, "troll": 2, "ogre": 8, "shaman": 1, "spider": 2, "wyvern": 2, "knight": 2, "sapper": 1, "torchbearer": 1, "fire_archer": 1, "skel_archer": 2, "zombie": 2, "vampire": 1, "ghoul": 2}, "sure": {"broodmother": 1, "necromancer": 1}, "dirs": 4},
	{"faction": "horde", "budget": 180.0, "mix": {"orc": 1, "troll": 3, "ogre": 4, "shaman": 1, "cyclops": 1}, "sure": {"phoenix": 1, "banner_orc": 2}, "dirs": 3},
	{"faction": "beasts", "budget": 210.0, "mix": {"spider": 2, "wyvern": 5, "dragon": 1}, "sure": {"centipede": 1}, "dirs": 4},
	{"faction": "humans", "budget": 250.0, "mix": {"knight": 2, "crossbowman": 1, "sapper": 1, "ram": 4, "trebuchet": 1, "siege_tower": 1, "torchbearer": 1, "fire_archer": 1, "zeppelin": 1, "dark_mage": 1}, "sure": {"elephant": 1, "shieldbearer": 6}, "dirs": 3},
	{"faction": "necropolis", "budget": 300.0, "mix": {"zombie": 4, "vampire": 2, "ghoul": 3, "lich": 2, "ice_dragon": 1}, "sure": {"archlich": 1, "necromancer": 3}, "dirs": 4},
	{"faction": "all", "budget": 430.0, "mix": {"troll": 2, "ogre": 8, "shaman": 1, "wyvern": 3, "knight": 1, "ram": 3, "torchbearer": 1, "fire_archer": 1, "zombie": 2, "vampire": 2, "ghoul": 2, "lich": 1, "ice_dragon": 0.35}, "sure": {"archlich": 1, "broodmother": 1, "cannon": 2, "knight": POWDER_GUARDS, "necromancer": 1}, "dirs": 4},
	{"faction": "horde", "budget": 360.0, "mix": {"troll": 2, "ogre": 6, "shaman": 1, "cyclops": 1}, "sure": {"phoenix": 1, "banner_orc": 2}, "dirs": 4},
	{"faction": "beasts", "budget": 430.0, "mix": {"spider": 1, "wyvern": 5, "dragon": 1}, "sure": {"centipede": 1, "broodmother": 1}, "dirs": 4},
	{"faction": "humans", "budget": 500.0, "mix": {"knight": 2, "ram": 10, "sapper": 1, "torchbearer": 1, "fire_archer": 1, "zeppelin": 1, "dark_mage": 1}, "sure": {"elephant": 1, "cannon": 3, "knight": POWDER_GUARDS, "shieldbearer": 7}, "dirs": 4},
	{"faction": "necropolis", "budget": 540.0, "mix": {"zombie": 3, "vampire": 3, "ghoul": 4, "lich": 2, "ice_dragon": 1}, "sure": {"archlich": 1, "necromancer": 3}, "dirs": 4},
	{"faction": "all", "budget": 760.0, "mix": {"ogre": 16, "troll": 2, "shaman": 1, "wyvern": 3, "ram": 4, "torchbearer": 1, "fire_archer": 1, "zombie": 2, "vampire": 2, "ghoul": 2, "lich": 1, "ice_dragon": 0.35}, "sure": {"archlich": 1, "phoenix": 1, "centipede": 1, "broodmother": 1, "cannon": 3, "knight": POWDER_GUARDS, "elephant": 1, "necromancer": 1}, "dirs": 4},
]

const WAVE_CAP := 110
# После победы повторяются пять поздних составов. Растёт общий отряд,
# но свободные места в бою ждут и подкрепления, и десант.
const WAVE_CYCLE := 5
const RANK_BUDGET := 20         # проценты от исходного бюджета, без сложного процента
const RANK_HP := 15
const RANK_DAMAGE := 10
const RANK_EXTRA := 10
const RANK_WAVE_MAX := 220
const RANK_DEPLOY := 2          # за тик из очереди и десанта вместе, даже после долгой задержки
const RANK_SPAN := 115.0
const RANK_STEP := 0.65
# Дозор замечает вторую колонну, когда закончился выход первой.
const FLANK_FIRST := 8
const FLANK_GAP_MIN := 2
const FLANK_GAP_MAX := 3
const FLANK_SHARE := 0.2
const FLANK_WARNING := 18.0
const FLANK_STEP := 0.6          # секунд между выходами бойцов резерва
# Подкрепления сверх обычного набора. Секунды от заката, вид, численность одному и вдвоём.
# В общую ночь группы разных баз выходят в разное время с учётом скорости подхода.
const LIGHT_GROUPS := {
	5: [
		[16.25, "torchbearer", 10, 3], [20.25, "torchbearer", 10, 3],
		[26.25, "skeleton", 10, 3], [30.25, "skeleton", 10, 2],
		[34.25, "skeleton", 10, 2], [39.25, "goblin", 8, 2],
		[45.25, "wolf", 6, 2],
	],
	6: [
		[5.25, "goblin", 10, 4], [11.25, "goblin", 10, 4],
		[17.25, "goblin", 10, 4], [23.25, "goblin", 10, 4],
		[29.25, "goblin", 10, 4], [35.25, "goblin", 10, 4],
	],
	7: [
		[12.25, "wolf", 9, 3], [20.25, "wolf", 9, 3],
		[28.25, "wolf", 9, 3], [36.25, "wolf", 9, 3],
	],
}

# Прибавка волне от живых построек базы: сверх бюджета NIGHT_PLAN, в общий потолок 110.
# Постройка → фракция → [вид, сколько]. Казарма даёт пару бойцов, мастерская одну
# машину или тяжёлую тварь. Цена всей прибавки урезается долей CAMP_BONUS_SHARE
# от бюджета ночи: на ранних ночах тяжёлая единица просто не влезает.
const CAMP_BONUS := {
	"camp_barracks": {"horde": ["orc", 2], "beasts": ["spider", 2], "humans": ["knight", 2], "necropolis": ["zombie", 2]},
	"camp_workshop": {"horde": ["troll", 1], "beasts": ["wyvern", 1], "humans": ["ram", 1], "necropolis": ["lich", 1]},
	# Дозор лагеря: лёгкие стрелки и разведчики своей фракции, не машины мастерской.
	"camp_watch": {"horde": ["goblin", 2], "beasts": ["bat", 2], "humans": ["crossbowman", 2], "necropolis": ["skel_archer", 2]},
}
const CAMP_BONUS_SHARE := 0.10

# Охрана выходит только по тревоге. Радиус от ворот покрывает дальние дома и выстрел с края лагеря.
const CAMP_GUARDS := 2
const CAMP_GUARD_PAUSE := 25.0
const CAMP_GUARD_RADIUS := 54.0
const CAMP_GUARD_KIND := {"horde": "orc", "beasts": "wolf", "humans": "knight", "necropolis": "skeleton"}

# Дневная стройка базы. Рассвет по-прежнему заканчивает одну с начала списка.
# Параллельно идут CAMP_BUILD_PARALLEL площадок, и ещё CAMP_BUILD_EXTRA за каждый живой дом строителя.
# CAMP_RAISE_SEC — от колышков до готового дома. CAMP_SITE_HP — прочность свежего недостроя:
# меч героя бьёт на 26, так что свежую стройку снимают три удара, почти готовую — дольше.
const CAMP_BUILD_PARALLEL := 2
const CAMP_BUILD_EXTRA := 1
const CAMP_RAISE_SEC := 36.0
const CAMP_SITE_HP := 70.0

# Две мастерские готовятся независимо. Запас на рассвете открывает ступень,
# но не списывается: за постройки и восстановление платят по прежним ценам.
const CAMP_RESERVES := [{"wood": 8, "stone": 4}, {"wood": 16, "stone": 8}]
const CAMP_SIDES := ["Юг", "Запад", "Восток", "Север"]
const CAMP_TRAINING := {
	"horde": {"step": 10, "effect": "бег стражи +%d%%"},
	"beasts": {"step": 12, "effect": "доставка +%d%%"},
	"humans": {"step": 15, "effect": "стройка +%d%%"},
	"necropolis": {"step": 25, "effect": "ремонт +%d за утро"},
}
# Вдали от руды дом строителя выменивает недостающее железо за лишнее дерево.
const CAMP_IRON_DAILY := 5
const CAMP_WOOD_PER_IRON := 6

# На вышке все четыре дозорных стреляют с помоста. Здоровье, урон и замах — от своей фигуры.
const CAMP_WATCH_GUARD := {"horde": "shaman", "beasts": "spider", "humans": "crossbowman", "necropolis": "skel_archer"}
const CAMP_WATCH_RANGE := 22.0
const CAMP_WATCH_CD := 2.0
const CAMP_WATCH_SPEED := 30.0

const SPAWNS := [Vector3(0, 0, 84), Vector3(-84, 0, 10), Vector3(84, 0, 24), Vector3(-28, 0, -84), Vector3(40, 0, -84)]
const SPAWN_NAME := ["с юга", "с запада", "с востока", "с северо-запада", "с северо-востока"]

# Базы фракций с первого дня, далеко в будущем поясе. Ворота смотрят к замку:
# отсюда выходит волна. Склад и укрытие на 12–16 м дальше от замка, в стороне от створа.
# Порядок — сторона отряда: юг, запад, восток, север. Стоянки зверей живут в CAMPS.
const NECROPOLIS := 3
const BASES := [
	{"faction": "horde", "gate": Vector3(55, 0, 140), "stock": Vector3(54.13, 0, 154.19), "shelter": Vector3(66.03, 0, 151.67)},
	{"faction": "beasts", "gate": Vector3(-145, 0, 25), "stock": Vector3(-158.72, 0, 21.28), "shelter": Vector3(-158.65, 0, 33.44)},
	{"faction": "humans", "gate": Vector3(150, 0, -15), "stock": Vector3(163.42, 0, -10.31), "shelter": Vector3(164.22, 0, -22.45)},
	{"faction": "necropolis", "gate": Vector3(-15, 0, -150), "stock": Vector3(-10.31, 0, -163.42), "shelter": Vector3(-22.45, 0, -164.22)},
]

# Стоянки диких тварей у ценных мест (активны всегда, не только ночью).
const CAMPS := [
	{"at": Vector3(-66, 0, -78), "kind": "spider", "n": 3},
	{"at": Vector3(76, 0, 56), "kind": "spider", "n": 3},
	{"at": Vector3(56, 0, -76), "kind": "wolf", "n": 4},
	{"at": Vector3(-74, 0, -18), "kind": "wolf", "n": 3},
]


static func wave_rank(day: int) -> int:
	return 0 if day <= NIGHTS else 1 + (day - NIGHTS - 1) / WAVE_CYCLE


static func wave_day(day: int) -> int:
	return maxi(day, 1) if day <= NIGHTS else NIGHTS - WAVE_CYCLE + 1 + (day - NIGHTS - 1) % WAVE_CYCLE


static func wave_plan(day: int) -> Dictionary:
	var plan: Dictionary = NIGHT_PLAN[wave_day(day) - 1]
	if day <= NIGHTS:
		return plan
	var late := plan.duplicate()
	late.budget = float(plan.budget) * (100 + wave_rank(day) * RANK_BUDGET) / 100.0
	return late


static func wave_cap(day: int) -> int:
	return mini(WAVE_CAP + wave_rank(day) * RANK_EXTRA, RANK_WAVE_MAX)


static func rank_note(rank: int) -> String:
	return "Ранг %d · здоровье +%d%% · урон +%d%%" % [rank, rank * RANK_HP, rank * RANK_DAMAGE]


static func shot_air(kind: String) -> bool:
	var info: Dictionary = SHOTS.get(kind, {})
	return bool(info.get("air", false))


static func can_pay(stock: Dictionary, cost: Dictionary) -> bool:
	for key in cost:
		if int(stock.get(key, 0)) < int(cost[key]):
			return false
	return true


static func cost_text(cost: Dictionary) -> String:
	var parts: Array[String] = []
	for key in RES:
		if int(cost.get(key, 0)) > 0:
			parts.append("%s %d" % [String(RES_NAME[key]).to_lower(), int(cost[key])])
	return ", ".join(parts)
