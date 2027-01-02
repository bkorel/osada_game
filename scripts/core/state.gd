class_name GameState
extends RefCounted
## Состояние партии. На сервере его меняет Sim, у клиента оно зеркалится из сети.
## Отрисовка читает только отсюда.

class Struct:
	var id := 0
	var kind := ""
	var pos := Vector3.ZERO
	var yaw := 0.0
	var cells := PackedInt32Array()
	var yard_shift := 0            # сдвиг в клетках от исходной площадки, до расширения хижины
	var hp := 0.0
	var max_hp := 0.0
	var tier := 1
	var moat_fill := 0             # rwall: сколько земли уже насыпали с внешнего берега
	var built := true
	var blocks := true
	var burn := 0.0                # секунд горения осталось; 0 — не горит
	var slot := false
	var top := 0.0
	var weapon := ""
	var cd := 0.0
	var hot_until := 0.0          # орудие перегрето фениксом до этого времени партии
	var user := -1
	var post := 0                  # порядок назначения расчёта; 0 — поста нет
	var crew := -1                 # id бойца на этом посту; −1 — поста нет или он ещё не вышел
	var post_kind := ""            # кого ждёт пустой пост: archer / mage; пусто — поста нет
	var bridge_work := 0           # доски на месте пролома, пока мост непроходим
	var train := 0.0               # секунды к следующему; клиенту приходит долей в снимке, не событием
	var mode := 0                  # хижина: номер режима в hut_mode_names() (состав зависит от шахты)
	var camp := -1                 # база фракции 0..3, чья это постройка; −1 — строение замка
	var raid_day := -1             # когда герой разрушил барак носильщиков или дом строителя
	var depot_wood := 0
	var depot_stone := 0
	var depot_iron := 0
	var guard_ready := 0.0         # когда казарма лагеря снова может выпустить бойцов, только хост
	var model := "?"
	var model_at := Vector3.ZERO

	func alive() -> bool:
		return built and (max_hp <= 0.0 or hp > 0.0)

	func depot_total() -> int:
		return depot_wood + depot_stone + depot_iron

	func is_gate() -> bool:
		return kind == "gate" or kind == "cdoor" or kind == "rgate"

	func breakable() -> bool:
		if max_hp <= 0.0:
			return false
		# Пустая площадка базы ещё не дом. Дневная стройка двигает её hp,
		# и это не урон по стенам: в прочность мира она входит, только когда достроена.
		if camp >= 0 and not built:
			return false
		return true


class ResNode:
	var id := 0
	var kind := ""
	var model := ""
	var pos := Vector3.ZERO
	var yaw := 0.0
	var scale := 1.0
	var left := 0
	var due := 0                  # утро этого дня саженец станет деревом; 0 — не саженец

	## Добыча следующего удара для героя, подсказки и работяги.
	func hit_gain() -> int:
		if left <= 0 or (kind == "tree_thin" and left > 1):
			return 0
		return int(Defs.NODES[kind]["gain"])

	## Удар уменьшает запас ствола целиком. Дробить порцию нельзя.
	func needs_wood_room(room: int) -> bool:
		return kind == "tree" and room < hit_gain()


class Hero:
	var id := 1
	var slot := 0                  # место спавна, 0 или 1; облик от слота не зависит
	var look := "hero_meshy"       # модель: hero_meshy рыцарь, hero_red следопытка
	var pos := Vector3.ZERO
	var yaw := 0.0
	var moving := false
	var hp := Defs.HERO_HP
	var max_hp: float:
		get:
			var extra := Defs.WILD_HEALTH if relics.has("grove_bark") else 0.0
			return Defs.HERO_HP * (100 + mastery_bonus("health")) / 100.0 + extra
	var alive := true
	var respawn := 0.0
	var carry := {"wood": 0, "stone": 0, "iron": 0, "crystal": 0, "food": 0}
	var mount := -1                # id башни, на которой герой стоит у орудия
	var aim := Vector3.ZERO
	var act := ""                  # последняя разовая анимация: attack, shoot, work
	var act_seq := 0
	var attack_cd := 0.0
	var shoot_cd := 0.0:
		set(value):
			# Местное управление сразу после выстрела заново пишет базовый срок.
			shoot_cd = minf(value, shoot_interval()) if gear == "speed" else value
	var dodge_cd := 0.0
	var dodge_left := 0.0
	var swing := -1.0              # время до удара после замаха
	var swing_dir := Vector3.ZERO
	var combo := 0
	var combo_left := 0.0
	var xp := 0
	var level: int:
		get:
			return Defs.HERO_LEVEL_XP.bsearch(xp, false)
	var ability_points := 0
	var mastery_points := 0
	var mastery: Array[int] = [0, 0, 0]
	var gear := ""
	var relics := {}               # находка → 1, дар → 1–3, trial_дар → личный счётчик
	var enchant := ""
	var spell := ""
	var spell_spent := false
	var ability_levels: Array[int] = [1, 0, 0]  # 0 — закрыт, 1 — открыт, 2 и 3 — улучшения
	var ability_cd := PackedFloat64Array([0.0, 0.0, 0.0])
	var ability_lock := 0.0
	var ability_slot := 0
	var spin_left := 0.0
	var aura_left := 0.0
	var rain_pos := Vector3.ZERO
	var rain_left := 0.0
	var rain_waves := 0             # сколько залпов уже упало, только у хоста
	var warp_from := Vector3.ZERO
	var warp_left := 0.0            # от старых пакетов move после переноса, только у хоста
	var repair_until := 0.0
	var repair_acc := 0.0
	var revive_until := 0.0        # держит E у лежащего напарника; на хосте, в снимок не входит
	var working := false
	var slow := 0.0                # секунд холода; в снимок едет, клиент режет свой шаг сам
	var slow_mul := 1.0
	var mark := Vector3.ZERO       # где стоял на прошлом тике, чтобы отличить шаг от переноса

	func mastery_bonus(key: String) -> int:
		var branch: Dictionary = Defs.MASTERY[key]
		var rank: int = mastery[branch.index]
		return mini(rank, int(branch.get("limit", rank))) * int(branch.step)

	func dodge_interval() -> float:
		return Defs.DODGE_CD - (Defs.WILD_DODGE if relics.has("grove_clasp") else 0.0)

	func shoot_interval() -> float:
		var base := Defs.BOLT_CD - (Defs.RELIC_BOLT_TIME if relics.has("shuttle") else 0.0)
		return base / (1.0 + Defs.SHOT_HASTE) if gear == "speed" else base

	func relic_bonus(key: String) -> float:
		return Defs.RELIC_GIFTS[key].steps[relics.get(key, 0)]

	func spin_radius() -> float:
		return Defs.SPIN_RADIUS + (Defs.RELIC_SPIN_RADIUS if relics.has("oak") else 0.0)

	func rain_radius() -> float:
		return Defs.RAIN_RADIUS + relic_bonus("shower")

	func fan_count() -> int:
		return Defs.FAN_COUNT + (2 * Defs.RELIC_FAN_PAIRS if relics.has("feather") else 0)

	func fan_angle() -> float:
		return Defs.FAN_ANGLE * (fan_count() - 1) / (Defs.FAN_COUNT - 1)

	func fan_damage() -> float:
		return Defs.FAN_DAMAGE + relic_bonus("barb")

	# Выбор необратим. Запоздалый снимок не может отменить более свежее событие.
	func read_relics(values: Dictionary) -> void:
		for key: String in values:
			relics[key] = maxi(relics.get(key, 0), values[key])

	func carried() -> int:
		var total := 0
		for key in carry:
			total += int(carry[key])
		return total


class Enemy:
	var web_cd := 0.0
	var id := 0
	var kind := ""
	var wave_rank := 0
	var pair := false              # численность на выходе, до возможного ухода напарника
	var pos := Vector3.ZERO
	var yaw := 0.0
	var hp := 1.0
	var max_hp := 1.0
	var alive := true
	var moving := false
	var step_x := 0.0              # куда шагнул за последний тик; хост, в снимок не входит
	var step_z := 0.0
	var act_seq := 0               # растёт с каждой атакой — отрисовка запускает анимацию
	var cyclops_throw := false     # замах с камнем или ближний удар этого же счётчика
	var attack_t := -1.0
	var hit_done := false
	var cd := 0.0
	var howdah_cd := 0.0          # пушка слона, только у хоста. Клиенту приходит событие выстрела.
	var lift := 0.0                # высота над землёй (лезет по стене, летит)
	var egg_time := 0.0           # >0 падение и яйцо, <0 феникс уже возрождался
	var watch_id := -1             # дозор на вышке базы, отдельно от стоянок и носильщиков
	var camp := -1                 # стоянка или база фракции, -1 — участник штурма
	var guard_post := -1           # id казармы охраны, на клиенте только признак (0)
	var wild_owner := ""           # облик героя, пробудившего зверя или защитившего рощу, только хост
	var trophy_guard := false      # охрана станка или жетона, на клиенте общий признак охраны
	var flag_left := 0.0
	var flag_timeout := 0.0
	var ambusher := false          # нападает на обоз, на клиенте общий признак охраны
	var burrow_owner := -1         # номер ведущей сколопендры, только хост
	var burrow_site := {}          # намеченное место рытья, только хост
	var burrow_wait := 0.0
	var burrow_flank := 0.0        # смещение сопровождающего на подходе
	var bridge_builder := false    # чинит мосты, к штурмовикам не относится
	var guard_route := {}          # путь в обход домов, только хост
	var lane := -1                 # индекс точки входа волны; на ход врага не влияет, отряд считает вес
	var home := Vector3.ZERO
	var target_struct := -1
	var target_hero := -1
	var target_soldier := -1       # свой солдат, если цель не герой; вместе с target_hero не ставится
	var battery_axis := Vector3.ZERO # общее направление марша пушек, только хост
	var cannon_aim := Vector3.ZERO   # линия выстрела фиксируется до начала отдачи, только хост
	var cannon_fired := false        # с этой позиции уже выпущено ядро, только хост
	var next_cell := -1
	var repath := 0.0
	var pose := false              # держит позу удара: фигура замирает на последнем кадре attack
	var slow := 0.0                # секунд заморозки осталось; ход считает хост, клиенту едет уже место
	var air := false               # вампир мышью; в снимок битом 8
	var form := false              # вурдалак волком; в снимок битом 16
	var shield_down := false       # щитоносец уже вступил в ближний бой
	var risen := false             # поднят некромантом; хост
	var retreat := false           # отступает на базу по пределу ночи, не дерётся; хост
	var bulk := false              # поднятый из крупного трупа; хост, для потолка крупных
	var spent := false             # труп уже отдан подъёму; хост
	var died := -1.0               # секунда смерти, −1 пока жив; хост
	var hero_helpers := {}         # облики ранивших героев, отдельно от номеров солдат; только хост
	var helpers := {}              # id бойцов, ранивших или заморозивших этого врага; только хост
	var haul_n := 0                # сколько несёт на склад базы; хост, в снимок не входит
	var haul_res := ""             # wood | stone | iron, пока руки заняты
	var haul_node := -1            # залежь, к которой идёт; −1 — несёт на склад или стоит

	func full_hp() -> float:
		var base := Defs.PHOENIX_EGG_HP if egg_time > 0.0 else float(Defs.ENEMIES[kind].hp)
		base *= 1.0 + Defs.PARTY_HP * int(pair)
		return base * (1.0 + wave_rank * Defs.RANK_HP / 100.0)

	func damage(base: float) -> float:
		return base * (1.0 + wave_rank * Defs.RANK_DAMAGE / 100.0)

	## Охрану лагерей расчёты не ищут. Скелетов на пути к мосту обстреливают как волну.
	func field_target() -> bool:
		return alive and (camp < 0 or bridge_builder)


const _LADDER_BIT := 0x8000  # лестница и расчёт орудия взаимно исключаются


## Свой боец. Не враг: чужие циклы его не видят. Отряд и дом нужны следующим шагам
## (вылазка за командиром, лучники к отряду, расчёт на башне).
class Soldier:
	var web_left := 0.0
	var web_grace := 0.0
	var id := 0
	var kind := ""                 # вид: ключ Defs.SOLDIERS
	var kills := 0
	var xp := 0
	var nights := 0
	var xp_frac := 0.0             # дробь до следующего очка; только хост
	var at_dusk := false           # был в строю на закате; только хост
	var squad := 0                 # отряд мечников, 0 или 1; лучники делятся между ними
	var home := -1                 # id казармы
	var slot_i := 0
	var slot := Vector3.ZERO       # место в строю перед казармой
	var pos := Vector3.ZERO
	var yaw := 0.0
	var hp := 1.0
	var max_hp := 1.0
	var alive := true
	var moving := false
	var act_seq := 0
	var attack_t := -1.0
	var hit_done := false
	var cd := 0.0
	var target := -1               # враг, за которым вышел от площадки
	var ring_foe := -1             # враг, у которого занято место в драке; хост, в снимок не входит
	var ring_ox := 0.0             # сдвиг места от врага: едет вместе с ним, угол не переигрывается
	var ring_oz := 0.0
	var ring_row := 0              # 0 — на дистанции удара, 1 — второй ряд за спинами
	var hidden := false            # работяга в хижине: нет на карте и не цель
	var working := false           # рубит залежь или чинит — анимация work
	var job := ""                  # go, chop, haul, fix, wait, home, crystal, torch
	var node_id := -1              # залежь, выбранная на этот выход
	var bag_id := -1               # россыпь, за которой идёт; хост, в снимок не входит
	var fix_id := -1               # стена или ворота, которые чинит
	var depot_id := -1             # возчик закреплён за мини-складом даже после его разрушения
	var drop_id := -1              # куда нести мешок, только хост. −1 ещё выбирает, −2 в замок
	var drop_gen := -1
	var cart_wood := 0
	var cart_stone := 0
	var cart_iron := 0
	var carry_n := 0
	var carry_res := ""
	var aim_pos := Vector3.ZERO
	var task_at := -999.0
	var fix_acc := 0.0
	var bow_origin := Vector3.INF  # откуда мерили дальность в начале замаха, только хост
	var bow_post := -1             # занятое место стрелка на стене, только хост
	var ladder := -1               # id участка, пока боец поднимается или спускается
	var crew := -1                 # id башни, если лучник назначен расчётом; −1 — в отряде
	var ball := 0.0                # секунд до огненного шара; хост, в снимок не входит
	var frost := 0.0               # секунд до заморозки
	var spell := ""                # ball или frost — что выпустит текущий замах
	var volley := ""               # чары на одну следующую стрелу
	var volley_owner := -1
	var volley_left := 0.0
	var oath_target := -1          # опутанный союзник на замахе, только хост
	var slow := 0.0                # секунд холода; ход считает хост, клиенту едет уже место
	var slow_mul := 1.0
	var died := -1.0               # секунда смерти, −1 пока жив; хост
	var spent := false             # труп уже отдан подъёму; хост


	func set_volley(key: String = "", owner: int = -1, left: float = 0.0) -> void:
		volley = key
		volley_owner = owner
		volley_left = left
		oath_target = -1


	func veteran() -> bool:
		return xp >= Defs.VETERAN_XP


	func combat_max_hp(bonus: float = Defs.VETERAN_HP_BONUS) -> float:
		var base := float(Defs.SOLDIERS[kind]["hp"])
		return base * (1.0 + bonus) if veteran() else base


class Shot:
	var id := 0
	var kind := ""                 # arrow, bolt, boulder, keg
	var pos := Vector3.ZERO
	var from := Vector3.ZERO
	var to := Vector3.ZERO
	var dir := Vector3.ZERO
	var t := 0.0
	var dur := 1.0
	var arc := 0.0
	var hang := 0.0                # облако лича: секунд висит после дуги; хост, в снимок не входит
	var speed := 0.0
	var foe := false               # выпущен врагом
	var foe_kind := ""             # вид метателя при выпуске валуна, клиенту нужен у циклопа
	var burn_rank := 0             # урон огня определён в момент выстрела
	var dmg := 0.0
	var struct_dmg := 0.0
	var radius := 0.0
	var pierce := 1
	var owner := -1
	var enchant := ""              # чары на момент выпуска болта героя или навесной стрелы
	var soldier_id := -1           # кто выпустил снаряд; клиенту нужен только у зачарованной стрелы
	var oath_target := -1          # в чью сеть летит стрела, только хост
	var trial := ""                # испытание при выпуске стрелы, только у хоста
	var launch := -1               # строение, с площадки которого вылетел; свои клетки его не гасят
	var target_struct := -1
	var hit := {}


# Сначала наземные места из Defs, затем держатели на кладке в порядке карты.
# Номера одинаковы у хозяина и клиента даже до покупки кольца и после пролома.
class TorchMount:
	var wall: Struct
	var slot: int
	var outside: bool
	var base: Vector3


class Bag:
	var id := 0
	var pos := Vector3.ZERO
	var carry := {}
	var kind := ""                 # "" — мешок героя, "crystal" — россыпь с крупного врага


var map: WorldMap
var time := 0.0
var day := 1
var phase := "day"                 # day | night
var phase_left := Defs.FIRST_DAY
var horn_by := 0                    # кто предложил закат, 0 — никто
var night_time := 0.0
var stock := {}
var base_stock: Array = []        # склады четырёх баз: дерево, камень, железо. Ночь не тратит
var camp_workshops: Array[Struct] = []
var yards := YardSites.new()
var cannon_unlocked: bool = false
var field_site := YardSites.platform(-2, Vector3.ZERO, true)
# −2 — ещё не добыт, −1 — в запасе, иначе номер единственного орудия.
var breech := -2
var cannon_site := YardSites.platform(-1, Vector3.ZERO)
var camp_intel := {}              # база → день наблюдения, ступень, предел, потери, живые мастерские, план ремонта
var _camp_plots: Array[Array] = [] # площадки каждой базы в порядке карты
var _camp_support: Array[Struct] = []
var _reinforcements: Array[String] = []
var structs: Array[Struct] = []
var farms: Array[Struct] = []
var bridges: Array[Struct] = []
var depots := Depots.new()
var nodes: Array[ResNode] = []
# Ягоды собирают только герои. Они не входят в сетку препятствий и задания работяг.
var berries := PackedVector3Array()
var heroes := {}
var enemies := {}
var burrows := {}                  # действующие подкопы по номеру сколопендры
var _banners: Array[Enemy] = []
var soldiers := {}                 # свои бойцы, отдельно от enemies
var shots := {}
var bags := {}
var craters: Array = []
var crater_orders: Array = []     # [x, z] воронок, которые герой велел засыпать
var torch_mounts: Array[TorchMount] = []
var torch_lit := PackedByteArray()
var over := ""
var bow_status := Vector2i.ZERO     # готовы начать выстрел, разные цели в зоне огня
var bow_side := -1                 # сторона стены по ring_side, −1 — следовать за отрядами
var wave_left := 0
var wave_total := 0
var night_report := {}
var fall_report := {}
var mason := {}                 # общие точки, шаг спасения и единственный расход глины
var wild_sites := []           # клетки трёх троп, те же после вырубки леса
var wild_revision := 0          # номер последнего переноса для запоздавших событий
var wild_groves := []           # исходные центры и радиусы, включая запасные рощи
var _wild_path := {}           # клетка → сосед к замку на проверенной тропе
var _wild_checked := 0          # последняя проверенная смена проходимости воронок
var wild := {}                  # облик → дело → личная запись
var powder := {}                # обоз батареи либо телега, которую отняли герои
var powder_level := 0           # остаётся и до получения станка
var _powder_seq := -1
var bell_tags := {}
var bell_names := PackedStringArray()
var false_flag := {"stage": "ready", "carrier": 0, "scout": -1}
var fire_oaths := {}            # облик → личная клятва и перо
var trophy := {}                # станок, оставшийся после гибели вражеской пушки
var decoy := {}                 # ложная батарея, огонь и посадка Феникса
var chronicle := {"routes": [0, 0, 0, 0], "visits": [0, 0, 0, 0], "order": []}
var escort: Dictionary = {}
var escort_cargo: Array[float] = [1.0, 1.0, 1.0, 1.0]
var rescued: Array[int] = [0, 0, 0, 0]


func story_entry(h: Hero) -> Dictionary:
	return Chronicle.entry(self, h, false)


func encounter_entry(h: Hero) -> Dictionary:
	return Chronicle.entry(self, h, true)


func escort_entry(h: Hero) -> Dictionary:
	return Escort.entry(self, h)


func bell_action(h: Hero) -> Dictionary:
	return LostBell.action(self, h)


func bell_point() -> Vector3:
	return LostBell.point(self)


func trophy_entry(h: Hero) -> Dictionary:
	return CannonTrophy.entry(self, h)


## Один и тот же поворот может встретиться на дороге дважды.
## При входе в партию берём номер следующей точки из снимка хоста.
func escort_remaining() -> float:
	if escort.is_empty():
		return 0.0
	var at: Vector3 = escort.pos
	if not escort.has("cursor"):
		return Vector2(at.x - escort.goal.x, at.z - escort.goal.z).length()
	return _escort_distance(escort.path, at, escort.cursor)


## Как при движении повозки, на перепад высоты ход не тратим.
static func _escort_distance(path: PackedVector3Array, at: Vector3, cursor: int) -> float:
	var length := 0.0
	for i in range(cursor, path.size()):
		var step := path[i] - at
		length += Vector2(step.x, step.z).length()
		at = path[i]
	return length


## В дневнике считаем всю дорогу, после выхода — остаток без ожидания и боя.
## Округляем только для показа. При равенстве закат наступит до шага повозки.
func escort_eta(road: PackedVector3Array = PackedVector3Array()) -> Dictionary:
	var meters := escort_remaining() if road.is_empty() else _escort_distance(road, road[0], 1)
	var travel := meters / Defs.ESCORT_SPEED
	return {"meters": roundi(meters), "seconds": ceili(travel), "under_second": travel < 1.0,
		"late": phase == "day" and travel >= phase_left,
		"horn_late": can_horn() and travel >= Defs.HORN_BEFORE}


func epilogue() -> Array:
	return Chronicle.ending(self)

var wave_dirs: Array = []
var wave_faction := ""
var flank_dir: int = -1           # индекс ворот в Defs.BASES, только во время предупреждения
var flank_left: float = 0.0
var _flank_seq := -1
# Оружие войска из кузницы: 0..2. Не на ярусе кузницы — ножи (tier) не ломаем.
# Руины кузницы уровни не снимают: лежат в состоянии партии.
var forge_sword := 0
var forge_bow := 0
var forge_musket := 0
# Выбор принадлежит замку, даже когда от постройки остались руины.
var workshop_path := ""
var workshop_upgrades: Array[String] = []
var barracks_path := ""
var meal := ""                       # общий заказ на ближайшую ночь, в силу вступает на закате
var specialties: Array[String] = []
var _army_orders := {}               # роль → ручная квота
var _army_home := {}                 # роль → постройка, в том числе ещё не построенная
var _army_yards: Array[Struct] = []

var block := PackedInt32Array()    # клетка -> id строения + 1, если оно стоит на клетке
var bridge_at := PackedInt32Array()
const SHALLOW := 1
const CLIFF := 2
const CROSSING := 3
var moat := PackedByteArray()
var moat_owner := {}               # клетка → секция, даже у руин
var deep_moats: Array[Struct] = []
var _moat_shapes := {}             # износ стены и неполная насыпь не меняют сетку
var sanctuary: Struct
var node_block := PackedByteArray() # клетка закрыта живой залежью: для врагов
var node_fit := PackedByteArray()   # в центре клетки герой уже задевает круг залежи: для путей своих
var _node_bin := {}                  # клетка -> залежи, чей центр в ней: для круга героя


func _init(p_map: WorldMap) -> void:
	map = p_map
	stock = Defs.START_STOCK.duplicate()
	base_stock = []
	for _base in Defs.BASES.size():
		base_stock.append({"wood": 0, "stone": 0, "iron": 0})
		_camp_plots.append([])
	block.resize(Defs.GRID * Defs.GRID)
	bridge_at.resize(Defs.GRID * Defs.GRID)
	for i in map.structs.size():
		var d: Dictionary = map.structs[i]
		var s := Struct.new()
		s.id = i
		s.kind = d["kind"]
		s.pos = d["pos"]
		s.yaw = d["yaw"]
		s.cells = d["cells"]
		s.max_hp = d["hp"]
		s.hp = s.max_hp
		s.built = d["built"]
		s.blocks = d["blocks"]
		s.slot = d["slot"]
		s.top = d["top"]
		s.weapon = d["weapon"]
		# Поле из карты, не из события: обе стороны строят её из одного зерна.
		s.camp = int(d.get("camp", -1))
		s.model = d.get("model", "?")
		s.model_at = d.get("model_at", s.pos)
		structs.append(s)
		if s.kind in YardSites.KINDS:
			# Расширение хижины не должно менять исходные клетки карты.
			s.cells = s.cells.duplicate()
			yards.houses.append(s)
		if s.camp >= 0:
			_camp_plots[s.camp].append(s)
		if s.kind == "camp_workshop":
			camp_workshops.append(s)
		elif Defs.CAMP_BONUS.has(s.kind):
			_camp_support.append(s)
		if s.kind == "farm":
			farms.append(s)
		elif s.kind == "bridge":
			bridges.append(s)
		if s.camp < 0 and s.kind != "hut" and Defs.STRUCT[s.kind].has("train"):
			_army_yards.append(s)
			for kind: String in Defs.STRUCT[s.kind]["train"]:
				_army_home[kind] = s
			for kind: String in Defs.STRUCT[s.kind].get("specialties", []):
				_army_home[kind] = s
		for cell in s.cells:
			if s.kind == "bridge":
				bridge_at[cell] = i + 1
			else:
				block[cell] = i + 1
		if s.kind == "sanctuary":
			sanctuary = s
	for i in map.nodes.size():
		var d: Dictionary = map.nodes[i]
		var n := ResNode.new()
		n.id = i
		n.kind = d["kind"]
		n.model = d["model"]
		n.pos = d["pos"]
		n.yaw = d["yaw"]
		n.scale = d["scale"]
		n.left = d["left"]
		nodes.append(n)
	_index_nodes()
	_init_torches()
	moat.resize(Defs.GRID * Defs.GRID)
	_fill_moat()


# ---------- вопросы к состоянию ----------

## Огород во дворе работает и после потери обоих полей.
func food_yield() -> int:
	var food := Defs.GARDEN_FOOD
	for field in farms:
		if field.alive() and field.burn <= 0.0:
			food += Defs.FARM_FOOD
	return food


## До ближайшей точки прямоугольника, в том числе у длинной стороны и на углу.
func farm_gap(field: Struct, pos: Vector3) -> float:
	var delta := Vector2(pos.x - field.pos.x, pos.z - field.pos.z).abs() - Defs.FARM_HALF
	return delta.max(Vector2.ZERO).length()


## Расстояние по земле до края ближайшей клетки, в том числе у длинной стены.
func struct_gap(p: Vector3, s: Struct) -> float:
	var best := 1.0e9
	var half := Defs.CELL * 0.5
	for c in s.cells:
		var ctr := WorldMap.cell_center(int(c))
		var dx := maxf(absf(p.x - ctr.x) - half, 0.0)
		var dz := maxf(absf(p.z - ctr.z) - half, 0.0)
		var d := sqrt(dx * dx + dz * dz)
		if d < best:
			best = d
	return best


func ground(x: float, z: float) -> float:
	var y := map.height(x, z)
	var cell := WorldMap.cell_of(x, z)
	var b := bridge_at[cell]
	if b > 0 and structs[b - 1].alive():
		return maxf(y, 0.6)
	if not moat_owner.is_empty() and moat[cell] != 0:
		return y - moat_drop(x, z, moat[cell])
	return y


## Берём фактический шаг после скольжения вдоль преград. На склоне холма
## даже выход из углубления может идти под гору, тогда скорость прежняя.
func crater_step(pos: Vector3, to: Vector3) -> Vector3:
	if craters.is_empty():
		return to
	var depth := map.crater_depth(pos.x, pos.z)
	if depth <= 0.0 or map.crater_depth(to.x, to.z) >= depth - 0.00001:
		return to
	# Взрыв мог закрыть клетку под ногами. Выход из неё оставляем свободным.
	if map.deep_cells > 0 and map.crater_blocks(WorldMap.cell_of(pos.x, pos.z)):
		return to
	if ground(to.x, to.z) <= ground(pos.x, pos.z) + 0.00001:
		return to
	return pos.lerp(to, Defs.CRATER_UPHILL)


func struct_at(cell: int) -> Struct:
	var b := block[cell]
	return structs[b - 1] if b > 0 else null


## Может ли герой стоять в клетке. Свои ворота и двери героя пропускают.
func hero_can_enter(cell: int) -> bool:
	if moat[cell] == CLIFF:
		return false
	if map.deep_cells > 0 and map.crater_blocks(cell):
		return false
	var kind := map.cells[cell]
	if kind == WorldMap.ROCK:
		return false
	if kind == WorldMap.WATER:
		var b := bridge_at[cell]
		return b > 0 and structs[b - 1].alive()
	var s := struct_at(cell)
	if s == null or not s.blocks or not s.alive():
		return true
	return s.is_gate()


## Юг 0, север 1, восток 2, запад 3. Так же, как сторона стены по знаку координаты.
func ring_side(s: Struct) -> int:
	if absf(s.pos.z) >= absf(s.pos.x):
		return 0 if s.pos.z > 0.0 else 1
	return 2 if s.pos.x > 0.0 else 3


## Шаг клетки наружу от замка. Ров лежит в эту сторону от секции.
func ring_out_step(side: int) -> int:
	match side:
		0:
			return Defs.GRID
		1:
			return -Defs.GRID
		2:
			return 1
	return -1


func moat_at(cell: int) -> bool:
	return cell >= 0 and cell < moat.size() and moat[cell] != 0


## Пешие и машины во рву. Летуны ров не замечают. Правило одно для хода и для подсказки скорости.
func moat_mul(x: float, z: float, flying: bool) -> float:
	if flying or moat[WorldMap.cell_of(x, z)] != SHALLOW:
		return 1.0
	return Defs.RING_MOAT_SLOW


## Рельеф рва накладывается поверх воронок. Проходимость ямы при этом
## не меняется, и рабочие не примут сам ров за заказ на засыпку.
static func moat_drop(x: float, z: float, kind: int) -> float:
	if kind == CLIFF:
		return Defs.RING_CLIFF
	if kind != SHALLOW:
		return 0.0
	var away := maxf(absf(x), absf(z)) - Defs.RING - Defs.CELL * 0.5
	var along := minf(absf(x), absf(z))
	var ends := minf(along - Defs.CELL, Defs.RING + Defs.CELL * 0.5 - along)
	var bank := minf(away, Defs.CELL * Defs.RING_MOAT_DEPTH - away)
	return Defs.RING_SHALLOWS * clampf(minf(bank, ends), 0.0, 1.0)


## Одна полоса шириной с клетку напротив места, где герой строил стену.
func moat_lane(s: Struct) -> int:
	return WorldMap.cell_of(s.pos.x, s.pos.z)


func _moat_shape(s: Struct) -> int:
	return CROSSING if s.moat_fill >= Defs.RING_LOADS else s.tier - 1


func moat_offer(s: Struct) -> Dictionary:
	if not s.built or s.kind != "rwall":
		return {}
	if s.tier == 3 and s.moat_fill > 0 and not is_night():
		return {"s": s, "what": "moat_clear", "cost": Defs.RING_CLEAR_COST, "text": "Расчистить ров · насыпь %d%% (%s)" % [moat_percent(s), Defs.cost_text(Defs.RING_CLEAR_COST)]}
	if not s.alive():
		return {}
	if s.tier == 1:
		return {"s": s, "what": "moat", "cost": Defs.RING_SHALLOWS_COST, "text": "Выкопать мелкий ров · скорость −%d%% (%s)" % [roundi((1.0 - Defs.RING_MOAT_SLOW) * 100), Defs.cost_text(Defs.RING_SHALLOWS_COST)]}
	if s.tier == 2:
		return {"s": s, "what": "moat", "cost": Defs.RING_CLIFF_COST, "text": "Углубить ров · пехоте придётся делать насыпь (%s)" % Defs.cost_text(Defs.RING_CLIFF_COST)}
	return {}


func moat_percent(s: Struct) -> int:
	return roundi(s.moat_fill * 100.0 / Defs.RING_LOADS)


func moat_note(s: Struct) -> String:
	if s.tier == 1:
		return "Стена без рва"
	if s.tier == 2:
		return "Мелкий ров · скорость наземных войск −%d%%" % roundi((1.0 - Defs.RING_MOAT_SLOW) * 100)
	if s.moat_fill >= Defs.RING_LOADS:
		return "Переход открыт · расчистите ров днём"
	if s.moat_fill > 0:
		return "Глубокий ров · насыпь %d%% · расчистка днём" % moat_percent(s)
	return "Обрыв · пехота может насыпать переход"


## Перед воротами оставляем сухой проход на всю ширину створа.
func _fill_moat() -> void:
	var n := Defs.GRID * Defs.GRID
	if moat.size() != n:
		moat.resize(n)
	moat.fill(0)
	moat_owner.clear()
	deep_moats.clear()
	_moat_shapes.clear()
	for s: Struct in structs:
		if s.kind == "rwall" and s.built and s.tier >= 2:
			_moat_stamp(s)


func _moat_stamp(s: Struct) -> void:
	_moat_shapes[s.id] = _moat_shape(s)
	var step := ring_out_step(ring_side(s))
	if s.tier == 3:
		deep_moats.append(s)
	var cells := s.cells.duplicate()
	if absi(step) == 1:
		# Торец у угла кольца принадлежит поперечной стене.
		cells.append(WorldMap.cell_of(s.pos.x, signf(s.pos.z) * Defs.RING))
	var lane := moat_lane(s)
	for c in cells:
		var kind := SHALLOW if s.tier == 2 else CLIFF
		if c == lane and s.moat_fill >= Defs.RING_LOADS:
			kind = CROSSING
		for d in Defs.RING_MOAT_DEPTH:
			var m := c + step * (d + 1)
			moat[m] = kind
			moat_owner[m] = s


## Помещается ли герой в точке целиком: четыре угла следа и круги живых залежей.
func hero_fits(x: float, z: float) -> bool:
	var r := Defs.HERO_RADIUS
	for off in [Vector2(r, r), Vector2(-r, r), Vector2(r, -r), Vector2(-r, -r)]:
		if not hero_can_enter(WorldMap.cell_of(x + off.x, z + off.y)):
			return false
	return not _hits_node(x, z)


## Лестница во двор есть у середины севера, востока и запада и у южных сегментов по бокам от ворот.
## Северные ворота занимают середину и лестницу снимают: это уже не стена.
func is_stair_wall(s: Struct) -> bool:
	if s == null or s.kind != "wall":
		return false
	var side := ring_side(s)
	if side == 1:
		return absf(s.pos.x) < 2.0
	if side == 0:
		return absf(absf(s.pos.x) - 8.0) < 0.75
	return absf(s.pos.z) < 2.0


## Живая наружная стена под точкой. Ворота, цитадель и кольцо — не ход по верху.
func _outer_wall_at(x: float, z: float) -> Struct:
	var s := struct_at(WorldMap.cell_of(x, z))
	if s != null and s.kind == "wall" and s.blocks and s.alive():
		return s
	return null


func _wall_deck(s: Struct) -> float:
	return Defs.WALL2_TOP if s.kind == "wall" and s.tier >= 2 else Defs.WALL_TOP


## Внутрь двора от сегмента. Снаружи лестницы нет: на стену поднимаются только из двора.
func _wall_inward(s: Struct) -> Vector3:
	if absf(s.pos.x) > absf(s.pos.z):
		return Vector3(-signf(s.pos.x), 0.0, 0.0)
	if s.pos.z >= 0.0:
		return Vector3(0.0, 0.0, -1.0)
	return Vector3(0.0, 0.0, 1.0)


## Нижняя и верхняя точки для гарнизона. На участке с каменными ступенями
## идём по ним, на остальных оставляем середину свободной под жаровню.
func ladder_end(s: Struct, top: bool) -> Vector3:
	var inward := _wall_inward(s)
	var p := s.pos
	if is_stair_wall(s):
		p += inward * (Defs.CELL * 0.5 + (0.0 if top else Defs.STAIR_RUN))
	else:
		p += Vector3(-inward.z, 0.0, inward.x) * Defs.LADDER_OFFSET
		p += inward * (Defs.LADDER_LIP if top else Defs.LADDER_BASE)
	p.y = ground(s.pos.x, s.pos.z) + _wall_deck(s) if top else ground(p.x, p.z)
	return p


## Если под стеной вплотную стоит дом, поднимаемся с соседнего целого
## участка той же стены. Ворота и проломы не перепрыгиваем.
func ladder_access(s: Struct) -> Struct:
	var foot := ladder_end(s, false)
	if hero_fits(foot.x, foot.z):
		return s
	var inward := _wall_inward(s)
	var along := Vector3(-inward.z, 0.0, inward.x) * Defs.CELL * 2.0
	for p: Vector3 in [s.pos + along, s.pos - along]:
		var other := _outer_wall_at(p.x, p.z)
		if other == null or other.tier < 2 or ring_side(s) != ring_side(other):
			continue
		foot = ladder_end(other, false)
		if hero_fits(foot.x, foot.z):
			return other
	return null


## across — метры от центра стены во двор, along — вдоль сегмента.
func _stair_frame(s: Struct, x: float, z: float) -> Vector2:
	var inward := _wall_inward(s)
	var rel_x := x - s.pos.x
	var rel_z := z - s.pos.z
	var across := rel_x * inward.x + rel_z * inward.z
	var along := rel_x * (-inward.z) + rel_z * inward.x
	return Vector2(across, along)


## 1 у внутренней грани стены, 0 у нижнего конца во дворе. Мимо лестницы — −1.
func _stair_t_on(s: Struct, x: float, z: float) -> float:
	if not is_stair_wall(s) or not s.alive():
		return -1.0
	var frame := _stair_frame(s, x, z)
	if absf(frame.y) > Defs.STAIR_HALF:
		return -1.0
	var inner := Defs.CELL * 0.5
	var far := inner + Defs.STAIR_RUN
	if frame.x < inner - 0.2 or frame.x > far + 0.2:
		return -1.0
	return clampf(1.0 - (frame.x - inner) / Defs.STAIR_RUN, 0.0, 1.0)


func _stair_wall(x: float, z: float) -> Struct:
	var best: Struct = null
	var best_t := -1.0
	for s: Struct in structs:
		if not is_stair_wall(s):
			continue
		var t := _stair_t_on(s, x, z)
		if t > best_t:
			best_t = t
			best = s
	return best


func _stair_t(x: float, z: float) -> float:
	var s := _stair_wall(x, z)
	if s == null:
		return -1.0
	return _stair_t_on(s, x, z)


## Уже на верху или на лестнице. В проломе на уровне земли — нет: починку по-прежнему выносит.
func on_wall_walk(p: Vector3) -> bool:
	var wall := _outer_wall_at(p.x, p.z)
	if wall != null and p.y >= ground(p.x, p.z) + _wall_deck(wall) * 0.55:
		return true
	return _stair_t(p.x, p.z) >= 0.2


## Снимок отбрасывает сотые метра высоты. Выше гребня дракон ещё в полёте.
func drake_on_wall(e: Enemy) -> bool:
	if not e.alive or Defs.ENEMIES[e.kind]["role"] != "drake":
		return false
	var wall := _outer_wall_at(e.pos.x, e.pos.z)
	if wall == null:
		return false
	var top := Defs.WALL2_CREST if wall.tier == 2 else Defs.WALL_TOP
	return e.lift <= top and top - e.lift < 0.1


## Между соседними секциями боевого хода зубцы не перекрывают взмах вдоль стены.
func sword_reaches(h: Hero, e: Enemy, dir: Vector3) -> bool:
	if not e.alive or (e.lift > Defs.SWORD_LIFT and Defs.ENEMIES[e.kind]["role"] != "drake"):
		return false
	var to := Vector3(e.pos.x - h.pos.x, 0, e.pos.z - h.pos.z)
	var d := to.length()
	if d - float(Defs.ENEMIES[e.kind]["r"]) > Defs.SWORD_RANGE:
		return false
	return d <= 0.7 or to.dot(dir) / d >= Defs.SWORD_ARC


func sword_along_wall(pos: Vector3, e: Enemy) -> bool:
	if not drake_on_wall(e) or absf(e.pos.y + e.lift - pos.y) > Defs.SWORD_LIFT:
		return false
	var start := _outer_wall_at(pos.x, pos.z)
	return start != null and on_wall_walk(pos) and ring_side(start) == ring_side(_outer_wall_at(e.pos.x, e.pos.z))


## Стена укрывает так же, как двор: сумка сдаётся, регенерация идёт, хвост ночи не цепляется.
func hero_sheltered(p: Vector3) -> bool:
	return inside_walls(p) or on_wall_walk(p)


## Высота шага. На стену с земли не подбрасывает: только если уже шёл по верху или с верхней лестницы.
func hero_surface_y(x: float, z: float, from: Vector3) -> float:
	var wall := _outer_wall_at(x, z)
	if wall != null:
		if on_wall_walk(from) or _stair_meets(from, wall):
			return ground(x, z) + _wall_deck(wall)
		return ground(x, z)
	var stair := _stair_wall(x, z)
	if stair != null:
		var t := _stair_t_on(stair, x, z)
		if t >= 0.0:
			return ground(x, z) + _wall_deck(stair) * t
	return ground(x, z)


func _stair_meets(from: Vector3, wall: Struct) -> bool:
	var stair := _stair_wall(from.x, from.z)
	return stair == wall and _stair_t_on(stair, from.x, from.z) >= 0.72


## Только обычная ходьба. Для рывков, отскока и проверки прямой дороги остаётся hero_try_step.
func hero_walk_step(pos: Vector3, step: Vector3) -> Vector3:
	var direct := hero_try_step(pos, step)
	if step.is_zero_approx() or direct == pos + step:
		return direct
	# У косого шага уже есть скольжение. Помогаем, когда вдоль
	# препятствия остаётся меньше половины обычной скорости.
	if (direct - pos).length_squared() >= step.length_squared() * 0.25 or on_wall_walk(pos):
		return direct
	if direct != pos and (is_zero_approx(step.x) or is_zero_approx(step.z)):
		return direct # уже выравниваемся в створе ворот
	var forward := step.normalized()
	var side := Vector3(-forward.z, 0, forward.x)
	if not _hits_node(pos.x + step.x, pos.z + step.z):
		if not _walk_building(pos + step):
			return direct
		# Вдоль фасада держим касательную, чтобы не отводить героя назад.
		side = Vector3.RIGHT if absf(step.z) >= absf(step.x) else Vector3.BACK
		if side.dot(step) < 0.0:
			side = -side
	var gap := Defs.HERO_RADIUS * 0.5
	var best := INF
	var turn := Vector3.ZERO
	for axis: Vector3 in [side, -side]:
		var distance := gap
		while distance < best and distance <= Defs.HERO_DETOUR:
			var at := pos + axis * distance
			if not hero_fits(at.x, at.z):
				break
			# За углом должен помещаться герой. Не заводим его в тупик
			# между двумя соседними деревьями, где нет шага вперёд.
			var ahead := gap
			while ahead <= Defs.CELL:
				var probe := at + forward * ahead
				if not hero_fits(probe.x, probe.z):
					break
				ahead += gap
			if ahead > Defs.CELL:
				best = distance
				turn = axis
				break
			distance += gap
	if turn == Vector3.ZERO:
		return direct
	var next := pos + turn * minf(best, step.length())
	return next if hero_fits(next.x, next.z) and _stair_t(next.x, next.z) < 0.0 else direct


## У берега, рва и крепостной стены герой ждёт поворота игрока.
func _walk_building(at: Vector3) -> bool:
	var r := Defs.HERO_RADIUS
	for off in [Vector2(r, r), Vector2(-r, r), Vector2(r, -r), Vector2(-r, -r)]:
		var s := struct_at(WorldMap.cell_of(at.x + off.x, at.z + off.y))
		if s != null and s.blocks and s.alive() and not s.is_gate() and s.kind not in ["wall", "cwall", "rwall", "gatetower", "tower", "turret"]:
			return true
	return false


## Шаг героя. Стена проходима только по верху своей стороны и только с её лестницы.
## С середины лестницы во двор не сходят: вниз — по ней же. Упор внизу лестницы — как у двора.
func hero_try_step(pos: Vector3, step: Vector3) -> Vector3:
	var on_wall := on_wall_walk(pos)
	if not on_wall and not hero_fits(pos.x, pos.z):
		return pos + step
	var out := pos
	if _hero_step_ok(out, out.x + step.x, out.z):
		out.x += step.x
	if _hero_step_ok(out, out.x, out.z + step.z):
		out.z += step.z
	if out == pos and not on_wall and not step.is_zero_approx():
		return _hero_gate_slide(pos, step)
	return out


## При прямом шаге середина следа уже смотрит в створ, а одно плечо упёрлось в кладку.
## Тратим шаг на скольжение вдоль неё. Вперёд герой пойдёт со следующего шага.
func _hero_gate_slide(pos: Vector3, step: Vector3) -> Vector3:
	var front := pos + step + step.normalized() * Defs.HERO_RADIUS
	var cell := WorldMap.cell_of(front.x, front.z)
	var gate := struct_at(cell)
	if gate == null or not gate.is_gate() or not gate.alive() or not hero_can_enter(cell):
		return pos
	var inward := _wall_inward(gate)
	var side := Vector3(-inward.z, 0, inward.x)
	if not is_zero_approx(step.dot(side)):
		return pos
	# Створ шириной две клетки. Оставляем миллиметр, чтобы не попасть ровно на границу клетки.
	var offset := (pos - gate.pos).dot(side)
	var shift := absf(offset) + Defs.HERO_RADIUS - Defs.CELL + 0.001
	if shift <= 0.0 or shift > Defs.HERO_GATE_SLIDE:
		return pos
	var toward := -side * signf(offset)
	var shoulder := front - toward * Defs.HERO_RADIUS
	var jamb := struct_at(WorldMap.cell_of(shoulder.x, shoulder.z))
	if jamb == null or not jamb.blocks or not jamb.alive() or jamb.kind not in ["cwall", "gatetower", "wall", "rwall"]:
		return pos
	var aligned := pos + toward * shift
	var slide := pos.move_toward(aligned, step.length())
	if not _hero_step_ok(pos, slide.x, slide.z) or not hero_fits(aligned.x + step.x, aligned.z + step.z):
		return pos
	return slide


func _hero_step_ok(from: Vector3, x: float, z: float) -> bool:
	var to_wall := _outer_wall_at(x, z)
	var from_wall := _outer_wall_at(from.x, from.z)
	if to_wall != null:
		if from_wall != null:
			return ring_side(to_wall) == ring_side(from_wall)
		var from_stair := _stair_wall(from.x, from.z)
		return from_stair == to_wall and _stair_t_on(from_stair, from.x, from.z) >= 0.72
	var to_stair := _stair_wall(x, z)
	if to_stair != null:
		var to_t := _stair_t_on(to_stair, x, z)
		if from_wall != null:
			return to_stair == from_wall and to_t >= 0.72
		var from_stair := _stair_wall(from.x, from.z)
		if from_stair != null:
			return from_stair == to_stair
		return to_t <= 0.28 and hero_fits(x, z)
	if from_wall != null:
		return false
	if _stair_t(from.x, from.z) > 0.28:
		return false
	return hero_fits(x, z)


## Радиус круга преграды: базовый из Defs, умноженный на масштаб этой залежи.
func node_radius(n: ResNode) -> float:
	if not Defs.NODES.has(n.kind):
		return 0.0
	var base: float = float(Defs.NODES[n.kind]["r"])
	return base * n.scale


func node_blocks(cell: int) -> bool:
	return cell >= 0 and cell < node_block.size() and node_block[cell] != 0


## Круг героя пересекает круг живой залежи. Смотрим только клетку точки и соседние:
## радиус с масштабом плюс радиус героя меньше стороны клетки, дальше залежь не достаёт.
func _hits_node(x: float, z: float) -> bool:
	var g := Defs.GRID
	var cell := WorldMap.cell_of(x, z)
	var cx := cell % g
	var cz := int(cell / g)
	var hr := Defs.HERO_RADIUS
	for dz in [-1, 0, 1]:
		var nz: int = cz + int(dz)
		if nz < 0 or nz >= g:
			continue
		for dx in [-1, 0, 1]:
			var nx: int = cx + int(dx)
			if nx < 0 or nx >= g:
				continue
			var bin: Array = _node_bin.get(nz * g + nx, [])
			for n: ResNode in bin:
				if n.left <= 0:
					continue
				var rad := node_radius(n)
				var ddx := n.pos.x - x
				var ddz := n.pos.z - z
				var lim := hr + rad
				if ddx * ddx + ddz * ddz < lim * lim:
					return true
	return false


func _index_nodes() -> void:
	_node_bin = {}
	node_block.resize(Defs.GRID * Defs.GRID)
	node_fit.resize(Defs.GRID * Defs.GRID)
	for n in nodes:
		# В индекс преград не попадают ни пролесок, ни саженцы. При росте индекс строится заново.
		if node_radius(n) <= 0.0:
			continue
		var c := WorldMap.cell_of(n.pos.x, n.pos.z)
		var bin: Array = _node_bin.get(c, [])
		bin.append(n)
		_node_bin[c] = bin
	_rebuild_node_block()


## Клетка, где стоит живая залежь, закрыта всегда. Соседняя — только если круг
## дотягивается до её центра. До центра соседней клетки больше метра, поэтому
## ствол (около полуметра) её не занимает, а крупный валун у самого края — занимает.
## Иначе лес запечатал бы проходы: враги идут в центр клетки, а не в каждый угол.
func _rebuild_node_block() -> void:
	node_block.fill(0)
	node_fit.fill(0)
	var g := Defs.GRID
	for n in nodes:
		_mark_node(n, Rect2i(0, 0, g, g))
	# Плечо героя достаёт до круга залежи только по соседству: меток хватает вокруг бинов.
	for c in _node_bin:
		var cx := int(c) % g
		var cz := int(int(c) / g)
		for dz in [-1, 0, 1]:
			var nz: int = cz + int(dz)
			if nz < 0 or nz >= g:
				continue
			for dx in [-1, 0, 1]:
				var nx: int = cx + int(dx)
				if nx < 0 or nx >= g:
					continue
				_mark_fit(nz * g + nx)


## Метка одной клетки: герой, вставший в её центр, уже задевает круг живой залежи.
func _mark_fit(cell: int) -> void:
	var ctr := WorldMap.cell_center(cell)
	node_fit[cell] = 1 if _hits_node(ctr.x, ctr.z) else 0


## Удар меняет остаток одной залежи: пересчёт только клеток вокруг неё. Полный обход
## на каждый удар работяг и носильщиков не влезал в долгий тик, когда залежей стало втрое больше.
func _reblock_near(n: ResNode) -> void:
	var g := Defs.GRID
	var home := WorldMap.cell_of(n.pos.x, n.pos.z)
	var cx := home % g
	var cz := int(home / g)
	var area := Rect2i(cx - 1, cz - 1, 3, 3).intersection(Rect2i(0, 0, g, g))
	for z in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			node_block[z * g + x] = 0
			_mark_fit(z * g + x)
	# Залежь задевает клетки не дальше соседней, поэтому хватает бинов на две клетки вокруг.
	for z in range(maxi(cz - 2, 0), mini(cz + 3, g)):
		for x in range(maxi(cx - 2, 0), mini(cx + 3, g)):
			var bin: Array = _node_bin.get(z * g + x, [])
			for other: ResNode in bin:
				_mark_node(other, area)


## Отметка одной залежи, только в клетках area.
func _mark_node(n: ResNode, area: Rect2i) -> void:
	var rad := node_radius(n)
	if n.left <= 0 or rad <= 0.0:
		return
	var g := Defs.GRID
	var home := WorldMap.cell_of(n.pos.x, n.pos.z)
	var cx := home % g
	var cz := int(home / g)
	if area.has_point(Vector2i(cx, cz)):
		node_block[home] = 1
	if rad <= 1.0:
		return
	for dz in [-1, 0, 1]:
		var nz: int = cz + int(dz)
		if nz < 0 or nz >= g:
			continue
		for dx in [-1, 0, 1]:
			if int(dx) == 0 and int(dz) == 0:
				continue
			var nx: int = cx + int(dx)
			if nx < 0 or nx >= g or not area.has_point(Vector2i(nx, nz)):
				continue
			var nc: int = nz * g + nx
			var c := WorldMap.cell_center(nc)
			var ddx := n.pos.x - c.x
			var ddz := n.pos.z - c.z
			if ddx * ddx + ddz * ddz <= rad * rad:
				node_block[nc] = 1


## Подсказка и сам удар считают груз по свободным местам на момент обращения.
## Запас залежи измеряется в ударах, даже если поместилась лишь часть порции.
func gather_target(h: Hero, dir: Vector3) -> Dictionary:
	var got := _gather_source(h, dir)
	if got.is_empty():
		return got
	var room := maxi(0, carry_cap() - h.carried())
	var node: ResNode = got.get("node")
	if node != null and node.needs_wood_room(room):
		got["room_hint"] = "Нужно %d мест в мешке — отнеси добычу в замок" % got["gain"]
		room = 0
	elif room == 0:
		got["room_hint"] = "Мешок полон — отнеси добычу в замок"
	if node != null:
		got["left_after"] = node.left - (1 if room > 0 else 0)
		if node.kind == "tree_thin":
			got["fell_gain"] = mini(room, int(Defs.NODES.tree_thin.gain))
	var gain := mini(room, int(got["gain"]))
	got["gain"] = gain
	# При разборе домика сначала берём дерево, камень — на оставшиеся места.
	if got.has("res2"):
		got["gain2"] = mini(room - gain, int(got["gain2"]))
	return got


## Бесконечный источник берём, только если он ближе залежи.
func _gather_source(h: Hero, dir: Vector3) -> Dictionary:
	var node := node_in_reach(h, dir)
	var limit := Defs.GATHER_REACH
	if node != null:
		limit = Vector2(node.pos.x - h.pos.x, node.pos.z - h.pos.z).length()
	var pit: Struct = null
	var pit_d := limit
	for s in structs:
		if not Defs.PITS.has(s.kind) or not s.built or not s.alive():
			continue
		var to := Vector3(s.pos.x - h.pos.x, 0.0, s.pos.z - h.pos.z)
		var d := to.length()
		if d >= pit_d:
			continue
		if d >= 1.0 and to.dot(dir) / d <= 0.1:
			continue
		pit_d = d
		pit = s
	var bush := -1
	for i in berries.size():
		var to := Vector3(berries[i].x - h.pos.x, 0.0, berries[i].z - h.pos.z)
		var d := to.length()
		if d < pit_d and (d < 1.0 or to.dot(dir) / d > 0.1):
			pit_d = d
			bush = i
	if bush >= 0:
		return {"what": "berry", "index": bush, "res": "food", "gain": Defs.BERRY_FOOD, "pos": berries[bush]}
	if pit != null:
		var pit_info: Dictionary = Defs.PITS[pit.kind]
		return {"what": pit.kind, "s": pit, "res": String(pit_info["res"]), "gain": int(pit_info["gain"]), "pos": pit.pos}
	if node == null:
		return {}
	var info: Dictionary = Defs.NODES[node.kind]
	var got := {"what": "node", "node": node, "res": String(info["res"]), "gain": node.hit_gain(), "pos": node.pos}
	# Второй ресурс залежи (домики хутора дают и дерево, и камень) — необязательные ключи Defs.NODES.
	if info.has("res2"):
		got["res2"] = String(info["res2"])
		got["gain2"] = int(info["gain2"])
	return got


## Залежь или дерево, по которым попадёт удар героя в сторону dir. Одно правило для сервера и подсказки.
func node_in_reach(h: Hero, dir: Vector3) -> ResNode:
	var best: ResNode = null
	var best_d := Defs.GATHER_REACH
	for n in nodes:
		if n.left <= 0 or n.kind == "sapling":
			continue
		var to := Vector3(n.pos.x - h.pos.x, 0, n.pos.z - h.pos.z)
		var d := to.length()
		if d < best_d and (d < 1.0 or to.dot(dir) / d > 0.1):
			best_d = d
			best = n
	return best


func inside_walls(p: Vector3) -> bool:
	return absf(p.x) < Defs.WALL - 1.0 and absf(p.z) < Defs.WALL - 1.0


## На соседних сегментах чередуем огонь на парапете и на наружной скобе.
## На длинной секции кольца ставим огонь ближе к створу, на линии кладки.
func _init_torches() -> void:
	torch_mounts.resize(Defs.CASTLE_TORCHES.size())
	for s in structs:
		if s.kind != "wall" and s.kind != "rwall":
			continue
		var along := minf(absf(s.pos.x), absf(s.pos.z))
		if along == 0.0:
			continue
		var mount := TorchMount.new()
		mount.wall = s
		mount.base = s.pos
		mount.outside = s.kind == "wall" and int(along) % 8 == 0
		if s.kind == "rwall":
			if absf(s.pos.x) > absf(s.pos.z):
				mount.base.z = signf(s.pos.z) * 8.0
			else:
				mount.base.x = signf(s.pos.x) * 8.0
		mount.slot = -1
		var best := Defs.CASTLE_TORCH_SECTION
		for i in Defs.CASTLE_TORCHES.size():
			var p := Defs.CASTLE_TORCHES[i]
			# Внутреннюю стену обслуживают со двора, не через ворота.
			if s.kind == "wall" and not inside_walls(p):
				continue
			var d := mount.base.distance_to(p)
			if d < best:
				best = d
				mount.slot = i
		if mount.slot >= 0:
			torch_mounts.append(mount)
	torch_lit.resize(torch_mounts.size())


## Основание огня для вида и ближнего звука. Работяги идут только к наземным.
func torch_pos(i: int) -> Vector3:
	var mount := torch_mounts[i]
	if mount == null:
		var p := Defs.CASTLE_TORCHES[i]
		return Vector3(p.x, ground(p.x, p.z), p.z)
	var inward := _wall_inward(mount.wall)
	var deck := _wall_deck(mount.wall)
	if mount.outside:
		return mount.base - inward * 1.24 + Vector3.UP * (deck - 2.45)
	# На внутреннем бортике, в стороне от смолы и подальше от середины прохода.
	return mount.base + inward * (1.38 if deck > Defs.WALL_TOP else 1.06) + Vector3.UP * (deck + 0.30)


func north_gate_open() -> bool:
	var gate := struct_at(WorldMap.cell_of(0.0, -Defs.WALL))
	return gate != null and gate.kind == "gate" and gate.alive()


func torch_slot_open(i: int) -> bool:
	if i < 0 or i >= torch_lit.size():
		return false
	var mount := torch_mounts[i]
	if mount != null:
		var s := mount.wall
		# При разборе модели на обломки первыми осыпаются верхние камни.
		if not s.alive() or s.hp < s.max_hp * 0.995 or (s.kind != "wall" and s.kind != "rwall"):
			return false
		if s.pos.z <= -Defs.WALL and (mount.outside or s.kind == "rwall"):
			return north_gate_open()
		return true
	var p := Defs.CASTLE_TORCHES[i]
	var cell := WorldMap.cell_of(p.x, p.z)
	if p.z < -Defs.WALL and not north_gate_open():
		return false
	return not moat_at(cell) and hero_can_enter(cell) and not node_blocks(cell) and node_fit[cell] == 0


func any_torch_lit() -> bool:
	for i in torch_lit.size():
		if torch_lit[i] != 0:
			return true
	return false


func lit_torch_count() -> int:
	var n := 0
	for i in torch_lit.size():
		if torch_lit[i] != 0:
			n += 1
	return n


func has_building(kind: String) -> bool:
	for s in structs:
		if s.kind == kind and s.built and s.alive():
			return true
	return false


func carry_cap() -> int:
	return Defs.HERO_CARRY_STORE if has_building("storehouse") else Defs.HERO_CARRY


## Боец закреплён за живой башней с орудием, дозорной вышкой или шпилем магов. Пока так — не в отряде, даже по пути наверх.
func on_post(u: Soldier) -> bool:
	if u == null or not u.alive or u.crew < 0 or u.crew >= structs.size():
		return false
	var tower := structs[u.crew]
	if tower.post <= 0 or not tower.alive() or tower.crew != u.id:
		return false
	if tower.weapon != "":
		return true
	if tower.kind == "mage_tower":
		return tower.tier >= 2 and tower.built
	return tower.kind == "watchtower" and tower.built


## Уже на площадке, а не на пути к ней. С земли её достают все, сверху — только стрелки и летуны.
func on_platform(u: Soldier) -> bool:
	if not on_post(u):
		return false
	if structs[u.crew].kind == "field_gun":
		return u.pos.distance_to(structs[u.crew].pos) <= Defs.CREW_ASIDE + 0.2
	return u.pos.y >= structs[u.crew].top - 0.75


func griffin_high(u: Soldier) -> bool:
	return u.kind == "griffin" and u.pos.y - ground(u.pos.x, u.pos.z) > Defs.SWORD_LIFT


## Живой боец, числящийся за постом. Номер берётся из строения: снимок солдата может отстать.
func crew_man(s: Struct) -> Soldier:
	if s.crew < 0:
		return null
	var u: Soldier = soldiers.get(s.crew)
	if u == null or not u.alive:
		return null
	if u.crew >= 0 and u.crew != s.id:
		return null
	return u


## Лёгкий самострел куплен, вышка цела. Ярус лежит на строении и починка его не снимает.
func watch_bow(s: Struct) -> bool:
	return s.kind == "watchtower" and s.built and s.alive() and s.tier >= 2


## Башня с орудием, целая дозорная вышка или купленный шпиль — у всех один ключ C.
func crew_tower(s: Struct) -> bool:
	if not s.alive():
		return false
	if s.weapon != "":
		return true
	if s.kind == "mage_tower":
		return s.built and s.tier >= 2
	return s.kind == "watchtower" and s.built


## Подсказка у башни с орудием, у дозорной вышки или у шпиля. Та же запись решает, что сделает команда crew.
func crew_prompt(s: Struct) -> Dictionary:
	if s.kind == "watchtower":
		return _watch_crew_prompt(s)
	if s.kind == "mage_tower":
		return _spire_crew_prompt(s)
	if s.post > 0:
		if crew_man(s) != null:
			return {"what": "recall", "s": s, "text": "Отозвать расчёт", "key": "C"}
		return _waiting_archer_prompt(s)
	if not has_building("barracks_bow"):
		return {"what": "need", "s": s, "text": "Для расчёта нужна казарма лучников", "key": ""}
	return {"what": "assign", "s": s, "text": "Поставить расчёт: лучник из казармы", "key": "C"}


## Даже при разрушенной казарме игрок может снять прежний заказ по C.
func _waiting_archer_prompt(s: Struct) -> Dictionary:
	var text := "Отозвать заказ · ждём лучника · " + _archer_wait_reason()
	return {"what": "wait", "s": s, "text": text, "key": "C"}


func _archer_wait_reason() -> String:
	var need := _army_requirement("archer")
	if need != "":
		return need
	var yard: Struct = _army_home["archer"]
	var ring := train_ring(yard)
	if ring.get("kind") == "archer":
		if ring["short"] != "":
			var cost: Dictionary = ring["cost"]
			var missing := int(cost["food"]) - int(stock.get("food", 0))
			if missing > 0:
				return "дождитесь урожая, нужно ещё %d еды" % missing
			return "не хватает " + String(ring["short"])
		return "идёт наём, дождитесь бойца"
	var alive := 0
	var away := false
	for u: Soldier in soldiers.values():
		if u.alive and u.kind == "archer":
			alive += 1
			if u.crew < 0:
				away = true
	if alive >= _army_quota("archer"):
		if away:
			return "ждите возвращения во двор или повысьте квоту"
		if army_available() == 0:
			return "освободите место и повысьте квоту в казарме"
		return "повысьте квоту в казарме до %d" % (alive + 1)
	if not _army_has_room(false):
		return "места заняты, дождитесь свободного"
	return "ждите очереди на наём"


func _watch_crew_prompt(s: Struct) -> Dictionary:
	if s.post > 0:
		if crew_man(s) != null:
			return {"what": "recall", "s": s, "text": "Отозвать дозор", "key": "C"}
		if s.post_kind == "archer":
			return _waiting_archer_prompt(s)
		var who := "мага из башни магов" if s.post_kind == "mage" else "бойца"
		return {"what": "wait", "s": s, "text": "Дозор ждёт %s — отозвать" % who, "key": "C"}
	if not has_building("barracks_bow") and not has_building("mage_tower"):
		return {"what": "need", "s": s, "text": "Для дозора нужна казарма лучников или башня магов", "key": ""}
	return {"what": "assign", "s": s, "text": "Поставить дозор: лучник или маг", "key": "C"}


## Шпиль башни магов: только маг. Мечник, лучник и мушкетёр сюда не встают.
func _spire_crew_prompt(s: Struct) -> Dictionary:
	if s.post > 0:
		if crew_man(s) != null:
			return {"what": "recall", "s": s, "text": "Снять мага со шпиля", "key": "C"}
		return {"what": "wait", "s": s, "text": "Шпиль ждёт мага — снять", "key": "C"}
	return {"what": "assign", "s": s, "text": "Поставить мага на шпиль", "key": "C"}


func soldiers_alive(home: int, kind: String = "") -> int:
	var n := 0
	for u: Soldier in soldiers.values():
		if u.alive and u.depot_id < 0 and u.home == home and (kind == "" or u.kind == kind):
			n += 1
	return n


func _count_squad(home: int, squad: int, kind: String) -> int:
	var n := 0
	for u: Soldier in soldiers.values():
		if u.alive and u.home == home and u.squad == squad and u.kind == kind:
			n += 1
	return n


func _hearty_active() -> bool:
	return phase == "night" and meal == "hearty"


func soldier_max_hp(u: Soldier, path: String = barracks_path) -> float:
	if u.kind == "worker":
		return worker_max_hp()
	var base := u.combat_max_hp(Defs.ELITE_VETERAN_HP_BONUS if path == "veterans" else Defs.VETERAN_HP_BONUS)
	return base * (1.0 + Defs.HEARTY_HP_BONUS) if u.alive and _hearty_active() else base


## На закате сохраняем величину раны. Утром снимаем только избыток над обычным пределом.
func _refresh_meal_hp() -> void:
	for u: Soldier in soldiers.values():
		if not u.alive or u.kind == "worker":
			continue
		var before := u.max_hp
		u.max_hp = soldier_max_hp(u)
		u.hp = minf(u.hp + maxf(u.max_hp - before, 0.0), u.max_hp)


func _recruit_places(s: Struct, path: String = barracks_path) -> int:
	if path == "recruits" and s.kind.begins_with("barracks_"):
		return Defs.RECRUIT_PLACES * squad_count(s)
	return 0


## Место командира входит в предел. Второй отряд открывает только улучшение казармы.
func squad_cap(s: Struct) -> int:
	return int(train_cap(s) / squad_count(s))


## Живой предел. Ярус и путь не сбрасываются починкой.
## Лазарет до улучшения не готовит никого. После — двое докторов на отряд мечников.
func train_cap(s: Struct) -> int:
	if s.kind == "infirmary":
		if s.tier < 2 or not s.built or not s.alive():
			return 0
		return _army_commanders() * Defs.DOCTORS_PER_SQUAD
	var info: Dictionary = Defs.STRUCT.get(s.kind, {})
	var cap := int(info.get("cap", 0))
	if s.tier >= 3 and info.has("cap3"):
		cap = int(info["cap3"])
	elif s.tier >= 2 and info.has("cap2"):
		cap = int(info["cap2"])
	return cap + _recruit_places(s)


## Казарма лучников улучшена: ярус 2, предел лучников становится 10. Руины ярус не снимают.
func bow_upgraded() -> bool:
	for s: Struct in structs:
		if s.kind == "barracks_bow" and s.built and s.alive() and s.tier >= 2:
			return true
	return false


## Жаровня со смолой на этом сегменте. Площадка для стрелков от этого не зависит.
func pitch_ready(s: Struct) -> bool:
	if s.kind != "wall" or s.tier < 2 or not s.alive():
		return false
	return bow_upgraded()


## Сколько отрядов мечников ведёт казарма. Лучники и работяги всегда один список.
func squad_count(s: Struct) -> int:
	if s.kind == "barracks_sword" and s.tier >= 2:
		return 2
	return 1


## Живая казарма мечников. Доктора ходят с её отрядами, а не стоят у лазарета.
func sword_barracks() -> Struct:
	for s in structs:
		if s.kind == "barracks_sword" and s.built and s.alive():
			return s
	return null


## Номера отрядов живой казармы мечников. Нет казармы — пусто, докторов не готовить.
func sword_squads() -> Array[int]:
	var out: Array[int] = []
	var yard := sword_barracks()
	if yard == null:
		return out
	for i in squad_count(yard):
		out.append(i)
	return out


## Числа панели состава. Командир и мечник не делят train_cap:
## командиров столько, сколько отрядов у живой казармы, мечников — по заказу.
## Места службы общие для лучников и стрелков с длинным луком, независимо от чар.
## Маг на площадке в эту строку не входит. Производство казарм эта функция не двигает.
func roster_caps() -> Dictionary:
	var squads := _army_commanders()
	var commanders := 0
	var swords := 0
	var free := 0
	var climbing := 0
	var on_wall := 0
	var guns := 0
	var towers := 0
	for u: Soldier in soldiers.values():
		if not u.alive:
			continue
		if u.ladder >= 0 and u.kind in ["archer", "longbow"]:
			climbing += 1
			continue
		if u.kind == "commander":
			commanders += 1
			continue
		if u.kind == "swordsman":
			swords += 1
			continue
		if u.kind not in ["archer", "longbow"]:
			continue
		# Закреплённого за постом считаем там уже по дороге.
		if on_post(u):
			var post: Struct = structs[u.crew]
			if post.weapon != "":
				guns += 1
				continue
			if post.kind == "watchtower":
				towers += 1
				continue
		# Между площадками стрелок идёт по верху, в том числе по низким секциям.
		var wall := _outer_wall_at(u.pos.x, u.pos.z)
		if wall != null and absf(u.pos.y - ground(u.pos.x, u.pos.z) - _wall_deck(wall)) <= 0.45:
			on_wall += 1
		else:
			free += 1
	var line := "%d своб · %d стена · %d оруд" % [free, on_wall, guns]
	if has_building("watchtower"):
		line += " · %d вышка" % towers
	return {
		"commander_n": commanders,
		"commander_cap": squads,
		"swordsman_n": swords,
		"swordsman_cap": _army_quota("swordsman") if squads > 0 else 0,
		"archer_free": free,
		"archer_climbing": climbing,
		"archer_wall": on_wall,
		"archer_gun": guns,
		"archer_tower": towers,
		"archer_line": line,
	}


## Пропущенные решения остаются у замка и после смены дня или разрушения казармы.
func specialty_points() -> int:
	var earned := 0
	for start: int in Defs.SPECIALTY_DAYS:
		if day >= start:
			earned += 1
	return maxi(0, earned - specialties.size())


func specialty_offer(h: Hero, yard_id: int, kind: String) -> Dictionary:
	var title := ""
	var text := ""
	var selected := kind in specialties
	var reason := _growth_reason(h)
	match kind:
		"guardian":
			text = "Прикрывает союзников ростовым щитом"
		"greatsword":
			text = "Бьёт сразу по нескольким врагам широким медленным взмахом"
		"longbow":
			text = "Издали бьёт в первую очередь по стрелкам, магам и знаменосцам"
	if kind not in Defs.SPECIALTY_ROLES:
		reason = "Неизвестная специализация"
	else:
		title = Defs.SOLDIERS[kind]["name"]
	if reason == "":
		if selected:
			reason = "Уже открыто"
		elif phase != "day":
			reason = "Выбрать можно днём"
		elif specialty_points() == 0:
			reason = "Следующий выбор на %d-й день" % Defs.SPECIALTY_DAYS[specialties.size()]
		else:
			var yard: Struct = options_for(h).get("army")
			if yard == null or yard.id != yard_id:
				reason = "Подойди к действующей казарме"
	return {"ok": reason == "", "reason": reason, "title": title, "text": text,
		"selected": selected, "cmd": ["specialty", yard_id, kind, specialties.size()]}


## Дополнительные места принадлежат всему гарнизону. Штатные квоты зданий не растут.
func army_capacity() -> int:
	var total := specialties.size() * Defs.SPECIALTY_PLACES
	for s: Struct in _army_yards:
		if s.alive():
			total += train_cap(s)
	return total


## Свободно для заказа. Перенос места не увольняет живого, выпуск дождётся вакансии.
func army_available() -> int:
	var free := army_capacity()
	for kind: String in Defs.ARMY_ROLES + specialties:
		free -= _army_quota(kind)
	return maxi(0, free)


func _army_commanders() -> int:
	var sword: Struct = _army_home["commander"]
	return squad_count(sword) if sword.alive() else 0


## Храним только правки. Нетронутые роли растут вместе с постройками, а руины
## не стирают заказ. В лазарете исходное число зависит от яруса казармы мечников.
func _army_quota(kind: String) -> int:
	if _army_orders.has(kind):
		return int(_army_orders[kind])
	if kind in Defs.SPECIALTY_ROLES:
		return 0
	var s: Struct = _army_home[kind]
	if not s.built:
		return 0
	match kind:
		"commander":
			return _army_commanders()
		"swordsman":
			return train_cap(s) - squad_count(s)
		"doctor":
			var sword: Struct = _army_home["commander"]
			return squad_count(sword) * Defs.DOCTORS_PER_SQUAD if sword.built and s.tier >= 2 else 0
	return train_cap(s)


func _army_requirement(kind: String) -> String:
	var s: Struct = _army_home[kind]
	if not s.alive():
		var reason := "нужен ремонт" if s.built else "нужна постройка"
		return "%s — %s" % [Defs.STRUCT[s.kind]["name"], reason]
	if kind == "doctor":
		if s.tier < 2:
			return "Нужно улучшить лазарет"
		if _army_commanders() == 0:
			return "Нужна казарма мечников"
	return ""


func _army_cap(kind: String) -> int:
	if kind == "commander":
		return _army_commanders()
	if _army_requirement(kind) != "":
		return 0
	if kind == "griffin":
		return train_cap(_army_home[kind])
	return maxi(0, army_capacity() - _army_commanders())


func _army_can_change(kind: String, delta: int) -> bool:
	if kind in Defs.SPECIALTY_ROLES and kind not in specialties:
		return false
	if not _army_home.has(kind) or kind == "commander":
		return false
	var quota := _army_quota(kind)
	if delta == -1:
		return quota > 0
	return delta == 1 and quota < _army_cap(kind) and army_available() > 0


## Свободные лучники и стрелки с длинным луком. Приказ можно дать и до первого выпуска.
func can_order_bows() -> bool:
	if has_building("barracks_bow"):
		return true
	for u: Soldier in soldiers.values():
		if u.alive and u.kind in ["archer", "longbow"] and not on_post(u):
			return true
	return false


## Хост повторно проверяет именно ту казарму, у которой было открыто окно.
## В событии абсолютное значение, чтобы повторное применение не прибавляло место.
func army_quota_event(h: Hero, yard_id: int, kind: String, delta: int) -> Array:
	var yard: Struct = options_for(h).get("army")
	if yard == null or yard.id != yard_id or not _army_can_change(kind, delta):
		return []
	return ["army_quota", kind, _army_quota(kind) + delta]


func meal_offer(h: Hero, yard_id: int, kind: String) -> Dictionary:
	var title := ""
	var text := ""
	var reason := _growth_reason(h)
	match kind:
		"hearty":
			title = "Сытный обед"
			text = "На ближайшую ночь запас здоровья бойцов +%d%%" % roundi(Defs.HEARTY_HP_BONUS * 100)
		"soup":
			title = "Горячая похлёбка"
			text = "Ближайшей ночью бойцы восстанавливают %d%% здоровья каждые %d с" % [roundi(Defs.SOUP_HEAL * 100), Defs.SOUP_EVERY]
		_:
			reason = "Неизвестный обед"
	if reason == "":
		if phase != "day":
			reason = "Заказать можно днём"
		elif meal != "":
			reason = "Обед уже заказан"
		else:
			var yard: Struct = options_for(h).get("army")
			if yard == null or yard.id != yard_id:
				reason = "Подойди к действующей казарме"
			elif not Defs.can_pay(stock, Defs.MEAL_COST):
				reason = "Не хватает " + shortage_text(Defs.MEAL_COST)
	return {"ok": reason == "", "reason": reason, "title": title, "text": text,
		"cost": Defs.MEAL_COST, "cmd": ["meal", yard_id, kind, day]}


func army_roster() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var counts := {}
	var rings := {}
	for u: Soldier in soldiers.values():
		if u.alive:
			counts[u.kind] = int(counts.get(u.kind, 0)) + 1
	for kind: String in Defs.ARMY_ROLES + specialties:
		var n := int(counts.get(kind, 0))
		var quota := _army_quota(kind)
		var cost := recruit_cost(kind)
		var requirement := _army_requirement(kind)
		var wait := requirement
		var seconds := 0
		if requirement == "":
			if quota == 0:
				wait = "Нет заказа"
			elif n > quota:
				wait = "Численность выше квоты"
			elif n == quota:
				wait = "Квота выполнена"
			else:
				# У нескольких ролей один срок. Кто получит его после смены
				# заказа, решает тот же план, что и в Sim._tick_barracks.
				var yard: Struct = _army_home[kind]
				if not rings.has(yard.id):
					rings[yard.id] = train_ring(yard)
				var ring: Dictionary = rings[yard.id]
				if ring.is_empty():
					wait = "Нет свободных мест"
				elif ring.kind != kind:
					wait = "Сначала выйдет " + String(Defs.SOLDIERS[ring.kind].name).to_lower()
				elif ring.short != "":
					wait = "Не хватает %d еды" % (int(cost.food) - int(stock.get("food", 0)))
				else:
					seconds = _train_seconds(float(Defs.STRUCT[yard.kind].every), yard.train)
		rows.append({
			"kind": kind, "alive": n, "quota": quota, "cap": _army_cap(kind),
			"queued": maxi(0, quota - n), "cost": cost, "short": shortage_text(cost),
			"requirement": requirement, "wait": wait, "seconds": seconds,
			"can_add": _army_can_change(kind, 1), "can_remove": _army_can_change(kind, -1),
		})
	return rows


## Выход бойца занимает настоящее место. Для каждого отряда одно из них
## оставляем командиру, даже пока он погиб и казарма готовит замену.
func _army_has_room(leader: bool) -> bool:
	# Пока игрок ничего не менял, каждая казарма восполняет свой прежний состав.
	if _army_orders.is_empty():
		return true
	var free := army_capacity()
	var reserved := _army_commanders()
	for u: Soldier in soldiers.values():
		if u.alive and u.kind != "worker":
			free -= 1
			if u.kind == "commander":
				reserved -= 1
	return free > 0 if leader else free > maxi(0, reserved)


## Первые бойцы сохраняют прежний порядок набора по отрядам. Дополнительные
## идут в меньший отряд. Если квота снижена, прежние бойцы остаются на местах.
func _army_squad(s: Struct, kind: String, per: int) -> int:
	if _army_commanders() < 2:
		return 0
	var first := _count_squad(s.id, 0, kind)
	var second := _count_squad(s.id, 1, kind)
	if first < per or (second >= per and first <= second):
		return 0
	return 1


func _sword_plan(s: Struct) -> Dictionary:
	var per := squad_cap(s) - 1
	var men := 0
	var leads := 0
	for u: Soldier in soldiers.values():
		if u.alive and u.home == s.id:
			if u.kind == "commander":
				leads += 1
			elif u.kind == "swordsman":
				men += 1
	var want := _army_quota("swordsman")
	var squads := squad_count(s)
	if leads >= squads and men >= want:
		return {}
	var squad := _army_squad(s, "swordsman", per)
	# Пока первый отряд неполон, второй ждёт, как и до ручной правки.
	for i in squads:
		if _count_squad(s.id, i, "commander") == 0:
			if _army_has_room(true):
				return {"kind": "commander", "squad": i}
			return {}
		if i == squad and men < want and _army_has_room(false):
			return {"kind": "swordsman", "squad": i}
	return {}


## Сначала восполняем штатные роли в прежнем порядке, потом открытые по заказу.
func _specialty_plan(s: Struct) -> Dictionary:
	for kind: String in specialties:
		if _army_home[kind] != s or soldiers_alive(s.id, kind) >= _army_quota(kind):
			continue
		if not _army_has_room(false):
			return {}
		var squad := _army_squad(s, kind, 0) if s.kind == "barracks_sword" else 0
		return {"kind": kind, "squad": squad}
	return {}


func recruit_plan(s: Struct) -> Dictionary:
	var info: Dictionary = Defs.STRUCT.get(s.kind, {})
	if not info.has("train") or not s.alive():
		return {}
	if s.kind == "barracks_sword":
		var plan := _sword_plan(s)
		return plan if not plan.is_empty() else _specialty_plan(s)
	var kind := String(info["train"][0])
	var n := soldiers_alive(s.id, kind)
	if kind == "worker":
		return {"kind": kind, "squad": 0} if n < train_cap(s) else {}
	if n >= _army_quota(kind):
		return _specialty_plan(s)
	if _army_requirement(kind) != "" or not _army_has_room(false):
		return {}
	var squad := _army_squad(s, kind, Defs.DOCTORS_PER_SQUAD) if kind == "doctor" else 0
	return {"kind": kind, "squad": squad}


## Кого казарма готовит следующим. Пустая строка — предел или казарма этого не делает.
func recruit_kind(s: Struct) -> String:
	return String(recruit_plan(s).get("kind", ""))


## Цена одна для состава, подготовки у казармы и списания при выходе бойца.
func recruit_cost(kind: String) -> Dictionary:
	return Defs.SOLDIERS[kind]["cost"]


## При починке подсказываем, как сдать нужный материал. До доставки ни мешок,
## ни запасы мини-складов не уменьшают нехватку в замке.
func shortage_text(cost: Dictionary, repairer: Hero = null) -> String:
	var parts: Array[String] = []
	var in_bag := false
	for key in Defs.RES:
		if not cost.has(key):
			continue
		var need := int(cost[key]) - int(stock.get(key, 0))
		if need > 0:
			parts.append("%s %d" % [String(Defs.RES_NAME[key]).to_lower(), need])
			if repairer != null and int(repairer.carry.get(key, 0)) > 0:
				in_bag = true
	return ", ".join(parts) + (". Занеси добычу из мешка в замок" if in_bag else "")


## Пока боец не вышел, даже округлённый до полного круг означает последнюю секунду.
static func _train_seconds(every: float, elapsed: float) -> int:
	return maxi(1, ceili(every - elapsed))


## Что показывает круг у строения, которое готовит людей.
## Пустой словарь — круга нет: это не казарма, место пустое, руины или предел.
## kind — кого готовят, frac — доля срока 0..1, short — нехватка или пусто.
## Пока short не пуст, таймер стоит: то же условие держит Sim._tick_barracks.
func train_ring(s: Struct) -> Dictionary:
	var info: Dictionary = Defs.STRUCT.get(s.kind, {})
	if not info.has("train") or not s.built or not s.alive():
		return {}
	var kind := recruit_kind(s)
	if kind == "":
		return {}
	var every := float(info["every"])
	var frac := 0.0
	if every > 0.0:
		frac = clampf(s.train / every, 0.0, 1.0)
	var cost := recruit_cost(kind)
	var short := ""
	if not Defs.can_pay(stock, cost):
		short = shortage_text(cost)
	return {"kind": kind, "frac": frac, "short": short, "cost": cost}


## Подсказка у построенной казармы: сколько из скольких и что держит производство.
func barracks_line(s: Struct) -> String:
	var info: Dictionary = Defs.STRUCT[s.kind]
	var name := String(info["name"])
	if not s.alive():
		if s.kind == "infirmary":
			return "%s: докторов не готовит — лазарет разрушен" % name
		var broken := "казарма разрушена"
		if s.kind == "mage_tower":
			broken = "башня разрушена"
		return "%s: производство стоит — %s" % [name, broken]
	var cap := train_cap(s)
	var n := soldiers_alive(s.id)
	if s.kind == "infirmary" and s.tier < 2:
		return "Лазарет: лечение и возрождение"
	if s.kind == "infirmary" and cap <= 0:
		return "Лазарет: нет отряда мечников — докторов не готовит"
	if not _army_orders.is_empty() and s.kind != "hut":
		cap = 0
		for role: String in info["train"] + info.get("specialties", []):
			cap += _army_quota(role)
	var line := "%s: %d из %d" % [name, n, cap]
	if s.kind == "barracks_sword" and s.tier >= 2:
		line += ", отрядов два"
	var kind := recruit_kind(s)
	if kind == "":
		return line
	var cost := recruit_cost(kind)
	if not Defs.can_pay(stock, cost):
		return "%s — не хватает %s" % [line, shortage_text(cost)]
	return line


## Покупка улучшения казармы: пустой словарь — нельзя. Текст подсказки и цена одни и те же для сервера.
## У казармы лучников две покупки подряд: до cap2 на ярусе 1, до cap3 на ярусе 2 по цене upgrade2.
func barracks_upgrade(s: Struct) -> Dictionary:
	if not s.built or not s.alive():
		return {}
	var info: Dictionary = Defs.STRUCT.get(s.kind, {})
	if not info.has("upgrade"):
		return {}
	if s.tier >= 3 or (s.tier >= 2 and not (info.has("cap3") and info.has("upgrade2"))):
		return {}
	var cost: Dictionary = info["upgrade"] if s.tier < 2 else info["upgrade2"]
	var text := ""
	if s.kind == "barracks_sword":
		text = "Улучшить казарму: второй отряд (%s)" % Defs.cost_text(cost)
	elif s.kind == "barracks_bow":
		var want := int(info["cap2"] if s.tier < 2 else info["cap3"]) + _recruit_places(s)
		text = "Улучшить казарму: до %d лучников (%s)" % [want, Defs.cost_text(cost)]
	elif s.kind == "barracks_musket":
		text = "Улучшить казарму: до %d мушкетёров (%s)" % [int(info["cap2"]) + _recruit_places(s), Defs.cost_text(cost)]
	else:
		return {}
	return {"cost": cost, "text": text}


## Построенный бесконечный источник. Каменоломня и шахта — одна проверка.
func built_pit(kind: String) -> Struct:
	for s in structs:
		if s.kind == kind and s.built and s.alive():
			return s
	return null


## На хосте и клиенте ведём один и тот же короткий список. Смерть и расстояние
## проверяем в момент попадания, чтобы следующее попадание уже учло гибель знаменосца.
func add_enemy(e: Enemy) -> void:
	enemies[e.id] = e
	if e.kind == "banner_orc":
		_banners.append(e)


func remove_enemy(e: Enemy) -> void:
	if e.kind == "banner_orc":
		_banners.erase(e)
	enemies.erase(e.id)


func artillery_protection(e: Enemy) -> float:
	return protection_from(e, _banners)


## Для карточек и значков передаём только видимые знамёна. Урон учитывает все.
static func protection_from(e: Enemy, banners: Array[Enemy]) -> float:
	if not e.alive or e.camp >= 0 or e.air:
		return 0.0
	if e.kind == "shieldbearer":
		return 0.0 if e.shield_down else Defs.SHIELD_BEARER_REDUCTION
	if banners.is_empty():
		return 0.0
	var info: Dictionary = Defs.ENEMIES[e.kind]
	if info["faction"] != "horde" or info["move"] != "ground":
		return 0.0
	for banner in banners:
		if not banner.alive or banner.camp >= 0 or banner.air:
			continue
		var dx := banner.pos.x - e.pos.x
		var dz := banner.pos.z - e.pos.z
		if dx * dx + dz * dz <= Defs.BANNER_RADIUS * Defs.BANNER_RADIUS:
			return Defs.BANNER_REDUCTION
	return 0.0


## Живая тварь стоянки ближе dist. Одно правило для работяги и для подсказки хижины.
## Носильщики и дозорные базы тоже помечены лагерем. Они своих не разгоняют.
func camp_near(at: Vector3, dist: float) -> bool:
	var lim2 := dist * dist
	for o in enemies.values():
		var e: Enemy = o
		if not e.alive or e.camp < 0 or e.kind == "hauler" or e.watch_id >= 0 or e.guard_post >= 0 or e.ambusher or e.bridge_builder or e.trophy_guard:
			continue
		var dx := e.pos.x - at.x
		var dz := e.pos.z - at.z
		if dx * dx + dz * dz < lim2:
			return true
	return false


func last_cart_trip() -> bool:
	return is_night() or phase_left <= Defs.BELL_BEFORE


## Возчику у склада после колокола достаточно одной единицы любого сырья.
func cart_shortfall(amount: int) -> int:
	var required := 1 if last_cart_trip() else Defs.DEPOT_CART_CAP
	return maxi(0, required - amount)


func near_work_depot(p: Vector3) -> bool:
	for i in range(map.structs.size(), structs.size()):
		var s := structs[i]
		if s.kind != "depot" or not s.alive():
			continue
		if Vector2(p.x - s.pos.x, p.z - s.pos.z).length_squared() <= Defs.DEPOT_WORK_RADIUS * Defs.DEPOT_WORK_RADIUS:
			return true
	return false


func depot_has_ore() -> bool:
	if structs.size() == map.structs.size():
		return false
	for n in nodes:
		if n.kind == "iron" and n.left > 0 and near_work_depot(n.pos) and not camp_near(n.pos, Defs.WORKER_CAMP_CLEAR):
			return true
	return false


## Временная жила добавляет режим в конец, чтобы при истощении не сдвигать «все ресурсы».
func hut_mode_names() -> Array:
	var names: Array = Defs.HUT_MODE.duplicate()
	if built_pit("mine") != null:
		names.insert(2, Defs.HUT_IRON)
	elif depot_has_ore():
		names.append(Defs.HUT_IRON)
	return names


## Почему работяги в режиме «железо» не идут. Пусто — путь есть и у шахты тихо.
## «path» — до шахты не дойти, «camp» — у входа тварь стоянки.
func pit_problem(home: Struct, kind: String) -> String:
	var s := built_pit(kind)
	if s == null or not _pit_linked(home.pos, s.pos):
		return "path"
	if camp_near(s.pos, Defs.WORKER_CAMP_CLEAR):
		return "camp"
	return ""


func _friend_cell(cell: int) -> bool:
	if cell < 0 or cell >= Defs.GRID * Defs.GRID:
		return false
	if not hero_can_enter(cell) or node_blocks(cell):
		return false
	return true


func _open_near_cell(cell: int) -> int:
	if _friend_cell(cell):
		return cell
	var g := Defs.GRID
	var cx := cell % g
	var cz := int(cell / g)
	for rad in range(1, 8):
		for dz in range(-rad, rad + 1):
			var nz: int = cz + dz
			if nz < 0 or nz >= g:
				continue
			for dx in range(-rad, rad + 1):
				if maxi(absi(dx), absi(dz)) != rad:
					continue
				var nx: int = cx + dx
				if nx < 0 or nx >= g:
					continue
				var n := nz * g + nx
				if _friend_cell(n):
					return n
	return -1


## Есть ли путь героя между двумя точками. Тот же угол, что у обхода работяг: диагональ не срезает преграду.
func _pit_linked(a: Vector3, b: Vector3) -> bool:
	var g := Defs.GRID
	var n := g * g
	var start := _open_near_cell(WorldMap.cell_of(a.x, a.z))
	var goal := _open_near_cell(WorldMap.cell_of(b.x, b.z))
	if start < 0 or goal < 0:
		return false
	if start == goal:
		return true
	var seen := PackedByteArray()
	seen.resize(n)
	var q := PackedInt32Array()
	q.resize(n)
	var qh := 0
	var qt := 0
	seen[start] = 1
	q[qt] = start
	qt += 1
	var step_x: Array[int] = [1, -1, 0, 0, 1, 1, -1, -1]
	var step_z: Array[int] = [0, 0, 1, -1, 1, -1, 1, -1]
	while qh < qt:
		var c := q[qh]
		qh += 1
		if c == goal:
			return true
		var cx := c % g
		var cz := int(c / g)
		for k in 8:
			var dx: int = step_x[k]
			var dz: int = step_z[k]
			var nx: int = cx + dx
			var nz: int = cz + dz
			if nx < 0 or nz < 0 or nx >= g or nz >= g:
				continue
			var nc := nz * g + nx
			if seen[nc] != 0 or not _friend_cell(nc):
				continue
			if dx != 0 and dz != 0 and (not _friend_cell(cz * g + nx) or not _friend_cell(nz * g + cx)):
				continue
			seen[nc] = 1
			if qt >= q.size():
				break
			q[qt] = nc
			qt += 1
	return false


## Подсказка у построенной хижины: что добывают, на что переключит E, сколько работяг живо.
## В режиме «железо» сюда же попадает причина, по которой работяги ждут у хижины.
func hut_line(s: Struct) -> String:
	var names := hut_mode_names()
	var mode := s.mode
	if mode < 0 or mode >= names.size():
		mode = 0
	var label: String = names[mode]
	var nxt: String = names[(mode + 1) % names.size()]
	var tail := ""
	if label == Defs.HUT_IRON and not depot_has_ore():
		var why := pit_problem(s, "mine")
		if why == "path":
			tail = " · к шахте нет пути"
		elif why == "camp":
			tail = " · у шахты твари"
	return "Хижина работяг: добывают %s%s · E — сменить на %s · работяг %d из %d" % [label, tail, nxt, soldiers_alive(s.id), train_cap(s)]


## Куда смотрит постройка. Модель смотрит в −Z, yaw крутит её в мир.
static func struct_forward(s: Struct) -> Vector3:
	return Vector3(sin(s.yaw), 0.0, -cos(s.yaw))


## Площадка перед фасадом: от неё меряют 12 м агро и 16 м поводка.
## Второй отряд — с обратной стороны той же казармы, чтобы строи не встали друг в друга
## и не сели на проходы вдоль двора (клетки x=−23/−21 и x=−13).
func muster_point(s: Struct, squad: int = 0) -> Vector3:
	var p := _rank_anchor(s) + _rank_direction(s, squad) * 6.4
	p.y = ground(p.x, p.z)
	return p


## После переноса фасад может смотреть прямо на стену. Для такого дома
## ищем свободную сторону двора, иначе гарнизон родится за воротами.
func _rank_direction(s: Struct, squad: int) -> Vector3:
	var front := struct_forward(s) * (1.0 if squad == 0 else -1.0)
	if s.yard_shift != 0:
		var side := Vector3(front.z, 0, -front.x)
		for dir: Vector3 in [front, side, -side, -front]:
			var p := _rank_anchor(s) + dir * 6.4
			if yards.in_yard(p) and hero_fits(p.x, p.z):
				return dir
	return front


## Откуда строится шеренга. Узкая казарма мечников сдвинута к наружной стене,
## чтобы по бокам осталось по 4 м. Шеренга шире участка. От нового центра мечник
## у южного фасада оказывается на границе поводка 16 м от командира, уже стоящего
## в цитадели: шаг к двери уводит от него, и поводок этот шаг не пускает.
## Якорь — прежний двор перед фасадом, он по-прежнему свободен.
func _rank_anchor(s: Struct) -> Vector3:
	if s.kind == "barracks_sword":
		return s.pos + Vector3(1.0, 0.0, -0.45)
	return s.pos


## Место в строю. 0 — командир на шаг впереди, остальные шеренгой.
## Индекс больше 5 — вторая шеренга той же ширины: так десятый лучник не упирается в стену.
func formation_slot(s: Struct, index: int, squad: int = 0) -> Vector3:
	var forward := _rank_direction(s, squad)
	var right := Vector3(forward.z, 0.0, -forward.x)
	var lateral := 0.0
	var ahead := 0.9
	if index > 0:
		var col := index
		var rank := 0
		if index > 5:
			col = index - 5
			rank = 1
		lateral = float(col - 3) * 1.35
		ahead = -0.4 - float(rank) * 1.5
	var p := _rank_anchor(s) + forward * (6.4 + ahead) + right * lateral
	p.y = ground(p.x, p.z)
	return p


func phase_caption() -> String:
	var title := ("Ночь %d" if is_night() else "День %d") % day
	return title + (" из %d" % Defs.NIGHTS if day <= Defs.NIGHTS else " · Без конца")


func is_night() -> bool:
	return phase == "night"


func can_horn() -> bool:
	return phase == "day" and over == "" and phase_left > Defs.HORN_BEFORE


## Посылаем именно действие с экрана. После отмены или ухода напарника
## запоздалое подтверждение не должно стать новым предложением или одиночным рогом.
func horn_offer(id: int) -> Dictionary:
	if not can_horn() or not heroes.has(id):
		return {"cmd": [], "text": ""}
	if heroes.size() == 1:
		return {"cmd": ["horn", day, "solo"], "text": ""}
	if horn_by == 0:
		return {"cmd": ["horn", day, "offer"], "text": "Q — предложить ранний закат"}
	if horn_by == id:
		return {"cmd": ["horn", day, "cancel"], "text": "Ждём согласия на закат · Q — отменить"}
	return {"cmd": ["horn", day, "confirm"], "text": "Напарник предлагает закат · Q — подтвердить"}


## Одна запись на каждого бойца, включая повторные записи для пары из казармы.
## Сначала по одной мастерской каждой базы, потом вторые, затем обычная пехота.
## Для доклада можно подставить состояние разведанных площадок вместо настоящего.
func camp_reinforcements(dirs: Array, main_count: int, shops: Dictionary = {}) -> Array[Struct]:
	var plan := Defs.wave_plan(day)
	var cap := Defs.wave_cap(day)
	var left := float(plan["budget"]) * Defs.CAMP_BONUS_SHARE
	var first: Array[Struct] = []
	var second: Array[Struct] = []
	var served := {}
	for s in camp_workshops:
		if s.camp not in dirs or not shops.get(s.id, s.alive()):
			continue
		if served.has(s.camp):
			second.append(s)
		else:
			first.append(s)
			served[s.camp] = true
	var result: Array[Struct] = []
	for s: Struct in first + second + _camp_support:
		if s.camp not in dirs or (s.kind != "camp_workshop" and not s.alive()):
			continue
		var pair: Array = Defs.CAMP_BONUS[s.kind][Defs.BASES[s.camp]["faction"]]
		var price := float(Defs.ENEMIES[pair[0]]["cost"])
		for i in int(pair[1]):
			if main_count + result.size() >= cap:
				return result
			if price > left:
				break
			left -= price
			result.append(s)
	return result


## Источник подкрепления — лагерь. В какую колонну оно попадёт при обходе, дозор ещё не знает.
func reinforcement_notes() -> Array[String]:
	if over != "":
		return []
	return _reinforcements.duplicate()


## Недострой можно заложить в тот же день. После последней ночи стройки нет.
func camp_raid_target(s: Struct) -> bool:
	return day < Defs.NIGHTS and s.camp >= 0 and s.built and s.kind in ["camp_hauler", "camp_builder"]


func camp_urgent(s: Struct, raid_day: int) -> bool:
	return s.built and not s.alive() and (s.kind == "camp_workshop" or s.raid_day == raid_day)


## На рассвете хватает времени на одну постройку. Мастерскую, как прежде,
## восстанавливаем первой. После налёта на снабжение даём разрушенному дому
## один рассвет вне очереди. Второй элемент — что отложили ради ремонта.
func camp_dawn_plan(base: int, raid_day: int) -> Array[Struct]:
	var next: Struct
	var repair: Struct
	for s: Struct in _camp_plots[base]:
		if s.kind == "camp_watch" or s.alive() or camp_raising(s):
			continue
		if not Defs.can_pay(base_stock[base], Defs.STRUCT[s.kind].cost):
			continue
		if next == null:
			next = s
		if camp_urgent(s, raid_day):
			if s.kind == "camp_workshop":
				return [s, null]
			if repair == null:
				repair = s
	if repair != null and repair != next:
		return [repair, next]
	return [next, null]


## Разведка запоминает план при текущих запасах. Не пересчитываем его в тумане.
func camp_forecast(base: int) -> String:
	if day >= Defs.NIGHTS:
		return ""
	var plan := camp_dawn_plan(base, day)
	var first := plan[0]
	if first == null or first.raid_day != day:
		return ""
	var house := "барака носильщиков" if first.kind == "camp_hauler" else "дома строителя"
	var text := "Утро %d · Ремонт %s." % [day + 1, house]
	var later := plan[1]
	if later != null:
		var name := String(Defs.STRUCT[later.kind].name).trim_suffix(" лагеря").to_lower()
		if later.kind == first.kind:
			name = "второй " + name
		text += " Подождёт %s." % name
	return text


## Общее для обоих героев последнее дневное наблюдение, независимо от состава ночи.
func camp_notes() -> Array[String]:
	var lines: Array[String] = []
	if over != "":
		return lines
	for base in Defs.BASES.size():
		if not camp_intel.has(base):
			continue
		var row: Array = camp_intel[base]
		var skill: Dictionary = Defs.CAMP_TRAINING[Defs.BASES[base]["faction"]]
		var effect := String(skill.effect) % (int(skill.step) * int(row[1]))
		var loss := " (потеря %d)" % row[3] if row[3] > 0 else ""
		var stop := "снесите мастерские" if row[4] > 1 else "снесите мастерскую"
		if row[4] == 0:
			stop = "бейте носильщиков"
		lines.append("%s · день %d · %d/%d%s · %s · %s" % [Defs.CAMP_SIDES[base], row[0], row[1], row[2], loss, effect, stop])
	return lines


## В общей волне одна база может занять место другой. Сравниваем два набора целиком:
## сколько пройдёт сейчас и сколько прошло бы, если бы все разрушенные дома уцелели.
func _shop_counts(dirs: Array, main_count: int, intel: Dictionary, restore: bool, unknown_up: bool) -> PackedInt32Array:
	var active := {}
	for s in camp_workshops:
		match intel.get(s.id, ""):
			"up": active[s.id] = true
			"ruin": active[s.id] = restore
			"empty": active[s.id] = false
			_: active[s.id] = unknown_up
	var counts := PackedInt32Array()
	counts.resize(Defs.BASES.size())
	for site in camp_reinforcements(dirs, main_count, active):
		if site.kind == "camp_workshop":
			counts[site.camp] += 1
	return counts


func camp_report(dirs: Array, main_count: int, intel: Dictionary, night: bool) -> Array[String]:
	var notes: Array[String] = []
	if intel.is_empty():
		return notes
	# Незнакомые лагеря не читаем даже косвенно по остатку общих денег или мест.
	var now := _shop_counts(dirs, main_count, intel, false, false)
	var crowded := _shop_counts(dirs, main_count, intel, false, true)
	var before := _shop_counts(dirs, main_count, intel, true, false)
	var full := _shop_counts(dirs, main_count, intel, true, true)
	for base: int in dirs:
		var side: String = Defs.CAMP_SIDES[base]
		var seen := false
		var incomplete := false
		var live := 0
		var ruins := 0
		for s in camp_workshops:
			if s.camp != base:
				continue
			seen = seen or intel.has(s.id)
			match intel.get(s.id, ""):
				"up": live += 1
				"ruin": ruins += 1
				"empty": pass
				_: incomplete = true
		if not seen:
			continue
		var pair: Array = Defs.CAMP_BONUS["camp_workshop"][Defs.BASES[base]["faction"]]
		var unit := String(Defs.ENEMIES[pair[0]]["name"])
		var lost := maxi(0, before[base] - now[base])
		var parts: Array[String] = [side]
		if incomplete or now[base] != crowded[base]:
			if ruins > 0:
				parts.append("Мастерская разрушена")
			parts.append("Нет свежих данных")
		else:
			if ruins > 0 and lost > 0 and before[base] == full[base]:
				parts.append("Диверсия")
				parts.append("%s −%d" % [unit, lost])
				if now[base] > 0:
					parts.append("Ещё +%d" % now[base])
			else:
				if ruins > 0:
					parts.append("Мастерская разрушена" if ruins == 1 else "Мастерские разрушены")
				if now[base] > 0:
					parts.append("%s +%d" % [unit, now[base]])
				else:
					parts.append("Без подкрепления мастерских" if ruins == 0 else "Без прибавки")
			if now[base] > 0 and not night:
				if ruins > 0:
					parts.append("Снесите вторую")
				else:
					parts.append("Снесите мастерскую" if live == 1 else "Снесите обе мастерские")
		notes.append(" · ".join(parts))
	return notes


## Кэш источников на один тик. Вне тика каждый запрос собирает список заново.
var _sight_src := PackedVector3Array()
var _sight_lock := false
var _sight_ready := false
var _sight_night := -1.0


## Начало тика: следующий запрос соберёт источники один раз, остальные его переиспользуют.
func sight_open() -> void:
	_sight_lock = true
	_sight_ready = false


func sight_close() -> void:
	_sight_lock = false
	_sight_ready = false


## Источники обзора: x, z, радиус. night — 0 день, 1 ночь, между ними вид считает плавно.
## Список один на тик и только если его спросили. Точку проверяет sight_at без новой памяти.
func sight_sources(night: float) -> PackedVector3Array:
	_ensure_sight(night)
	return _sight_src


## Точка в каком-нибудь круге обзора. Новых массивов не создаёт.
func sight_at(x: float, z: float, night: float) -> bool:
	_ensure_sight(night)
	var n := _sight_src.size()
	for i in n:
		var s := _sight_src[i]
		var dx := x - s.x
		var dz := z - s.y
		var r := s.z
		if dx * dx + dz * dz <= r * r:
			return true
	return false


func _ensure_sight(night: float) -> void:
	if _sight_lock and _sight_ready and is_equal_approx(_sight_night, night):
		return
	_fill_sight(night)
	if _sight_lock:
		_sight_ready = true
		_sight_night = night


func _fill_sight(night: float) -> void:
	var k := clampf(night, 0.0, 1.0)
	var hero_r := lerpf(Defs.HERO_SIGHT_DAY, Defs.HERO_SIGHT_NIGHT, k)
	var count := 1
	for id in heroes:
		var hero: Hero = heroes[id]
		if hero.alive:
			count += 1
	for s in structs:
		if s.kind == "tower" or s.kind == "gatetower":
			count += 1
		elif s.kind == "watchtower" and s.built and s.alive():
			count += 1
	for id in soldiers:
		var man: Soldier = soldiers[id]
		if man.alive and not man.hidden:
			count += 1
	if _sight_src.size() != count:
		_sight_src.resize(count)
	var i := 0
	for id in heroes:
		var hero: Hero = heroes[id]
		if not hero.alive:
			continue
		var r := hero_r
		if hero.mount >= 0:
			r *= Defs.HERO_SIGHT_MOUNT
		_sight_src[i] = Vector3(hero.pos.x, hero.pos.z, r)
		i += 1
	_sight_src[i] = Vector3(0.0, 0.0, lerpf(Defs.CASTLE_SIGHT_DAY, Defs.CASTLE_SIGHT_NIGHT, k))
	i += 1
	for s in structs:
		if s.kind == "tower" or s.kind == "gatetower":
			_sight_src[i] = Vector3(s.pos.x, s.pos.z, Defs.TOWER_SIGHT)
			i += 1
		elif s.kind == "watchtower" and s.built and s.alive():
			var sight := Defs.WATCH_SIGHT
			if s.tier >= 2:
				sight = Defs.WATCH_BOW_SIGHT
			_sight_src[i] = Vector3(s.pos.x, s.pos.z, sight)
			i += 1
	var troop := Defs.SOLDIER_SIGHT
	for id in soldiers:
		var troop_man: Soldier = soldiers[id]
		if not troop_man.alive or troop_man.hidden:
			continue
		_sight_src[i] = Vector3(troop_man.pos.x, troop_man.pos.z, troop)
		i += 1


## Запись Defs.GATE_CUTS, если этот сегмент ещё стена и его можно прорубить.
## Пустой словарь — нельзя: уже ворота, руины или не то место.
func gate_cut_for(s: Struct) -> Dictionary:
	if s.kind != "wall" or not s.alive():
		return {}
	for i in Defs.GATE_CUTS.size():
		var cut: Dictionary = Defs.GATE_CUTS[i]
		var at: Vector3 = cut["at"]
		if absf(s.pos.x - at.x) < 0.2 and absf(s.pos.z - at.z) < 0.2:
			return cut
	return {}


## Дистанция, с которой герой достаёт до строения. Башни, мост, камень души и крупный двор — дальше.
func _use_reach(s: Struct) -> float:
	if s.kind == "tower" or s.kind == "gatetower":
		return 6.5
	if s.kind == "bridge":
		return 9.0
	if s.kind == "sanctuary":
		return 6.0
	# Гнездо на крыше: герой стоит у подножия донжона, не на центре крыши.
	if s.kind == "griffin_nest":
		return 7.5
	# Участок 3×3 — девять клеток. Казармы и хижина уже в ширину, клеток шесть,
	# но длинная сторона те же 6 м: герой стоит снаружи неё, не на центре.
	if s.cells.size() >= 6:
		return 6.5
	return Defs.REACH


## Обе разметки относятся к одной вышке. У руин выбор уже сделан.
func watch_candidates(s: Struct) -> Array[Vector3]:
	if s.kind == "watchtower" and not s.built:
		return [s.pos, map.structs[s.id]["watch_alt"]]
	return [s.pos]


func _watch_site_free(s: Struct, at: Vector3) -> bool:
	var cell := WorldMap.cell_of(at.x, at.z)
	if block[cell] != 0 and block[cell] != s.id + 1:
		return false
	return map.cells[cell] == WorldMap.OPEN and not node_blocks(cell) and hero_fits(at.x, at.z) \
		and sight_at(at.x, at.z, 1.0 if is_night() else 0.0)


## Расстояние до ломаной дороги. Чужая дорога вышке не нужна: сравнивают с её собственной.
func watch_road_gap(x: float, z: float, index: int) -> float:
	var roads: Array = WorldMap.ROADS
	if index < 0 or index >= roads.size():
		return 1.0e9
	var road: Array = roads[index]
	var p := Vector2(x, z)
	var best := 1.0e9
	for i in range(road.size() - 1):
		var a: Vector2 = road[i]
		var b: Vector2 = road[i + 1]
		var ab := b - a
		var den := ab.length_squared()
		var t := 0.0
		if den > 0.0001:
			t = clampf((p - a).dot(ab) / den, 0.0, 1.0)
		best = minf(best, p.distance_to(a + ab * t))
	return best


## Какая дорога ближе к точке. Вышка стоит на одной из них.
func watch_road_index(x: float, z: float) -> int:
	var best := 0
	var best_d := 1.0e9
	var roads: Array = WorldMap.ROADS
	for i in roads.size():
		var d := watch_road_gap(x, z, i)
		if d < best_d:
			best_d = d
			best = i
	return best


## Враг на дороге этой вышки, а не на соседней. Стык двух дорог принадлежит обеим.
func on_watch_road(tower: Struct, x: float, z: float) -> bool:
	if tower == null or tower.kind != "watchtower":
		return false
	var index := watch_road_index(tower.pos.x, tower.pos.z)
	return watch_road_gap(x, z, index) <= Defs.WATCH_ROAD


## Ближайшее улучшение: стена, хижина, лесник, кузница, лазарет, вышка без самострела или шпиль башни магов.
## Пустой словарь — не у чего. Текст и выбор одни для сервера и для подсказки.
## Кузница стене по-прежнему нужна, но это проверяет уже Sim: здесь стена остаётся кандидатом.
## Самострел без живой мастерской игрока в список не попадает: подсказка его не обещает.
func upgrade_offer(h: Hero) -> Dictionary:
	if not h.alive or h.mount >= 0:
		return {}
	var best_d := 1.0e9
	var best: Struct = null
	var best_what := ""
	for s in structs:
		var d := Vector2(s.pos.x - h.pos.x, s.pos.z - h.pos.z).length()
		if d > _use_reach(s) or d >= best_d:
			continue
		if s.kind == "wall" and s.tier == 1 and s.alive():
			best_d = d
			best = s
			best_what = "wall"
		elif s.kind == "hut" and s.built and s.alive() and s.tier < 2:
			best_d = d
			best = s
			best_what = "hut"
		elif s.kind == "hut" and s.built and s.alive() and s.tier == 2:
			best_d = d
			best = s
			best_what = "hut2"
		elif s.kind == "hut" and s.built and s.alive() and s.tier == 3:
			best_d = d
			best = s
			best_what = "forester"
		elif s.kind == "forge" and s.built and s.alive() and s.tier < 2:
			best_d = d
			best = s
			best_what = "forge"
		elif s.kind == "infirmary" and s.built and s.alive() and s.tier < 2:
			best_d = d
			best = s
			best_what = "infirmary"
		elif s.kind == "watchtower" and s.built and s.alive() and s.tier < 2 and has_building("workshop"):
			best_d = d
			best = s
			best_what = "watch"
		elif s.kind == "mage_tower" and s.built and s.alive() and s.tier < 2:
			best_d = d
			best = s
			best_what = "spire"
	if best == null:
		return {}
	if best_what == "wall":
		return {"s": best, "what": "wall", "cost": Defs.WALL2_COST, "text": "Надстроить второй ярус стены (%s)" % Defs.cost_text(Defs.WALL2_COST)}
	if best_what == "hut":
		var hut_info: Dictionary = Defs.STRUCT["hut"]
		var hut_cost: Dictionary = hut_info["upgrade"]
		return {"s": best, "what": "hut", "cost": hut_cost, "text": "Улучшить хижину: до %d работяг (%s)" % [int(hut_info["cap2"]), Defs.cost_text(hut_cost)]}
	if best_what == "hut2":
		var hut2_info: Dictionary = Defs.STRUCT["hut"]
		var hut2_cost: Dictionary = hut2_info["upgrade2"]
		return {"s": best, "what": "hut2", "cost": hut2_cost, "text": "Улучшить хижину: до %d работяг (%s)" % [int(hut2_info["cap3"]), Defs.cost_text(hut2_cost)]}
	if best_what == "forester":
		var forester_info: Dictionary = Defs.STRUCT["hut"]
		var forester_cost: Dictionary = forester_info["forester"]
		return {"s": best, "what": "forester", "cost": forester_cost, "text": "Лесник: работяги сажают деревья у стен (%s)" % Defs.cost_text(forester_cost)}
	if best_what == "infirmary":
		var inf_info: Dictionary = Defs.STRUCT["infirmary"]
		var inf_cost: Dictionary = inf_info["upgrade"]
		return {"s": best, "what": "infirmary", "cost": inf_cost, "text": "Улучшить лазарет: доктора с отрядами мечников (%s)" % Defs.cost_text(inf_cost)}
	if best_what == "watch":
		var watch_info: Dictionary = Defs.STRUCT["watchtower"]
		var watch_cost: Dictionary = watch_info["upgrade"]
		return {"s": best, "what": "watch", "cost": watch_cost, "text": "Улучшить вышку: лёгкий самострел (%s)" % Defs.cost_text(watch_cost)}
	if best_what == "spire":
		var spire_info: Dictionary = Defs.STRUCT["mage_tower"]
		var spire_cost: Dictionary = spire_info["upgrade"]
		return {"s": best, "what": "spire", "cost": spire_cost, "text": "Шпиль: один маг бьёт дальше (%s)" % Defs.cost_text(spire_cost)}
	return forge_knives_offer(h)


## В меню кузницы выбор однозначный, даже когда ближе стена или хижина.
func forge_knives_offer(h: Hero) -> Dictionary:
	var forge := forge_in_reach(h)
	if forge == null or forge.tier >= 2:
		return {}
	var cost: Dictionary = Defs.STRUCT["forge"]["upgrade"]
	return {"s": forge, "what": "forge", "cost": cost, "text": "Ножи работягам: дают отпор, когда на них нападают (%s)" % Defs.cost_text(cost)}


## Ножи куплены: ярус кузницы 2. Руины его не снимают — улучшение лежит на строении.
func knives() -> bool:
	for s in structs:
		if s.kind == "forge" and s.tier >= 2:
			return true
	return false


## Уровень ветки оружия войска: 0..2. Ветки независимы и не требуют ножей.
func forge_arms_level(branch: String) -> int:
	match branch:
		"sword":
			return forge_sword
		"bow":
			return forge_bow
		"musket":
			return forge_musket
	return 0


## В день 21 позади только основная осада. Первая награда за продолжение
## появляется на следующее утро после пяти дополнительных ночей.
func _night_mastery(on_day: int) -> int:
	return maxi(0, on_day - 1 - Defs.NIGHTS) / Defs.MASTERY_NIGHTS


func next_mastery_day() -> int:
	return Defs.NIGHTS + 1 + (_night_mastery(day) + 1) * Defs.MASTERY_NIGHTS


## Сверяем общий заработок с уже вложенными рангами. Снимок может прийти
## до события рассвета или после него, поэтому не прибавляем очко вслепую.
func sync_mastery(h: Hero, on_day: int = day) -> void:
	var nights := _night_mastery(on_day)
	if nights == 0:
		return
	var levels := maxi(0, h.level - Defs.HERO_TRAINING_LIMIT)
	var left := levels * Defs.MASTERY_POINTS_PER_LEVEL + nights
	for rank in h.mastery:
		left -= rank
	h.mastery_points = maxi(h.mastery_points, left)


## Оба порога — от начала партии. На последнем уровне шкала заполнена.
func hero_progress(h: Hero) -> Dictionary:
	var level := h.level
	var limit := Defs.HERO_LEVEL_XP.size()
	return {"level": level, "xp": h.xp, "points": h.ability_points, "mastery_points": h.mastery_points,
		"max": level == limit,
		"floor": Defs.HERO_LEVEL_XP[level - 1], "next": Defs.HERO_LEVEL_XP[mini(level, limit - 1)]}


func _growth_reason(h: Hero) -> String:
	if over != "":
		return "Партия завершена"
	if not h.alive:
		return "Дождись возрождения"
	if h.mount >= 0:
		return "Отойди от орудия"
	return ""


## Команда содержит показанный ранг. Повторный клик по старой кнопке не купит следующую ступень.
func ability_offer(h: Hero, slot: int) -> Dictionary:
	var title := HeroTechniques.title(h.look, slot)
	if title == "":
		return {}
	var level := h.ability_levels[slot - 1]
	var capped := level >= Defs.ABILITY_POWER.size() - 1
	var reason := _growth_reason(h)
	var text := "Открыть" if level == 0 else "Усилить до ур. %d" % (level + 1)
	if capped:
		text = "Максимальный ранг"
		reason = text
	else:
		text += " (%d очк.)" % Defs.ABILITY_COST
		if reason == "" and h.ability_points < Defs.ABILITY_COST:
			reason = "Не хватает очков способностей"
	return {"title": title, "text": text, "level": level, "max": capped, "cost": 0 if capped else Defs.ABILITY_COST,
		"ok": reason == "", "reason": reason, "cmd": ["ability_up", slot, level]}


func mastery_offer(h: Hero, key: String) -> Dictionary:
	if not Defs.MASTERY.has(key):
		return {}
	var branch: Dictionary = Defs.MASTERY[key]
	var rank: int = h.mastery[branch.index]
	var limit := int(branch.get("limit", 0))
	var reason := _growth_reason(h)
	if limit > 0 and rank >= limit:
		reason = "Достигнут предел восстановления"
	if reason == "" and h.mastery_points <= 0:
		reason = "Не хватает очков мастерства"
	var ok := reason == ""
	return {"ok": ok, "cmd": ["mastery", key, rank] if ok else [], "reason": reason,
		"rank": rank, "title": branch.title, "bonus": h.mastery_bonus(key), "step": branch.step, "limit": limit}


## Поиск один раз до открытия дневника или выдачи полного снимка.
func wild_layout() -> Array:
	if wild_sites.is_empty():
		wild_sites = WildSites.plan(self)
	return wild_sites


func mason_layout() -> Dictionary:
	if mason.is_empty():
		mason = {"sites": MasonQuest.plan(self), "rope": 0, "step": 0, "side": -1, "building": -1}
	return mason


func mason_entry(h: Hero) -> Dictionary:
	return MasonQuest.entry(self, h)


func clay_protects(s: Struct) -> bool:
	if mason.get("step", 0) != 6:
		return false
	if s.kind == "rwall":
		return mason.side == ring_side(s)
	return s.kind == "infirmary" and mason.building == s.id


func wild_entries(h: Hero) -> Array:
	return WildQuests.entries(self, h)


func relic_entries(h: Hero) -> Array:
	var reason := _growth_reason(h) if h.pos.is_finite() else "Дождись появления героя"
	return HeroRelics.entries(self, h, reason)


## Сервер заново строит журнал отправителя. Клиент передаёт только ключ и ступень.
func relic_event(h: Hero, cmd: Array) -> Array:
	if cmd.size() != 3 or not cmd[1] is String or not cmd[2] is int:
		return []
	for row: Dictionary in relic_entries(h):
		for action: Dictionary in row.actions:
			if action.ok and action.cmd == cmd:
				var next := h.relics.duplicate()
				next[cmd[1]] = cmd[2]
				return HeroRelics.event(h, cmd[1], next)
	return []


func hero_gear_offer(h: Hero, key: String) -> Dictionary:
	if key not in Defs.HERO_GEAR.get(h.look, []):
		return {}
	var title := ""
	var text := ""
	match key:
		"shield":
			title = "Усиленный щит"
			text = "Входящий урон −%d%%" % roundi(Defs.SHIELD_REDUCTION * 100)
		"blade":
			title = "Острый клинок"
			text = "Урон обычных ударов мечом +%d%%" % roundi(Defs.BLADE_BONUS * 100)
		"speed":
			title = "Быстрая перезарядка"
			text = "Скорострельность арбалета +%d%%" % roundi(Defs.SHOT_HASTE * 100)
		"power":
			title = "Мощный выстрел"
			text = "Урон обычных выстрелов +%d%%" % roundi(Defs.SHOT_BONUS * 100)
	var reason := _growth_reason(h)
	var selected := h.gear == key
	if selected:
		reason = "Уже надето"
	elif reason == "":
		if forge_in_reach(h) == null:
			reason = "Подойди к действующей кузнице"
		elif not Defs.can_pay(stock, Defs.HERO_GEAR_COST):
			reason = "Не хватает " + shortage_text(Defs.HERO_GEAR_COST)
	return {"title": title, "text": text, "selected": selected, "cost": Defs.HERO_GEAR_COST,
		"ok": reason == "", "reason": reason, "cmd": ["hero_gear", key]}


## Прицел и хост выбирают один и тот же состав у героя, даже если дождь наводят далеко.
## Заряд напарника не заменяем и не продлеваем.
func volley_targets(h: Hero) -> Dictionary:
	var ids := PackedInt32Array()
	if h.enchant == "" or not h.alive:
		return {"ids": ids, "near": 0}
	var bows: Array[Soldier] = []
	for u: Soldier in soldiers.values():
		if u.kind in ["archer", "longbow"] and u.web_left <= 0.0 and u.volley == "" and HeroTechniques.aura_ally(u, h.pos):
			bows.append(u)
	bows.sort_custom(func(a: Soldier, b: Soldier) -> bool:
		var da := a.pos.distance_squared_to(h.pos)
		var db := b.pos.distance_squared_to(h.pos)
		return a.id < b.id if da == db else da < db)
	for i in mini(bows.size(), Defs.VOLLEY_LIMIT):
		ids.append(bows[i].id)
	return {"ids": ids, "near": bows.size()}


func magic_offer(h: Hero, key: String) -> Dictionary:
	var title := ""
	var text := ""
	match key:
		"fire":
			title = "Огонь"
			text = "Меч и арбалет дают огненный всплеск. Приём 3 зажигает стрелы ближайших лучников и стрелков."
		"ice":
			title = "Лёд"
			text = "Меч и арбалет замедляют врага. Приём 3 даёт ближайшим лучникам и стрелкам ледяные стрелы."
		"meteor":
			title = "Метеоритный удар"
			text = "Один раз этой ночью ударь по врагам в радиусе %d м." % Defs.SPELL_RADIUS[key]
		"heal":
			title = "Круг исцеления"
			text = "Один раз этой ночью исцели героев и бойцов в радиусе %d м." % Defs.SPELL_RADIUS[key]
		_:
			return {}
	var spell := Defs.SPELL_RADIUS.has(key)
	var cost := Defs.SPELL_COST if spell else Defs.ENCHANT_COST
	var chosen := h.spell if spell else h.enchant
	var reason := _growth_reason(h)
	if reason == "":
		if chosen != "":
			reason = "Заряд израсходован" if spell and h.spell_spent else "Выбор сделан до рассвета"
		elif spell and phase != "day":
			reason = "Заряд можно купить только днём"
		elif not h.pos.is_finite():
			reason = "Подойди ближе"
		elif spell and not _sanctuary_in_reach(h):
			reason = "Подойди к Камню души"
		elif not spell and forge_in_reach(h) == null:
			reason = "Подойди к действующей кузнице"
		elif not Defs.can_pay(stock, cost):
			reason = "Не хватает " + shortage_text(cost)
	return {"ok": reason == "", "reason": reason, "title": title, "text": text, "cost": cost,
		"selected": chosen == key, "cmd": ["magic_buy", key, day]}


func _sanctuary_in_reach(h: Hero) -> bool:
	return sanctuary.alive() and Vector2(sanctuary.pos.x - h.pos.x, sanctuary.pos.z - h.pos.z).length() <= _use_reach(sanctuary)


func can_cast_spell(h: Hero) -> bool:
	return is_night() and _growth_reason(h) == "" and Defs.SPELL_RADIUS.has(h.spell) and not h.spell_spent \
		and h.swing < 0.0 and h.dodge_left <= 0.0 and h.ability_lock <= 0.0


## За полем рельеф продолжается, и круг обзора у самого края выходит за границу карты.
func spell_target_visible(pos: Vector3) -> bool:
	return is_night() and over == "" and pos.is_finite() and absf(pos.x) < Defs.HALF and absf(pos.z) < Defs.HALF \
		and sight_at(pos.x, pos.z, 1.0)


## Ближайшая целая кузница в зоне reach героя. Без неё ветки не покупают.
func forge_in_reach(h: Hero) -> Struct:
	if not h.alive or h.mount >= 0:
		return null
	var best: Struct = null
	var best_d := 1.0e9
	for s in structs:
		if s.kind != "forge" or not s.built or not s.alive():
			continue
		var d := Vector2(s.pos.x - h.pos.x, s.pos.z - h.pos.z).length()
		if d > _use_reach(s) or d >= best_d:
			continue
		best_d = d
		best = s
	return best


## Подсказка и покупка ветки у кузницы — одна функция. Пустой словарь — не у кузницы.
## При максимуме cost пуст и max=true: сервер не списывает, подсказка пишет «максимум».
func forge_arms_offer(h: Hero, branch: String) -> Dictionary:
	if not Defs.FORGE_ARMS.has(branch):
		return {}
	var forge := forge_in_reach(h)
	if forge == null:
		return {}
	var level := forge_arms_level(branch)
	var title := String(Defs.FORGE_ARMS_NAME[branch])
	if level >= 2:
		return {"s": forge, "what": branch, "cost": {}, "max": true, "level": level, "text": "%s войска: максимум" % title}
	var steps: Array = Defs.FORGE_ARMS[branch]
	var cost: Dictionary = steps[level]
	var next := level + 1
	return {"s": forge, "what": branch, "cost": cost, "max": false, "level": level, "text": "%s войска, ур.%d (%s)" % [title, next, Defs.cost_text(cost)]}


## Предел работяги: с ножами кожаный фартук, без них — как в таблице солдат.
func worker_max_hp() -> float:
	if knives():
		return Defs.KNIFE_HP
	return float(Defs.SOLDIERS["worker"]["hp"])


## Покупка гнезда. Пустой словарь — это не гнездо или чаша уже стоит.
## Цена и текст одни для подсказки и для сервера.
func nest_offer(s: Struct) -> Dictionary:
	if s.kind != "griffin_nest" or s.built:
		return {}
	var info: Dictionary = Defs.STRUCT["griffin_nest"]
	if not info.has("cost"):
		return {}
	var cost: Dictionary = info["cost"]
	return {"what": "build", "s": s, "cost": cost, "text": "Построить: %s (%s) — %s" % [info["name"], Defs.cost_text(cost), info["hint"]]}


## Новые ворота и второй ярус получают тот же множитель, что и готовые стены.
func fortification_hp(base: float) -> float:
	return base * Defs.FORTIFICATION_HP if workshop_path == "fortifications" else base


func workshop_bonus(key: String) -> float:
	return float(Defs.WORKSHOP_UPGRADES[key].bonus) if key in workshop_upgrades else 0.0


# ---------- прямой выстрел ----------

func wall_top(s: Struct) -> float:
	match s.kind:
		"wall", "rwall":
			return Defs.WALL2_CREST if s.kind == "wall" and s.tier == 2 else Defs.WALL_TOP
		"cwall":
			return 3.7
		"rgate":
			return float(Defs.STRUCT["rgate"]["top"])
	return 5.0


## Недострой: уже оплачен, ещё не дом. Пустая площадка (полная прочность, не построена)
## и руины готового дома сюда не входят.
func camp_raising(s: Struct) -> bool:
	return s.camp >= 0 and not s.built and s.hp > 0.0 and s.hp < s.max_hp - 0.5


func watch_guard(tower: Struct) -> Enemy:
	for e: Enemy in enemies.values():
		if e.alive and e.watch_id == tower.id:
			return e
	return null


## Начало замаха одинаково для бойцов в симуляции и в сводке.
func attack_ready(u: Soldier) -> bool:
	return u.web_left <= 0.0 and u.cd <= 0.0 and u.attack_t < 0.0


func shot_hits(e: Enemy, kind: String) -> bool:
	if flies(e):
		return Defs.shot_air(kind) or e.lift <= Defs.SWORD_LIFT
	return e.lift <= Defs.SHOT_LIFT


## Меряем от ног, чтобы сам рост лучника не давал бонус на равнине.
## У летуна и у дозорного засчитывается высота над землёй.
static func bow_reach(base: float, feet: float, target: float) -> float:
	var drop := feet - target
	if drop < Defs.BOW_HEIGHT_MIN:
		return base
	return base + minf(drop * Defs.BOW_HEIGHT_GAIN, base * Defs.BOW_HEIGHT_CAP)


func bow_target(foe: Enemy, origin: Vector3, reach: float, night: float) -> bool:
	if not foe.field_target() or not shot_hits(foe, "arrow"):
		return false
	if Vector2(foe.pos.x - origin.x, foe.pos.z - origin.z).length() > bow_reach(reach, origin.y, foe.pos.y + foe.lift):
		return false
	return sight_at(foe.pos.x, foe.pos.z, night)


func flies(e: Enemy) -> bool:
	if e.egg_time > 0.0:
		return e.egg_time > Defs.PHOENIX_HATCH
	if e.air:
		return true
	return String(Defs.ENEMIES[e.kind].get("move", "")) == "fly"


func seg_t(a: Vector3, b: Vector3, p: Vector3) -> float:
	var ab := b - a
	var len2 := ab.length_squared()
	if len2 < 0.0001:
		return 0.0
	return clampf((p - a).dot(ab) / len2, 0.0, 1.0)


func seg_dist(a: Vector3, b: Vector3, p: Vector3) -> float:
	var ab := b - a
	var len2 := ab.length_squared()
	var t := 0.0 if len2 < 0.0001 else clampf((p - a).dot(ab) / len2, 0.0, 1.0)
	var q := a + ab * t
	return Vector2(q.x - p.x, q.z - p.z).length() + maxf(absf(q.y - p.y) - 1.4, 0.0)


## То же по карте: высота летуна прямому снаряду с air не мешает.
func seg_flat(a: Vector3, b: Vector3, p: Vector3) -> float:
	var ab := Vector2(b.x - a.x, b.z - a.z)
	var len2 := ab.length_squared()
	var rel := Vector2(p.x - a.x, p.z - a.z)
	var t := 0.0 if len2 < 0.0001 else clampf(rel.dot(ab) / len2, 0.0, 1.0)
	var q := Vector2(a.x, a.z) + ab * t
	return q.distance_to(Vector2(p.x, p.z))


## Верх строения для прямого выстрела. Стена — уже посчитанный ярус, башня — площадка.
func shot_top(s: Struct) -> float:
	if s.camp >= 0:
		return s.pos.y + s.top
	if s.kind == "wall" or s.kind == "cwall" or s.kind == "rwall":
		return wall_top(s)
	if s.kind == "tower" or s.kind == "gatetower":
		return s.top
	var info: Dictionary = Defs.STRUCT[s.kind]
	return float(info.get("top", 0.0))


## Проклятие идёт по земле. Высота посоха и высота цели не помогают
## перебросить его через стену. Отдельно проверяем путь от центра круга.
func curse_clear(a: Vector3, b: Vector3) -> bool:
	var end := struct_at(WorldMap.cell_of(b.x, b.z))
	return (end == null or not (end.blocks and end.alive())) and shot_line(a, b, -1, null, true) > 1.0


func curse_exposed(origin: Vector3, center: Vector3, at: Vector3) -> bool:
	return curse_clear(origin, at) and curse_clear(center, at)


## Доля отрезка, на которой прямая выстрела впервые проходит клетку стоящего строения
## ниже его верха. Больше единицы — линия свободна. launch — башня орудия: с её
## площадки болт уходит и о неё саму не гаснет. Навесные снаряды сюда не попадают.
func shot_line(a: Vector3, b: Vector3, launch: int, shot: Shot = null, ground_only: bool = false) -> float:
	var ball := shot != null and shot.kind == "enemy_ball"
	if ball:
		shot.target_struct = -1
	var dx := b.x - a.x
	var dz := b.z - a.z
	var cx := int(floor((a.x + Defs.HALF) / Defs.CELL))
	var cz := int(floor((a.z + Defs.HALF) / Defs.CELL))
	var step_x := 0
	var step_z := 0
	var t_max_x := 2.0
	var t_max_z := 2.0
	var t_delta_x := 2.0
	var t_delta_z := 2.0
	if dx > 0.0001:
		step_x = 1
		t_max_x = maxf(((cx + 1) * Defs.CELL - Defs.HALF - a.x) / dx, 0.0)
		t_delta_x = Defs.CELL / dx
	elif dx < -0.0001:
		step_x = -1
		t_max_x = maxf((cx * Defs.CELL - Defs.HALF - a.x) / dx, 0.0)
		t_delta_x = -Defs.CELL / dx
	if dz > 0.0001:
		step_z = 1
		t_max_z = maxf(((cz + 1) * Defs.CELL - Defs.HALF - a.z) / dz, 0.0)
		t_delta_z = Defs.CELL / dz
	elif dz < -0.0001:
		step_z = -1
		t_max_z = maxf((cz * Defs.CELL - Defs.HALF - a.z) / dz, 0.0)
		t_delta_z = -Defs.CELL / dz
	var t0 := 0.0
	var length := Vector2(dx, dz).length() if ball else 0.0
	for _i in (Defs.GRID * 2 if ball else 48):
		if cx < 0 or cz < 0 or cx >= Defs.GRID or cz >= Defs.GRID:
			return 2.0
		var t1 := minf(1.0, minf(t_max_x, t_max_z))
		var cell := cz * Defs.GRID + cx
		if ground_only:
			var obstacle := struct_at(cell)
			if obstacle != null and obstacle.blocks and obstacle.alive():
				return t0
		var hit := -1.0 if ground_only else _cell_shot_hit(cell, a, b, t0, maxf(t1, t0), launch, shot != null and not ball)
		if ball:
			# Скала закрывает всю клетку. Насыпь может подняться между её краями.
			if map.cells[cell] == WorldMap.ROCK:
				return t0
			var end := hit if hit >= 0.0 else t1
			var steps := maxi(1, ceili(length * (end - t0) / Defs.ENEMY_BALL_STEP))
			for step in steps + 1:
				var t := lerpf(t0, end, float(step) / steps)
				var p := a.lerp(b, t)
				if p.y <= ground(p.x, p.z):
					return t
		if hit >= 0.0:
			if shot != null:
				var target := struct_at(cell)
				if ball:
					if target.camp < 0 and target.breakable():
						shot.target_struct = target.id
				else:
					shot.target_struct = target.id if target.camp >= 0 else -1
			return hit
		if t1 >= 1.0:
			return 2.0
		if t_max_x < t_max_z:
			cx += step_x
			t_max_x += t_delta_x
		elif t_max_z < t_max_x:
			cz += step_z
			t_max_z += t_delta_z
		else:
			cx += step_x
			cz += step_z
			t_max_x += t_delta_x
			t_max_z += t_delta_z
		t0 = t1
	return 2.0


func _cell_shot_hit(cell: int, a: Vector3, b: Vector3, t0: float, t1: float, launch: int, hero_shot: bool = false) -> float:
	var s := struct_at(cell)
	if s == null or s.id == launch or not (s.blocks and s.alive() or hero_shot and camp_raising(s)):
		return -1.0
	# Сетка занимает 4×4 м, а сам помост открыт. Восходящий болт,
	# направленный в дозорного, не должен застрять на внешней кромке клетки.
	if s.kind == "camp_watch" and b.y > a.y:
		var guard := watch_guard(s)
		if guard != null:
			var chest := guard.pos + Vector3.UP * (guard.lift + 1.0)
			var ray := (b - a).normalized()
			if (chest - a).cross(ray).length() < float(Defs.ENEMIES[guard.kind]["r"]) + Defs.SHOT_MARGIN:
				return -1.0
	var top := shot_top(s)
	if lerpf(a.y, b.y, t0) < top:
		return t0
	if lerpf(a.y, b.y, t1) >= top:
		return -1.0
	var dy := b.y - a.y
	if absf(dy) < 0.00001:
		return -1.0
	return (top - a.y) / dy


## Уклон и время полёта обычного болта и веера задаёт только видимая цель. Свой парапет, как площадка
## орудия, не перехватывает выстрел. Дальше все преграды проверяет shot_line.
func hero_arrow(h: Hero, shot: Shot, dir: Vector3) -> Vector3:
	var origin := shot.pos
	var wall := _outer_wall_at(h.pos.x, h.pos.z)
	if wall != null and on_wall_walk(h.pos):
		shot.launch = wall.id
	var flat := Vector3(dir.x, 0.0, dir.z)
	if flat.length() < 0.001:
		shot.dur = Defs.BOLT_RANGE / Defs.BOLT_SPEED
		return dir
	flat = flat.normalized()
	var best: Enemy = null
	var best_t := INF
	var reach := Defs.BOLT_RANGE
	for e in enemies.values():
		var foe: Enemy = e
		if not foe.alive:
			continue
		var rel := Vector3(foe.pos.x - origin.x, 0.0, foe.pos.z - origin.z)
		var along := rel.dot(flat)
		if along < 0.4 or along >= best_t:
			continue
		var span := bow_reach(Defs.BOLT_RANGE, h.pos.y, foe.pos.y + foe.lift)
		if along > span:
			continue
		if shot.launch < 0 and foe.watch_id < 0 and not flies(foe) and span == Defs.BOLT_RANGE:
			continue
		var off := rel - flat * along
		var slack := float(Defs.ENEMIES[foe.kind]["r"]) + Defs.SHOT_MARGIN
		if off.length() > slack:
			continue
		if not sight_at(foe.pos.x, foe.pos.z, 1.0 if is_night() else 0.0):
			continue
		best_t = along
		reach = span
		best = foe
	# Со стены болт должен снижаться к обозу так же, как к рыцарю.
	if powder.get("status") == "supply":
		var cargo: Vector3 = powder.pos + Vector3.UP * Defs.POWDER_BODY
		var span := bow_reach(Defs.BOLT_RANGE, h.pos.y, cargo.y)
		var along := (cargo - origin).dot(flat)
		if along > 0.4 and along < best_t and along <= span and seg_flat(origin, origin + flat * span, cargo) <= Defs.POWDER_BODY \
				and sight_at(cargo.x, cargo.z, 1.0 if is_night() else 0.0):
			var line := (flat * along + Vector3.UP * (cargo.y - origin.y)).normalized()
			shot.dur = span / (Defs.BOLT_SPEED * maxf(line.dot(flat), 0.05))
			return line
	shot.dur = reach / Defs.BOLT_SPEED
	if best == null:
		return dir
	var to := best.pos + Vector3(0.0, 1.0 + best.lift, 0.0) - origin
	# Для наземных целей сохраняем азимут игрока и раскрытие веера.
	if best.watch_id < 0 and not flies(best):
		to = flat * best_t + Vector3.UP * to.y
	if to.length() < 0.05:
		return dir
	var aim := to.normalized()
	shot.dur /= maxf(Vector2(aim.x, aim.z).length(), 0.05)
	return aim


func shot_hits_enemy(s: Shot, prev: Vector3, e: Enemy, block_t: float) -> bool:
	if flies(e) and e.lift > Defs.SWORD_LIFT and not Defs.shot_air(s.kind):
		return false
	var r := float(Defs.ENEMIES[e.kind]["r"])
	var c: Vector3 = e.pos + Vector3(0, 1.0 + e.lift, 0)
	if absf(c.x - s.pos.x) > 6.0 or absf(c.z - s.pos.z) > 6.0:
		return false
	var t := seg_t(prev, s.pos, c)
	if t >= block_t:
		return false
	var slack := r + Defs.SHOT_MARGIN
	if flies(e) and Defs.shot_air(s.kind):
		# Только баллиста башни требует касания в пространстве.
		# У самострела дозора и арбалета героя остаётся прежняя проекция.
		if s.kind == "bolt" and s.launch >= 0 and s.launch < structs.size() and structs[s.launch].weapon == "ballista":
			return prev.lerp(s.pos, t).distance_squared_to(c) < slack * slack
		return seg_flat(prev, s.pos, c) < slack
	return seg_dist(prev, s.pos, c) < slack


## Старт, уклон и срок полёта обычного болта одинаковы у хоста и под прицелом.
func aim_crossbow(h: Hero, s: Shot, dir: Vector3) -> void:
	s.pos = h.pos + Vector3(0, 1.3, 0) + dir * 0.6
	s.dir = hero_arrow(h, s, dir)
	s.speed = Defs.BOLT_SPEED


## Если до телеги встретился боец или стена, первым попадание получит он.
func powder_hit(a: Vector3, b: Vector3, block_t: float) -> float:
	if powder.get("status") == "supply":
		var cargo: Vector3 = powder.pos + Vector3.UP * Defs.POWDER_BODY
		var t := seg_t(a, b, cargo)
		if t < block_t and a.lerp(b, t).distance_to(cargo) <= Defs.POWDER_BODY:
			return t
	return block_t


## Прогноз только по видимым противникам на их нынешних местах.
## Короткие отрезки важны: цель вплотную к стене болт может задеть на предыдущем шаге.
func crossbow_block(h: Hero, dir: Vector3) -> Vector3:
	if h == null or not h.alive or h.mount >= 0:
		return Vector3.INF
	var flat := Vector3(dir.x, 0.0, dir.z)
	if flat.length() <= 0.001:
		return Vector3.INF
	var s := Shot.new()
	s.kind = "arrow"
	aim_crossbow(h, s, flat.normalized())
	var until := s.pos + s.dir * (s.speed * (s.dur + Defs.TICK))
	var possible: Array[Enemy] = []
	for e: Enemy in enemies.values():
		if e.alive and seg_flat(s.pos, until, e.pos) < float(Defs.ENEMIES[e.kind]["r"]) + Defs.SHOT_MARGIN:
			possible.append(e)
	var night := 1.0 if is_night() else 0.0
	var step := s.dir * s.speed * Defs.TICK
	while s.t < s.dur:
		var prev := s.pos
		s.pos += step
		s.t += Defs.TICK
		var block_t := shot_line(prev, s.pos, s.launch, s)
		if powder_hit(prev, s.pos, block_t) < block_t and sight_at(powder.pos.x, powder.pos.z, night):
			return Vector3.INF
		for e in possible:
			if shot_hits_enemy(s, prev, e, block_t) and sight_at(e.pos.x, e.pos.z, night):
				return Vector3.INF
		if block_t <= 1.0:
			# Лагерь — разрушаемая цель. Предупреждаем лишь о бесполезном выстреле.
			return prev.lerp(s.pos, block_t) if s.target_struct < 0 else Vector3.INF
		if s.pos.y < ground(s.pos.x, s.pos.z) - 0.1:
			break
	return Vector3.INF


func breech_target(h: Hero) -> Struct:
	if not h.alive or is_night() or breech == -2:
		return null
	if h.mount >= 0:
		var mounted := structs[h.mount]
		return mounted if mounted.kind in Defs.GUN_SITES and mounted.alive() else null
	var nearest: Struct = null
	var best := INF
	for gun in yards.platforms:
		var d := Vector2(h.pos.x - gun.pos.x, h.pos.z - gun.pos.z).length()
		if gun.alive() and d <= _use_reach(gun) and d < best:
			best = d
			nearest = gun
	return nearest


func grape(gun: Struct) -> bool:
	return gun.id >= 0 and breech == gun.id and gun.kind == "field_gun"


func gun_range(gun: Struct) -> float:
	return Defs.GRAPE_RANGE if grape(gun) else weapon_range(gun.weapon)


func gun_damage(gun: Struct) -> float:
	return weapon_damage(gun.weapon) * (Defs.GRAPE_DAMAGE if grape(gun) else 1.0)


func gun_label(gun: Struct) -> String:
	if grape(gun):
		return "Медный затвор · картечь веером"
	if gun.id >= 0 and gun.id == breech:
		return "Медный затвор · пробитие брони"
	return "Ядро · одна цель"


## Ядро летит по прямой через точку прицела. Для ручного выстрела
## поднимаем ствол только по видимому летуну непосредственно под меткой.
func cannon_aim(gun: Struct, target: Vector3, crew: Array = []) -> Vector3:
	var aim := weapon_target(gun, target)
	aim.y += 1.0
	if not crew.is_empty():
		aim.y = crew[1]
		return aim
	var nearest := INF
	for e: Enemy in enemies.values():
		if not e.alive or e.lift <= 0.0:
			continue
		var d := Vector2(aim.x - e.pos.x, aim.z - e.pos.z).length()
		if d < nearest and d <= float(Defs.ENEMIES[e.kind].r) + Defs.SHOT_MARGIN and sight_at(e.pos.x, e.pos.z, 1.0 if is_night() else 0.0):
			nearest = d
			aim.y = e.pos.y + e.lift + 1.0
	return aim


func cannon_origin(gun: Struct) -> Vector3:
	return gun.pos + Vector3.UP * (gun.top + 1.5 * (Defs.FIELD_SCALE if gun.kind == "field_gun" else 1.0))


## Отрезок может пересечь сразу несколько целей. Сравниваем вход в объём
## каждой с первой преградой, независимо от порядка появления врагов.
func cannon_victim(gun: Struct, a: Vector3, b: Vector3, limit: float, visible_only := false, struck := {}, fired_range := 0.0) -> Enemy:
	var ray := b - a
	var length := ray.length()
	if length < 0.0001:
		return null
	ray /= length
	var best := limit * length
	var victim: Enemy = null
	var reach := fired_range if fired_range > 0.0 else gun_range(gun)
	for e: Enemy in enemies.values():
		if not e.alive or struck.has(e.id) or Vector2(e.pos.x - gun.pos.x, e.pos.z - gun.pos.z).length() > reach:
			continue
		var to := e.pos + Vector3.UP * (1.0 + e.lift) - a
		var along := to.dot(ray)
		var radius := float(Defs.ENEMIES[e.kind].r) + Defs.SHOT_MARGIN
		var inside := radius * radius - (to - ray * along).length_squared()
		if inside < 0.0 or along < 0.0:
			continue
		var t := maxf(0.0, along - sqrt(inside))
		if t > length or t >= best:
			continue
		if visible_only and not sight_at(e.pos.x, e.pos.z, 1.0 if is_night() else 0.0):
			continue
		best = t
		victim = e
	return victim


func cannon_line(a: Vector3, b: Vector3, launch: int, shot: Shot = null) -> float:
	var limit := shot_line(a, b, launch, shot)
	var steps := maxi(1, ceili(a.distance_to(b) / (Defs.CELL * 0.5)))
	for i in range(1, steps + 1):
		var t := float(i) / steps
		if t >= limit:
			break
		var p := a.lerp(b, t)
		if p.y <= ground(p.x, p.z):
			if shot != null:
				shot.target_struct = -1
			return t
	return limit


func cannon_block(gun: Struct, target: Vector3) -> Vector3:
	var a := cannon_origin(gun)
	var b := cannon_aim(gun, target)
	var probe := Shot.new()
	var limit := cannon_line(a, b, gun.id, probe)
	if limit > 1.0 or probe.target_struct >= 0 or cannon_victim(gun, a, b, limit, true) != null:
		return Vector3.INF
	return a.lerp(b, limit)


func weapon_range(kind: String) -> float:
	return float(Defs.WEAPONS[kind]["range"]) * (1.0 + workshop_bonus("range"))


func weapon_damage(kind: String) -> float:
	return float(Defs.WEAPONS[kind]["dmg"]) * (1.0 + workshop_bonus("damage"))


## И метка игрока, и выстрел хоста ограничены одной окружностью на земле.
func weapon_target(tower: Struct, target: Vector3) -> Vector3:
	var flat := Vector3(target.x - tower.pos.x, 0, target.z - tower.pos.z)
	var dist := flat.length()
	if dist < 0.5 or tower.weapon == "":
		return target
	var low := float(Defs.WEAPONS[tower.weapon].get("min", 0.0))
	var point := tower.pos + flat * (clampf(dist, low, gun_range(tower)) / dist)
	point.y = ground(point.x, point.z)
	return point


## Прицел и взрыв проверяют одни и те же цели. Отрицательное расстояние — промах.
## Мост получает полный урон в расширенном круге, Камень души свой валун не бьёт.
func boulder_struct_gap(at: Vector3, s: Struct, radius: float) -> float:
	if not s.breakable() or not s.alive() or s.kind == "sanctuary":
		return -1.0
	if s.kind == "bridge":
		return 0.0 if Vector2(s.pos.x - at.x, s.pos.z - at.z).length() <= radius + 2.5 else -1.0
	var gap := struct_gap(at, s)
	return gap if radius > 0.0 and gap <= radius else -1.0


func boulder_hero_gap(at: Vector3, h: Hero, radius: float) -> float:
	if not h.alive or h.mount >= 0 or h.dodge_left > 0.0:
		return -1.0
	return _boulder_person_gap(at, h.pos, radius)


func boulder_soldier_gap(at: Vector3, u: Soldier, radius: float) -> float:
	if not u.alive or u.hidden or on_platform(u) or griffin_high(u):
		return -1.0
	return _boulder_person_gap(at, u.pos, radius)


func _boulder_person_gap(at: Vector3, pos: Vector3, radius: float) -> float:
	var gap := Vector2(pos.x - at.x, pos.z - at.z).length()
	return gap if radius > 0.0 and gap <= radius else -1.0


func boulder_risk(at: Vector3) -> bool:
	var radius := float(Defs.WEAPONS["catapult"]["radius"])
	for s: Struct in structs:
		if s.camp < 0 and boulder_struct_gap(at, s, radius) >= 0.0:
			return true
	for h: Hero in heroes.values():
		if boulder_hero_gap(at, h, radius) >= 0.0:
			return true
	for u: Soldier in soldiers.values():
		if boulder_soldier_gap(at, u, radius) >= 0.0:
			return true
	return false


## Базовое время для героя и подсказки. У расчёта остаётся свой множитель.
func weapon_reload(kind: String) -> float:
	var base := float(Defs.WEAPONS[kind]["cd"])
	if kind in Defs.CANNONS:
		base *= 1.0 - powder_level * Defs.POWDER_RELOAD
	return base * Defs.ARTILLERY_CD if workshop_path == "artillery" else base


## Сравниваем оба пути с положением сейчас, пока никто из героев не сделал выбор.
func _barracks_path_labels() -> Dictionary:
	var recruits := "Новобранцы\n+%d за каждый отряд мечников\nи каждую стрелковую казарму" % Defs.RECRUIT_PLACES
	var veterans := "Ветераны · от %d опыта\nПредел здоровья +%d%% → +%d%%" % [
		Defs.VETERAN_XP, roundi(Defs.VETERAN_HP_BONUS * 100), roundi(Defs.ELITE_VETERAN_HP_BONUS * 100)]
	if barracks_path == "":
		var places := 0
		for yard: Struct in _army_yards:
			if yard.alive():
				places += _recruit_places(yard, "recruits")
		var count := 0
		for u: Soldier in soldiers.values():
			if u.alive and soldier_max_hp(u, "veterans") > soldier_max_hp(u):
				count += 1
		recruits += "\nСразу +%d к числу мест" % places
		veterans += "\nСразу с бонусом — %d" % count
	return {"recruits": recruits, "veterans": veterans}


## Сюда попадают только целые постройки в зоне действия героя из options_for.
func _castle_paths(s: Struct) -> Dictionary:
	var chosen := workshop_path
	var cost: Dictionary = Defs.WORKSHOP_PATH_COST
	var labels := {}
	if s.kind == "workshop":
		labels["fortifications"] = "Укрепления · прочность стен и ворот обоих колец и цитадели +%d%%" % roundi((Defs.FORTIFICATION_HP - 1.0) * 100)
		labels["artillery"] = "Артиллерия · время перезарядки орудий −%d%%" % roundi((1.0 - Defs.ARTILLERY_CD) * 100)
	else:
		chosen = barracks_path
		cost = Defs.BARRACKS_PATH_COST
		labels = _barracks_path_labels()
	var offers := {}
	for path: String in labels:
		var blocked := ""
		if chosen != "":
			blocked = "Уже выбрано" if path == chosen else "До конца партии выбран другой путь"
		elif not Defs.can_pay(stock, cost):
			blocked = "Не хватает " + shortage_text(cost)
			# В казармах нехватка заменяет общую подсказку под кнопками.
			if s.kind != "workshop":
				blocked += "\nВыбор общий до конца партии."
		offers[path] = {"s": s, "what": path, "cost": cost, "text": labels[path], "blocked": blocked, "selected": path == chosen}
	return offers


## Общие покупки открыты сразу. Специализация даёт ещё две независимые кнопки.
func _workshop_offers(site: Struct) -> Dictionary:
	var offers := {}
	for key: String in Defs.WORKSHOP_UPGRADES:
		var info: Dictionary = Defs.WORKSHOP_UPGRADES[key]
		if info.path != "" and info.path != workshop_path:
			continue
		var selected := key in workshop_upgrades
		var blocked := ""
		if selected:
			blocked = "Куплено"
		elif not Defs.can_pay(stock, info.cost):
			blocked = "Нужно ещё · " + shortage_text(info.cost)
		var text := "%s +%d%%" % [info.text, roundi(float(info.bonus) * 100)]
		offers[key] = {"s": site, "text": text, "cost": info.cost, "blocked": blocked, "selected": selected}
	return offers


## Одна причина отказа для меню и для команды, пока второй игрок тоже тратит запас.
func weapon_blocked(kind: String) -> String:
	if kind in Defs.CANNONS:
		return "Пушку ставят на плане двора"
	if not has_building("workshop"):
		return "Нужна мастерская"
	if not Defs.can_pay(stock, Defs.WEAPONS[kind]["cost"]):
		return "Не хватает ресурсов"
	return ""


## Разведка для стройки общая даже у подключившегося после вылазки.
func depot_known(pos: Vector3) -> bool:
	if not Depots.in_bounds(pos):
		return false
	var cell := WorldMap.cell_of(pos.x, pos.z)
	var at := WorldMap.cell_center(cell)
	return depots.discovered(cell) or sight_at(at.x, at.z, 1.0 if is_night() else 0.0)


func storehouse_offer(h: Hero) -> Dictionary:
	var s: Struct = options_for(h).get("storehouse")
	var cost: Dictionary = Defs.STRUCT["storehouse"]["upgrade"]
	var reason := ""
	if s == null:
		reason = "Подойдите к складу"
	elif s.tier >= 2:
		reason = "Склад уже улучшен"
	elif not Defs.can_pay(stock, cost):
		reason = "Не хватает: " + shortage_text(cost)
	return {"ok": reason == "", "reason": reason, "cost": cost, "cmd": ["storehouse_up"], "s": s}


func depot_offer(h: Hero, pos: Vector3) -> Dictionary:
	var s: Struct = options_for(h).get("storehouse")
	var cost: Dictionary = Defs.STRUCT["depot"]["cost"]
	var reason := ""
	var at := Vector3.ZERO
	if Depots.in_bounds(pos):
		at = WorldMap.cell_center(WorldMap.cell_of(pos.x, pos.z))
		at.y = ground(at.x, at.z)
	if s == null:
		reason = "Подойдите к складу"
	elif s.tier < 2:
		reason = "Сначала улучшите склад"
	elif not Depots.in_bounds(pos):
		reason = "За пределами карты"
	elif not depot_known(at):
		reason = "Сначала разведайте место"
	elif not Defs.can_pay(stock, cost):
		reason = "Не хватает: " + shortage_text(cost)
	else:
		reason = depots.site_reason(self, at)
	return {"ok": reason == "", "reason": reason, "cost": cost, "cmd": ["depot", at], "pos": at}


## На плане можно заранее выбрать место без материалов. Оплачиваем
## только при E у площадки, с теми же ценой и дальностью, что у кольев.
func yard_offer(h: Hero, id: int, at: Vector3) -> Dictionary:
	if id < -2 or id >= structs.size() or not at.is_finite() or not inside_walls(at):
		return {}
	if id < 0 and not cannon_unlocked:
		return {}
	var s := field_site if id == -2 else (cannon_site if id == -1 else structs[id])
	if s.built or s.kind not in YardSites.KINDS or not h.alive or h.mount >= 0:
		return {}
	var pos := YardSites.snap(s, at)
	if not yards.in_yard(h.pos) or Vector2(h.pos.x - pos.x, h.pos.z - pos.z).length() > _use_reach(s):
		return {}
	var problem := yards.reason(self, s, pos)
	var info: Dictionary = Defs.STRUCT[s.kind]
	var text := "Построить: %s (%s) — %s" % [info.name, Defs.cost_text(info.cost), info.hint]
	return {"what": "build", "s": s, "pos": pos, "cost": info.cost, "text": text if problem == "" else problem,
		"reason": problem, "cmd": ["yard", s.id, pos]}


## Что герой может сделать прямо сейчас с тем, что рядом. Одна логика для сервера и подсказок.
## Возвращает {"use": {...}, "repair": Struct, "upgrade": {...}, "weapons": Struct}
func options_for(h: Hero) -> Dictionary:
	var out := {}
	if not h.alive:
		return out
	if h.mount >= 0:
		out["use"] = {"what": "dismount", "s": structs[h.mount], "text": "Отойти от орудия"}
		return out
	if PowderWagon.can_take(self, h):
		var title := "Перехватить боезапас" if powder.status == "supply" else "Подхватить боезапас"
		return {"use": {"what": "powder", "text": title + " · увести во двор", "cmd": ["powder", powder.rev]}}
	var best_use := 1e9
	var best_rep := 1e9
	var best_train := 1e9
	var best_army := 1e9
	var best_crew := 1e9
	var crew_s: Struct = null
	for s in structs:
		# Постройки вражеских баз герою не подсказываем: их ставит и чинит сама база.
		if s.camp >= 0:
			continue
		var d := Vector2(s.pos.x - h.pos.x, s.pos.z - h.pos.z).length()
		var site_pos := s.pos
		if s.kind == "watchtower" and not s.built:
			var alt := watch_candidates(s)[1]
			var gap := Vector2(alt.x - h.pos.x, alt.z - h.pos.z).length()
			if gap < d:
				d = gap
				site_pos = alt
		if s.kind == "farm":
			d = farm_gap(s, h.pos)
		var reach := _use_reach(s)
		if d > reach:
			continue
		if s.kind == "storehouse" and s.alive():
			out["storehouse"] = s
		if s.kind == "depot" and not s.alive():
			# Как у поля, одна единица прочности уже вернула бы весь запас.
			if d < best_use and depots.can_restore(self, s):
				best_use = d
				out["use"] = {"what": "depot", "s": s, "cost": Defs.DEPOT_RESTORE, "text": "Восстановить мини-склад (%s)" % Defs.cost_text(Defs.DEPOT_RESTORE)}
			continue
		if s.alive() and (s.kind == "workshop" or s.kind.begins_with("barracks_")):
			out["castle_paths"] = _castle_paths(s)
			if s.kind == "workshop":
				out["workshop"] = _workshop_offers(s)
				out["decoy"] = Decoy.build_offer(self)
		if s.built and s.kind != "hut" and Defs.STRUCT[s.kind].has("train") and d < best_train:
			# До улучшения лазарет людей не готовит: круг и строка «0 из 0» не нужны.
			if s.kind != "infirmary" or s.tier >= 2:
				best_train = d
				out["train"] = {"text": barracks_line(s)}
		if s.kind == "hut" and s.built and s.alive() and d < best_use:
			best_use = d
			out["use"] = {"what": "hut", "s": s, "text": hut_line(s)}
		if crew_tower(s) and d < best_crew:
			best_crew = d
			crew_s = s
		if s.slot:
			if s.alive() and s.weapon != "" and s.user < 0 and d < best_use:
				best_use = d
				out["use"] = {"what": "mount", "s": s, "text": "Встать к орудию: %s" % String(Defs.WEAPONS[s.weapon]["name"]).to_lower()}
			elif s.weapon == "":
				out["weapons"] = s
		elif not s.built:
			var site := nest_offer(s)
			if s.kind in YardSites.KINDS:
				site = yard_offer(h, s.id, s.pos)
				if site.is_empty() or site.reason != "":
					continue
			elif site.is_empty():
				var info: Dictionary = Defs.STRUCT[s.kind]
				# Ворота кольца без цены: их ставит первая секция стороны, а не отдельная покупка.
				if info.has("cost"):
					var cost: Dictionary = info["cost"]
					site = {"what": "build", "s": s, "cost": cost, "text": "Построить: %s (%s) — %s" % [info["name"], Defs.cost_text(cost), info["hint"]]}
			if not site.is_empty() and d < best_use:
				if s.kind == "watchtower":
					if not _watch_site_free(s, site_pos):
						continue
					site["pos"] = site_pos
				best_use = d
				out["use"] = site
		elif s.kind == "rwall" and d < best_use:
			var ditch := moat_offer(s)
			if not ditch.is_empty():
				best_use = d
				out["use"] = ditch
		elif s.kind == "bridge" and not s.alive():
			if d < best_use:
				best_use = d
				out["use"] = {"what": "bridge", "s": s, "cost": Defs.BRIDGE_COST, "text": "Восстановить мост (%s)" % Defs.cost_text(Defs.BRIDGE_COST)}
		elif s.kind == "sanctuary" and s.hp < s.max_hp and d < best_use:
			best_use = d
			out["use"] = {"what": "heal", "s": s, "cost": Defs.SOUL_HEAL_COST, "text": "Исцелить камень души (%s)" % Defs.cost_text(Defs.SOUL_HEAL_COST)}
		var cut := gate_cut_for(s)
		if not cut.is_empty() and d < best_use:
			best_use = d
			var cost: Dictionary = cut["cost"]
			out["use"] = {"what": "gate", "s": s, "cost": cost, "text": "Прорубить %s (%s)" % [String(cut["title"]), Defs.cost_text(cost)]}
		if s.kind.begins_with("barracks_") and s.alive() and d < best_army:
			best_army = d
			out["army"] = s
		var offer := barracks_upgrade(s)
		if not offer.is_empty() and d < best_use:
			best_use = d
			out["use"] = {"what": "barracks", "s": s, "cost": offer["cost"], "text": offer["text"]}
		if s.built and s.breakable() and s.hp < s.max_hp and Defs.STRUCT[s.kind].has("repair") and s.kind != "bridge" and d < best_rep:
			best_rep = d
			out["repair"] = s
	# Глубокая воронка рядом — приказ работягам засыпать. Тот же выбор по дальности, что у прочих дел.
	var crater := crater_offer(h)
	if not crater.is_empty() and float(crater["d"]) < best_use:
		best_use = float(crater["d"])
		crater.erase("d")
		out["use"] = crater
	if crew_s != null:
		out["crew"] = crew_prompt(crew_s)
	var up := upgrade_offer(h)
	if not up.is_empty():
		out["upgrade"] = up
	# Три ветки во вкладке войска. Текст и цена — те же, что сервер читает в forge_arms_offer.
	if forge_in_reach(h) != null:
		var arms := {}
		for branch: String in ["sword", "bow", "musket"]:
			arms[branch] = forge_arms_offer(h, branch)
		out["forge_arms"] = arms
		var gear := {}
		for key: String in Defs.HERO_GEAR.get(h.look, []):
			gear[key] = hero_gear_offer(h, key)
		out["hero_gear"] = gear
		out["enchants"] = {"fire": magic_offer(h, "fire"), "ice": magic_offer(h, "ice")}
	if _sanctuary_in_reach(h):
		out["spells"] = {"meteor": magic_offer(h, "meteor"), "heal": magic_offer(h, "heal")}
	var revive := revive_offer(h)
	if not revive.is_empty():
		out["revive"] = revive
	# Выбор на E не перехватывает прежние действия у соседнего строения.
	if out.has("revive") or best_use < best_army:
		out.erase("army")
	if not out.has("revive") and not out.has("use") and not out.has("army"):
		var flag := FalseFlag.offer(self, h)
		if not flag.is_empty():
			out["use"] = flag
	if not out.has("revive") and is_night() and not burrows.is_empty():
		var hole := burrow_near(h)
		if hole >= 0:
			out.erase("army")
			out["use"] = {"what": "burrow", "owner": hole, "text": "Обрушить подкоп"}
	if not decoy.is_empty() and not out.has("revive") and out.get("use", {}).get("what") != "burrow":
		var signal_offer := Decoy.light_offer(self, h)
		if not signal_offer.is_empty():
			out.erase("army")
			out["use"] = signal_offer
	if out.has("revive") or out.has("use") or out.has("army"):
		out.erase("weapons")
	return out


## Подъём лежащего напарника: живой герой без орудия стоит рядом с ним. Текст видит
## подсказка; то же правило исполняет Sim._tick_heroes, пока герой держит E (revive_until).
func revive_offer(h: Hero) -> Dictionary:
	if not h.alive or h.mount >= 0:
		return {}
	for other: Hero in heroes.values():
		if other == h or other.alive:
			continue
		if Vector2(other.pos.x - h.pos.x, other.pos.z - h.pos.z).length() <= Defs.REVIVE_REACH:
			return {"target": other, "text": "Держи, чтобы поднять напарника (%d с)" % int(ceil(other.respawn))}
	return {}


## До любой из двух горловин нужно дойти по земле. С парапета это не действие в упор.
func burrow_near(h: Hero) -> int:
	if not h.alive or h.mount >= 0 or not is_night():
		return -1
	var best := Defs.BURROW_REACH
	var id := -1
	for owner: int in burrows:
		var hole: Dictionary = burrows[owner]
		for p: Vector3 in [hole.entry, hole.exit]:
			var gap := h.pos.distance_to(p)
			if gap <= best:
				id = owner
				best = gap
	return id


## Воронка, которую можно велеть засыпать: глубокая, рядом и ещё без приказа. Исполняет Sim._use.
func crater_offer(h: Hero) -> Dictionary:
	var best := 1.0e9
	var at := Vector3.ZERO
	for c in craters:
		if float(c[3]) <= 0.0:
			continue
		var x := float(c[0])
		var z := float(c[1])
		if map.dug_at(x, z) < Defs.CRATER_DEEP:
			continue
		if crater_order_near(x, z):
			continue
		var d := Vector2(x - h.pos.x, z - h.pos.z).length() - float(c[2])
		if d > Defs.CRATER_ORDER_REACH or d >= best:
			continue
		best = d
		at = Vector3(x, 0.0, z)
	# Между ударами центр клетки бывает глубже обеих точек попадания.
	# Если обычной цели нет, ищем преграду в пределах досягаемости от края клетки.
	if best > Defs.CRATER_ORDER_REACH and map.deep_cells > 0:
		var half := Defs.CELL * 0.5
		var reach := Defs.CRATER_ORDER_REACH + half
		var lo := WorldMap.cell_of(h.pos.x - reach, h.pos.z - reach)
		var hi := WorldMap.cell_of(h.pos.x + reach, h.pos.z + reach)
		for cz in range(lo / Defs.GRID, hi / Defs.GRID + 1):
			for cx in range(lo % Defs.GRID, hi % Defs.GRID + 1):
				var cell := cz * Defs.GRID + cx
				if not map.crater_blocks(cell):
					continue
				var center := WorldMap.cell_center(cell)
				var delta := Vector2(h.pos.x - center.x, h.pos.z - center.z).abs() - Vector2.ONE * half
				var d := delta.max(Vector2.ZERO).length()
				if d > Defs.CRATER_ORDER_REACH or d >= best or crater_order_near(center.x, center.z):
					continue
				best = d
				at = center
	if best > Defs.CRATER_ORDER_REACH:
		return {}
	return {"what": "crater", "pos": at, "d": best, "text": "Велеть засыпать воронку"}


## У этой воронки уже есть приказ: заказы ближе within м считаются одним и тем же местом.
func crater_order_near(x: float, z: float, within := -1.0) -> bool:
	var r := Defs.CRATER_FILL_R if within < 0.0 else within
	for o in crater_orders:
		if Vector2(float(o[0]) - x, float(o[1]) - z).length() < r:
			return true
	return false


# ---------- зеркалирование: разовые изменения ----------

func magic_event(h: Hero) -> Array:
	return ["hero_magic", h.id, day, h.enchant, h.spell, h.spell_spent]


## Надёжное событие выдаёт или снимает заряд сразу. Более старый снимок не должен
## вернуть уже выпущенную стрелу или погасить только что полученные чары.
func volley_event(ids: PackedInt32Array, h: Hero = null, nearby: int = 0) -> Array:
	return ["volley", day, _snap_seq, ids, h.id if h != null else -1, h.enchant if h != null else "", nearby]


## События покупок и снимки могут обгонять друг друга. За сутки выбор только добавляется,
## а потраченный заряд уже не возвращается. Вчерашние пакеты пропускаем целиком.
func _read_magic(h: Hero, ev: Array) -> void:
	if ev[2] != day:
		return
	if ev[3] != "":
		h.enchant = ev[3]
	if ev[4] != "":
		h.spell = ev[4]
	h.spell_spent = h.spell_spent or ev[5]


## Применить событие к состоянию. Сервер вызывает это сам, клиент — получив событие по сети.
func apply(ev: Array) -> void:
	match ev[0]:
		"breech":
			breech = int(ev[1])
		"cannon_unlocked":
			cannon_unlocked = bool(ev[1])
		"burrow":
			if ev[2].is_empty():
				burrows.erase(ev[1])
			else:
				burrows[ev[1]] = ev[2].duplicate()
		"depot_known":
			depots.reveal(ev[1])
		"struct":
			var id := int(ev[1])
			if id == structs.size() and ev[10] in Defs.GUN_SITES and ev.size() > 16:
				var gun := YardSites.platform(id, ev[16], ev[10] == "field_gun")
				structs.append(gun)
				yards.platforms.append(gun)
				for cell in gun.cells:
					block[cell] = id + 1
				yards.invalidate()
			if id == structs.size() and ev[10] == "depot" and ev.size() >= 20:
				var fresh := Depots.make(id, ev[16])
				structs.append(fresh)
				block[fresh.cells[0]] = id + 1
			if id < 0 or id >= structs.size():
				return
			var s := structs[id]
			if s.kind == "watchtower" and ev.size() > 16:
				s.pos = ev[16]
				var cell := WorldMap.cell_of(s.pos.x, s.pos.z)
				if cell != s.cells[0]:
					block[s.cells[0]] = 0
					s.cells = PackedInt32Array([cell])
					block[cell] = id + 1
			if ev[10] == "depot":
				if s.kind != "depot" or ev.size() < 20 or s.pos != ev[16]:
					return
				s.depot_wood = int(ev[17])
				s.depot_stone = int(ev[18])
				s.depot_iron = int(ev[19])
			s.hp = ev[2]
			s.max_hp = ev[3]
			s.tier = ev[4]
			s.built = ev[5]
			s.weapon = ev[6]
			s.user = ev[7]
			s.blocks = ev[8]
			s.burn = float(ev[9])
			# Вид меняется, когда стену прорубают воротами. Модель портала — вместе с ним,
			# иначе клиент оставит каменный сегмент или чужие створки.
			s.kind = String(ev[10])
			if s.kind in ["tower", "gatetower"]:
				s.hot_until = float(ev[16]) if ev.size() > 16 else 0.0
			if s.camp >= 0:
				s.raid_day = int(ev[16]) if ev.size() > 16 else -1
			s.model = String(ev[11])
			if ev.size() > 12:
				s.mode = int(ev[12])
			if ev.size() > 13:
				s.post = int(ev[13])
			if ev.size() > 14:
				s.crew = int(ev[14])
			if ev.size() > 15:
				s.post_kind = String(ev[15])
			if s.kind in YardSites.KINDS and s.kind not in Defs.GUN_SITES:
				s.yard_shift = int(ev[16]) if ev.size() > 16 else 0
				yards.place(self, s, s.yard_shift)
				yards.invalidate()
			if s.kind == "bridge":
				s.bridge_work = int(ev[16]) if ev.size() > 16 else 0
			# Клетки в событие не входят: и хост, и клиент достраивают их из яруса.
			if s.kind == "hut" and s.tier >= 2:
				_widen_hut(s)
			if s.kind == "rwall":
				s.moat_fill = int(ev[16]) if ev.size() > 16 else 0
				if _moat_shapes.get(s.id, 0) != _moat_shape(s):
					_fill_moat()
			depots.refresh(self, s.cells)
		"berries":
			berries = ev[1]
		"node":
			if (nodes[ev[1]].left > 0) != (int(ev[2]) > 0):
				depots.paths = null
			nodes[ev[1]].left = ev[2]
			if node_radius(nodes[ev[1]]) > 0.0:
				_reblock_near(nodes[ev[1]])
		"sprout":
			# Карта из зерна саженцев не знает: и хост, и клиент заводят их только отсюда.
			var id := int(ev[1])
			var n: ResNode
			if id == nodes.size():
				n = ResNode.new()
				n.id = id
				nodes.append(n)
			elif id >= 0 and id < nodes.size():
				n = nodes[id]
			else:
				return
			var x := float(ev[3])
			var z := float(ev[4])
			n.model = String(ev[2])
			n.pos = Vector3(x, ground(x, z), z)
			n.yaw = float(ev[5])
			n.scale = float(ev[6])
			n.left = int(ev[7])
			n.kind = String(ev[8])
			n.due = int(ev[9])
			_index_nodes()
			depots.new_resource(n)
			depots.paths = null
		"crater":
			yards.invalidate()
			depots.paths = null
			craters.append([ev[1], ev[2], ev[3], ev[4]])
			# Отрицательная глубина — засыпка: земля поднимается не выше исходной.
			if float(ev[4]) >= 0.0:
				map.dig(ev[1], ev[2], ev[3], ev[4])
			else:
				map.fill(ev[1], ev[2], ev[3], -float(ev[4]))
		"crater_order":
			if bool(ev[3]):
				if not crater_order_near(ev[1], ev[2]):
					crater_orders.append([ev[1], ev[2]])
			else:
				for i in range(crater_orders.size() - 1, -1, -1):
					var o: Array = crater_orders[i]
					if Vector2(float(o[0]) - float(ev[1]), float(o[1]) - float(ev[2])).length() < 1.0:
						crater_orders.remove_at(i)
		"stock":
			stock = ev[1]
		"base_stock":
			var bi := int(ev[1])
			if bi >= 0 and bi < base_stock.size():
				var got: Dictionary = ev[2]
				base_stock[bi] = got.duplicate()
		"reinforcements":
			if ev[1] == day and ev[2] == phase:
				_reinforcements.assign(ev[3])
		"camp_intel":
			var record: Array = ev[2]
			if phase == "day" and record[0] == day:
				camp_intel[ev[1]] = record.duplicate()
		"meal":
			var was_hearty := _hearty_active()
			meal = ev[1]
			if was_hearty and meal == "":
				_refresh_meal_hp()
		"hero_magic":
			if heroes.has(ev[1]):
				_read_magic(heroes[ev[1]], ev)
		"volley":
			if ev[1] != day or ev[2] < _volley_seq:
				return
			_volley_seq = ev[2]
			for id: int in ev[3]:
				var u: Soldier = soldiers.get(id)
				if u != null:
					u.set_volley(ev[5], ev[4], Defs.VOLLEY_TIME if ev[5] != "" else 0.0)
		"relic":
			var hero: Hero = heroes.get(ev[1])
			if hero != null and hero.look == ev[2]:
				hero.read_relics(ev[3])
		"bow_status":
			bow_status = ev[1]
		"bow_order":
			bow_side = ev[1]
		"horn_vote":
			if ev[1] == day and phase == "day":
				horn_by = ev[2]
		"phase":
			horn_by = 0
			if day != ev[2] or phase != ev[1]:
				_reinforcements.clear()
			if day != ev[2]:
				bow_side = -1
				escort = {}
				for h: Hero in heroes.values():
					sync_mastery(h, ev[2])
					h.enchant = ""
					h.spell = ""
					h.spell_spent = false
				for shot: Shot in shots.values():
					shot.enchant = ""
				for u: Soldier in soldiers.values():
					u.set_volley()
					u.web_left = 0.0
					u.web_grace = 0.0
			var dusk: bool = phase == "day" and ev[1] == "night"
			phase = ev[1]
			day = ev[2]
			phase_left = ev[3]
			flank_dir = -1
			flank_left = 0.0
			if dusk and meal == "hearty":
				_refresh_meal_hp()
		"mason":
			if ev[1].step > mason.get("step", 0) or (ev[1].step == 2 and mason.get("step") == 2 and ev[1].rope > mason.rope):
				mason = ev[1].duplicate(true)
		"wild_sites":
			if ev[1] > wild_revision:
				wild_revision = ev[1]
				wild_sites = ev[2].duplicate(true)
		"powder":
			if int(ev[1].rev) > int(powder.get("rev", 0)):
				powder = ev[1].duplicate()
				powder_level = ev[2]
		"bell_tag":
			if ev[2].is_empty():
				if bell_tags.erase(ev[1]) and ev.size() > 3 and ev[3] != "":
					bell_names.append(ev[3])
			else:
				bell_tags[ev[1]] = ev[2].duplicate()
		"decoy":
			decoy = ev[1].duplicate()
		"false_flag":
			false_flag = ev[1].duplicate()
		"oath":
			if ev[2].rev > fire_oaths.get(ev[1], {}).get("rev", 0):
				fire_oaths[ev[1]] = ev[2].duplicate()
		"trophy":
			if int(ev[1].rev) > int(trophy.get("rev", 0)):
				trophy = ev[1].duplicate(true)
				cannon_unlocked = ev[2]
		"wild":
			if not wild.has(ev[1]):
				wild[ev[1]] = {}
			var older: Dictionary = wild[ev[1]].get(ev[2], {})
			if ev[3].rev > older.get("rev", 0):
				wild[ev[1]][ev[2]] = ev[3].duplicate(true)
		"chronicle":
			chronicle = ev[1].duplicate(true)
		"escort":
			escort = ev[1].duplicate(true)
		"escort_path":
			if not escort.is_empty() and escort.day == ev[1] and escort.route == ev[2]:
				escort.path = ev[3]
		"escort_step":
			if not escort.is_empty() and escort.day == ev[1]:
				escort.pos = ev[2]
				escort.hp = ev[3]
				escort.status = ev[4]
				if ev.size() > 5:
					escort.cursor = ev[5]
				if escort.status == "success":
					rescued[escort.chapter] = escort.route
					escort_cargo[escort.chapter] = float(escort.hp) / maxf(1.0, float(escort.get("max_hp", Defs.ESCORT_HP)))
		"night_report":
			night_report = ev[1]
		"wave":
			night_report = {}
			wave_faction = ev[1]
			wave_dirs = ev[2]
			wave_total = ev[3]
			wave_left = wave_total
		"flank":
			# Событие надёжное, но снимок с более свежим отсчётом мог прийти раньше.
			if int(ev[3]) >= _flank_seq:
				_set_flank(ev[1], ev[2], ev[3])
		"continue_siege":
			over = ""
		"over":
			over = ev[1]
			fall_report = ev[2] if over == "defeat" and ev.size() > 2 else {}
			horn_by = 0
			flank_dir = -1
			flank_left = 0.0
		"bag":
			if ev[2] == null:
				bags.erase(ev[1])
			else:
				var b := Bag.new()
				b.id = ev[1]
				b.pos = ev[2]
				b.carry = ev[3]
				if ev.size() > 4 and ev[4] != null:
					b.kind = String(ev[4])
				bags[b.id] = b
		"castle_paths":
			workshop_path = String(ev[1])
			barracks_path = String(ev[2])
			# Как при получении ранга, растёт только предел. Ранения остаются.
			for u: Soldier in soldiers.values():
				if u.veteran():
					u.max_hp = soldier_max_hp(u)
		"workshop":
			if ev[1] not in workshop_upgrades:
				workshop_upgrades.append(ev[1])
		"specialty":
			if ev[1] not in specialties:
				specialties.append(ev[1])
		"army_quota":
			_army_orders[ev[1]] = ev[2]
		"forge_arms":
			forge_sword = clampi(int(ev[1]), 0, 2)
			forge_bow = clampi(int(ev[2]), 0, 2)
			forge_musket = clampi(int(ev[3]), 0, 2)
		"torch":
			var ti := int(ev[1])
			if ti >= 0 and ti < torch_lit.size():
				torch_lit[ti] = 1 if bool(ev[2]) else 0
		"torches":
			var raw: PackedByteArray = ev[1]
			for i in mini(raw.size(), torch_lit.size()):
				torch_lit[i] = raw[i]


func flank_event(dir: int, left: float) -> Array:
	return ["flank", dir, left, _snap_seq]


func _set_flank(dir: int, left: float, seq: int) -> void:
	_flank_seq = seq
	flank_dir = dir
	flank_left = left
	if dir >= 0 and dir not in wave_dirs:
		# Список заката хранится ещё и в событии wave.
		wave_dirs = wave_dirs + [dir]


func castle_paths_event() -> Array:
	return ["castle_paths", workshop_path, barracks_path]


func forge_arms_event() -> Array:
	return ["forge_arms", forge_sword, forge_bow, forge_musket]


func struct_event(s: Struct) -> Array:
	var ev := ["struct", s.id, s.hp, s.max_hp, s.tier, s.built, s.weapon, s.user, s.blocks, s.burn, s.kind, s.model, s.mode, s.post, s.crew, s.post_kind]
	if s.kind == "depot":
		ev.append_array([s.pos, s.depot_wood, s.depot_stone, s.depot_iron])
	elif s.kind in ["watchtower", "gun_platform", "field_gun"]:
		ev.append(s.pos)
	elif s.kind in YardSites.KINDS:
		ev.append(s.yard_shift)
	elif s.raid_day >= 0:
		ev.append(s.raid_day)
	elif s.kind == "rwall":
		ev.append(s.moat_fill)
	elif s.kind == "bridge":
		ev.append(s.bridge_work)
	elif s.kind in ["tower", "gatetower"] and s.hot_until > 0.0:
		ev.append(s.hot_until)
	return ev


## Улучшенная хижина шире обычной: модель около 5.55 м, участок в 4 м её не закрывает.
## Клетка сетки 2 м, поэтому ширина становится 6 м — это на 0.45 м больше модели.
## Восемь метров дали бы запас 2.45 м и съели бы проход. Клетку берём к западу:
## восточный край остаётся на месте, створ северных ворот (x≈0) и проход вдоль стены свободны.
## Глубину не трогаем — хижина уже стоит вплотную к северной стене.
## Центр переезжает на середину новых клеток, иначе дом так и торчал бы из старых четырёх метров.
func _widen_hut(s: Struct) -> void:
	if s.kind != "hut" or s.tier < 2:
		return
	var g := Defs.GRID
	var owned := {}
	var cols := {}
	for raw in s.cells:
		owned[int(raw)] = true
		cols[int(raw) % g] = true
	# Событие обновления строения приходит снова при каждом E (переключение добычи),
	# при починке и т.п., а клетки обе стороны достраивают из яруса — расширять можно
	# только один раз. У нетронутой хижины участок в две колонки, у выросшей в три:
	# третья колонка и есть признак того, что западный столбец уже добавлен.
	if cols.size() > 2:
		return
	var add: Array[int] = []
	for raw in s.cells:
		var c := int(raw)
		var cx := c % g
		if cx <= 0:
			continue
		var west := c - 1
		if owned.has(west) or (block[west] != 0 and struct_at(west).built):
			continue
		owned[west] = true
		add.append(west)
	if add.is_empty():
		return
	for cell in add:
		s.cells.append(cell)
		block[cell] = s.id + 1
	s.pos.x = _cells_span_mid_x(s)


func _cells_span_mid_x(s: Struct) -> float:
	var half := Defs.CELL * 0.5
	var lo := 1.0e9
	var hi := -1.0e9
	for raw in s.cells:
		var x := WorldMap.cell_center(int(raw)).x
		lo = minf(lo, x - half)
		hi = maxf(hi, x + half)
	return (lo + hi) * 0.5


# ---------- зеркалирование: подвижные сущности ----------

const SNAP_ENEMIES := 90        # врагов в одном пакете, чтобы пакет помещался в MTU
const SNAP_RANKED := 55

var _snap_seq := 0
var _volley_seq := -1
var _web_seq := -1
var _snap_seen := {}
var _snap_got := {}                 # какие части текущего номера уже пришли
var _snap_cur := -1


# Предел распаковки у клиента. Более длинные записи передаём прежним массивом целиком.
const _HERO_ROWS_LIMIT := 16 * 1024


## Сжимаем героев вместе: повторяются ключи мешков, типы полей и многие значения.
## Сохраняем исходную точность и весь хвост HeroTechniques, в том числе новые поля.
static func _encode_heroes(rows: Array) -> Variant:
	if rows.is_empty():
		return rows
	var raw := var_to_bytes(rows)
	if raw.size() > _HERO_ROWS_LIMIT:
		return rows
	var packed := raw.compress(FileAccess.COMPRESSION_DEFLATE)
	if packed.is_empty() or packed.size() + 8 >= raw.size():
		return rows
	return packed


static func _decode_heroes(data: Variant) -> Variant:
	if data is Array:
		return data
	if data is PackedByteArray:
		var raw: PackedByteArray = data.decompress_dynamic(_HERO_ROWS_LIMIT, FileAccess.COMPRESSION_DEFLATE)
		if not raw.is_empty():
			return bytes_to_var(raw)
	return null


## Участник позднего штурма несёт ранг с собой. Старый отряд может ещё
## отступать, а пакет прийти раньше события смены суток. Малые ранги занимают байт.
static func _write_rank(buf: StreamPeerBuffer, e: Enemy) -> void:
	var value := e.wave_rank * 2 + int(e.pair)
	while value >= 128:
		buf.put_u8((value & 127) | 128)
		value >>= 7
	buf.put_u8(value)


static func _read_rank(buf: StreamPeerBuffer) -> int:
	var value := 0
	var shift := 0
	while buf.get_available_bytes() > 0 and shift < 63:
		var low := buf.get_u8()
		value |= (low & 127) << shift
		if low < 128:
			return value
		shift += 7
	return 0


## Снимок подвижных сущностей: массив пакетов. Враги — 12 байт плюс ранг, свои солдаты — 18, с историей — 25.
## Солдат целиком в первом пакете: их мало, дробить незачем.
func pack_dynamic() -> Array:
	var hs := []
	for id in heroes:
		var h: Hero = heroes[id]
		# Дополнения к записи героя идут в хвост, чтобы не сдвигать прежние поля.
		hs.append([h.id, h.slot, h.pos, h.yaw, h.moving, h.hp, h.alive, h.respawn, h.carry, h.mount, h.aim, h.act, h.act_seq, h.attack_cd, h.shoot_cd, h.dodge_cd, h.dodge_left, h.working, h.slow, h.slow_mul, h.look, HeroTechniques.pack(h), magic_event(h)])
		if id != 0 and trophy.get("carrier", 0) == id:
			hs[-1].append_array([trophy.rev, trophy.pos])
	var ss := []
	for id in shots:
		var s: Shot = shots[id]
		if s.kind == "curse":
			ss.append([s.id, s.kind, s.pos, s.dir, s.from, s.radius, s.t, s.dur])
		elif s.kind == "cloud":
			ss.append([s.id, s.kind, s.pos, s.dir, s.arc, s.radius, s.t, s.dur])
		elif s.kind == "boulder" and s.foe_kind == "cyclops":
			# Даже если первый снимок потерялся, не начинать полёт заново у рук.
			ss.append([s.id, s.kind, s.pos, s.dir, s.owner, s.from, s.t])
		elif s.enchant != "" and s.soldier_id >= 0:
			ss.append([s.id, s.kind, s.pos, s.dir, s.enchant, day, s.soldier_id])
		else:
			ss.append([s.id, s.kind, s.pos, s.dir])
	var kinds: Array = Defs.ENEMIES.keys()
	var list: Array = enemies.values()
	var per_part := SNAP_RANKED if day > Defs.NIGHTS else SNAP_ENEMIES
	var parts := maxi(ceili(list.size() / float(per_part)), 1)
	_snap_seq += 1
	var out := []
	for part in parts:
		var buf := StreamPeerBuffer.new()
		for i in range(part * per_part, mini((part + 1) * per_part, list.size())):
			var e: Enemy = list[i]
			_write_count(buf, e.id)
			buf.put_u8(kinds.find(e.kind) | (128 if e.wave_rank > 0 else 0))
			buf.put_16(clampi(int(round(e.pos.x * 100.0)), -32767, 32767))
			buf.put_16(clampi(int(round(e.pos.z * 100.0)), -32767, 32767))
			buf.put_u8(int(fposmod(e.yaw, TAU) / TAU * 255.0))
			buf.put_u8(int(clampf(e.hp / e.max_hp, 0.0, 1.0) * 255.0))
			# биты флагов: 1 — жив, 2 — идёт, 4 — держит позу удара, 8 — летит мышью, 16 — волчья форма, 32 — щит опущен, 64 — охрана базы или засада, 128 — дозор на вышке
			# У скелета бит щита отмечает строителя, у циклопа — бросок вместо удара.
			buf.put_u8((1 if e.alive else 0) | (2 if e.moving else 0) | (4 if e.pose else 0) | (8 if e.air else 0) | (16 if e.form else 0) | (32 if e.shield_down or e.bridge_builder or e.cyclops_throw else 0) | (64 if e.guard_post >= 0 or e.ambusher or e.trophy_guard else 0) | (128 if e.watch_id >= 0 else 0))
			buf.put_u8(e.act_seq & 0xff)
			buf.put_u8(int(clampf(e.lift, 0.0, 25.0) * 10.0))
			if e.wave_rank > 0:
				_write_rank(buf, e)
			# Только у феникса. Младшие биты: 0 — вторая жизнь, 1 — первая,
			# дальше десятые секунды до вылупления. Старший нужен до рангов.
			if e.kind == "phoenix":
				var egg := 0 if e.egg_time < 0.0 else 1 + ceili(e.egg_time * 10.0)
				buf.put_u8(egg | (128 if e.pair else 0))
		var troops := _pack_soldiers() if part == 0 else PackedByteArray()
		# Доля подготовки едет здесь, а не событием struct: таймер меняется каждый тик.
		var trains := _pack_trains() if part == 0 else PackedByteArray()
		var packet := [_snap_seq, part, parts, time, phase_left, wave_left, _encode_heroes(hs) if part == 0 else [], buf.data_array, ss if part == 0 else [], troops, trains]
		# Отсчёт нужен даже при потере первой части. Поле 11 оставляем за обедом.
		var wagon: bool = part == 0 and powder.get("status", "") in ["supply", "towed"]
		if flank_dir >= 0 or wagon:
			packet.append(_hearty_active())
			packet.append(flank_dir)
			packet.append(flank_left)
		elif part == 0 and _hearty_active():
			packet.append(true)
		if wagon:
			packet.append(powder.rev)
			packet.append(powder.pos)
		out.append(packet)
	return out


## id и доля срока байтом 0..255. Только строения с train, шаг около 0.4%.
func _pack_trains() -> PackedByteArray:
	var buf := StreamPeerBuffer.new()
	for s: Struct in structs:
		var info: Dictionary = Defs.STRUCT.get(s.kind, {})
		if not info.has("train"):
			continue
		var every := float(info["every"])
		var frac := 0.0
		if every > 0.0:
			frac = clampf(s.train / every, 0.0, 1.0)
		# На границе секунды ближайшая доля может дать клиенту другое число.
		# Тогда берём соседнюю долю с той же секундой, что и у хоста.
		var step := roundi(frac * 255.0)
		step += _train_seconds(every, step / 255.0 * every) - _train_seconds(every, s.train)
		buf.put_u16(s.id & 0xffff)
		buf.put_u8(clampi(step, 0, 255))
	return buf.data_array


func _unpack_trains(raw: PackedByteArray) -> void:
	var buf := StreamPeerBuffer.new()
	buf.data_array = raw
	while buf.get_available_bytes() >= 3:
		var id := buf.get_u16()
		var frac := buf.get_u8() / 255.0
		if id >= structs.size():
			continue
		var s := structs[id]
		var info: Dictionary = Defs.STRUCT.get(s.kind, {})
		if not info.has("train"):
			continue
		s.train = frac * float(info["every"])


## Обычные записи не растут. Последнее значение служит признаком длинного
## числа. Стаж и день прежде терялись с 256, общий номер — с 65536.
static func _write_count(buf: StreamPeerBuffer, value: int, short_byte := false) -> void:
	var limit := 255 if short_byte else 65535
	if short_byte:
		buf.put_u8(mini(value, limit))
	else:
		buf.put_u16(mini(value, limit))
	if value < limit:
		return
	while value >= 128:
		buf.put_u8((value & 127) | 128)
		value >>= 7
	buf.put_u8(value)


static func _read_count(buf: StreamPeerBuffer, short_byte := false) -> int:
	var value := buf.get_u8() if short_byte else buf.get_u16()
	if value < (255 if short_byte else 65535):
		return value
	value = 0
	for shift in range(0, 63, 7):
		var bits := buf.get_u8()
		value |= (bits & 127) << shift
		if bits < 128:
			break
	return value


## id, вид, x, z, поворот, здоровье×100, флаги, номер атаки, дом, отряд, высота над землёй, башня поста.
func _pack_soldiers() -> PackedByteArray:
	var kinds: Array = Defs.SOLDIERS.keys()
	var buf := StreamPeerBuffer.new()
	for u: Soldier in soldiers.values():
		if u.hidden and u.depot_id < 0:
			continue
		_write_count(buf, u.id)
		# Старший бит вида — дополнительный байт срока паутины, только у связанных.
		buf.put_u8(maxi(kinds.find(u.kind), 0) | (128 if u.web_left > 0.0 else 0))
		if u.web_left > 0.0:
			buf.put_u8(ceili(u.web_left * 10.0))
		buf.put_16(clampi(int(round(u.pos.x * 100.0)), -32767, 32767))
		buf.put_16(clampi(int(round(u.pos.z * 100.0)), -32767, 32767))
		buf.put_u8(int(fposmod(u.yaw, TAU) / TAU * 255.0))
		# Грифон-ветеран с обедом имеет 662,4 здоровья. Семнадцатый бит храним во флагах.
		var hp := clampi(roundi(u.hp * 100.0), 0, 0x1ffff)
		buf.put_u16(hp & 0xffff)
		# 8 — замах ножа: клиенту нужен только факт, таймер удара остаётся на хосте.
		# 16/32 — вид заклинания мага на замахе: клиент рисует сгусток в руках.
		var flags := (1 if u.alive else 0) | (2 if u.moving else 0) | (4 if u.working else 0) | (8 if u.attack_t >= 0.0 else 0)
		if hp > 0xffff:
			flags |= 128
		# У новичка и работяги хвоста нет. Ранг и потолок здоровья выводятся из опыта.
		if u.xp > 0 or u.kills > 0 or u.nights > 0:
			flags |= 64
		# У работяги заклинаний нет. Бит 16 добавляет телегу, 32 — укрытие с грузом.
		if u.depot_id >= 0:
			flags |= 16
			if u.hidden:
				flags |= 32
		# У лучников нет замаха мага. Те же биты отмечают чары, хвост есть только с зарядом.
		elif u.volley != "":
			flags |= 16 if u.volley == "fire" else 32
		elif u.spell == "ball":
			flags |= 16
		elif u.spell == "frost":
			flags |= 32
		buf.put_u8(flags)
		buf.put_u8(u.act_seq & 0xff)
		buf.put_u16(u.home & 0xffff)
		buf.put_u8(u.squad & 0xff)
		# Высота отдельно от x,z: на башне ноги не на земле, а клиент землю подставит сам.
		var lift := u.pos.y - ground(u.pos.x, u.pos.z)
		buf.put_u8(clampi(int(round(clampf(lift, 0.0, 25.5) * 10.0)), 0, 255))
		var post := 0xffff if u.crew < 0 else u.crew
		buf.put_u16((_LADDER_BIT | u.ladder) if u.ladder >= 0 else post)
		if flags & 64:
			buf.put_u32(u.xp)
			_write_count(buf, u.kills)
			_write_count(buf, u.nights, true)
		if u.depot_id >= 0:
			buf.put_u16(u.depot_id)
			buf.put_u8(u.cart_wood)
			buf.put_u8(u.cart_stone)
			buf.put_u8(u.cart_iron)
		elif u.volley != "":
			_write_count(buf, day, true)
			buf.put_u32(u.volley_owner)
			buf.put_u8(ceili(u.volley_left * 10.0))
	return buf.data_array


func _unpack_soldiers(raw: PackedByteArray, seq: int = -1) -> void:
	var kinds: Array = Defs.SOLDIERS.keys()
	var buf := StreamPeerBuffer.new()
	buf.data_array = raw
	var seen := {}
	while buf.get_available_bytes() >= 18:
		var id := _read_count(buf)
		var code := buf.get_u8()
		var kind_i := code & 127
		var web := buf.get_u8() / 10.0 if code & 128 else 0.0
		var x := buf.get_16() / 100.0
		var z := buf.get_16() / 100.0
		var yaw := buf.get_u8() / 255.0 * TAU
		var hp := buf.get_u16()
		var flags := buf.get_u8()
		if flags & 128:
			hp |= 0x10000
		var act := buf.get_u8()
		var home := buf.get_u16()
		var squad := buf.get_u8()
		var lift := buf.get_u8() / 10.0
		var crew := buf.get_u16()
		var kind := String(kinds[mini(kind_i, kinds.size() - 1)])
		var u: Soldier = soldiers.get(id)
		if u == null:
			u = Soldier.new()
			u.id = id
			soldiers[id] = u
		seen[id] = true
		u.kind = kind
		if seq < 0 or seq > _web_seq:
			u.web_left = web if is_night() else 0.0
		u.xp = buf.get_u32() if flags & 64 else 0
		u.kills = _read_count(buf) if flags & 64 else 0
		u.nights = _read_count(buf, true) if flags & 64 else 0
		u.alive = (flags & 1) != 0
		u.max_hp = soldier_max_hp(u)
		u.home = home
		u.squad = squad
		u.ladder = (crew & ~_LADDER_BIT) if crew != 0xffff and (crew & _LADDER_BIT) != 0 else -1
		u.crew = -1 if crew == 0xffff or u.ladder >= 0 else crew
		u.pos = Vector3(x, ground(x, z) + lift, z)
		u.yaw = yaw
		u.hp = hp / 100.0
		u.moving = (flags & 2) != 0
		u.working = (flags & 4) != 0
		var cart := kind == "worker" and (flags & 16) != 0
		u.depot_id = buf.get_u16() if cart else -1
		u.cart_wood = buf.get_u8() if cart else 0
		u.cart_stone = buf.get_u8() if cart else 0
		u.cart_iron = buf.get_u8() if cart else 0
		u.hidden = cart and (flags & 32) != 0
		u.act_seq = act
		u.attack_t = 0.0 if (flags & 8) != 0 else -1.0
		if cart:
			continue
		if kind in ["archer", "longbow"]:
			var fresh := seq < 0 or seq > _volley_seq
			if flags & 48:
				var issued := _read_count(buf, true)
				var owner := buf.get_u32()
				var left := buf.get_u8() / 10.0
				if fresh and issued == day:
					u.set_volley("fire" if flags & 16 else "ice", owner, left)
			elif fresh:
				u.set_volley()
			continue
		if (flags & 16) != 0:
			u.spell = "ball"
		elif (flags & 32) != 0:
			u.spell = "frost"
		elif u.kind == "mage":
			u.spell = ""
	_web_seq = maxi(_web_seq, seq)
	_volley_seq = maxi(_volley_seq, seq)
	for id in soldiers.keys():
		if not seen.has(id):
			soldiers.erase(id)


func unpack_dynamic(data: Array, own_id: int) -> void:
	var seq: int = data[0]
	if seq != _snap_cur:
		_snap_cur = seq
		_snap_seen = {}
		_snap_got = {}
	_snap_got[data[1]] = true
	time = data[3]
	phase_left = data[4]
	wave_left = data[5]
	if seq > _flank_seq and phase == "night" and over == "":
		if data.size() > 13:
			_set_flank(data[12], data[13], seq)
		elif flank_dir >= 0:
			_set_flank(-1, 0.0, seq)
	if data[1] == 0:
		if data.size() > 15 and seq > _powder_seq and data[14] == powder.get("rev", -1):
			_powder_seq = seq
			powder.pos = data[15]
		var rows: Variant = _decode_heroes(data[6])
		if rows is Array:
			_unpack_heroes(rows, own_id)
		_unpack_shots(data[8])
		# Снимок может обогнать закат или опоздать к рассвету. В другой фазе
		# здоровье уже с прибавкой получит её дважды или вернёт снятый утром излишек.
		var boosted := data.size() > 11 and bool(data[11])
		if data.size() > 9 and boosted == _hearty_active():
			_unpack_soldiers(data[9], seq)
		if data.size() > 10:
			_unpack_trains(data[10])
	var kinds: Array = Defs.ENEMIES.keys()
	var buf := StreamPeerBuffer.new()
	buf.data_array = data[7]
	while buf.get_available_bytes() >= 12:
		var id := _read_count(buf)
		var code := buf.get_u8()
		var kind: String = kinds[code & 127]
		var x := buf.get_16() / 100.0
		var z := buf.get_16() / 100.0
		var yaw := buf.get_u8() / 255.0 * TAU
		var hp := buf.get_u8() / 255.0
		var flags := buf.get_u8()
		var act := buf.get_u8()
		var lift := buf.get_u8() / 10.0
		var rank := _read_rank(buf) if (code & 128) != 0 else 0
		var e: Enemy = enemies.get(id)
		if e == null:
			e = Enemy.new()
			e.id = id
			e.kind = kind
			e.act_seq = act
			add_enemy(e)
		_snap_seen[id] = true
		e.pos = Vector3(x, ground(x, z), z)
		e.yaw = yaw
		e.wave_rank = rank >> 1
		e.pair = (rank & 1) != 0
		if kind == "phoenix":
			var egg := buf.get_u8()
			e.pair = (egg & 128) != 0
			e.egg_time = -1.0 if (egg & 127) == 0 else ((egg & 127) - 1) / 10.0
		e.max_hp = e.full_hp() if e.wave_rank > 0 or kind == "phoenix" else 1.0
		e.hp = hp * e.max_hp
		e.alive = (flags & 1) != 0
		e.moving = (flags & 2) != 0
		e.pose = (flags & 4) != 0
		e.air = (flags & 8) != 0
		e.form = (flags & 16) != 0
		e.bridge_builder = e.kind == "skeleton" and (flags & 32) != 0
		e.cyclops_throw = e.kind == "cyclops" and (flags & 32) != 0
		e.shield_down = not e.bridge_builder and not e.cyclops_throw and (flags & 32) != 0
		# Стрелки остатка волны в тумане проверяют camp. Номер базы и путь клиенту не нужны.
		e.guard_post = 0 if (flags & 64) != 0 else -1
		e.camp = Defs.NECROPOLIS if e.bridge_builder else e.guard_post
		e.watch_id = -1
		# Вышка неподвижна, по клетке восстанавливаем оба номера без расширения снимка.
		if (flags & 128) != 0:
			var tower := struct_at(WorldMap.cell_of(x, z))
			if tower != null and tower.kind == "camp_watch":
				e.watch_id = tower.id
				e.camp = tower.camp
				if e.alive:
					e.pos = tower.pos
					lift = tower.top
		e.act_seq = act
		e.lift = lift
		if e.alive and not moat_owner.is_empty() and flies(e) and moat_at(WorldMap.cell_of(x, z)):
			e.pos.y = map.height(x, z)
	# Стирать только когда пришли все части этого номера: канал без гарантии,
	# обрывок последней части иначе сотрёт врагов потерянной первой.
	if _snap_got.size() == int(data[2]):
		for id in enemies.keys():
			if not _snap_seen.has(id):
				remove_enemy(enemies[id])


func _unpack_heroes(list: Array, own_id: int) -> void:
	var seen := {}
	for a in list:
		var h: Hero = heroes.get(a[0])
		if h == null:
			h = Hero.new()
			h.id = a[0]
			h.pos = a[2]
			heroes[h.id] = h
		seen[h.id] = true
		# Опоздавший пакет не сдвинет станок после передачи другому герою или сдачи.
		if a.size() > 24 and trophy.get("carrier", 0) == h.id and trophy.rev == a[23]:
			trophy.pos = a[24]
		h.slot = a[1]
		if h.id != own_id or not a[6] or a[9] >= 0 or not h.alive:
			h.pos = a[2]
			h.yaw = a[3]
			h.moving = a[4]
		h.hp = a[5]
		h.alive = a[6]
		h.respawn = a[7]
		h.carry = a[8]
		# Подвижный снимок может обогнать надёжное событие строительства.
		h.mount = a[9] if a[9] < structs.size() else -1
		if h.id != own_id:
			h.aim = a[10]
		h.act = a[11]
		h.act_seq = a[12]
		if h.id != own_id:
			h.attack_cd = a[13]
			h.shoot_cd = a[14]
			h.dodge_cd = a[15]
		else:
			h.attack_cd = maxf(h.attack_cd, a[13]) if a[13] > 0.0 else minf(h.attack_cd, 0.12)
			h.shoot_cd = maxf(h.shoot_cd, a[14]) if a[14] > 0.0 else minf(h.shoot_cd, 0.12)
			h.dodge_cd = maxf(h.dodge_cd, a[15]) if a[15] > 0.0 else minf(h.dodge_cd, 0.12)
		h.dodge_left = a[16]
		h.working = a[17]
		# Холод — и своему тоже: иначе клиент бежит полным шагом, а хост оттягивает.
		if a.size() > 19:
			h.slow = a[18]
			h.slow_mul = a[19]
		if a.size() > 20 and String(a[20]) != "":
			if h.look != a[20]:
				h.relics.clear()
			h.look = String(a[20])
		if a.size() > 21:
			HeroTechniques.unpack(h, a[21])
			sync_mastery(h)
		if a.size() > 22:
			_read_magic(h, a[22])
	for id in heroes.keys():
		if not seen.has(id):
			heroes.erase(id)


func _unpack_shots(list: Array) -> void:
	var seen := {}
	for a in list:
		var s: Shot = shots.get(a[0])
		if s == null:
			s = Shot.new()
			s.id = a[0]
			s.kind = a[1]
			s.foe = s.kind == "enemy_ball"
			shots[s.id] = s
		seen[s.id] = true
		s.pos = a[2]
		s.dir = a[3]
		if s.kind == "boulder" and a.size() >= 7:
			s.foe = true
			s.foe_kind = "cyclops"
			s.owner = a[4]
			s.from = a[5]
			s.t = a[6]
		if s.kind == "arrow":
			s.enchant = a[4] if a.size() >= 7 and a[5] == day else ""
			s.soldier_id = a[6] if s.enchant != "" else -1
		if s.kind in ["cloud", "curse"] and a.size() >= 8:
			if s.kind == "curse":
				s.from = a[4]
			else:
				s.arc = a[4]
			s.radius = a[5]
			s.t = a[6]
			s.dur = a[7]
	for id in shots.keys():
		if not seen.has(id):
			shots.erase(id)


## Полный снимок для подключившегося игрока.
func pack_full() -> Dictionary:
	var ss := []
	for s in structs:
		ss.append(struct_event(s))
	var ns := PackedInt32Array()
	var base := map.nodes.size()
	var plants: Array = []
	for n in nodes:
		if n.id >= base:
			plants.append(["sprout", n.id, n.model, n.pos.x, n.pos.z, n.yaw, n.scale, n.left, n.kind, n.due])
		else:
			ns.append(n.left)
	var hero_rows := []
	for id in heroes:
		var h: Hero = heroes[id]
		hero_rows.append([h.id, h.slot, h.pos, h.yaw, h.hp, h.alive, h.look, HeroTechniques.pack(h), magic_event(h), h.mount, h.dodge_left])
	var bs := []
	for id in bags:
		var row := ["bag", id, bags[id].pos, bags[id].carry]
		if String(bags[id].kind) != "":
			row.append(bags[id].kind)
		bs.append(row)
	return {"seed": map.seed_value, "wild_sites": wild_layout().duplicate(true), "wild_revision": wild_revision, "wild": wild.duplicate(true), "trophy": trophy.duplicate(true), "cannon_unlocked": cannon_unlocked, "chronicle": chronicle.duplicate(true), "escort": escort.duplicate(true), "rescued": rescued.duplicate(), "escort_cargo": escort_cargo.duplicate(), "structs": ss, "workshop": workshop_upgrades.duplicate(), "berries": berries, "depot_known": depots.known.duplicate(), "nodes": ns, "plants": plants, "craters": craters, "orders": crater_orders.duplicate(), "stock": stock, "bases": base_stock.duplicate(true), "phase": ["phase", phase, day, phase_left], "wave": ["wave", wave_faction, wave_dirs, wave_total], "wave_left": wave_left, "horn_by": horn_by, "bow_side": bow_side, "bow_status": bow_status, "flank": flank_event(flank_dir, flank_left), "over": over, "fall_report": fall_report.duplicate(true), "bags": bs, "heroes": hero_rows, "soldiers": _pack_soldiers(), "trains": _pack_trains(), "army_orders": _army_orders.duplicate(), "specialties": specialties.duplicate(), "meal": meal, "forge_arms": forge_arms_event(), "castle_paths": castle_paths_event(), "torches": ["torches", torch_lit.duplicate()], "night_report": night_report.duplicate(true), "reinforcements": _reinforcements.duplicate(), "camp_intel": camp_intel.duplicate(true), "burrows": burrows.duplicate(true), "powder": powder.duplicate(), "powder_level": powder_level, "mason": mason_layout().duplicate(true), "breech": breech, "bell_tags": bell_tags.duplicate(true), "bell_names": bell_names.duplicate(), "decoy": decoy.duplicate(), "false_flag": false_flag.duplicate(), "fire_oaths": fire_oaths.duplicate(true)}


func unpack_full(data: Dictionary) -> void:
	burrows = data.get("burrows", {}).duplicate(true)
	# Снимок заменяет и хвост построек, и разведку предыдущей партии.
	yards.platforms.clear()
	yards.invalidate()
	while structs.size() > map.structs.size() and structs.back().kind in ["depot", "gun_platform", "field_gun"]:
		var old: Struct = structs.pop_back()
		for cell in old.cells:
			block[cell] = 0
	depots = Depots.new()
	if data.has("depot_known"):
		depots.known = data["depot_known"].duplicate()
	for ev in data["structs"]:
		apply(ev)
	var plants: Array = data.get("plants", [])
	for item in plants:
		var sprout: Array = item
		apply(sprout)
	berries = data.get("berries", PackedVector3Array())
	var ns: PackedInt32Array = data["nodes"]
	for i in ns.size():
		if i >= nodes.size():
			break
		nodes[i].left = ns[i]
	_rebuild_node_block()
	for c in data["craters"]:
		apply(["crater", c[0], c[1], c[2], c[3]])
	for o in data.get("orders", []):
		apply(["crater_order", o[0], o[1], true])
	stock = data["stock"]
	if data.has("bases"):
		var rows: Array = data["bases"]
		for i in rows.size():
			if i >= base_stock.size():
				break
			var row: Dictionary = rows[i]
			base_stock[i] = row.duplicate()
	apply(data["phase"])
	horn_by = data.get("horn_by", 0)
	_reinforcements.assign(data.get("reinforcements", []))
	camp_intel = data.get("camp_intel", {}).duplicate(true)
	bow_side = data.get("bow_side", -1)
	bow_status = data.get("bow_status", Vector2i.ZERO)
	apply(data["wave"])
	night_report = data.get("night_report", {}).duplicate(true)
	mason = data.get("mason", {}).duplicate(true)
	wild_sites = data.get("wild_sites", []).duplicate(true)
	wild_revision = data.get("wild_revision", 0)
	wild = data.get("wild", {}).duplicate(true)
	powder = data.get("powder", {}).duplicate()
	powder_level = data.get("powder_level", 0)
	_powder_seq = -1
	bell_tags = data.get("bell_tags", {}).duplicate(true)
	bell_names = data.get("bell_names", PackedStringArray()).duplicate()
	false_flag = data.get("false_flag", {"stage": "ready", "carrier": 0, "scout": -1}).duplicate()
	fire_oaths = data.get("fire_oaths", {}).duplicate(true)
	trophy = data.get("trophy", {}).duplicate(true)
	breech = data.get("breech", -2)
	decoy = data.get("decoy", {}).duplicate()
	cannon_unlocked = data.get("cannon_unlocked", false)
	chronicle = data.get("chronicle", {"routes": [0, 0, 0, 0], "visits": [0, 0, 0, 0], "order": []}).duplicate(true)
	escort = data.get("escort", {}).duplicate(true)
	rescued.assign(data.get("rescued", [0, 0, 0, 0]))
	escort_cargo.assign(data.get("escort_cargo", [1.0, 1.0, 1.0, 1.0]))
	wave_left = data.get("wave_left", wave_total)
	_flank_seq = -1
	apply(data.get("flank", ["flank", -1, 0.0, -1]))
	over = data["over"]
	fall_report = data.get("fall_report", {}).duplicate(true)
	if data.has("torches"):
		apply(data["torches"])
	for ev in data["bags"]:
		apply(ev)
	if data.has("forge_arms"):
		apply(data["forge_arms"])
	apply(data.get("castle_paths", ["castle_paths", "", ""]))
	_army_orders = data.get("army_orders", {}).duplicate()
	workshop_upgrades.assign(data.get("workshop", []))
	specialties.assign(data.get("specialties", []))
	meal = data.get("meal", "")
	# В полном снимке номер последнего пакета уже едет с отсчётом обхода.
	_web_seq = _flank_seq
	_volley_seq = _flank_seq
	if data.has("soldiers"):
		_unpack_soldiers(data["soldiers"])
	if data.has("trains"):
		_unpack_trains(data["trains"])
	for item in data.get("heroes", []):
		var row: Array = item
		if row.size() < 7:
			continue
		var hero := Hero.new()
		hero.id = int(row[0])
		hero.slot = int(row[1])
		hero.pos = row[2]
		hero.yaw = float(row[3])
		hero.hp = float(row[4])
		hero.alive = bool(row[5])
		hero.look = String(row[6])
		if row.size() > 7:
			HeroTechniques.unpack(hero, row[7])
			sync_mastery(hero)
		if row.size() > 8:
			_read_magic(hero, row[8])
		if row.size() > 10:
			hero.mount = row[9]
			hero.dodge_left = row[10]
		hero.mark = hero.pos
		heroes[hero.id] = hero
