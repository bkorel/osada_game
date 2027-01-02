class_name Sim
extends RefCounted
## Правила игры. Работает только у того, кто ведёт партию (одиночная игра или сервер).
## Принимает команды игроков, двигает врагов и снаряды, меняет GameState и
## складывает в events всё, что должно увидеть представление или уйти по сети.

const Archlich := preload("res://scripts/core/archlich.gd")
const BroodWeb := preload("res://scripts/core/brood_web.gd")
const DepotHaul := preload("res://scripts/core/depot_haul.gd")
const INF := 1 << 28
const WALLISH := ["wall", "cwall", "gate", "cdoor", "rwall", "rgate"]
const _DIAL_W := 512
const _OLD_RIM := 88.0        # прежняя скала. Внутри обход как раньше, снаружи пояс дописывается отдельно.
const _BELT_STEP := 7000      # клеток пояса за тик: целиком пояс не влезает в долгий тик
const QUARRY_NODE := -2 # node_id работяги: рубит каменоломню, а не залежь. -1 — цели нет.
const MINE_NODE := -3 # то же для шахты. Цвет вспышки «+N» в игре смотрит на этот номер.

## Живая цель врага: герой или свой солдат. Один набор полей на все ветки удара.
class Aim:
	var hero: GameState.Hero
	var soldier: GameState.Soldier
	var pos := Vector3.ZERO
	var radius := Defs.HERO_RADIUS
	var mount := -1


class Front:
	var eta := 1.0e20
	var at := Vector3.ZERO


## Куда идёт один отряд. Поле — число шагов до цели по клеткам, куда прошёл бы герой.
class Band:
	var leader: GameState.Soldier
	var followers: Array[GameState.Soldier] = []
	var guns: Array[GameState.Soldier] = []  # мушкетёры: за шеренгой, в рукопашную не встают
	var mode := "yard"             # yard — площадка, out — вылазка, back — домой без погони
	var dir := -1                  # выбранная точка входа
	var goal := Vector3.ZERO
	var post := Vector3.ZERO       # место встречи, пока держат направление
	var arrived := false
	var review := 0.0
	var urgent := false
	var intruder := -1
	var cannon := -1               # приказ на вылазку, только один на всё войско
	var recalled := false          # срочный возврат от батареи к Камню
	var shooter := -1              # кто попал по строю на посту
	var exposed := Vector3.ZERO    # место попадания, откуда пришлось уйти
	var reply_by := 0.0
	var shelter := false
	var field := PackedInt32Array()
	var field_goal := -1
	var field_at := -999.0
	var field_gen := -1


## Поле одного работяги к выбранной точке. Считает его тот же обход, что ведёт отряд.
class WPath:
	var field := PackedInt32Array()
	var field_goal := -1
	var field_at := -999.0
	var field_gen := -1
	var torch_blocked := {}   # недоступные места розжига до смены проходимости


const STEP_X := [1, -1, 0, 0, 1, 1, -1, -1]
const STEP_Z := [0, 0, 1, -1, 1, -1, 1, -1]

var st: GameState
var _camp_guards := CampGuards.new()
var _camp_training := CampTraining.new()
var _escort := Escort.new()
var _wild_search := {}          # продолжение обхода отрезанной поляны
var _wild_steps := {}           # дробные метры носильщика, в дневник идут целые
var _powder_guns := []           # номера орудий, телега у головы колонны
var _powder_guards := []
var _powder_reload := {}        # орудие → время возврата ядра
var _powder_skip := {}          # ещё не вышло на рубеж к моменту взрыва
var _powder_trail := PackedVector3Array()
var _bell_guards := []
var _bell_steps := {}
var _trophy_trail := PackedVector3Array()  # последние полтора метра хода героя с тележкой
var _trophy_check := 0.0
var map: WorldMap
var rng := RandomNumberGenerator.new()
var events: Array = []
var players := 1
var require_horn_day := false     # в партии включено, старые автономные сценарии вызывают ["horn"]
var _away_heroes := {}             # развитие в этой партии по облику, сетевой id при возврате меняется

var _field := PackedInt32Array()
var _field_climb := PackedInt32Array()
var _route_stamp := 0   # растёт с пересборкой преград: нитка башни после этого устарела
var _tower_builds := 0  # сколько раз башня искала путь; проверка смотрит, что не на каждом шаге
var _dirty := true
var _moat_work := {}        # секция → время работы над очередной корзиной
var _moat_turn := {}        # на узком краю одновременно помещается один боец
var _field_wait := 0.0
var _nodes_dirty := false
var _nodes_ready := 0.0          # раньше этого времени поле из-за залежей не пересобираем
var _sprout_dirty := false       # саженец стал деревом: клетка закрылась, пути своих устарели
var _flag_quota := 0
var _queue: Array = []
var _wave_room := Defs.WAVE_CAP
var _draft: Array = []
var _draft_day := -1
var _draft_players := 0
var _draft_rest := 0.0
var _draft_start := 0
var _draft_end := 0
var _flank_days := {}    # ночь → ворота второй колонны
var _retreated: Array = []  # виды ушедших по пределу ночи; вернутся в следующую волну
var _field_out := PackedInt32Array()  # шаги до ворот для отступающих; пусто до первого предела
var _plant_wait := Defs.PLANT_EVERY
var _planted_today := 0
const CopperBreech := preload("res://scripts/core/copper_breech.gd")
var _breech_pending := false
var _scout_done := false  # доклад дозора уже был сегодня
var _camp_intel := {}     # id мастерской → последнее подтверждение за день
var _intel_day := -1
var _post_report := false
var _next_id := 1
var _hash := {}
var _sent_hp := {}
var _say_wait := {}
var _wall_bump: GameState.Struct = null  # стена, в которую лазающий упёрся на этом ходу
var _mend_ready := {}  # шаман: момент, когда снова можно лечить
var _mend_dry := {}    # шаман: сколько секунд рядом не было раненых
var _hurt_frac := {}   # дробь урона до целой цифры. Только у ведущего, в снимок не входит
var _heal_frac := {}   # дробь лечения; у камня души свой ключ, не общий с людьми
var _lane_hold := {}   # маг уже ушёл с линии идущего сзади и не возвращается, пока тот рядом
var _wood_next := PackedInt32Array()  # клетка → шаг к ближайшему дереву для incendiary; -1 — пути нет
var _wood_wait := 0.0                  # поле общее на всех лучников, чаще 0.5 с его не пересобираем
var _wood_job := 0                     # 1 — посев целей, 2 — обход; 0 — поле готово
var _wood_seed := 0                    # индекс строения в посеве
var _wood_queue: Array[int] = []       # очередь обхода строящегося поля
var _wood_head := 0                    # голова очереди
var _wood_turn := false                # чья очередь тяжёлого ломтика, когда ждут оба поля
var _wood_draft := PackedInt32Array()  # строящееся поле; публикуется в _wood_next целиком
var _wood_last_cells := 0              # клеток прошёл последний ломтик (замер)
var _wood_last_seeds := 0              # строений посеял последний ломтик (замер)
var _drop := {}        # осадная башня и цеппелин: стыковка и очередь высадки
var _drake := {}       # дракон: заход и посадка. Высота и так уходит снимком
var _buried := {}      # идущие под стеной живы, но пока не цели на земле
var _griffin := {}     # пролёт грифона: точка за целью. Высота уходит снимком
var _lich_at := {}     # лич: куда летит облако
var _hold := {}        # лич и некромант: точка, вокруг которой ходят сзади строя
var _jam := {}         # id → бок, которым выходим из толпы у пролома, и точка, откуда начали
var _wave_lane_n := PackedInt32Array()  # пеших волны по направлению; собирается с _hash
var _wave_mates: Array[Dictionary] = [] # направление → квадрат → снимки [x, z, цена, id]
var _bell_day := -1                     # день, в который уже звонил колокол
var _tail_hero := -1                    # герой снаружи в начале ночи; -1 — хвоста нет
var _tail_left := 0                     # сколько ещё пеших назначить в хвост
var _tail_of := {}                      # id врага → id героя: идёт на хвост, не в пролом
var _haul_stuck := {}  # id носильщика → точка, откуда мерили затык по дороге к залежи
var _bridge_crew: Array[int] = []
var _bridge_site := -1
var _bridge_ready := -1.0
var _bridge_path_at := -1.0
var _haul_lap := {}    # id носильщика → бок обхода своего лагеря, чтобы у забора не качать
var _siege_wait := {}  # id осадного → [точка, секунда], откуда мерили застой в толпе
var _haul_bad := {}    # id залежи → секунда, до которой к ней не идём: прямая упёрлась
var _haul_nodes: Array[Array] = []  # база → залежи в порядке карты, включая будущие деревья
var _haul_indexed := 0
var _rite := {}        # некромант: когда снова поднимать
var _eat: Array = []   # трупы, забранные в этом тике; стираем после обхода врагов
var _food_time := 0.0
var _burn_rate := {}   # id строения → прочность в секунду. Чей огонь зажёг последним
var _pitch_wait := {}  # id сегмента → секунд до следующего плеска смолы
var _breath_at := Vector3.ZERO
var _breath_s: GameState.Struct = null
var wave_rest := 0.0   # остаток бюджета после набора волны; проверка смотрит, что он меньше самого дешёвого
var _born: Array = []  # отряд башни, появляется после хода — словарь врагов в обходе не меняем
var _aim := Aim.new()   # одна цель на ход врага, без нового объекта каждый тик
var _aim_ok := false
var _torch_jobs: Array[int] = []
var _torch_jobs_at := -1.0
var _torch_hit := false  # враг ударил героя/солдата внутри стен — факелы бросают
var _yards: Array[GameState.Struct] = []
var _yards_ready := false
var _bows_ready := 0
var _bow_targets := {}           # один враг в радиусе нескольких стрелков считается один раз
var _stone_alert := false
var _fire_marks := {}            # цели поддержки обоих отрядов, только на хосте
var _bands := {}                 # номер отряда -> Band
var _decks_this_step := {}       # одному строю достаточно одного поиска доступных площадок за тик
var _yard_paths := {}            # id лучника -> путь по двору, за стены не выходит
var _wpath := {}                 # id работяги -> WPath
var _pass_gen := 0               # растёт вместе с полем врагов: кэш проходимости после этого перечитывается
var _wpath_gen := 0              # растёт, только когда клетки закрываются: пути своих после этого устарели
var _field_shut := false         # идущая пересборка поля вызвана закрывшимися клетками, а не срубкой
var _heavy := false              # в этом тике уже был один тяжёлый пересчёт
var _friend_dial_at := -1.0      # st.time тика, в котором уже строили обход своих: второй в тот же тик не делаем
var _crystal_field := PackedInt32Array()
var _crystal_field_at := -1.0
var _crystal_field_home := -1
var _meet_cache := {}
var _meet_gen := -1
var _open := PackedByteArray()   # 1 — герой проходит, 2 — нет; кэш на поколение преград
var _open_gen := -1
var _tick_fields := 0            # мкс поля врагов в текущем тике, 0 если не пересобирали
var _field_lag_msec := 0         # проверка: задержка внутри замера поля, в игре всегда 0
var _field_job := 0              # 1 — дописываем поле идущих, 2 — поле лазающих
var _dial_idx := 0
var _dial_at := 0               # с какой клетки корзины продолжить на следующем тике
var _dial_used := 0             # сколько клеток раскрыл последний кусок
var _dial_max := 0
var _dial_lim := 0
var _dial_dist := PackedInt32Array()
var _dial_pen := PackedInt32Array()
var _dial_craters: Dictionary[int, int] = {}  # один снимок на все части обхода
var _dial_cells := PackedInt32Array()
var _dial_cnt := PackedInt32Array()
var _dial_extra: Array = []
var _belt_pen := PackedInt32Array()   # полные штрафы: пояс дописывается ими, в обход за кромку не пускаем
var _belt_climb := false
var _belt_on := false
var _belt_arm := false             # следующее поле ещё не начато: обход откроем на свободном тике
var _belt_stage := 0
var _belt_cursor := 0
var _belt_ilo := 0
var _belt_ihi := 0
var _belt_olo := 0
var _belt_ohi := 0
var _us_path := 0                # самый долгий поиск пути своих, мкс
var _dial_full := true           # последний обход своих дошёл до конца карты, а не оборвался на ближайшей цели
var _us_wood := 0                # самый долгий пересчёт поля огненных лучников, мкс
const NightTally := preload("res://scripts/core/night_tally.gd")
var _tally := NightTally.new()
var _striker: GameState.Soldier
var _from_watch := false

var fell_arrow := 0              # чем добит враг; проверка ночи читает, на правила не влияет
var fell_bolt := 0
var fell_boulder := 0
var fell_sword := 0
var _path_overlap := 0           # сколько раз путь своих шёл в тик поля врагов
var _camp_sites: Array[Array] = []           # дневная очередь каждой базы, один раз из карты
var _watch_lost := {}           # id вышки → день разрушения, только хост
var _first_bow_post: GameState.Struct
var _post_seq := 1               # порядок постов: несколько пустых занимаются по нему


func _init(p_state: GameState, p_seed: int) -> void:
	st = p_state
	map = st.map
	rng.seed = p_seed * 31 + 5
	st.berries = map.berry_sites(st.day)
	_plan_flanks()
	Chronicle.plan(self)
	st.depots.start(st)
	_rebuild_fields()
	_spawn_camps()
	_plan_camp_sites()
	_haul_fill_all()


# ---------- события ----------

func _emit(ev: Array) -> void:
	var crater_rev := map.crater_revision
	var deep_rev := map.deep_revision
	st.apply(ev)
	events.append(ev)
	if map.deep_revision != deep_rev:
		_dirty = true
	elif map.crater_revision != crater_rev:
		# Мелкая яма меняет только цену для врагов. Как при рубке, объединяем
		# попадания за секунду, не сбрасывая готовые маршруты своих.
		_nodes_dirty = true
	# Остаток нуля снимает преграду сразу (маска в apply). Поле путей — не чаще раза в секунду:
	# один выстрел катапульты валит несколько деревьев.
	if ev[0] == "node" and int(ev[2]) <= 0 and st.node_radius(st.nodes[ev[1]]) > 0.0:
		# Срубленная залежь клетку только открывает: готовые пути своих от этого не ломаются,
		# их поколение не трогаем — иначе каждая срубка гоняла бы пересчёт у всех работяг.
		_nodes_dirty = true
	elif ev[0] == "sprout" and String(ev[8]) == "tree":
		# Саженец клетку не занимал. Взрослое дерево — преграда, пути надо пересчитать.
		_nodes_dirty = true
		_sprout_dirty = true


func _fx(kind: String, pos: Vector3, a: Variant = null, b: Variant = null) -> void:
	events.append(["fx", kind, pos, a, b])


## Номера героя, солдата и врага пересекаются. Камень души — один на партию.
func _num_key(who: String, id: int) -> String:
	return "%s%d" % [who, id]


## Целая часть уже случившейся жизни. Дробь ждёт следующей цифры того же знака.
## Хвост меньше единицы у мёртвого не показываем: жизнь уже кончилась.
func _float_hurt(key: String, lost: float, pos: Vector3, tone: String, dead: bool, boulder_name: String = "") -> void:
	if lost <= 0.0:
		if dead:
			_hurt_frac.erase(key)
			_heal_frac.erase(key)
		return
	var acc: float = float(_hurt_frac.get(key, 0.0)) + lost
	var whole: int = int(floor(acc))
	var rest: float = acc - float(whole)
	if dead or rest <= 0.0001:
		_hurt_frac.erase(key)
	else:
		_hurt_frac[key] = rest
	if dead:
		_heal_frac.erase(key)
	if whole > 0:
		if boulder_name.is_empty():
			_fx("num", pos, whole, tone)
		else:
			# Имя вместе с самой цифрой: у клиента может ещё не быть снимка бойца.
			events.append(["fx", "num", pos, whole, tone, [key, boulder_name]])


func _float_heal(key: String, got: float, pos: Vector3) -> void:
	if got <= 0.0:
		return
	var acc: float = float(_heal_frac.get(key, 0.0)) + got
	var whole: int = int(floor(acc))
	var rest: float = acc - float(whole)
	if rest <= 0.0001:
		_heal_frac.erase(key)
	else:
		_heal_frac[key] = rest
	if whole > 0:
		_fx("num", pos, whole, "heal")


func _say(hero_id: int, text: String) -> void:
	if st.time < float(_say_wait.get(hero_id, 0.0)):
		return
	_say_wait[hero_id] = st.time + 1.2
	events.append(["say", hero_id, text])


func _struct_changed(s: GameState.Struct) -> void:
	# Приказ остаётся даже в руинах. Обновляем голову очереди при смене
	# поста или починке, чтобы в обычном тике не обходить все строения.
	if s == _first_bow_post or (s.post > 0 and s.crew < 0 and s.post_kind == "archer"):
		_first_bow_post = _waiting_post_for("archer")
	_sent_hp[s.id] = s.hp
	_emit(st.struct_event(s))


func _pay(hero_id: int, cost: Dictionary, restore: bool = false) -> bool:
	if not _spend(cost):
		var repairer: GameState.Hero = st.heroes.get(hero_id) if restore else null
		_say(hero_id, "Не хватает: " + st.shortage_text(cost, repairer))
		return false
	return true


## Первая секция стороны ставит деревянные ворота вместе с собой. Вторая их не чинит заново.
func _open_ring_gate(sec: GameState.Struct) -> void:
	var side := st.ring_side(sec)
	var others := 0
	var gate: GameState.Struct = null
	for s: GameState.Struct in st.structs:
		if s == sec:
			continue
		if st.ring_side(s) != side:
			continue
		if s.kind == "rwall" and s.built:
			others += 1
		elif s.kind == "rgate":
			gate = s
	if others > 0 or gate == null or gate.built:
		return
	gate.built = true
	gate.blocks = gate.breakable()
	gate.hp = gate.max_hp
	_dirty = true
	_struct_changed(gate)
	_fx("built", gate.pos, gate.id)


func _spend(cost: Dictionary) -> bool:
	if not Defs.can_pay(st.stock, cost):
		return false
	var stock: Dictionary = st.stock.duplicate()
	for key in cost:
		if int(cost[key]) > 0:
			stock[key] = int(stock[key]) - int(cost[key])
	_emit(["stock", stock])
	return true


# ---------- игроки ----------

func add_hero(id: int, look: String = "") -> GameState.Hero:
	_clear_horn_vote()
	var h := GameState.Hero.new()
	h.id = id
	var used := {}
	for other: GameState.Hero in st.heroes.values():
		used[other.slot] = true
	h.slot = 0 if not used.has(0) else 1
	# Слот — только точка спавна. Облик выбирают на экране, в ключах — рыцарь, потом следопытка.
	h.look = _hero_look(look)
	var saved: Dictionary = _away_heroes.get(h.look, {})
	if not saved.is_empty():
		var previous: GameState.Hero = saved.hero
		# В паузе и при ожидании сети срок не убывает. Сам приём заново не запускаем.
		var elapsed := maxf(st.time - float(saved.left_at), 0.0)
		for i in h.ability_cd.size():
			h.ability_cd[i] = maxf(previous.ability_cd[i] - elapsed, 0.0)
		h.ability_lock = maxf(previous.ability_lock - elapsed, 0.0)
		h.xp = previous.xp
		h.ability_points = previous.ability_points
		h.mastery_points = previous.mastery_points
		h.mastery.assign(previous.mastery)
		h.ability_levels.assign(previous.ability_levels)
		h.gear = previous.gear
		h.relics = previous.relics.duplicate()
		h.hp = h.max_hp
		if saved.day == st.day:
			h.enchant = previous.enchant
			h.spell = previous.spell
			h.spell_spent = previous.spell_spent
		_away_heroes.erase(h.look)
	st.sync_mastery(h)
	h.pos = _spawn_point(h.slot)
	h.mark = h.pos
	st.heroes[id] = h
	players = maxi(st.heroes.size(), 1)
	return h


## Рыцарь, пока он свободен, иначе следопытка. Явный облик берём, только если его ещё нет.
func _hero_look(want: String) -> String:
	var used := {}
	for other: GameState.Hero in st.heroes.values():
		used[other.look] = true
	if (want == "hero_meshy" or want == "hero_red") and not used.has(want):
		return want
	if not used.has("hero_meshy"):
		return "hero_meshy"
	return "hero_red"


func remove_hero(id: int) -> void:
	var h: GameState.Hero = st.heroes.get(id)
	if h == null:
		return
	_clear_horn_vote()
	if h.mount >= 0:
		st.structs[h.mount].user = -1
		_struct_changed(st.structs[h.mount])
	# Первый приём доступен ещё до первого очка опыта.
	WildQuests.leave(self, h)
	LostBell.leave(self, h.id)
	CannonTrophy.leave(self, h.id)
	PowderWagon.leave(self, h.id)
	_away_heroes[h.look] = {"hero": h, "left_at": st.time, "day": st.day}
	HeroMagic.cancel_volley(self, id)
	st.heroes.erase(id)
	players = maxi(st.heroes.size(), 1)


## Ключ запуска northgate: записанные в Defs прорубки уже сделаны.
func open_gate_cuts() -> void:
	for s in st.structs:
		var cut := st.gate_cut_for(s)
		if cut.is_empty():
			continue
		_apply_gate(s, cut)
		_dirty = true


## Сегмент стены становится воротами: дальше его ведёт обычный вид gate.
func _apply_gate(s: GameState.Struct, cut: Dictionary) -> void:
	var info: Dictionary = Defs.STRUCT["gate"]
	s.kind = "gate"
	s.max_hp = st.fortification_hp(float(info["hp"])) * (1.0 + st.workshop_bonus("gates"))
	s.hp = s.max_hp
	s.tier = 1
	s.model = String(cut["model"])


func _become_gate(s: GameState.Struct, cut: Dictionary) -> void:
	_apply_gate(s, cut)
	_dirty = true
	_struct_changed(s)
	_fx("built", s.pos, s.id)


## Ключ запуска army: казармы уже стоят, склад полон, бойцы в строю.
## bows — ещё и лучники. Проверки отряда зовут без них, чтобы числа не поехали.
func fill_barracks(bows: bool = false) -> void:
	for s in st.structs:
		if s.kind != "barracks_sword":
			continue
		s.built = true
		s.blocks = true
		s.hp = s.max_hp
		var info: Dictionary = Defs.STRUCT[s.kind]
		for _i in int(info["cap"]):
			var kind := st.recruit_kind(s)
			if kind == "":
				break
			_spawn_soldier(s, kind)
		_dirty = true
	if bows:
		for s in st.structs:
			if s.kind != "barracks_bow":
				continue
			s.built = true
			s.blocks = true
			s.hp = s.max_hp
			var info: Dictionary = Defs.STRUCT[s.kind]
			for _i in int(info["cap"]):
				var kind := st.recruit_kind(s)
				if kind == "":
					break
				_spawn_soldier(s, kind)
			_dirty = true
	st.stock["wood"] = maxi(int(st.stock.get("wood", 0)), 80)
	st.stock["stone"] = maxi(int(st.stock.get("stone", 0)), 80)


## Ключ запуска army2: обе казармы улучшены, отряды и лучники уже набраны.
func fill_army2() -> void:
	for s in st.structs:
		if s.kind != "barracks_sword" and s.kind != "barracks_bow":
			continue
		s.built = true
		s.blocks = true
		s.hp = s.max_hp
		s.tier = 2
		for _i in 24:
			var kind := st.recruit_kind(s)
			if kind == "":
				break
			_spawn_soldier(s, kind)
		_dirty = true
	st.stock["wood"] = maxi(int(st.stock.get("wood", 0)), 80)
	st.stock["stone"] = maxi(int(st.stock.get("stone", 0)), 80)
	st.stock["iron"] = maxi(int(st.stock.get("iron", 0)), 40)


## Ключ запуска workers: хижина стоит, трое уже готовы.
func fill_hut() -> void:
	for s in st.structs:
		if s.kind != "hut":
			continue
		s.built = true
		s.blocks = true
		s.hp = s.max_hp
		s.mode = 0
		var info: Dictionary = Defs.STRUCT[s.kind]
		for _i in int(info["cap"]):
			var kind := st.recruit_kind(s)
			if kind == "":
				break
			_spawn_soldier(s, kind)
		_dirty = true
	st.stock["wood"] = maxi(int(st.stock.get("wood", 0)), 80)
	st.stock["stone"] = maxi(int(st.stock.get("stone", 0)), 40)


## Ключ запуска knives: кузница стоит, ножи уже куплены. Живым работягам фартук добавляется сразу.
func fill_knives() -> void:
	for s in st.structs:
		if s.kind != "forge":
			continue
		s.built = true
		s.blocks = true
		s.hp = s.max_hp
		s.tier = 2
		_dirty = true
	_raise_worker_hp()


## Ключ запуска forge_arms: кузница стоит, ветки на заданных уровнях (по умолчанию все 1).
func fill_forge_arms(sword: int = 1, bow: int = 1, musket: int = 1) -> void:
	for s in st.structs:
		if s.kind != "forge":
			continue
		s.built = true
		s.blocks = true
		s.hp = s.max_hp
		_dirty = true
	st.forge_sword = clampi(sword, 0, 2)
	st.forge_bow = clampi(bow, 0, 2)
	st.forge_musket = clampi(musket, 0, 2)
	st.stock["wood"] = maxi(int(st.stock.get("wood", 0)), 120)
	st.stock["stone"] = maxi(int(st.stock.get("stone", 0)), 80)
	st.stock["iron"] = maxi(int(st.stock.get("iron", 0)), 80)


## Уже живым — новый предел и столько же к текущему. Мёртвых и тех, кто уже в фартуке, не трогаем.
func _raise_worker_hp() -> void:
	var cap := st.worker_max_hp()
	var add := cap - float(Defs.SOLDIERS["worker"]["hp"])
	if add <= 0.0:
		return
	for u: GameState.Soldier in st.soldiers.values():
		if u.kind != "worker" or not u.alive or u.max_hp >= cap - 0.01:
			continue
		u.max_hp = cap
		u.hp += add


## Ключ запуска workers6: хижина стоит и улучшена, шестеро уже готовы.
func fill_hut6() -> void:
	for s in st.structs:
		if s.kind != "hut":
			continue
		s.built = true
		s.blocks = true
		s.hp = s.max_hp
		s.tier = 2
		s.mode = 0
		st._widen_hut(s)
		for _i in 12:
			var kind := st.recruit_kind(s)
			if kind == "":
				break
			_spawn_soldier(s, kind)
		_dirty = true
	st.stock["wood"] = maxi(int(st.stock.get("wood", 0)), 80)
	st.stock["stone"] = maxi(int(st.stock.get("stone", 0)), 40)


## Хижина стоит и дважды улучшена, девять работяг готовы. Для проверок и отладки.
func fill_hut9() -> void:
	for s in st.structs:
		if s.kind != "hut":
			continue
		s.built = true
		s.blocks = true
		s.hp = s.max_hp
		s.tier = 3
		s.mode = 0
		st._widen_hut(s)
		for _i in 12:
			var kind := st.recruit_kind(s)
			if kind == "":
				break
			_spawn_soldier(s, kind)
		_dirty = true
	st.stock["wood"] = maxi(int(st.stock.get("wood", 0)), 80)
	st.stock["stone"] = maxi(int(st.stock.get("stone", 0)), 40)


## Ключ запуска watch: южная вышка цела, казарма лучников полна, лучник уже на площадке.
func fill_watch() -> void:
	for s: GameState.Struct in st.structs:
		if s.kind != "barracks_bow":
			continue
		s.built = true
		s.blocks = true
		s.hp = s.max_hp
		var info: Dictionary = Defs.STRUCT[s.kind]
		var cap := int(info["cap"])
		while st.soldiers_alive(s.id) < cap:
			var kind := st.recruit_kind(s)
			if kind == "":
				break
			_spawn_soldier(s, kind)
		_dirty = true
	var tower: GameState.Struct = null
	for s: GameState.Struct in st.structs:
		if s.kind != "watchtower":
			continue
		if tower == null or s.pos.z > tower.pos.z:
			tower = s
	if tower != null:
		tower.built = true
		tower.blocks = true
		tower.hp = tower.max_hp
		_assign_post(tower)
		var u := st.crew_man(tower)
		if u != null:
			u.pos = _crew_perch(tower, false)
			u.moving = false
			u.yaw = atan2(-tower.pos.x, -tower.pos.z)
	st.stock["wood"] = maxi(int(st.stock.get("wood", 0)), 80)
	st.stock["stone"] = maxi(int(st.stock.get("stone", 0)), 40)


## Ключ запуска crew: казарма лучников полна, на обеих надвратных башнях расчёт уже наверху.
func fill_crew() -> void:
	for s: GameState.Struct in st.structs:
		if s.kind != "barracks_bow":
			continue
		s.built = true
		s.blocks = true
		s.hp = s.max_hp
		var info: Dictionary = Defs.STRUCT[s.kind]
		var cap := int(info["cap"])
		while st.soldiers_alive(s.id) < cap:
			var kind := st.recruit_kind(s)
			if kind == "":
				break
			_spawn_soldier(s, kind)
		_dirty = true
	st.stock["wood"] = maxi(int(st.stock.get("wood", 0)), 80)
	st.stock["stone"] = maxi(int(st.stock.get("stone", 0)), 80)
	for s: GameState.Struct in st.structs:
		if s.kind != "gatetower" or s.weapon == "":
			continue
		_assign_post(s)
		var u := st.crew_man(s)
		if u == null:
			continue
		u.pos = _crew_perch(s, false)
		u.moving = false
		var fwd := GameState.struct_forward(s)
		u.yaw = atan2(-fwd.x, -fwd.z)


## Ключ запуска quarry: забой уже вырублен. Преградой не становится.
func fill_quarry() -> void:
	for s in st.structs:
		if s.kind != "quarry":
			continue
		s.built = true
		s.blocks = false
		s.hp = s.max_hp


## Ключ запуска mine: шахта вырублена, преградой не становится. Мост и так цел с начала партии.
func fill_mine() -> void:
	for s in st.structs:
		if s.kind != "mine":
			continue
		s.built = true
		s.blocks = false
		s.hp = s.max_hp


## Ключ запуска siege: на угловых башнях катапульты, на всех орудиях расчёт наверху.
## Нужен, чтобы замерять кадр с работающими орудиями, а не собирать их руками.
func fill_siege() -> void:
	for s: GameState.Struct in st.structs:
		if s.kind == "tower" and bool(s.slot) and s.weapon == "":
			s.weapon = "catapult"
	for s: GameState.Struct in st.structs:
		if (s.kind != "tower" and s.kind != "gatetower") or s.weapon == "":
			continue
		_assign_post(s)
		var u := st.crew_man(s)
		if u == null:
			continue
		u.pos = _crew_perch(s, false)
		u.moving = false
		var fwd := GameState.struct_forward(s)
		u.yaw = atan2(-fwd.x, -fwd.z)
	st.stock["wood"] = maxi(int(st.stock.get("wood", 0)), 80)
	st.stock["stone"] = maxi(int(st.stock.get("stone", 0)), 80)
	st.stock["iron"] = maxi(int(st.stock.get("iron", 0)), 40)


func _spawn_point(slot: int) -> Vector3:
	var p := Defs.HERO_SPAWN + (Vector3.LEFT if slot == 0 else Vector3.RIGHT) * Defs.HERO_SPAWN_OFFSET
	p.y = st.ground(p.x, p.z)
	return p


func command(id: int, cmd: Array) -> void:
	var h: GameState.Hero = st.heroes.get(id)
	if h == null or st.over != "":
		return
	match cmd[0]:
		"mason":
			MasonQuest.accept(self, h, cmd)
		"wild":
			WildQuests.accept(self, h, cmd)
		"powder":
			if cmd.size() == 2 and cmd[1] is int and cmd[1] == st.powder.get("rev", -1):
				PowderWagon.take(self, h)
		"breech":
			var gun := st.breech_target(h)
			if gun != null and cmd.size() == 2 and cmd[1] is int and gun.id == cmd[1] and gun.id != st.breech:
				_emit(["breech", gun.id])
		"bell_take", "bell_ring":
			LostBell.accept(self, h, cmd)
		"oath":
			FireOath.take(self, h, cmd)
		"trophy":
			CannonTrophy.accept(self, h, cmd)
		"decoy":
			Decoy.accept(self, h, cmd)
		"chronicle":
			Chronicle.accept(self, h, cmd)
		"escort":
			_escort.accept(self, h, cmd)
		"ability_up":
			_ability_up(h, cmd)
		"mastery":
			_mastery(h, cmd)
		"hero_gear":
			_hero_gear(h, cmd)
		"relic":
			var change := st.relic_event(h, cmd)
			if not change.is_empty():
				_emit(change)
		"magic_buy":
			HeroMagic.buy(self, h, cmd)
		"spell":
			HeroMagic.cast(self, h, cmd)
		"ability":
			var origin := h.pos
			HeroTechniques.cast(self, h, cmd)
			if h.look == "hero_meshy" and h.ability_slot == 2 and h.pos != origin:
				CampGuards.charge(self, h, origin)
				if st.powder.get("status") == "supply":
					var near := origin.lerp(h.pos, _seg_t(origin, h.pos, st.powder.pos))
					PowderWagon.area(self, h, near, Defs.SHIELD_RADIUS)
		"move":
			if HeroTechniques.stale_move(h, cmd[1]):
				return
			h.aim = cmd[4]
			if h.alive and h.mount < 0:
				# Клиент уже посчитал шаг. Высоту берём из правила стены, чтобы оба экрана совпали.
				var p: Vector3 = cmd[1]
				h.pos = Vector3(p.x, st.hero_surface_y(p.x, p.z, h.pos), p.z)
				h.yaw = cmd[2]
				h.moving = cmd[3]
		"atk":
			if h.alive and h.mount < 0 and h.attack_cd <= 0.0:
				h.attack_cd = Defs.SWORD_CD
				h.swing = Defs.SWING_DELAY
				h.swing_dir = _flat(cmd[1])
				h.yaw = atan2(-h.swing_dir.x, -h.swing_dir.z)
				# Добыча в дуге того же удара — кирка. Меч, когда рубить нечего.
				# Урон врагу считается в _sword_hit и от клипа не зависит.
				var chop: Dictionary = st.gather_target(h, h.swing_dir)
				h.act = "work" if not chop.is_empty() else "attack"
				HeroTechniques.begin_swing(h)
				h.act_seq += 1
				if h.act == "attack":
					_fx("combat_sound", h.pos, "sword_swing")
		"shoot":
			if h.alive and h.mount < 0 and h.shoot_cd <= 0.0:
				h.shoot_cd = h.shoot_interval()
				var dir := _flat(cmd[1])
				h.yaw = atan2(-dir.x, -dir.z)
				h.act = "shoot"
				h.act_seq += 1
				var s := _shot("arrow", h.pos)
				st.aim_crossbow(h, s, dir)
				s.dmg = (Defs.BOLT_DMG + (Defs.WILD_BOLT if h.relics.has("wolf_nock") else 0.0)) * _forge()
				if h.gear == "power":
					s.dmg *= 1.0 + Defs.SHOT_BONUS
				s.owner = id
				s.enchant = h.enchant
				_fx("shoot", s.pos)
		"dodge":
			if h.alive and h.mount < 0 and h.dodge_cd <= 0.0:
				h.dodge_cd = h.dodge_interval()
				h.dodge_left = Defs.DODGE_TIME
		"use":
			_use(h)
		"yard":
			if cmd.size() == 3 and cmd[1] is int and cmd[2] is Vector3:
				var offer := st.yard_offer(h, cmd[1], cmd[2])
				if offer.is_empty():
					return
				if offer.reason != "":
					_say(h.id, offer.reason)
				else:
					_use(h, offer)
		"weapon":
			if cmd.size() >= 2:
				_build_weapon(h, cmd[1], int(cmd[2]) if cmd.size() > 2 else -1)
		"upgrade":
			_upgrade(h)
		"forge_knives":
			_upgrade(h, true)
		"workshop":
			if cmd.size() == 2 and cmd[1] is String:
				_workshop(h, cmd[1])
		"storehouse_up":
			if cmd.size() == 1:
				var offer := st.storehouse_offer(h)
				if offer.ok and _pay(id, offer.cost):
					var store: GameState.Struct = offer.s
					store.tier = 2
					_struct_changed(store)
					_fx("built", store.pos, store.id)
		"depot":
			if cmd.size() == 2 and cmd[1] is Vector3:
				var offer := st.depot_offer(h, cmd[1])
				if offer.ok and _pay(id, offer.cost):
					_raise_depot(Depots.make(st.structs.size(), offer.pos))
				elif not offer.ok:
					_say(id, offer.reason)
		"castle_path":
			if cmd.size() == 2 and cmd[1] is String:
				_castle_path(h, cmd[1])
		"meal":
			if cmd.size() == 4 and cmd[1] is int and cmd[2] is String and cmd[3] is int and cmd[3] == st.day:
				var offer := st.meal_offer(h, cmd[1], cmd[2])
				if offer.ok and _pay(h.id, offer.cost):
					_emit(["meal", cmd[2]])
		"specialty":
			# Два игрока могли видеть одно и то же решение, даже если накопилось несколько.
			if cmd.size() == 4 and cmd[1] is int and cmd[2] is String and cmd[3] is int and cmd[3] == st.specialties.size():
				if st.specialty_offer(h, cmd[1], cmd[2]).ok:
					_emit(["specialty", cmd[2]])
		"bow_order":
			# Сторона задаётся явно. Два игрока, выбравшие одну стену, не отменяют приказ друг друга.
			if cmd.size() == 3 and cmd[1] is int and cmd[2] is int and cmd[2] == st.day:
				var side: int = cmd[1]
				if side != st.bow_side and side >= -1 and side < 4 and (side == -1 or st.can_order_bows()):
					_emit(["bow_order", side])
		"army_quota":
			if cmd.size() == 4 and cmd[1] is int and cmd[2] is String and cmd[3] is int:
				var ev := st.army_quota_event(h, cmd[1], cmd[2], cmd[3])
				if not ev.is_empty():
					_emit(ev)
		"forge_arms":
			if cmd.size() > 1:
				_forge_arms(h, String(cmd[1]))
		"repair":
			h.repair_until = st.time + 0.25
		"revive":
			h.revive_until = st.time + 0.25
		"fire":
			_fire(h, cmd[1])
		"horn":
			_horn(h, cmd)
		"crew":
			_crew(h)


func _clear_horn_vote() -> void:
	if st.horn_by != 0:
		_emit(["horn_vote", st.day, 0])


func _horn(h: GameState.Hero, cmd: Array) -> void:
	var offer := st.horn_offer(h.id)
	if offer.cmd.is_empty():
		return
	if require_horn_day or cmd.size() != 1:
		if cmd.size() != 3 or not cmd[1] is int or not cmd[2] is String or cmd != offer.cmd:
			return
		match cmd[2]:
			"offer":
				_emit(["horn_vote", st.day, h.id])
				return
			"cancel":
				_clear_horn_vote()
				return
	_emit(["phase", "day", st.day, Defs.HORN_BEFORE])
	_fx("horn", h.pos)


func _flat(v: Vector3) -> Vector3:
	var d := Vector3(v.x, 0, v.z)
	return d.normalized() if d.length() > 0.001 else Vector3(0, 0, -1)


func _ability_up(h: GameState.Hero, cmd: Array) -> void:
	if cmd.size() != 3 or not cmd[1] is int or not cmd[2] is int:
		return
	var slot: int = cmd[1]
	var offer := st.ability_offer(h, slot)
	if offer.is_empty() or not offer.ok or offer.level != cmd[2]:
		return
	h.ability_points -= int(offer.cost)
	h.ability_levels[slot - 1] += 1


func _mastery(h: GameState.Hero, cmd: Array) -> void:
	if cmd.size() != 3 or not cmd[1] is String or not cmd[2] is int:
		return
	var key: String = cmd[1]
	var offer := st.mastery_offer(h, key)
	if offer.is_empty() or not offer.ok or offer.rank != cmd[2]:
		return
	var before := h.max_hp
	h.mastery_points -= 1
	h.mastery[Defs.MASTERY[key].index] += 1
	if key == "health" and h.alive:
		h.hp += h.max_hp - before


func _hero_gear(h: GameState.Hero, cmd: Array) -> void:
	if cmd.size() != 2 or not cmd[1] is String:
		return
	var offer := st.hero_gear_offer(h, cmd[1])
	if not offer.is_empty() and offer.ok and _pay(h.id, offer.cost):
		h.gear = cmd[1]


func _forge() -> float:
	return Defs.FORGE_DMG_MUL if st.has_building("forge") else 1.0


## Множитель урона солдата от ветки кузницы. Герой, маги и расчёт — 1.
func _arms_mul(kind: String) -> float:
	var branch := ""
	if kind in Defs.SWORD_ROLES:
		branch = "sword"
	elif kind in ["archer", "longbow"]:
		branch = "bow"
	elif kind == "musketeer":
		branch = "musket"
	else:
		return 1.0
	var level := st.forge_arms_level(branch)
	return float(Defs.FORGE_ARMS_MUL[clampi(level, 0, Defs.FORGE_ARMS_MUL.size() - 1)])


## Перепроверяем открытое меню при каждой команде, в том числе второй за тот же тик.
func _castle_path(h: GameState.Hero, path: String) -> void:
	var offers: Dictionary = st.options_for(h).get("castle_paths", {})
	var offer: Dictionary = offers.get(path, {})
	if offer.is_empty():
		return
	if offer["blocked"] != "":
		_say(h.id, offer["blocked"])
		return
	if not _pay(h.id, offer["cost"]):
		return
	var site: GameState.Struct = offer["s"]
	if site.kind == "workshop":
		st.workshop_path = path
	else:
		st.barracks_path = path
	_emit(st.castle_paths_event())
	if path == "fortifications":
		# У руин остаётся ноль, у недостроенного кольца меняется и будущий предел.
		for s: GameState.Struct in st.structs:
			if s.camp < 0 and WALLISH.has(s.kind):
				s.max_hp = st.fortification_hp(s.max_hp)
				s.hp = st.fortification_hp(s.hp)
				_struct_changed(s)
	elif path == "artillery":
		for s: GameState.Struct in st.structs:
			if s.weapon != "" and s.cd > 0.0:
				s.cd *= Defs.ARTILLERY_CD
	_fx("built", site.pos + Vector3(0, site.top, 0), site.id)


func _workshop(h: GameState.Hero, key: String) -> void:
	var offers: Dictionary = st.options_for(h).get("workshop", {})
	if not offers.has(key):
		return
	var offer: Dictionary = offers[key]
	if offer.blocked != "" or not _pay(h.id, offer.cost):
		return
	_emit(["workshop", key])
	if key == "gates":
		# У кольца ворота существуют ещё до стройки. Сохраняем долю прочности, включая ноль.
		var mul := 1.0 + st.workshop_bonus(key)
		for s: GameState.Struct in st.structs:
			if s.camp < 0 and s.kind in ["gate", "cdoor", "rgate"]:
				s.max_hp *= mul
				s.hp *= mul
				_struct_changed(s)
	var site: GameState.Struct = offer.s
	_fx("built", site.pos + Vector3(0, site.top, 0), site.id)


## Покупка ступени ветки у кузницы. Правило и текст — GameState.forge_arms_offer.
func _forge_arms(h: GameState.Hero, branch: String) -> void:
	var offer: Dictionary = st.forge_arms_offer(h, branch)
	if offer.is_empty():
		return
	if bool(offer.get("max", false)):
		_say(h.id, String(offer["text"]))
		return
	var cost: Dictionary = offer["cost"]
	if not _pay(h.id, cost):
		return
	match branch:
		"sword":
			st.forge_sword = mini(st.forge_sword + 1, 2)
		"bow":
			st.forge_bow = mini(st.forge_bow + 1, 2)
		"musket":
			st.forge_musket = mini(st.forge_musket + 1, 2)
	_emit(st.forge_arms_event())
	var forge: GameState.Struct = offer["s"]
	_fx("built", forge.pos + Vector3(0, forge.top, 0), forge.id)


func _use(h: GameState.Hero, opt: Dictionary = {}) -> void:
	if opt.is_empty():
		opt = st.options_for(h).get("use", {})
	if opt.is_empty():
		return
	# У воронки строения нет: там вместо него позиция.
	var s: GameState.Struct = opt.get("s")
	match opt["what"]:
		"false_flag":
			FalseFlag.use(self, h)
		"burrow":
			if st.burrow_near(h) == int(opt.owner):
				Burrows.close(self, opt.owner)
		"powder":
			PowderWagon.take(self, h)
		"mount":
			s.user = h.id
			h.mount = s.id
			HeroTechniques.cancel(h)
			h.moving = false
			_struct_changed(s)
		"dismount":
			s.user = -1
			h.mount = -1
			var inward := Vector3(-signf(s.pos.x), 0, -signf(s.pos.z)) if s.kind == "tower" else Vector3(0, 0, -1)
			h.pos = _crew_foot(s) if s.kind in Defs.GUN_SITES else s.pos + inward.normalized() * Defs.DISMOUNT_DISTANCE
			h.pos.y = st.ground(h.pos.x, h.pos.z)
			h.mark = h.pos
			_struct_changed(s)
			events.append(["warp", h.id, h.pos])
		"build":
			var cost: Dictionary = opt["cost"]
			if s.kind == "griffin_nest":
				var offer := st.nest_offer(s)
				if offer.is_empty():
					return
				var pay: Dictionary = offer["cost"]
				cost = pay
			if _pay(h.id, cost):
				if s.kind in Defs.GUN_SITES:
					s = YardSites.platform(st.structs.size(), opt.pos, s.kind == "field_gun")
				elif s.kind == "watchtower":
					s.pos = opt["pos"]
				elif s.kind in YardSites.KINDS:
					var delta: Vector3 = (opt.pos - s.pos) / Defs.CELL
					s.yard_shift = roundi(delta.x) + roundi(delta.z) * Defs.GRID
				s.built = true
				# Нулевая прочность не становится стеной: иначе _dial закрывает клетку насовсем.
				s.blocks = s.breakable()
				s.hp = s.max_hp
				_dirty = true
				_struct_changed(s)
				if s.weapon == "yard_cannon" and st.breech == -1:
					_emit(["breech", s.id])
				if s.kind == "rwall":
					_open_ring_gate(s)
				_eject(s)
				_fx("built", s.pos, s.id)
		"moat", "moat_clear":
			if not _pay(h.id, opt["cost"]):
				return
			var closing := s.moat_fill >= Defs.RING_LOADS
			if opt["what"] == "moat":
				s.tier += 1
			else:
				s.moat_fill = 0
				_moat_work.erase(s.id)
			_struct_changed(s)
			if closing or opt["what"] == "moat":
				_settle_moat(s)
			_fx("built", s.pos, s.id)
		"depot":
			if _pay(h.id, opt["cost"], true):
				_raise_depot(s)
		"bridge":
			if _pay(h.id, opt["cost"], true):
				_restore_bridge(s)
		"heal":
			if _pay(h.id, opt["cost"]):
				var before := s.hp
				s.hp = minf(s.hp + Defs.SOUL_HEAL, s.max_hp)
				_struct_changed(s)
				_fx("heal", s.pos + Vector3(0, 2.5, 0), s.id)
				# Урон по камню молчит. Цифра только у лечения и только на самом камне.
				_float_heal("soul", s.hp - before, s.pos + Vector3(0, 2.5, 0))
		"gate":
			var cut := st.gate_cut_for(s)
			if not cut.is_empty() and _pay(h.id, opt["cost"]):
				_become_gate(s, cut)
		"hut":
			var names := st.hut_mode_names()
			var cur := s.mode
			if cur < 0 or cur >= names.size():
				cur = 0
			s.mode = (cur + 1) % names.size()
			_struct_changed(s)
		"barracks":
			var offer := st.barracks_upgrade(s)
			if not offer.is_empty() and _pay(h.id, offer["cost"]):
				s.tier += 1
				_struct_changed(s)
		"crater":
			var at: Vector3 = opt["pos"]
			_emit(["crater_order", at.x, at.z, true])
			_fx("shovel", Vector3(at.x, st.ground(at.x, at.z) + 0.5, at.z))
			_say(h.id, "Засыпьте воронку!")


## Первый struct создаёт склад сразу на обеих сторонах. У руин остаются номер и груз.
func _raise_depot(s: GameState.Struct) -> void:
	s.hp = s.max_hp
	_struct_changed(s)
	_dirty = true
	_eject()
	_fx("built", s.pos, s.id)


## Из мелкой воды можно выйти пешком. С обрыва снимаем сразу, в том числе
## при расчистке, когда под ногами исчезает проходимая полоса.
func _settle_moat(s: GameState.Struct) -> void:
	if s.tier == 3:
		_dirty = true
		_open_gen = -1
		_eject()
	for h: GameState.Hero in st.heroes.values():
		if h.alive and h.mount < 0 and st.moat_owner.get(WorldMap.cell_of(h.pos.x, h.pos.z)) == s:
			h.pos.y = st.ground(h.pos.x, h.pos.z)
			h.mark = h.pos
			events.append(["warp", h.id, h.pos])
	for u: GameState.Soldier in st.soldiers.values():
		if u.alive and not u.hidden and st.moat_owner.get(WorldMap.cell_of(u.pos.x, u.pos.z)) == s:
			u.pos.y = st.ground(u.pos.x, u.pos.z)
	var step := st.ring_out_step(st.ring_side(s))
	for e: GameState.Enemy in st.enemies.values():
		var cell := WorldMap.cell_of(e.pos.x, e.pos.z)
		if not e.alive or _flies(e) or st.moat_owner.get(cell) != s:
			continue
		if s.tier == 3:
			while st.moat_owner.get(cell) == s:
				cell += step
			e.pos = _open_spot(WorldMap.cell_center(cell))
		e.pos.y = st.ground(e.pos.x, e.pos.z)


## Строение стало преградой (построили, подняли из руин): героев и бойцов, оказавшихся
## внутри, ставим рядом снаружи. Бойца без выноса постройка съедала: он оставался
## в текстурах и не мог выйти. Положение бойца клиентам уносит снимок, события не надо.
func _eject(raised: GameState.Struct = null) -> void:
	var yard := raised != null and raised.kind in YardSites.KINDS
	for h: GameState.Hero in st.heroes.values():
		if not h.alive or h.mount >= 0 or st.hero_fits(h.pos.x, h.pos.z) or st.on_wall_walk(h.pos):
			continue
		var spot := _eject_spot(h.pos, yard and st.yards.in_yard(h.pos))
		if spot.y < -100.0:
			continue
		h.pos = spot
		h.mark = h.pos
		events.append(["warp", h.id, h.pos])
	for u: GameState.Soldier in st.soldiers.values():
		# Новая площадка могла занять и место ушедшего на пост бойца.
		if yard and u.alive and u.home >= 0 and u.kind != "griffin" and st.struct_gap(u.slot, raised) <= Defs.HERO_RADIUS:
			u.slot = _stand_at(st.structs[u.home], u.slot_i, _yard_squad(u))
		if not u.alive or u.hidden or u.web_left > 0.0 or st.hero_fits(u.pos.x, u.pos.z):
			continue
		# Площадка башни — клетка самой башни. Вынос принял бы её за плен и посадил расчёт на землю.
		if st.on_platform(u) or u.ladder >= 0 or (_shoots(u) and _feet_up(u) and _masonry_under(u.pos) != null):
			continue
		var spot := _eject_spot(u.pos, yard and st.yards.in_yard(u.pos))
		if spot.y < -100.0:
			continue
		u.pos = spot


## Ближайшая по расширяющимся кольцам точка, куда герой помещается. Нет такой — y = -999.
func _eject_spot(at: Vector3, yard := false) -> Vector3:
	for ring in range(1, 25):
		var r := ring * 0.4
		for k in 16:
			var a := TAU * k / 16.0
			var x := at.x + cos(a) * r
			var z := at.z + sin(a) * r
			if (not yard or st.yards.in_yard(Vector3(x, 0, z))) and st.hero_fits(x, z):
				return Vector3(x, st.ground(x, z), z)
	return Vector3(0.0, -999.0, 0.0)


func _build_weapon(h: GameState.Hero, kind: String, tower_id: int) -> void:
	var s: GameState.Struct = st.options_for(h).get("weapons")
	if s == null or (tower_id != -1 and tower_id != s.id) or not Defs.WEAPONS.has(kind):
		return
	var reason := st.weapon_blocked(kind)
	if reason != "":
		_say(h.id, reason)
		return
	if _pay(h.id, Defs.WEAPONS[kind]["cost"]):
		s.weapon = kind
		_struct_changed(s)
		_fx("built", s.pos + Vector3(0, s.top, 0), s.id)


func _upgrade(h: GameState.Hero, knives_only: bool = false) -> void:
	var offer := st.forge_knives_offer(h) if knives_only else st.upgrade_offer(h)
	if offer.is_empty():
		return
	var s: GameState.Struct = offer["s"]
	var cost: Dictionary = offer["cost"]
	if String(offer["what"]) == "wall":
		if not st.has_building("forge"):
			_say(h.id, "Для второго яруса нужна кузница")
			return
		if _pay(h.id, cost):
			var limit := st.fortification_hp(Defs.WALL2_HP)
			s.hp += limit - s.max_hp
			s.max_hp = limit
			s.tier = 2
			_dirty = true
			_struct_changed(s)
			_fx("built", s.pos, s.id)
		return
	if _pay(h.id, cost):
		if String(offer["what"]) == "forester":
			s.tier = 4
			_struct_changed(s)
			_fx("built", s.pos, s.id)
			return
		if String(offer["what"]) == "hut2":
			s.tier = 3
			_struct_changed(s)
			_fx("built", s.pos, s.id)
			return
		s.tier = 2
		_struct_changed(s)
		_fx("built", s.pos, s.id)
		if String(offer["what"]) == "forge":
			_raise_worker_hp()
		elif String(offer["what"]) == "hut":
			# Участок вырос в apply: пути и герой внутри новой клетки должны это увидеть.
			_dirty = true
			_eject(s)


func _repair_rate(s: GameState.Struct) -> float:
	var bonus := st.workshop_bonus("repair")
	if s.kind in WALLISH:
		bonus += st.workshop_bonus("masonry")
	return Defs.REPAIR_RATE * (1.0 + bonus)


## Если слабый участок снова требует полного усилия для штурма, меняется и путь
## соседних колонн. На каждом шаге обычной починки пересчитывать поле не нужно.
func _mend_hp(s: GameState.Struct, amount: float) -> void:
	var before := _penalty(s)
	s.hp = minf(s.hp + amount, s.max_hp)
	if s.kind != "farm" and _penalty(s) != before:
		_dirty = true


func _repair(h: GameState.Hero, dt: float) -> void:
	var s: GameState.Struct = st.options_for(h).get("repair")
	if s == null:
		return
	# Обычная починка списывает дерево после первых 30 ед. прочности.
	# У поля даже 1 ед. уже вернула бы урожай, поэтому руины оплачиваются целиком.
	if s.kind == "farm" and not s.alive():
		if _pay(h.id, Defs.FARM_RESTORE, true):
			s.hp = s.max_hp
			h.working = true
			_struct_changed(s)
			_fx("repair", s.pos, s.id)
		return
	var res: String = Defs.STRUCT[s.kind]["repair"]
	var amount := minf(_repair_rate(s) * dt, s.max_hp - s.hp)
	h.repair_acc += amount / Defs.REPAIR_PER_RES
	if h.repair_acc >= 1.0:
		if int(st.stock[res]) < 1:
			h.repair_acc = 1.0
			_say(h.id, "Для починки не хватает: " + st.shortage_text({res: 1}, h))
			return
		h.repair_acc -= 1.0
		var stock: Dictionary = st.stock.duplicate()
		stock[res] = int(stock[res]) - 1
		_emit(["stock", stock])
	var was_down := s.hp <= 0.0
	_mend_hp(s, amount)
	h.working = true
	if was_down:
		_dirty = true
		_eject(s)
	# Починка гасит сразу: герой уже тратит дерево, отдельного ведра на огонь нет.
	var doused := s.burn > 0.0
	if doused:
		s.burn = 0.0
	if was_down or doused or s.hp >= s.max_hp or absf(s.hp - float(_sent_hp.get(s.id, -999.0))) > s.max_hp * 0.04:
		_struct_changed(s)
		_fx("repair", s.pos + Vector3(0, 1.5, 0), s.id)


func _fire(h: GameState.Hero, target: Vector3) -> void:
	if h.mount < 0 or not h.alive:
		return
	_loose_weapon(st.structs[h.mount], target, h.id, 1.0)


## Общий выстрел орудия: и герой, и расчёт. owner −1 — не герой, «задел своих» ему не сказать.
func _loose_weapon(s: GameState.Struct, target: Vector3, owner: int, cd_mul: float, soldier_id: int = -1, crew_mark: Array = []) -> void:
	if s.weapon == "" or s.cd > 0.0 or s.hot_until > st.time or (s.kind in Defs.GUN_SITES and (not s.alive() or not target.is_finite())):
		return
	var w: Dictionary = Defs.WEAPONS[s.weapon]
	target = st.weapon_target(s, target)
	var origin := Vector3(s.pos.x, s.top + 1.5, s.pos.z)
	var flat := Vector3(target.x - origin.x, 0, target.z - origin.z)
	var dist := flat.length()
	if dist < 0.5:
		return
	var dir := flat / dist
	s.cd = st.weapon_reload(s.weapon) * cd_mul
	var fire := ["fire", s.id, dir]
	if s.weapon in Defs.CANNONS:
		fire[2] = CopperBreech.fire(self, s, target, owner, soldier_id, crew_mark)
	elif s.weapon == "ballista":
		var shot := _shot("bolt", origin + dir * 1.6)
		var aim := target + Vector3.UP * 0.9
		if Defs.shot_air("bolt"):
			# У расчёта цель выбрана до разброса. Повторный поиск мог бы подменить её другой.
			if crew_mark.is_empty():
				aim.y = _manual_bolt_y(origin, target)
			elif crew_mark.size() > 1:
				aim.y = crew_mark[1]
		shot.dir = (aim - shot.pos).normalized()
		shot.speed = float(w["speed"])
		# Дальность отсчитывается от центра башни по земле, болт стартует впереди и выше.
		var span := Vector2(shot.dir.x, shot.dir.z).length()
		var travel := (st.weapon_range(s.weapon) - _xz(origin, shot.pos)) / maxf(span, 0.001)
		shot.dur = minf((aim - shot.pos).length() + 7.0, travel) / shot.speed
		shot.dmg = st.weapon_damage(s.weapon)
		shot.pierce = int(w["pierce"])
		shot.owner = owner
		shot.soldier_id = soldier_id
		shot.launch = s.id
	else:
		var shot := _shot("boulder", origin + Vector3(0, 0.8, 0))
		shot.from = shot.pos
		shot.to = target
		shot.dur = 1.0 + dist / 45.0
		shot.arc = 5.0 + dist * 0.13
		shot.dmg = st.weapon_damage(s.weapon)
		shot.radius = float(w["radius"])
		shot.owner = owner
		shot.soldier_id = soldier_id
		# Точка больше не изменится. Посылаем её один раз, только для валуна героя.
		if owner >= 0:
			fire.append_array([owner, shot.id, shot.to])
	events.append(fire)


func _crew(h: GameState.Hero) -> void:
	var opt: Dictionary = st.options_for(h).get("crew", {})
	if opt.is_empty():
		return
	var what := String(opt.get("what", ""))
	var s: GameState.Struct = opt["s"]
	if what == "assign":
		_assign_post(s)
	elif what == "recall" or what == "wait":
		_recall_post(s)


func _assign_post(tower: GameState.Struct) -> void:
	_prepare_bands()
	# Второй игрок может дать приказ в том же тике, в котором освободился боец.
	_fill_bow_posts()
	if tower.post <= 0:
		tower.post = _post_seq
		_post_seq += 1
	var man: GameState.Soldier = null
	if tower.kind == "watchtower":
		man = _free_watcher(tower.pos)
		if man == null:
			tower.crew = -1
			# Пустой пост ждёт того, кого ещё можно вырастить.
			if st.has_building("barracks_bow"):
				tower.post_kind = "archer"
			elif st.has_building("mage_tower"):
				tower.post_kind = "mage"
			else:
				tower.post_kind = "archer"
			_struct_changed(tower)
			return
	elif tower.kind == "mage_tower":
		# Шпиль берёт только мага. Мечник, лучник и мушкетёр остаются внизу.
		man = _free_crew_kind(tower.pos, "mage")
		if man == null:
			tower.crew = -1
			tower.post_kind = "mage"
			_struct_changed(tower)
			return
	else:
		man = _free_crew_kind(tower.pos, "archer")
		if man == null:
			tower.crew = -1
			tower.post_kind = "archer"
			_struct_changed(tower)
			return
	_bind_crew(tower, man)


func _bind_crew(tower: GameState.Struct, u: GameState.Soldier) -> void:
	if u.crew >= 0 and u.crew != tower.id and u.crew < st.structs.size():
		var old := st.structs[u.crew]
		if old.crew == u.id:
			old.crew = -1
			_struct_changed(old)
	HeroMagic.release(self, u)
	u.crew = tower.id
	tower.crew = u.id
	tower.post_kind = u.kind
	_struct_changed(tower)


func _recall_post(tower: GameState.Struct) -> void:
	var man := st.crew_man(tower)
	tower.post = 0
	tower.crew = -1
	tower.post_kind = ""
	_struct_changed(tower)
	if man == null:
		return
	man.crew = -1
	man.attack_t = -1.0
	man.hit_done = false
	if man.pos.y > 2.0:
		man.pos = _crew_foot(tower)


## Свободный лучник или маг у казармы/башни. Сначала лучник — их больше и дозор привычнее.
func _free_watcher(near: Vector3) -> GameState.Soldier:
	var archer := _free_crew_kind(near, "archer")
	if archer != null:
		return archer
	return _free_crew_kind(near, "mage")


## После отзыва с вышки отряд уже дома, но сам дозорный ещё идёт через ворота.
## Путь к орудию начинается во дворе, снаружи он не сделает ни шага.
func _can_serve(u: GameState.Soldier) -> bool:
	if u.web_left > 0.0 or not u.alive or u.crew >= 0:
		return false
	if u.ladder >= 0 or (_shoots(u) and (not st.inside_walls(u.pos) or _feet_up(u))):
		return false
	var band: Band = _bands.get(u.squad)
	return band == null or band.mode == "yard"


## Отряды уже разобраны перед приказом, выпуском или общим шагом солдат.
func _free_crew_kind(near: Vector3, kind: String) -> GameState.Soldier:
	var best: GameState.Soldier = null
	var best_d := 1.0e9
	for u: GameState.Soldier in st.soldiers.values():
		if u.kind != kind or not _can_serve(u):
			continue
		var dist := _xz(u.pos, near)
		if dist < best_d:
			best_d = dist
			best = u
	return best


## Пустой пост, который ждёт именно этот вид. Орудие — только лучник; вышка — post_kind; шпиль — маг.
func _waiting_post_for(kind: String) -> GameState.Struct:
	var best: GameState.Struct = null
	for s: GameState.Struct in st.structs:
		if s.post <= 0 or not s.alive() or st.crew_man(s) != null:
			continue
		var want := s.post_kind
		if want == "":
			want = "archer"
		if s.weapon != "":
			if kind != "archer" or want != "archer":
				continue
		elif s.kind == "watchtower" and s.built:
			if kind != want:
				continue
		elif s.kind == "mage_tower" and s.built and s.tier >= 2:
			if kind != "mage" or want != "mage":
				continue
		else:
			continue
		if best == null or s.post < best.post:
			best = s
	return best


func _fill_bow_posts() -> void:
	while _first_bow_post != null:
		var man := _free_crew_kind(_first_bow_post.pos, "archer")
		if man == null:
			return
		_bind_crew(_first_bow_post, man)


func _release_crew(u: GameState.Soldier) -> void:
	if u.crew < 0 or u.crew >= st.structs.size():
		u.crew = -1
		return
	var tower := st.structs[u.crew]
	u.crew = -1
	if tower.crew == u.id:
		tower.crew = -1
		# post_kind уже записан при назначении — казарма/башня магов шлёт того же вида.
		_struct_changed(tower)


## Башня пала: живой расчёт спускается и снова в отряде. Пост за башней остаётся.
func _drop_crew(tower: GameState.Struct) -> void:
	var man := st.crew_man(tower)
	if tower.crew >= 0:
		tower.crew = -1
		_struct_changed(tower)
	if man == null:
		return
	man.crew = -1
	man.attack_t = -1.0
	man.hit_done = false
	man.target = -1
	if man.pos.y > 2.0:
		man.pos = _crew_foot(tower)


# ---------- шаг ----------

func tick(dt: float) -> void:
	if st.over != "":
		return
	# Обзор спрашивают расчёты и лучники. Список собирается один раз за тик, и только если его спросили.
	st.sight_open()
	st.time += dt
	_tick_phase(dt)
	_tick_planting(dt)
	_tick_food(dt)
	_tick_heroes(dt)
	_tick_spawns(dt)
	if not st.decoy.is_empty():
		Decoy.tick(self)
	if not st.burrows.is_empty():
		Burrows.tick(self)
	_field_wait -= dt
	_wood_wait -= dt
	# Поле врагов и путь отряда — оба тяжёлые. За тик гоняем не больше одного,
	# и само поле режем по числу клеток: на любой машине оно готово на том же тике.
	# Когда ждут оба поля (врагов и лучников), тики чередуются: иначе в бою
	# поле врагов пересобирается чаще и лучники ждут вечно.
	_heavy = false
	# Пути своих — свой предел: не больше одного обхода за тик симуляции.
	# Сброшенный флаг не мешает проверкам: они зовут шаги напрямую и время двигают сами.
	_friend_dial_at = -1.0
	_tick_fields = 0
	var due := _field_job != 0 or (_dirty and _field_wait <= 0.0)
	if _nodes_dirty and st.time >= _nodes_ready:
		due = true
	if due and (_wood_job == 0 or not _wood_turn):
		var t_field := Time.get_ticks_usec()
		var lag := _field_lag_msec
		_field_lag_msec = 0
		if lag > 0:
			OS.delay_msec(lag)
		if _field_job == 0:
			_field_start()
		_field_slice(Defs.FIELD_CELLS)
		_tick_fields = Time.get_ticks_usec() - t_field
		_heavy = true
		_wood_turn = true
	else:
		_field_lag_msec = 0
	# Поле огненных лучников — тот же лимит: один тяжёлый пересчёт за тик.
	if _wood_job != 0 and not _heavy:
		var t_wood := Time.get_ticks_usec()
		_wood_slice(Defs.WOOD_CELLS)
		_us_wood = maxi(_us_wood, Time.get_ticks_usec() - t_wood)
		_heavy = true
		_wood_turn = false
	_hash.clear()
	var lanes := Defs.BASES.size()
	_wave_lane_n.resize(lanes)
	_wave_lane_n.fill(0)
	_wave_mates.clear()
	for _li in lanes:
		_wave_mates.append({})
	for e: GameState.Enemy in st.enemies.values():
		if e.alive and e.watch_id < 0:
			var cell := WorldMap.cell_of(e.pos.x, e.pos.z)
			if not _hash.has(cell):
				_hash[cell] = []
			_hash[cell].append(e)
			var wd: Dictionary = Defs.ENEMIES[e.kind]
			# Lane во дворе не ставим: иначе ближайшие ворота врут, как в _dir_weights.
			if e.camp < 0 and _wave_foot(wd) and not st.inside_walls(e.pos):
				if e.lane < 0:
					e.lane = _lane_of(e.pos)
				if e.lane >= 0 and e.lane < lanes:
					_wave_lane_n[e.lane] = _wave_lane_n[e.lane] + 1
					var wcost: int = _field[cell] if cell >= 0 and cell < _field.size() else INF
					if wcost < INF:
						_wave_pace_add(e, wcost)
	_tick_pitch(dt)
	for e: GameState.Enemy in st.enemies.values():
		_tick_enemy(e, dt)
	for item in _born:
		var born: Array = item
		var at: Vector3 = born[1]
		var fresh := spawn_enemy(String(born[0]), at)
		if born.size() >= 3 and bool(born[2]):
			fresh.risen = true
			fresh.bulk = born.size() >= 4 and bool(born[3])
			fresh.cd = 0.2
			# Вид по этому событию играет вылезание из земли. Сам кадр здесь не рисуем.
			events.append(["rise", fresh.id, fresh.pos, fresh.kind])
			match fresh.kind:
				"skeleton", "skel_archer", "zombie", "lich", "cursed_swordsman", "cursed_archer":
					_fx("combat_rise", fresh.pos, fresh.kind)
	_born.clear()
	for item in _eat:
		var rec: Dictionary = item
		var gone_id := int(rec["id"])
		if bool(rec["foe"]):
			var dead: GameState.Enemy = st.enemies.get(gone_id)
			if dead != null:
				_forget_enemy(dead)
		else:
			_yard_paths.erase(gone_id)
			_wpath.erase(gone_id)
			st.soldiers.erase(gone_id)
	_eat.clear()
	_tick_soldiers(dt)
	_tick_shots(dt)
	_tick_burn(dt)
	if st.mason.get("step") == 2:
		MasonQuest.tick(self)
	if not st.wild.is_empty():
		WildQuests.tick(self)
	if not st.trophy.is_empty() and not st.cannon_unlocked:
		CannonTrophy.tick(self)
	if not st.powder.is_empty():
		PowderWagon.tick(self)
	if not _bell_steps.is_empty():
		LostBell.tick(self)
	FalseFlag.tick(self)
	_tick_bridges(dt)
	if not st.wild_sites.is_empty() and (st._wild_checked != map.deep_revision or not _wild_search.is_empty()):
		WildSites.refresh(self)
	if not st.escort.is_empty():
		_escort.tick(self, dt)
	_sync_castle_torches()
	for s in st.structs:
		if s.cd > 0.0:
			s.cd = maxf(s.cd - dt, 0.0)
	var explored := st.depots.explore(st)
	if not explored.is_empty():
		_emit(["depot_known", explored])
	if st.phase == "day":
		_tick_reinforcements()
		_camp_training.observe(self)
	st.sight_close()


## Еда поступает сразу на общий склад. У рога и рассвета нет своего урожая.
func _tick_food(dt: float) -> void:
	_food_time += dt
	var harvests := floori((_food_time + 0.000001) / Defs.FOOD_EVERY)
	if harvests == 0:
		return
	_food_time -= harvests * Defs.FOOD_EVERY
	var stock := st.stock.duplicate()
	stock["food"] = int(stock.get("food", 0)) + harvests * st.food_yield()
	_emit(["stock", stock])


## Отсчитываем порции от заката, чтобы пополнение попадало в общий ритм гарнизона.
func _tick_soup(dt: float) -> void:
	var start := st.night_time + 0.000001
	var portions := floori((start + dt) / Defs.SOUP_EVERY) - floori(start / Defs.SOUP_EVERY)
	if portions == 0:
		return
	for u: GameState.Soldier in st.soldiers.values():
		if not u.alive or u.kind == "worker" or u.hp >= u.max_hp:
			continue
		var before := u.hp
		u.hp = minf(u.hp + u.max_hp * Defs.SOUP_HEAL * portions, u.max_hp)
		_float_heal(_num_key("u", u.id), u.hp - before, u.pos + Vector3(0, 1.1, 0))


func _tick_phase(dt: float) -> void:
	if st.phase == "day":
		st.phase_left -= dt
		if st.horn_by != 0 and not st.can_horn():
			_clear_horn_vote()
		_camp_raise(dt)
		_scout_report_tick()
		_check_bell()
		if st.phase_left <= 0.0:
			_start_night()
		return
	if st.meal == "soup":
		_tick_soup(dt)
	st.night_time += dt
	var alive := 0
	for e: GameState.Enemy in st.enemies.values():
		if e.alive and e.camp < 0:
			alive += 1
	st.wave_left = alive + _buried.size() + _queue.size()
	# Предел ночи: волна не добита за NIGHT_MAX — остаток уходит на базу и вернётся
	# в следующую ночь. Иначе застрявший одиночка (стрелок у стены, некромант без
	# строя) держит рассвет бесконечно.
	var over := st.wave_left > 0 and st.night_time >= Defs.NIGHT_MAX
	if over:
		_wave_retreat()
	if (st.wave_left == 0 and st.night_time >= Defs.NIGHT_MIN) or over:
		# Стаж и обед завершаются до финала. Ожидание решения не повторяет их.
		for u: GameState.Soldier in st.soldiers.values():
			if u.at_dusk and u.alive:
				u.nights += 1
			u.at_dusk = false
		if st.meal != "":
			_emit(["meal", ""])
		Burrows.clear(self)
		FireOath.dawn(self)
		if st.day == Defs.NIGHTS:
			_emit(["over", "victory"])
			return
		_dawn()


## Это действие ведущего с экрана победы. В command от напарника его нет.
func continue_siege() -> bool:
	if st.over != "victory" or st.day != Defs.NIGHTS or not st.is_night():
		return false
	_emit(["continue_siege"])
	_dawn()
	return true


func _dawn() -> void:
	PowderWagon.reset(self, true)
	if not st.decoy.is_empty() and st.decoy.mode != "ready":
		_emit(["decoy", {}, false])
	_flag_quota = 0
	if st.false_flag.stage == "planted":
		FalseFlag.change(self, "done")
	_douse_castle_torches()
	_emit(["night_report", _tally.finish(st)])
	_emit(["phase", "day", st.day + 1, Defs.DAY_LEN])
	if _breech_pending:
		_breech_pending = false
		CopperBreech.recover(self)
	_scout_done = false
	_post_report = false
	_haul_fill_all()
	_camp_build_all()
	_planted_today = 0
	_grow_saplings()
	# Новые деревья и воронки могли занять подготовленные опушки.
	var bushes := PackedVector3Array()
	for p in map.berry_sites(st.day):
		if st.hero_fits(p.x, p.z):
			bushes.append(p)
	_emit(["berries", bushes])
	for h: GameState.Hero in st.heroes.values():
		if h.alive:
			h.hp = h.max_hp
	LostBell.dawn(self)
	_fx("dawn", Vector3.ZERO)


## Под вечер, один раз за день: доклад дозора. Без rng — иначе сдвинется набор ночи.
func _scout_report_tick() -> void:
	if _scout_done or st.phase_left > Defs.SCOUT_REPORT:
		return
	_scout_done = true
	var rep: Dictionary = scout_report()
	_post_report = not rep["dirs"].is_empty()
	# Как say/fx: в состояние не кладём, клиент читает событие.
	events.append(["scout", rep["faction"], rep["dirs"], rep["omen"], rep["title"], rep["sub"]])


## Видеть участок раньше недостаточно: вне обзора там могла закончиться стройка.
## Исключение — руины готового дома, которые лагерь чинит только на рассвете.
func _observe_workshops(dirs: Array) -> Dictionary:
	var post := _post_report and _watch_scout_alive()
	var seen := {}
	for site in st.camp_workshops:
		if site.camp not in dirs:
			continue
		if post or st.sight_at(site.pos.x, site.pos.z, 0.0):
			seen[site.id] = ("up" if site.alive() else "ruin") if site.built else "empty"
		elif _intel_day == st.day and _camp_intel.has(site.id):
			seen[site.id] = "ruin" if _camp_intel[site.id] == "ruin" else "stale"
	return seen


func _tick_reinforcements() -> void:
	var plan := Defs.wave_plan(st.day)
	var dirs := _night_bases(plan["faction"])
	var seen := _observe_workshops(dirs)
	if seen.is_empty() or (_intel_day == st.day and _camp_intel == seen and _draft_players == players):
		return
	_intel_day = st.day
	_camp_intel = seen
	_prepare_wave(plan, dirs)
	_emit(["reinforcements", st.day, "day", st.camp_report(dirs, _draft.size() + _draft.count("centipede") * Defs.BURROW_PACK, seen, false)])


## Живой дозорный на дозорной вышке (не расчёт на башне с орудием).
func _watch_scout_alive() -> bool:
	for u: GameState.Soldier in st.soldiers.values():
		if not st.on_post(u):
			continue
		var tower: GameState.Struct = st.structs[u.crew]
		if tower.kind == "watchtower" and tower.weapon == "":
			return true
	return false


## Примета: ключ из sure плана, иначе вид с наибольшим весом в mix. Без rng.
func _scout_omen(plan: Dictionary) -> String:
	var sure: Dictionary = plan.get("sure", {})
	if not sure.is_empty():
		for kind in sure:
			return String(kind)
	var mix: Dictionary = plan["mix"]
	var best := ""
	var best_w := -1.0
	for kind in mix:
		var w := float(mix[kind])
		if w > best_w:
			best_w = w
			best = String(kind)
	return best


## Доклад дозора: стороны/фракция/примета и текст знамени. Одна функция — и событие, и подсказка.
func scout_report() -> Dictionary:
	var plan := Defs.wave_plan(st.day)
	var faction := String(plan["faction"])
	var dirs: Array = []
	var omen := ""
	if _watch_scout_alive():
		# Те же стороны, что уйдут в wave: план и _night_bases, без набора отряда.
		dirs = _main_dirs(_night_bases(faction))
		omen = _scout_omen(plan)
	var fac_name := String(Defs.FACTION_NAME.get(faction, faction))
	var title := "Доклад дозора"
	var sub := fac_name
	if dirs.is_empty():
		title = "Закат"
		sub = "К ночи: %s." % fac_name
	else:
		var names: Array[String] = []
		for d in dirs:
			names.append(Defs.SPAWN_NAME[int(d)])
		sub = "%s. Враг идёт %s." % [fac_name, " и ".join(names)]
		if omen != "" and Defs.ENEMIES.has(omen):
			sub += " Примета: %s." % String(Defs.ENEMIES[omen]["name"]).to_lower()
	if st.day > Defs.NIGHTS:
		sub += "\n" + Defs.rank_note(Defs.wave_rank(st.day))
	return {"faction": faction, "dirs": dirs, "omen": omen, "title": title, "sub": sub}


## Один раз за день, когда остаток дня впервые не выше BELL_BEFORE.
## Рог, сдёрнувший phase_left сразу к 6, тоже даёт ровно один звон: порог перепрыгнут.
func _check_bell() -> void:
	if st.phase != "day" or _bell_day == st.day:
		return
	if st.phase_left > Defs.BELL_BEFORE:
		return
	_bell_day = st.day
	_fx("bell", Vector3.ZERO)


## Предел ночи: живые штурмовики разворачиваются к своим базам, не вышедшие из
## очереди возвращаются сразу. Кто добежал до ворот — запоминается в _retreated.
func _wave_retreat() -> void:
	Burrows.clear(self)
	_field_out_build()
	for e: GameState.Enemy in st.enemies.values():
		if not e.alive or e.camp >= 0:
			continue
		if e.egg_time > 0.0:
			# На рассвете огонь гаснет. Возвращаться на базу некому.
			_forget_enemy(e)
			continue
		e.retreat = true
		e.attack_t = -1.0
		e.target_hero = -1
		e.target_soldier = -1
		e.target_struct = -1
		e.moving = true
	for item in _queue:
		_retreated.append(String(item["kind"]))
	_queue.clear()


## Лесник куплен и жив, и хотя бы один его работяга ещё жив.
func _forester_hut() -> GameState.Struct:
	for s in st.structs:
		if s.kind == "hut" and s.tier >= 4 and s.built and s.alive():
			return s
	return null


func _forester_awake() -> bool:
	var hut := _forester_hut()
	if hut == null:
		return false
	for u: GameState.Soldier in st.soldiers.values():
		if u.alive and u.kind == "worker" and u.depot_id < 0 and u.home == hut.id:
			return true
	return false


## Днём, не чаще двух раз. Ночью таймер не тикает: иначе рассвет разом высадил бы пачку.
func _tick_planting(dt: float) -> void:
	if st.phase != "day" or not _forester_awake():
		return
	_plant_wait -= dt
	if _plant_wait > 0.0:
		return
	_plant_wait = Defs.PLANT_EVERY
	if _planted_today >= Defs.PLANT_CAP:
		return
	if _plant_one():
		_planted_today += 1


## Посадили днём D — дерево к утру дня D+1, после одной ночи. В ночь посадки ещё саженец.
func _grow_saplings() -> void:
	var hits := int(Defs.NODES["tree"]["hits"])
	for n in st.nodes:
		if n.kind != "sapling" or n.due > st.day:
			continue
		_emit(["sprout", n.id, n.model, n.pos.x, n.pos.z, n.yaw, Defs.PLANTED_SCALE, hits, "tree", 0])


func _plant_one() -> bool:
	var spots := _plant_spots()
	if spots.is_empty():
		return false
	var cell: int = spots[rng.randi() % spots.size()]
	var at := WorldMap.cell_center(cell)
	var models: Array = Defs.PLANT_MODELS
	var model := String(models[rng.randi() % models.size()])
	var yaw := rng.randf() * TAU
	# due = день посадки + 1: к утру после одной ночи.
	_emit(["sprout", st.nodes.size(), model, at.x, at.z, yaw, Defs.SAPLING_SCALE, 1, "sapling", st.day + 1])
	return true


func _plant_spots() -> Array[int]:
	var near: Array[Vector2] = []
	var reach := Defs.PLANT_FAR + Defs.PLANT_GAP
	for n in st.nodes:
		if n.left <= 0:
			continue
		if maxf(absf(n.pos.x), absf(n.pos.z)) > reach:
			continue
		near.append(Vector2(n.pos.x, n.pos.z))
	var spots: Array[int] = []
	var g := Defs.GRID
	var x0 := clampi(int(floor((-Defs.PLANT_FAR + Defs.HALF) / Defs.CELL)), 0, g - 1)
	var x1 := clampi(int(ceil((Defs.PLANT_FAR + Defs.HALF) / Defs.CELL)), 0, g - 1)
	for cz in range(x0, x1 + 1):
		for cx in range(x0, x1 + 1):
			var cell := cz * g + cx
			if _plant_free(cell, near):
				spots.append(cell)
	return spots


## Снаружи у стен, на открытой земле. Не двор, не ворота, не дорога, не чужой участок.
func _plant_free(cell: int, near: Array[Vector2]) -> bool:
	var p := WorldMap.cell_center(cell)
	var x := p.x
	var z := p.z
	var out := maxf(absf(x), absf(z))
	if out < Defs.PLANT_NEAR or out > Defs.PLANT_FAR:
		return false
	if st.inside_walls(p):
		return false
	# Створ северных и южных ворот, шире самой дороги: плечи выхода тоже не сажаем.
	if absf(x) < Defs.PLANT_GATE and absf(z) > Defs.WALL - 2.0:
		return false
	if st.map.cells[cell] != WorldMap.OPEN:
		return false
	if st.block[cell] != 0:
		return false
	if WorldMap.road_mask(x, z) > 0.05:
		return false
	# Поля не занимают block, но лесник оставляет свободным и проход у края.
	for field in st.farms:
		if st.farm_gap(field, p) <= Defs.CELL:
			return false
	var at := Vector2(x, z)
	for spot in near:
		if at.distance_to(spot) < Defs.PLANT_GAP:
			return false
	return true


## Ночь одной фракции — её база. Ночь всех сил — все четыре, по кругу состава.
func _night_bases(faction: String) -> Array:
	var every: Array = []
	var own: Array = []
	for i in Defs.BASES.size():
		var base: Dictionary = Defs.BASES[i]
		every.append(i)
		if String(base["faction"]) == faction:
			own.append(i)
	if faction == "all" or own.is_empty():
		return every
	return own


## Сторона отряда — ворота базы, не старая точка входа.
func _base_gate(dir_i: int) -> Vector3:
	if dir_i < 0 or dir_i >= Defs.BASES.size():
		return Vector3.ZERO
	var base: Dictionary = Defs.BASES[dir_i]
	return base["gate"]


## В составе ночи ещё есть враг, который помещается в остаток.
func _mix_fits(mix: Dictionary, budget: float) -> bool:
	for kind in mix:
		if float(Defs.ENEMIES[kind]["cost"]) <= budget:
			return true
	return false


## Вставляем группы между выходами основной колонны. Не сдвигаем её расписание
## и не отбираем места у сил, которые лагерь заработал постройками.
func _queue_light_groups(dirs: Array) -> void:
	var groups: Array = Defs.LIGHT_GROUPS.get(st.day, [])
	if groups.is_empty():
		return
	for group: Array in groups:
		var kind := String(group[1])
		var count := int(group[2] if players == 1 else group[3])
		if _queue.size() + count > Defs.WAVE_CAP:
			break
		for lane: int in dirs:
			if Defs.BASES[lane]["faction"] != Defs.ENEMIES[kind]["faction"]:
				continue
			var gate := _base_gate(lane)
			var side := Vector3.UP.cross(gate).normalized()
			for i in count:
				var pos := gate + side * ((i - (count - 1) * 0.5) * Defs.WAVE_SEP)
				_queue.append({"t": group[0], "kind": kind, "pos": pos, "lane": lane})
			break
	_queue.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["t"]) < float(b["t"]))


## Расписание одно и при прямом запуске поздней ночи, и после долгой партии.
## Набор бойцов и карта не должны зависеть от бросков для дозора.
func _plan_flanks() -> void:
	var saved := rng.state
	var night := Defs.FLANK_FIRST
	while night <= Defs.NIGHTS:
		_pick_flank(night)
		night += rng.randi_range(Defs.FLANK_GAP_MIN, Defs.FLANK_GAP_MAX)
	# На стыке кругов нельзя получить два обхода подряд. Первый берём по
	# расписанию, затем интервалы 2 и 3 вместе дают ровно один круг.
	_pick_flank(night)
	_pick_flank(night + Defs.FLANK_GAP_MIN)
	rng.state = saved


func _pick_flank(night: int) -> void:
	var plan := Defs.wave_plan(night)
	var lanes: Array = []
	for lane in Defs.BASES.size():
		if Defs.BASES[lane]["faction"] != plan["faction"]:
			lanes.append(lane)
	_flank_days[night] = lanes[rng.randi_range(0, lanes.size() - 1)]


func _flank_lane() -> int:
	var day := st.day
	if day > Defs.NIGHTS:
		day = Defs.wave_day(day) + Defs.WAVE_CYCLE
	return int(_flank_days.get(day, -1))


## В ночь всех сил набираем из четырёх лагерей, но одни ворота молчат до обхода.
func _main_dirs(dirs: Array) -> Array:
	var lane := _flank_lane()
	if lane not in dirs:
		return dirs
	var main := dirs.duplicate()
	main.erase(lane)
	return main


func _move_column(item: Dictionary, lane: int) -> void:
	var offset: Vector3 = item["pos"] - _base_gate(item["lane"])
	item["lane"] = lane
	item["pos"] = _base_gate(lane) + offset


## Резерв остаётся в той же очереди: он входит в остаток волны и отступает
## по пределу ночи наравне со всеми. Распределяем уже после прибавок лагерей.
func _reserve_flank(dirs: Array, returned: int) -> void:
	var lane := _flank_lane()
	if lane < 0:
		return
	var count := roundi(_queue.size() * Defs.FLANK_SHARE)
	if count <= 0:
		return
	var melee := []
	var foot := []
	var other := []
	var rear := []
	var lit := {}
	var reserve := []
	# В начале очереди стоят вернувшиеся с прошлой ночи. Их выпуск не задерживаем.
	for item: Dictionary in _queue.slice(returned):
		var info: Dictionary = Defs.ENEMIES[item["kind"]]
		# Взвод выходит с одного рубежа, не оставляем одно орудие в резерве.
		if item["kind"] == "cannon" or item.get("powder_guard", false):
			continue
		# У каждой основной колонны оставляем её первого факелоносца.
		if info.get("per_dir", false) and not lit.has(item["lane"]):
			lit[item["lane"]] = true
			if item["lane"] == lane:
				reserve.append(item)
		elif _wave_foot(info) and not info.get("big", false):
			# Очередь отсортирована по скорости, стрелки часто идут раньше мечников.
			if info["role"] == "melee":
				melee.append(item)
			else:
				foot.append(item)
		elif info.has("rear") or info.get("machine", false):
			rear.append(item)
		else:
			other.append(item)
	for item: Dictionary in melee + foot + other + rear:
		if reserve.size() >= count:
			break
		reserve.append(item)
	if reserve.is_empty():
		return
	for item: Dictionary in reserve:
		_queue.erase(item)
	var slot := 0
	for item: Dictionary in _queue:
		if item["lane"] == lane:
			_move_column(item, dirs[slot % dirs.size()])
			slot += 1
	var start := float(_queue.back()["t"]) + Defs.FLANK_WARNING
	for i in reserve.size():
		reserve[i]["t"] = start + i * Defs.FLANK_STEP
	_queue.append_array(reserve)
	reserve[0]["flank"] = lane


func _warn_flank(lane: int) -> void:
	# Отсчёт от фактического выхода последнего, даже при перемотке времени.
	_queue[0].erase("flank")
	for i in _queue.size():
		_move_column(_queue[i], lane)
		_queue[i]["t"] = st.night_time + Defs.FLANK_WARNING + i * Defs.FLANK_STEP
	_emit(st.flank_event(lane, Defs.FLANK_WARNING))
	for band: Band in _bands.values():
		band.review = 0.0


## Подземный отряд занимает три места. Каждую фигуру оплачиваем один раз,
## в том числе когда разведка готовит состав до наступления ночи.
func _march_price(kind: String) -> float:
	var cost := float(Defs.ENEMIES[kind].cost)
	if kind == "centipede":
		cost += Defs.BURROW_PACK * float(Defs.ENEMIES.wolf.cost)
	return cost


## Набор из основного бюджета делаем один раз. Дозор и закат получают одно число
## свободных мест, даже если в промежутке герои сражались и генератор продвинулся.
func _prepare_wave(plan: Dictionary, dirs: Array) -> void:
	if _draft_day == st.day and _draft_players == players:
		return
	_draft_day = st.day
	_draft_players = players
	_draft_start = rng.state
	var cap := Defs.wave_cap(st.day)
	var budget := float(plan["budget"]) * (1.0 + Defs.PARTY_BUDGET * (players - 1))
	var mix: Dictionary = plan["mix"]
	var total_w := 0.0
	for kind in mix:
		total_w += float(mix[kind])
	var units: Array = []
	var info: Dictionary = {}
	var key := ""
	# sure — гарантированные единицы из бюджета раньше случайного набора, по штукам на ночь.
	# Веса этого не обещают: некромант в ночь некрополиса иначе может не попасть вовсе.
	var sure: Dictionary = plan.get("sure", {})
	for kind in sure:
		var need := _march_price(kind)
		key = String(kind)
		for _n in int(sure[kind]):
			var escorts := Defs.BURROW_PACK if key == "centipede" else 0
			if units.size() + escorts >= cap or need > budget:
				break
			cap -= escorts
			budget -= need
			units.append(key)
	# per_dir — по одному на направление, из бюджета раньше случайного набора.
	# Веса этого не обещают: факелоносец в ночь всех сил иначе часто не попадает в колонну.
	for kind in mix:
		info = Defs.ENEMIES[kind] as Dictionary
		if not bool(info.get("per_dir", false)):
			continue
		var need := float(info["cost"])
		key = String(kind)
		for _slot in dirs.size():
			if units.size() >= cap or need > budget:
				break
			budget -= need
			units.append(key)
	var guard := 0
	while units.size() < cap and guard < 600:
		guard += 1
		if not _mix_fits(mix, budget):
			break
		var roll := rng.randf() * total_w
		var pick := ""
		for kind in mix:
			roll -= float(mix[kind])
			if roll <= 0.0:
				pick = kind
				break
		if pick == "":
			continue
		var cost := _march_price(pick)
		var escorts := Defs.BURROW_PACK if pick == "centipede" else 0
		if cost > budget or units.size() + escorts >= cap:
			continue
		cap -= escorts
		budget -= cost
		units.append(pick)
	_draft_rest = budget
	units.sort_custom(func(a: String, b: String) -> bool: return float(Defs.ENEMIES[a]["speed"]) > float(Defs.ENEMIES[b]["speed"]))
	_draft = units
	# Разведка не должна менять дневные броски. Если с тех пор их не было,
	# на закате продолжаем ровно с того же места, что и без доклада.
	_draft_end = rng.state
	rng.state = _draft_start


## Сами орудия уже оплачены из бюджета и учтены в очереди. Поставим их
## рядом у ворот Осаждающих. Если те оставлены для обхода, берём открытые.
func _form_battery(dirs: Array) -> void:
	var guards := []
	for row: Dictionary in _queue.duplicate():
		if row.get("powder_guard", false):
			guards.append(row)
			_queue.erase(row)
	var guns := []
	var first := -1
	for i in _queue.size():
		if _queue[i].kind == "cannon":
			if first < 0:
				first = i
			guns.append(_queue[i])
	if guns.is_empty():
		return
	var lane: int = dirs[0]
	for gate: int in dirs:
		if Defs.BASES[gate].faction == "humans":
			lane = gate
			break
	var origin := _base_gate(lane)
	var slots := battery_points(origin, guns.size())
	var when: float = guns[0].t
	for gun: Dictionary in guns:
		_queue.erase(gun)
	for i in guns.size():
		var row: Dictionary = guns[i]
		row.lane = lane
		row.t = when
		row.pos = slots[i] if i < slots.size() else origin
		row.powder_count = guns.size()
		_queue.insert(first + i, row)
	var axis := _battery_axis(origin)
	var rear: Vector3 = slots[0] if not slots.is_empty() else origin
	for i in guards.size():
		var guard: Dictionary = guards[i]
		guard.lane = lane
		guard.t = when
		guard.pos = rear - axis * Defs.POWDER_TRAIL + PowderWagon.side(axis, i)
		_queue.insert(first + guns.size() + i, guard)


func _start_night() -> void:
	PowderWagon.reset(self, false)
	LostBell.dusk(self)
	CannonTrophy.dusk(self)
	_escort.dusk(self)
	_tally = NightTally.new()
	_tally.carry_volleys(st)
	st.night_time = 0.0
	_tail_of.clear()
	_tail_hero = -1
	_tail_left = 0
	for h: GameState.Hero in st.heroes.values():
		if h.alive and not st.hero_sheltered(h.pos):
			_tail_hero = h.id
			_tail_left = Defs.WAVE_TAIL
			break
	var plan := Defs.wave_plan(st.day)
	var dirs := _night_bases(String(plan["faction"]))
	_prepare_wave(plan, dirs)
	if rng.state == _draft_start:
		rng.state = _draft_end
	var units := _draft
	var reserved := units.count("centipede") * Defs.BURROW_PACK
	var main_count := units.size() + reserved
	wave_rest = _draft_rest
	_draft = []
	_draft_day = -1
	var mix: Dictionary = plan["mix"]
	var info: Dictionary
	var key: String
	# Круг i % число направлений режет пачку одной скорости на остатки и может оставить
	# направление без света. Первым попавшимся per_dir раздаём направления явно.
	var slot_of: Array[int] = []
	for i in units.size():
		slot_of.append(i % dirs.size())
	var placed := 0
	for kind in mix:
		info = Defs.ENEMIES[kind] as Dictionary
		if not bool(info.get("per_dir", false)):
			continue
		key = String(kind)
		placed = 0
		for i in units.size():
			if String(units[i]) != key:
				continue
			if placed < dirs.size():
				slot_of[i] = placed
				placed += 1
	# Бонусы занимают оставшиеся места до лёгких групп и отступивших.
	for site in st.camp_reinforcements(dirs, main_count):
		var pair: Array = Defs.CAMP_BONUS[site.kind][Defs.BASES[site.camp]["faction"]]
		units.append(pair[0])
		slot_of.append(dirs.find(site.camp))
	_queue.clear()
	var span := minf(50.0, units.size() * 0.9)
	if st.day > Defs.NIGHTS:
		span = maxf(span, minf(Defs.RANK_SPAN, units.size() * Defs.RANK_STEP))
	var escorts := Defs.POWDER_GUARDS if plan.get("sure", {}).has("cannon") else 0
	for i in units.size():
		var from: Vector3 = _base_gate(int(dirs[slot_of[i]]))
		_queue.append({"t": 3.0 + span * i / maxf(units.size(), 1.0), "kind": units[i], "pos": from + Vector3(rng.randf_range(-5, 5), 0, rng.randf_range(-5, 5)), "lane": dirs[slot_of[i]]})
		if escorts > 0 and units[i] == "knight":
			_queue[-1].powder_guard = true
			escorts -= 1
	# Обход меняет ворота, но не источник бойцов. После заката снос уже не изменит очередь.
	var notes := st.camp_report(dirs, main_count, _observe_workshops(dirs), true)
	_queue_light_groups(dirs)
	# Отступившие выходят первыми, если в волне ещё есть место.
	# Щиты и знамёна набираются только по плану, иначе обе роли встретятся на шестую ночь.
	var fresh := _queue.size()
	for kind in _retreated:
		if _queue.size() + reserved >= Defs.wave_cap(st.day):
			break
		if kind in ["shieldbearer", "banner_orc", "cannon", "elephant", "archlich", "phoenix",
				"centipede", "broodmother", "cursed_archer", "cursed_swordsman"]:
			continue
		var lane_i: int = int(dirs[rng.randi() % dirs.size()])
		_queue.push_front({"t": 3.0, "kind": String(kind), "pos": _base_gate(lane_i) + Vector3(rng.randf_range(-5, 5), 0, rng.randf_range(-5, 5)), "lane": lane_i})
	_retreated.clear()
	dirs = _main_dirs(dirs)
	_reserve_flank(dirs, _queue.size() - fresh)
	if plan.get("sure", {}).has("cannon"):
		_form_battery(dirs)
	Burrows.reserve(_queue)
	FalseFlag.dusk(self)
	for u: GameState.Soldier in st.soldiers.values():
		u.at_dusk = u.alive and u.kind != "worker"
	_emit(["phase", "night", st.day, 0.0])
	if not notes.is_empty():
		_emit(["reinforcements", st.day, "night", notes])
	_emit(["wave", plan["faction"], dirs, _queue.size()])
	_fx("dusk", Vector3.ZERO)


func _tick_spawns(_dt: float) -> void:
	if st.phase != "night":
		return
	# Большая очередь не превращается в толпу за один тик после взрыва.
	# Оставшиеся места делят между собой десант и поднятые некромантом.
	var late := st.day > Defs.NIGHTS
	if late:
		_wave_room = Defs.WAVE_CAP - _buried.size()
		for e: GameState.Enemy in st.enemies.values():
			if e.camp < 0 and e.alive:
				_wave_room -= 1
		_wave_room = mini(_wave_room, Defs.RANK_DEPLOY)
	while not _queue.is_empty():
		if _queue[0].has("flank"):
			_warn_flank(_queue[0]["flank"])
			return
		var left := float(_queue[0]["t"]) - st.night_time
		if st.flank_dir >= 0:
			# На границе тика вычитание двух времён может оставить долю наносекунды.
			if not is_zero_approx(left) and left > 0.0:
				st.flank_left = left
				return
			_emit(st.flank_event(-1, 0.0))
		elif left > 0.0:
			return
		if late:
			if _wave_room <= 0:
				return
			_wave_room -= 1
		var item: Dictionary = _queue.pop_front()
		var born := spawn_enemy(item["kind"], item["pos"])
		var lane := int(item.get("lane", -1))
		if lane < 0:
			var at: Vector3 = item["pos"]
			lane = _lane_of(at)
		born.lane = lane
		if _flag_quota > 0 and lane == Defs.FLAG_BASE and born.kind in Defs.FLAG_FOOT:
			_flag_quota -= 1
			born.flag_left = Defs.FLAG_WAIT
			born.flag_timeout = Defs.FLAG_TIMEOUT
		if born.kind == "cannon":
			born.battery_axis = _battery_axis(_base_gate(lane))
			if item.has("powder_count"):
				PowderWagon.add_gun(self, born, item.powder_count)
		if item.get("powder_guard", false):
			_powder_guards.append(born.id)
		elif item.has("burrow_owner"):
			born.burrow_owner = item.burrow_owner
			born.burrow_flank = item.burrow_flank
		else:
			_tail_take(born)


func spawn_enemy(kind: String, pos: Vector3, camp: int = -1) -> GameState.Enemy:
	var d: Dictionary = Defs.ENEMIES[kind]
	var e := GameState.Enemy.new()
	e.id = _next_id
	_next_id += 1
	e.kind = kind
	if d["move"] != "fly":
		pos = _open_spot(pos)
	e.pos = Vector3(pos.x, st.ground(pos.x, pos.z), pos.z)
	e.home = e.pos
	e.camp = camp
	e.wave_rank = Defs.wave_rank(st.day) if camp < 0 and st.is_night() else 0
	e.pair = players == 2
	e.max_hp = e.full_hp()
	e.hp = e.max_hp
	e.lift = float(d.get("alt", 0.0))
	e.yaw = atan2(e.pos.x, e.pos.z)
	if kind == "cannon":
		e.battery_axis = _battery_axis(pos)
	e.cd = rng.randf_range(0.0, 0.6)
	st.add_enemy(e)
	if kind == "centipede" and camp < 0:
		Burrows.start(self, e)
	return e


## Вдоль стены пушки расходятся в шеренгу. На косом подходе общий курс
## идёт к центру крепости, чтобы не пройти мимо неё с дальнего угла карты.
func _battery_axis(pos: Vector3) -> Vector3:
	if minf(absf(pos.x), absf(pos.z)) < Defs.WALL:
		return -_outward(pos)
	return Vector3(-pos.x, 0, -pos.z).normalized()


func _battery_free(p: Vector3, taken: PackedVector3Array) -> bool:
	if maxf(absf(p.x), absf(p.z)) >= Defs.HALF:
		return false
	var cell := WorldMap.cell_of(p.x, p.z)
	if not _enemy_can_enter(cell, false) or (not _field.is_empty() and _field[cell] >= INF):
		return false
	for other in taken:
		if _xz(other, p) < 2.0 * float(Defs.ENEMIES["cannon"]["r"]):
			return false
	return true


func battery_points(pos: Vector3, count: int) -> PackedVector3Array:
	var axis := _battery_axis(pos)
	var side := Vector3(-axis.z, 0.0, axis.x)
	var points := PackedVector3Array()
	count = clampi(count, Defs.BATTERY_MIN, Defs.BATTERY_MAX)
	for i in count:
		var want := pos + side * (i - (count - 1) * 0.5) * Defs.BATTERY_GAP
		var spot := want
		if not _battery_free(want, points):
			# Два ствола у тесных ворот не должны выбирать одну и ту же клетку.
			var best := float(INF)
			var from := WorldMap.cell_center(WorldMap.cell_of(want.x, want.z))
			for x in range(-Defs.BATTERY_SEARCH, Defs.BATTERY_SEARCH + 1):
				for z in range(-Defs.BATTERY_SEARCH, Defs.BATTERY_SEARCH + 1):
					var at := from + Vector3(x, 0, z) * Defs.CELL
					var dist := _xz(at, want)
					if dist < best and _battery_free(at, points):
						spot = at
						best = dist
			if best == INF:
				continue
		spot.y = st.ground(spot.x, spot.z)
		points.append(spot)
	return points


func spawn_battery(pos: Vector3, count: int = Defs.BATTERY_MIN, lane: int = -1) -> Array[GameState.Enemy]:
	var group: Array[GameState.Enemy] = []
	if lane < 0:
		lane = _lane_of(pos)
	var slots := battery_points(pos, count)
	for spot in slots:
		var gun := spawn_enemy("cannon", spot)
		gun.lane = lane
		gun.battery_axis = _battery_axis(pos)
		PowderWagon.add_gun(self, gun, slots.size())
		group.append(gun)
	return group


# ---------- ремонт мостов ----------

## У героя и строителей одно завершение. Частичный настил не даёт прохода и
## не меняет поле путей. После ручной починки отряд уже не ударит по этому мосту.
func _restore_bridge(b: GameState.Struct) -> void:
	b.bridge_work = 0
	b.hp = b.max_hp
	if b.id == _bridge_site:
		_bridge_site = -1
		_bridge_ready = -1.0
		# Если ждёт второй пролом, сразу идём к нему, не строим два пути домой.
		for other in st.bridges:
			if not other.alive():
				_bridge_site = other.id
				break
	_dirty = true
	_open_gen = -1
	_struct_changed(b)
	_fx("built", b.pos, b.id)


## После попаданий за этот тик. Прошлый замах погибшего доски не добавит.
func _tick_bridges(dt: float) -> void:
	for i in range(_bridge_crew.size() - 1, -1, -1):
		var unit: GameState.Enemy = st.enemies.get(_bridge_crew[i])
		if unit == null or not unit.alive:
			_bridge_crew.remove_at(i)
	if _bridge_site < 0:
		for bridge in st.bridges:
			if not bridge.alive():
				_bridge_site = bridge.id
				break
		if _bridge_site < 0:
			return
	var b := st.structs[_bridge_site]
	if _bridge_crew.is_empty():
		if _bridge_ready < 0.0:
			_bridge_ready = st.time + Defs.BRIDGE_MUSTER
		elif st.time >= _bridge_ready:
			_bridge_ready = -1.0
			var gate := _base_gate(Defs.NECROPOLIS)
			var saved := rng.state
			for side in Defs.BRIDGE_SIDES:
				var pos := gate + Vector3(side, 0, 0)
				var fresh := spawn_enemy("skeleton", pos, Defs.NECROPOLIS)
				fresh.bridge_builder = true
				fresh.guard_route = {"side": side}
				_bridge_crew.append(fresh.id)
			rng.state = saved
		return
	for id in _bridge_crew:
		var e: GameState.Enemy = st.enemies[id]
		if e.target_struct != b.id or e.moving or _xz(e.pos, b.pos) > Defs.BRIDGE_REACH:
			continue
		if not e.guard_route.get("arrived", false) or not _bridge_dry(WorldMap.cell_of(e.pos.x, e.pos.z)):
			continue
		e.cd -= dt
		if e.cd <= 0.0:
			e.act_seq += 1
			e.cd = Defs.BRIDGE_HAMMER
			e.hit_done = false
		var swing: Dictionary = Defs.ENEMIES.skeleton
		if e.hit_done or Defs.BRIDGE_HAMMER - e.cd < float(swing.hit) * float(swing.alen):
			continue
		e.hit_done = true
		_fx("bridge_work", e.pos + Vector3(0, 0.65, 1.0))
		b.bridge_work += 1
		if b.bridge_work >= Defs.BRIDGE_PLANKS:
			_restore_bridge(b)
			return
		_struct_changed(b)


func _bridge_dry(cell: int) -> bool:
	return map.cells[cell] == WorldMap.OPEN and _enemy_can_enter(cell, false)


## Один локальный поиск при выходе или если путь перерезала воронка.
## Остаётся только нитка клеток, сам поиск не попадает в сохранение рассвета.
func _bridge_route(e: GameState.Enemy) -> PackedInt32Array:
	var goal := e.home
	var side := int(e.guard_route.side)
	if e.target_struct >= 0:
		var b := st.structs[e.target_struct]
		goal = b.pos + Vector3(side, 0, -Defs.BRIDGE_BANK)
	var g := Defs.GRID
	var start := WorldMap.cell_of(e.pos.x, e.pos.z)
	var end := WorldMap.cell_of(goal.x, goal.z)
	var a := Vector2i(start % g, start / g)
	var z := Vector2i(end % g, end / g)
	var grid := AStarGrid2D.new()
	grid.region = Rect2i(a, Vector2i.ONE).expand(z).grow(8).intersection(Rect2i(0, 0, g, g))
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.update()
	for row in range(grid.region.position.y, grid.region.end.y):
		for col in range(grid.region.position.x, grid.region.end.x):
			var cell := row * g + col
			if cell != start and not _bridge_dry(cell):
				grid.set_point_solid(Vector2i(col, row))
	# Край у самого настила могло разворотить. Рядом ещё одна сухая клетка.
	var route := PackedInt32Array()
	for dest: int in [end, end + side]:
		if not _bridge_dry(dest):
			continue
		for cell: Vector2i in grid.get_id_path(a, Vector2i(dest % g, dest / g)):
			route.append(cell.y * g + cell.x)
		if not route.is_empty():
			break
	return route


## Те же бойцы идут ко второму пролому или возвращаются к воротам.
func _bridge_step(e: GameState.Enemy, d: Dictionary, dt: float) -> void:
	e.moving = false
	var job := e.guard_route
	if e.target_struct != _bridge_site:
		e.target_struct = _bridge_site
		job.erase("route")
		job.arrived = false
		e.repath = 0.0
		e.hit_done = true
		e.cd = 0.0
	if job.get("arrived", false):
		var bank := st.structs[e.target_struct].pos
		if _xz(e.pos, bank) <= Defs.BRIDGE_REACH and _bridge_dry(WorldMap.cell_of(e.pos.x, e.pos.z)):
			_face(e, bank, dt)
			return
		job.arrived = false
		job.erase("route")
		e.cd = 0.0
	if not job.has("route"):
		if st.time < e.repath or _bridge_path_at == st.time:
			return
		_bridge_path_at = st.time
		var path := _bridge_route(e)
		if path.is_empty():
			e.repath = st.time + Defs.BRIDGE_REPATH
			return
		job.route = path
		e.next_cell = 0
	var route: PackedInt32Array = job.route
	var cell := route[e.next_cell]
	if e.next_cell > 0:
		var from := route[e.next_cell - 1]
		var dx := cell % Defs.GRID - from % Defs.GRID
		var dz := cell - from - dx
		var diagonal := dx != 0 and dz != 0
		if not _bridge_dry(cell) or (diagonal and (not _bridge_dry(from + dx) or not _bridge_dry(from + dz))):
			job.erase("route")
			return
	var dest := WorldMap.cell_center(cell)
	_face(e, dest, dt)
	dest.y = e.pos.y
	e.pos = st.crater_step(e.pos, e.pos.move_toward(dest, dt * float(d.speed) * _slow_mul(e)))
	e.moving = true
	var there := e.pos.is_equal_approx(dest)
	e.pos.y = st.ground(e.pos.x, e.pos.z)
	if there:
		e.next_cell += 1
		if e.next_cell == route.size():
			e.moving = false
			if e.target_struct < 0:
				_forget_enemy(e)
			else:
				job.arrived = true


## Ближайшее к точке место, где враг может стоять и откуда есть путь к замку.
## Без этого враг, рождённый в скале у края карты или в воде, не мог сделать ни шага.
func _open_spot(pos: Vector3) -> Vector3:
	var g := Defs.GRID
	var cell := WorldMap.cell_of(pos.x, pos.z)
	# В предпросмотре волны поле путей может ещё не быть рассчитано.
	if _enemy_can_enter(cell, false) and (_field.is_empty() or _field[cell] < INF):
		return pos
	var cx := cell % g
	var cz := cell / g
	var best := -1
	var best_d := 1e9
	for dz in range(-6, 7):
		for dx in range(-6, 7):
			var nx := cx + dx
			var nz := cz + dz
			if nx < 0 or nz < 0 or nx >= g or nz >= g:
				continue
			var n := nz * g + nx
			if not _enemy_can_enter(n, false) or (not _field.is_empty() and _field[n] >= INF):
				continue
			var c := WorldMap.cell_center(n)
			var dist := Vector2(c.x - pos.x, c.z - pos.z).length()
			if dist < best_d:
				best_d = dist
				best = n
	if best < 0:
		return pos
	var out := WorldMap.cell_center(best)
	return Vector3(clampf(pos.x, out.x - 0.8, out.x + 0.8), 0, clampf(pos.z, out.z - 0.8, out.z + 0.8))


func _spawn_camps() -> void:
	for i in Defs.CAMPS.size():
		var camp: Dictionary = Defs.CAMPS[i]
		var at: Vector3 = camp["at"]
		for k in int(camp["n"]):
			var a := TAU * k / float(camp["n"])
			spawn_enemy(camp["kind"], at + Vector3(cos(a), 0, sin(a)) * 4.5, i)


## Утро восполняет недостающих. Случайность рождения не сдвигает ночь:
## зерно генератора возвращаем, перезарядка фигур уже записана.
func _haul_fill_all() -> void:
	_haul_index()
	var saved := rng.state
	for i in Defs.BASES.size():
		_haul_fill(i)
	rng.state = saved


## Рассвет: база ставит одну постройку за ресурсы своего склада. Герой их не строит,
## поэтому событие постройки отсюда, а не из команды. Генератор не трогаем: выбор слота
## детерминирован, ночной набор не сдвигается. Днём параллельно растут дома — `_camp_raise`.
func _camp_build_all() -> void:
	for i in Defs.BASES.size():
		_camp_training.dawn(self, i)
		_camp_build(i)
		for s: GameState.Struct in _camp_sites[i]:
			if s.kind == "camp_watch" and s.alive() and _watch_guard(s) == null:
				_post_watch(s)


## Номер дня на рассвете уже сменился, учитываем налёты минувших суток.
func _camp_build(base_i: int) -> void:
	var s := st.camp_dawn_plan(base_i, st.day - 1)[0]
	if s != null and _camp_pay(base_i, Defs.STRUCT[s.kind].cost):
		_camp_finish(s)


## Первыми нужны носильщики. Затем дозор, иначе дома строителя каждый раз
## забирают камень раньше вышек. Внутри вида сохраняем обратный порядок карты.
func _plan_camp_sites() -> void:
	for i in Defs.BASES.size():
		var sites: Array[GameState.Struct] = []
		for kind in ["camp_hauler", "camp_watch", "camp_builder", "camp_workshop", "camp_barracks"]:
			for j in range(st.structs.size() - 1, -1, -1):
				var s: GameState.Struct = st.structs[j]
				if s.camp == i and s.kind == kind:
					sites.append(s)
		_camp_sites.append(sites)


## День: несколько домов базы растут сразу, оплата со склада в момент закладки.
## Частокол сюда не берём — его по-прежнему заканчивает рассвет, по одному сегменту.
func _camp_raise(dt: float) -> void:
	if st.phase != "day":
		return
	for base_i in Defs.BASES.size():
		_camp_raise_base(base_i, dt)


func _camp_raise_base(base_i: int, dt: float) -> void:
	var cap := _camp_parallel(base_i)
	var missing := false
	var ruined := false
	var raising: Array[GameState.Struct] = []
	for s: GameState.Struct in _camp_sites[base_i]:
		if _camp_raising(s):
			raising.append(s)
		elif not s.alive():
			missing = missing or s.kind == "camp_workshop"
			ruined = ruined or st.camp_urgent(s, st.day)
	if missing:
		_camp_training.trade(self, base_i)
	for site: GameState.Struct in raising:
		_camp_work(site, dt)
	var room := cap - raising.size()
	if room <= 0:
		return
	# Если уже накопили на срочный ремонт, не тратим его цену на дневную стройку.
	var reserve: Dictionary = {}
	if ruined:
		var first := st.camp_dawn_plan(base_i, st.day)[0]
		if first != null and st.camp_urgent(first, st.day):
			reserve = Defs.STRUCT[first.kind].cost
	var started := 0
	for s: GameState.Struct in _camp_sites[base_i]:
		if started >= room:
			break
		if _camp_raising(s) or s.alive():
			continue
		# Остальные руины восстанавливает рассвет. Дозор всегда проходит полную стройку.
		if s.built and s.kind != "camp_watch":
			continue
		if s.kind == "camp_watch" and _watch_lost.get(s.id, -1) == st.day:
			continue
		var info: Dictionary = Defs.STRUCT[s.kind]
		var cost: Dictionary = info["cost"]
		if not _camp_pay(base_i, cost, reserve):
			continue
		s.built = false
		s.blocks = false
		s.hp = Defs.CAMP_SITE_HP
		s.burn = 0.0
		_struct_changed(s)
		started += 1


func _camp_raising(s: GameState.Struct) -> bool:
	return st.camp_raising(s)


## Сколько домов база может растить одновременно. Дом строителя прибавляет места, пока жив.
func _camp_parallel(base_i: int) -> int:
	var n := Defs.CAMP_BUILD_PARALLEL
	for s: GameState.Struct in _camp_sites[base_i]:
		if s.kind == "camp_builder" and s.alive():
			n += Defs.CAMP_BUILD_EXTRA
	return n


func _camp_work(s: GameState.Struct, dt: float) -> void:
	var gain := (s.max_hp - Defs.CAMP_SITE_HP) / Defs.CAMP_RAISE_SEC * dt
	gain *= _camp_training.speed(st, s.camp, "humans")
	s.hp = minf(s.hp + gain, s.max_hp)
	# Как только площадка вышла из недостроя, она должна стать домом в тот же тик.
	# Иначе на следующем шаге склад снова оплатит её как пустую.
	if not _camp_raising(s):
		_camp_finish(s)
		return
	var step := maxf(s.max_hp * 0.08, 1.0)
	if absf(s.hp - float(_sent_hp.get(s.id, -1.0))) >= step:
		_struct_changed(s)


func _camp_pay(base_i: int, cost: Dictionary, reserve: Dictionary = {}) -> bool:
	var bag: Dictionary = st.base_stock[base_i]
	if not Defs.can_pay(bag, cost):
		return false
	var next: Dictionary = bag.duplicate()
	for key in cost:
		next[key] = int(next[key]) - int(cost[key])
	if not reserve.is_empty() and not Defs.can_pay(next, reserve):
		return false
	_emit(["base_stock", base_i, next])
	return true


## Дом готов. Носильщиков с нового барака добираем сразу, но зерно ночи не сдвигаем:
## рождение фигур берёт rng, а набор волны должен остаться прежним.
func _camp_finish(s: GameState.Struct) -> void:
	s.built = true
	s.raid_day = -1
	s.blocks = s.breakable()
	s.hp = s.max_hp
	s.burn = 0.0
	_dirty = true
	_struct_changed(s)
	_eject()
	_fx("built", s.pos, s.id)
	if s.kind == "camp_watch":
		_post_watch(s)
		return
	if s.kind != "camp_hauler":
		return
	var saved := rng.state
	_haul_fill(s.camp)
	rng.state = saved


func _watch_guard(tower: GameState.Struct) -> GameState.Enemy:
	return st.watch_guard(tower)


## Первый дозор приходит вместе с помостом. Сменщика даёт только следующий рассвет.
func _post_watch(tower: GameState.Struct) -> void:
	var kind: String = Defs.CAMP_WATCH_GUARD[Defs.BASES[tower.camp]["faction"]]
	var saved := rng.state
	var e := spawn_enemy(kind, tower.pos, tower.camp)
	rng.state = saved
	e.watch_id = tower.id
	e.pos = tower.pos
	e.home = tower.pos
	e.lift = tower.top
	e.cd = 0.0


func _watch_step(e: GameState.Enemy, d: Dictionary, dt: float) -> void:
	var origin := e.pos + Vector3.UP * (e.lift + 1.0)
	e.cd = maxf(e.cd - dt, 0.0)
	var target: GameState.Hero = null
	var best := 1.0e9
	for h: GameState.Hero in st.heroes.values():
		if not h.alive or (e.attack_t >= 0.0 and e.target_hero != h.id):
			continue
		var dist := _xz(e.pos, h.pos)
		if dist > best or dist > GameState.bow_reach(Defs.CAMP_WATCH_RANGE, e.pos.y + e.lift, h.pos.y):
			continue
		if _shot_line(origin, h.pos + Vector3.UP, e.watch_id) <= 1.0:
			continue
		best = dist
		target = h
	if target != null:
		_face(e, target.pos, dt)
	if e.attack_t < 0.0:
		if target != null:
			_begin(e, target.id, -1)
		return
	e.attack_t += dt
	var duration := float(d["alen"])
	if not e.hit_done and e.attack_t >= duration * float(d["hit"]):
		e.hit_done = true
		if target != null:
			var shot := _shot("arrow", origin)
			shot.owner = e.id
			shot.launch = e.watch_id
			shot.foe = true
			shot.dir = (target.pos + Vector3.UP - origin).normalized()
			shot.speed = Defs.CAMP_WATCH_SPEED
			shot.dur = origin.distance_to(target.pos + Vector3.UP) / shot.speed
			shot.dmg = float(d["dmg"])
			_fx("combat_sound", origin, "enemy_bow")
	if e.attack_t >= duration:
		e.attack_t = -1.0
		e.cd = Defs.CAMP_WATCH_CD


func _haul_fill(base_i: int) -> void:
	var have := 0
	for o in st.enemies.values():
		var e: GameState.Enemy = o
		if e.alive and e.kind == "hauler" and e.camp == base_i:
			have += 1
	var cap := _haul_cap(base_i)
	var guard := 0
	while have < cap and guard < cap:
		guard += 1
		var slot := _haul_slot(base_i, have)
		var born := spawn_enemy("hauler", slot, base_i)
		if _haul_feet(slot):
			born.pos = Vector3(slot.x, st.ground(slot.x, slot.z), slot.z)
		born.home = born.pos
		born.haul_n = 0
		born.haul_res = ""
		born.haul_node = -1
		have += 1


func _haul_cap(base_i: int) -> int:
	var n := Defs.HAULERS
	for s: GameState.Struct in st.structs:
		if s.camp == base_i and s.kind == "camp_hauler" and s.alive():
			n += Defs.CAMP_HAUL_EXTRA
	return n


func _haul_slot(base_i: int, n: int) -> Vector3:
	var shelter: Vector3 = Defs.BASES[base_i]["shelter"]
	var cap := _haul_cap(base_i)
	var a := TAU * float(n % cap) / float(cap)
	return shelter + Vector3(cos(a), 0.0, sin(a)) * 2.2


func _haul_feet(at: Vector3) -> bool:
	return _enemy_can_enter(WorldMap.cell_of(at.x, at.z), false)


func _haul_step(e: GameState.Enemy, d: Dictionary, dt: float) -> void:
	e.cd = maxf(e.cd - dt, 0.0)
	if e.camp < 0 or e.camp >= Defs.BASES.size():
		e.moving = false
		return
	if st.phase != "day":
		e.haul_node = -1
		_haul_stuck.erase(e.id)
		_haul_home(e, d, dt)
		return
	var node := _haul_live(e)
	if e.haul_n > 0 and (e.haul_n >= Defs.HAUL_CARRY or node == null):
		_haul_to_stock(e, d, dt)
		return
	if node == null:
		if e.cd > 0.0:
			e.moving = false
			return
		e.haul_node = _haul_pick(e)
		node = _haul_live(e)
		if node == null:
			e.cd = 8.0
			e.moving = false
			return
	if _xz(e.pos, node.pos) <= Defs.GATHER_REACH:
		if _haul_chop(e, node, dt):
			if e.haul_n >= Defs.HAUL_CARRY or node.left <= 0:
				e.haul_node = -1
		else:
			e.haul_node = -1
		return
	_haul_go(e, d, node.pos, dt, true)


func _haul_live(e: GameState.Enemy) -> GameState.ResNode:
	if e.haul_node < 0 or e.haul_node >= st.nodes.size():
		return null
	var n: GameState.ResNode = st.nodes[e.haul_node]
	if n.left <= 0:
		return null
	return n


func _haul_home(e: GameState.Enemy, d: Dictionary, dt: float) -> void:
	var slot := _haul_slot(e.camp, e.id)
	if _xz(e.pos, slot) <= 1.35:
		e.moving = false
		var gate: Vector3 = Defs.BASES[e.camp]["gate"]
		_face(e, gate, dt)
		return
	_haul_go(e, d, slot, dt, false)


func _haul_to_stock(e: GameState.Enemy, d: Dictionary, dt: float) -> void:
	var stock_at: Vector3 = Defs.BASES[e.camp]["stock"]
	if _xz(e.pos, stock_at) <= 2.4:
		_haul_drop(e)
		e.moving = false
		_haul_stuck.erase(e.id)
		return
	_haul_go(e, d, stock_at, dt * _camp_training.speed(st, e.camp, "beasts"), false)


func _haul_drop(e: GameState.Enemy) -> void:
	if e.haul_n <= 0:
		return
	var cur: Dictionary = st.base_stock[e.camp]
	var next: Dictionary = {"wood": int(cur.get("wood", 0)), "stone": int(cur.get("stone", 0)), "iron": int(cur.get("iron", 0))}
	if not next.has(e.haul_res):
		return
	next[e.haul_res] = int(next[e.haul_res]) + e.haul_n
	_emit(["base_stock", e.camp, next])
	e.haul_n = 0
	e.haul_res = ""
	e.haul_node = -1
	_fx("deposit", e.pos)


func _haul_chop(e: GameState.Enemy, n: GameState.ResNode, dt: float) -> bool:
	e.moving = false
	_haul_stuck.erase(e.id)
	_face(e, n.pos, dt)
	if e.cd > 0.0:
		return true
	var info: Dictionary = Defs.NODES[n.kind]
	var room := Defs.HAUL_CARRY - e.haul_n
	var res := String(info["res"])
	if room <= 0 or (e.haul_n > 0 and e.haul_res != res):
		return false
	var amount := Defs.HAUL_WOOD_GAIN if n.kind == "tree" else int(info["gain"])
	var gain := mini(amount, room)
	if gain <= 0:
		return false
	e.haul_res = res
	e.haul_n += gain
	e.cd = Defs.HAUL_STRIKE
	e.act_seq += 1
	_emit(["node", n.id, n.left - 1])
	_fx("chop", n.pos, n.id, gain)
	return true


func _haul_go(e: GameState.Enemy, d: Dictionary, target: Vector3, dt: float, to_node: bool) -> void:
	var prev := e.pos
	var on_own := _haul_own_wall(WorldMap.cell_of(e.pos.x, e.pos.z), e.camp)
	# На клетке своего лагеря _steer шаг не режет: она уже непроходима, и следующий
	# шаг перестал бы видеть скалу, воду и чужой частокол. Пока стоим на своём — только бок.
	if not on_own:
		_steer(e, d, target, dt, 1.0)
		if st.inside_walls(e.pos):
			e.pos = prev
			e.moving = false
	var speed := float(d["speed"]) * _slow_mul(e)
	if on_own or _xz(e.pos, prev) < speed * dt * 0.35:
		_haul_skirt(e, d, target, dt)
		if st.inside_walls(e.pos):
			e.pos = prev
			e.moving = false
	if to_node:
		_haul_watch(e)
	else:
		_haul_stuck.erase(e.id)


func _haul_watch(e: GameState.Enemy) -> void:
	var rec: Variant = _haul_stuck.get(e.id)
	if rec == null:
		_haul_stuck[e.id] = [e.pos.x, e.pos.z, st.time]
		return
	var row: Array = rec
	var dx := e.pos.x - float(row[0])
	var dz := e.pos.z - float(row[1])
	var moved2 := dx * dx + dz * dz
	if moved2 >= 1.44:
		_haul_stuck[e.id] = [e.pos.x, e.pos.z, st.time]
		return
	if st.time - float(row[2]) < 6.0:
		return
	# Упёрся в свой забор и ещё обходит: залежь не запрещаем, иначе через шесть секунд
	# годные кончатся, хотя дорога вдоль лагеря жива.
	if moved2 > 0.01 and _haul_skirting(e):
		_haul_stuck[e.id] = [e.pos.x, e.pos.z, st.time]
		return
	if e.haul_node >= 0:
		_haul_bad[e.haul_node] = st.time + 25.0
	e.haul_node = -1
	_haul_stuck.erase(e.id)
	_haul_lap.erase(e.id)


## Шаг вперёд в свой лагерь. Бок — в свободную клетку или вдоль своего забора, ближе к цели.
## Волна сюда не ходит: _enemy_can_enter для остальных тот же.
func _haul_skirt(e: GameState.Enemy, d: Dictionary, target: Vector3, dt: float) -> void:
	var speed := float(d["speed"]) * _slow_mul(e)
	var step := speed * dt
	var here := WorldMap.cell_of(e.pos.x, e.pos.z)
	var bump := _haul_bump_cell(e.pos, target, step)
	if not _haul_own_wall(bump, e.camp) and not _haul_own_wall(here, e.camp):
		_haul_lap.erase(e.id)
		return
	var to := Vector3(target.x - e.pos.x, 0.0, target.z - e.pos.z)
	var dist := to.length()
	if dist < 0.05:
		return
	var dir := to / dist
	var lat := Vector3(-dir.z, 0.0, dir.x)
	# С забора вперёд, если клетка перед ногами уже не своей стены: иначе бок
	# кружит вдоль частокола, хотя выход к цели открыт.
	if not _haul_own_wall(bump, e.camp):
		var out := e.pos + dir * minf(step, dist)
		if _haul_skirt_ok(e, out, bump, here):
			_haul_lap.erase(e.id)
			out = st.crater_step(e.pos, out)
			e.pos = Vector3(out.x, st.ground(out.x, out.z), out.z)
			e.moving = true
			e.yaw = lerp_angle(e.yaw, atan2(-dir.x, -dir.z), minf(10.0 * dt, 1.0))
			return
	var held := float(_haul_lap.get(e.id, 0.0))
	var best_sign := 0.0
	var best_at := e.pos
	var best_score := 1.0e12
	var signs: Array[float] = [1.0, -1.0]
	for sign in signs:
		var at := _haul_skirt_at(e, dir, lat * sign, step, bump, here, target)
		if is_nan(at.x):
			continue
		var score := _xz(at, target)
		if sign == held:
			score -= 0.25
		if score < best_score:
			best_score = score
			best_sign = sign
			best_at = at
	if best_sign == 0.0:
		return
	_haul_lap[e.id] = best_sign
	best_at = st.crater_step(e.pos, best_at)
	e.pos = Vector3(best_at.x, st.ground(best_at.x, best_at.z), best_at.z)
	e.moving = true
	e.yaw = lerp_angle(e.yaw, atan2(-lat.x * best_sign, -lat.z * best_sign), minf(10.0 * dt, 1.0))


func _haul_skirt_at(e: GameState.Enemy, dir: Vector3, lat: Vector3, step: float, bump: int, here: int, target: Vector3) -> Vector3:
	var mixes: Array[float] = [0.4, 0.0, -0.5]
	var best := Vector3(NAN, 0.0, 0.0)
	var best_d := 1.0e12
	for mix in mixes:
		var v := lat + dir * mix
		if v.length_squared() < 0.0001:
			continue
		var np := e.pos + v.normalized() * step
		if not _haul_skirt_ok(e, np, bump, here):
			continue
		var dd := _xz(np, target)
		if dd < best_d:
			best_d = dd
			best = np
	return best


## Свободная клетка или свой забор. Прямо в клетку, о которую упёрлись, не входим:
## обход идёт боком. Замок, скала, вода без моста и чужой лагерь закрыты.
func _haul_skirt_ok(e: GameState.Enemy, p: Vector3, bump: int, here: int) -> bool:
	if st.inside_walls(p):
		return false
	var cell := WorldMap.cell_of(p.x, p.z)
	if st.moat[cell] == GameState.CLIFF:
		return false
	# Прямо в стену, о которую упёрлись, не шагаем. Свободный выход с забора — можно.
	if cell == bump and cell != here and _haul_own_wall(cell, e.camp):
		return false
	var kind := map.cells[cell]
	if kind == WorldMap.ROCK:
		return false
	if kind == WorldMap.WATER:
		var b := st.bridge_at[cell]
		if b <= 0 or not st.structs[b - 1].alive():
			return false
	if st.node_blocks(cell):
		return false
	if map.deep_cells > 0 and map.crater_blocks(cell):
		return false
	var s := st.struct_at(cell)
	if s != null and s.blocks and s.alive():
		return s.camp >= 0 and s.camp == e.camp
	return true


func _haul_bump_cell(from: Vector3, target: Vector3, step: float) -> int:
	var to := Vector3(target.x - from.x, 0.0, target.z - from.z)
	var dist := to.length()
	if dist < 0.05 or step <= 0.0:
		return -1
	var dir := to / dist
	return WorldMap.cell_of(from.x + dir.x * minf(step, dist), from.z + dir.z * minf(step, dist))


func _haul_own_wall(cell: int, camp: int) -> bool:
	if camp < 0 or cell < 0:
		return false
	var s := st.struct_at(cell)
	return s != null and s.blocks and s.alive() and s.camp == camp


## Впереди по шагу к залежи всё ещё свой лагерь — обход не кончился.
func _haul_skirting(e: GameState.Enemy) -> bool:
	if e.haul_node < 0 or e.haul_node >= st.nodes.size():
		return false
	var n: GameState.ResNode = st.nodes[e.haul_node]
	var step := float(Defs.ENEMIES["hauler"]["speed"]) * Defs.TICK
	var here := WorldMap.cell_of(e.pos.x, e.pos.z)
	var bump := _haul_bump_cell(e.pos, n.pos, step)
	return _haul_own_wall(here, e.camp) or _haul_own_wall(bump, e.camp)


## Меньше всего на складе. При равенстве трое расходятся по дереву, камню и железу,
## иначе все носят дерево, и железо за день не начинается.
func _haul_want(e: GameState.Enemy) -> String:
	var bag: Dictionary = st.base_stock[e.camp]
	var order: Array[String] = ["wood", "stone", "iron"]
	var best := 1 << 30
	var tied: Array[String] = []
	for res in order:
		var n := int(bag.get(res, 0))
		if n < best:
			best = n
			tied = [res]
		elif n == best:
			tied.append(res)
	return tied[e.id % tied.size()]


func _haul_pick(e: GameState.Enemy) -> int:
	var want := _haul_want(e)
	var claimed := {}
	for o in st.enemies.values():
		var other: GameState.Enemy = o
		if other == e or not other.alive or other.kind != "hauler":
			continue
		if other.haul_node >= 0:
			claimed[other.haul_node] = true
	if _haul_indexed < st.nodes.size():
		_haul_index()
	# Сначала нужный ресурс, затем остальные. При равной дальности выигрывает
	# прежняя первая залежь карты (меньший id). Дальние прямые зря не проверяем.
	var order: Array[Array] = []
	for n: GameState.ResNode in _haul_nodes[e.camp]:
		if n.left <= 0 or n.kind == "sapling" or claimed.has(n.id) or float(_haul_bad.get(n.id, 0.0)) > st.time:
			continue
		var preferred := String(Defs.NODES[n.kind]["res"]) == want
		order.append([0 if preferred else 1, _xz(e.pos, n.pos), n.id])
	order.sort()
	for row in order:
		var n := st.nodes[int(row[2])]
		if _haul_clear(e.pos, n.pos, e.camp):
			return n.id
	return -1


## Ворота, ямы и стоянки не двигаются. На рассвете всем носильщикам одной базы
## нужен один и тот же список. Лесник дописывает саженцы в конец, при росте
## меняется вид той же залежи. Остаток и свободную прямую проверяем в момент выбора.
func _haul_index() -> void:
	if _haul_nodes.is_empty():
		for i in Defs.BASES.size():
			_haul_nodes.append([])
	if _haul_indexed == st.nodes.size():
		return
	var pits := PackedVector3Array()
	for s: GameState.Struct in st.structs:
		if s.kind == "quarry" or s.kind == "mine":
			pits.append(s.pos)
	for i in range(_haul_indexed, st.nodes.size()):
		var n := st.nodes[i]
		if not _haul_site_ok(n, pits):
			continue
		for camp in Defs.BASES.size():
			if _haul_in_range(Defs.BASES[camp]["gate"], n.pos):
				_haul_nodes[camp].append(n)
	_haul_indexed = st.nodes.size()


func _haul_in_range(gate: Vector3, pos: Vector3) -> bool:
	if _xz(gate, pos) > Defs.HAUL_REACH:
		return false
	if gate.x * pos.x + gate.z * pos.z <= 0.0:
		return false
	var gate_d := sqrt(gate.x * gate.x + gate.z * gate.z)
	var node_d := sqrt(pos.x * pos.x + pos.z * pos.z)
	return node_d <= gate_d + 12.0


func _haul_site_ok(n: GameState.ResNode, pits: PackedVector3Array) -> bool:
	if n.kind != "tree" and n.kind != "stone" and n.kind != "rock" and n.kind != "iron" and n.kind != "sapling":
		return false
	if st.inside_walls(n.pos):
		return false
	for pit in pits:
		if _xz(pit, n.pos) < Defs.HAUL_PIT:
			return false
	for raw in Defs.CAMPS:
		var camp: Dictionary = raw
		var at: Vector3 = camp["at"]
		if _xz(at, n.pos) < Defs.HAUL_CAMP:
			return false
	return true


## Прямая не задевает двор, скалу, воду без моста и чужие стены.
## Свой лагерь — не стена: укрытие в тылу, залежь к замку, прямая режет свои дома.
## Ствол на пути не запрет: носильщик обходит его шагом, клетка самой залежи в проверку не входит.
func _haul_clear(a: Vector3, b: Vector3, camp: int) -> bool:
	var dx := b.x - a.x
	var dz := b.z - a.z
	var len2 := dx * dx + dz * dz
	if len2 < 0.01:
		return not st.inside_walls(a)
	var len := sqrt(len2)
	var t := clampf(-(a.x * dx + a.z * dz) / len2, 0.0, 1.0)
	var cx := a.x + dx * t
	var cz := a.z + dz * t
	if cx * cx + cz * cz < (Defs.WALL + 4.0) * (Defs.WALL + 4.0):
		return false
	var stop := maxf(len - Defs.GATHER_REACH, 0.0)
	var steps := int(stop / 2.0) + 1
	for i in steps:
		var along := minf(float(i) * 2.0, stop)
		var p := Vector3(a.x + dx * along / len, 0.0, a.z + dz * along / len)
		if st.inside_walls(p):
			return false
		if not _haul_ground(WorldMap.cell_of(p.x, p.z), camp):
			return false
	return true


func _haul_ground(cell: int, camp: int) -> bool:
	if cell < 0 or cell >= map.cells.size() or st.moat[cell] == GameState.CLIFF:
		return false
	var kind := map.cells[cell]
	if kind == WorldMap.ROCK:
		return false
	if kind == WorldMap.WATER:
		var b := st.bridge_at[cell]
		return b > 0 and st.structs[b - 1].alive()
	var s := st.struct_at(cell)
	if s != null and s.blocks and s.alive():
		# Частокол и дома своей базы. Чужой лагерь и замок игрока по-прежнему стена.
		if camp >= 0 and s.camp == camp:
			return true
		return false
	return true


# ---------- герои ----------

func _tick_heroes(dt: float) -> void:
	for h: GameState.Hero in st.heroes.values():
		var spin := h.spin_left > 0.0
		var waves := h.rain_waves
		HeroTechniques.tick(self, h, dt)
		if h.alive and h.mount < 0:
			if spin and h.spin_left == 0.0:
				CampGuards.area(self, h, false)
				PowderWagon.area(self, h, h.pos, h.spin_radius())
			for i in range(waves, h.rain_waves):
				CampGuards.area(self, h, true)
				PowderWagon.area(self, h, h.rain_pos, h.rain_radius(), true)
		h.attack_cd = maxf(h.attack_cd - dt, 0.0)
		h.shoot_cd = maxf(h.shoot_cd - dt, 0.0)
		h.dodge_cd = maxf(h.dodge_cd - dt, 0.0)
		h.dodge_left = maxf(h.dodge_left - dt, 0.0)
		h.working = false
		if h.slow > 0.0:
			h.slow = maxf(h.slow - dt, 0.0)
		if not h.alive:
			# Живой напарник, держащий E рядом, ускоряет подъём. Правило то же, что в подсказке.
			var rate := 1.0
			for other: GameState.Hero in st.heroes.values():
				if other.revive_until > st.time and st.revive_offer(other).get("target") == h:
					rate = Defs.REVIVE_MUL
					break
			h.respawn -= dt * rate
			if h.respawn <= 0.0:
				h.alive = true
				h.hp = h.max_hp
				h.pos = _spawn_point(h.slot)
				h.mark = h.pos
				h.slow = 0.0
				events.append(["warp", h.id, h.pos])
				_fx("respawn", h.pos)
			continue
		if h.mount >= 0:
			var tower := st.structs[h.mount]
			h.pos = Vector3(tower.pos.x, tower.top, tower.pos.z)
			h.moving = false
			h.mark = h.pos
			continue
		if h.slow > 0.0:
			_rein_hero(h, dt)
		else:
			h.mark = h.pos
		if h.swing >= 0.0:
			h.swing -= dt
			if h.swing < 0.0:
				_sword_hit(h)
		var inside := st.hero_sheltered(h.pos)
		if inside and h.carried() > 0:
			var stock: Dictionary = st.stock.duplicate()
			# К моменту показа события мешок уже пуст, а у клиента снимок может запоздать.
			var delivered := h.carry.duplicate()
			for key in h.carry:
				stock[key] = int(stock.get(key, 0)) + int(h.carry[key])
				h.carry[key] = 0
			_emit(["stock", stock])
			_fx("deposit", h.pos, h.id, delivered)
		if inside and h.hp < h.max_hp:
			var before := h.hp
			var infirmary := st.has_building("infirmary")
			var mul: float = Defs.INFIRMARY_REGEN_MUL if infirmary else 1.0
			var regen := Defs.HERO_REGEN * mul + (Defs.WILD_REGEN if h.relics.has("altar_dew") else 0.0)
			h.hp = minf(h.hp + regen * dt, h.max_hp)
			# Без лазарета жизнь всё так же растёт, но цифры нет.
			if infirmary:
				_float_heal(_num_key("h", h.id), h.hp - before, h.pos + Vector3(0, 1.2, 0))
		if st.time < h.repair_until:
			_repair(h, dt)
		for bag: GameState.Bag in st.bags.values():
			if Vector2(bag.pos.x - h.pos.x, bag.pos.z - h.pos.z).length() >= 1.8:
				continue
			var room := st.carry_cap() - h.carried()
			if room <= 0:
				break
			# Исходный словарь ещё может уйти клиенту в событии выпадения.
			var left := {}
			var taken := 0
			for key in bag.carry:
				var have := int(bag.carry[key])
				var got := mini(have, room)
				h.carry[key] = int(h.carry.get(key, 0)) + got
				room -= got
				taken += got
				if have > got:
					left[key] = have - got
			if taken == 0:
				continue
			if left.is_empty():
				_emit(["bag", bag.id, null, null])
			elif bag.kind == "crystal":
				_emit(["bag", bag.id, bag.pos, left, bag.kind])
			else:
				_emit(["bag", bag.id, bag.pos, left])
			if bag.kind == "crystal":
				_fx("crystal", h.pos, taken)
			else:
				_fx("deposit", h.pos)
			break


func _sword_hit(h: GameState.Hero) -> void:
	var dir := h.swing_dir
	if h.enchant == "fire":
		BroodWeb.swing(self, h)
	if st.powder.get("status") == "supply":
		PowderWagon.sword(self, h, dir)
	var dmg := (Defs.SWORD_DMG + (Defs.WILD_SWORD if h.relics.has("wolf_fang") else 0.0)) * _forge()
	if h.gear == "blade":
		dmg *= 1.0 + Defs.BLADE_BONUS
	var first_hit := true
	for e: GameState.Enemy in st.enemies.values():
		if not st.sword_reaches(h, e, dir):
			continue
		if HeroTechniques.sword_hit(self, h, e, dmg, first_hit):
			first_hit = false
	# Весь взмах наносит одинаковый урон, даже если он завершает испытание.
	if not first_hit and h.combo == Defs.COMBO_DAMAGE.size():
		HeroRelics.advance(self, h, "anvil")
	# Постройки вражеских баз ломаются мечом по тем же правилам дуги, что и враги.
	for s: GameState.Struct in st.structs:
		# Недострой ещё не breakable: в сумму прочности мира он не входит,
		# но меч его ломает. Готовый дом базы — как раньше, пока жив.
		if s.camp < 0 or not ((s.breakable() and s.alive()) or _camp_raising(s)):
			continue
		if _dist_to_cells(h.pos, s.cells) > Defs.SWORD_RANGE:
			continue
		var to_s := Vector3(s.pos.x - h.pos.x, 0, s.pos.z - h.pos.z)
		var d_s := to_s.length()
		if d_s > 0.7 and to_s.dot(dir) / d_s < Defs.SWORD_ARC:
			continue
		_damage_struct(s, dmg, (h.pos + s.pos) * 0.5 + Vector3(0, 1.2, 0), "sword", h.id)
	var got: Dictionary = st.gather_target(h, dir)
	if not got.is_empty():
		if got.has("room_hint"):
			_say(h.id, got["room_hint"])
			return
		var res := String(got["res"])
		var gain := int(got["gain"])
		var gain2 := int(got.get("gain2", 0))
		h.carry[res] = int(h.carry[res]) + gain
		if gain2 > 0:
			var res2 := String(got["res2"])
			h.carry[res2] = int(h.carry[res2]) + gain2
		if got["what"] == "berry":
			# Не меняем массив на месте: его может ещё ждать отправка второму игроку.
			var bushes := st.berries.duplicate()
			bushes.remove_at(int(got["index"]))
			_emit(["berries", bushes])
			_fx("berry", got["pos"], gain)
		elif String(got["what"]) == "node":
			var best: GameState.ResNode = got["node"]
			_emit(["node", best.id, got["left_after"]])
			if gain2 > 0:
				events.append(["fx", "chop", best.pos, best.id, gain, gain2])
			else:
				_fx("chop", best.pos, best.id, gain)
		else:
			var face: GameState.Struct = got["s"]
			_fx("chop", face.pos, -1 if String(got["what"]) == "quarry" else MINE_NODE, gain)


## Смотрим на направление прилёта, даже если стрелок уже погиб.
## За спиной щитника защита одна, сколько бы щитов ни перекрывали выстрел.
func _guarded_damage(pos: Vector3, shot: GameState.Shot) -> float:
	var source := -shot.dir if shot.kind == "arrow" else shot.from - shot.to
	source.y = 0.0
	source = source.normalized()
	for guard: GameState.Soldier in st.soldiers.values():
		if guard.kind != "guardian" or not guard.alive or guard.hidden:
			continue
		var offset := guard.pos - pos
		if offset.length_squared() > Defs.GUARDIAN_COVER * Defs.GUARDIAN_COVER:
			continue
		var front := Vector3(-sin(guard.yaw), 0.0, -cos(guard.yaw))
		if front.dot(source) < Defs.GUARDIAN_FRONT:
			continue
		if not offset.is_zero_approx():
			if offset.dot(front) <= 0.0 or offset.dot(source) <= 0.0:
				continue
			if absf(offset.cross(front).y) > Defs.GUARDIAN_SIDE or not _clear_line(guard.pos, pos):
				continue
		return shot.dmg * (1.0 - Defs.GUARDIAN_REDUCTION)
	return shot.dmg


func _damage_hero(h: GameState.Hero, amount: float, by: String = "", tone: String = "ours", boulder_name: String = "") -> void:
	if not h.alive or h.dodge_left > 0.0:
		return
	var before := h.hp
	if h.gear == "shield":
		amount *= 1.0 - Defs.SHIELD_REDUCTION
	if h.relics.has("altar_guard"):
		amount *= 1.0 - Defs.WILD_GUARD / 100.0
	h.hp -= amount
	if h.hp < 0.0:
		h.hp = 0.0
	# by — вид врага для звука. Урон от этой строки не зависит. tone — цвет цифры.
	_float_hurt(_num_key("h", h.id), before - h.hp, h.pos + Vector3(0, 1.2, 0), tone, h.hp <= 0.0, boulder_name)
	_fx("hero_hit", h.pos + Vector3(0, 1.2, 0), h.id, by)
	if h.hp > 0.0:
		return
	h.alive = false
	LostBell.leave(self, h.id)
	CannonTrophy.leave(self, h.id)
	PowderWagon.leave(self, h.id)
	HeroMagic.cancel_volley(self, h.id)
	HeroTechniques.cancel(h)
	h.hp = 0.0
	h.respawn = Defs.HERO_RESPAWN * (Defs.INFIRMARY_RESPAWN_MUL if st.has_building("infirmary") else 1.0)
	h.moving = false
	h.act = "death"
	h.act_seq += 1
	if h.mount >= 0:
		var s := st.structs[h.mount]
		s.user = -1
		h.mount = -1
		_struct_changed(s)
	if h.carried() > 0:
		_emit(["bag", _next_id, h.pos, h.carry.duplicate()])
		_next_id += 1
		for key in h.carry:
			h.carry[key] = 0
	_fx("hero_down", h.pos, h.id)


func _damage_soldier(u: GameState.Soldier, amount: float, by: String = "", tone: String = "ours", boulder_name: String = "") -> void:
	if not u.alive or amount <= 0.0 or u.hidden:
		return
	var before := u.hp
	u.hp -= amount
	if u.hp < 0.0:
		u.hp = 0.0
	_float_hurt(_num_key("u", u.id), before - u.hp, u.pos + Vector3(0, 1.1, 0), tone, u.hp <= 0.0, boulder_name)
	_fx("soldier_hit", u.pos + Vector3(0, 1.1, 0), u.id, by)
	if u.hp > 0.0:
		return
	u.alive = false
	u.web_left = 0.0
	HeroMagic.release(self, u)
	if st.meal == "hearty":
		u.max_hp = st.soldier_max_hp(u)
	u.hp = 0.0
	u.moving = false
	u.target = -1
	u.working = false
	u.hidden = false
	u.job = ""
	u.node_id = -1
	u.bag_id = -1
	u.fix_id = -1
	if u.depot_id >= 0:
		DepotHaul.return_cargo(self, u)
	u.carry_n = 0
	u.carry_res = ""
	u.cd = 0.6
	u.died = st.time
	LostBell.fallen(self, u)
	_griffin.erase(u.id)
	_release_crew(u)
	_fx("soldier_down", u.pos, u.id)


func _hero_xp(h: GameState.Hero, amount: int) -> void:
	var level := h.level
	h.xp += amount
	var reached := h.level
	var training := mini(reached, Defs.HERO_TRAINING_LIMIT) - mini(level, Defs.HERO_TRAINING_LIMIT)
	h.ability_points += training * Defs.HERO_POINTS_PER_LEVEL
	h.mastery_points += (reached - level - training) * Defs.MASTERY_POINTS_PER_LEVEL


func _earn_xp(u: GameState.Soldier, points: float) -> void:
	if points <= 0.0:
		return
	var before := u.veteran()
	u.xp_frac += points
	var whole := floori(u.xp_frac)
	u.xp_frac -= whole
	u.xp += whole
	if not before and u.veteran():
		u.max_hp = st.soldier_max_hp(u)


## Измеритель боя перехватывает _damage_enemy. Передаём ему прежний id героя,
## а вклад солдата считаем по результату того же удара, уже после брони.
func _garrison_hit(e: GameState.Enemy, amount: float, how: String, soldier_id: int, hero_id: int = -1, tone: String = "foe", watch := false, breach := false) -> void:
	var u: GameState.Soldier = st.soldiers.get(soldier_id)
	if u == null or hero_id >= 0:
		_damage_enemy(e, amount, how, hero_id, tone, breach)
		return
	if not e.alive or amount <= 0.0 or e.egg_time > Defs.PHOENIX_HATCH:
		return
	# Добивший не помогает сам себе. Выживет цель — вернём бойца в список.
	e.helpers.erase(u.id)
	var before := e.hp
	var egg := e.egg_time
	_striker = u
	_from_watch = watch
	_damage_enemy(e, amount, how, hero_id, tone, breach)
	_striker = null
	_from_watch = false
	var lost := before if egg == 0.0 and e.egg_time > 0.0 else before - e.hp
	_earn_xp(u, lost * Defs.XP_DAMAGE)
	if e.alive:
		e.helpers[u.id] = true
	else:
		u.kills += 1


# ---------- враги ----------

func _damage_enemy(e: GameState.Enemy, amount: float, how: String, hero_id: int = -1, tone: String = "foe", breach := false) -> void:
	if not e.alive or e.egg_time > Defs.PHOENIX_HATCH:
		return
	var hero: GameState.Hero = st.heroes.get(hero_id)
	if hero != null:
		amount *= 1.0 + hero.mastery_bonus("damage") / 100.0
	if how == "arrow":
		amount *= 1.0 - float(Defs.ENEMIES[e.kind].get("armor", 0.0))
	elif not breach and hero_id < 0 and how in ["bolt", "boulder", "yard_ball"]:
		amount *= 1.0 - st.artillery_protection(e)
	elif e.kind == "shieldbearer" and amount > 0.0 and how in ["sword", "knife", "claw"]:
		e.shield_down = true
	var before := e.hp
	e.hp -= amount
	if hero_id < 0 and amount > 0.0 and _fire_marks.has(e.id) and how in ["arrow", "musket", "bolt", "yard_ball"]:
		for band: Band in _bands.values():
			if band.shooter == e.id:
				band.reply_by = 0.0
	if e.hp < 0.0:
		e.hp = 0.0
	var falls := e.hp <= 0.0 and e.kind == "phoenix" and e.egg_time == 0.0 and not e.retreat
	if st.is_night():
		_tally.hit(e, before - e.hp, how, hero, _striker, _from_watch, falls)
	if e.wild_owner != "" and e.hp < before and hero != null and hero.look == e.wild_owner:
		WildQuests.contact(self, e)
	if hero != null and e.hp < before and (e.hp > 0.0 or falls):
		e.hero_helpers[hero.look] = true
	# Броня стрелы уже в amount. Цифра — сколько жизни реально ушло, не замах.
	_float_hurt(_num_key("e", e.id), before - e.hp, e.pos + Vector3(0, 1.0 + e.lift, 0), tone, e.hp <= 0.0)
	_fx("hit", e.pos + Vector3(0, 1.0 + e.lift, 0), e.id, how)
	if falls:
		Phoenix.fall(self, e)
		return
	if e.hp <= 0.0:
		e.alive = false
		e.hp = 0.0
		e.moving = false
		e.air = false
		e.form = false
		e.lift = 0.0
		e.died = st.time
		if e.kind == "elephant" and how != "siege" and st.breech == -2:
			_breech_pending = true
		if e.kind == "cannon" and how != "siege":
			CannonTrophy.drop(self, e.pos)
		if e.trophy_guard and e.id not in _bell_guards:
			CannonTrophy.killed(self, e)
		if e.kind == "phoenix":
			e.spent = true
			if e.egg_time > 0.0:
				FireOath.drop(self, e)
				_fx("phoenix", e.pos, "broken")
		if e.ambusher:
			_escort.killed(e)
		# Некромант не должен поднимать труп внутри непроходимой вышки.
		if e.watch_id >= 0 or e.wild_owner != "" or e.trophy_guard:
			e.spent = true
		# Уход пустой осадной машины после высадки не считается добиванием.
		if how != "siege" and e.wild_owner == "":
			if hero != null:
				_hero_xp(hero, Defs.HERO_XP_KILL)
			for other: GameState.Hero in st.heroes.values():
				if other != hero and e.hero_helpers.has(other.look):
					_hero_xp(other, Defs.HERO_XP_ASSIST)
			for id in e.helpers:
				var helper: GameState.Soldier = st.soldiers.get(id)
				if helper != null:
					_earn_xp(helper, Defs.XP_ASSIST)
		e.helpers.clear()
		e.hero_helpers.clear()
		e.pos.y = st.ground(e.pos.x, e.pos.z)
		if how == "arrow":
			fell_arrow += 1
		elif how == "bolt":
			fell_bolt += 1
		elif how == "boulder":
			fell_boulder += 1
		elif how == "sword":
			fell_sword += 1
		_fx("die", e.pos, e.id, e.kind)
		if hero != null and hero.alive:
			_fx("hero_kill", hero.pos, hero.look, e.kind)
		if not e.risen and e.wild_owner == "":
			_drop_crystals(e)


## Крупный враг оставляет россыпь. Высота полёта не считается: кристалл падает на землю под ним.
## Вода и скала — в ближайшую клетку, куда герой может встать.
func _drop_crystals(e: GameState.Enemy) -> void:
	var n := int(Defs.ENEMIES[e.kind].get("crystals", 0))
	if n <= 0:
		return
	var at := _crystal_ground(e.pos)
	_emit(["bag", _next_id, at, {"crystal": n}, "crystal"])
	_next_id += 1


func _crystal_ground(at: Vector3) -> Vector3:
	if st.hero_fits(at.x, at.z):
		return Vector3(at.x, st.ground(at.x, at.z), at.z)
	for ring in range(1, 40):
		var r := float(ring) * Defs.CELL
		var steps := 8 + ring
		for k in steps:
			var a := TAU * float(k) / float(steps)
			var x := at.x + cos(a) * r
			var z := at.z + sin(a) * r
			if st.hero_fits(x, z):
				return Vector3(x, st.ground(x, z), z)
	return Vector3(at.x, st.ground(at.x, at.z), at.z)


func _stone_hit(before: float, source: String) -> void:
	var lost := before - st.sanctuary.hp
	if lost <= 0.0:
		return
	if source == "":
		source = "unknown"
	if st.is_night():
		_tally.stone_hit(source, lost, st.night_time)
	if st.sanctuary.hp <= 0.0:
		_emit(["over", "defeat", _tally.fall(st, source)])


## Для сводки источник бывает известен и у удара без отдельного звука (дыхание, взрыв).
func _damage_struct(s: GameState.Struct, amount: float, at: Vector3, by: String = "", hero_id: int = -1, source: String = "") -> void:
	# Пустой вид оставляет в событии число урона. Имя нужно звуку поверх треска.
	if s.kind in ["wall", "gate"] and s.camp < 0:
		amount *= Chronicle.guard(st, s.kind)
	var blow: Variant = by if by != "" else amount
	var raising := _camp_raising(s)
	if not raising and (not s.breakable() or not s.alive()):
		return
	if s.kind == "camp_watch" and amount >= s.hp:
		_watch_lost[s.id] = st.day
		var guard := _watch_guard(s)
		if guard != null:
			_damage_enemy(guard, guard.hp, "collapse")
	# Проверяем казармы после снятия прочности: уже разрушенная охрану не выпускает.
	var hp := s.hp
	s.hp = maxf(hp - amount, 0.0)
	if s.kind == "camp_workshop" and s.hp <= 0.0:
		_camp_training.ruin(s)
	if s.camp >= 0 and s.hp < hp and st.heroes.has(hero_id):
		if s.hp <= 0.0 and st.camp_raid_target(s):
			s.raid_day = st.day
		_camp_guards.alarm(self, s.camp, hero_id)
	# Недострой ещё не преграда. Слом возвращает пустую площадку: склад уже потрачен,
	# база заложит дом заново. Руины готового дома идут прежним путём, ниже.
	if raising:
		if s.hp <= 0.0:
			s.hp = 0.0
			s.burn = 0.0
			_struct_changed(s)
			_fx("collapse", s.pos, s.id)
		else:
			_struct_changed(s)
			_fx("struct_hit", at, s.id, blow)
		return
	var before := hp / s.max_hp
	var after := s.hp / s.max_hp
	if s.hp <= 0.0:
		s.burn = 0.0
		if s.kind == "bridge":
			# Пока поле путей пересобирается, своим уже нельзя шагать на воду.
			_open_gen = -1
	if s.kind != "farm" and (s.hp <= 0.0 or before >= 0.4 and after < 0.4):
		_dirty = true
	_struct_changed(s)
	_fx("struct_hit", at, s.id, blow)
	if s.hp <= 0.0:
		_fx("collapse", s.pos, s.id)
		if s.slot:
			if s.kind in Defs.GUN_SITES and st.heroes.has(s.user):
				_use(st.heroes[s.user], {"what": "dismount", "s": s})
			_drop_crew(s)
	if s.kind == "sanctuary":
		_stone_hit(hp, source if source != "" else by)


func _tick_enemy(e: GameState.Enemy, dt: float) -> void:
	var d: Dictionary = Defs.ENEMIES[e.kind]
	if not e.alive:
		if e.died < 0.0:
			e.died = st.time
			e.air = false
			e.form = false
			e.lift = 0.0
			e.pos.y = st.ground(e.pos.x, e.pos.z)
		if st.time - e.died > Defs.CORPSE_TIME:
			_forget_enemy(e)
		return
	if e.egg_time > 0.0:
		Phoenix.incubate(self, e, dt)
		return
	if e.watch_id >= 0:
		_watch_step(e, d, dt)
		return
	if e.slow > 0.0:
		e.slow = maxf(e.slow - dt, 0.0)
	if e.web_cd > 0.0:
		e.web_cd = maxf(0.0, e.web_cd - dt)
	_wall_bump = null
	var x0 := e.pos.x
	var z0 := e.pos.z
	_move_enemy(e, d, dt)
	if not st.moat_owner.is_empty() and _flies(e) and st.moat_at(WorldMap.cell_of(e.pos.x, e.pos.z)):
		e.pos.y = map.height(e.pos.x, e.pos.z)
	if d["move"] == "climb":
		_climb_lift(e, dt)
	_note_step(e, x0, z0)
	if e.kind == "elephant" and not e.retreat and e.camp < 0:
		_elephant_gun(e, dt)


## Ствол закреплён вдоль спины. После шага проверяем луч по новому повороту
## корпуса, не меняя путь, скорость и замах бивней. Ближнюю стену перед
## головой нельзя пропустить лишь потому, что дуло уже выступило за неё.
func _elephant_gun(e: GameState.Enemy, dt: float) -> void:
	e.howdah_cd = maxf(0.0, e.howdah_cd - dt)
	if e.howdah_cd > 0.0:
		return
	var gun: Dictionary = Defs.ENEMIES[e.kind].howdah
	e.howdah_cd = gun.seek
	var forward := Vector3.FORWARD.rotated(Vector3.UP, e.yaw)
	var offset: Vector3 = gun.muzzle
	var muzzle := e.pos + offset.rotated(Vector3.UP, e.yaw)
	var step := Defs.CELL * 0.25
	var limit := float(gun.reach) - offset.z
	for i in range(1, int(limit / step) + 1):
		var aim := e.pos + forward * (step * i)
		var s := st.struct_at(WorldMap.cell_of(aim.x, aim.z))
		if s == null or not s.blocks or not s.alive():
			continue
		var top := st.shot_top(s)
		if top <= s.pos.y:
			continue
		if s.camp >= 0 or not s.breakable() or step * i <= -offset.z:
			return
		# В точности на стыке клеток проверка полёта заканчивается ещё
		# в предыдущей клетке. Целимся чуть глубже, пока это та же преграда.
		var inside := aim + forward * (step * 0.5)
		if st.struct_at(WorldMap.cell_of(inside.x, inside.z)) == s:
			aim = inside
		aim.y = clampf(muzzle.y, lerpf(s.pos.y, top, 0.25), lerpf(s.pos.y, top, 0.8))
		if muzzle.distance_to(aim) <= float(gun.reach):
			var shot: GameState.Shot = fire_enemy_ball(e, muzzle, aim, e.damage(gun.damage))
			if shot != null:
				e.howdah_cd = gun.reload
		return


## Куда реально сдвинулся за этот тик. Нулевой шаг — упёрся, упреждение не ведём.
func _note_step(e: GameState.Enemy, x0: float, z0: float) -> void:
	var dx := e.pos.x - x0
	var dz := e.pos.z - z0
	if dx * dx + dz * dz < 0.000004:
		e.step_x = 0.0
		e.step_z = 0.0
		return
	var inv := 1.0 / sqrt(dx * dx + dz * dz)
	e.step_x = dx * inv
	e.step_z = dz * inv


## Ход врага: куда идти и бить. Высоту после шага обновляет _tick_enemy.
func _move_enemy(e: GameState.Enemy, d: Dictionary, dt: float) -> void:
	if e.bridge_builder:
		_bridge_step(e, d, dt)
		return
	# Отступающий по пределу ночи не дерётся и не слушает роль: бежит к воротам.
	if e.retreat:
		_retreat_step(e, d, dt)
		return
	if e.flag_left > 0.0:
		FalseFlag.step(self, e, d, dt)
		return
	# Носильщик не бьёт и не идёт по полю к замку: свой ход, склад и укрытие.
	if String(d["role"]) == "hauler":
		_haul_step(e, d, dt)
		return
	# Поле загорается на пути штурмующих. Цель и направление движения не меняем.
	if e.camp < 0 and d["move"] != "fly" and not e.air:
		for field in st.farms:
			if absf(e.pos.z - field.pos.z) > Defs.FARM_HALF.y + Defs.FARM_FIRE_REACH:
				continue
			if field.alive() and field.burn <= 0.0 and st.farm_gap(field, e.pos) <= Defs.FARM_FIRE_REACH:
				_ignite(field, Defs.FARM_FIRE, e.wave_rank)
				_struct_changed(field)
	e.cd = maxf(e.cd - dt, 0.0)
	e.repath -= dt
	# Башня стыкуется со стеной. Цеппелин летит: бомбит стену и высаживается за ней.
	if d["role"] == "deploy":
		if d["move"] == "fly":
			_zeppelin(e, d, dt)
		else:
			_tower(e, d, dt)
		return
	if d["role"] == "healer":
		_shaman_tend(e, d, dt)
	if d["role"] == "drake":
		_drake_support(e)
	if e.attack_t >= 0.0:
		e.attack_t += dt
		var alen := float(d.get("alen", 0.7))
		if not e.hit_done and e.attack_t >= alen * float(d["hit"]):
			e.hit_done = true
			_strike(e, d)
		if e.attack_t >= alen:
			e.attack_t = -1.0
			e.cd = float(d["cd"])
		# Стая кружит и в замахе: иначе круг замирает, а места на нём съезжаются.
		if float(d.get("swarm", 0.0)) <= 0.0 or d["move"] != "fly" or e.camp >= 0:
			e.moving = false
			# Замер не должен оставлять брюхо внутри живой кладки.
			if d["move"] == "fly":
				_flyer_above_wall(e)
			return
	if e.kind == "cannon":
		_cannon_step(e, d, dt)
		return
	if e.wild_owner != "" and e.kind != "wolf":
		WildQuests.attack(self, e, d, dt)
		return
	if e.burrow_owner >= 0 and Burrows.move(self, e, d, dt):
		return
	if e.ambusher:
		_escort.attack(self, e, d, dt)
		return
	if e.id in _powder_guards and PowderWagon.guard(self, e, d, dt):
		return
	if e.trophy_guard:
		_pick_aim(e, d)
		if d.role == "shooter" and _aim_ok:
			_face(e, _aim.pos, dt)
			_begin(e, _hid, -1, _sid)
		else:
			_guard(e, d, dt)
		return
	if e.guard_post >= 0:
		_camp_guards.step(self, e, d, dt)
		return
	if not st.deep_moats.is_empty() and _fill_crossing(e, d, dt):
		return
	# Раньше выбора героя: иначе лучник бросит ворота и пойдёт стрелять в людей.
	if d["role"] == "phoenix":
		Phoenix.step(self, e, d, dt)
		return
	if d["role"] == "incendiary":
		_incendiary(e, d, dt)
		return
	if d["role"] == "drake":
		_drake_step(e, d, dt)
		return
	if d.has("wolf"):
		_ghoul_step(e, d, dt)
		return
	var role_name: String = d["role"]
	if role_name == "vamp":
		_vamp_step(e, d, dt)
		return
	if role_name == "archlich":
		Archlich.step(self, e, d, dt)
		return
	if role_name == "lich":
		_lich_step(e, d, dt)
		return
	if role_name == "raiser":
		_raiser_step(e, d, dt)
		return
	if role_name == "mage":
		_mage(e, d, dt)
		return
	if _tail_step(e, d, dt):
		return
	if e.kind == "broodmother":
		_clear_aim()
		var prey := BroodWeb.hunt(self, e)
		if prey != null:
			_set_soldier_aim(prey)
	else:
		_pick_aim(e, d)
	if e.camp >= 0:
		_guard(e, d, dt)
		return
	var move: String = d["move"]
	if move == "fly":
		_fly(e, d, dt)
		return
	if _aim_ok:
		var aim_pos := _aim.pos
		var dist := _xz(e.pos, aim_pos)
		var reach := GameState.bow_reach(float(d["range"]), e.pos.y, aim_pos.y) if d["role"] == "shooter" else float(d["reach"]) + _aim.radius
		if dist <= reach:
			_face(e, aim_pos, dt)
			_begin(e, _hid, -1, _sid)
			return
		if _aim.mount < 0:
			_steer(e, d, aim_pos, dt, 1.0)
			return
	# Мини-склад стоит в стороне от дорог. Пешие по пути ломают его в упор,
	# но за ним не сворачивают и ближнюю цель среди защитников не бросают.
	if st.structs.size() > map.structs.size() and d["role"] == "melee":
		for i in range(map.structs.size(), st.structs.size()):
			var depot := st.structs[i]
			if depot.kind == "depot" and depot.alive() and _dist_struct(e.pos, depot) <= float(d["reach"]):
				_face(e, depot.pos, dt)
				_begin(e, -1, depot.id)
				return
	if d["role"] == "siege":
		if bool(d.get("lob", false)):
			if _lob_act(e, d, dt):
				return
		else:
			if e.repath <= 0.0:
				e.repath = 1.0
				e.target_struct = _siege_target(e, d)
			if e.target_struct >= 0 and st.structs[e.target_struct].alive():
				_face(e, st.structs[e.target_struct].pos, dt)
				_begin(e, -1, e.target_struct)
				return
	if d["role"] == "healer":
		_shaman_follow(e, d, dt)
		return
	var from_back: bool = bool(d.get("back", false)) and d["role"] == "shooter"
	if from_back:
		if _back_shot(e, d, dt):
			return
	var from_siege: bool = d["role"] == "siege"
	_slid = false
	var from_pos := e.pos
	_follow(e, d, dt)
	# Путь ушёл в пролом, стена осталась сбоку. Боковой шаг толпу не разбирает —
	# выстрел идёт, даже если за тик тело уже чуть съехало.
	# Тролль так же: цель на пути дальше броска, а целая стена рядом.
	var stuck_step := _xz(from_pos, e.pos) < 0.02 or (from_siege and _siege_stalled(e))
	if e.attack_t < 0.0 and (from_back and (_slid or stuck_step) or (from_siege and stuck_step)):
		_near_wall_shot(e, d, dt)


var _slid := false     # этот ход ушли вбок из толпы: лучнику сзади есть повод выстрелить


## Осадный за спинами своих в проломе качается в толпе на сантиметры и шагом «упёрся» не считается.
## Не ушёл дальше метра за SIEGE_STALL секунд — тоже застой: бросает в ближайшую постройку.
func _siege_stalled(e: GameState.Enemy) -> bool:
	var rec: Variant = _siege_wait.get(e.id)
	if rec == null or _xz(rec[0], e.pos) > 1.0:
		_siege_wait[e.id] = [e.pos, st.time]
		return false
	return st.time - float(rec[1]) >= Defs.SIEGE_STALL
var _hid := -1
var _sid := -1


func _clear_aim() -> void:
	_aim.hero = null
	_aim.soldier = null
	_aim.mount = -1
	_aim_ok = false
	_hid = -1
	_sid = -1


func _set_hero_aim(h: GameState.Hero) -> void:
	_aim.hero = h
	_aim.soldier = null
	_aim.pos = h.pos
	_aim.radius = Defs.HERO_RADIUS
	_aim.mount = h.mount
	_aim_ok = true
	_hid = h.id
	_sid = -1


func _set_soldier_aim(u: GameState.Soldier) -> void:
	_aim.hero = null
	_aim.soldier = u
	_aim.pos = u.pos
	_aim.radius = float(Defs.SOLDIERS[u.kind]["r"])
	# На площадке — как герой у орудия: с земли к нему не идут.
	_aim.mount = u.crew if st.on_platform(u) else -1
	_aim_ok = true
	_hid = -1
	_sid = u.id


func _aim_alive() -> bool:
	if _aim.hero != null:
		return _aim.hero.alive
	return _aim.soldier != null and _aim.soldier.alive


func _damage_aim(amount: float, by: String = "") -> void:
	if _aim.hero != null:
		_note_torch_hit(_aim.hero.pos)
		_damage_hero(_aim.hero, amount, by)
	elif _aim.soldier != null:
		_note_torch_hit(_aim.soldier.pos)
		_damage_soldier(_aim.soldier, amount, by)


## У кромки стены шаг проверки прохода может пропустить кладку.
## Проверяем и перепад, и всю линию удара, включая углы стоящих построек.
func _melee_clear(e: GameState.Enemy, pos: Vector3, climb: bool) -> bool:
	var feet := e.pos + Vector3.UP * e.lift
	if absf(feet.y - pos.y) > Defs.SWORD_LIFT:
		return false
	# В общей клетке между бойцами нет преграды, даже если под ними стоит строение.
	var from := WorldMap.cell_of(e.pos.x, e.pos.z)
	var to := WorldMap.cell_of(pos.x, pos.z)
	if from == to:
		return true
	if not _clear(e.pos, pos, climb):
		return false
	# Паук должен сначала перебраться на гребень. Наверху зубцы не мешают укусу вдоль стены.
	if climb and _living_wall(to) != null:
		return _living_wall(from) != null
	return _shot_line(feet + Vector3.UP, pos + Vector3.UP, -1) > 1.0


## Огр по-прежнему достаёт дубиной до края. Дозорные на вышках стреляют независимо от роли.
func _foot_melee(e: GameState.Enemy, d: Dictionary) -> bool:
	return e.kind != "ogre" and e.watch_id < 0 and d["move"] != "fly" and d["role"] in ["melee", "hunter", "healer", "siege", "vamp"]


func _melee_aim_clear(e: GameState.Enemy, d: Dictionary) -> bool:
	if _aim.mount >= 0 or (_aim.soldier != null and (_aim.soldier.hidden or _griffin_high(_aim.soldier))):
		return false
	return _melee_clear(e, _aim.pos, d["move"] == "climb")


## Героя и солдата проверяем одинаково. Стрелку нужна та же линия, по которой полетит стрела.
func _aim_clear(e: GameState.Enemy, d: Dictionary, pos: Vector3) -> bool:
	if d["role"] == "shooter":
		return _shot_line(e.pos + Vector3(0, 1.4, 0), pos + Vector3.UP, -1) > 1.0
	if d["move"] == "fly":
		return true
	var climb: bool = d["move"] == "climb"
	if _foot_melee(e, d):
		return _melee_clear(e, pos, climb)
	return e.camp >= 0 or _clear(e.pos, pos, climb)


## Ближайший герой или солдат в радиусе агро. Машины и сапёр не выбирают никого.
## При равной дистанции остаётся герой: без солдат выбор тот же, что был раньше.
func _pick_aim(e: GameState.Enemy, d: Dictionary) -> void:
	# Прямые поля, без вызова: это каждый враг каждый тик, в том числе когда солдат ещё нет.
	_aim.hero = null
	_aim.soldier = null
	_aim.mount = -1
	_aim_ok = false
	_hid = -1
	_sid = -1
	if d.get("machine", false) or d["role"] == "bomber":
		return
	var role: String = d["role"]
	var aggro := Defs.AGGRO
	if e.camp >= 0:
		aggro = Defs.AGGRO_CAMP
	elif role == "hunter":
		aggro = Defs.AGGRO_HUNTER if d["move"] != "fly" else Defs.AGGRO_FLY
	elif role == "shooter":
		aggro = float(d["range"])
	elif role == "siege":
		aggro = Defs.AGGRO_SIEGE
	elif role == "healer" or e.kind == "elephant":
		# Посох и бивни бьют вплотную. Не уводим шамана и слона с пути за героем.
		aggro = float(d["reach"]) + Defs.HERO_RADIUS
	var best_d: float = INF if role == "shooter" else aggro
	var ranged: bool = role == "shooter" or d["move"] == "fly"
	for h: GameState.Hero in st.heroes.values():
		if not h.alive:
			continue
		var dist := _xz(e.pos, h.pos)
		if dist > best_d or (role == "shooter" and dist > GameState.bow_reach(aggro, e.pos.y, h.pos.y)):
			continue
		if h.mount >= 0 and not ranged:
			continue
		if not _aim_clear(e, d, h.pos):
			continue
		best_d = dist
		_aim.hero = h
		_aim.pos = h.pos
		_aim.radius = Defs.HERO_RADIUS
		_aim.mount = h.mount
		_aim_ok = true
		_hid = h.id
	if st.soldiers.is_empty():
		return
	for u: GameState.Soldier in st.soldiers.values():
		if not u.alive or u.hidden:
			continue
		var aloft := st.on_platform(u) or _griffin_high(u)
		# На площадке — как герой у орудия: рукопашные снизу не достают.
		# Грифон выше меча — тот же потолок: снизу его берут только стрелки и летуны.
		if aloft and not ranged:
			continue
		var dist := _xz(e.pos, u.pos)
		# Строго ближе уже выбранного героя: равная дистанция героя не отбирает.
		if _aim.hero != null:
			if dist >= best_d:
				continue
		elif dist > best_d:
			continue
		if role == "shooter" and dist > GameState.bow_reach(aggro, e.pos.y, u.pos.y):
			continue
		if not _aim_clear(e, d, u.pos):
			continue
		best_d = dist
		_set_soldier_aim(u)


## Цель уже назначенного удара. Нет объекта — удар срывается, по строению не переносится.
func _load_target(e: GameState.Enemy) -> bool:
	return _load_person(e.target_hero, e.target_soldier)


func _load_person(hero_id: int, soldier_id: int) -> bool:
	_clear_aim()
	if hero_id >= 0:
		var h: GameState.Hero = st.heroes.get(hero_id)
		if h == null:
			return false
		_set_hero_aim(h)
		return true
	if soldier_id >= 0:
		var u: GameState.Soldier = st.soldiers.get(soldier_id)
		if u == null:
			return false
		_set_soldier_aim(u)
		return true
	return false


## Лечит готовым зарядом. Нет раненых — заряд не тратится и остаётся готов:
## как только раненый появится в радиусе, лечение пройдёт сразу.
func _shaman_tend(e: GameState.Enemy, d: Dictionary, dt: float) -> void:
	var spec: Dictionary = d["heal"]
	var radius: float = spec["range"]
	var wounded: Array[GameState.Enemy] = []
	for o: GameState.Enemy in st.enemies.values():
		if _shaman_patient(e, o, radius):
			wounded.append(o)
	if wounded.is_empty():
		_mend_dry[e.id] = float(_mend_dry.get(e.id, 0.0)) + dt
		return
	_mend_dry[e.id] = 0.0
	# Взмах посохом уже идёт — лечение дождётся его конца, заряд не сгорает.
	if e.attack_t >= 0.0 or st.time < float(_mend_ready.get(e.id, 0.0)):
		return
	var amount: float = spec["hp"]
	var pts: Array = []
	for o: GameState.Enemy in wounded:
		var before := o.hp
		o.hp = minf(o.hp + amount, o.max_hp)
		_float_heal(_num_key("e", o.id), o.hp - before, o.pos + Vector3(0, 1.1, 0))
		pts.append(o.pos + Vector3(0, 1.1, 0))
	e.act_seq += 1
	_mend_ready[e.id] = st.time + float(spec["every"])
	_fx("mend", e.pos + Vector3(0, 1.4, 0), pts, e.kind)


func _shaman_patient(e: GameState.Enemy, o: GameState.Enemy, radius: float) -> bool:
	if o == e or not o.alive or o.camp >= 0 or o.egg_time > 0.0:
		return false
	var od: Dictionary = Defs.ENEMIES[o.kind]
	if od.get("machine", false):
		return false
	if o.hp >= o.max_hp:
		return false
	return _xz(e.pos, o.pos) <= radius


## Боец штурма, за которым держатся шаман и тёмный маг. Машины, лекари, маги и стоянки — нет.
func _shaman_fighter(o: GameState.Enemy) -> bool:
	if not o.alive or o.camp >= 0:
		return false
	var od: Dictionary = Defs.ENEMIES[o.kind]
	if od.get("machine", false):
		return false
	var role: String = od["role"]
	return role != "healer" and role != "mage"


func _shaman_front(e: GameState.Enemy) -> int:
	var best := INF
	var found := false
	for o: GameState.Enemy in st.enemies.values():
		if o == e or not _shaman_fighter(o):
			continue
		found = true
		var cost := _field[WorldMap.cell_of(o.pos.x, o.pos.z)]
		if cost < best:
			best = cost
	return best if found else INF


## Стоит, пока впереди в радиусе rear нет бойца или пока он не ближе gap к переднему.
## Нет бойцов вовсе или lone секунд без своего дела — идёт сам, переднего не обгоняя.
func _shaman_waits(e: GameState.Enemy, d: Dictionary) -> bool:
	if float(_mend_dry.get(e.id, 0.0)) >= float(d["lone"]):
		return false
	var rear: float = d["rear"]
	var gap: float = d["gap"]
	var my := _field[WorldMap.cell_of(e.pos.x, e.pos.z)]
	var any := false
	var ahead := false
	var front_pos := Vector3.ZERO
	var front_cost := INF
	for o: GameState.Enemy in st.enemies.values():
		if o == e or not _shaman_fighter(o):
			continue
		any = true
		var cost := _field[WorldMap.cell_of(o.pos.x, o.pos.z)]
		if cost < front_cost:
			front_cost = cost
			front_pos = o.pos
		if cost < my and _xz(e.pos, o.pos) <= rear:
			ahead = true
	if not any:
		return false
	if not ahead:
		return true
	return _xz(e.pos, front_pos) < gap


## Идёт за строем. Шаг, который впервые выводит на клетку ближе к замку, чем передний
## боец, отменяется. Если шаман уже ближе всех (строй впереди погиб) — идёт дальше,
## иначе так и останется стоять за спиной у того, кто сам к стене не идёт.
func _shaman_follow(e: GameState.Enemy, d: Dictionary, dt: float) -> void:
	if _shaman_waits(e, d):
		e.moving = false
		return
	var front := _shaman_front(e)
	var back := e.pos
	var was := _field[WorldMap.cell_of(back.x, back.z)]
	_follow(e, d, dt)
	if front >= INF:
		return
	var now := _field[WorldMap.cell_of(e.pos.x, e.pos.z)]
	if was >= front and now < front:
		e.pos = back
		e.moving = false


## Стреляет с места, если кто-то уже в range. К цели не идёт: место — позади бойцов.
## Нет цели — lone копится, и маг догоняет строй. В линию идущего сзади он не встаёт:
## стену он не ломает, а клетка у стены как раз та, с которой огненный лучник достаёт дерево.
func _mage(e: GameState.Enemy, d: Dictionary, dt: float) -> void:
	var cross := _behind_cross(e)
	var latched := bool(_lane_hold.get(e.id, false))
	if cross < 1.0:
		latched = true
	elif cross > 4.0:
		latched = false
	_lane_hold[e.id] = latched
	if _mage_mark(e, d):
		_mend_dry[e.id] = 0.0
		if latched and cross < 1.35 and _mage_yield(e, d, dt):
			return
		var pos := _aim.pos
		var hid := _hid
		var sid := _sid
		_face(e, pos, dt)
		_begin(e, hid, -1, sid)
		return
	_mend_dry[e.id] = float(_mend_dry.get(e.id, 0.0)) + dt
	if latched:
		# Уход с линии качается туда-сюда меньше чем на метр. Взмах в стену
		# в радиусе посоха всё равно идёт, стена урона не получает.
		if cross < 1.35 and _mage_yield(e, d, dt):
			_mage_swing(e, d, dt)
			return
		e.moving = false
		_mage_swing(e, d, dt)
		return
	if _mage_waits(e, d) or _mage_wall(e, d) != null:
		e.moving = false
		_mage_swing(e, d, dt)
		return
	var before := e.pos
	_shaman_follow(e, d, dt)
	# Шаг к замку отменился или толпа не пустила. Флаг moving врёт: упор всё равно
	# помечает шаг. Смотрим сдвиг, иначе задний дальше rear не бьёт и не идёт.
	if e.attack_t < 0.0 and _xz(before, e.pos) < 0.02:
		_mage_swing(e, d, dt)


## Стоит, пока впереди в радиусе rear есть боец ближе gap по цене пути.
## До lone без такого бойца стоит на месте: не обгоняет колонну с точки появления.
## После lone догоняет, но вплотную к местному бойцу не прижимается.
func _mage_waits(e: GameState.Enemy, d: Dictionary) -> bool:
	var rear: float = d["rear"]
	var gap_cost := int(float(d["gap"]) / Defs.CELL * 10.0)
	var my: int = _field[WorldMap.cell_of(e.pos.x, e.pos.z)]
	var nearest := INF
	var any_ahead := false
	for o: GameState.Enemy in st.enemies.values():
		if o == e or not _shaman_fighter(o):
			continue
		var cost: int = _field[WorldMap.cell_of(o.pos.x, o.pos.z)]
		if cost < my and _xz(e.pos, o.pos) <= rear:
			any_ahead = true
			var diff := my - cost
			if diff < nearest:
				nearest = diff
	if not any_ahead:
		return float(_mend_dry.get(e.id, 0.0)) < float(d["lone"])
	return nearest <= gap_cost


## Следующая клетка пути — живая преграда, и посох уже её достаёт.
func _mage_wall(e: GameState.Enemy, d: Dictionary) -> GameState.Struct:
	var cell := WorldMap.cell_of(e.pos.x, e.pos.z)
	var next := _best_neighbor(_field, cell)
	if next < 0:
		return null
	var s := st.struct_at(next)
	if s == null or not s.blocks or not s.alive():
		return null
	var c := WorldMap.cell_center(next)
	var near := Vector3(clampf(e.pos.x, c.x - 1.0, c.x + 1.0), 0.0, clampf(e.pos.z, c.z - 1.0, c.z + 1.0))
	if _xz(e.pos, near) > float(d["reach"]):
		return null
	return s


## Крестовина до линии того, кто сзади идёт вперёд. Большое число — никого на линии нет.
func _behind_cross(e: GameState.Enemy) -> float:
	return _behind_cross_at(e, e.pos)


func _behind_cross_at(e: GameState.Enemy, at: Vector3) -> float:
	var best := 1.0e9
	var my: int = _field[WorldMap.cell_of(e.pos.x, e.pos.z)]
	for o: GameState.Enemy in st.enemies.values():
		if o == e or not o.alive or o.camp >= 0:
			continue
		var od: Dictionary = Defs.ENEMIES[o.kind]
		if String(od["move"]) == "fly":
			continue
		# Второй маг в четырёх метрах сзади — не линия выстрела. Иначе двое в чистом
		# поле держат друг друга и не идут к замку, пока впереди нет бойца.
		if String(od["role"]) == "mage":
			continue
		var rel := Vector3(at.x - o.pos.x, 0.0, at.z - o.pos.z)
		var dd := rel.length()
		if dd > 4.0 or dd < 0.05:
			continue
		var cost: int = _field[WorldMap.cell_of(o.pos.x, o.pos.z)]
		if cost + 15 < my:
			continue
		var heading := _unit_heading(o)
		var hl := heading.length()
		if hl < 0.05:
			continue
		var along := heading / hl
		if rel.dot(along) <= 0.2:
			continue
		var cross := absf(rel.x * along.z - rel.z * along.x)
		if cross < best:
			best = cross
	return best


## Куда союзник хочет шагнуть. Огненному лучнику — к дереву, остальным — по полю.
func _unit_heading(o: GameState.Enemy) -> Vector3:
	var od: Dictionary = Defs.ENEMIES[o.kind]
	if String(od["role"]) == "incendiary":
		var wood := _nearest_wood(o.pos, 1.0e9)
		if wood != null:
			return wood.pos - o.pos
	var cell := WorldMap.cell_of(o.pos.x, o.pos.z)
	var next := _best_neighbor(_field, cell)
	if next < 0:
		return st.sanctuary.pos - o.pos
	return WorldMap.cell_center(next) - o.pos


## Шаг с линии идущего сзади. Вперёд, к замку, этот шаг не ведёт.
func _mage_yield(e: GameState.Enemy, d: Dictionary, dt: float) -> bool:
	var heading := _mage_block_heading(e)
	if heading.length_squared() < 0.0001:
		return false
	var side := Vector3(-heading.z, 0.0, heading.x)
	var sl := side.length()
	if sl < 0.001:
		return false
	side = side / sl
	var dist := float(d["speed"]) * dt
	var a := e.pos + side * dist
	var b := e.pos - side * dist
	var a_ok := _mage_step_ok(e, a)
	var b_ok := _mage_step_ok(e, b)
	var pick := e.pos
	if a_ok and b_ok:
		pick = a if _behind_cross_at(e, a) >= _behind_cross_at(e, b) else b
	elif a_ok:
		pick = a
	elif b_ok:
		pick = b
	else:
		return false
	if _xz(pick, e.pos) < 0.001:
		return false
	pick = st.crater_step(e.pos, pick)
	e.pos = Vector3(pick.x, st.ground(pick.x, pick.z), pick.z)
	e.moving = true
	return true


func _mage_block_heading(e: GameState.Enemy) -> Vector3:
	var best := 1.0e9
	var heading := Vector3.ZERO
	var my: int = _field[WorldMap.cell_of(e.pos.x, e.pos.z)]
	for o: GameState.Enemy in st.enemies.values():
		if o == e or not o.alive or o.camp >= 0:
			continue
		var od: Dictionary = Defs.ENEMIES[o.kind]
		if String(od["move"]) == "fly":
			continue
		if String(od["role"]) == "mage":
			continue
		var rel := Vector3(e.pos.x - o.pos.x, 0.0, e.pos.z - o.pos.z)
		var dd := rel.length()
		if dd > 4.0 or dd < 0.05:
			continue
		var cost: int = _field[WorldMap.cell_of(o.pos.x, o.pos.z)]
		if cost + 15 < my:
			continue
		var want := _unit_heading(o)
		var hl := want.length()
		if hl < 0.05:
			continue
		var along := want / hl
		if rel.dot(along) <= 0.2:
			continue
		var cross := absf(rel.x * along.z - rel.z * along.x)
		if cross < best:
			best = cross
			heading = along
	return heading


func _mage_step_ok(e: GameState.Enemy, np: Vector3) -> bool:
	var cell := WorldMap.cell_of(np.x, np.z)
	if not _enemy_can_enter(cell, false):
		return false
	var now: int = _field[WorldMap.cell_of(e.pos.x, e.pos.z)]
	var nxt: int = _field[cell]
	if nxt >= INF or nxt < now:
		return false
	var front := _mage_front_cost(e)
	if front < INF and nxt < front:
		return false
	return true


## Цена ближайшего к замку бойца, который уже ближе мага. Нет такого — удерживать некого.
func _mage_front_cost(e: GameState.Enemy) -> int:
	var my: int = _field[WorldMap.cell_of(e.pos.x, e.pos.z)]
	var best := INF
	var found := false
	for o: GameState.Enemy in st.enemies.values():
		if o == e or not _shaman_fighter(o):
			continue
		var cost: int = _field[WorldMap.cell_of(o.pos.x, o.pos.z)]
		if cost < my and cost < best:
			best = cost
			found = true
	return best if found else INF


## Взмах без сгустка: человека нет, постройка урона не получает.
## Счётчик удара при этом идёт, и ночная проверка не считает мага залипшим.
## Радиус — дальность посоха, не rear: в очереди у пролома стена часто дальше десяти метров.
func _mage_swing(e: GameState.Enemy, d: Dictionary, dt: float) -> void:
	if e.attack_t >= 0.0:
		return
	var limit: float = d["range"]
	var best: GameState.Struct = null
	var best_d := limit
	for s: GameState.Struct in st.structs:
		if s.kind == "sanctuary" or s.camp >= 0 or not s.blocks or not s.alive() or not s.breakable():
			continue
		var dist := _xz(e.pos, s.pos)
		if dist > best_d:
			continue
		best_d = dist
		best = s
	if best == null:
		return
	_face(e, best.pos, dt)
	_begin(e, -1, best.id)


## Герой, солдат или человек на башне дальше посоха и не дальше range.
## Вплотную — не цель. Прямую до него не проверяем: сгусток идёт навесом.
func _mage_mark(e: GameState.Enemy, d: Dictionary) -> bool:
	_clear_aim()
	var reach := float(d["reach"])
	var limit := float(d["range"])
	var best := limit
	for h: GameState.Hero in st.heroes.values():
		if not h.alive:
			continue
		var dist := _xz(e.pos, h.pos)
		if dist > best or dist <= reach + Defs.HERO_RADIUS:
			continue
		best = dist
		_set_hero_aim(h)
	if st.soldiers.is_empty():
		return _aim_ok
	for u: GameState.Soldier in st.soldiers.values():
		if not u.alive or u.hidden:
			continue
		var rad := float(Defs.SOLDIERS[u.kind]["r"])
		var dist := _xz(e.pos, u.pos)
		if dist <= reach + rad:
			continue
		if _aim.hero != null:
			if dist >= best:
				continue
		elif dist > best:
			continue
		best = dist
		_set_soldier_aim(u)
	return _aim_ok


func _begin(e: GameState.Enemy, hero_id: int, struct_id: int, soldier_id: int = -1) -> void:
	e.moving = false
	if e.cd > 0.0:
		return
	# Навес циклопа по расчёту указывает и человека, и башню.
	if struct_id < 0 and (hero_id >= 0 or soldier_id >= 0):
		var d: Dictionary = Defs.ENEMIES[e.kind]
		if _foot_melee(e, d):
			if not _load_person(hero_id, soldier_id) or not _aim_alive() or not _melee_aim_clear(e, d):
				return
	# С первого замаха щит занят в ближнем бою, даже если цель — стена.
	if e.kind == "shieldbearer":
		e.shield_down = true
	e.attack_t = 0.0
	e.hit_done = false
	e.act_seq += 1
	e.target_hero = hero_id
	e.target_soldier = soldier_id
	e.target_struct = struct_id
	if e.kind == "cyclops":
		# По расчёту на высоте всегда бросок, у самой стены — удар.
		e.cyclops_throw = struct_id >= 0 and (hero_id >= 0 or soldier_id >= 0 or _dist_to_cells(e.pos, st.structs[struct_id].cells) > float(Defs.ENEMIES[e.kind]["reach"]))


func _strike(e: GameState.Enemy, d: Dictionary) -> void:
	if e.kind == "cannon":
		var muzzle := _cannon_muzzle(e)
		e.cannon_fired = fire_enemy_ball(e, muzzle, e.cannon_aim, e.damage(float(d["struct"]))) != null
		if e.cannon_fired:
			PowderWagon.fired(self, e)
		else:
			e.target_struct = -1
		return
	if e.kind == "phoenix":
		Phoenix.hit(self, e, d)
		return
	if e.wild_owner != "" and e.kind != "wolf":
		WildQuests.hit(self, e, d)
		return
	if e.ambusher:
		_escort.hit(self, e, d)
		return
	var role: String = d["role"]
	if role == "drake":
		_drake_hit(e, d)
		return
	if role == "incendiary":
		_loose_fire(e, d)
		return
	if role == "mage":
		_loose_blob(e, d)
		return
	if e.target_hero >= 0 or e.target_soldier >= 0:
		if not _load_target(e) or not _aim_alive():
			return
		var aim_pos := _aim.pos
		var aim_r := _aim.radius
		if role == "shooter":
			var s := _shot("arrow", e.pos + Vector3(0, 1.4, 0))
			s.owner = e.id
			var aim := aim_pos + Vector3(0, 1.0, 0)
			s.dir = (aim - s.pos).normalized()
			s.speed = 30.0
			s.dur = (aim - s.pos).length() / s.speed + 0.25
			s.dmg = e.damage(d["dmg"])
			s.foe = true
			_fx("combat_sound", s.pos, "enemy_bow")
			return
		# На стене и башне дубина не достаёт: туда глыба летит навесом.
		if bool(d.get("lob", false)) and _aim.mount >= 0:
			_loose_lob(e, d, aim_pos, _aim.mount)
			return
		# За время замаха цель могла подняться или скрыться за кладкой.
		if _foot_melee(e, d) and not _melee_aim_clear(e, d):
			return
		var reach := float(d["reach"])
		if e.form and d.has("wolf"):
			var wolf: Dictionary = d["wolf"]
			reach = float(wolf["reach"])
		if _xz(e.pos, aim_pos) <= reach + aim_r + 1.2:
			# Удар в упор запоминается: нож отвечает и тому, кто достал чуть дальше своего замаха.
			if role == "vamp":
				_sip(e, d)
				return
			if _aim.soldier != null and _aim.soldier.kind == "worker":
				_aim.soldier.target = e.id
			# В воздухе грифона достаёт летун рядом по высоте. Меч — только ниже потолка.
			if _aim.soldier != null and _griffin_high(_aim.soldier):
				if String(d.get("move", "")) != "fly":
					return
				if absf(e.lift - _griffin_lift(_aim.soldier)) > float(d["reach"]) + 2.0:
					return
			_damage_aim(e.damage(d["dmg"]), e.kind)
		return
	if e.target_struct < 0:
		if role == "lich":
			_loose_cloud(e, d)
		return
	var s := st.structs[e.target_struct]
	if role == "shooter":
		_loose_wall_shot(e, d, s)
		return
	if role == "vamp" or role == "raiser":
		return
	if role == "siege":
		if bool(d.get("lob", false)):
			if _dist_to_cells(e.pos, s.cells) <= float(d["reach"]):
				var hit_at := (e.pos + s.pos) * 0.5 + Vector3(0, 1.2, 0)
				_damage_struct(s, e.damage(d["struct"]), hit_at, e.kind)
				return
			_loose_lob(e, d, s.pos, s.id)
			return
		var shot := _shot("boulder", e.pos + Vector3(0, 3.2 if e.kind == "troll" else 6.0, 0))
		shot.foe_kind = e.kind
		shot.from = shot.pos
		shot.to = s.pos + Vector3(rng.randf_range(-1.4, 1.4), 1.5, rng.randf_range(-1.4, 1.4))
		var dist := _xz(shot.from, shot.to)
		shot.dur = 1.1 + dist / 32.0
		shot.arc = 4.0 + dist * 0.16
		shot.dmg = e.damage(d["dmg"])
		shot.struct_dmg = e.damage(d["struct"])
		shot.radius = float(d["splash"])
		shot.foe = true
		shot.target_struct = s.id
		return
	var hit_at := (e.pos + s.pos) * 0.5 + Vector3(0, 1.2, 0)
	if role == "bomber":
		_blast(s.pos, float(d["splash"]), e.damage(d["dmg"]), e.damage(d["struct"]), s.id, false, null, e.kind)
		var before := e.hp
		e.alive = false
		e.hp = 0.0
		e.moving = false
		e.cd = 0.0
		e.died = st.time
		# Бочка — цвет стороны, не магия. Сапёр враг, поэтому цифра золотая.
		_float_hurt(_num_key("e", e.id), before, e.pos + Vector3(0, 1.0 + e.lift, 0), "foe", true)
		_fx("boom", e.pos, 1.3)
		return
	var amount := e.damage(d["struct"])
	if Defs.STRUCT[s.kind].get("repair", "") == "wood":
		amount *= float(d.get("wood_bonus", 1.0))
	_damage_struct(s, amount, hit_at, e.kind)


## Взрыв вражеского снаряда или бочки: бьёт строения и героев.
func _blast(at: Vector3, radius: float, hero_dmg: float, struct_dmg: float, main_id: int, aloft: bool = false, shot: GameState.Shot = null, source: String = "blast") -> void:
	for s in st.structs:
		if not s.breakable() or not s.alive() or s.camp >= 0 or s.kind == "sanctuary" and s.id != main_id:
			continue
		if s.id == main_id:
			if shot != null and shot.kind == "boulder":
				source = "boulder" if shot.foe_kind == "" else "boulder_" + shot.foe_kind
			_damage_struct(s, struct_dmg, at, "", -1, source)
		elif _xz(s.pos, at) <= radius + 1.0:
			_damage_struct(s, struct_dmg * 0.4, s.pos + Vector3(0, 1.5, 0))
	for h: GameState.Hero in st.heroes.values():
		if h.alive and (aloft or h.mount < 0) and _xz(h.pos, at) <= radius:
			_note_torch_hit(h.pos)
			_damage_hero(h, _guarded_damage(h.pos, shot) if shot != null else hero_dmg)
	if st.soldiers.is_empty():
		return
	for u: GameState.Soldier in st.soldiers.values():
		if u.alive and not u.hidden and not _griffin_high(u) and _xz(u.pos, at) <= radius:
			_note_torch_hit(u.pos)
			_damage_soldier(u, _guarded_damage(u.pos, shot) if shot != null else hero_dmg)


func _guard(e: GameState.Enemy, d: Dictionary, dt: float) -> void:
	var from_home := _xz(e.pos, e.home)
	if _aim_ok and from_home < 34.0 and _aim.mount < 0:
		var pos := _aim.pos
		var dist := _xz(e.pos, pos)
		if dist <= float(d["reach"]) + _aim.radius:
			_face(e, pos, dt)
			_begin(e, _hid, -1, _sid)
		else:
			_steer(e, d, pos, dt, 1.0)
		return
	if from_home > 1.5:
		_steer(e, d, e.home, dt, 0.7)
	else:
		e.moving = false


func _fly(e: GameState.Enemy, d: Dictionary, dt: float) -> void:
	var alt := float(d.get("alt", 7.0))
	var target := st.sanctuary.pos
	var reach := float(d["reach"]) + 1.5
	var aim_pos := _aim.pos
	var aim_r := _aim.radius
	var aim_hero := _hid
	var aim_soldier := _sid
	var has_aim := _aim_ok
	if has_aim:
		target = aim_pos
		reach = float(d["reach"]) + aim_r
	var swarm := float(d.get("swarm", 0.0))
	var aim := target
	if swarm > 0.0:
		# Угол золотого сечения: у разных номеров места не совпадают.
		# Время партии крутит весь круг одинаково, поэтому строй не сжимается.
		var ang := float(e.id) * TAU * (3.0 - sqrt(5.0)) * 0.5 + st.time * 0.3
		aim = target + Vector3(cos(ang), 0.0, sin(ang)) * swarm
	var dist_target := _xz(e.pos, target)
	var dist := dist_target if swarm <= 0.0 else _xz(e.pos, aim)
	var want := alt
	if dist_target < 12.0:
		want = maxf(2.2, (target.y - st.ground(e.pos.x, e.pos.z)) + 2.0) if has_aim else 3.0
	e.lift = move_toward(e.lift, want, 6.0 * dt)
	var hold := reach if swarm <= 0.0 else 0.35
	if dist <= hold:
		_face(e, target, dt)
		if e.attack_t < 0.0:
			_begin(e, aim_hero if has_aim else -1, -1 if has_aim else st.sanctuary.id, aim_soldier if has_aim else -1)
		if swarm > 0.0 and dist > 0.02:
			var step := Vector3(aim.x - e.pos.x, 0, aim.z - e.pos.z) / dist
			e.pos += step * minf(float(d["speed"]) * _slow_mul(e) * dt, dist)
			e.pos.y = st.ground(e.pos.x, e.pos.z)
			e.moving = true
		_flyer_above_wall(e)
		return
	var dir := Vector3(aim.x - e.pos.x, 0, aim.z - e.pos.z) / dist
	if e.kind == "wyvern":
		dir = _wyvern_dir(e, target, dir, dist_target, hold)
	e.pos += dir * float(d["speed"]) * _slow_mul(e) * dt
	e.pos.y = st.ground(e.pos.x, e.pos.z)
	e.yaw = lerp_angle(e.yaw, atan2(-dir.x, -dir.z), minf(6.0 * dt, 1.0))
	e.moving = true
	_flyer_above_wall(e)


## Ряд поперёк пути к цели. Круг стаи здесь не годится: места на нём сходятся,
## пока виверны ещё далеко, а у цели круг шире досягаемости срывает удар.
## Ближе удара боковой сдвиг гаснет — дальше бьют в ту же точку, что и раньше.
func _wyvern_dir(e: GameState.Enemy, target: Vector3, dir: Vector3, dist_target: float, strike: float) -> Vector3:
	var gap := Defs.WYVERN_GAP
	var peers: Array[int] = []
	var sx := 0.0
	var sz := 0.0
	var n := 0
	for o: GameState.Enemy in st.enemies.values():
		if o.kind != "wyvern" or not o.alive or o.camp >= 0:
			continue
		if _xz(e.pos, o.pos) > gap * 6.0:
			continue
		peers.append(o.id)
		sx += o.pos.x
		sz += o.pos.z
		n += 1
	if n < 2:
		return dir
	peers.sort()
	var mine := peers.find(e.id)
	if mine < 0:
		return dir
	var slot := float(mine) - float(n - 1) * 0.5
	var ax := sx / float(n) - target.x
	var az := sz / float(n) - target.z
	var al := sqrt(ax * ax + az * az)
	if al < 1.0:
		ax = e.pos.x - target.x
		az = e.pos.z - target.z
		al = sqrt(ax * ax + az * az)
		if al < 0.001:
			return dir
	ax /= al
	az /= al
	var side := Vector3(-az, 0.0, ax)
	var lat := (e.pos.x - target.x) * side.x + (e.pos.z - target.z) * side.z
	var scale := 1.0
	if dist_target < strike + gap:
		scale = clampf((dist_target - strike) / gap, 0.0, 1.0)
	# Ошибка в 1.2 м — уже полный бок. Иначе схождение в одну точку съедает зазор издалека.
	var corr := clampf((slot * gap * scale - lat) / 1.2, -2.0, 2.0)
	# Край строя видит цель сбоку. Общая поперечная ось может вести
	# прямо от Камня. Ограничиваем только встречную часть поправки.
	var v := dir + side * corr
	var forward := v.dot(dir)
	if forward < Defs.WYVERN_ADVANCE:
		v += dir * (Defs.WYVERN_ADVANCE - forward)
	return v.normalized()


## Дракон не пикирует, как виверна: над замком держит alt и дышит.
## Каждый perch-й заход садится — во двор или на стену — и только тогда его берёт меч.
func _drake_step(e: GameState.Enemy, d: Dictionary, dt: float) -> void:
	var job := _drake_job(e)
	var mode := String(job["mode"])
	if mode == "down" or mode == "sit" or mode == "up":
		_drake_perch(e, d, dt, job)
		return
	if mode == "out":
		_drake_out(e, d, dt, job)
		return
	_drake_air(e, d, dt, job)


func _drake_job(e: GameState.Enemy) -> Dictionary:
	if not _drake.has(e.id):
		_drake[e.id] = {
			"mode": "in",
			"pass": 0,
			"lit": false,
			"lands": 0,
			"spot": e.pos,
			"lift": 0.0,
			"bite": -1,
			"at": e.pos,
			"until": 0.0,
			"from": e.pos,
			"aim": -1,
		}
	var job: Dictionary = _drake[e.id]
	return job


## true — в пределе есть дерево или человек. Точка лежит в _breath_at.
## Дерево важнее: огонь и так задевает людей у постройки.
func _drake_focus(e: GameState.Enemy, limit: float) -> bool:
	_breath_s = null
	var wood := _nearest_wood(e.pos, limit)
	if wood != null:
		_breath_at = wood.pos
		_breath_s = wood
		return true
	var best := limit
	var found := false
	var dist := 0.0
	for h: GameState.Hero in st.heroes.values():
		if not h.alive:
			continue
		dist = _xz(e.pos, h.pos)
		if dist > best:
			continue
		best = dist
		_breath_at = h.pos
		found = true
	if st.soldiers.is_empty():
		return found
	for u: GameState.Soldier in st.soldiers.values():
		if not u.alive or u.hidden:
			continue
		dist = _xz(e.pos, u.pos)
		if dist > best:
			continue
		best = dist
		_breath_at = u.pos
		found = true
	return found


## Держит выбранное дерево, пока оно живое. Иначе заход срывается на первую дверь по пути.
func _drake_hold(job: Dictionary) -> bool:
	var id := int(job["aim"])
	if id < 0 or id >= st.structs.size():
		return false
	var s := st.structs[id]
	if not _wood_target(s):
		job["aim"] = -1
		return false
	_breath_at = s.pos
	_breath_s = s
	return true


func _drake_air(e: GameState.Enemy, d: Dictionary, dt: float, job: Dictionary) -> void:
	e.lift = move_toward(e.lift, float(d["alt"]), float(d["dive"]) * dt)
	# Выдох доигрывается в общем замахе. Здесь — только когда он уже кончился.
	if bool(job["lit"]) and e.attack_t < 0.0:
		job["lit"] = false
		var n := int(job["pass"]) + 1
		job["pass"] = n
		if n % int(d["perch"]) == 0:
			_drake_land(e, d, job)
		else:
			job["mode"] = "out"
			job["from"] = job["at"]
		return
	# Одна постройка на весь заход: иначе на обратном пути он пересядет на ближайшую дверь.
	if not _drake_hold(job):
		if not _drake_focus(e, 1.0e9):
			_drake_goto(e, d, st.sanctuary.pos, dt)
			return
		if _breath_s != null:
			job["aim"] = _breath_s.id
	if _xz(e.pos, _breath_at) > float(d["range"]):
		_drake_goto(e, d, _breath_at, dt)
		return
	_face(e, _breath_at, dt)
	e.moving = false
	if e.cd > 0.0 or e.attack_t >= 0.0:
		return
	job["at"] = _breath_at
	var struct_id := -1
	if _breath_s != null:
		struct_id = _breath_s.id
	_begin(e, -1, struct_id)
	if e.attack_t >= 0.0:
		job["lit"] = true


## Уходит за пятно огня и заходит снова. Иначе один круг считался бы новым заходом каждый выдох.
func _drake_out(e: GameState.Enemy, d: Dictionary, dt: float, job: Dictionary) -> void:
	e.lift = move_toward(e.lift, float(d["alt"]), float(d["dive"]) * dt)
	var origin: Vector3 = job["from"]
	var away := Vector3(e.pos.x - origin.x, 0.0, e.pos.z - origin.z)
	var dist := away.length()
	var need := float(d["range"]) + float(d["lap"])
	if dist >= need:
		job["mode"] = "in"
		return
	if dist < 0.4:
		away = Vector3(e.pos.x - st.sanctuary.pos.x, 0.0, e.pos.z - st.sanctuary.pos.z)
		dist = away.length()
		if dist < 0.4:
			away = Vector3(1.0, 0.0, 0.0)
			dist = 1.0
	_drake_goto(e, d, e.pos + away / dist * (need - dist + 1.0), dt)


func _drake_goto(e: GameState.Enemy, d: Dictionary, at: Vector3, dt: float) -> void:
	var dist := _xz(e.pos, at)
	if dist < 0.05:
		e.moving = false
		_flyer_above_wall(e)
		return
	var dir := Vector3(at.x - e.pos.x, 0.0, at.z - e.pos.z) / dist
	var step := minf(float(d["speed"]) * dt, dist)
	e.pos += dir * step
	e.pos.y = st.ground(e.pos.x, e.pos.z)
	e.yaw = lerp_angle(e.yaw, atan2(-dir.x, -dir.z), minf(6.0 * dt, 1.0))
	e.moving = true
	_flyer_above_wall(e)


## Чётная посадка — двор у дерева, нечётная — гребень ближайшей наружной стены.
func _drake_land(e: GameState.Enemy, d: Dictionary, job: Dictionary) -> void:
	var yard := int(job["lands"]) % 2 == 0
	job["lands"] = int(job["lands"]) + 1
	var bite: GameState.Struct = null
	if not yard:
		bite = _drake_wall(e)
	var spot := e.pos
	var lift := 0.0
	if bite == null:
		var aim_id := int(job["aim"])
		if aim_id >= 0 and aim_id < st.structs.size() and _wood_target(st.structs[aim_id]):
			bite = st.structs[aim_id]
		else:
			bite = _nearest_wood(e.pos, 1.0e9)
		var around := st.sanctuary.pos
		if bite != null:
			around = bite.pos
		spot = _drake_yard(around)
	else:
		spot = bite.pos
		lift = _wall_top(bite)
	job["spot"] = spot
	job["lift"] = lift
	job["bite"] = -1 if bite == null else bite.id
	job["mode"] = "down"


func _drake_wall(e: GameState.Enemy) -> GameState.Struct:
	var best: GameState.Struct = null
	var best_d := 1.0e9
	for s: GameState.Struct in st.structs:
		if s.kind != "wall" or not s.blocks or not s.alive():
			continue
		var dist := _xz(e.pos, s.pos)
		if dist >= best_d:
			continue
		best_d = dist
		best = s
	return best


func _drake_yard(around: Vector3) -> Vector3:
	var to := Vector3(st.sanctuary.pos.x - around.x, 0.0, st.sanctuary.pos.z - around.z)
	if to.length() < 0.2:
		to = Vector3(1.0, 0.0, 0.0)
	to = to.normalized()
	var radii: Array[float] = [3.6, 4.6, 5.8, 2.6, 7.2]
	var rad := 0.0
	var p := Vector3.ZERO
	for i in radii.size():
		rad = radii[i]
		p = around + to * rad
		if _drake_stand(p):
			return p
	for ring in range(2, 12):
		rad = float(ring) * 1.15
		for k in 8:
			var a := TAU * float(k) / 8.0
			p = around + Vector3(cos(a) * rad, 0.0, sin(a) * rad)
			if _drake_stand(p):
				return p
	return around


func _drake_stand(p: Vector3) -> bool:
	return st.inside_walls(p) and st.hero_fits(p.x, p.z)


## Проверяем и во время замаха, до _strike: над проломом укус уже не состоится.
func _drake_support(e: GameState.Enemy) -> void:
	var job := _drake_job(e)
	if job["mode"] != "down" and job["mode"] != "sit":
		return
	var spot: Vector3 = job["spot"]
	var wall := _masonry_under(spot)
	if float(job["lift"]) > 0.0:
		if wall != null and wall.id == int(job["bite"]):
			job["lift"] = _wall_top(wall)
			return
	elif wall == null:
		return
	# Сегмент разрушен, стал воротами или на месте посадки восстановили стену.
	e.attack_t = -1.0
	job["mode"] = "up"


func _drake_perch(e: GameState.Enemy, d: Dictionary, dt: float, job: Dictionary) -> void:
	var mode := String(job["mode"])
	var spot: Vector3 = job["spot"]
	var want := float(job["lift"])
	var dive := float(d["dive"])
	if mode == "up":
		e.lift = move_toward(e.lift, float(d["alt"]), dive * dt)
		e.moving = false
		_flyer_above_wall(e)
		if e.lift >= float(d["alt"]) - 0.35 and e.attack_t < 0.0:
			job["mode"] = "out"
			job["from"] = e.pos
		return
	var bite_id := int(job["bite"])
	if mode == "down":
		# Сначала перелетаем кладку на высоте захода. Снижаемся строго над опорой.
		if _xz(e.pos, spot) >= 0.05:
			_drake_goto(e, d, spot, dt)
			return
		e.pos = Vector3(spot.x, st.ground(spot.x, spot.z), spot.z)
		e.moving = false
		# Надстройка во время снижения сразу поднимает опору.
		var step := dive * dt
		e.lift = maxf(want, e.lift - step)
		if want > 0.0:
			# Разворачиваемся вдоль стены за оставшееся время снижения.
			var yaw := st.structs[bite_id].yaw + PI * 0.5
			e.yaw = lerp_angle(e.yaw, yaw, step / (e.lift - want + step))
		if e.lift == want:
			job["mode"] = "sit"
			job["until"] = st.time + float(d["sit"])
		return
	e.lift = want
	e.moving = false
	if want == 0.0 and bite_id >= 0 and bite_id < st.structs.size():
		_face(e, st.structs[bite_id].pos, dt)
	if st.time >= float(job["until"]):
		job["mode"] = "up"
	elif e.cd <= 0.0:
		_begin(e, -1, bite_id)


func _drake_hit(e: GameState.Enemy, d: Dictionary) -> void:
	var job := _drake_job(e)
	if String(job["mode"]) == "sit":
		_drake_bite(e, d, job)
	else:
		_drake_breath(e, d, job)


## Пятно у точки прицела. Камень получает удар и гаснет сразу, дерево остаётся гореть.
func _drake_breath(e: GameState.Enemy, d: Dictionary, job: Dictionary) -> void:
	if d.has("frost"):
		_fx("combat_cast", e.pos, "ice_dragon")
		_frost_breath(e, d, job)
		return
	_fx("combat_cast", e.pos, "dragon")
	var at: Vector3 = job["at"]
	var radius := float(d["scorch"])
	var burn: Dictionary = d["burn"]
	var amount := e.damage(d["struct"])
	var body := e.damage(d["dmg"])
	for s: GameState.Struct in st.structs:
		if not s.breakable() or not s.alive() or s.camp >= 0 or s.kind == "bridge":
			continue
		if _xz(s.pos, at) > radius:
			continue
		if _wood_target(s):
			_ignite(s, burn, e.wave_rank)
		_damage_struct(s, amount, s.pos + Vector3(0, 1.5, 0), "", -1, e.kind)
	for h: GameState.Hero in st.heroes.values():
		if h.alive and _xz(h.pos, at) <= radius:
			_note_torch_hit(h.pos)
			_damage_hero(h, body)
	if st.soldiers.is_empty():
		return
	for u: GameState.Soldier in st.soldiers.values():
		if u.alive and not u.hidden and not _griffin_high(u) and _xz(u.pos, at) <= radius:
			_note_torch_hit(u.pos)
			_damage_soldier(u, body)


func _drake_bite(e: GameState.Enemy, d: Dictionary, job: Dictionary) -> void:
	var reach := float(d["reach"])
	var bite_id := int(job["bite"])
	if bite_id >= 0 and bite_id < st.structs.size():
		var s := st.structs[bite_id]
		if s.breakable() and s.alive() and s.camp < 0 and _dist_struct(e.pos, s) <= reach:
			var hit_at := (e.pos + s.pos) * 0.5 + Vector3(0, 1.2, 0)
			if s.kind == "wall":
				hit_at = e.pos + Vector3.UP * e.lift
			_damage_struct(s, e.damage(d["struct"]), hit_at, e.kind)
	var body := e.damage(d["dmg"])
	for h: GameState.Hero in st.heroes.values():
		if h.alive and _xz(e.pos, h.pos) <= reach + Defs.HERO_RADIUS:
			_note_torch_hit(h.pos)
			_damage_hero(h, body, e.kind)
	if st.soldiers.is_empty():
		return
	for u: GameState.Soldier in st.soldiers.values():
		if not u.alive or u.hidden or _griffin_high(u):
			continue
		var gap := reach + float(Defs.SOLDIERS[u.kind]["r"])
		if _xz(e.pos, u.pos) <= gap:
			_note_torch_hit(u.pos)
			_damage_soldier(u, body, e.kind)


## Дерево, которое имеет смысл жечь: живое, чинится деревом, не мост.
func _wood_target(s: GameState.Struct) -> bool:
	if s == null or not s.alive() or not s.breakable() or s.kind == "bridge" or s.kind == "farm":
		return false
	return String(Defs.STRUCT[s.kind].get("repair", "")) == "wood"


func _nearest_wood(from: Vector3, limit: float, bow := false) -> GameState.Struct:
	var best: GameState.Struct = null
	var best_d: float = INF if bow else limit
	for s: GameState.Struct in st.structs:
		if not _wood_target(s):
			continue
		# До края, не до центра: ворота в четыре метра, лучник у кромки уже достаёт.
		var dist := _dist_struct(from, s)
		if dist > best_d or (bow and dist > GameState.bow_reach(limit, from.y, s.pos.y)):
			continue
		best_d = dist
		best = s
	return best


## strict — граница не входит («ближе close»). Иначе граница входит, как у стрелка.
## Солдат занимает цель, только если он строго ближе уже выбранного героя.
func _aim_in(e: GameState.Enemy, limit: float, strict: bool) -> bool:
	_clear_aim()
	var best_d: float = limit if strict else INF
	for h: GameState.Hero in st.heroes.values():
		if not h.alive:
			continue
		var dist := _xz(e.pos, h.pos)
		if strict:
			if dist >= best_d:
				continue
		elif dist > best_d:
			continue
		if not strict and dist > GameState.bow_reach(limit, e.pos.y, h.pos.y):
			continue
		best_d = dist
		_set_hero_aim(h)
	if st.soldiers.is_empty():
		return _aim_ok
	for u: GameState.Soldier in st.soldiers.values():
		if not u.alive or u.hidden or _griffin_high(u):
			continue
		var dist := _xz(e.pos, u.pos)
		if _aim.hero != null:
			if dist >= best_d:
				continue
		elif strict:
			if dist >= best_d:
				continue
		elif dist > best_d:
			continue
		if not strict and dist > GameState.bow_reach(limit, e.pos.y, u.pos.y):
			continue
		best_d = dist
		_set_soldier_aim(u)
	return _aim_ok


func _incendiary(e: GameState.Enemy, d: Dictionary, dt: float) -> void:
	# Поле строится ломтиками в общем тике; пока строится, ходим по предыдущему.
	if _wood_job == 0 and _wood_wait <= 0.0:
		_wood_start()
	var reach := float(d["range"])
	var wood := _nearest_wood(e.pos, reach, true)
	if wood != null:
		_face(e, wood.pos, dt)
		_begin(e, -1, wood.id)
		return
	if _aim_in(e, float(d["close"]), true):
		var pos := _aim.pos
		var hid := _hid
		var sid := _sid
		_face(e, pos, dt)
		_begin(e, hid, -1, sid)
		return
	var cell := WorldMap.cell_of(e.pos.x, e.pos.z)
	var next := _wood_next[cell] if cell < _wood_next.size() else -1
	if next < 0:
		if _aim_in(e, reach, false):
			var pos := _aim.pos
			var hid := _hid
			var sid := _sid
			_face(e, pos, dt)
			_begin(e, hid, -1, sid)
			return
		_follow(e, d, dt)
		return
	if next == cell:
		# Клетка уже в радиусе, сам лучник — ещё на полшага снаружи.
		var any := _nearest_wood(e.pos, 1.0e9)
		if any != null:
			_steer(e, d, any.pos, dt, 1.0)
		else:
			_follow(e, d, dt)
		return
	_steer(e, d, WorldMap.cell_center(next), dt, 1.0)


## Стрела по дуге. Поджог — в момент падения, не выпуска: пока летит, строение не горит.
func _loose_fire(e: GameState.Enemy, d: Dictionary) -> void:
	var origin := e.pos + Vector3(0, 1.45, 0)
	var aim := origin
	var hero_dmg := 0.0
	var struct_dmg := 0.0
	var struct_id := -1
	if e.target_struct >= 0:
		var s := st.structs[e.target_struct]
		if not _wood_target(s):
			return
		aim = s.pos + Vector3(0, 1.8, 0)
		struct_dmg = e.damage(d["struct"])
		struct_id = s.id
	elif e.target_hero >= 0 or e.target_soldier >= 0:
		if not _load_target(e) or not _aim_alive():
			return
		aim = _aim.pos + Vector3(0, 1.0, 0)
		hero_dmg = e.damage(d["dmg"])
	else:
		return
	var shot := _shot("fire_arrow", origin)
	shot.burn_rank = e.wave_rank
	shot.from = origin
	shot.to = aim
	var flat := aim - origin
	shot.dir = flat.normalized() if flat.length() > 0.001 else Vector3(0, 0, -1)
	var dist := _xz(origin, aim)
	shot.dur = 0.45 + dist / 24.0
	shot.arc = 3.2 + dist * 0.12
	shot.dmg = hero_dmg
	shot.struct_dmg = struct_dmg
	shot.foe = true
	shot.target_struct = struct_id
	_fx("combat_sound", origin, "fire_bow")


## Сгусток по дуге. Попадание в момент падения: клетку стены на пути не спрашивает.
## Вершина дуги — само arc; у стены второго яруса верх 6.7 м, точки около 1.5 м.
func _loose_blob(e: GameState.Enemy, d: Dictionary) -> void:
	if e.target_hero < 0 and e.target_soldier < 0:
		return
	if not _load_target(e) or not _aim_alive():
		return
	var origin := e.pos + Vector3(0, 1.55, 0)
	var aim := _aim.pos + Vector3(0, 1.0, 0)
	var shot := _shot(String(d["shot"]), origin)
	shot.from = origin
	shot.to = aim
	var flat := aim - origin
	shot.dir = flat.normalized() if flat.length() > 0.001 else Vector3(0, 0, -1)
	var dist := _xz(origin, aim)
	shot.dur = 0.55 + dist / 22.0
	shot.arc = 6.0 + dist * 0.12
	shot.dmg = e.damage(d["dmg"])
	shot.foe = true
	_fx("combat_cast", origin, e.kind)


## Общее поле: шаг к клетке, чей центр уже в range от живого дерева.
## Один обход на всех лучников. Целиком за тик он не укладывается (больше 120 мс
## на полной сетке), поэтому строится ломтиками, как поле врагов: пока строится,
## лучники ходят по предыдущему полю.
func _wood_start() -> void:
	_wood_wait = 0.5
	var n := Defs.GRID * Defs.GRID
	if _wood_draft.size() != n:
		_wood_draft.resize(n)
	_wood_draft.fill(-1)
	_wood_queue.clear()
	_wood_head = 0
	_wood_seed = 0
	_wood_job = 1


## Ломтик строительства поля лучников: сначала посев клеток у деревянных строений,
## потом обход. Бюджет в клетках, как у поля врагов, — от часов машины ход не зависит.
func _wood_slice(budget_cells: int) -> void:
	var left := budget_cells
	_wood_last_cells = 0
	_wood_last_seeds = 0
	var g := Defs.GRID
	var reach := float(Defs.ENEMIES["fire_archer"]["range"])
	var span := int(reach / Defs.CELL) + 2
	while _wood_job == 1:
		if _wood_seed >= st.structs.size():
			_wood_job = 2
			break
		var s: GameState.Struct = st.structs[_wood_seed]
		if not _wood_target(s):
			_wood_seed += 1
			continue
		# Строение сеем целиком или не трогаем вовсе: половинчатый посев потерял бы цели.
		# Хотя бы одно за ломтик сеем всегда: широкий радиус в бюджет не влезает вовсе.
		var span_sq := (2 * span + 1) * (2 * span + 1)
		if left < span_sq and _wood_last_seeds > 0:
			return
		_wood_seed += 1
		_wood_last_seeds += 1
		left -= span_sq
		var sc := WorldMap.cell_of(s.pos.x, s.pos.z)
		var sx := sc % g
		var sz := sc / g
		for dz in range(-span, span + 1):
			var nz: int = sz + dz
			if nz < 0 or nz >= g:
				continue
			for dx in range(-span, span + 1):
				var nx: int = sx + dx
				if nx < 0 or nx >= g:
					continue
				var c := nz * g + nx
				if _wood_draft[c] >= 0 or not _enemy_can_enter(c, false):
					continue
				if _xz(WorldMap.cell_center(c), s.pos) > reach:
					continue
				_wood_draft[c] = c
				_wood_queue.append(c)
	while _wood_job == 2 and left > 0 and _wood_head < _wood_queue.size():
		var c: int = _wood_queue[_wood_head]
		_wood_head += 1
		left -= 1
		_wood_last_cells += 1
		var cx := c % g
		var cz := c / g
		for i in 8:
			var dx: int = STEP_X[i]
			var dz: int = STEP_Z[i]
			var nx: int = cx + dx
			var nz: int = cz + dz
			if nx < 0 or nz < 0 or nx >= g or nz >= g:
				continue
			var nb := nz * g + nx
			if _wood_draft[nb] >= 0 or not _enemy_can_enter(nb, false):
				continue
			if i >= 4:
				# Диагональ: не даём просочиться через угол между двумя закрытыми клетками.
				if not _enemy_can_enter(cz * g + nx, false) or not _enemy_can_enter(nz * g + cx, false):
					continue
			_wood_draft[nb] = c
			_wood_queue.append(nb)
	if _wood_job == 2 and _wood_head >= _wood_queue.size():
		_wood_next = _wood_draft
		_wood_queue.clear()
		_wood_job = 0


## Уже на гребне наружной стены — вдоль неё к камню души, а не сразу внутрь.
## Мёртвый сегмент не мост: стоим, пока высота не спадёт, и не перепрыгиваем на соседний.
func _walk_crest(e: GameState.Enemy, d: Dictionary, dt: float) -> bool:
	var here := st.struct_at(WorldMap.cell_of(e.pos.x, e.pos.z))
	if here == null or here.kind != "wall" or not here.blocks:
		return false
	# С гребня мёртвого сегмента не шагаем: иначе за тик перескочат на живого соседа ещё наверху.
	if not here.alive():
		if e.lift > 0.35:
			e.moving = false
			return true
		return false
	if e.lift < _wall_top(here) - 0.4:
		return false
	var goal := st.sanctuary.pos
	var along_x := st.ring_side(here) <= 1
	var delta := (goal.x - e.pos.x) if along_x else (goal.z - e.pos.z)
	var remain := absf(delta) - Defs.WALL_ALONG
	# Оставшиеся сантиметры _steer не делает: цель ближе 0.05 м, тик съедается,
	# и паук навсегда стоит у черты схода, хотя внутрь путь открыт.
	if remain < 0.05:
		return false
	var axis := Vector3(signf(delta), 0.0, 0.0) if along_x else Vector3(0.0, 0.0, signf(delta))
	var dist := minf(float(d["speed"]) * dt, remain)
	var aim := e.pos + axis * dist
	var nxt := _living_wall(WorldMap.cell_of(aim.x, aim.z))
	if nxt == null or nxt.kind != "wall" or st.ring_side(nxt) != st.ring_side(here):
		return false
	_steer(e, d, aim, dt, 1.0)
	return true


func _fill_crossing(e: GameState.Enemy, d: Dictionary, dt: float) -> bool:
	if e.camp >= 0 or e.air or not st.is_night() or (e.kind != "sapper" and not _wave_foot(d)):
		return false
	var edge_distance := Defs.RING + (Defs.RING_MOAT_DEPTH + 1) * Defs.CELL
	if absf(maxf(absf(e.pos.x), absf(e.pos.z)) - edge_distance) > Defs.RING_WORK_SEEK:
		return false
	for wall in st.deep_moats:
		if wall.moat_fill >= Defs.RING_LOADS or _moat_turn.get(wall.id, -1.0) == st.time:
			continue
		var step := st.ring_out_step(st.ring_side(wall))
		var edge := st.moat_lane(wall) + step * (Defs.RING_MOAT_DEPTH + 1)
		var spot := WorldMap.cell_center(edge)
		var dist := _xz(e.pos, spot)
		if dist > Defs.RING_WORK_SEEK or not _enemy_can_enter(edge, false):
			continue
		# С внутренней стороны стены и из ворот к насыпи не тянем.
		var lip := WorldMap.cell_center(edge - step)
		if (e.pos - lip).dot(spot - lip) < Defs.CELL * Defs.CELL * 0.5:
			continue
		if map.deep_cells > 0 and (map.crater_blocks(edge - step) or map.crater_blocks(edge - step * Defs.RING_MOAT_DEPTH)):
			continue
		_moat_turn[wall.id] = st.time
		if dist > Defs.RING_WORK_REACH:
			_steer(e, d, spot, dt, 1.0)
			return true
		e.moving = false
		_face(e, lip, dt)
		var work := float(_moat_work.get(wall.id, 0.0))
		if work == 0.0:
			e.act_seq += 1
		work += dt
		var duration := Defs.RING_LOAD_TIME * (Defs.MASON_LOAD_FACTOR if st.clay_protects(wall) else 1.0)
		if work >= duration:
			work = 0.0
			wall.moat_fill += 1
			_struct_changed(wall)
			if wall.moat_fill == Defs.RING_LOADS:
				_dirty = true
				_open_gen = -1
		_moat_work[wall.id] = work
		return true
	return false


func _follow(e: GameState.Enemy, d: Dictionary, dt: float, reach: float = -1.0) -> void:
	var climb: bool = d["move"] == "climb"
	if climb and _walk_crest(e, d, dt):
		return
	var field := _field_climb if climb else _field
	var cell := WorldMap.cell_of(e.pos.x, e.pos.z)
	var next := _best_neighbor(field, cell)
	if next < 0:
		_steer(e, d, st.sanctuary.pos, dt, 1.0)
		return
	var s := st.struct_at(next)
	var here := st.struct_at(cell)
	var on_wall := here != null and here.blocks and here.alive()
	if s != null and s.camp < 0 and s.blocks and s.alive() and not (climb and WALLISH.has(s.kind)):
		var c := WorldMap.cell_center(next)
		var near := Vector3(clampf(e.pos.x, c.x - 1.0, c.x + 1.0), 0, clampf(e.pos.z, c.z - 1.0, c.z + 1.0))
		var arm := float(d["reach"]) if reach < 0.0 else reach
		if _xz(e.pos, near) <= arm:
			_face(e, c, dt)
			_begin(e, -1, s.id)
			return
	# Часть толпы одного направления подходит с соседней стороны стены.
	if _wave_foot(d) and _wave_form_ok(e):
		next = _wave_flank_next(e, field, cell, next)
	_steer(e, d, WorldMap.cell_center(next), dt, 0.5 if (climb and on_wall) else 1.0)


## Отступление по пределу ночи: к воротам своей базы, без драки. Добежал — ушёл,
## его вид запоминаем: вернётся в следующую волну. Путь — подъём по полю волны:
## оно считалось от замка, так что рост цены ведёт обратно туда, откуда пришли.
func _retreat_step(e: GameState.Enemy, d: Dictionary, dt: float) -> void:
	if e.lane < 0:
		e.lane = _lane_of(e.pos)
	var gate := _base_gate(e.lane)
	if _xz(e.pos, gate) < 4.0:
		_retreated.append(e.kind)
		_forget_enemy(e)
		return
	# Летуну клетки не нужны: прямо к воротам.
	if _flies(e):
		_steer(e, d, gate, dt, 1.2)
		return
	var cell := WorldMap.cell_of(e.pos.x, e.pos.z)
	var next := -1
	if cell >= 0 and cell < _field_out.size() and _field_out[cell] < INF:
		next = _best_neighbor(_field_out, cell)
	# Вне обратного поля (заперт, выход застроен) — бежим напрямик: день наступил, разберутся.
	if next < 0:
		_steer(e, d, gate, dt, 1.2)
		return
	_steer(e, d, WorldMap.cell_center(next), dt, 1.2)


## Обратное поле: шаги до ближайших ворот баз по тем же правилам проходимости,
## что и поле штурма. Строится разово при отступлении: прямое поле ведёт к замку,
## а отступающим нужна дорога наружу — подъём по прямому полю вдоль стены упирается
## в локальный максимум и не выводит.
func _field_out_build() -> void:
	_field_out.clear()
	_field_out.resize(Defs.GRID * Defs.GRID)
	_field_out.fill(INF)
	var queue: Array[int] = []
	for i in Defs.BASES.size():
		var spot := _open_spot(_base_gate(i))
		var cell := WorldMap.cell_of(spot.x, spot.z)
		if _enemy_can_enter(cell, false) and _field_out[cell] >= INF:
			_field_out[cell] = 0
			queue.append(cell)
	var g := Defs.GRID
	var head := 0
	while head < queue.size():
		var cell: int = queue[head]
		head += 1
		var cx := cell % g
		var cz := cell / g
		var cost: int = _field_out[cell] + 10
		for dz in [-1, 0, 1]:
			for dx in [-1, 0, 1]:
				if dx == 0 and dz == 0:
					continue
				var nx: int = cx + dx
				var nz: int = cz + dz
				if nx < 0 or nz < 0 or nx >= g or nz >= g:
					continue
				var n := nz * g + nx
				if _field_out[n] <= cost or not _enemy_can_enter(n, false):
					continue
				# Угол не режем сквозь целую преграду, как и в прямом поле.
				if dx != 0 and dz != 0:
					if _solid(cz * g + nx) or _solid(nz * g + cx):
						continue
					if not _enemy_can_enter(cz * g + nx, false) or not _enemy_can_enter(nz * g + cx, false):
						continue
				_field_out[n] = cost
				queue.append(n)


## Стыковка и высадка. Пока башня жива, невысаженные не существуют: гибель обрывает очередь.
func _tower(e: GameState.Enemy, d: Dictionary, dt: float) -> void:
	if not _drop.has(e.id):
		_drop[e.id] = {"docked": false, "sent": 0, "next": 0.0, "wall": -1, "breach": false, "at": e.pos, "still": 0.0, "mark": e.pos}
	var job: Dictionary = _drop[e.id]
	if bool(job["docked"]):
		_tower_land(e, d, job)
		return
	if e.repath <= 0.0:
		e.repath = 0.45
		var keep := false
		var wall_id := int(job["wall"])
		if wall_id >= 0 and st.structs[wall_id].alive():
			keep = _dist_to_cells(e.pos, st.structs[wall_id].cells) - float(d["r"]) < 3.0
		if not keep:
			var wall_was := wall_id
			var breach_was := bool(job["breach"])
			var at_was: Vector3 = job["at"]
			_tower_plan(e, job)
			# Цель та же — едем по уже посчитанной нитке, карту заново не обходим.
			var at_moved := bool(job["breach"]) and breach_was and _xz(at_was, job["at"]) > 0.5
			if int(job["wall"]) != wall_was or bool(job["breach"]) != breach_was or at_moved:
				e.next_cell = -1
			else:
				# Цель прежняя: свериться с ниткой, но не искать путь заново.
				job["resync"] = true
	if _tower_ready(e, d, job):
		_tower_dock(e, d, job)
		return
	_tower_drive(e, d, dt, job)
	var mark: Vector3 = job["mark"]
	if _xz(e.pos, mark) < 0.12:
		job["still"] = float(job["still"]) + dt
	else:
		job["still"] = 0.0
		job["mark"] = e.pos


func _tower_ready(e: GameState.Enemy, d: Dictionary, job: Dictionary) -> bool:
	var wall_id := int(job["wall"])
	if wall_id >= 0:
		var wall := st.structs[wall_id]
		if not wall.alive():
			return false
		var gap := _dist_to_cells(e.pos, wall.cells) - float(d["r"])
		# Вплотную — сразу. Если у самой стены толпа и шаг погас, стыкуемся чуть дальше,
		# иначе башня простоит до проверки залипания и так и не высадит отряд.
		if gap <= 0.5:
			return true
		return gap <= 1.15 and float(job["still"]) >= 1.6
	if bool(job["breach"]):
		var at: Vector3 = job["at"]
		return _xz(e.pos, at) <= 1.5 and _ring_at(e.pos) > -1.2
	return false


func _tower_dock(e: GameState.Enemy, d: Dictionary, job: Dictionary) -> void:
	var spec: Dictionary = d["drop"]
	job["docked"] = true
	job["sent"] = 0
	job["next"] = st.time + float(spec["wait"])
	e.moving = false
	e.pose = true
	e.act_seq += 1
	var wall_id := int(job["wall"])
	if wall_id >= 0:
		_face(e, st.structs[wall_id].pos, 1.0)
	else:
		_face(e, st.sanctuary.pos, 1.0)


func _tower_land(e: GameState.Enemy, d: Dictionary, job: Dictionary) -> void:
	e.moving = false
	var spec: Dictionary = d["drop"]
	var crew: Array = spec["crew"]
	var sent := int(job["sent"])
	if sent >= crew.size():
		if st.time >= float(job["next"]):
			_damage_enemy(e, e.hp, "siege")
			_drop.erase(e.id)
		return
	if st.time < float(job["next"]):
		return
	if e.wave_rank > 0 and _born.size() >= _wave_room:
		return
	_born.append([String(crew[sent]), _tower_spot(e, int(job["wall"]), sent)])
	sent += 1
	job["sent"] = sent
	e.act_seq += 1
	if sent >= crew.size():
		job["next"] = st.time + float(spec["leave"])
	else:
		job["next"] = st.time + float(spec["every"])


## Точка сразу за стеной, у места стыковки. По ней _open_spot ищет свободную клетку двора.
func _tower_spot(e: GameState.Enemy, wall_id: int, index: int) -> Vector3:
	var inward := Vector3.ZERO
	var origin := e.pos
	if wall_id >= 0:
		var wall := st.structs[wall_id]
		inward = -_outward(wall.pos)
		origin = wall.pos
	else:
		inward = -_outward(e.pos)
	var along := Vector3(-inward.z, 0.0, inward.x)
	var at := origin + inward * 3.4 + along * (float(index) - 2.0) * 1.35
	var spot := _open_spot(at)
	if st.inside_walls(spot):
		return spot
	return _open_spot(origin + inward * 5.2 + along * (float(index) - 2.0) * 1.35)


## Куда ехать: первая живая наружная стена по полю путей. Ворота и башни — не стыковка,
## берём соседний живой участок. Дыра в стене — остановка на линии, без заезда во двор.
func _tower_plan(e: GameState.Enemy, job: Dictionary) -> void:
	var cell := WorldMap.cell_of(e.pos.x, e.pos.z)
	var seen := {}
	for _i in 80:
		if seen.has(cell):
			break
		seen[cell] = true
		var nxt := _best_neighbor(_field, cell)
		if nxt < 0:
			break
		var s := st.struct_at(nxt)
		if s != null and s.kind == "wall" and s.blocks and s.alive():
			job["wall"] = s.id
			job["breach"] = false
			return
		if s != null and s.blocks and s.alive() and (s.kind == "gate" or s.kind == "gatetower" or s.kind == "tower"):
			var near := _nearest_wall(s.pos, e.id)
			if near != null:
				job["wall"] = near.id
				job["breach"] = false
			else:
				job["wall"] = -1
				job["breach"] = true
				job["at"] = _line_point(s.pos)
			return
		if _ring_at(WorldMap.cell_center(cell)) >= -0.5 and _ring_at(WorldMap.cell_center(nxt)) < -0.5:
			job["wall"] = -1
			job["breach"] = true
			job["at"] = WorldMap.cell_center(cell)
			return
		cell = nxt
	var fallback := _nearest_wall(e.pos, e.id)
	if fallback != null:
		job["wall"] = fallback.id
		job["breach"] = false
	else:
		job["wall"] = -1
		job["breach"] = true
		job["at"] = _line_point(e.pos)


func _tower_drive(e: GameState.Enemy, d: Dictionary, dt: float, job: Dictionary) -> void:
	var goal := _tower_goal(job)
	var here := WorldMap.cell_of(e.pos.x, e.pos.z)
	var dest := goal
	if _xz(e.pos, goal) > 1.15:
		if e.next_cell >= 0 and not _enemy_can_enter(e.next_cell, false):
			e.next_cell = -1
		if int(job.get("route_stamp", -1)) != _route_stamp:
			e.next_cell = -1
		var goal_cell := _open_cell_near(goal)
		var refresh := e.next_cell < 0 or bool(job.get("resync", false))
		job["resync"] = false
		if not refresh:
			var step_at := WorldMap.cell_center(e.next_cell)
			refresh = _xz(e.pos, step_at) < 0.4
		if refresh:
			e.next_cell = _tower_next(job, here, goal_cell)
			if e.next_cell < 0:
				var along := _best_neighbor(_field, here)
				if along >= 0 and _enemy_can_enter(along, false):
					e.next_cell = along
		if e.next_cell >= 0 and e.next_cell != here:
			dest = WorldMap.cell_center(e.next_cell)
	_steer(e, d, dest, dt, 1.0)


func _tower_goal(job: Dictionary) -> Vector3:
	var wall_id := int(job["wall"])
	if wall_id >= 0 and st.structs[wall_id].alive():
		return _tower_stand(st.structs[wall_id], float(Defs.ENEMIES["siege_tower"]["r"]))
	var at: Vector3 = job["at"]
	return at


## Чуть снаружи грани стены: круг башни касается кладки, а не въезжает в неё.
func _tower_stand(wall: GameState.Struct, radius: float) -> Vector3:
	return wall.pos + _outward(wall.pos) * (1.0 + radius * 0.85)


func _nearest_wall(at: Vector3, salt: int) -> GameState.Struct:
	var side := _side_of(at)
	var best: GameState.Struct = null
	var best_d := 1e9
	for s: GameState.Struct in st.structs:
		if s.kind != "wall" or not s.alive():
			continue
		if _side_of(s.pos) != side:
			continue
		var dist := _xz(s.pos, at)
		if (s.id + salt) % 2 == 0:
			dist += 0.4
		if dist < best_d:
			best_d = dist
			best = s
	return best


func _open_cell_near(p: Vector3) -> int:
	var g := Defs.GRID
	var cell := WorldMap.cell_of(p.x, p.z)
	if _enemy_can_enter(cell, false):
		return cell
	var cx := cell % g
	var cz := int(cell / g)
	var best := -1
	var best_d := 1e9
	for dz in range(-3, 4):
		for dx in range(-3, 4):
			var nx: int = cx + dx
			var nz: int = cz + dz
			if nx < 0 or nz < 0 or nx >= g or nz >= g:
				continue
			var n := nz * g + nx
			if not _enemy_can_enter(n, false):
				continue
			var c := WorldMap.cell_center(n)
			var dist := Vector2(c.x - p.x, c.z - p.z).length()
			if dist < best_d:
				best_d = dist
				best = n
	return best


## Нитка клеток до цели. Те же правила шага, что были у поиска на каждом ходе,
## но считается, когда меняется цель или преграды, а не на каждом шаге.
func _tower_route(start: int, goal: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var g := Defs.GRID
	var n := g * g
	if start < 0 or goal < 0 or start >= n or goal >= n:
		return out
	if start == goal:
		out.append(start)
		return out
	var prev := PackedInt32Array()
	prev.resize(n)
	prev.fill(-1)
	prev[start] = start
	var q: Array[int] = [start]
	var head := 0
	var found := false
	while head < q.size():
		var c: int = q[head]
		head += 1
		if c == goal:
			found = true
			break
		var cx := c % g
		var cz := int(c / g)
		for dz in [-1, 0, 1]:
			var nz: int = cz + dz
			if nz < 0 or nz >= g:
				continue
			for dx in [-1, 0, 1]:
				if dx == 0 and dz == 0:
					continue
				var nx: int = cx + dx
				if nx < 0 or nx >= g:
					continue
				var nc := nz * g + nx
				if prev[nc] != -1:
					continue
				if not _enemy_can_enter(nc, false):
					continue
				if dx != 0 and dz != 0:
					if not _enemy_can_enter(cz * g + nx, false) or not _enemy_can_enter(nz * g + cx, false):
						continue
				prev[nc] = c
				q.append(nc)
	if not found:
		return out
	var chain: Array[int] = []
	var step := goal
	var guard := 0
	while guard < n:
		chain.append(step)
		if step == start:
			break
		step = prev[step]
		guard += 1
	if chain.is_empty() or int(chain[chain.size() - 1]) != start:
		return out
	chain.reverse()
	out.resize(chain.size())
	for i in chain.size():
		out[i] = int(chain[i])
	return out


func _route_ok(job: Dictionary, goal_cell: int) -> bool:
	if not job.has("route"):
		return false
	return int(job["route_goal"]) == goal_cell and int(job["route_stamp"]) == _route_stamp


func _tower_store(job: Dictionary, here: int, goal_cell: int) -> void:
	job["route"] = _tower_route(here, goal_cell)
	job["route_goal"] = goal_cell
	job["route_stamp"] = _route_stamp
	job["route_at"] = 0
	_tower_builds += 1


func _route_find(route: PackedInt32Array, here: int, hint: int) -> int:
	if hint >= 0 and hint < route.size() and int(route[hint]) == here:
		return hint
	var nxt := hint + 1
	if nxt >= 0 and nxt < route.size() and int(route[nxt]) == here:
		return nxt
	for i in route.size():
		if int(route[i]) == here:
			return i
	return -1


## Следующая клетка нитки. -2 значит, что нитка не про этот шаг и её надо пересчитать.
func _route_step(job: Dictionary, here: int) -> int:
	var route: PackedInt32Array = job["route"]
	var at := _route_find(route, here, int(job.get("route_at", 0)))
	if at < 0:
		return -2
	if at + 1 >= route.size():
		job["route_at"] = at
		return here
	var nxt := int(route[at + 1])
	if not _enemy_can_enter(nxt, false):
		return -2
	job["route_at"] = at
	return nxt


func _tower_next(job: Dictionary, here: int, goal_cell: int) -> int:
	if goal_cell < 0:
		return -1
	if _route_ok(job, goal_cell):
		var kept := _route_step(job, here)
		if kept >= 0:
			return kept
	_tower_store(job, here, goal_cell)
	var step := _route_step(job, here)
	return step if step >= 0 else -1


func _outward(p: Vector3) -> Vector3:
	if absf(p.x) > absf(p.z):
		return Vector3(signf(p.x), 0.0, 0.0)
	return Vector3(0.0, 0.0, signf(p.z) if p.z != 0.0 else 1.0)


func _side_of(p: Vector3) -> int:
	if absf(p.z) >= absf(p.x):
		return 0 if p.z >= 0.0 else 1
	return 2 if p.x >= 0.0 else 3


func _ring_at(p: Vector3) -> float:
	return maxf(absf(p.x), absf(p.z)) - Defs.WALL


func _line_point(p: Vector3) -> Vector3:
	var out := _outward(p)
	if absf(out.z) > 0.5:
		return Vector3(p.x, 0.0, out.z * (Defs.WALL + 1.0))
	return Vector3(out.x * (Defs.WALL + 1.0), 0.0, p.z)


## Летит к наружной стене своей стороны, по пути сбрасывает бомбы и за стеной
## выпускает отряд. Невысаженные живут только пока жив корабль — как у башни.
func _zeppelin(e: GameState.Enemy, d: Dictionary, dt: float) -> void:
	if not _drop.has(e.id):
		_drop[e.id] = {"docked": false, "sent": 0, "next": 0.0, "wall": -1}
		_zeppelin_aim(e, _drop[e.id])
	var job: Dictionary = _drop[e.id]
	e.lift = float(d["alt"])
	_zeppelin_bomb(e, d, job, dt)
	if bool(job["docked"]):
		_zeppelin_land(e, d, job)
		return
	if not st.inside_walls(e.pos):
		_zeppelin_fly(e, d, dt, job)
	e.pos.y = st.ground(e.pos.x, e.pos.z)
	if st.inside_walls(e.pos):
		_zeppelin_dock(e, d, job)


func _zeppelin_aim(e: GameState.Enemy, job: Dictionary) -> void:
	var wall := _nearest_wall(e.pos, e.id)
	job["wall"] = wall.id if wall != null else -1


func _zeppelin_target(job: Dictionary) -> GameState.Struct:
	var wall_id := int(job["wall"])
	if wall_id < 0 or wall_id >= st.structs.size():
		return null
	var wall := st.structs[wall_id]
	if wall.kind != "wall" or not wall.alive():
		return null
	return wall


## Бомба срывается в долю hit: у модели на этом кадре бочка пропадает с борта,
## дальше летит снаряд. Начатый сброс доигрывается и за стеной, новый уже нет.
func _zeppelin_bomb(e: GameState.Enemy, d: Dictionary, job: Dictionary, dt: float) -> void:
	if e.attack_t >= 0.0:
		e.attack_t += dt
		var alen := float(d["alen"])
		if not e.hit_done and e.attack_t >= alen * float(d["hit"]):
			e.hit_done = true
			_zeppelin_loose(e, d)
		if e.attack_t >= alen:
			e.attack_t = -1.0
			e.cd = float(d["cd"])
		return
	if bool(job["docked"]) or st.inside_walls(e.pos) or e.cd > 0.0:
		return
	var wall := _zeppelin_target(job)
	if wall == null:
		return
	if _dist_to_cells(e.pos, wall.cells) > float(d["range"]):
		return
	e.attack_t = 0.0
	e.hit_done = false
	e.act_seq += 1
	e.target_struct = wall.id


func _zeppelin_loose(e: GameState.Enemy, d: Dictionary) -> void:
	var wall_id := e.target_struct
	if wall_id < 0 or wall_id >= st.structs.size():
		return
	var wall := st.structs[wall_id]
	if wall.kind != "wall" or not wall.alive() or not wall.breakable():
		return
	var from := e.pos + Vector3(0.0, e.lift, 0.0)
	var kind: String = d["shot"]
	var shot := _shot(kind, from)
	shot.from = from
	shot.to = wall.pos + Vector3(0.0, 2.0, 0.0)
	var dist := _xz(shot.from, shot.to)
	shot.dur = 0.55 + dist / 22.0
	shot.arc = 1.2
	shot.dmg = e.damage(d["dmg"])
	shot.struct_dmg = e.damage(d["struct"])
	shot.radius = float(d["splash"])
	shot.foe = true
	shot.target_struct = wall.id


func _zeppelin_fly(e: GameState.Enemy, d: Dictionary, dt: float, job: Dictionary) -> void:
	var goal := _zeppelin_goal(e, job)
	var to := Vector3(goal.x - e.pos.x, 0.0, goal.z - e.pos.z)
	var dist := to.length()
	var step := float(d["speed"]) * dt
	if dist > 0.4:
		step = minf(step, dist)
		_face(e, goal, dt)
		e.pos += to / dist * step
	else:
		# Точка высадки снаружи: иначе корабль встанет у стены и ночь сочтёт его залипшим.
		var dir := -_outward(e.pos)
		_face(e, e.pos + dir, dt)
		e.pos += dir * step
	e.moving = true


func _zeppelin_goal(e: GameState.Enemy, job: Dictionary) -> Vector3:
	var wall_id := int(job["wall"])
	if wall_id >= 0 and wall_id < st.structs.size():
		var wall := st.structs[wall_id]
		if wall.kind == "wall":
			return wall.pos - _outward(wall.pos) * 6.0
	var out := _outward(e.pos)
	if absf(out.z) > 0.5:
		return Vector3(clampf(e.pos.x, -16.0, 16.0), 0.0, out.z * (Defs.WALL - 6.0))
	return Vector3(out.x * (Defs.WALL - 6.0), 0.0, clampf(e.pos.z, -16.0, 16.0))


## Позу башни не берём: она замирает на attack, и бочка срывается ещё раз уже без бомбы.
func _zeppelin_dock(e: GameState.Enemy, d: Dictionary, job: Dictionary) -> void:
	var spec: Dictionary = d["drop"]
	job["docked"] = true
	job["sent"] = 0
	job["next"] = st.time + float(spec["wait"])
	e.moving = false


func _zeppelin_land(e: GameState.Enemy, d: Dictionary, job: Dictionary) -> void:
	e.moving = false
	var spec: Dictionary = d["drop"]
	var crew: Array = spec["crew"]
	var sent := int(job["sent"])
	if sent >= crew.size():
		if st.time >= float(job["next"]):
			_damage_enemy(e, e.hp, "siege")
			_drop.erase(e.id)
		return
	if st.time < float(job["next"]):
		return
	if e.wave_rank > 0 and _born.size() >= _wave_room:
		return
	_born.append([String(crew[sent]), _tower_spot(e, int(job["wall"]), sent)])
	sent += 1
	job["sent"] = sent
	if sent >= crew.size():
		job["next"] = st.time + float(spec["leave"])
	else:
		job["next"] = st.time + float(spec["every"])


func _dist_to_cells(p: Vector3, cells: PackedInt32Array) -> float:
	var best := 1e9
	var h := Defs.CELL * 0.5
	for c in cells:
		var ctr := WorldMap.cell_center(int(c))
		var dx := maxf(absf(p.x - ctr.x) - h, 0.0)
		var dz := maxf(absf(p.z - ctr.z) - h, 0.0)
		var dist := sqrt(dx * dx + dz * dz)
		if dist < best:
			best = dist
	return best


func _living_wall(cell: int) -> GameState.Struct:
	var s := st.struct_at(cell)
	if s != null and s.blocks and s.alive() and WALLISH.has(s.kind):
		return s
	return null


## Живая кладка стены или цитадели под точкой — без ворот и двери.
func _masonry_under(at: Vector3) -> GameState.Struct:
	var s := st.struct_at(WorldMap.cell_of(at.x, at.z))
	if s != null and s.blocks and s.alive() and (s.kind == "wall" or s.kind == "cwall" or s.kind == "rwall"):
		return s
	return null


## Над живой кладкой брюхо не ниже верха: иначе летун торчит из стены.
func _flyer_above_wall(e: GameState.Enemy) -> void:
	var wall := _masonry_under(e.pos)
	if wall == null:
		return
	var top := _wall_top(wall)
	if e.lift < top:
		e.lift = top


## После хода: упёрся в стену или стоит на ней — к её верху, иначе на землю.
func _climb_lift(e: GameState.Enemy, dt: float) -> void:
	var wall := _wall_bump
	if wall == null:
		wall = _living_wall(WorldMap.cell_of(e.pos.x, e.pos.z))
	if wall != null:
		var top := _wall_top(wall)
		if e.lift < top:
			e.lift = minf(e.lift + Defs.CLIMB_UP * dt, top)
		elif e.lift > top:
			e.lift = maxf(e.lift - Defs.CLIMB_DOWN * dt, top)
	elif e.lift > 0.0:
		e.lift = maxf(e.lift - Defs.CLIMB_DOWN * dt, 0.0)


func _wall_top(s: GameState.Struct) -> float:
	return st.wall_top(s)


func _best_neighbor(field: PackedInt32Array, cell: int) -> int:
	var g := Defs.GRID
	var cx := cell % g
	var cz := cell / g
	var best := -1
	var best_v := field[cell]
	for dz in [-1, 0, 1]:
		for dx in [-1, 0, 1]:
			if dx == 0 and dz == 0:
				continue
			var nx: int = cx + dx
			var nz: int = cz + dz
			if nx < 0 or nz < 0 or nx >= g or nz >= g:
				continue
			var n := nz * g + nx
			var v := field[n]
			if v >= INF:
				continue
			if dx != 0 and dz != 0:
				if field[cz * g + nx] >= INF or field[nz * g + cx] >= INF or _solid(cz * g + nx) or _solid(nz * g + cx):
					continue
				v += 4
			if v < best_v:
				best_v = v
				best = n
	return best


## Стоит ли в клетке целая преграда. Разрушенная стена и пустое место под постройку преградой не считаются.
func _solid(cell: int) -> bool:
	var s := st.struct_at(cell)
	return s != null and s.blocks and s.alive() and s.kind != "sanctuary"


## Навес. Вплотную — дубина по преграде. Иначе глыба в человека на стене или башне,
## а если такого нет — в первую преграду на пути, как тролль. false: идти к замку.
func _lob_act(e: GameState.Enemy, d: Dictionary, dt: float) -> bool:
	var near := _lob_melee(e, d)
	if near != null:
		_face(e, near.pos, dt)
		_begin(e, -1, near.id)
		return true
	var who := _lob_person(e, d)
	if not who.is_empty():
		var at: Vector3 = who["pos"]
		_face(e, at, dt)
		_begin(e, int(who["hero"]), int(who["struct"]), int(who["soldier"]))
		return true
	if e.repath <= 0.0:
		e.repath = 1.0
		e.target_struct = _siege_target(e, d)
	if e.target_struct >= 0 and st.structs[e.target_struct].alive():
		_face(e, st.structs[e.target_struct].pos, dt)
		_begin(e, -1, e.target_struct)
		return true
	return false


## Ближайшая живая преграда, до которой добивает дубина. Дальше — уже бросок.
func _lob_melee(e: GameState.Enemy, d: Dictionary) -> GameState.Struct:
	var reach := float(d["reach"])
	var best: GameState.Struct = null
	var best_d := reach
	for s: GameState.Struct in st.structs:
		if not s.blocks or not s.alive() or not s.breakable() or s.camp >= 0:
			continue
		var dist := _dist_to_cells(e.pos, s.cells)
		if dist > best_d:
			continue
		best_d = dist
		best = s
	return best


## Человек на стене или башне в радиусе броска. Герой у орудия или лучник на площадке.
## На земле его берёт обычное агро, не навес.
func _lob_person(e: GameState.Enemy, d: Dictionary) -> Dictionary:
	var limit := float(d["range"])
	var best := limit
	var found := false
	var hero_id := -1
	var soldier_id := -1
	var struct_id := -1
	var pos := Vector3.ZERO
	for h: GameState.Hero in st.heroes.values():
		if not h.alive or h.mount < 0:
			continue
		var dist := _xz(e.pos, h.pos)
		if dist > best:
			continue
		best = dist
		found = true
		hero_id = h.id
		soldier_id = -1
		struct_id = h.mount
		pos = h.pos
	if st.soldiers.is_empty():
		if not found:
			return {}
		return {"hero": hero_id, "soldier": soldier_id, "struct": struct_id, "pos": pos}
	for u: GameState.Soldier in st.soldiers.values():
		if not st.on_platform(u):
			continue
		var dist := _xz(e.pos, u.pos)
		if dist > best:
			continue
		best = dist
		found = true
		hero_id = -1
		soldier_id = u.id
		struct_id = u.crew
		pos = u.pos
	if not found:
		return {}
	return {"hero": hero_id, "soldier": soldier_id, "struct": struct_id, "pos": pos}


## Глыба с рук. Высота вылета — доля роста h, отдельного числа для фигуры нет.
## Дуга поднимается, чтобы между броском и целью пройти над стеной.
func _loose_lob(e: GameState.Enemy, d: Dictionary, aim: Vector3, struct_id: int) -> void:
	var origin := e.pos + Vector3(0, float(d["h"]) * 0.75, 0)
	var land := Vector3(aim.x, st.ground(aim.x, aim.z) + 1.2, aim.z)
	if struct_id >= 0 and struct_id < st.structs.size():
		var top := _shot_top(st.structs[struct_id])
		if top > 1.0:
			land.y = top
	var shot := _shot(String(d["shot"]), origin)
	shot.foe_kind = e.kind
	if e.kind == "cyclops":
		shot.owner = e.id
	shot.from = origin
	shot.to = land
	var flat := land - origin
	shot.dir = flat.normalized() if flat.length() > 0.001 else Vector3(0, 0, -1)
	var dist := _xz(origin, land)
	shot.dur = 1.15 + dist / 28.0
	shot.arc = _lob_arc(origin, land, struct_id)
	shot.dmg = e.damage(d["dmg"])
	shot.struct_dmg = e.damage(d["struct"])
	shot.radius = float(d["splash"])
	shot.foe = true
	# Метка навеса лежит в hit: отдельного поля у снаряда нет, снимок его не возит.
	# Взрыв с этой меткой достаёт и тех, кто стоит на стене или башне.
	shot.hit["up"] = true
	shot.target_struct = struct_id


## Высота дуги. Над чужой стеной между броском и падением глыба идёт выше верха.
func _lob_arc(from: Vector3, to: Vector3, ignore: int) -> float:
	var dist := _xz(from, to)
	var arc := 5.0 + dist * 0.18
	if dist < 1.0:
		return arc
	var steps := int(dist / 1.0) + 1
	for i in range(1, steps):
		var u := float(i) / float(steps)
		if u > 0.92:
			continue
		var p := from.lerp(to, u)
		if _xz(p, to) < 2.5:
			continue
		var s := st.struct_at(WorldMap.cell_of(p.x, p.z))
		if s == null or s.id == ignore or not s.blocks or not s.alive():
			continue
		var top := _shot_top(s)
		if top <= 0.5:
			continue
		var hump := 4.0 * u * (1.0 - u)
		if hump < 0.12:
			continue
		var base_y := lerpf(from.y, to.y, u)
		var want := (top + 1.2 - base_y) / hump
		if want > arc:
			arc = want
	return arc


func _cannon_muzzle(e: GameState.Enemy, aim: Vector3 = Vector3.ZERO) -> Vector3:
	var origin := e.pos + Vector3.UP * Defs.CANNON_MUZZLE_HEIGHT
	var dir := Vector3.FORWARD.rotated(Vector3.UP, e.yaw)
	if aim != Vector3.ZERO:
		dir = Vector3(aim.x - origin.x, 0, aim.z - origin.z).normalized()
	var muzzle := origin + dir * Defs.CANNON_MUZZLE_FRONT
	# В упор дуло может оказаться уже за преградой. Проверка с казённой
	# части не даёт выстрелить через скалу или пропустить ближайшую кладку.
	var probe := GameState.Shot.new()
	probe.kind = "enemy_ball"
	var stop := st.shot_line(origin, muzzle, -1, probe)
	return origin.lerp(muzzle, stop * 0.5) if stop <= 1.0 else muzzle


func _cannon_seek(e: GameState.Enemy, d: Dictionary) -> Vector3:
	var reach := float(d["range"])
	# Стреляем прямо по курсу взвода. За проломом поле ведёт к
	# следующей преграде, в том числе к воротам цитадели и Камню.
	if not st.inside_walls(e.pos):
		var end := e.pos + e.battery_axis * reach
		end.y = Defs.CANNON_MUZZLE_HEIGHT
		if enemy_ball_target(_cannon_muzzle(e, end), end) >= 0:
			return end
	var id := _siege_target(e, d)
	if id >= 0:
		var end := st.structs[id].pos + Vector3.UP * Defs.CANNON_MUZZLE_HEIGHT
		if enemy_ball_target(_cannon_muzzle(e, end), end) >= 0:
			return end
	# В тесноте застрявшая машина ищет открытую часть стены рядом.
	if _siege_stalled(e):
		var best := Vector3.ZERO
		for s: GameState.Struct in st.structs:
			if s.camp >= 0 or not s.blocks or not s.alive() or not s.breakable():
				continue
			var dist := _xz(e.pos, s.pos)
			if dist > reach:
				continue
			var end := s.pos + Vector3.UP * Defs.CANNON_MUZZLE_HEIGHT
			if enemy_ball_target(_cannon_muzzle(e, end), end) >= 0:
				reach = dist
				best = end
		return best
	return Vector3.ZERO


func _cannon_step(e: GameState.Enemy, d: Dictionary, dt: float) -> void:
	if e.repath <= 0.0:
		e.repath = Defs.CANNON_SEEK
		e.cannon_aim = _cannon_seek(e, d)
	if e.cannon_aim != Vector3.ZERO:
		e.moving = false
		var to := e.cannon_aim - e.pos
		var yaw := atan2(-to.x, -to.z)
		e.yaw = rotate_toward(e.yaw, yaw, Defs.CANNON_TURN * dt)
		if e.cd <= 0.0 and is_zero_approx(angle_difference(e.yaw, yaw)):
			var id := enemy_ball_target(_cannon_muzzle(e), e.cannon_aim)
			if id >= 0:
				if _powder_skip.erase(e.id):
					e.cd = float(d.cd) + float(d.alen)
				else:
					_begin(e, -1, id)
			else:
				e.repath = 0.0
		return
	e.target_struct = -1
	e.cannon_fired = false
	var cell := WorldMap.cell_of(e.pos.x, e.pos.z)
	var next := _best_neighbor(_field, cell)
	# По открытой земле катим параллельно, а у воды, деревьев и
	# обрывов возвращаемся на обычный наземный путь через мост.
	var ahead := e.pos + e.battery_axis * Defs.CELL
	var front := WorldMap.cell_of(ahead.x, ahead.z)
	if not st.inside_walls(e.pos) and _field[front] < _field[cell] and _enemy_can_enter(front, false) and not _siege_stalled(e):
		_steer(e, d, ahead, dt, 1.0)
	else:
		_steer(e, d, WorldMap.cell_center(next) if next >= 0 else st.sanctuary.pos, dt, 1.0)


func _siege_target(e: GameState.Enemy, d: Dictionary) -> int:
	var cell := WorldMap.cell_of(e.pos.x, e.pos.z)
	var reach := float(d["range"])
	for _i in int(reach / Defs.CELL) + 4:
		var next := _best_neighbor(_field, cell)
		if next < 0:
			return -1
		var s := st.struct_at(next)
		if s != null and s.camp < 0 and s.blocks and s.alive() and s.breakable():
			return s.id if _xz(e.pos, s.pos) <= reach else -1
		cell = next
	return -1


func _enemy_can_enter(cell: int, climb: bool) -> bool:
	if st.moat[cell] == GameState.CLIFF:
		return false
	# Живая залежь закрывает клетку и ходячим, и лазающим. Летуны сюда не заходят.
	if st.node_blocks(cell):
		return false
	if map.deep_cells > 0 and map.crater_blocks(cell):
		return false
	var kind := map.cells[cell]
	if kind == WorldMap.ROCK:
		return false
	if kind == WorldMap.WATER:
		var b := st.bridge_at[cell]
		return b > 0 and st.structs[b - 1].alive()
	var s := st.struct_at(cell)
	if s == null or not s.blocks or not s.alive():
		return true
	return climb and WALLISH.has(s.kind)


func _slow_mul(e: GameState.Enemy) -> float:
	if e.slow <= 0.0:
		return 1.0
	return float(Defs.SOLDIERS["mage"]["slow"])


## Куда можно шагнуть боком. Открытая клетка пути — как раньше.
## Целая неломаемая постройка тоже: тело в неё не входит и ударом её не взять.
func _steer_free(goal: int) -> bool:
	if goal < 0 or goal >= _field.size():
		return false
	if _enemy_can_enter(goal, false) and _field[goal] < INF:
		return true
	var s := st.struct_at(goal)
	return s != null and s.blocks and s.alive() and not s.breakable()


## Бок крупного поверх шага пути, а не вместо него. Центр следующей клетки часто
## смотрит на соседа: если эту составляющую не снять, после нормализации она
## пересиливает зазор и строй сходится примерно к 3 м. Прямая на центр замка
## здесь не нужна — она весь марш уводила с поля путей.
func _big_spread(v: Vector3, dir: Vector3, lat: Vector3, squeeze: float) -> Vector3:
	var side_w := clampf(absf(squeeze), 0.0, 1.0)
	var path := v
	var closing := path.dot(lat)
	if closing * squeeze < 0.0:
		path -= lat * closing
	# Шаг смотрел почти строго на соседа. Короткая доля пути, чтобы не стоять боком.
	if path.length() < 0.2:
		path += dir * 0.2
	return path + lat * signf(squeeze) * side_w


## Клетка в двух метрах по боку ещё на пути к замку. Иначе зазор не берём:
## у брода и скалы бок упирается, а шаг клетки проходил.
func _spread_fits(e: GameState.Enemy, v: Vector3, climb: bool) -> bool:
	if v.length_squared() < 0.0001:
		return false
	var step := v.normalized() * Defs.CELL
	var cell := WorldMap.cell_of(e.pos.x + step.x, e.pos.z + step.z)
	if cell < 0 or cell >= _field.size():
		return false
	if not _enemy_can_enter(cell, climb):
		return false
	if not climb and _field[cell] >= INF:
		return false
	return true


func _steer(e: GameState.Enemy, d: Dictionary, target: Vector3, dt: float, mul: float) -> void:
	var to := Vector3(target.x - e.pos.x, 0, target.z - e.pos.z)
	var dist := to.length()
	var climb: bool = d["move"] == "climb"
	if dist < 0.05:
		e.moving = false
		return
	var dir := to / dist
	var goal := WorldMap.cell_of(target.x, target.z)
	var role := String(d["role"])
	# В дыру цель открыта, но тело не входит. В стену, которую надо бить, не уводим:
	# её клетка закрыта, и боковой шаг оставил бы таран и мечника без удара.
	# Башня и донжон не ломаются: упор в их клетку удара не даёт, а свои держат бойца.
	var unstick := not climb and String(d["move"]) == "ground" and not bool(d.get("machine", false))
	unstick = unstick and (role == "melee" or role == "shooter" or role == "incendiary")
	unstick = unstick and _steer_free(goal)
	var wave := _wave_foot(d)
	# У стены и во дворе — только тело и боковой шаг: иначе WAVE_SEP держит
	# второго вне удара, а темп с хвостом оставляет обоих без движения на 25 с.
	var form := wave and e.id not in _powder_guards and e.guard_post < 0 and not e.ambusher and _wave_form_ok(e)
	# Крупные держат широкий зазор там же, где пеший строй, — на подходе.
	var big_form := bool(d.get("big", false)) and _wave_form_ok(e)
	var push := Vector3.ZERO
	var squeeze := 0.0
	var r := float(d["r"])
	var g := Defs.GRID
	var cell := WorldMap.cell_of(e.pos.x, e.pos.z)
	var cx := cell % g
	var cz := cell / g
	# Ось подхода — на замок. Центр следующей клетки часто лежит в сторону соседа,
	# и проверка «сбоку» по этому шагу гасила широкий зазор: крупные сходились до тела.
	var approach := -_outward(e.pos)
	var lat := Vector3(-approach.z, 0.0, approach.x)
	# 6.5 м — четыре клетки. Окно в две теряло соседа раньше радиуса катапульты,
	# толчок пропадал, и путь к воротам снова сдвигал центры ближе 4.6 м.
	var scan := 1
	if big_form:
		scan = int(ceil(Defs.WAVE_SEP_BIG / Defs.CELL))
	for dz in range(-scan, scan + 1):
		for dx in range(-scan, scan + 1):
			var nx: int = cx + dx
			var nz: int = cz + dz
			if nx < 0 or nz < 0 or nx >= g or nz >= g:
				continue
			var list: Array = _hash.get(nz * g + nx, [])
			for o: GameState.Enemy in list:
				if o == e:
					continue
				var away := Vector3(e.pos.x - o.pos.x, 0, e.pos.z - o.pos.z)
				var dd := away.length()
				var od: Dictionary = Defs.ENEMIES[o.kind]
				var gap := r + float(od["r"])
				# Расширенный зазор — только сбоку/сзади: впереди тело, иначе второй
				# так и стоит за спиной вне удара по стене.
				if dd > 0.001 and away.dot(dir) / dd > -0.55:
					if form and o.guard_post < 0 and _wave_peer(od):
						gap = maxf(gap, Defs.WAVE_SEP)
				if dd < gap and dd > 0.001:
					push += away / dd * ((gap - dd) / gap)
				# Бок копим отдельно: прибавка к единичному шагу после нормализации
				# уравновешивалась около 3 м, и валун всё ещё накрывал двоих.
				if big_form and bool(od.get("big", false)) and dd > 0.001 and dd < Defs.WAVE_SEP_BIG:
					var side := away.dot(lat)
					var side_sign := signf(side)
					if absf(side) <= 0.05:
						side_sign = 1.0 if e.id > o.id else -1.0
					var deficit := (Defs.WAVE_SEP_BIG - absf(side)) / Defs.WAVE_SEP_BIG
					squeeze += deficit * side_sign
	var v := dir + push * 1.3
	# Чужая спина погасила шаг вперёд — уходим вбок. Иначе второй так и стоит
	# в шаге от стены, не дотягиваясь ударить и не сдвигаясь больше чем на метр.
	# Сторону не меняем, пока не пройден метр с лишним: иначе на границе клеток
	# тело качается туда-сюда и за двадцать пять секунд не сдвигается на метр.
	var crowded := push.length_squared() > 0.04 and v.dot(dir) < 0.2
	var hold := unstick and _jam_holding(e)
	# Обход толпы важнее зазора: пока выходим вбок, широкий строй шаг не переписывает.
	var sliding := false
	if unstick and (crowded or hold):
		var aside := _jam_side(e, dir)
		if aside.length_squared() > 0.01:
			v = aside
			_slid = true
			sliding = true
		elif crowded:
			var side := Vector3(-dir.z, 0.0, dir.x)
			if e.id % 2 == 1:
				side = -side
			v += side
	elif crowded:
		var side2 := Vector3(-dir.z, 0.0, dir.x)
		if e.id % 2 == 1:
			side2 = -side2
		v += side2
		_jam.erase(e.id)
	elif _jam.has(e.id):
		_jam.erase(e.id)
	# Сосед ближе 6.5 м почти всю ночь. Раньше это заменяло шаг клетки прямой
	# на центр замка и стирало обход: огр стоял у брода и в чистом поле.
	# У стены и во дворе big_form уже выключен.
	if big_form and absf(squeeze) > 0.001 and not sliding:
		var spread := _big_spread(v, dir, lat, squeeze)
		if _spread_fits(e, spread, climb):
			v = spread
	if v.length() > 1.0:
		v = v.normalized()
	var speed := float(d["speed"]) * mul * _slow_mul(e)
	if form:
		speed *= _wave_pace_mul(e)
	if map.cells[cell] == WorldMap.FORD:
		speed *= 0.55
	speed *= st.moat_mul(e.pos.x, e.pos.z, String(d["move"]) == "fly")
	var step := v * speed * dt
	var np := e.pos + step
	# Упор в преграду. Если враг уже стоит в запретной клетке (мост рухнул под ногами,
	# постройку возвели прямо на нём), упора нет — иначе он не выйдет оттуда никогда.
	if _enemy_can_enter(cell, climb) and not _enemy_can_enter(WorldMap.cell_of(np.x, np.z), climb):
		if _enemy_can_enter(WorldMap.cell_of(e.pos.x + step.x, e.pos.z), climb):
			np = e.pos + Vector3(step.x, 0, 0)
		elif _enemy_can_enter(WorldMap.cell_of(e.pos.x, e.pos.z + step.z), climb):
			np = e.pos + Vector3(0, 0, step.z)
		else:
			np = e.pos
	# В живую стену — только почти с её верха. Иначе запоминаем её: высоту доберёт ход после шага.
	if climb:
		var dest := WorldMap.cell_of(np.x, np.z)
		if dest != cell:
			var ahead := _living_wall(dest)
			if ahead != null and e.lift < _wall_top(ahead) - 0.4:
				_wall_bump = ahead
				_face(e, WorldMap.cell_center(dest), dt)
				e.moving = true
				e.pos.y = st.ground(e.pos.x, e.pos.z)
				return
	# Упор в толпу или в угол пролома: шаг вперёд нулевой, клетка цели при этом открыта.
	if unstick and _xz(np, e.pos) < speed * dt * 0.25:
		var free := _jam_side(e, dir)
		if free.length_squared() > 0.01:
			var slid := e.pos + free * speed * dt
			if _enemy_can_enter(WorldMap.cell_of(slid.x, slid.z), false):
				np = slid
				v = free
				_slid = true
	if not st.craters.is_empty() and e.lift <= 0.0 and not _flies(e) and not d.get("machine", false):
		np = st.crater_step(e.pos, np)
	e.pos = Vector3(np.x, st.ground(np.x, np.z), np.z)
	e.yaw = lerp_angle(e.yaw, atan2(-v.x, -v.z), minf(10.0 * dt, 1.0))
	e.moving = true


## Пеший боец волны: держит зазор, темп и обход. Машины, летуны, тыл и лазающие — нет.
func _wave_foot(d: Dictionary) -> bool:
	if String(d["move"]) != "ground" or bool(d.get("machine", false)) or d.has("rear") or d.has("howdah"):
		return false
	var role := String(d["role"])
	return role == "melee" or role == "shooter" or role == "incendiary"


## Первые WAVE_TAIL пеших этой волны — в хвост за героем снаружи. Машины, летуны и тыл не берём.
func _tail_take(e: GameState.Enemy) -> void:
	if _tail_left <= 0 or _tail_hero < 0:
		return
	var d: Dictionary = Defs.ENEMIES[e.kind]
	if not _wave_foot(d):
		return
	_tail_of[e.id] = _tail_hero
	_tail_left -= 1


## Хвост отпускает цель: герой мёртв, за стенами или боец до него дошёл. Остальные тогда — на замок.
func _tail_release() -> void:
	_tail_of.clear()
	_tail_hero = -1
	_tail_left = 0


## Идёт на героя хвоста, а не в пролом. Нет цели или дошёл — false, дальше обычный ход.
func _tail_step(e: GameState.Enemy, d: Dictionary, dt: float) -> bool:
	if not _tail_of.has(e.id):
		return false
	var hid := int(_tail_of[e.id])
	var h: GameState.Hero = st.heroes.get(hid)
	if h == null or not h.alive or st.hero_sheltered(h.pos):
		_tail_release()
		return false
	var reach := float(d["reach"]) + Defs.HERO_RADIUS
	if _xz(e.pos, h.pos) <= reach:
		_tail_release()
		return false
	_set_hero_aim(h)
	_steer(e, d, h.pos, dt, 1.0)
	return true


## Сосед, с которым пеший держит расширенный зазор. Тыл не втягиваем в строй.
func _wave_peer(od: Dictionary) -> bool:
	return _wave_foot(od)


## Строй волны — на подходе. У стены и внутри кольца — обычный шаг и удар.
func _wave_form_ok(e: GameState.Enemy) -> bool:
	return _ring_at(e.pos) > Defs.WAVE_FORM_RING


## Два квадрата на радиус. Координаты живых фиксируем до первого шага всей волны.
const _PACE_SIDE := Defs.WAVE_PACE_RAD * 0.5
# Начинаем со своего квадрата: его максимум точно в круге и часто уже даёт полный сброс темпа.
const _PACE_OFFSETS := [0, -1, 1, -2, 2]


func _wave_pace_add(e: GameState.Enemy, cost: int) -> void:
	var key := Vector2i(floori(e.pos.x / _PACE_SIDE), floori(e.pos.z / _PACE_SIDE))
	var mates: Array = _wave_mates[e.lane].get_or_add(key, [])
	var rec := [e.pos.x, e.pos.z, cost, e.id]
	# Максимум впереди: обычно хватает одной проверки на квадрат, без сортировки.
	if not mates.is_empty() and cost > int(mates[0][2]):
		mates.append(mates[0])
		mates[0] = rec
	else:
		mates.append(rec)


## Передний придерживает шаг, пока хвост того же направления далеко. Не ниже WAVE_PACE_MIN.
func _wave_pace_mul(e: GameState.Enemy) -> float:
	if e.lane < 0:
		e.lane = _lane_of(e.pos)
	if e.lane < 0 or e.lane >= _wave_mates.size():
		return 1.0
	var my: int = _field[WorldMap.cell_of(e.pos.x, e.pos.z)]
	if my >= INF:
		return 1.0
	var tail := my
	var rad2 := Defs.WAVE_PACE_RAD * Defs.WAVE_PACE_RAD
	var lane := _wave_mates[e.lane]
	var cx := floori(e.pos.x / _PACE_SIDE)
	var cz := floori(e.pos.z / _PACE_SIDE)
	for oz: int in _PACE_OFFSETS:
		for ox: int in _PACE_OFFSETS:
			var key := Vector2i(cx + ox, cz + oz)
			if not lane.has(key):
				continue
			var mates: Array = lane[key]
			var peak := int(mates[0][2])
			if peak <= tail:
				continue
			# В углу квадрата максимум может быть за кругом, а второй боец — внутри.
			for rec: Array in mates:
				var cost := int(rec[2])
				if cost <= tail or int(rec[3]) == e.id:
					continue
				var dx := float(rec[0]) - e.pos.x
				var dz := float(rec[1]) - e.pos.z
				if dx * dx + dz * dz > rad2:
					continue
				tail = cost
				if float(tail - my) * 0.2 >= Defs.WAVE_PACE_LEAD:
					return Defs.WAVE_PACE_MIN
				if tail == peak:
					break
	if tail <= my:
		return 1.0
	# Цена пути: 10 за клетку 2 м → метры опережения = (хвост − я) * 0.2.
	var lead_m := float(tail - my) * 0.2
	return lerpf(1.0, Defs.WAVE_PACE_MIN, clampf(lead_m / Defs.WAVE_PACE_LEAD, 0.0, 1.0))


## −1 / 0 / 1: уйти к соседней стороне стены, когда в направлении уже толпа.
func _wave_flank_side(e: GameState.Enemy) -> int:
	if e.lane < 0:
		e.lane = _lane_of(e.pos)
	if e.lane < 0 or e.lane >= _wave_lane_n.size():
		return 0
	if _wave_lane_n[e.lane] < Defs.WAVE_FLANK_MIN:
		return 0
	var slot := e.id % 3
	if slot == 1:
		return -1
	if slot == 2:
		return 1
	return 0


## Среди почти равных шагов поля выбираем тот, что ближе к смещению вдоль стены.
## Цель должна оставаться на поле путей — сквозь преграду не ходим.
func _wave_flank_next(e: GameState.Enemy, field: PackedInt32Array, cell: int, best: int) -> int:
	var flank := _wave_flank_side(e)
	if flank == 0 or best < 0:
		return best
	var out := _outward(e.pos)
	var side := Vector3(-out.z, 0.0, out.x)
	if side.length_squared() < 0.0001:
		return best
	side = side.normalized() * float(flank)
	var want := WorldMap.cell_center(best) + side * Defs.WAVE_FLANK_SPAN
	var want_cell := WorldMap.cell_of(want.x, want.z)
	if want_cell < 0 or want_cell >= field.size() or field[want_cell] >= INF or not _enemy_can_enter(want_cell, false):
		want = WorldMap.cell_center(best) + side * (Defs.WAVE_FLANK_SPAN * 0.5)
		want_cell = WorldMap.cell_of(want.x, want.z)
		if want_cell < 0 or want_cell >= field.size() or field[want_cell] >= INF or not _enemy_can_enter(want_cell, false):
			return best
	var best_v: int = field[best]
	var g := Defs.GRID
	var cx := cell % g
	var cz := cell / g
	var pick := best
	var pick_score := -1.0e20
	for dz in [-1, 0, 1]:
		for dx in [-1, 0, 1]:
			if dx == 0 and dz == 0:
				continue
			var nx: int = cx + dx
			var nz: int = cz + dz
			if nx < 0 or nz < 0 or nx >= g or nz >= g:
				continue
			var n := nz * g + nx
			var v: int = field[n]
			if v >= INF or v > best_v + 14:
				continue
			if dx != 0 and dz != 0:
				if field[cz * g + nx] >= INF or field[nz * g + cx] >= INF or _solid(cz * g + nx) or _solid(nz * g + cx):
					continue
			var c := WorldMap.cell_center(n)
			var score := -Vector2(c.x - want.x, c.z - want.z).length()
			score -= float(v - best_v) * 0.2
			if score > pick_score:
				pick_score = score
				pick = n
	return pick


## Уже выходим вбок и сторона ещё свободна. Метр с лишним — чтобы ночная проверка
## увидела сдвиг, а не качание на границе клетки.
func _jam_holding(e: GameState.Enemy) -> bool:
	if not _jam.has(e.id):
		return false
	var rec: Dictionary = _jam[e.id]
	var from: Vector3 = rec["from"]
	if _xz(e.pos, from) >= 1.4:
		return false
	var side: Vector3 = rec["side"]
	var nxt := e.pos + side * 0.35
	var cell := WorldMap.cell_of(nxt.x, nxt.z)
	return _enemy_can_enter(cell, false) and _field[cell] < INF


func _jam_side(e: GameState.Enemy, dir: Vector3) -> Vector3:
	if _jam_holding(e):
		var rec: Dictionary = _jam[e.id]
		var side: Vector3 = rec["side"]
		return side
	var pick := _open_side(e, dir)
	if pick.length_squared() < 0.01:
		_jam.erase(e.id)
		return Vector3.ZERO
	_jam[e.id] = {"side": pick, "from": e.pos}
	return pick


## Куда шагнуть, если вперёд не пускают. Дальше смотрим на метр с лишним:
## иначе оба бока в одной клетке кажутся свободными и тело качается на месте меньше чем на метр.
func _open_side(e: GameState.Enemy, dir: Vector3) -> Vector3:
	var side := Vector3(-dir.z, 0.0, dir.x)
	if side.length_squared() < 0.0001:
		return Vector3.ZERO
	side = side.normalized()
	var left_room := _side_room(e, side)
	var right_room := _side_room(e, -side)
	if left_room < 0.4 and right_room < 0.4:
		return Vector3.ZERO
	if right_room < 0.4:
		return side
	if left_room < 0.4:
		return -side
	if absf(left_room - right_room) > 0.2:
		return side if left_room > right_room else -side
	var left_at := e.pos + side * left_room
	var right_at := e.pos - side * right_room
	var left_cost: int = _field[WorldMap.cell_of(left_at.x, left_at.z)]
	var right_cost: int = _field[WorldMap.cell_of(right_at.x, right_at.z)]
	if left_cost != right_cost:
		return side if left_cost < right_cost else -side
	return side if e.id % 2 == 0 else -side


func _side_room(e: GameState.Enemy, side: Vector3) -> float:
	var room := 0.0
	var dists: Array[float] = [0.5, 1.1, 1.7]
	for dist: float in dists:
		var p := e.pos + side * dist
		var cell := WorldMap.cell_of(p.x, p.z)
		if not _enemy_can_enter(cell, false) or _field[cell] >= INF:
			break
		room = dist
	return room


func _face(e: GameState.Enemy, at: Vector3, dt: float) -> void:
	var to := Vector3(at.x - e.pos.x, 0, at.z - e.pos.z)
	if to.length() > 0.05:
		e.yaw = lerp_angle(e.yaw, atan2(-to.x, -to.z), minf(12.0 * dt, 1.0))


func _clear(a: Vector3, b: Vector3, climb: bool) -> bool:
	var dist := _xz(a, b)
	var steps := int(dist / 1.0) + 1
	for i in range(1, steps):
		var p := a.lerp(b, float(i) / steps)
		if not _enemy_can_enter(WorldMap.cell_of(p.x, p.z), climb):
			return false
	return true


func _xz(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


## Метры по земле до ближайшей клетки, не до центра строения.
## Иначе кусок стены в 4 м не задевается, когда валун лёг у его края.
func _dist_struct(p: Vector3, s: GameState.Struct) -> float:
	return st.struct_gap(p, s)


## Холод режет только короткий шаг. Перенос дальше 1.2 м (телепорт, возрождение, проверка) не трогаем.
func _rein_hero(h: GameState.Hero, dt: float) -> void:
	var allow := Defs.HERO_SPEED * h.slow_mul * dt
	var delta := Vector3(h.pos.x - h.mark.x, 0.0, h.pos.z - h.mark.z)
	var dist := delta.length()
	if dist > allow and dist <= 1.2:
		var pos := h.mark + delta * (allow / dist)
		h.pos = Vector3(pos.x, st.hero_surface_y(pos.x, pos.z, h.mark), pos.z)
	h.mark = h.pos


func _forget_enemy(e: GameState.Enemy) -> void:
	_mend_ready.erase(e.id)
	_mend_dry.erase(e.id)
	_drop.erase(e.id)
	_drake.erase(e.id)
	_lich_at.erase(e.id)
	_hold.erase(e.id)
	_jam.erase(e.id)
	_haul_stuck.erase(e.id)
	_siege_wait.erase(e.id)
	_rite.erase(e.id)
	st.remove_enemy(e)


func _chill_hero(h: GameState.Hero, frost: Dictionary) -> void:
	if not h.alive:
		return
	h.slow = maxf(h.slow, float(frost["time"]))
	h.slow_mul = float(frost["slow"])


func _chill_soldier(u: GameState.Soldier, frost: Dictionary) -> void:
	if not u.alive or u.hidden:
		return
	u.slow = maxf(u.slow, float(frost["time"]))
	u.slow_mul = float(frost["slow"])


## То же пятно, что у огня, но дерево не загорается: холод только ранит и тормозит людей.
func _frost_breath(e: GameState.Enemy, d: Dictionary, job: Dictionary) -> void:
	var at: Vector3 = job["at"]
	var radius := float(d["scorch"])
	var frost: Dictionary = d["frost"]
	var amount := e.damage(d["struct"])
	var body := e.damage(d["dmg"])
	for s: GameState.Struct in st.structs:
		if not s.breakable() or not s.alive() or s.camp >= 0 or s.kind == "bridge":
			continue
		if _xz(s.pos, at) > radius:
			continue
		_damage_struct(s, amount, s.pos + Vector3(0, 1.5, 0), "", -1, e.kind)
	for h: GameState.Hero in st.heroes.values():
		if not h.alive or _xz(h.pos, at) > radius:
			continue
		_note_torch_hit(h.pos)
		_damage_hero(h, body, "", "magic")
		_chill_hero(h, frost)
	if st.soldiers.is_empty():
		return
	for u: GameState.Soldier in st.soldiers.values():
		if not u.alive or u.hidden or _xz(u.pos, at) > radius:
			continue
		_note_torch_hit(u.pos)
		_damage_soldier(u, body, "", "magic")
		_chill_soldier(u, frost)


func _sip(e: GameState.Enemy, d: Dictionary) -> void:
	if e.air or e.lift > 0.35:
		return
	var before := 0.0
	var after := 0.0
	if _aim.hero != null:
		before = _aim.hero.hp
		_note_torch_hit(_aim.hero.pos)
		_damage_hero(_aim.hero, e.damage(d["dmg"]), e.kind)
		after = _aim.hero.hp
	elif _aim.soldier != null:
		before = _aim.soldier.hp
		_note_torch_hit(_aim.soldier.pos)
		_damage_soldier(_aim.soldier, e.damage(d["dmg"]), e.kind)
		after = _aim.soldier.hp
	var taken := maxf(before - after, 0.0)
	if taken <= 0.0:
		return
	var before_v := e.hp
	e.hp = minf(e.hp + taken * float(d["sip"]), e.max_hp)
	_float_heal(_num_key("e", e.id), e.hp - before_v, e.pos + Vector3(0, 1.0 + e.lift, 0))


## Мышь перелетает преграды, но для укуса садится на землю под целью.
func _vamp_can_land(e: GameState.Enemy, pos: Vector3, gap: float, reach: float) -> bool:
	if pos.y - st.ground(pos.x, pos.z) > Defs.SWORD_LIFT:
		return false
	return e.air or e.lift > 0.0 or gap > reach or _melee_clear(e, pos, false)


## Люди за стеной тоже цель: мышь летит к ним, не ищет обход.
func _vamp_seek(e: GameState.Enemy, d: Dictionary) -> void:
	_clear_aim()
	var best := float(d["seek"])
	var reach := float(d["reach"])
	var gap := 0.0
	for h: GameState.Hero in st.heroes.values():
		if not h.alive or h.mount >= 0:
			continue
		gap = _xz(e.pos, h.pos)
		if gap >= best or not _vamp_can_land(e, h.pos, gap, reach + Defs.HERO_RADIUS):
			continue
		best = gap
		_set_hero_aim(h)
	if st.soldiers.is_empty():
		return
	for u: GameState.Soldier in st.soldiers.values():
		if not u.alive or u.hidden:
			continue
		if u.crew >= 0 and st.on_platform(u):
			continue
		gap = _xz(e.pos, u.pos)
		if gap >= best or not _vamp_can_land(e, u.pos, gap, reach + float(Defs.SOLDIERS[u.kind]["r"])):
			continue
		best = gap
		_set_soldier_aim(u)


## В позиции хранится уровень земли. При отрисовке и попадании отдельно прибавляется lift.
func _glide(e: GameState.Enemy, dest: Vector3, pace: float, dt: float) -> void:
	var to := Vector3(dest.x - e.pos.x, 0.0, dest.z - e.pos.z)
	var dist := to.length()
	if dist < 0.08:
		e.moving = false
		_flyer_above_wall(e)
		e.pos.y = st.ground(e.pos.x, e.pos.z)
		return
	var dir := to / dist
	var step := minf(pace * dt, dist)
	var x := e.pos.x + dir.x * step
	var z := e.pos.z + dir.z * step
	e.pos = Vector3(x, st.ground(x, z), z)
	_flyer_above_wall(e)
	e.yaw = lerp_angle(e.yaw, atan2(-dir.x, -dir.z), minf(10.0 * dt, 1.0))
	e.moving = true


## По земле, если путь открыт. Иначе мышью через стену и садится только вплотную.
## Пока снижается, он ещё летун: меч выше SWORD_LIFT его не берёт.
func _vamp_step(e: GameState.Enemy, d: Dictionary, dt: float) -> void:
	_vamp_seek(e, d)
	var alt := float(d["alt"])
	var dive := float(d["dive"])
	var land := float(d["land"])
	var goal := st.sanctuary.pos
	var dist := _xz(e.pos, goal)
	if _aim_ok and _aim.mount < 0:
		goal = _aim.pos
		dist = _xz(e.pos, goal)
	var blocked := not _clear(e.pos, goal, false)
	var flying := e.air and dist > land
	if not e.air and blocked and dist > land:
		flying = true
	# Если человек вплотную к стене со двора, радиус посадки начинается ещё над кладкой.
	if e.air and _aim_ok and dist <= land and _solid(WorldMap.cell_of(e.pos.x, e.pos.z)):
		flying = true
	if flying:
		e.air = true
		e.lift = minf(alt, e.lift + dive * dt)
		_glide(e, goal, float(d["bat"]), dt)
		return
	if e.lift > 0.05 or e.air:
		e.lift = maxf(0.0, e.lift - dive * dt)
		e.air = e.lift > 0.2
		if e.lift <= 0.05:
			e.air = false
			e.lift = 0.0
		e.pos.y = st.ground(e.pos.x, e.pos.z)
		e.moving = false
		return
	e.air = false
	e.lift = 0.0
	if _aim_ok and _aim.mount < 0:
		var reach := float(d["reach"]) + _aim.radius
		if dist <= reach:
			_face(e, goal, dt)
			_begin(e, _hid, -1, _sid)
			return
		_steer(e, d, goal, dt, 1.0)
		return
	_steer(e, d, goal, dt, 1.0)


## Стоя — человек с длинным мечом. Пока бежит или бьёт с разбега — волк, достаёт короче.
func _ghoul_step(e: GameState.Enemy, d: Dictionary, dt: float) -> void:
	_pick_aim(e, d)
	var wolf: Dictionary = d["wolf"]
	var bite := float(wolf["reach"])
	var stand := float(d["reach"])
	if _aim_ok and _aim.mount < 0:
		bite += _aim.radius
		stand += _aim.radius
		var gap := _xz(e.pos, _aim.pos)
		if e.cd > 0.0 and gap <= stand:
			e.form = false
			e.moving = false
			_face(e, _aim.pos, dt)
			return
		if not e.form and gap <= stand:
			e.form = false
			_face(e, _aim.pos, dt)
			_begin(e, _hid, -1, _sid)
			return
		if gap <= bite:
			e.form = true
			_face(e, _aim.pos, dt)
			_begin(e, _hid, -1, _sid)
			return
		e.form = true
		_steer(e, d, _aim.pos, dt, 1.0)
		return
	e.form = true
	_follow(e, d, dt, float(wolf["reach"]))


func _lich_mark(e: GameState.Enemy, d: Dictionary) -> Vector3:
	var limit := float(d["range"])
	var best := limit
	var at := e.pos
	var found := false
	var gap := 0.0
	for h: GameState.Hero in st.heroes.values():
		if not h.alive:
			continue
		gap = _xz(e.pos, h.pos)
		if gap > best:
			continue
		best = gap
		at = h.pos
		found = true
	for u: GameState.Soldier in st.soldiers.values():
		if not u.alive or u.hidden:
			continue
		gap = _xz(e.pos, u.pos)
		if gap > best:
			continue
		best = gap
		at = u.pos
		found = true
	if found:
		return at
	var sanct := st.sanctuary.pos
	var to := Vector3(sanct.x - e.pos.x, 0.0, sanct.z - e.pos.z)
	var span := to.length()
	if span < 0.1 or span <= limit:
		return sanct
	return e.pos + to / span * limit


func _lich_step(e: GameState.Enemy, d: Dictionary, dt: float) -> void:
	if e.cd <= 0.0 and e.attack_t < 0.0:
		var mark := _lich_mark(e, d)
		_lich_at[e.id] = mark
		_face(e, mark, dt)
		_begin(e, -1, -1)
		return
	_hold_walk(e, d, dt)


func _loose_cloud(e: GameState.Enemy, d: Dictionary) -> void:
	var spec: Dictionary = d["cloud"]
	var aim := st.sanctuary.pos
	if _lich_at.has(e.id):
		var stored: Vector3 = _lich_at[e.id]
		aim = stored
	var origin := e.pos + Vector3(0, float(d["h"]) * 0.8, 0)
	var land := Vector3(aim.x, st.ground(aim.x, aim.z) + 1.4, aim.z)
	var shot := _shot("cloud", origin)
	shot.from = origin
	shot.to = land
	var flat := land - origin
	shot.dir = flat.normalized() if flat.length() > 0.001 else Vector3(0, 0, -1)
	var span := _xz(origin, land)
	shot.dur = 0.9 + span / 24.0
	shot.arc = _lob_arc(origin, land, -1)
	shot.dmg = e.damage(spec["dps"])
	shot.radius = float(spec["splash"])
	shot.hang = float(spec["hang"])
	shot.foe = true
	shot.speed = 0.0
	_fx("combat_cast", origin, e.kind)


func _tick_cloud(s: GameState.Shot, dt: float) -> void:
	s.t += dt
	if s.arc > 0.0:
		var u := clampf(s.t / maxf(s.dur, 0.05), 0.0, 1.0)
		var prev := s.pos
		s.pos = s.from.lerp(s.to, u) + Vector3(0, s.arc * 4.0 * u * (1.0 - u), 0)
		if (s.pos - prev).length() > 0.001:
			s.dir = (s.pos - prev).normalized()
		if u >= 1.0:
			s.arc = 0.0
			s.t = 0.0
			s.dur = maxf(s.hang, 0.2)
			s.pos = s.to
			s.from = s.to
			s.speed = 0.0
		return
	var hit := s.dmg * dt
	if hit > 0.0:
		for h: GameState.Hero in st.heroes.values():
			if h.alive and _xz(h.pos, s.pos) <= s.radius:
				_note_torch_hit(h.pos)
				_damage_hero(h, hit, "", "magic")
		if not st.soldiers.is_empty():
			for man: GameState.Soldier in st.soldiers.values():
				if man.alive and not man.hidden and _xz(man.pos, s.pos) <= s.radius:
					_note_torch_hit(man.pos)
					_damage_soldier(man, hit, "", "magic")
	if s.t >= s.dur:
		st.shots.erase(s.id)


## Стрела в стену без урона: скелет-лучник стоит и делает вид, что стреляет.
func _loose_wall_shot(e: GameState.Enemy, _d: Dictionary, s: GameState.Struct) -> void:
	var origin := e.pos + Vector3(0, 1.4, 0)
	var aim := s.pos + Vector3(0, 2.2, 0)
	var shot := _shot("arrow", origin)
	var to := aim - origin
	if to.length() < 0.05:
		to = Vector3(0, 0, -1)
	shot.dir = to.normalized()
	shot.speed = 30.0
	shot.dur = to.length() / shot.speed + 0.25
	shot.dmg = 0.0
	shot.struct_dmg = 0.0
	shot.foe = true
	_fx("combat_sound", origin, "enemy_bow")


func _back_shot(e: GameState.Enemy, d: Dictionary, dt: float) -> bool:
	var id := _siege_target(e, d)
	if id < 0:
		return false
	# Стрела стену не берёт: обстрел — картинка, пока впереди есть кому ломать.
	# Без ломающих стрелок идёт дальше, иначе одиночка держал ночь до предела.
	if not _wave_has_breaker(e):
		return false
	var s := st.structs[id]
	_face(e, s.pos, dt)
	_begin(e, -1, id)
	return true


## Есть ли в волне живой, кто может ломать строения (не стрелок).
func _wave_has_breaker(e: GameState.Enemy) -> bool:
	for o: GameState.Enemy in st.enemies.values():
		if o == e or not o.alive or o.camp >= 0:
			continue
		if String(Defs.ENEMIES[o.kind]["role"]) != "shooter":
			return true
	return false


## Путь уже в дыре, а целая стена сбоку. Стрела без урона, как по преграде на пути.
func _near_wall_shot(e: GameState.Enemy, d: Dictionary, dt: float) -> bool:
	var reach := float(d["range"])
	var best: GameState.Struct = null
	var best_d := reach
	for s: GameState.Struct in st.structs:
		if not s.blocks or not s.alive() or not s.breakable() or s.camp >= 0:
			continue
		var dist := _dist_struct(e.pos, s)
		if dist > best_d:
			continue
		best_d = dist
		best = s
	if best == null:
		return false
	_face(e, best.pos, dt)
	_begin(e, -1, best.id)
	return true


func _front_line(o: GameState.Enemy) -> bool:
	if not o.alive or o.camp >= 0:
		return false
	var info: Dictionary = Defs.ENEMIES[o.kind]
	if String(info.get("move", "")) == "fly" or bool(info.get("machine", false)):
		return false
	var role := String(info["role"])
	if role == "healer" or role == "lich" or role == "raiser" or role == "drake" or role == "deploy":
		return false
	return true


## Сзади ближайшего к замку бойца и чуть в сторону, чтобы без трупов не стоять столбом.
func _hold_walk(e: GameState.Enemy, d: Dictionary, dt: float) -> void:
	var gap := float(d.get("gap", 4.0))
	var best: GameState.Enemy = null
	var best_cost := INF
	for o: GameState.Enemy in st.enemies.values():
		if not _front_line(o):
			continue
		if st.inside_walls(o.pos) and not st.inside_walls(e.pos):
			continue
		var cell := WorldMap.cell_of(o.pos.x, o.pos.z)
		if cell < 0 or cell >= _field.size():
			continue
		var cost := _field[cell]
		if cost < best_cost:
			best_cost = cost
			best = o
	var away := Vector3(0, 0, 1)
	var home := e.pos
	if best == null:
		# Строя больше нет — прикрывать некого. Идём на замок как все: иначе
		# последний некромант стоял бы в темноте и держал ночь до предела.
		_follow(e, d, dt)
		return
	away = best.pos - st.sanctuary.pos
	if away.length() < 0.2:
		away = Vector3(0, 0, 1)
	away = away.normalized()
	home = best.pos + away * gap
	_hold[e.id] = home
	var side := Vector3(-away.z, 0.0, away.x)
	var wob := sin(st.time * 0.9 + float(e.id) * 0.7) * 2.2
	var dest := home + side * wob
	if _xz(e.pos, dest) < 0.35:
		e.moving = false
		_face(e, dest, dt)
		return
	_steer(e, d, dest, dt, 1.0)


func _raiser_step(e: GameState.Enemy, d: Dictionary, dt: float) -> void:
	var spec: Dictionary = d["raise"]
	if st.time >= float(_rite.get(e.id, 0.0)):
		_rite[e.id] = st.time + float(spec["every"])
		e.act_seq += 1
		_raise_near(e, spec)
	_hold_walk(e, d, dt)


func _corpse_offer(kind: String, ours: bool) -> String:
	if ours:
		if kind == "worker":
			return ""
		return "mob"
	var info: Dictionary = Defs.ENEMIES[kind]
	if bool(info.get("machine", false)):
		return ""
	var how: Variant = info.get("raise", "")
	if how is String and String(how) == "never":
		return ""
	if int(info.get("crystals", 0)) > 0:
		return "bulk"
	return "mob"


func _risen_living(only_big: bool) -> int:
	var n := 0
	for o: GameState.Enemy in st.enemies.values():
		if not o.alive or not o.risen:
			continue
		if only_big and not o.bulk:
			continue
		n += 1
	for item in _born:
		var born: Array = item
		if born.size() < 3 or not bool(born[2]):
			continue
		if only_big and (born.size() < 4 or not bool(born[3])):
			continue
		n += 1
	return n


func _raise_pick(spec: Dictionary, bulk: bool) -> String:
	if bulk and rng.randf() > float(spec["p"]):
		return ""
	var table: Dictionary = spec["rare"] if bulk else spec["mob"]
	var total := 0.0
	for key in table:
		total += float(table[key])
	if total <= 0.0:
		return ""
	var roll := rng.randf() * total
	var pick := ""
	for key in table:
		roll -= float(table[key])
		if roll <= 0.0:
			pick = String(key)
			break
	if pick == "":
		for key in table:
			pick = String(key)
			break
	return pick


func _raise_near(e: GameState.Enemy, spec: Dictionary) -> void:
	if e.wave_rank > 0 and _born.size() >= _wave_room:
		return
	if _risen_living(false) >= int(spec["cap"]):
		return
	var radius := float(spec["range"])
	if e.kind == "archlich" and LostBell.raise_tag(self, e, radius):
		return
	var best_d := radius
	var best_id := -1
	var best_foe := false
	var best_pos := Vector3.ZERO
	var best_offer := ""
	var big_full := _risen_living(true) >= int(spec["big"])
	var offer := ""
	var gap := 0.0
	for o: GameState.Enemy in st.enemies.values():
		if o == e or o.alive or o.spent or o.risen or o.guard_post >= 0 or o.died < 0.0:
			continue
		if st.time - o.died > Defs.CORPSE_TIME:
			continue
		offer = _corpse_offer(o.kind, false)
		if offer == "" or (offer == "bulk" and big_full):
			continue
		gap = _xz(e.pos, o.pos)
		if gap > best_d:
			continue
		best_d = gap
		best_id = o.id
		best_foe = true
		best_pos = o.pos
		best_offer = offer
	# Предводитель в первую очередь обращает гарнизон, даже если ближе лежит враг.
	if e.kind == "archlich":
		best_d = radius
	for u: GameState.Soldier in st.soldiers.values():
		if u.alive or u.spent or u.hidden or u.died < 0.0:
			continue
		if st.time - u.died > Defs.CORPSE_TIME:
			continue
		offer = _corpse_offer(u.kind, true)
		if offer == "" or (offer == "bulk" and big_full):
			continue
		gap = _xz(e.pos, u.pos)
		if gap > best_d:
			continue
		best_d = gap
		best_id = u.id
		best_foe = false
		best_pos = u.pos
		best_offer = offer
	if best_id < 0:
		return
	var bulk := best_offer == "bulk"
	var kind := ""
	if best_foe or e.kind != "archlich":
		kind = _raise_pick(spec, bulk)
	if best_foe:
		var dead: GameState.Enemy = st.enemies.get(best_id)
		if dead == null:
			return
		dead.spent = true
	else:
		var man: GameState.Soldier = st.soldiers.get(best_id)
		if man == null:
			return
		man.spent = true
		if st.bell_tags.has(best_id):
			_emit(["bell_tag", best_id, {}])
		if e.kind == "archlich":
			kind = LostBell.cursed(man.kind)
	if kind == "":
		return
	_eat.append({"foe": best_foe, "id": best_id})
	_born.append([kind, best_pos, true, bulk])
	_fx("combat_cast", e.pos, e.kind)


# ---------- снаряды ----------

func _flies(e: GameState.Enemy) -> bool:
	return st.flies(e)


## Летуна в воздухе достаёт только снаряд с air. Севший — до SWORD_LIFT, как меч.
## Кто не летун, держит прежний потолок SHOT_LIFT.
func _shot_hits(e: GameState.Enemy, kind: String) -> bool:
	return st.shot_hits(e, kind)


func _bolt_chest_y(at: Vector3, e: GameState.Enemy) -> float:
	return st.ground(at.x, at.z) + 1.0 + e.lift


## Летун прямо под прицелом задаёт уклон даже при стрельбе вслепую.
## Прогноз видимого летуна нужен только при пустом прицеле, чтобы не отнять
## у героя выстрел по наземной цели. Направление на карте всегда задаёт герой.
func _manual_bolt_y(origin: Vector3, at: Vector3) -> float:
	var best: GameState.Enemy = null
	var best_d := 1.0e9
	var ahead_y := at.y + 0.9
	var ahead_d := 1.0e9
	var ground := false
	var night := 1.0 if st.is_night() else 0.0
	for foe: GameState.Enemy in st.enemies.values():
		if not foe.alive:
			continue
		var slack := float(Defs.ENEMIES[foe.kind]["r"]) + Defs.SHOT_MARGIN
		var dist := _xz(foe.pos, at)
		if not _flies(foe):
			if dist <= slack and st.sight_at(foe.pos.x, foe.pos.z, night):
				ground = true
			continue
		if dist <= slack:
			if dist < best_d:
				best_d = dist
				best = foe
			continue
		if best != null or ground or not foe.moving:
			continue
		var ahead := _aim_ahead(origin, foe, "bolt")
		dist = _xz(ahead, at)
		if dist <= slack and dist < ahead_d and st.sight_at(foe.pos.x, foe.pos.z, night):
			ahead_d = dist
			ahead_y = _bolt_chest_y(ahead, foe)
	if best != null:
		return _bolt_chest_y(best.pos, best)
	return at.y + 0.9 if ground else ahead_y


func _hero_arrow(h: GameState.Hero, shot: GameState.Shot, dir: Vector3) -> Vector3:
	return st.hero_arrow(h, shot, dir)


func _shot(kind: String, pos: Vector3) -> GameState.Shot:
	var s := GameState.Shot.new()
	s.id = _next_id
	_next_id += 1
	s.kind = kind
	s.pos = pos
	st.shots[s.id] = s
	return s


## Наводка и реальный полёт идут по одним клеткам. Неразрушимая башня
## заслоняет стену так же, как скала. Орудие само задаёт высоту и дальность.
func enemy_ball_target(muzzle: Vector3, aim: Vector3) -> int:
	var probe := GameState.Shot.new()
	probe.kind = "enemy_ball"
	st.shot_line(muzzle, aim, -1, probe)
	return probe.target_struct


func fire_enemy_ball(e: GameState.Enemy, muzzle: Vector3, aim: Vector3, damage: float) -> GameState.Shot:
	var target := enemy_ball_target(muzzle, aim)
	if target < 0 or muzzle.is_equal_approx(aim) or not e.alive or e.retreat:
		return null
	var s := _shot("enemy_ball", muzzle)
	s.from = muzzle
	s.to = aim
	s.dir = muzzle.direction_to(aim)
	s.speed = Defs.ENEMY_BALL_SPEED
	s.dur = muzzle.distance_to(aim) / s.speed
	s.foe = true
	s.foe_kind = e.kind
	s.owner = e.id
	s.struct_dmg = damage
	s.target_struct = target
	_fx("cannon_fire", muzzle, s.dir, e.id)
	return s


func _tick_enemy_ball(s: GameState.Shot) -> void:
	var next := s.from.lerp(s.to, minf(s.t / s.dur, 1.0))
	var hit := st.shot_line(s.pos, next, -1, s)
	if hit <= 1.0:
		var at := s.pos.lerp(next, hit)
		if s.target_struct >= 0:
			_damage_struct(st.structs[s.target_struct], s.struct_dmg, at, s.foe_kind)
		_fx("cannon_impact", at, s.dir)
		st.shots.erase(s.id)
	elif s.t >= s.dur:
		st.shots.erase(s.id)
	else:
		s.pos = next


func _tick_shots(dt: float) -> void:
	for s: GameState.Shot in st.shots.values():
		if s.kind == "curse":
			Archlich.tick_mark(self, s)
			continue
		if s.kind == "cloud":
			_tick_cloud(s, dt)
			continue
		s.t += dt
		if s.kind == "enemy_ball":
			_tick_enemy_ball(s)
			continue
		if s.arc > 0.0:
			var u := clampf(s.t / s.dur, 0.0, 1.0)
			var prev := s.pos
			s.pos = s.from.lerp(s.to, u) + Vector3(0, s.arc * 4.0 * u * (1.0 - u), 0)
			if (s.pos - prev).length() > 0.001:
				s.dir = (s.pos - prev).normalized()
			if u >= 1.0:
				_land(s)
				st.shots.erase(s.id)
			continue
		var prev := s.pos
		# Последний шаг болта заканчивается на границе дальности, даже между тиками.
		var flight := dt
		if s.t > s.dur and (s.kind == "yard_ball" or (s.kind == "bolt" and s.launch >= 0 and st.structs[s.launch].weapon == "ballista")):
			flight -= s.t - s.dur
		s.pos += s.dir * s.speed * flight
		# Болт за тик пролетает около 2 м — смотрим весь отрезок, не одну конечную точку.
		var hero_shot := not s.foe and s.owner >= 0 and st.heroes.has(s.owner)
		var probe := s if hero_shot else null
		var block_t := st.cannon_line(prev, s.pos, s.launch, probe) if s.kind == "yard_ball" else _shot_line(prev, s.pos, s.launch, probe)
		var done := false
		var wagon_t := st.powder_hit(prev, s.pos, block_t) if hero_shot else block_t
		if s.kind == "yard_ball":
			done = CopperBreech.impact(self, s, prev, wagon_t)
		elif s.foe:
			for h: GameState.Hero in st.heroes.values():
				if not h.alive:
					continue
				var c: Vector3 = h.pos + Vector3(0, 1.0, 0)
				if _seg_t(prev, s.pos, c) >= block_t:
					continue
				if _seg_dist(prev, s.pos, c) < 0.85:
					_note_torch_hit(h.pos)
					_damage_hero(h, _guarded_damage(h.pos, s))
					done = true
					break
			if not done and not st.soldiers.is_empty():
				for u: GameState.Soldier in st.soldiers.values():
					if not u.alive or u.hidden:
						continue
					# Стрела с air достаёт грифона в небе. Камень и навес — только когда он снизился.
					if _griffin_high(u) and not Defs.shot_air(s.kind):
						continue
					var chest := u.pos + Vector3(0, 1.0, 0)
					if _seg_t(prev, s.pos, chest) >= block_t:
						continue
					if _seg_dist(prev, s.pos, chest) < 0.85:
						_note_torch_hit(u.pos)
						_damage_soldier(u, _guarded_damage(u.pos, s))
						if u.alive and s.owner >= 0 and s.dmg > 0.0:
							_request_fire(u, s.owner)
						done = true
						break
		else:
			for e: GameState.Enemy in st.enemies.values():
				if not e.alive or s.hit.has(e.id):
					continue
				if st.shot_hits_enemy(s, prev, e, wagon_t):
					s.hit[e.id] = true
					var watch := s.kind == "bolt" and s.launch >= 0 and st.structs[s.launch].kind == "watchtower"
					var before := e.hp
					_garrison_hit(e, s.dmg, s.kind, s.soldier_id, s.owner, "foe", watch)
					if hero_shot and s.trial != "" and e.hp < before:
						HeroRelics.arrow_hit(self, st.heroes[s.owner], s)
					if s.enchant != "":
						HeroMagic.hit(self, s.owner, s.enchant, e)
					s.pierce -= 1
					if s.pierce <= 0:
						done = true
						break
		if hero_shot and s.enchant == "fire" and not done:
			BroodWeb.bolt(self, prev, s.pos, minf(block_t, wagon_t), s.owner)
		if not done and wagon_t < block_t:
			PowderWagon.burst(self, s.owner)
			done = true
		if not done and block_t <= 1.0:
			s.pos = prev.lerp(s.pos, block_t)
			if hero_shot and s.target_struct >= 0:
				# У веера один список попаданий, ключи строений не пересекаются с id врагов.
				var key := -1 - s.target_struct
				if not s.hit.has(key):
					s.hit[key] = true
					_damage_struct(st.structs[s.target_struct], s.dmg, s.pos, s.kind, s.owner)
			_fx("stick", s.pos, s.kind)
			done = true
		if not done and (s.t >= s.dur or s.pos.y < st.ground(s.pos.x, s.pos.z) - 0.1):
			_fx("stick", s.pos, s.kind)
			done = true
		if done:
			st.shots.erase(s.id)


## Срок ставит заново тот, кто зажёг. Скорость горения — его, пока огонь не сбит и не погас.
## Событие — когда огонь погас, строение пало, просело за 40% или ушло больше 4% прочности.
func _ignite(s: GameState.Struct, burn: Dictionary, rank: int = 0) -> void:
	if st.clay_protects(s):
		return
	s.burn = float(burn["time"])
	_burn_rate[s.id] = float(burn["dps"]) * (1.0 + rank * Defs.RANK_DAMAGE / 100.0)


func _tick_burn(dt: float) -> void:
	var spec: Dictionary = Defs.ENEMIES["fire_archer"]["burn"]
	var base := float(spec["dps"])
	for s: GameState.Struct in st.structs:
		if s.burn <= 0.0:
			if _burn_rate.has(s.id):
				_burn_rate.erase(s.id)
			continue
		if not s.alive() or (s.kind != "farm" and not _wood_target(s)):
			s.burn = 0.0
			_burn_rate.erase(s.id)
			_struct_changed(s)
			continue
		var dps := base
		if _burn_rate.has(s.id):
			dps = float(_burn_rate[s.id])
		var step := minf(dt, s.burn)
		s.burn -= step
		var hp := s.hp
		var before := hp / s.max_hp
		s.hp = maxf(hp - dps * step, 0.0)
		var after := s.hp / s.max_hp
		if s.hp <= 0.0:
			s.burn = 0.0
			_burn_rate.erase(s.id)
			if s.kind != "farm":
				_dirty = true
			_struct_changed(s)
			_fx("collapse", s.pos, s.id)
		if s.kind == "sanctuary":
			_stone_hit(hp, "burn")
		if s.hp <= 0.0:
			continue
		var crossed := before >= 0.4 and after < 0.4
		if crossed and s.kind != "farm":
			_dirty = true
		var moved := absf(s.hp - float(_sent_hp.get(s.id, -999.0))) > s.max_hp * 0.04
		if s.burn <= 0.0 or moved or crossed:
			_struct_changed(s)


## Смола с жаровни. Не пожар: burn не трогаем, стену не жжём, своих не задеваем.
func _tick_pitch(dt: float) -> void:
	if not st.bow_upgraded():
		return
	for s: GameState.Struct in st.structs:
		if not st.pitch_ready(s):
			continue
		var left: float = float(_pitch_wait.get(s.id, 0.0)) - dt
		if left > 0.0:
			_pitch_wait[s.id] = left
			continue
		_pitch_wait[s.id] = Defs.PITCH_EVERY
		_pitch_splash(s)


func _pitch_splash(s: GameState.Struct) -> void:
	var mouth := _pitch_mouth(s)
	for e: GameState.Enemy in st.enemies.values():
		if not e.alive or e.camp >= 0 or e.lift > 2.5:
			continue
		if _xz(e.pos, mouth) > Defs.PITCH_REACH:
			continue
		_damage_enemy(e, Defs.PITCH_DMG, "pitch")


## Середина внешней кромки: стена толщиной 2 м, центр сегмента на линии стены.
func _pitch_mouth(s: GameState.Struct) -> Vector3:
	var p := s.pos + _outward(s.pos) * 1.0
	p.y = st.ground(p.x, p.z)
	return p


func _seg_dist(a: Vector3, b: Vector3, p: Vector3) -> float:
	return st.seg_dist(a, b, p)


func _seg_flat(a: Vector3, b: Vector3, p: Vector3) -> float:
	return st.seg_flat(a, b, p)


func _seg_t(a: Vector3, b: Vector3, p: Vector3) -> float:
	return st.seg_t(a, b, p)


func _shot_line(a: Vector3, b: Vector3, launch: int, shot: GameState.Shot = null) -> float:
	return st.shot_line(a, b, launch, shot)



func _shot_top(s: GameState.Struct) -> float:
	return st.shot_top(s)


## Попадание зажигает заново на полный срок. Камень и мост сюда не доходят: выстрел по ним не выпускается.
func _land_fire(s: GameState.Shot) -> void:
	if s.target_struct >= 0:
		var b := st.structs[s.target_struct]
		if not _wood_target(b):
			return
		var spec: Dictionary = Defs.ENEMIES["fire_archer"]["burn"]
		_ignite(b, spec, s.burn_rank)
		_damage_struct(b, s.struct_dmg, s.to, "", -1, s.kind)
		return
	for h: GameState.Hero in st.heroes.values():
		if h.alive and _xz(h.pos, s.to) <= 1.15:
			_note_torch_hit(h.pos)
			_damage_hero(h, _guarded_damage(h.pos, s))
	if st.soldiers.is_empty():
		return
	for u: GameState.Soldier in st.soldiers.values():
		if u.alive and not u.hidden and not _griffin_high(u) and _xz(u.pos, s.to) <= 1.15:
			_note_torch_hit(u.pos)
			_damage_soldier(u, _guarded_damage(u.pos, s))


## Падение сгустка. Герой у орудия и человек на башне тоже: высоту не спрашиваем.
## Строение под точкой падения не задевает.
func _land_blob(s: GameState.Shot) -> void:
	for h: GameState.Hero in st.heroes.values():
		if h.alive and _xz(h.pos, s.to) <= 1.15:
			_note_torch_hit(h.pos)
			_damage_hero(h, _guarded_damage(h.pos, s), "", "magic")
	if st.soldiers.is_empty():
		return
	for u: GameState.Soldier in st.soldiers.values():
		if u.alive and not u.hidden and _xz(u.pos, s.to) <= 1.15:
			_note_torch_hit(u.pos)
			_damage_soldier(u, _guarded_damage(u.pos, s), "", "magic")


## Множитель урона взрыва: в центре единица, к краю радиуса спадает на SPLASH_FALLOFF.
func _splash_mul(dist: float, radius: float) -> float:
	return 1.0 - Defs.SPLASH_FALLOFF * dist / radius


## Крепость и мосты подписываем только после попадания своей катапульты.
## Дом лагеря тоже может потерять прочность, но к своим он не относится.
func _boulder_struct_hit(s: GameState.Struct, before: float) -> bool:
	if s.camp >= 0 or s.hp >= before:
		return false
	var pos := s.pos + Vector3.UP * _shot_top(s)
	_float_hurt(_num_key("s", s.id), before - s.hp, pos, "ours", not s.alive(), Defs.STRUCT[s.kind].name)
	return true


## Свои люди в радиусе взрыва. Герой у орудия не получает урон, как и от вражеского валуна.
## Солдаты и работяги добавляются в этот же проход.
func _splash_own_people(at: Vector3, radius: float, dmg: float) -> bool:
	var hit := false
	for h: GameState.Hero in st.heroes.values():
		var dist := st.boulder_hero_gap(at, h, radius)
		if dist < 0.0:
			continue
		var before := h.hp
		_damage_hero(h, dmg * _splash_mul(dist, radius), "", "ours", "Следопытка" if h.look == "hero_red" else "Рыцарь")
		if h.hp < before:
			hit = true
	for u: GameState.Soldier in st.soldiers.values():
		var gap := st.boulder_soldier_gap(at, u, radius)
		if gap < 0.0:
			continue
		var was := u.hp
		var title: String = "Возчик" if u.kind == "worker" and u.depot_id >= 0 else Defs.SOLDIERS[u.kind].name
		_damage_soldier(u, dmg * _splash_mul(gap, radius), "", "ours", title)
		if u.hp < was:
			hit = true
	return hit


## Огненный шар бьёт только врагов в радиусе. Свои, стены и камень души не задевает:
## маг стоит во дворе и кидает через стену, взрыв не должен разменять своих.
func _land_fireball(s: GameState.Shot) -> void:
	BroodWeb.burst(self, s.to, s.radius)
	var at := s.to
	for e in st.enemies.values():
		var foe: GameState.Enemy = e
		if not foe.alive or not _shot_hits(foe, s.kind):
			continue
		var dist := _xz(foe.pos, at)
		if dist > s.radius:
			continue
		_garrison_hit(foe, s.dmg * _splash_mul(dist, s.radius), "fireball", s.soldier_id, -1, "magic")
	_fx("boom", at, 1.1)


func _land(s: GameState.Shot) -> void:
	if s.kind == "fire_arrow":
		_land_fire(s)
		return
	if s.kind == "blob":
		_land_blob(s)
		return
	if s.kind == "arrow":
		_land_archer(s)
		return
	if s.kind == "fireball":
		_land_fireball(s)
		return
	if s.kind == "frost":
		_fx("frost_hit", s.to, 0.9)
		return
	var at := s.to
	var on_struct := st.struct_at(WorldMap.cell_of(at.x, at.z)) != null
	if s.foe:
		_blast(at, s.radius, s.dmg, s.struct_dmg, s.target_struct, bool(s.hit.get("up", false)), s)
		_fx("boom", at, 0.8)
		if not on_struct and not st.inside_walls(at):
			_emit(["crater", at.x, at.z, 1.7, 0.45])
		return
	if st.heroes.has(s.owner) and st.powder.get("status") == "supply" and _xz(at, st.powder.pos) <= s.radius + Defs.POWDER_BODY:
		PowderWagon.burst(self, s.owner)
	for e: GameState.Enemy in st.enemies.values():
		if not e.alive or not _shot_hits(e, s.kind):
			continue
		var dist := _xz(e.pos, at)
		var r := s.radius + float(Defs.ENEMIES[e.kind]["r"])
		if dist <= r:
			_garrison_hit(e, s.dmg * _splash_mul(dist, r), "boulder", s.soldier_id, s.owner)
	var own := false
	var hp_before := 0.0
	for piece: GameState.Struct in st.structs:
		# Мост — прежним правилом ниже: полный урон и больший радиус.
		if piece.kind == "bridge":
			continue
		var gap := st.boulder_struct_gap(at, piece, s.radius)
		if gap < 0.0:
			continue
		hp_before = piece.hp
		_damage_struct(piece, s.dmg * _splash_mul(gap, s.radius), piece.pos + Vector3(0, 1.2, 0), "", s.owner)
		if _boulder_struct_hit(piece, hp_before):
			own = true
	for b: GameState.Struct in st.structs:
		if b.kind == "bridge" and st.boulder_struct_gap(at, b, s.radius) >= 0.0:
			hp_before = b.hp
			_damage_struct(b, s.dmg, b.pos + Vector3(0, 0.8, 0))
			if _boulder_struct_hit(b, hp_before):
				own = true
	if _splash_own_people(at, s.radius, s.dmg):
		own = true
	for n in st.nodes:
		if n.kind == "tree" and n.left > 0 and _xz(n.pos, at) <= s.radius * 0.8:
			_emit(["node", n.id, 0])
			_fx("chop", n.pos, n.id, 0)
	if own and s.owner >= 0:
		_say(s.owner, "Валун задел своих")
	_fx("boom", at, 1.6, s.id if s.owner >= 0 else null)
	if not on_struct and not st.inside_walls(at) and map.cells[WorldMap.cell_of(at.x, at.z)] == WorldMap.OPEN:
		_emit(["crater", at.x, at.z, 2.7, 0.85])


# ---------- свои солдаты ----------

## Казарма готовит сама. Склад пуст, предел или руины — таймер не растёт.
## Командир шагает раньше мечников: те держатся за его новым местом.
func _tick_soldiers(dt: float) -> void:
	_tick_barracks(dt)
	_bows_ready = 0
	_bow_targets.clear()
	if st.soldiers.is_empty():
		_update_bow_status()
		return
	var mend := st.phase == "day" and st.has_building("infirmary")
	_prepare_bands()
	var gone: Array[int] = []
	var lead: Array[GameState.Soldier] = []
	var rest: Array[GameState.Soldier] = []
	for u: GameState.Soldier in st.soldiers.values():
		if u.volley != "":
			u.volley_left -= dt
			if u.volley_left <= 0.0 or not u.alive or u.hidden or u.crew >= 0:
				HeroMagic.release(self, u)
		if not u.alive:
			if u.died < 0.0:
				u.died = st.time
			if st.time - u.died > Defs.CORPSE_TIME:
				gone.append(u.id)
			continue
		# Заодно замечаем вернувшихся. Повторно ищем ближайшего только при наличии
		# и пустого поста, и подходящего бойца, в том числе после гибели расчёта.
		if _first_bow_post != null and u.kind == "archer" and _can_serve(u):
			_fill_bow_posts()
		if u.slow > 0.0:
			u.slow = maxf(u.slow - dt, 0.0)
		if mend and _on_yard(u):
			var before := u.hp
			u.hp = minf(u.hp + Defs.SORTIE_HEAL * dt, u.max_hp)
			_float_heal(_num_key("u", u.id), u.hp - before, u.pos + Vector3(0, 1.1, 0))
		var band: Band = _bands.get(u.squad) as Band
		if band != null and band.leader == u:
			lead.append(u)
		else:
			rest.append(u)
	lead.append_array(rest)
	_decks_this_step.clear()
	for u in lead:
		if u.kind == "worker":
			_move_worker(u, dt)
		elif u.kind == "griffin":
			_move_griffin(u, dt)
		else:
			_move_soldier(u, dt)
	_update_bow_status()
	_decks_this_step.clear()
	for id in gone:
		_yard_paths.erase(id)
		_wpath.erase(id)
		_griffin.erase(id)
		st.soldiers.erase(id)


## Список казарм собирается один раз: ночной тик без них не перебирает все стены.
func _tick_barracks(dt: float) -> void:
	if not _yards_ready:
		_yards_ready = true
		for s: GameState.Struct in st.structs:
			if Defs.STRUCT[s.kind].has("train"):
				_yards.append(s)
	for s: GameState.Struct in _yards:
		if s.kind == "hut":
			DepotHaul.train(self, s, dt)
		# Кого готовить и можно ли копить — одно правило с кругом на земле.
		var show: Dictionary = st.train_ring(s)
		if show.is_empty() or String(show.get("short", "")) != "":
			continue
		var info: Dictionary = Defs.STRUCT[s.kind]
		s.train += dt
		if s.train < float(info["every"]):
			continue
		var kind := String(show["kind"])
		var cost: Dictionary = show["cost"]
		if not _spend(cost):
			continue
		s.train = 0.0
		_spawn_soldier(s, kind)


func _spawn_soldier(s: GameState.Struct, kind: String) -> GameState.Soldier:
	var u := GameState.Soldier.new()
	u.id = _next_id
	_next_id += 1
	u.kind = kind
	var plan := st.recruit_plan(s)
	u.squad = int(plan.get("squad", 0))
	u.home = s.id
	u.slot_i = _free_slot(s, kind, u.squad)
	u.slot = _stand_at(s, u.slot_i, u.squad)
	# Доктор живёт у лазарета, а стоит и ходит с отрядом мечников.
	if kind == "doctor":
		var yard := st.sword_barracks()
		if yard != null and u.slot_i >= Defs.DOCTORS_PER_SQUAD:
			u.slot = _extra_stand(st.muster_point(yard, u.squad))
		else:
			u.slot = _doctor_pad(u)
	u.pos = u.slot
	if kind == "griffin":
		u.pos = Vector3(s.pos.x, s.pos.y, s.pos.z)
		u.slot = u.pos
	u.max_hp = st.soldier_max_hp(u)
	u.hp = u.max_hp
	var forward := GameState.struct_forward(s)
	u.yaw = atan2(-forward.x, -forward.z)
	# Казармы шагают раньше солдат. Если на этом тике уже есть свободный
	# ветеран, отдаём пост ему, а новичок пополнит строй на общих основаниях.
	if kind == "archer" and _first_bow_post != null:
		_prepare_bands()
		_fill_bow_posts()
	st.soldiers[u.id] = u
	if kind == "archer" or kind == "mage":
		var tower := _waiting_post_for(kind)
		if tower != null:
			_bind_crew(tower, u)
	return u


func _free_slot(s: GameState.Struct, kind: String, squad: int) -> int:
	var used := {}
	for u: GameState.Soldier in st.soldiers.values():
		# Стрелки меняют отряд в бою, но возвращаются на одну площадку.
		if u.alive and u.home == s.id and (u.squad == squad or kind in ["archer", "longbow", "mage", "musketeer"]):
			used[u.slot_i] = true
	var info: Dictionary = Defs.STRUCT[s.kind]
	var roster: Array = info["train"]
	# Первый вид ведёт отряд и стоит на месте 0. Казарма из одного вида командира не имеет:
	# иначе все лучники сели бы в одну точку.
	if roster.size() >= 2 and kind == String(roster[0]):
		return 0
	var index := 1 if roster.size() >= 2 else 0
	while used.has(index):
		index += 1
	return index


## Сверх штатной шеренги ищем свободное место во дворе около своей площадки.
## Смотрим на закреплённые места: ушедший на пост лучник может вернуться.
func _extra_stand(anchor: Vector3) -> Vector3:
	# Первый ряд остаётся свободен для командира, даже если его готовят позже.
	for ring in range(2, 9):
		for z in range(-ring, ring + 1):
			for x in range(-ring, ring + 1):
				if maxi(absi(x), absi(z)) != ring:
					continue
				var p := anchor + Vector3(x, 0.0, z) * Defs.SORTIE_ROW_GAP
				if not _inside_stand(p.x, p.z):
					continue
				var free := true
				for mate: GameState.Soldier in st.soldiers.values():
					if mate.alive and _xz(p, mate.slot) < 1.0:
						free = false
						break
				if free:
					p.y = st.ground(p.x, p.z)
					return p
	return anchor


func _stand_at(s: GameState.Struct, index: int, squad: int = 0) -> Vector3:
	var slots := st.squad_cap(s) if s.kind == "barracks_sword" else st.train_cap(s)
	if index >= slots and s.kind != "infirmary":
		return _extra_stand(st.muster_point(s, squad))
	var p := st.formation_slot(s, index, squad)
	if _inside_stand(p.x, p.z):
		return p
	for ring in range(1, 8):
		var r := ring * 0.45
		for k in 8:
			var a := TAU * float(k) / 8.0
			var x := p.x + cos(a) * r
			var z := p.z + sin(a) * r
			if _inside_stand(x, z):
				return Vector3(x, st.ground(x, z), z)
	return _extra_stand(s.pos)


# ---------- работяги ----------

## Добыча и починка. Залежь выбирается один раз на выход, не на каждый тик.
func _move_worker(u: GameState.Soldier, dt: float) -> void:
	u.working = false
	u.cd = maxf(u.cd - dt, 0.0)
	_unstick(u)
	var home := st.structs[u.home]
	if u.depot_id >= 0:
		DepotHaul.drive(self, u, home, dt)
		return
	if u.hidden:
		if not home.alive():
			_worker_expose(u, home)
		elif st.is_night():
			# Без угрозы и с непотушенным слотом — выходим зажечь; иначе сидим до рассвета.
			if _castle_torch_threat() or _worker_torch_slot(u) < 0:
				u.moving = false
				return
			u.hidden = false
			u.job = ""
			u.node_id = -1
			u.fix_id = -1
			u.bag_id = -1
			var out := _hut_door_for(home, u)
			if st.hero_fits(out.x, out.z):
				u.pos = out
		else:
			u.hidden = false
			u.job = ""
			var door := _hut_door_for(home, u)
			if st.hero_fits(door.x, door.z):
				u.pos = door
	# Ночь и работа важнее драки: ответ только если враг уже рядом, и то на месте.
	if _worker_knife(u, dt):
		return
	if u.carry_n > 0 and st.inside_walls(u.pos):
		_worker_deposit(u)
		if u.job == "haul":
			u.job = ""
	if st.is_night():
		if _castle_torch_threat():
			_worker_flee(u, home, dt)
			return
		if u.job == "torch":
			_worker_do_torch(u, dt)
			return
		var slot := _worker_torch_slot(u)
		if slot >= 0:
			_torch_jobs.erase(slot)
			u.job = "torch"
			u.node_id = slot
			u.fix_acc = 0.0
			_worker_do_torch(u, dt)
			return
		# Все факелы горят — в хижину до утра, как раньше прятались сразу.
		_worker_flee(u, home, dt)
		return
	if u.job == "home":
		u.job = ""
	# Ночной факел не переживает рассвет: иначе дневные ветки его не берут и работяга стоит.
	if u.job == "torch":
		u.job = ""
		u.node_id = -1
		u.fix_acc = 0.0
	if u.job == "haul":
		if u.carry_n <= 0:
			u.job = ""
		else:
			if not DepotHaul.drop(self, u, dt):
				_worker_travel(u, _hut_door(home), dt)
			return
	if u.job == "fix":
		if not _worker_keep_fix(u):
			u.job = ""
			u.fix_id = -1
		else:
			_worker_do_fix(u, dt)
			return
	if u.job == "fill":
		if not _worker_keep_fill(u):
			u.job = ""
		else:
			_worker_do_fill(u, dt)
			return
	if u.job == "crystal":
		_worker_do_crystal(u, dt)
		return
	if u.job == "go" or u.job == "chop":
		_worker_do_node(u, dt)
		if u.job == "go" or u.job == "chop" or u.job == "haul":
			return
	if u.job == "wait" and st.time < u.task_at + 2.0:
		_worker_travel(u, _hut_door_for(home, u), dt)
		return
	if u.job == "" or u.job == "wait":
		_worker_assign(u)
	if u.job == "" or u.job == "wait":
		_worker_travel(u, _hut_door_for(home, u), dt)


## Отпор ножом. false — врага рядом нет, работяга продолжает дело и никуда за ним не идёт.
## Замах доигрывается на месте: шаг к врагу отсюда не начинается.
func _worker_knife(u: GameState.Soldier, dt: float) -> bool:
	if not st.knives() or not u.alive or u.hidden:
		return false
	if u.attack_t >= 0.0:
		_worker_knife_step(u, dt)
		return true
	var foe := _worker_knife_foe(u)
	if foe == null:
		return false
	u.moving = false
	u.working = false
	_face_soldier(u, foe.pos, dt)
	if u.cd > 0.0:
		return true
	u.attack_t = 0.0
	u.hit_done = false
	u.act_seq += 1
	u.target = foe.id
	return true


func _worker_knife_step(u: GameState.Soldier, dt: float) -> void:
	u.moving = false
	u.working = false
	u.attack_t += dt
	var foe := _worker_knife_foe(u)
	if foe != null:
		_face_soldier(u, foe.pos, dt)
	if not u.hit_done and u.attack_t >= Defs.KNIFE_ALEN * Defs.KNIFE_HIT:
		u.hit_done = true
		if foe != null:
			# how «knife»: урон прежний, а звук не меча. В счётчик меча этот удар не входит.
			_damage_enemy(foe, Defs.KNIFE_DMG, "knife")
	if u.attack_t >= Defs.KNIFE_ALEN:
		u.attack_t = -1.0
		u.cd = Defs.KNIFE_CD


## Ближний враг в досягаемости ножа или тот, кто только что ударил и всё ещё в упор.
## Летун выше меча не цель: нож по воздуху не достаёт.
func _worker_knife_foe(u: GameState.Soldier) -> GameState.Enemy:
	var best: GameState.Enemy = null
	var best_d := 1.0e9
	var body := float(Defs.SOLDIERS["worker"]["r"])
	for o in st.enemies.values():
		var e: GameState.Enemy = o
		if not e.alive or e.lift > Defs.SWORD_LIFT:
			continue
		var spec: Dictionary = Defs.ENEMIES[e.kind]
		var dist := _xz(u.pos, e.pos)
		var reach := Defs.KNIFE_REACH + float(spec["r"])
		var struck := u.target == e.id and dist <= float(spec["reach"]) + body
		if dist > reach and not struck:
			continue
		if dist < best_d:
			best_d = dist
			best = e
	return best


func _worker_flee(u: GameState.Soldier, home: GameState.Struct, dt: float) -> void:
	u.node_id = -1
	u.fix_id = -1
	u.bag_id = -1
	u.fix_acc = 0.0
	u.working = false
	u.job = "home"
	if not home.alive():
		u.moving = false
		return
	var door := _hut_door_for(home, u)
	if _xz(u.pos, home.pos) <= Defs.WORKER_HIDE or _xz(u.pos, door) <= 1.15:
		u.hidden = true
		u.moving = false
		return
	_worker_travel(u, door, dt)


## Удар врага по человеку внутри стен — с этого момента факелы бросают.
func _note_torch_hit(p: Vector3) -> void:
	if st.inside_walls(p):
		_torch_hit = true


## Прорыв: враг штурма во дворе или ударил кого-то внутри стен. Снаружи у створа — не угроза.
func _castle_torch_threat() -> bool:
	if _torch_hit:
		return true
	for e: GameState.Enemy in st.enemies.values():
		if not e.alive or e.camp >= 0:
			continue
		if st.inside_walls(e.pos):
			return true
	return false


## За одну остановку загораются чаша и целые держатели её участка.
## У восстановленной опоры нет огня до нового подхода работяги.
func _light_torch_section(slot: int) -> void:
	var lit := st.torch_lit.duplicate()
	lit[slot] = 1
	for i in range(Defs.CASTLE_TORCHES.size(), lit.size()):
		if st.torch_mounts[i].slot == slot and st.torch_slot_open(i):
			lit[i] = 1
	_emit(["torches", lit])


func _douse_castle_torches() -> void:
	if not st.any_torch_lit():
		return
	st.torch_lit.fill(0)
	_emit(["torches", st.torch_lit.duplicate()])


func _sync_castle_torches() -> void:
	if not st.is_night():
		_torch_hit = false
		_douse_castle_torches()
		return
	if _castle_torch_threat():
		_douse_castle_torches()
		return
	# Обрушение, воронка и потеря северных ворот гасят только затронутые огни.
	for i in st.torch_lit.size():
		if st.torch_lit[i] != 0 and not st.torch_slot_open(i):
			_emit(["torch", i, false])


## Один список на всех за тик, включая вернувшихся в хижину. Место занято,
## пока живой работяга идёт к нему, даже если на участке несколько держателей.
func _worker_torch_slot(u: GameState.Soldier) -> int:
	if _torch_jobs_at != st.time:
		_torch_jobs_at = st.time
		_torch_jobs.clear()
		for i in st.torch_lit.size():
			if st.torch_lit[i] != 0 or not st.torch_slot_open(i):
				continue
			var mount := st.torch_mounts[i]
			var slot := i if mount == null else mount.slot
			if not _torch_jobs.has(slot) and (mount == null or st.torch_slot_open(slot)):
				_torch_jobs.append(slot)
		for o: GameState.Soldier in st.soldiers.values():
			if o.alive and o.kind == "worker" and o.job == "torch":
				_torch_jobs.erase(o.node_id)
	var best := -1
	var best_d := 1.0e9
	var path := _wpath.get(u.id) as WPath
	for i in _torch_jobs:
		if path != null and path.torch_blocked.get(i, -1) == _pass_gen:
			continue
		var d := _xz(u.pos, st.torch_pos(i))
		if d < best_d:
			best_d = d
			best = i
	return best


func _worker_do_torch(u: GameState.Soldier, dt: float) -> void:
	var slot := u.node_id
	if slot < 0 or slot >= Defs.CASTLE_TORCHES.size() or not st.torch_slot_open(slot):
		u.job = ""
		u.node_id = -1
		u.fix_acc = 0.0
		u.working = false
		return
	var at := st.torch_pos(slot)
	if _xz(u.pos, at) > Defs.CASTLE_TORCH_REACH:
		u.working = false
		u.fix_acc = 0.0
		_worker_travel(u, at, dt)
		return
	u.moving = false
	u.working = true
	_face_soldier(u, at, dt)
	u.fix_acc += dt
	if u.fix_acc < Defs.CASTLE_TORCH_LIGHT_TIME:
		return
	u.fix_acc = 0.0
	u.working = false
	u.job = ""
	u.node_id = -1
	u.act_seq += 1
	_light_torch_section(slot)


func _worker_expose(u: GameState.Soldier, home: GameState.Struct) -> void:
	u.hidden = false
	u.job = ""
	u.node_id = -1
	u.fix_id = -1
	u.bag_id = -1
	u.working = false
	var p := _open_near(home.pos)
	u.pos = p


func _worker_deposit(u: GameState.Soldier) -> void:
	if u.carry_n <= 0 or u.carry_res == "":
		return
	var stock: Dictionary = st.stock.duplicate()
	stock[u.carry_res] = int(stock.get(u.carry_res, 0)) + u.carry_n
	u.carry_n = 0
	u.carry_res = ""
	u.drop_id = -1
	_emit(["stock", stock])
	_fx("deposit", u.pos)


func _worker_assign(u: GameState.Soldier) -> void:
	# Прямой приказ героя важнее починки и добычи.
	if _worker_fill(u):
		return
	var target := _worker_fix_target()
	if target != null and _worker_fixing() < _worker_fix_cap():
		u.job = "fix"
		u.fix_id = target.id
		u.node_id = -1
		u.aim_pos = _struct_stand(target)
		return
	if _worker_crystal(u):
		return
	_worker_claim(u)


## Свободный работяга берёт ближайшую россыпь в пределах CRYSTAL_HAUL от двери.
## Обход не занимает единственный тяжёлый пересчёт тика: иначе далёкая россыпь остановила бы добычу.
func _worker_crystal(u: GameState.Soldier) -> bool:
	if st.bags.is_empty():
		return false
	var home := st.structs[u.home]
	var pending := false
	for id in st.bags:
		var bag: GameState.Bag = st.bags[id]
		if bag.kind != "crystal" or int(bag.carry.get("crystal", 0)) <= 0:
			continue
		if _crystal_taken(int(bag.id), u) or _worker_camp_at(bag.pos):
			continue
		pending = true
		break
	if not pending:
		return false
	var reach := _crystal_reach(home)
	var best: GameState.Bag = null
	var best_d := INF
	for id in st.bags:
		var bag: GameState.Bag = st.bags[id]
		if bag.kind != "crystal" or int(bag.carry.get("crystal", 0)) <= 0:
			continue
		if _crystal_taken(int(bag.id), u) or _worker_camp_at(bag.pos):
			continue
		var cell := WorldMap.cell_of(bag.pos.x, bag.pos.z)
		if not _friend_open_cell(cell):
			cell = _friend_goal_cell(bag.pos)
		if cell < 0 or cell >= reach.size() or int(reach[cell]) >= INF:
			continue
		var steps := int(reach[cell])
		if float(steps) * Defs.CELL > Defs.CRYSTAL_HAUL:
			continue
		if steps < best_d:
			best_d = steps
			best = bag
	if best == null:
		return false
	u.job = "crystal"
	u.bag_id = best.id
	u.node_id = -1
	u.fix_id = -1
	u.aim_pos = best.pos
	return true


func _crystal_taken(bag_id: int, u: GameState.Soldier) -> bool:
	for o in st.soldiers.values():
		var other: GameState.Soldier = o
		if other == u or not other.alive or other.kind != "worker":
			continue
		if other.job == "crystal" and other.bag_id == bag_id:
			return true
	return false


func _crystal_reach(home: GameState.Struct) -> PackedInt32Array:
	if _crystal_field_at == st.time and _crystal_field_home == home.id:
		return _crystal_field
	var door := _hut_door(home)
	var origin := WorldMap.cell_of(door.x, door.z)
	if not _friend_open_cell(origin):
		origin = _friend_goal_cell(door)
	# Дальше CRYSTAL_HAUL мешок всё равно не берут: всю карту не обходим.
	var span := int(Defs.CRYSTAL_HAUL / Defs.CELL)
	_crystal_field = _dial_friend(origin, PackedInt32Array(), PackedByteArray(), span)
	_crystal_field_at = st.time
	_crystal_field_home = home.id
	return _crystal_field


## Подбор — тот же радиус, что у мешка героя. Остаток остаётся лежать, ноша идёт на склад.
func _worker_do_crystal(u: GameState.Soldier, dt: float) -> void:
	var bag: GameState.Bag = st.bags.get(u.bag_id)
	if bag == null or bag.kind != "crystal" or int(bag.carry.get("crystal", 0)) <= 0:
		u.job = ""
		u.bag_id = -1
		return
	if _xz(u.pos, bag.pos) > 1.8:
		_worker_travel(u, bag.pos, dt)
		return
	var have := int(bag.carry.get("crystal", 0))
	var take := mini(have, Defs.WORKER_CARRY - u.carry_n)
	if take <= 0:
		u.job = ""
		u.bag_id = -1
		return
	u.carry_n += take
	u.carry_res = "crystal"
	if have - take > 0:
		_emit(["bag", bag.id, bag.pos, {"crystal": have - take}, "crystal"])
	else:
		_emit(["bag", bag.id, null, null])
	u.bag_id = -1
	u.job = "haul"


func _worker_fix_cap() -> int:
	var n := 0
	for o in st.soldiers.values():
		var u: GameState.Soldier = o
		if u.alive and u.kind == "worker" and u.depot_id < 0 and not u.hidden:
			n += 1
	return (n + 1) / 2


func _worker_fixing() -> int:
	var n := 0
	for o in st.soldiers.values():
		var u: GameState.Soldier = o
		if u.alive and u.kind == "worker" and (u.job == "fix" or u.job == "fill"):
			n += 1
	return n


func _worker_fix_target() -> GameState.Struct:
	var best: GameState.Struct = null
	var best_key := -1.0
	for s in st.structs:
		if not _worker_fixable(s):
			continue
		var key := (2.0 if s.hp <= 0.0 else 0.0) + (1.0 - s.hp / s.max_hp)
		if key > best_key:
			best_key = key
			best = s
	return best


func _worker_fixable(s: GameState.Struct) -> bool:
	if s.kind != "wall" and s.kind != "cwall" and s.kind != "gate" and s.kind != "cdoor" and s.kind != "rwall" and s.kind != "rgate":
		return false
	if not s.built or not s.breakable() or s.hp >= s.max_hp:
		return false
	var res := String(Defs.STRUCT[s.kind].get("repair", ""))
	if res == "":
		return false
	return int(st.stock.get(res, 0)) >= 1


func _worker_keep_fix(u: GameState.Soldier) -> bool:
	if u.fix_id < 0 or u.fix_id >= st.structs.size():
		return false
	return _worker_fixable(st.structs[u.fix_id])


func _worker_do_fix(u: GameState.Soldier, dt: float) -> void:
	var s := st.structs[u.fix_id]
	if _xz(u.pos, s.pos) <= Defs.REACH and st.hero_fits(u.pos.x, u.pos.z):
		_worker_mend(u, s, dt)
		return
	if u.aim_pos == Vector3.ZERO or not st.hero_fits(u.aim_pos.x, u.aim_pos.z):
		u.aim_pos = _struct_stand(s)
	_worker_travel(u, u.aim_pos, dt)


## То же списание, что у героя, но прочность растёт вдвое медленнее.
func _worker_mend(u: GameState.Soldier, s: GameState.Struct, dt: float) -> void:
	var res := String(Defs.STRUCT[s.kind]["repair"])
	var amount := minf(_repair_rate(s) * Defs.WORKER_REPAIR_MUL * dt, s.max_hp - s.hp)
	u.fix_acc += amount / Defs.REPAIR_PER_RES
	if u.fix_acc >= 1.0:
		if int(st.stock.get(res, 0)) < 1:
			u.fix_acc = 1.0
			u.job = ""
			u.fix_id = -1
			return
		u.fix_acc -= 1.0
		var stock: Dictionary = st.stock.duplicate()
		stock[res] = int(stock[res]) - 1
		_emit(["stock", stock])
	var was_down := s.hp <= 0.0
	_mend_hp(s, amount)
	u.working = true
	u.moving = false
	_face_soldier(u, s.pos, dt)
	var doused := s.burn > 0.0
	if doused:
		s.burn = 0.0
	if was_down:
		_dirty = true
		_eject()
		_unstick(u)
	if was_down or doused or s.hp >= s.max_hp or absf(s.hp - float(_sent_hp.get(s.id, -999.0))) > s.max_hp * 0.04:
		_struct_changed(s)
		_fx("repair", s.pos + Vector3(0, 1.5, 0), s.id)
	if s.hp >= s.max_hp:
		u.job = ""
		u.fix_id = -1


## Заказанная геройом воронка. Предел общий с чинильщиками: добыча не встаёт целиком.
func _worker_fill(u: GameState.Soldier) -> bool:
	if st.crater_orders.is_empty() or _worker_fixing() >= _worker_fix_cap():
		return false
	for o in st.crater_orders:
		var pos := Vector3(float(o[0]), 0.0, float(o[1]))
		if _fill_taken(pos, u):
			continue
		if st.map.dug_at(pos.x, pos.z) < Defs.CRATER_FILL_TO:
			continue
		u.job = "fill"
		u.aim_pos = pos
		u.node_id = -1
		u.fix_id = -1
		u.fix_acc = 0.0
		return true
	return false


func _fill_taken(pos: Vector3, u: GameState.Soldier) -> bool:
	for o in st.soldiers.values():
		var other: GameState.Soldier = o
		if other == u or not other.alive or other.kind != "worker":
			continue
		if other.job == "fill" and _xz(other.aim_pos, pos) < Defs.CRATER_FILL_R:
			return true
	return false


## Заказ ещё жив и воронка всё ещё глубокая.
func _worker_keep_fill(u: GameState.Soldier) -> bool:
	if not st.crater_order_near(u.aim_pos.x, u.aim_pos.z, 1.0):
		return false
	return st.map.dug_at(u.aim_pos.x, u.aim_pos.z) >= Defs.CRATER_FILL_TO


func _worker_do_fill(u: GameState.Soldier, dt: float) -> void:
	var target := u.aim_pos
	if _xz(u.pos, target) <= Defs.CRATER_DIG_REACH and st.hero_fits(u.pos.x, u.pos.z):
		_worker_shovel(u, target, dt)
		return
	# Сама воронка — преграда: встаём на ближайшей проходимой клетке рядом с ней.
	var cell := WorldMap.cell_of(target.x, target.z)
	if not _friend_open_cell(cell):
		cell = _friend_goal_cell(target)
	_worker_travel(u, WorldMap.cell_center(cell), dt)


## Черпак в секунду с лишним. Засыпали до проходимой глубины — заказ снят, работяга свободен.
func _worker_shovel(u: GameState.Soldier, target: Vector3, dt: float) -> void:
	u.working = true
	u.moving = false
	_face_soldier(u, target, dt)
	u.fix_acc += dt * (1.0 + st.workshop_bonus("fill"))
	if u.fix_acc < Defs.CRATER_SHOVEL_EVERY:
		return
	u.fix_acc -= Defs.CRATER_SHOVEL_EVERY
	_emit(["crater", target.x, target.z, Defs.CRATER_FILL_R, -Defs.CRATER_SHOVEL])
	_fx("shovel", Vector3(target.x, st.ground(target.x, target.z) + 0.5, target.z))
	if st.map.dug_at(target.x, target.z) < Defs.CRATER_FILL_TO:
		_emit(["crater_order", target.x, target.z, false])
		u.job = ""


func _worker_do_node(u: GameState.Soldier, dt: float) -> void:
	var pit_kind := _pit_of_node(u.node_id)
	if pit_kind != "":
		_worker_do_pit(u, pit_kind, dt)
		return
	var n: GameState.ResNode = null
	if u.node_id >= 0 and u.node_id < st.nodes.size():
		n = st.nodes[u.node_id]
	if n == null or n.left <= 0 or (n.kind == "iron" and not st.near_work_depot(n.pos)):
		u.node_id = -1
		u.job = "haul" if u.carry_n > 0 else ""
		if u.job == "haul":
			_worker_travel(u, _hut_door(st.structs[u.home]), dt)
		return
	if _xz(u.pos, n.pos) <= Defs.GATHER_REACH and st.hero_fits(u.pos.x, u.pos.z):
		_worker_chop(u, n, dt)
		return
	if u.aim_pos.y < -100.0 or u.aim_pos == Vector3.ZERO:
		u.aim_pos = _node_stand(n, u.pos, u)
	if u.aim_pos.y < -100.0:
		u.node_id = -1
		u.job = "haul" if u.carry_n > 0 else ""
		return
	_worker_travel(u, u.aim_pos, dt)


func _worker_chop(u: GameState.Soldier, n: GameState.ResNode, dt: float) -> void:
	u.moving = false
	u.working = true
	u.job = "chop"
	_face_soldier(u, n.pos, dt)
	if u.cd <= 0.0 and not n.needs_wood_room(Defs.WORKER_CARRY - u.carry_n):
		_worker_hit(u, n)
	if u.carry_n >= Defs.WORKER_CARRY or n.left <= 0 or n.needs_wood_room(Defs.WORKER_CARRY - u.carry_n):
		u.node_id = -1
		u.job = "haul" if u.carry_n > 0 else ""
		u.working = false


## Один удар — как меч героя по залежи: минус удар запаса и добыча из Defs.NODES.
func _worker_hit(u: GameState.Soldier, n: GameState.ResNode) -> void:
	var info: Dictionary = Defs.NODES[n.kind]
	var room := Defs.WORKER_CARRY - u.carry_n
	if room <= 0:
		return
	var res := String(info["res"])
	if u.carry_n > 0 and u.carry_res != "" and u.carry_res != res:
		return
	var gain := mini(n.hit_gain(), room)
	u.carry_res = res
	u.carry_n += gain
	u.cd = Defs.WORKER_STRIKE
	u.act_seq += 1
	_emit(["node", n.id, n.left - 1])
	_fx("chop", n.pos, n.id, gain)


## Ресурс выхода работяги по режиму хижины. Режим смотрим по имени, а не по номеру:
## «железо» встаёт в середину круга, когда построена шахта, и номера плывут.
func _worker_res(s: GameState.Struct, u: GameState.Soldier = null) -> String:
	var names := st.hut_mode_names()
	var label := String(names[s.mode if s.mode >= 0 and s.mode < names.size() else 0])
	match label:
		"камень":
			return "stone"
		"железо":
			return "iron"
		"камень и дерево":
			return "stone" if int(st.stock.get("stone", 0)) < int(st.stock.get("wood", 0)) else "wood"
		"все ресурсы":
			return _worker_res_all(s, u)
	return "wood"


## Режим «все ресурсы»: каждого на складе больше 50 — работяги делятся поровну,
## чего-то не хватает — делятся пропорционально нехватке до 50 каждого.
## Место отдаём ресурсу, чья доля среди уже занятых сильнее всего отстаёт от веса.
func _worker_res_all(s: GameState.Struct, u: GameState.Soldier) -> String:
	var kinds: Array = ["wood", "stone"]
	if st.built_pit("mine") != null or st.depot_has_ore():
		kinds.append("iron")
	var weights := {}
	var total := 0.0
	for res in kinds:
		var lack := maxf(50.0 - float(int(st.stock.get(res, 0))), 0.0)
		weights[res] = lack
		total += lack
	if total <= 0.0:
		for res in kinds:
			weights[res] = 1.0
	var busy := {}
	for res in kinds:
		busy[res] = 0
	for o in st.soldiers.values():
		var other: GameState.Soldier = o
		if other == u or not other.alive or other.kind != "worker" or other.home != s.id:
			continue
		var held := _worker_node_res(other)
		if held != "" and busy.has(held):
			busy[held] = int(busy[held]) + 1
	var best := String(kinds[0])
	var best_score := -1.0
	for res in kinds:
		var score := float(weights[res]) / float(int(busy[res]) + 1)
		if score > best_score:
			best_score = score
			best = String(res)
	return best


## Что работяга сейчас добывает по его цели. Пусто — идёт без цели или несёт домой.
func _worker_node_res(u: GameState.Soldier) -> String:
	if u.job != "go" and u.job != "chop":
		return ""
	if u.node_id == QUARRY_NODE:
		return "stone"
	if u.node_id == MINE_NODE:
		return "iron"
	if u.node_id >= 0 and u.node_id < st.nodes.size():
		var n: GameState.ResNode = st.nodes[u.node_id]
		if n.left > 0:
			var info: Dictionary = Defs.NODES[n.kind]
			return String(info["res"])
	return ""


func _worker_wants(n: GameState.ResNode, res: String) -> bool:
	if res == "iron":
		return n.kind == "iron" and st.near_work_depot(n.pos)
	var info: Dictionary = Defs.NODES[n.kind]
	if String(info["res"]) != res:
		return false
	if res == "wood":
		return n.kind == "tree" or n.kind == "tree_thin"
	return n.kind == "stone" or n.kind == "rock"


func _worker_camp(n: GameState.ResNode) -> bool:
	return _worker_camp_at(n.pos)


## Тварь стоянки ближе WORKER_CAMP_CLEAR — и залежь, и каменоломню пропускаем.
func _worker_camp_at(at: Vector3) -> bool:
	return st.camp_near(at, Defs.WORKER_CAMP_CLEAR)


func _pit_of_node(node_id: int) -> String:
	if node_id == QUARRY_NODE:
		return "quarry"
	if node_id == MINE_NODE:
		return "mine"
	return ""


func _pit_node(kind: String) -> int:
	return MINE_NODE if kind == "mine" else QUARRY_NODE


## Для пролеска продолжаем поиск взрослого дерева, даже если
## работяга выбирает только из залежей около мини-складов.
func _mark_gather_spot(marks: PackedByteArray, cell: int, node: GameState.ResNode) -> void:
	if node.kind != "tree_thin":
		marks[cell] = 1
	elif marks[cell] == 0:
		marks[cell] = 1 + Defs.WORKER_TREE_STEPS


# Это только размер первого поиска. Дальние деревья вернём, если путь длиннее.
const _TREE_SEARCH_STEPS := 40


## Клетки для сравнения за один проход по залежам, включая жилы у мини-складов.
## Для железа и камня учитываем также шахту и каменоломню. Метка ложится на клетку, которую потом
## читает выбор: сама точка стояния, если проходима, иначе ближайшая проходимая.
## Метку на закрытой клетке обход никогда не достигнет и зальёт всю карту.
## В offers, если это массив, складываем залежь, точку и клетку: выбор без второго прохода.
## null — метки нужны сами по себе. В аргумент по умолчанию не пишем: в GDScript это один массив на все вызовы.
func _claim_marks(u: GameState.Soldier, res: String, offers: Variant = null, origin: int = -1) -> PackedByteArray:
	var marks := PackedByteArray()
	marks.resize(Defs.GRID * Defs.GRID)
	var depots := st.structs.size() > map.structs.size()
	if res != "iron" or depots:
		# Состав хижины и занятые места не меняются за время выбора.
		var occupied := {}
		if _workers_at(u.home) > 3:
			for other: GameState.Soldier in st.soldiers.values():
				if other != u and other.alive and other.kind == "worker" and (other.job == "go" or other.job == "chop"):
					occupied[other.node_id] = true
		# За шаг обе координаты меняются не больше чем на клетку. От ствола
		# до точки удара — GATHER_REACH, до центра клетки ещё полклетки,
		# оттуда _friend_goal_cell ищет проход максимум на 7 клеток в сторону.
		var center := WorldMap.cell_center(origin) if origin >= 0 else Vector3.ZERO
		var radius := (_TREE_SEARCH_STEPS + 7.5) * Defs.CELL + Defs.GATHER_REACH
		for node in st.nodes:
			if origin >= 0 and (absf(node.pos.x - center.x) > radius or absf(node.pos.z - center.z) > radius):
				continue
			if node.left <= 0 or node.kind == "sapling" or not _worker_wants(node, res) or _worker_camp(node):
				continue
			var stand := _node_stand(node, u.pos, u if occupied.has(node.id) else null)
			if stand.y < -100.0:
				continue
			var cell := WorldMap.cell_of(stand.x, stand.z)
			if not _friend_open_cell(cell):
				cell = _friend_goal_cell(stand)
			if not _friend_open_cell(cell):
				# Проходимой клетки рядом нет: метить нечего, залежь останется недосягаемой.
				continue
			_mark_gather_spot(marks, cell, node)
			if offers is Array:
				offers.append([node, stand, cell])
	var pit_kind := ""
	if res == "iron":
		pit_kind = "mine"
	elif res == "stone":
		pit_kind = "quarry"
	if pit_kind != "":
		var s := st.built_pit(pit_kind)
		if s != null and not _worker_camp_at(s.pos):
			var stand := _pit_stand(s, u)
			if stand.y >= -100.0:
				var cell := WorldMap.cell_of(stand.x, stand.z)
				if not _friend_open_cell(cell):
					cell = _friend_goal_cell(stand)
				if _friend_open_cell(cell):
					marks[cell] = 1
	return marks


## Какую клетку читать в оборванном обходе. Проходимая точка — она сама;
## непроходимая — соседняя, как раньше. Незаполненная дальше ближайшей цели сюда не попадает.
func _reach_cell(stand: Vector3, reach: PackedInt32Array) -> int:
	var n := reach.size()
	var cell := WorldMap.cell_of(stand.x, stand.z)
	if cell >= 0 and cell < n and _friend_open_cell(cell):
		if int(reach[cell]) < INF:
			return cell
		if not _dial_full:
			return -1
	cell = _friend_goal_cell(stand)
	if cell < 0 or cell >= n or int(reach[cell]) >= INF:
		return -1
	return cell


## Выход к залежи и выбор места сдачи делят тот же бюджет обходов, что и движение.
func _worker_reach(origin: int, marks: PackedByteArray) -> PackedInt32Array:
	_friend_dial_at = st.time
	_heavy = true
	if _tick_fields > 0:
		_path_overlap += 1
	var t0 := Time.get_ticks_usec()
	var reach := _dial_friend(origin, PackedInt32Array(), marks)
	_us_path = maxi(_us_path, Time.get_ticks_usec() - t0)
	return reach


## Слой, на котором _dial_friend остановился бы с этими метками.
func _tree_search_limit(offers: Array, marks: PackedByteArray, reach: PackedInt32Array) -> int:
	var limit := INF
	for item: Array in offers:
		var cell: int = item[2]
		limit = mini(limit, reach[cell] + marks[cell] - 1)
	return limit


func _worker_claim(u: GameState.Soldier) -> void:
	# Обход один на тик: кому не досталось — переспросит завтрашним тиком. _heavy не смотрим.
	if _friend_dial_at == st.time:
		return
	var res := _worker_res(st.structs[u.home], u)
	var reserved := {}
	for o in st.soldiers.values():
		var other: GameState.Soldier = o
		if other == u or not other.alive or other.kind != "worker":
			continue
		if other.node_id >= 0 and (other.job == "go" or other.job == "chop"):
			reserved[other.node_id] = true
	var origin := WorldMap.cell_of(u.pos.x, u.pos.z)
	if not _friend_open_cell(origin):
		origin = _friend_goal_cell(u.pos)
	var offers: Array = []
	var close_trees := res == "wood" and st.structs.size() == map.structs.size()
	var marks := _claim_marks(u, res, offers, origin if close_trees else -1)
	if close_trees and offers.is_empty():
		close_trees = false
		marks = _claim_marks(u, res, offers)
	# Сначала свободные залежи у мини-складов. Если туда нет пути, полный
	# обход уже знает расстояния до обычных целей у замка.
	var nearby: Array = []
	if st.structs.size() > map.structs.size():
		for offer: Array in offers:
			var node: GameState.ResNode = offer[0]
			if not reserved.has(node.id) and st.near_work_depot(node.pos):
				nearby.append(offer)
		if not nearby.is_empty():
			marks.fill(0)
			for offer: Array in nearby:
				_mark_gather_spot(marks, offer[2], offer[0])
	if res == "iron" and offers.is_empty() and st.built_pit("mine") == null:
		u.job = "wait"
		u.node_id = -1
		u.task_at = st.time
		return
	var reach := _worker_reach(origin, marks)
	var limit := INF
	if close_trees and _tree_search_limit(offers, marks, reach) > _TREE_SEARCH_STEPS:
		# Новые метки могут только сократить обход. Пройденных клеток уже
		# хватает, но за границу пролеска нельзя пустить взрослое дерево.
		offers.clear()
		marks = _claim_marks(u, res, offers)
		limit = _tree_search_limit(offers, marks, reach)
	var local := false
	for offer: Array in nearby:
		if reach[offer[2]] < INF:
			local = true
			offers = nearby
			break
	var best_free := -1
	var best_free_d := INF
	var best_free_at := Vector3.ZERO
	var best_taken := -1
	var best_taken_d := INF
	var best_taken_at := Vector3.ZERO
	# Клетка метки — та, что читал бы _reach_cell: при равном шаге выбор прежний.
	for offer in offers:
		var n: GameState.ResNode = offer[0]
		var d := int(reach[int(offer[2])])
		if d >= INF or d > limit:
			continue
		# Весь слой до границы поиска включительно выигрывает у пролеска.
		if n.kind == "tree_thin":
			d += Defs.WORKER_TREE_STEPS + 1
		var stand: Vector3 = offer[1]
		if reserved.has(n.id):
			if d < best_taken_d:
				best_taken_d = d
				best_taken = n.id
				best_taken_at = stand
		elif d < best_free_d:
			best_free_d = d
			best_free = n.id
			best_free_at = stand
	var node_pick := -1
	var node_at := Vector3.ZERO
	var node_d := INF
	if best_free >= 0 and (best_taken < 0 or best_free_d <= best_taken_d):
		node_pick = best_free
		node_at = best_free_at
		node_d = best_free_d
	elif best_taken >= 0:
		node_pick = best_taken
		node_at = best_taken_at
		node_d = best_taken_d
	# Тот же reach, что уже посчитан для залежей: второй обход на работягу не нужен.
	if res == "iron" and node_pick < 0:
		_worker_take_mine(u, reach)
		return
	var pit_d := INF
	var pit_at := Vector3.ZERO
	if res == "stone" and not local:
		var offer := _pit_reach(u, "quarry", reach)
		if not offer.is_empty():
			var at: Vector3 = offer["at"]
			pit_d = int(offer["d"])
			pit_at = at
	if pit_d < node_d:
		u.job = "go"
		u.node_id = QUARRY_NODE
		u.aim_pos = pit_at
		u.fix_id = -1
		return
	if node_pick < 0:
		u.job = "wait"
		u.node_id = -1
		u.task_at = st.time
		return
	u.job = "go"
	u.node_id = node_pick
	u.aim_pos = node_at
	u.fix_id = -1


## Точка у залежи. Пока в хижине не больше трёх — ближайшая, как раньше:
## иначе у троих меняется выбор залежи и дневная добыча.
## С четырьмя и больше занятую точку пропускаем и берём следующую не ближе 0.85 м.
func _node_stand(n: GameState.ResNode, from: Vector3, who: GameState.Soldier = null) -> Vector3:
	var rad := st.node_radius(n) + Defs.HERO_RADIUS + 0.35
	rad = minf(rad, Defs.GATHER_REACH - 0.25)
	if who == null or _workers_at(who.home) <= 3:
		return _node_ring(n, from, rad, [], 0.0)
	var taken: Array[Vector3] = []
	for o in st.soldiers.values():
		var other: GameState.Soldier = o
		if other == who or not other.alive or other.kind != "worker":
			continue
		if other.node_id != n.id or (other.job != "go" and other.job != "chop"):
			continue
		if other.aim_pos.y < -100.0:
			continue
		taken.append(other.aim_pos)
	var closest := _node_ring(n, from, rad, [], 0.0)
	if closest.y < -100.0 or _stand_clear(closest, taken, 0.8):
		return closest
	var best := _node_ring(n, from, rad, taken, 0.85)
	if best.y > -100.0:
		return best
	var wide := rad
	while wide + 0.4 <= Defs.GATHER_REACH - 0.25:
		wide += 0.4
		best = _node_ring(n, from, wide, taken, 0.85)
		if best.y > -100.0:
			return best
	return closest


func _node_ring(n: GameState.ResNode, from: Vector3, rad: float, taken: Array, gap: float) -> Vector3:
	# Дорогую проверку столкновений делаем только для ближайшей точки.
	# При равенстве расстояний первой остаётся точка с меньшим k.
	var rejected := 0
	for _attempt in 12:
		var best_d := 1.0e9
		var pick := -1
		var x := 0.0
		var z := 0.0
		for k in 12:
			if rejected & (1 << k):
				continue
			var a := TAU * float(k) / 12.0
			var px := n.pos.x + cos(a) * rad
			var pz := n.pos.z + sin(a) * rad
			var d := Vector2(px - from.x, pz - from.z).length()
			if d < best_d:
				best_d = d
				pick = k
				x = px
				z = pz
		if pick < 0:
			break
		rejected |= 1 << pick
		if not st.hero_fits(x, z):
			continue
		var best := Vector3(x, 0, z)
		if gap > 0.0 and not _stand_clear(best, taken, gap):
			continue
		best.y = st.ground(best.x, best.z)
		return best
	return Vector3(0, -999, 0)


func _stand_clear(at: Vector3, taken: Array, gap: float) -> bool:
	for p in taken:
		var spot: Vector3 = p
		if Vector2(at.x - spot.x, at.z - spot.z).length() < gap:
			return false
	return true


## Место у забоя и цена уже посчитанного обхода. Пустой словарь — источника нет, он занят тварью или до него не дойти.
func _pit_reach(u: GameState.Soldier, kind: String, reach: PackedInt32Array) -> Dictionary:
	var s := st.built_pit(kind)
	if s == null or _worker_camp_at(s.pos):
		return {}
	var stand := _pit_stand(s, u)
	if stand.y < -100.0:
		return {}
	var cell := _reach_cell(stand, reach)
	if cell < 0:
		return {}
	return {"d": int(reach[cell]), "at": stand}


## Нет доступной жилы у мини-склада — как раньше, идём к шахте или ждём у хижины.
func _worker_take_mine(u: GameState.Soldier, reach: PackedInt32Array) -> void:
	var why := st.pit_problem(st.structs[u.home], "mine")
	var offer: Dictionary = {}
	if why == "":
		offer = _pit_reach(u, "mine", reach)
	if offer.is_empty():
		u.job = "wait"
		u.node_id = -1
		u.task_at = st.time
		return
	var at: Vector3 = offer["at"]
	u.job = "go"
	u.node_id = MINE_NODE
	u.aim_pos = at
	u.fix_id = -1


## Места вокруг забоя. Занятое другим работягой пропускаем, чтобы не стояли в одной точке.
func _pit_stand(s: GameState.Struct, u: GameState.Soldier) -> Vector3:
	var mark := _pit_node(s.kind)
	var taken: Array[Vector3] = []
	for o in st.soldiers.values():
		var other: GameState.Soldier = o
		if other == u or not other.alive or other.kind != "worker":
			continue
		if other.node_id != mark:
			continue
		if other.job != "go" and other.job != "chop":
			continue
		taken.append(other.aim_pos)
	var best := Vector3(0, -999, 0)
	var best_d := 1.0e9
	var radii: Array[float] = [2.15, 2.75]
	for rad in radii:
		for k in 8:
			var a := TAU * float(k) / 8.0
			var x := s.pos.x + cos(a) * rad
			var z := s.pos.z + sin(a) * rad
			if Vector2(x - s.pos.x, z - s.pos.z).length() > Defs.GATHER_REACH - 0.2:
				continue
			if not st.hero_fits(x, z):
				continue
			var crowded := false
			for p in taken:
				if Vector2(x - p.x, z - p.z).length() < 1.15:
					crowded = true
					break
			if crowded:
				continue
			var d := Vector2(x - u.pos.x, z - u.pos.z).length()
			if d < best_d:
				best_d = d
				best = Vector3(x, st.ground(x, z), z)
	return best


func _worker_do_pit(u: GameState.Soldier, kind: String, dt: float) -> void:
	var s := st.built_pit(kind)
	var info: Dictionary = Defs.PITS[kind]
	var res := String(info["res"])
	if s == null or _worker_camp_at(s.pos):
		u.node_id = -1
		u.job = "haul" if u.carry_n > 0 else ""
		if u.job == "haul":
			_worker_travel(u, _hut_door(st.structs[u.home]), dt)
		return
	if u.carry_n > 0 and u.carry_res != "" and u.carry_res != res:
		u.node_id = -1
		u.job = "haul"
		return
	if u.aim_pos.y < -100.0 or not st.hero_fits(u.aim_pos.x, u.aim_pos.z):
		u.aim_pos = _pit_stand(s, u)
	if u.aim_pos.y < -100.0:
		u.node_id = -1
		u.job = "haul" if u.carry_n > 0 else ""
		return
	if _xz(u.pos, u.aim_pos) <= 0.6 and _xz(u.pos, s.pos) <= Defs.GATHER_REACH and st.hero_fits(u.pos.x, u.pos.z):
		_worker_chop_pit(u, s, kind, dt)
		return
	_worker_travel(u, u.aim_pos, dt)


func _worker_chop_pit(u: GameState.Soldier, s: GameState.Struct, kind: String, dt: float) -> void:
	var info: Dictionary = Defs.PITS[kind]
	var res := String(info["res"])
	u.moving = false
	u.working = true
	u.job = "chop"
	_face_soldier(u, s.pos, dt)
	if u.cd <= 0.0:
		var room := Defs.WORKER_CARRY - u.carry_n
		if room > 0 and (u.carry_n == 0 or u.carry_res == "" or u.carry_res == res):
			var gain := mini(int(info["gain"]), room)
			u.carry_res = res
			u.carry_n += gain
			u.cd = Defs.WORKER_STRIKE
			u.act_seq += 1
			# -1 — камень, -3 — железо: цвет надписи в игре.
			_fx("chop", s.pos, -1 if kind == "quarry" else MINE_NODE, gain)
	if u.carry_n >= Defs.WORKER_CARRY:
		u.node_id = -1
		u.job = "haul"
		u.working = false


func _struct_stand(s: GameState.Struct) -> Vector3:
	var radii: Array[float] = [2.2, 3.2, 4.0]
	for rad in radii:
		for k in 12:
			var a := TAU * float(k) / 12.0
			var x := s.pos.x + cos(a) * rad
			var z := s.pos.z + sin(a) * rad
			if not st.hero_fits(x, z):
				continue
			if Vector2(x - s.pos.x, z - s.pos.z).length() > Defs.REACH:
				continue
			return Vector3(x, st.ground(x, z), z)
	return _open_near(s.pos)


func _hut_door(s: GameState.Struct) -> Vector3:
	var fwd := GameState.struct_forward(s)
	if s.yard_shift != 0:
		# У разгрузки нужен запас до границы REACH: рабочий останавливается
		# за 0,45 м до цели. У стены заходим с другой стороны дома.
		var side := Vector3(fwd.z, 0, -fwd.x)
		for dir: Vector3 in [fwd, -fwd, side, -side]:
			var at := s.pos + dir * 3.6
			if st.yards.in_yard(at) and st.hero_fits(at.x, at.z):
				at.y = st.ground(at.x, at.z)
				return at
		return _open_near(s.pos)
	var dists: Array[float] = [3.6, 4.4, 2.6, 5.2]
	for dist in dists:
		var p := s.pos + fwd * dist
		if st.hero_fits(p.x, p.z):
			p.y = st.ground(p.x, p.z)
			return p
	return _open_near(s.pos)


func _workers_at(home: int) -> int:
	var n := 0
	for o in st.soldiers.values():
		var other: GameState.Soldier = o
		if other.alive and other.kind == "worker" and other.depot_id < 0 and other.home == home:
			n += 1
	return n


## Своя точка у двери. Пока работяг трое — все в прежнюю дверь, добыча не едет.
## С четырьмя и больше первая точка та же, остальные вдоль фасада, не ближе 1.2 м.
## С грузом все идут в общую дверь: сдают, едва зайдя за стену.
func _hut_door_for(s: GameState.Struct, u: GameState.Soldier) -> Vector3:
	var base := _hut_door(s)
	if _workers_at(u.home) <= 3:
		return base
	var rank := 0
	for o in st.soldiers.values():
		var other: GameState.Soldier = o
		if other.alive and other.kind == "worker" and other.depot_id < 0 and other.home == u.home and other.id < u.id:
			rank += 1
	if rank == 0:
		return base
	var fwd := GameState.struct_forward(s)
	var right := Vector3(fwd.z, 0.0, -fwd.x)
	var shifts: Array[float] = [0.0, 1.2, -1.2, 2.4, -2.4, 3.6]
	var first := rank % shifts.size()
	for step in shifts.size():
		var shift: float = shifts[(first + step) % shifts.size()]
		var p := base + right * shift
		if not st.hero_fits(p.x, p.z):
			continue
		p.y = st.ground(p.x, p.z)
		return p
	return base


func _open_near(at: Vector3) -> Vector3:
	for ring in range(1, 10):
		var r := float(ring) * 0.7
		for k in 8:
			var a := TAU * float(k) / 8.0
			var x := at.x + cos(a) * r
			var z := at.z + sin(a) * r
			if st.hero_fits(x, z):
				return Vector3(x, st.ground(x, z), z)
	return at


func _worker_travel(u: GameState.Soldier, goal: Vector3, dt: float) -> void:
	var spec: Dictionary = Defs.SOLDIERS[u.kind]
	var speed := float(spec["speed"])
	if _xz(u.pos, goal) <= 0.45:
		u.moving = false
		return
	var via := goal
	if _xz(u.pos, goal) > 1.5 and not _clear_line(u.pos, goal):
		_bind_wpath(u, goal)
		var slot: WPath = _wpath.get(u.id) as WPath
		if slot == null or slot.field.is_empty():
			# Обход на этот тик уже ушёл другому: ждём свой тик на месте,
			# а не шагаем напролом — прямой шаг упирался в валун.
			u.moving = false
			return
		# Воронки могут отрезать даже свободную чашу. Узнаём это из уже
		# построенного пути до первого шага, без второго обхода карты.
		if u.job == "torch" and slot.field_at == st.time:
			var here := WorldMap.cell_of(u.pos.x, u.pos.z)
			if _friend_open_cell(here) and slot.field[here] >= INF:
				slot.torch_blocked[u.node_id] = _pass_gen
				u.job = ""
				u.node_id = -1
				u.moving = false
				return
		via = _wpath_aim(u, goal)
	var was := u.pos
	_step_soldier(u, via, speed, dt, Vector3.ZERO, false)
	if _xz(u.pos, was) < 0.001 and _xz(via, goal) > 0.2 and _clear_line(u.pos, goal):
		_step_soldier(u, goal, speed, dt, Vector3.ZERO, false)
	# Via упёрся (нет поля или клетка у валуна): шаг боком, иначе стоит у камня.
	if _xz(u.pos, was) < 0.001 and _xz(u.pos, goal) > 0.45:
		var to := Vector3(goal.x - u.pos.x, 0.0, goal.z - u.pos.z)
		var len := to.length()
		if len > 0.04:
			var dir := to / len
			var side := Vector3(-dir.z, 0.0, dir.x)
			_step_soldier(u, u.pos + side * 2.0, speed, dt, Vector3.ZERO, false)
			if _xz(u.pos, was) < 0.001:
				_step_soldier(u, u.pos - side * 2.0, speed, dt, Vector3.ZERO, false)
		if _xz(u.pos, was) > 0.001:
			var slot: WPath = _wpath.get(u.id) as WPath
			if slot != null:
				slot.field = PackedInt32Array()
				slot.field_goal = -1


## Как _ensure_field у отряда, только цель — дверь, залежь или пролом, а не место встречи.
func _bind_wpath(u: GameState.Soldier, goal: Vector3) -> void:
	var slot: WPath = _wpath.get(u.id) as WPath
	if slot == null:
		slot = WPath.new()
		_wpath[u.id] = slot
	var gcell := _friend_goal_cell(goal)
	if slot.field_goal != gcell and not slot.field.is_empty():
		slot.field = PackedInt32Array()
		slot.field_goal = -1
	var same := not slot.field.is_empty() and slot.field_goal == gcell and slot.field_gen == _wpath_gen
	if same:
		return
	var urgent := slot.field.is_empty() or slot.field_goal != gcell
	var due := urgent or st.time - slot.field_at >= Defs.SORTIE_PATH_EVERY
	if not due:
		return
	# Обход один на тик, даже для пустого поля: кому не хватило — стоит и ждёт свой тик,
	# а не шагает вслепую в преграду. _heavy тут не смотрим: поле врагов путям своих не мешает.
	if _friend_dial_at == st.time:
		return
	var need := PackedInt32Array()
	var cell := WorldMap.cell_of(u.pos.x, u.pos.z)
	# Клетка ног может быть закрыта кругом залежи: пустой need не обрывает обход,
	# и тот заливает всю карту. Стартуем из ближайшей проходимой.
	if not _friend_open_cell(cell):
		cell = _friend_goal_cell(u.pos)
	if _friend_open_cell(cell):
		need.append(cell)
	if need.is_empty():
		# Проходимой клетки рядом нет. Пустой список целей залил бы карту — стоим.
		return
	_friend_dial_at = st.time
	# Двор в этот тик уже не обходим. Отказ по флагу здесь нельзя: носильщик у валуна
	# приходит с уже поднятым флагом и должен построить путь.
	_heavy = true
	if _tick_fields > 0:
		_path_overlap += 1
	var t0 := Time.get_ticks_usec()
	slot.field = _dial_friend(gcell, need)
	_us_path = maxi(_us_path, Time.get_ticks_usec() - t0)
	slot.field_goal = gcell
	slot.field_at = st.time
	slot.field_gen = _wpath_gen


func _wpath_aim(u: GameState.Soldier, goal: Vector3) -> Vector3:
	var slot: WPath = _wpath.get(u.id) as WPath
	if slot == null or slot.field.is_empty():
		return goal
	var field := slot.field
	var cell := WorldMap.cell_of(u.pos.x, u.pos.z)
	if cell >= field.size() or field[cell] >= INF:
		var hop := _escape_cell(field, cell)
		if hop >= 0:
			return WorldMap.cell_center(hop)
		return goal
	var nxt := _friend_next(field, cell)
	if nxt < 0:
		return goal
	return WorldMap.cell_center(nxt)


## Высота ног над землёй. У грифона это полёт: в снимок она уходит разницей y и земли.
func _griffin_lift(u: GameState.Soldier) -> float:
	return u.pos.y - st.ground(u.pos.x, u.pos.z)


## Выше меча его не достать ударом с земли. Стрела с air и летун рядом по высоте — достают.
func _griffin_high(u: GameState.Soldier) -> bool:
	return st.griffin_high(u)


## Машина на земле или стрелок. Цеппелин летит — его берёт охота в небе, не пике.
func _griffin_ground_prey(e: GameState.Enemy) -> bool:
	var d: Dictionary = Defs.ENEMIES[e.kind]
	if bool(d.get("machine", false)) and String(d.get("move", "")) != "fly":
		return true
	var role := String(d.get("role", ""))
	return role == "shooter" or role == "incendiary"


func _griffin_nearest(u: GameState.Soldier, flyers: bool) -> GameState.Enemy:
	var best: GameState.Enemy = null
	var best_d := 1.0e9
	for e: GameState.Enemy in st.enemies.values():
		if not e.alive:
			continue
		var flyer := _flies(e)
		if flyers != flyer:
			continue
		if not flyers and not _griffin_ground_prey(e):
			continue
		var dist := _xz(u.pos, e.pos)
		if dist >= best_d:
			continue
		best_d = dist
		best = e
	return best


## Сначала любой летун. Небо чистое — ближайшая машина или стрелок. Свои в выбор не входят.
func _griffin_prey(u: GameState.Soldier) -> GameState.Enemy:
	var cur: GameState.Enemy = st.enemies.get(u.target) if u.target >= 0 else null
	var fly := _griffin_nearest(u, true)
	if fly != null:
		if cur != null and cur.alive and _flies(cur):
			return cur
		u.target = fly.id
		return fly
	var ground := _griffin_nearest(u, false)
	if ground != null:
		if cur != null and cur.alive and not _flies(cur) and _griffin_ground_prey(cur):
			return cur
		u.target = ground.id
		return ground
	u.target = -1
	return null


func _griffin_reach(spec: Dictionary, foe: GameState.Enemy) -> float:
	return float(spec["reach"]) + float(Defs.ENEMIES[foe.kind]["r"])


## В небе бьёт, только сравнявшись по высоте. По земле — когда пике уже ниже меча.
func _griffin_can_hit(u: GameState.Soldier, foe: GameState.Enemy, spec: Dictionary) -> bool:
	if _xz(u.pos, foe.pos) > _griffin_reach(spec, foe):
		return false
	if _flies(foe):
		return absf(_griffin_lift(u) - foe.lift) <= 2.4
	return _griffin_lift(u) <= Defs.SWORD_LIFT


## Удар только по врагу из цели. Солдат рядом тем же взмахом не задет.
## На пролёте допуск чуть шире: иначе при старте у цели к кадру удара уже улетел мимо.
func _griffin_hit(u: GameState.Soldier, spec: Dictionary) -> void:
	var foe: GameState.Enemy = st.enemies.get(u.target)
	if foe == null or not foe.alive:
		return
	var reach := _griffin_reach(spec, foe) + 1.2
	if _xz(u.pos, foe.pos) > reach:
		return
	if _flies(foe):
		if absf(_griffin_lift(u) - foe.lift) > 2.4:
			return
	elif _griffin_lift(u) > Defs.SWORD_LIFT:
		return
	_garrison_hit(foe, float(spec["dmg"]), "claw", u.id)


func _griffin_job(u: GameState.Soldier) -> Dictionary:
	if not _griffin.has(u.id):
		_griffin[u.id] = {"past": u.pos, "aim": -1}
	return _griffin[u.id]


## Заход: ещё не над целью, но уже на высоте удара — начинаем пролёт, а не зависание.
func _griffin_ready_pass(u: GameState.Soldier, foe: GameState.Enemy, spec: Dictionary) -> bool:
	var reach := _griffin_reach(spec, foe)
	if _xz(u.pos, foe.pos) > reach + 5.0:
		return false
	if _flies(foe):
		return absf(_griffin_lift(u) - foe.lift) <= 2.4
	return _griffin_lift(u) <= Defs.SWORD_LIFT + 1.2


func _griffin_start_pass(u: GameState.Soldier, foe: GameState.Enemy, job: Dictionary) -> void:
	var to := Vector3(foe.pos.x - u.pos.x, 0.0, foe.pos.z - u.pos.z)
	var dist := to.length()
	var dir := Vector3(-sin(u.yaw), 0.0, -cos(u.yaw))
	if dist > 0.08:
		dir = to / dist
	# Точка за целью: пролетаем сквозь и только потом разворачиваемся.
	job["past"] = Vector3(foe.pos.x + dir.x * 10.0, 0.0, foe.pos.z + dir.z * 10.0)
	job["aim"] = foe.id


## Бьёт пролётом: подлетает, бьёт на замахе и летит дальше, не зависая над целью.
func _move_griffin(u: GameState.Soldier, dt: float) -> void:
	var spec: Dictionary = Defs.SOLDIERS["griffin"]
	u.cd = maxf(u.cd - dt, 0.0)
	var job := _griffin_job(u)
	var foe := _griffin_prey(u)
	var home := st.structs[u.home]
	var dest := home.pos
	var want := home.pos.y - st.ground(u.pos.x, u.pos.z)
	if u.attack_t >= 0.0:
		dest = job["past"]
		if foe != null and _flies(foe):
			want = foe.lift
		else:
			want = float(spec["talon"])
		_griffin_fly(u, dest, clampf(want, 0.0, 24.0), float(spec["speed"]), float(spec["dive"]), dt)
		u.attack_t += dt
		var alen := float(spec["alen"])
		if not u.hit_done and u.attack_t >= alen * float(spec["hit"]):
			u.hit_done = true
			_griffin_hit(u, spec)
		if u.attack_t >= alen:
			u.attack_t = -1.0
			u.cd = float(spec["cd"])
		return
	if foe != null:
		dest = foe.pos
		if _flies(foe):
			want = foe.lift
		elif _xz(u.pos, foe.pos) <= _griffin_reach(spec, foe) + 8.0:
			want = float(spec["talon"])
		else:
			want = float(spec["alt"])
	_griffin_fly(u, dest, clampf(want, 0.0, 24.0), float(spec["speed"]), float(spec["dive"]), dt)
	if foe != null and u.cd <= 0.0 and _griffin_ready_pass(u, foe, spec):
		_griffin_start_pass(u, foe, job)
		_face_soldier(u, foe.pos, dt)
		_begin_soldier(u)


func _griffin_fly(u: GameState.Soldier, dest: Vector3, want: float, speed: float, dive: float, dt: float) -> void:
	var lift := clampf(_griffin_lift(u), 0.0, 24.0)
	lift = move_toward(lift, want, dive * dt)
	var to := Vector3(dest.x - u.pos.x, 0.0, dest.z - u.pos.z)
	var dist := to.length()
	var nx := u.pos.x
	var nz := u.pos.z
	if dist > 0.08:
		var step := minf(speed * dt, dist)
		var dir := to / dist
		nx += dir.x * step
		nz += dir.z * step
		u.yaw = lerp_angle(u.yaw, atan2(-dir.x, -dir.z), minf(8.0 * dt, 1.0))
		u.moving = step > 0.01
	else:
		u.moving = false
	u.pos = Vector3(nx, st.ground(nx, nz) + lift, nz)


## Площадка или вылазка. Замах общий: пока меч в воздухе, шаг не делаем.
## Лучник в этом же замахе выпускает стрелу и за ворота не ходит.
## Доктор из этого замаха вынут: он лечит и держится за отрядом, к врагу не идёт.
func _move_soldier(u: GameState.Soldier, dt: float) -> void:
	if BroodWeb.held(self, u, dt):
		return
	var spec: Dictionary = Defs.SOLDIERS[u.kind]
	if u.kind == "doctor":
		_move_doctor(u, spec, dt)
		return
	u.cd = maxf(u.cd - dt, 0.0)
	if u.kind == "mage":
		u.ball = maxf(u.ball - dt, 0.0)
		u.frost = maxf(u.frost - dt, 0.0)
	# Пост уже не держит, а ноги ещё наверху: вниз и обратно в отряд. Сам пост не снимаем.
	if u.crew >= 0 and not st.on_post(u) and u.crew < st.structs.size():
		var lost := st.structs[u.crew]
		if u.pos.y > 3.0:
			u.pos = _crew_foot(lost)
		if lost.crew == u.id:
			lost.crew = -1
			_struct_changed(lost)
		u.crew = -1
	if st.on_post(u):
		_move_crew(u, spec, dt)
		return
	if _line_shot(u):
		_move_musket(u, spec, dt)
		return
	# Враг у подножия не сгоняет с площадки: отход прижал бы ноги к земле прямо в кладке.
	if _shoots(u) and u.ladder < 0 and not _feet_up(u) and _archer_threat(u) != null:
		u.attack_t = -1.0
		u.hit_done = false
		u.target = -1
		_archer_retreat(u, spec, dt)
		return
	if u.attack_t >= 0.0:
		# Пока тетива натянута, стрелок не ищет новую цель, но зона огня остаётся.
		if u.kind in ["archer", "longbow"] and u.bow_origin != Vector3.INF:
			var night := 1.0 if st.is_night() else 0.0
			for e: GameState.Enemy in st.enemies.values():
				if _stone_alert and _xz(e.pos, st.sanctuary.pos) > Defs.STONE_ALERT:
					continue
				if not _bow_targets.has(e.id) and st.bow_target(e, u.bow_origin, float(spec["range"]), night):
					_bow_targets[e.id] = true
		u.attack_t += dt
		u.moving = false
		var alen := float(spec["alen"])
		if not u.hit_done and u.attack_t >= alen * float(spec["hit"]):
			u.hit_done = true
			if u.kind == "mage":
				_loose_mage(u, spec)
			elif _shoots(u):
				_loose_archer(u, spec)
			else:
				_soldier_hit(u, spec)
		if u.attack_t >= alen:
			u.attack_t = -1.0
			u.cd = float(spec["cd"])
		return
	if _shoots(u):
		_move_archer(u, spec, dt)
		return
	var band: Band = _bands.get(u.squad) as Band
	if band == null or band.mode == "yard" or not _marches(u):
		_move_yard(u, spec, dt)
	else:
		_move_march(u, band, spec, dt)


## Лечит и держится за своим отрядом. К врагу шаг не делает: цель боя каждый тик снимается.
func _move_doctor(u: GameState.Soldier, spec: Dictionary, dt: float) -> void:
	u.target = -1
	u.attack_t = -1.0
	_doctor_tend(u)
	var band: Band = _bands.get(u.squad) as Band
	var dest := _doctor_dest(u, band)
	var speed := float(spec["speed"])
	if _xz(u.pos, dest) <= 0.45:
		u.moving = false
		if band != null and band.leader != null:
			_face_soldier(u, band.leader.pos, dt)
		return
	var via := dest
	var far := _xz(u.pos, dest) >= 8.0 or not _clear_line(u.pos, dest)
	if far and band != null and not band.field.is_empty():
		via = _field_aim(band, u.pos)
	_step_soldier(u, via, speed, dt, dest, false)


## На вылазке — за шеренгой. Дома и по дороге обратно — у площадки своего отряда.
func _doctor_dest(u: GameState.Soldier, band: Band) -> Vector3:
	var leader: GameState.Soldier = null
	if band != null:
		leader = band.leader
	if band != null and band.mode == "out" and leader != null and leader.alive:
		if _xz(u.pos, leader.pos) > 7.0:
			return leader.pos
		return _doctor_behind(leader, u)
	if u.slot_i >= Defs.DOCTORS_PER_SQUAD and st.sword_barracks() != null:
		return u.slot
	return _doctor_pad(u)


## Позади командира, дальше шеренги мечников, чтобы не занимать место в драке.
func _doctor_behind(leader: GameState.Soldier, u: GameState.Soldier) -> Vector3:
	var index := 0
	var n := 0
	for other: GameState.Soldier in st.soldiers.values():
		if not other.alive or other.kind != "doctor" or other.squad != u.squad:
			continue
		if other.id < u.id:
			index += 1
		n += 1
	if n > Defs.DOCTORS_PER_SQUAD:
		return _doctor_fit(_rank_point(leader, index, n, Defs.SORTIE_FORM_BACK + 2.2))
	var mid := (float(maxi(n, 1)) - 1.0) * 0.5
	var lateral := (float(index) - mid) * 1.4
	var fwd := Vector3(-sin(leader.yaw), 0.0, -cos(leader.yaw))
	var right := Vector3(fwd.z, 0.0, -fwd.x)
	var p := leader.pos - fwd * (Defs.SORTIE_FORM_BACK + 2.2) + right * lateral
	p.y = st.ground(p.x, p.z)
	return _doctor_fit(p)


## Место у площадки отряда мечников, за спинами. Нет казармы — у двери лазарета.
func _doctor_pad(u: GameState.Soldier) -> Vector3:
	var yard := st.sword_barracks()
	if yard == null:
		var home := st.structs[u.home]
		var fall := home.pos + GameState.struct_forward(home) * 4.8
		fall.y = st.ground(fall.x, fall.z)
		return _doctor_fit(fall)
	var forward := st._rank_direction(yard, u.squad)
	var right := Vector3(forward.z, 0.0, -forward.x)
	var lateral := (float(u.slot_i) - 0.5) * 1.4
	var p := st.muster_point(yard, u.squad) + (-forward) * 2.6 + right * lateral
	p.y = st.ground(p.x, p.z)
	return _doctor_fit(p)


func _doctor_fit(p: Vector3) -> Vector3:
	if _inside_stand(p.x, p.z):
		return p
	for ring in range(1, 8):
		var r := float(ring) * 0.45
		for k in 8:
			var a := TAU * float(k) / 8.0
			var x := p.x + cos(a) * r
			var z := p.z + sin(a) * r
			if _inside_stand(x, z):
				return Vector3(x, st.ground(x, z), z)
	return _extra_stand(p)


## Раз в несколько секунд — всем раненым своим в радиусе, включая самого доктора.
## Иначе единственный лекарь так и останется с раной: к лазарету он не возвращается.
## Герой — только если дерётся рядом. Заряд не тратится, пока лечить некого.
func _doctor_tend(u: GameState.Soldier) -> void:
	var spec: Dictionary = Defs.SOLDIERS["doctor"]["heal"]
	if st.time < u.task_at:
		return
	var radius := float(spec["range"])
	var amount := float(spec["hp"])
	var pts: Array = []
	var restored := 0.0
	for other: GameState.Soldier in st.soldiers.values():
		if not other.alive or other.hidden or other.hp >= other.max_hp - 0.05:
			continue
		if _xz(u.pos, other.pos) > radius:
			continue
		var before := other.hp
		other.hp = minf(other.hp + amount, other.max_hp)
		restored += other.hp - before
		_float_heal(_num_key("u", other.id), other.hp - before, other.pos + Vector3(0, 1.1, 0))
		pts.append(other.pos + Vector3(0, 1.1, 0))
	for h: GameState.Hero in st.heroes.values():
		if not _hero_fights(h) or h.hp >= h.max_hp - 0.05:
			continue
		if _xz(u.pos, h.pos) > radius:
			continue
		var before_h := h.hp
		h.hp = minf(h.hp + amount, h.max_hp)
		restored += h.hp - before_h
		_float_heal(_num_key("h", h.id), h.hp - before_h, h.pos + Vector3(0, 1.2, 0))
		pts.append(h.pos + Vector3(0, 1.2, 0))
	if pts.is_empty():
		return
	_earn_xp(u, restored * Defs.XP_HEAL)
	u.task_at = st.time + float(spec["every"])
	u.act_seq += 1
	_fx("mend", u.pos + Vector3(0, 1.4, 0), pts)


## Замах, свежий удар или враг уже в досягаемости меча. Раненый без драки ждёт лазарет.
func _hero_fights(h: GameState.Hero) -> bool:
	if not h.alive or h.mount >= 0:
		return false
	if h.swing >= 0.0 or h.attack_cd > 0.0:
		return true
	var reach := Defs.SWORD_RANGE
	for e: GameState.Enemy in st.enemies.values():
		if e.alive and _xz(e.pos, h.pos) <= reach:
			return true
	return false


## Стоят у своей казармы и бьют того, кто подошёл к площадке.
func _move_yard(u: GameState.Soldier, spec: Dictionary, dt: float) -> void:
	var home := st.structs[u.home]
	var muster := st.muster_point(home, _yard_squad(u))
	var foe := _soldier_foe(u, muster)
	if foe != null:
		foe = _spread_foe(u, foe, spec, muster, Defs.YARD_LEASH)
		var spot := _melee_spot(u, foe, spec)
		var reach := float(spec["reach"]) + float(Defs.ENEMIES[foe.kind]["r"])
		_face_soldier(u, foe.pos, dt)
		if not _closing(u, spot, spot, float(spec["speed"]), dt, muster, true):
			if _xz(u.pos, foe.pos) <= reach and not u.moving:
				_begin_soldier(u)
			return
		u.moving = false
		if _xz(u.pos, foe.pos) <= reach:
			_begin_soldier(u)
		return
	if _xz(u.pos, u.slot) > 0.35:
		_step_soldier(u, u.slot, float(spec["speed"]), dt, muster, false)
	else:
		u.moving = false
		u.yaw = lerp_angle(u.yaw, home.yaw, minf(8.0 * dt, 1.0))


## Куда встать, чтобы бить этого врага, не сливаясь с соседом.
## Место крепится к солдату, пока враг тот же, и едет вместе с ним.
func _melee_spot(u: GameState.Soldier, foe: GameState.Enemy, spec: Dictionary) -> Vector3:
	if u.ring_foe != foe.id or u.ring_row > 0:
		_lock_ring(u, foe, spec)
	var p := Vector3(foe.pos.x + u.ring_ox, 0.0, foe.pos.z + u.ring_oz)
	p.y = st.ground(p.x, p.z)
	return p


## В первом ряду места нет, а в привязи есть другой враг — бьём его, а не стоим за спинами.
func _spread_foe(u: GameState.Soldier, foe: GameState.Enemy, spec: Dictionary, anchor: Vector3, leash_r: float) -> GameState.Enemy:
	if _holds_strike(u, foe, spec):
		return foe
	if _scan_ring(u, foe, spec, 0, true).x < 1.0e7:
		return foe
	var alt := _open_ring_foe(u, foe, spec, anchor, leash_r)
	if alt == null:
		return foe
	u.target = alt.id
	if u.ring_foe != alt.id:
		u.ring_foe = -1
	return alt


func _holds_strike(u: GameState.Soldier, foe: GameState.Enemy, spec: Dictionary) -> bool:
	if u.ring_foe != foe.id or u.ring_row != 0:
		return false
	var reach := float(spec["reach"]) + float(Defs.ENEMIES[foe.kind]["r"])
	var spot := Vector3(foe.pos.x + u.ring_ox, 0.0, foe.pos.z + u.ring_oz)
	return _xz(spot, foe.pos) <= reach + 0.2


func _open_ring_foe(u: GameState.Soldier, foe: GameState.Enemy, spec: Dictionary, anchor: Vector3, leash_r: float) -> GameState.Enemy:
	var best: GameState.Enemy = null
	var best_d := 1.0e9
	for other in st.enemies.values():
		var o: GameState.Enemy = other
		if o == foe or not o.field_target() or _sword_high(o):
			continue
		if _xz(o.pos, anchor) > leash_r:
			continue
		if u.kind == "greatsword" and not _blade_clear(u, o):
			continue
		if _scan_ring(u, o, spec, 0, true).x >= 1.0e7:
			continue
		var dist := _xz(o.pos, u.pos)
		if dist >= best_d:
			continue
		best_d = dist
		best = o
	return best


## true — уже на месте. Упёрся в стену на последнем шаге к нему — тоже: ближе не встать.
func _closing(u: GameState.Soldier, spot: Vector3, step_at: Vector3, speed: float, dt: float, anchor: Vector3, leash: bool, leash_r: float = -1.0) -> bool:
	if _xz(u.pos, spot) <= Defs.MELEE_AT:
		return true
	var before := u.pos
	_step_soldier(u, step_at, speed, dt, anchor, leash, leash_r)
	if _xz(u.pos, spot) <= Defs.MELEE_AT:
		return true
	return _xz(u.pos, before) <= 0.001 and _xz(step_at, spot) <= 0.05


func _lock_ring(u: GameState.Soldier, foe: GameState.Enemy, spec: Dictionary) -> void:
	if u.ring_foe == foe.id and u.ring_row == 0:
		return
	var front := _search_ring(u, foe, spec, 0)
	if front.x < 1.0e7:
		u.ring_foe = foe.id
		u.ring_ox = front.x - foe.pos.x
		u.ring_oz = front.z - foe.pos.z
		u.ring_row = 0
		return
	# Свободного места в первом ряду нет — своё во втором не переигрываем каждый тик.
	if u.ring_foe == foe.id:
		return
	var back := _search_ring(u, foe, spec, 1)
	var ang := _approach_ang(u, foe)
	var spot := back if back.x < 1.0e7 else _ring_point(foe, ang, _melee_radius(spec, foe, 1))
	u.ring_foe = foe.id
	u.ring_ox = spot.x - foe.pos.x
	u.ring_oz = spot.z - foe.pos.z
	u.ring_row = 1


func _melee_radius(spec: Dictionary, foe: GameState.Enemy, row: int) -> float:
	var reach := float(spec["reach"]) + float(Defs.ENEMIES[foe.kind]["r"])
	var rad := maxf(reach - Defs.MELEE_INSET, float(Defs.ENEMIES[foe.kind]["r"]) + 0.9)
	return rad + float(row) * Defs.MELEE_ROW


## Сторона, с которой солдат подошёл. Уже стоя в точке врага — с юга, лишь бы угол был один.
func _approach_ang(u: GameState.Soldier, foe: GameState.Enemy) -> float:
	var dx := u.pos.x - foe.pos.x
	var dz := u.pos.z - foe.pos.z
	if dx * dx + dz * dz < 0.16:
		return PI * 0.5
	return atan2(dz, dx)


## Первое свободное место на дуге. Сначала то, откуда достаёт удар:
## у стены донжона хорда короткая, и центр занял бы её весь один.
## Нет точки — x далеко за картой.
func _search_ring(u: GameState.Soldier, foe: GameState.Enemy, spec: Dictionary, row: int) -> Vector3:
	if row == 0:
		var hit := _scan_ring(u, foe, spec, row, true)
		if hit.x < 1.0e7:
			return hit
	return _scan_ring(u, foe, spec, row, false)


func _scan_ring(u: GameState.Soldier, foe: GameState.Enemy, spec: Dictionary, row: int, hit_only: bool) -> Vector3:
	var radius := _melee_radius(spec, foe, row)
	var approach := _approach_ang(u, foe)
	var step := 2.0 * asin(clampf(Defs.MELEE_GAP * 0.5 / radius, 0.0, 0.99))
	var reach := float(spec["reach"]) + float(Defs.ENEMIES[foe.kind]["r"])
	var n := 1
	while (float(n) - 0.5) * step <= Defs.MELEE_ARC + 0.001 and n <= 12:
		for s in 2:
			var sign := -1.0 if s == 0 else 1.0
			var off := (float(n) - 0.5) * step * sign
			var p := _ray_spot(foe, approach + off, radius)
			if p.x > 1.0e7 or not _ring_clear(p, foe, u):
				continue
			if hit_only and _xz(p, foe.pos) > reach - Defs.MELEE_AT:
				continue
			return p
		n += 1
	return Vector3(1.0e8, 0.0, 0.0)


func _ring_point(foe: GameState.Enemy, ang: float, radius: float) -> Vector3:
	var x := foe.pos.x + cos(ang) * radius
	var z := foe.pos.z + sin(ang) * radius
	return Vector3(x, st.ground(x, z), z)


## Идеальный радиус, если клетка занята стеной — ближайшая свободная дальше по тому же лучу.
## В створе ворот не встаём: проход иначе затыкается.
func _ray_spot(foe: GameState.Enemy, ang: float, radius: float) -> Vector3:
	var r := radius
	var limit := radius + Defs.MELEE_PUSH
	while r <= limit + 0.001:
		var p := _ring_point(foe, ang, r)
		if _spot_ok(p):
			return p
		r += 0.05
	return Vector3(1.0e8, 0.0, 0.0)


func _spot_ok(p: Vector3) -> bool:
	if not st.hero_fits(p.x, p.z):
		return false
	var s := st.struct_at(WorldMap.cell_of(p.x, p.z))
	if s != null and s.alive() and (s.kind == "gate" or s.kind == "cdoor"):
		return false
	return true


func _ring_clear(p: Vector3, foe: GameState.Enemy, who: GameState.Soldier) -> bool:
	var gap := Defs.MELEE_GAP - 0.05
	for other in st.soldiers.values():
		var s: GameState.Soldier = other
		if s == who or not s.alive or s.ring_foe != foe.id:
			continue
		var q := Vector3(foe.pos.x + s.ring_ox, 0.0, foe.pos.z + s.ring_oz)
		if _xz(p, q) < gap:
			return false
	return true


func _begin_soldier(u: GameState.Soldier) -> void:
	if not st.attack_ready(u):
		return
	# Последний шаг на место в схватке мог повернуть бойца боком к противнику.
	if u.kind in ["greatsword", "guardian"]:
		var foe: GameState.Enemy = st.enemies.get(u.target)
		if foe != null:
			_face_soldier(u, foe.pos, 1.0)
	u.attack_t = 0.0
	u.hit_done = false
	u.act_seq += 1


## Летун выше меча — как у героя. Сел или снизился — обычная цель.
func _sword_high(e: GameState.Enemy) -> bool:
	return _flies(e) and e.lift > Defs.SWORD_LIFT


## Направление зафиксировано в начале замаха. Гибель первой цели взмах не отменяет.
func _greatsword_hit(u: GameState.Soldier, spec: Dictionary) -> void:
	var front := Vector3(-sin(u.yaw), 0.0, -cos(u.yaw))
	var damage := float(spec["dmg"]) * _arms_mul(u.kind)
	for foe: GameState.Enemy in st.enemies.values():
		if not foe.field_target() or _sword_high(foe) or not _sword_reaches(u, foe):
			continue
		var to := foe.pos - u.pos
		to.y = 0.0
		if to.dot(front) < Defs.GREATSWORD_FRONT * to.length():
			continue
		_garrison_hit(foe, damage, "sword", u.id)


func _soldier_hit(u: GameState.Soldier, spec: Dictionary) -> void:
	if u.kind == "greatsword":
		_greatsword_hit(u, spec)
		return
	var foe: GameState.Enemy = st.enemies.get(u.target)
	if foe == null or not foe.alive or _sword_high(foe):
		return
	var reach := float(spec["reach"]) + float(Defs.ENEMIES[foe.kind]["r"]) + 0.45
	if _xz(u.pos, foe.pos) <= reach:
		_garrison_hit(foe, float(spec["dmg"]) * _arms_mul(u.kind), "sword", u.id)


## Радиус взмаха больше клетки стены. Не останавливаемся ради недоступной цели.
func _blade_clear(u: GameState.Soldier, foe: GameState.Enemy) -> bool:
	return HeroTechniques._reachable(self, u.pos, foe) and _clear(u.pos, foe.pos, false)


## Меч достаёт. Тот же радиус, с которым солдат начинает замах, без допуска кадра удара.
func _sword_reaches(u: GameState.Soldier, foe: GameState.Enemy) -> bool:
	var reach := float(Defs.SOLDIERS[u.kind]["reach"]) + float(Defs.ENEMIES[foe.kind]["r"])
	return _xz(u.pos, foe.pos) <= reach and (u.kind != "greatsword" or _blade_clear(u, foe))


## Командир не отходит от поста дальше SORTIE_POST. До новой цели должно
## быть свободное место под удар, куда можно дойти, не бросая пост.
func _post_strike(u: GameState.Soldier, foe: GameState.Enemy, post: Vector3) -> bool:
	var spec: Dictionary = Defs.SOLDIERS[u.kind]
	var reach := float(spec["reach"]) + float(Defs.ENEMIES[foe.kind]["r"])
	if _xz(post, foe.pos) > Defs.SORTIE_POST + reach or not _clear_line(u.pos, foe.pos):
		return false
	var spot := _scan_ring(u, foe, spec, 0, true)
	return _xz(post, spot) <= Defs.SORTIE_POST and _clear_line(u.pos, spot)


## Враг ближе aggro к якорю — цель. Уже взятого держат, пока он внутри leash.
## Дальнего не держат, если в агро уже есть враг под мечом: иначе командир на поводке
## места встречи стоит, а мечник уходит к дальней цели мимо того, кто уже в ударе.
## Стоянки сами не ищем. Без радиусов — охрана двора: якорь это площадка.
func _soldier_foe(u: GameState.Soldier, anchor: Vector3, aggro: float = -1.0, leash_r: float = -1.0, guard: Band = null) -> GameState.Enemy:
	if aggro < 0.0:
		aggro = Defs.YARD_AGGRO
	if leash_r < 0.0:
		leash_r = Defs.YARD_LEASH
	var current: GameState.Enemy = st.enemies.get(u.target) if u.target >= 0 else null
	var held: GameState.Enemy = null
	if current != null and current.field_target() and not _sword_high(current) and _xz(current.pos, anchor) <= leash_r:
		if _sword_reaches(u, current):
			return current
		if u.kind != "greatsword" or _blade_clear(u, current):
			held = current
	# Если других целей нет, продолжаем держать направление. Враг уже
	# под мечом по-прежнему важнее того, до кого ещё нужно идти.
	var seek := guard != null and held != null and not _post_strike(u, held, guard.post)
	var reachable: GameState.Enemy = null
	var reachable_d := 1.0e9
	u.target = -1
	var best: GameState.Enemy = null
	var best_d := 1.0e9
	var close: GameState.Enemy = null
	var close_d := 1.0e9
	var g := Defs.GRID
	var reach := int(ceil(aggro / Defs.CELL)) + 1
	var cell := WorldMap.cell_of(anchor.x, anchor.z)
	var cx := cell % g
	var cz := cell / g
	for dz in range(-reach, reach + 1):
		var nz: int = cz + dz
		if nz < 0 or nz >= g:
			continue
		for dx in range(-reach, reach + 1):
			var nx: int = cx + dx
			if nx < 0 or nx >= g:
				continue
			var list: Array = _hash.get(nz * g + nx, [])
			for e: GameState.Enemy in list:
				if not e.field_target() or _sword_high(e):
					continue
				if _xz(e.pos, anchor) >= aggro:
					continue
				var dist := _xz(e.pos, u.pos)
				if u.kind == "greatsword" and dist < best_d and not _blade_clear(u, e):
					continue
				if dist < best_d:
					best_d = dist
					best = e
				if held != null and dist < close_d and _sword_reaches(u, e):
					close_d = dist
					close = e
				elif seek and close == null and e != held and dist < reachable_d and _post_strike(u, e, guard.post):
					reachable_d = dist
					reachable = e
	if held != null and close == null and reachable == null:
		u.target = held.id
		return held
	var pick: GameState.Enemy = best
	if held != null:
		pick = close if close != null else reachable
	if pick != null:
		u.target = pick.id
	return pick


func _step_soldier(u: GameState.Soldier, target: Vector3, speed: float, dt: float, anchor: Vector3, leash: bool, leash_r: float = -1.0) -> void:
	if u.slow > 0.0:
		speed *= maxf(u.slow_mul, 0.05)
	speed *= st.moat_mul(u.pos.x, u.pos.z, false)
	var to := Vector3(target.x - u.pos.x, 0.0, target.z - u.pos.z)
	var dist := to.length()
	if dist < 0.04:
		u.moving = false
		return
	var dir := to / dist
	var step := dir * minf(speed * dt, dist)
	var np := _foot_step(u.pos, step)
	if u.kind != "worker":
		np = st.crater_step(u.pos, np)
	var lim := Defs.YARD_LEASH if leash_r < 0.0 else leash_r
	if leash and _xz(np, anchor) > lim and _xz(np, anchor) >= _xz(u.pos, anchor) - 0.001:
		u.moving = false
		return
	if Vector2(np.x - u.pos.x, np.z - u.pos.z).length_squared() < 0.0000004:
		u.moving = false
		return
	u.pos = Vector3(np.x, st.ground(np.x, np.z), np.z)
	u.yaw = lerp_angle(u.yaw, atan2(-dir.x, -dir.z), minf(10.0 * dt, 1.0))
	u.moving = true


## Ворота и врата цитадели пропускают, как героя: тот же след.
func _foot_step(pos: Vector3, step: Vector3) -> Vector3:
	var ahead := Vector3(pos.x + step.x, pos.y, pos.z + step.z)
	if st.hero_fits(ahead.x, ahead.z):
		return ahead
	if st.hero_fits(pos.x + step.x, pos.z):
		return Vector3(pos.x + step.x, pos.y, pos.z)
	if st.hero_fits(pos.x, pos.z + step.z):
		return Vector3(pos.x, pos.y, pos.z + step.z)
	return pos


func _face_soldier(u: GameState.Soldier, at: Vector3, dt: float) -> void:
	var to := Vector3(at.x - u.pos.x, 0.0, at.z - u.pos.z)
	if to.length() > 0.05:
		u.yaw = lerp_angle(u.yaw, atan2(-to.x, -to.z), minf(12.0 * dt, 1.0))


## Мечник и командир выходят за ворота. У лучника march = false: он остаётся во дворе.
func _marches(u: GameState.Soldier) -> bool:
	return bool(Defs.SOLDIERS[u.kind].get("march", true))


func _shoots(u: GameState.Soldier) -> bool:
	return float(Defs.SOLDIERS[u.kind].get("range", 0.0)) > 0.0


## Прямая пуля, не лук: мушкетёр выходит с мечниками и не стреляет навесом.
func _line_shot(u: GameState.Soldier) -> bool:
	return bool(Defs.SOLDIERS[u.kind].get("line", false))


## Враг вплотную. Летуна над головой не считаем: «подошёл» — это по земле.
func _archer_threat(u: GameState.Soldier) -> GameState.Enemy:
	var best: GameState.Enemy = null
	var best_d := Defs.ARCHER_NEAR
	var g := Defs.GRID
	var cell := WorldMap.cell_of(u.pos.x, u.pos.z)
	var cx := cell % g
	var cz := int(cell / g)
	var reach := int(ceil(Defs.ARCHER_NEAR / Defs.CELL)) + 1
	for dz in range(-reach, reach + 1):
		var nz: int = cz + dz
		if nz < 0 or nz >= g:
			continue
		for dx in range(-reach, reach + 1):
			var nx: int = cx + dx
			if nx < 0 or nx >= g:
				continue
			var list: Array = _hash.get(nz * g + nx, [])
			for e: GameState.Enemy in list:
				if not e.field_target() or e.lift > 1.5:
					continue
				var dist := _xz(e.pos, u.pos)
				if dist >= best_d:
					continue
				best_d = dist
				best = e
	return best


func _archer_retreat(u: GameState.Soldier, spec: Dictionary, dt: float) -> void:
	var via := _yard_via(u, u.slot)
	_step_inside(u, via, float(spec["speed"]), dt)


## Где этот враг будет через t секунд. Идёт — впереди по последнему шагу,
## на скорость из Defs, умноженную на долю. Стоит, бьёт или упёрся — на месте.
## Живая преграда, которую он не пройдёт, обрезает точку. Летун идёт над ней.
func _lead_point(e: GameState.Enemy, t: float) -> Vector3:
	# В замахе, у стены и стоя — точка там, где он сейчас. Идущий — впереди по шагу.
	if t <= 0.0 or not e.moving or e.attack_t >= 0.0 or Defs.AIM_LEAD <= 0.0:
		return e.pos
	var len2 := e.step_x * e.step_x + e.step_z * e.step_z
	if len2 < 0.25:
		return e.pos
	var inv := 1.0 / sqrt(len2)
	var speed := float(Defs.ENEMIES[e.kind]["speed"]) * Defs.AIM_LEAD
	var ahead := speed * t
	if e.slow > 0.0:
		# Лёд может растаять в полёте. Остаток пути враг бежит с обычной скоростью.
		var slowed := minf(t, e.slow)
		ahead = speed * _slow_mul(e) * slowed + speed * (t - slowed)
	var dest := Vector3(e.pos.x + e.step_x * inv * ahead, e.pos.y, e.pos.z + e.step_z * inv * ahead)
	if _flies(e):
		return dest
	return _lead_stop(e, dest)


## Точка упирается в первую клетку, куда этот враг не войдёт.
func _lead_stop(e: GameState.Enemy, dest: Vector3) -> Vector3:
	var climb := String(Defs.ENEMIES[e.kind].get("move", "")) == "climb"
	var dist := _xz(e.pos, dest)
	if dist < 0.2:
		return dest
	var steps := int(dist / 1.0) + 1
	var last := e.pos
	for i in range(1, steps + 1):
		var p := e.pos.lerp(dest, float(i) / float(steps))
		if not _enemy_can_enter(WorldMap.cell_of(p.x, p.z), climb):
			return last
		last = p
	return dest


## Время полёта до точки. Болт — по прямой, валун и стрела — своими формулами.
func _flight_guess(origin: Vector3, at: Vector3, kind: String) -> float:
	if kind in ["bolt", "yard_ball"]:
		var chest_y := st.ground(at.x, at.z) + 0.9
		var gap := Vector3(at.x - origin.x, chest_y - origin.y, at.z - origin.z)
		return gap.length() / float(Defs.WEAPONS["yard_cannon" if kind == "yard_ball" else "ballista"]["speed"])
	var dist := _xz(origin, at)
	if kind == "musket":
		return maxf(dist, 0.5) / Defs.MUSKET_SPEED
	if kind == "boulder":
		return 1.0 + dist / 45.0
	return Defs.ARCHER_FLIGHT + dist * Defs.ARCHER_FLIGHT_M


## Куда целиться, чтобы встретить врага. Два шага, без цикла до сходимости.
## Будущие стрелки зовут её же: kind — arrow, bolt или boulder.
func _aim_ahead(origin: Vector3, e: GameState.Enemy, kind: String) -> Vector3:
	var t := _flight_guess(origin, e.pos, kind)
	var aim := _lead_point(e, t)
	t = _flight_guess(origin, aim, kind)
	return _lead_point(e, t)


## Стрела по дуге в того, кого взяли на замахе. Своих и стены не задевает — это решает падение.
func _loose_archer(u: GameState.Soldier, spec: Dictionary) -> void:
	var origin := u.pos + Vector3(0.0, 1.45, 0.0)
	var foe: GameState.Enemy = st.enemies.get(u.target)
	if u.oath_target >= 0:
		var ally := FireOath.target(self, u)
		if ally != null:
			_send_arrow(u, spec, origin, ally.pos + Vector3.UP, ally.id)
			return
		# За время замаха нити уже сняли. Отдаём стрелу обычной цели.
		if foe == null or not foe.alive:
			foe = _archer_aim(u, u.pos, false)
	if foe == null or not foe.alive or not _shot_hits(foe, "arrow"):
		return
	if _xz(u.pos, foe.pos) > GameState.bow_reach(float(spec["range"]), u.pos.y, foe.pos.y + foe.lift) + 3.0:
		return
	# Замах уже начат, но цель ушла в серое: стрелу не выпускаем. Летящая долетает сама.
	if not st.sight_at(foe.pos.x, foe.pos.z, 1.0 if st.is_night() else 0.0):
		return
	var ahead := _aim_ahead(origin, foe, "arrow")
	var aim := Vector3(ahead.x, st.ground(ahead.x, ahead.z) + 1.0, ahead.z)
	if _flies(foe) and Defs.shot_air("arrow"):
		aim.y += foe.lift
	_send_arrow(u, spec, origin, aim)


func _send_arrow(u: GameState.Soldier, spec: Dictionary, origin: Vector3, aim: Vector3, ally := -1) -> void:
	var shot := _shot("arrow", origin)
	shot.oath_target = ally
	shot.soldier_id = u.id
	shot.from = origin
	shot.to = aim
	var flat := aim - origin
	shot.dir = flat.normalized() if flat.length() > 0.001 else Vector3(0.0, 0.0, -1.0)
	var dist := _xz(origin, aim)
	shot.dur = Defs.ARCHER_FLIGHT + dist * Defs.ARCHER_FLIGHT_M
	shot.arc = Defs.ARCHER_ARC + dist * Defs.ARCHER_ARC_M
	shot.dmg = float(spec["shot"]) * _arms_mul(u.kind)
	shot.foe = false
	HeroMagic.release(self, u, shot)
	_fx("combat_sound", origin, "ally_bow")


## Залп отряда. Враг вплотную — шаг за мечников, прикладом не бьёт и пулю не выпускает.
func _move_musket(u: GameState.Soldier, spec: Dictionary, dt: float) -> void:
	var near := _musket_near(u)
	if near != null and not _musket_covered(u, near):
		u.attack_t = -1.0
		u.hit_done = false
		u.target = -1
		_musket_retreat(u, spec, dt, near)
		return
	if u.attack_t >= 0.0:
		u.attack_t += dt
		u.moving = false
		var aimed: GameState.Enemy = st.enemies.get(u.target)
		if aimed != null and aimed.alive:
			_face_soldier(u, aimed.pos, dt)
		var alen := float(spec["alen"])
		if not u.hit_done and u.attack_t >= alen * float(spec["hit"]):
			u.hit_done = true
			_loose_musket(u, spec)
		if u.attack_t >= alen:
			u.attack_t = -1.0
			u.hit_done = false
			u.cd = float(spec["cd"])
		return
	if _musket_aim(u) != null and _musket_volley_ready(u.squad):
		_musket_begin_volley(u.squad)
		return
	var band: Band = _bands.get(u.squad) as Band
	_musket_travel(u, band, spec, dt)


func _musket_retreat(u: GameState.Soldier, spec: Dictionary, dt: float, foe: GameState.Enemy) -> void:
	var dest := _musket_cover(u, foe)
	_step_soldier(u, dest, float(spec["speed"]), dt, Vector3.ZERO, false)
	_face_soldier(u, foe.pos, dt)


## Точка за ближайшим мечником своего отряда, дальше от врага. Нет мечника — просто назад.
func _musket_cover(u: GameState.Soldier, foe: GameState.Enemy) -> Vector3:
	var shield: GameState.Soldier = null
	var best := 1.0e9
	for other in st.soldiers.values():
		var mate: GameState.Soldier = other
		if mate == u or not mate.alive or mate.squad != u.squad:
			continue
		if mate.kind not in Defs.SWORD_ROLES:
			continue
		var dist := _xz(mate.pos, u.pos)
		if dist >= best:
			continue
		best = dist
		shield = mate
	var back := u.pos - foe.pos
	var from := u.pos
	if shield != null:
		from = shield.pos
		back = shield.pos - foe.pos
	if back.length() < 0.2:
		back = Vector3(0.0, 0.0, -1.0)
	back = back.normalized()
	var gap := Defs.MUSKET_BACK if shield != null else 3.0
	var p := from + back * gap
	p.y = st.ground(p.x, p.z)
	if not st.hero_fits(p.x, p.z):
		p = from + back * 1.1
		p.y = st.ground(p.x, p.z)
	return p


## Мечник стоит между мушкетёром и этим врагом — стрелять можно из-за его спины.
func _musket_covered(u: GameState.Soldier, foe: GameState.Enemy) -> bool:
	var mine := _xz(u.pos, foe.pos)
	for other in st.soldiers.values():
		var mate: GameState.Soldier = other
		if mate == u or not mate.alive or mate.squad != u.squad:
			continue
		if mate.kind not in Defs.SWORD_ROLES:
			continue
		if _xz(mate.pos, foe.pos) + 0.8 > mine:
			continue
		if _seg_dist(u.pos, foe.pos, mate.pos) > 1.6:
			continue
		return true
	return false


func _musket_near(u: GameState.Soldier) -> GameState.Enemy:
	var best: GameState.Enemy = null
	var best_d := Defs.MUSKET_NEAR
	var g := Defs.GRID
	var cell := WorldMap.cell_of(u.pos.x, u.pos.z)
	var cx := cell % g
	var cz := int(cell / g)
	var reach := int(ceil(Defs.MUSKET_NEAR / Defs.CELL)) + 1
	for dz in range(-reach, reach + 1):
		var nz: int = cz + dz
		if nz < 0 or nz >= g:
			continue
		for dx in range(-reach, reach + 1):
			var nx: int = cx + dx
			if nx < 0 or nx >= g:
				continue
			var list: Array = _hash.get(nz * g + nx, [])
			for e: GameState.Enemy in list:
				if not e.field_target() or e.lift > 1.5:
					continue
				var dist := _xz(e.pos, u.pos)
				if dist >= best_d:
					continue
				best_d = dist
				best = e
	return best


## Ближайший видимый враг, до которого прямая пуля доходит, не упираясь в стену.
func _musket_aim(u: GameState.Soldier) -> GameState.Enemy:
	var reach := float(Defs.SOLDIERS[u.kind]["range"])
	var origin := u.pos + Vector3(0.0, 1.45, 0.0)
	var best: GameState.Enemy = null
	var best_d := reach
	var night := 1.0 if st.is_night() else 0.0
	for e in st.enemies.values():
		var foe: GameState.Enemy = e
		if not foe.field_target() or not _shot_hits(foe, "musket"):
			continue
		var dist := _xz(u.pos, foe.pos)
		if dist > reach or dist < 0.4:
			continue
		if dist > best_d and not _fire_marks.has(foe.id):
			continue
		if not st.sight_at(foe.pos.x, foe.pos.z, night):
			continue
		var chest := Vector3(foe.pos.x, st.ground(foe.pos.x, foe.pos.z) + 1.0, foe.pos.z)
		if _flies(foe):
			chest.y += foe.lift
		if _shot_line(origin, chest, -1) <= 1.0:
			continue
		best_d = dist
		best = foe
		if _fire_marks.has(foe.id):
			break
	return best


## Все, кто может выстрелить, готовы в этот тик. Кто отходит или без цели — залп не держит.
func _musket_volley_ready(squad: int) -> bool:
	var any := false
	for other in st.soldiers.values():
		var man: GameState.Soldier = other
		if not man.alive or man.web_left > 0.0 or man.squad != squad or not _line_shot(man):
			continue
		var near := _musket_near(man)
		if near != null and not _musket_covered(man, near):
			continue
		if _musket_aim(man) == null:
			continue
		any = true
		if man.cd > 0.0 or man.attack_t >= 0.0:
			return false
	return any


func _musket_begin_volley(squad: int) -> void:
	for other in st.soldiers.values():
		var man: GameState.Soldier = other
		if not man.alive or man.web_left > 0.0 or man.squad != squad or not _line_shot(man):
			continue
		if man.cd > 0.0 or man.attack_t >= 0.0:
			continue
		var near := _musket_near(man)
		if near != null and not _musket_covered(man, near):
			continue
		var foe := _musket_aim(man)
		if foe == null:
			continue
		man.target = foe.id
		man.attack_t = 0.0
		man.hit_done = false
		man.act_seq += 1
		man.moving = false
		_face_soldier(man, foe.pos, 1.0)


## Пуля летит по прямой дальше первой цели и гаснет о стену. Своих этот выстрел не метит.
func _loose_musket(u: GameState.Soldier, spec: Dictionary) -> void:
	var foe: GameState.Enemy = st.enemies.get(u.target)
	if foe == null or not foe.alive or not _shot_hits(foe, "musket"):
		foe = _musket_aim(u)
	if foe == null:
		return
	var near := _musket_near(u)
	if near != null and not _musket_covered(u, near):
		return
	if _xz(u.pos, foe.pos) > float(spec["range"]) + 1.5:
		return
	var origin := u.pos + Vector3(0.0, 1.45, 0.0)
	var ahead := _aim_ahead(origin, foe, "musket")
	var dir := Vector3(ahead.x - origin.x, 0.0, ahead.z - origin.z)
	if _flies(foe) and Defs.shot_air("musket"):
		var aim := Vector3(ahead.x, st.ground(ahead.x, ahead.z) + 1.0 + foe.lift, ahead.z)
		dir = aim - origin
	if dir.length() < 0.2:
		return
	dir = dir.normalized()
	var reach := float(spec["range"])
	var chest := origin + dir * minf(_xz(origin, ahead), reach)
	if _shot_line(origin, chest, -1) <= 1.0:
		return
	var shot := _shot("musket", origin)
	shot.soldier_id = u.id
	shot.dir = dir
	shot.speed = Defs.MUSKET_SPEED
	shot.dur = reach / Defs.MUSKET_SPEED
	shot.dmg = float(spec["shot"]) * _arms_mul(u.kind)
	shot.pierce = int(spec["pierce"])
	shot.foe = false
	shot.from = origin
	shot.to = origin + dir * reach
	_fx("combat_sound", origin, "musket_fire")


## С отрядом — за шеренгой мечников. Без вылазки — на своё место у казармы.
func _musket_travel(u: GameState.Soldier, band: Band, spec: Dictionary, dt: float) -> void:
	var dest := u.slot
	if band != null and band.mode == "out" and band.leader != null:
		dest = _musket_rank(u, band)
	if _xz(u.pos, dest) <= 0.45:
		u.moving = false
		return
	# По двору прямая до своей казармы и до командира упирается в цитадель. Поле отряда
	# здесь не проводник: оно ведёт к цели вылазки, и мушкетёры уходят к воротам без
	# мечников, а командир их ждёт. Внутри стен — дворовой обход, как у лучников.
	if st.inside_walls(u.pos) and (_xz(u.pos, dest) >= 16.0 or not _clear_line(u.pos, dest)):
		_step_inside(u, _yard_via(u, dest), float(spec["speed"]), dt)
		return
	var via := dest
	var home_last := band != null and band.mode == "back" and _xz(u.pos, dest) <= 10.0
	var far := _xz(u.pos, dest) >= 16.0 or not _clear_line(u.pos, dest)
	if far and not home_last and band != null and band.mode != "yard":
		via = _field_aim(band, u.pos)
	var was := u.pos
	_step_soldier(u, via, float(spec["speed"]), dt, Vector3.ZERO, false)
	if _xz(u.pos, was) < 0.001 and _xz(via, dest) > 0.2 and _clear_line(u.pos, dest):
		_step_soldier(u, dest, float(spec["speed"]), dt, Vector3.ZERO, false)


## При большом заказе крайние не должны сами останавливать командира
## за пределом SORTIE_WAIT. Короткая шеренга остаётся по центру.
func _rank_point(leader: GameState.Soldier, index: int, n: int, back: float, fwd: Vector3 = Vector3.ZERO) -> Vector3:
	var col := index % Defs.SORTIE_COLUMNS
	var row := int(index / Defs.SORTIE_COLUMNS)
	var width := mini(Defs.SORTIE_COLUMNS, n - row * Defs.SORTIE_COLUMNS)
	var lateral := (float(col) - float(width - 1) * 0.5) * Defs.SORTIE_FORM_SIDE
	if fwd == Vector3.ZERO:
		fwd = Vector3(-sin(leader.yaw), 0.0, -cos(leader.yaw))
	var right := Vector3(fwd.z, 0.0, -fwd.x)
	var p := leader.pos - fwd * (back + row * Defs.SORTIE_ROW_GAP) + right * lateral
	p.y = st.ground(p.x, p.z)
	return p


func _musket_rank(u: GameState.Soldier, band: Band) -> Vector3:
	var leader: GameState.Soldier = band.leader
	if leader == null:
		return u.slot
	var index := 0
	for i in band.guns.size():
		if band.guns[i] == u:
			index = i
			break
	return _rank_point(leader, index, band.guns.size(), Defs.SORTIE_FORM_BACK + Defs.MUSKET_BACK)


## Попадание только по врагу, который к падению ещё у точки прицела.
## Высота летуна здесь не режет: это уже решило _shot_hits.
func _land_archer(s: GameState.Shot) -> void:
	if s.oath_target >= 0:
		var ally: GameState.Soldier = st.soldiers.get(s.oath_target)
		var saved := s.enchant == "fire" and ally != null and ally.alive and ally.web_left > 0.0 and _xz(ally.pos, s.to) <= Defs.ARCHER_HIT
		if saved:
			BroodWeb.burn(self, ally, s.owner)
		if st.is_night() and s.enchant != "":
			_tally.volley_land(s.enchant, saved)
		return
	var hit := false
	var primary: GameState.Enemy = null
	var nearest := INF
	for e in st.enemies.values():
		var foe: GameState.Enemy = e
		if not foe.alive or not _shot_hits(foe, s.kind):
			continue
		var dist := _xz(foe.pos, s.to)
		if dist > Defs.ARCHER_HIT:
			continue
		if s.enchant != "" and dist < nearest:
			primary = foe
			nearest = dist
		_garrison_hit(foe, s.dmg, "arrow", s.soldier_id)
		hit = true
	# В круг попадания могут войти несколько врагов. Чары срабатывают один раз,
	# после обычного урона по всем, чтобы не отнять у лучника добивание.
	if s.enchant != "" and st.is_night():
		_tally.volley_land(s.enchant, hit)
	if primary != null:
		HeroMagic.hit(self, s.owner, s.enchant, primary, true)
	if not hit:
		_fx("stick", s.to, "arrow")


## Пост: до подножия, дальше площадка. Орудие — по двору; вышка — полем к основанию снаружи; шпиль — как вышка, но из двора.
func _move_crew(u: GameState.Soldier, spec: Dictionary, dt: float) -> void:
	var tower := st.structs[u.crew]
	var watch := tower.kind == "watchtower"
	var spire := tower.kind == "mage_tower"
	var beside := (not watch) and (not spire) and tower.user >= 0
	var shoot := watch or spire or beside
	if shoot and u.attack_t >= 0.0:
		u.attack_t += dt
		u.moving = false
		var alen := float(spec["alen"])
		if not u.hit_done and u.attack_t >= alen * float(spec["hit"]):
			u.hit_done = true
			if u.kind == "mage":
				_loose_mage(u, spec)
			elif tower.kind == "watchtower" and tower.tier >= 2:
				# Самострел куплен: лук молчит, даже если вышка в этот миг уже не цела.
				if st.watch_bow(tower):
					_loose_watch_bow(u, tower)
			else:
				_loose_archer(u, spec)
		if u.attack_t >= alen:
			u.attack_t = -1.0
			u.hit_done = false
			u.target = -1
			# На вышке у самострела своя пауза. На шпиле — обычная перезарядка мага.
			# У орудия рядом с героем cd не ставим, как раньше.
			if watch and u.kind != "mage" and tower.tier >= 2:
				u.cd = Defs.WATCH_BOW_CD
			elif watch or spire:
				u.cd = float(spec["cd"])
		u.pos = _crew_perch(tower, beside)
		return
	if u.attack_t >= 0.0:
		u.attack_t = -1.0
		u.hit_done = false
		u.target = -1
	if _crew_reached(u, tower):
		u.pos = _crew_perch(tower, beside)
		u.moving = false
		if watch or spire:
			if u.kind == "mage":
				_crew_mage(u, spec)
			elif st.watch_bow(tower):
				_crew_watch_bow(u, tower)
			else:
				_crew_bow(u, spec)
		elif beside:
			_crew_bow(u, spec)
		else:
			var fwd := GameState.struct_forward(tower)
			u.yaw = atan2(-fwd.x, -fwd.z)
			_crew_weapon(u, tower)
		return
	var foot := _crew_foot(tower)
	u.moving = true
	_face_soldier(u, foot, dt)
	if _xz(u.pos, foot) <= float(spec["speed"]) * dt + 0.28:
		u.pos = Vector3(foot.x, st.ground(foot.x, foot.z), foot.z)
		return
	if watch:
		_worker_travel(u, foot, dt)
		return
	var via := _yard_via(u, foot)
	_step_inside(u, via, float(spec["speed"]), dt)


func _crew_reached(u: GameState.Soldier, tower: GameState.Struct) -> bool:
	if u.pos.y >= tower.top - 0.75 and _xz(u.pos, tower.pos) < 3.0:
		return true
	# Под машиной земля непроходима: до внутреннего подножия шаг не доходит, орудие молчит.
	if tower.weapon != "" and _xz(u.pos, tower.pos) <= 2.4:
		return true
	var foot := _crew_foot(tower)
	if tower.kind == "watchtower":
		return _xz(u.pos, foot) <= 2.2
	return st.inside_walls(u.pos) and _xz(u.pos, foot) <= 2.2


## Подножие: у орудия — с внутренней стороны двора; у вышки — рядом с основанием снаружи.
func _crew_foot(tower: GameState.Struct) -> Vector3:
	if tower.kind == "field_gun":
		for step: int in YardSites.STEP:
			var p := WorldMap.cell_center(tower.cells[0] + step)
			if st.yards.in_yard(p) and st.hero_fits(p.x, p.z):
				return p
	if tower.kind == "gun_platform":
		for step: int in YardSites.STEP:
			for side in [0, -1, 1]:
				var cell := tower.cells[4] + step * 2 + int(side) * (Defs.GRID if absi(step) == 1 else 1)
				var p := WorldMap.cell_center(cell)
				if st.yards.in_yard(p) and st.hero_fits(p.x, p.z):
					return p
	if tower.kind == "watchtower":
		return _watch_foot(tower)
	var inward := Vector3(-tower.pos.x, 0.0, -tower.pos.z)
	if inward.length() < 0.1:
		inward = Vector3(0.0, 0.0, -1.0)
	inward = inward.normalized()
	var side := Vector3(-inward.z, 0.0, inward.x)
	var dists: Array[float] = [4.2, 2.8, 5.6, 7.0]
	for dist in dists:
		var p := tower.pos + inward * dist
		if _inside_stand(p.x, p.z):
			return Vector3(p.x, st.ground(p.x, p.z), p.z)
		var signs: Array[float] = [-1.0, 1.0]
		for sign in signs:
			var q := p + side * 2.2 * sign
			if _inside_stand(q.x, q.z):
				return Vector3(q.x, st.ground(q.x, q.z), q.z)
	return Vector3(0.0, st.ground(0.0, 0.0), 0.0)


## Точка у ног вышки, куда дозорный подходит перед подъёмом.
func _watch_foot(tower: GameState.Struct) -> Vector3:
	var toward := Vector3(-tower.pos.x, 0.0, -tower.pos.z)
	if toward.length() < 0.1:
		toward = Vector3(0.0, 0.0, -1.0)
	toward = toward.normalized()
	var side := Vector3(-toward.z, 0.0, toward.x)
	var dists: Array[float] = [3.2, 4.4, 2.4, 5.6]
	for dist in dists:
		var p := tower.pos + toward * dist
		if st.hero_fits(p.x, p.z):
			return Vector3(p.x, st.ground(p.x, p.z), p.z)
		var signs: Array[float] = [-1.0, 1.0]
		for sign in signs:
			var q := p + side * 2.0 * sign
			if st.hero_fits(q.x, q.z):
				return Vector3(q.x, st.ground(q.x, q.z), q.z)
	var fall := tower.pos + toward * 3.2
	return Vector3(fall.x, st.ground(fall.x, fall.z), fall.z)


## Центр площадки. Когда герой встал к орудию — сдвиг вдоль стены, чтобы не встать в него.
## Шпиль выше крыши: top башни — кристалл, маг стоит на палубе над ним.
func _crew_perch(tower: GameState.Struct, aside: bool) -> Vector3:
	if tower.kind == "mage_tower":
		return Vector3(tower.pos.x, Defs.MAGE_SPIRE_TOP, tower.pos.z)
	var p := Vector3(tower.pos.x, tower.top, tower.pos.z)
	if not aside:
		return p
	var along := 1.0 if tower.pos.x <= 0.0 else -1.0
	if absf(tower.pos.z) > absf(tower.pos.x):
		p.x += Defs.CREW_ASIDE * along
	else:
		p.z += Defs.CREW_ASIDE * along
	return p


## Лучник на вышке с самострелом. Маг сюда не заходит: он колдует своим кодом.
func _crew_watch_bow(u: GameState.Soldier, tower: GameState.Struct) -> void:
	if u.cd > 0.0 or u.attack_t >= 0.0:
		return
	var foe := _watch_bow_target(tower)
	if foe == null:
		return
	u.target = foe.id
	u.attack_t = 0.0
	u.hit_done = false
	_face_soldier(u, foe.pos, 1.0)


## Живой враг волны с самым большим запасом жизней на дороге этой вышки, в обзоре и в дальности.
## Равный запас — ближний. Чужая дорога, лагерь и туман не цель.
func _watch_bow_target(tower: GameState.Struct) -> GameState.Enemy:
	var best: GameState.Enemy = null
	var best_hp := -1.0
	var best_d := 1.0e9
	var night := 1.0 if st.is_night() else 0.0
	for e: GameState.Enemy in st.enemies.values():
		if not _watch_bow_fits(tower, e, night):
			continue
		if _fire_marks.has(e.id):
			return e
		var dist := _xz(tower.pos, e.pos)
		var take := best == null or e.hp > best_hp + 0.01
		if not take and absf(e.hp - best_hp) <= 0.01 and dist < best_d:
			take = true
		if not take:
			continue
		best = e
		best_hp = e.hp
		best_d = dist
	return best


func _watch_bow_fits(tower: GameState.Struct, e: GameState.Enemy, night: float) -> bool:
	if e == null or not e.field_target():
		return false
	if not st.on_watch_road(tower, e.pos.x, e.pos.z):
		return false
	if not st.sight_at(e.pos.x, e.pos.z, night):
		return false
	return _xz(tower.pos, e.pos) <= Defs.WATCH_BOW_RANGE


## Один прямой болт. Упреждение по своей скорости, не по баллисте замка. Пробивания и разлёта нет.
func _loose_watch_bow(u: GameState.Soldier, tower: GameState.Struct) -> void:
	var night := 1.0 if st.is_night() else 0.0
	var foe: GameState.Enemy = st.enemies.get(u.target)
	if not _watch_bow_fits(tower, foe, night):
		foe = _watch_bow_target(tower)
	if foe == null:
		return
	var origin := u.pos + Vector3(0.0, 1.45, 0.0)
	var guess := maxf(_xz(origin, foe.pos), 0.5) / Defs.WATCH_BOW_SPEED
	var ahead := _lead_point(foe, guess)
	guess = maxf(_xz(origin, ahead), 0.5) / Defs.WATCH_BOW_SPEED
	ahead = _lead_point(foe, guess)
	var aim := Vector3(ahead.x, st.ground(ahead.x, ahead.z) + 1.0, ahead.z)
	if _flies(foe) and Defs.shot_air("bolt"):
		aim.y = st.ground(ahead.x, ahead.z) + 1.0 + foe.lift
	var dir := aim - origin
	if dir.length() < 0.2:
		return
	dir = dir.normalized()
	var shot := _shot("bolt", origin)
	shot.soldier_id = u.id
	shot.dir = dir
	shot.speed = Defs.WATCH_BOW_SPEED
	shot.dur = Defs.WATCH_BOW_RANGE / Defs.WATCH_BOW_SPEED
	shot.dmg = Defs.WATCH_BOW_DMG
	shot.pierce = 1
	shot.radius = 0.0
	shot.foe = false
	shot.launch = tower.id
	shot.owner = -1
	_fx("combat_sound", origin, "watch_bow")


func _crew_bow(u: GameState.Soldier, spec: Dictionary) -> void:
	if u.cd > 0.0 or u.attack_t >= 0.0:
		return
	var reach := float(spec["range"])
	var best: GameState.Enemy = null
	var best_d := 1.0e9
	var night := 1.0 if st.is_night() else 0.0
	for e: GameState.Enemy in st.enemies.values():
		if not e.field_target():
			continue
		if not st.sight_at(e.pos.x, e.pos.z, night):
			continue
		var dist := _xz(u.pos, e.pos)
		if dist > GameState.bow_reach(reach, u.pos.y, e.pos.y + e.lift) or e.pos.y - st.ground(e.pos.x, e.pos.z) > Defs.SHOT_LIFT:
			continue
		if dist > best_d and not _fire_marks.has(e.id):
			continue
		best_d = dist
		best = e
		if _fire_marks.has(e.id):
			break
	if best == null:
		return
	u.target = best.id
	u.attack_t = 0.0
	u.hit_done = false
	_face_soldier(u, best.pos, 1.0)


## Маг на вышке: шар по толпе, иначе заморозка по самому дорогому — как во дворе, без шага.
func _crew_mage(u: GameState.Soldier, spec: Dictionary) -> void:
	if u.cd > 0.0 or u.attack_t >= 0.0:
		return
	var crowd := _mage_crowd(u, spec)
	var peril := _mage_peril(u, spec)
	if crowd.x < 1.0e7:
		_face_soldier(u, crowd, 1.0)
	elif peril != null:
		_face_soldier(u, peril.pos, 1.0)
	if u.ball <= 0.0 and crowd.x < 1.0e7:
		u.spell = "ball"
		u.aim_pos = crowd
		u.target = -1
		u.attack_t = 0.0
		u.hit_done = false
		return
	if u.frost <= 0.0 and peril != null:
		u.spell = "frost"
		u.target = peril.id
		u.attack_t = 0.0
		u.hit_done = false


## Ночью и только пока герой не у орудия. Цель уже с разбросом, стреляет тот же код, что у героя.
func _crew_weapon(u: GameState.Soldier, tower: GameState.Struct) -> void:
	if st.phase != "night" or tower.user >= 0 or tower.cd > 0.0 or tower.hot_until > st.time or tower.weapon == "":
		return
	var marks: Array = _crew_mark(tower)
	if marks.is_empty():
		return
	var at: Vector3 = marks[0]
	_face_soldier(u, at, 1.0)
	_loose_weapon(tower, at, -1, Defs.CREW_CD, u.id, marks)


func _crew_mark(tower: GameState.Struct) -> Array:
	if tower.weapon == "ballista" or tower.weapon in Defs.CANNONS:
		return _crew_mark_bolt(tower)
	if tower.weapon == "catapult":
		return _crew_mark_stone(tower)
	return []


## Ближайший враг волны, до которого болт долетает. Разброс — поворот направления.
func _crew_mark_bolt(tower: GameState.Struct) -> Array:
	var cannon := tower.weapon in Defs.CANNONS
	var origin := st.cannon_origin(tower) if cannon else Vector3(tower.pos.x, tower.top + 1.5, tower.pos.z)
	var best: GameState.Enemy = null
	var best_aim := Vector3.ZERO
	var best_y := 0.0
	var reach := st.gun_range(tower)
	var best_d := reach
	var night := 1.0 if st.is_night() else 0.0
	for e: GameState.Enemy in st.enemies.values():
		if not e.field_target():
			continue
		var dist := _xz(origin, e.pos)
		if dist > reach or dist < 0.5:
			continue
		if dist > best_d and not _fire_marks.has(e.id):
			continue
		if not st.sight_at(e.pos.x, e.pos.z, night):
			continue
		var aim := _aim_ahead(origin, e, "yard_ball" if cannon else "bolt")
		if cannon and (_xz(origin, aim) < Defs.WEAPONS[tower.weapon].min or _xz(origin, aim) > reach):
			continue
		var chest := Vector3(aim.x, st.ground(aim.x, aim.z) + 0.9, aim.z)
		if _flies(e) and Defs.shot_air("bolt"):
			chest.y = _bolt_chest_y(aim, e)
		if cannon:
			chest.y = _bolt_chest_y(aim, e)
			if st.cannon_line(origin, chest, tower.id) <= 1.0:
				continue
		elif _shot_line(origin, chest, tower.id) <= 1.0:
			continue
		best_d = dist
		best = e
		best_aim = aim
		best_y = chest.y
		if _fire_marks.has(e.id):
			break
	if best == null:
		return []
	var flat := Vector3(best_aim.x - origin.x, 0.0, best_aim.z - origin.z)
	if flat.length() < 0.5:
		return []
	var ang := deg_to_rad(rng.randf_range(-Defs.CREW_SPREAD, Defs.CREW_SPREAD))
	flat = flat.rotated(Vector3.UP, ang)
	# Высоту летуна берём в той же точке, что и при проверке препятствий.
	# У наземной цели по-прежнему важен рельеф под точкой с разбросом.
	return [origin + flat, best_y] if cannon or _flies(best) else [origin + flat]


## Враг, вокруг которого в радиусе взрыва больше всего других врагов волны. Свои выстрел не отменяют.
## Упреждение — общая точка на время полёта валуна, и только если она остаётся в вилке дальности.
## Много своих у точки — сдвиг дальше за врага или в сторону; врага всё ещё задеваем.
func _crew_mark_stone(tower: GameState.Struct) -> Array:
	var w: Dictionary = Defs.WEAPONS["catapult"]
	var origin := Vector3(tower.pos.x, tower.top + 1.5, tower.pos.z)
	var lo := float(w["min"])
	var hi := st.weapon_range(tower.weapon)
	var radius := float(w["radius"])
	var foes: Array[GameState.Enemy] = []
	var night := 1.0 if st.is_night() else 0.0
	for e: GameState.Enemy in st.enemies.values():
		if not e.field_target():
			continue
		if not st.sight_at(e.pos.x, e.pos.z, night):
			continue
		if _flies(e) and e.lift > Defs.SWORD_LIFT and not Defs.shot_air("boulder"):
			continue
		var dist := _xz(origin, e.pos)
		if dist < lo or dist > hi:
			continue
		foes.append(e)
	if foes.is_empty():
		return []
	var best: GameState.Enemy = null
	var best_n := -1
	var best_d := 1.0e9
	for e: GameState.Enemy in foes:
		var n := 0
		for other: GameState.Enemy in foes:
			if _xz(e.pos, other.pos) <= radius:
				n += 1
		var dist := _xz(origin, e.pos)
		if n > best_n or (n == best_n and dist < best_d):
			best_n = n
			best_d = dist
			best = e
	var aim := _aim_ahead(origin, best, "boulder")
	var led_d := _xz(origin, aim)
	if led_d < lo or led_d > hi:
		aim = best.pos
	aim = _crew_stone_nudge(origin, aim, best, lo, hi, radius)
	var scatter := rng.randf() * Defs.CREW_SCATTER
	var ang := rng.randf() * TAU
	aim += Vector3(cos(ang) * scatter, 0.0, sin(ang) * scatter)
	return [aim]


## Сколько своих людей накроет взрыв в точке — те же, кого бьёт _splash_own_people.
func _crew_own_near(at: Vector3, radius: float) -> int:
	var n := 0
	for h: GameState.Hero in st.heroes.values():
		if not h.alive or h.mount >= 0:
			continue
		if _xz(h.pos, at) <= radius:
			n += 1
	if st.soldiers.is_empty():
		return n
	for u: GameState.Soldier in st.soldiers.values():
		if not u.alive or u.hidden or st.on_platform(u) or _griffin_high(u):
			continue
		if _xz(u.pos, at) <= radius:
			n += 1
	return n


## Если у aim своих ≥ own, ищет точку дальше за врагом или сбоку: врага задевает, своих меньше.
## Удачной нет — aim как был (молчание хуже слабого френдли).
func _crew_stone_nudge(origin: Vector3, aim: Vector3, foe: GameState.Enemy, lo: float, hi: float, radius: float) -> Vector3:
	var w: Dictionary = Defs.WEAPONS["catapult"]
	var need := int(w["own"])
	var shift := float(w["shift"])
	var base_n := _crew_own_near(aim, radius)
	if base_n < need:
		return aim
	var forward := Vector3(aim.x - origin.x, 0.0, aim.z - origin.z)
	if forward.length() < 0.5:
		return aim
	forward = forward.normalized()
	var side := Vector3(-forward.z, 0.0, forward.x)
	# От центра своих: битва обычно со стороны замка, уводим взрыв за врага.
	var cx := 0.0
	var cz := 0.0
	var cn := 0
	for h: GameState.Hero in st.heroes.values():
		if not h.alive or h.mount >= 0:
			continue
		if _xz(h.pos, aim) > radius:
			continue
		cx += h.pos.x
		cz += h.pos.z
		cn += 1
	if not st.soldiers.is_empty():
		for u: GameState.Soldier in st.soldiers.values():
			if not u.alive or u.hidden or st.on_platform(u) or _griffin_high(u):
				continue
			if _xz(u.pos, aim) > radius:
				continue
			cx += u.pos.x
			cz += u.pos.z
			cn += 1
	var away := forward
	if cn > 0:
		var mid := Vector3(cx / float(cn), 0.0, cz / float(cn))
		var push := Vector3(aim.x - mid.x, 0.0, aim.z - mid.z)
		if push.length() > 0.3:
			away = push.normalized()
	var dirs: Array[Vector3] = [
		forward,
		(forward + side * 0.55).normalized(),
		(forward - side * 0.55).normalized(),
		(forward + side).normalized(),
		(forward - side).normalized(),
		away,
		(away + side * 0.4).normalized(),
		(away - side * 0.4).normalized(),
		side,
		-side,
	]
	var best := aim
	var best_n := base_n
	for dir: Vector3 in dirs:
		if dir.length() < 0.3:
			continue
		dir = dir.normalized()
		for t: float in [1.0, 0.75, 0.5, 0.3]:
			var p := aim + dir * (shift * t)
			var flat := Vector3(p.x - origin.x, 0.0, p.z - origin.z)
			var d := flat.length()
			if d < 0.5:
				continue
			if d < lo or d > hi:
				p = origin + flat * (clampf(d, lo, hi) / d)
				p.y = aim.y
			if _xz(p, foe.pos) > radius:
				continue
			var n := _crew_own_near(p, radius)
			if n < best_n:
				best_n = n
				best = p
	return best


## Живой командир вывел отряд: стрелки идут к той же стене. Куда встать — решает _archer_spot.
func _band_out(band: Band) -> bool:
	if band == null or band.mode != "out":
		return false
	var leader: GameState.Soldier = band.leader
	if leader == null or not leader.alive or leader.kind != "commander":
		return false
	return not st.inside_walls(band.post)


func _move_archer(u: GameState.Soldier, spec: Dictionary, dt: float) -> void:
	if u.oath_target >= 0 and u.ladder < 0:
		var ally := FireOath.target(self, u)
		if ally != null:
			_face_soldier(u, ally.pos, dt)
			u.moving = false
			u.target = -1
			_begin_soldier(u)
			return
	var band: Band = _bands.get(u.squad) as Band
	var post := u.slot
	var anchor := u.slot
	var from_pad := true
	if u.home >= 0 and u.home < st.structs.size():
		anchor = st.muster_point(st.structs[u.home])
	var ordered := st.bow_side >= 0 and _at_bow_front(u)
	if _stone_alert and u.kind in ["archer", "longbow"]:
		# Если цель уже в досягаемости, не теряем время на спуск.
		# Иначе возвращаемся на площадку двора. Сам приказ сохраняется.
		anchor = st.sanctuary.pos
		from_pad = false
		if u.ladder < 0 and (_feet_up(u) or st.inside_walls(u.pos)):
			var threat := _archer_aim(u, anchor, false)
			if threat != null and (not _feet_up(u) or st._outer_wall_at(u.pos.x, u.pos.z) != null):
				post = u.pos
	elif ordered:
		const SIDES := [Vector3.BACK, Vector3.FORWARD, Vector3.RIGHT, Vector3.LEFT]
		anchor = SIDES[st.bow_side] * Defs.WALL
		post = _bow_place(u, anchor, true)
		from_pad = false
	elif _band_out(band):
		post = _archer_spot(u, band)
		anchor = band.post
		from_pad = false
	# На площадке высота берётся из позиции. Вдоль верха — только к посту той же стороны.
	# Пролом, ворота и чужая сторона — вниз к кромке, как раньше. Мечники сюда не заходят.
	if _post_high(post):
		if not _at_raised(u, post):
			u.bow_post = -1
			_approach_raised(u, post, float(spec["speed"]), dt)
			return
		u.pos = post
		u.bow_post = st._outer_wall_at(post.x, post.z).id
		u.moving = false
	elif u.ladder >= 0 or _feet_up(u):
		u.bow_post = -1
		_leave_wall(u, float(spec["speed"]), dt)
		return
	elif not from_pad:
		pass
	elif not st.inside_walls(u.pos):
		# Снаружи (за воротами после ночи). Закрытая клетка стены — на открытую кромку, иначе поле не шагает.
		if _xz(u.pos, u.slot) > Defs.ARCHER_AT:
			_archer_home_out(u, dt)
			return
	if u.kind == "mage":
		_move_mage(u, spec, dt, post)
		return
	var in_place := _xz(u.pos, post) <= Defs.ARCHER_AT
	if in_place and st.attack_ready(u):
		_bows_ready += 1
	var foe := _archer_aim(u, anchor, from_pad, in_place)
	if foe != null and in_place:
		_face_soldier(u, foe.pos, dt)
		u.moving = false
		u.target = foe.id
		_begin_soldier(u)
		return
	if _post_high(post):
		var out := _outward(post)
		_face_soldier(u, post + out * 4.0, dt)
		u.moving = false
		return
	var via := _yard_via(u, post)
	_step_inside(u, via, float(spec["speed"]), dt)


## Домой снаружи стен: с закрытой клетки стены — на кромку двора один раз, дальше поле через ворота.
func _archer_home_out(u: GameState.Soldier, dt: float) -> void:
	var cell := WorldMap.cell_of(u.pos.x, u.pos.z)
	if not _friend_open_cell(cell):
		var foot := _wall_foot(u.pos)
		if _inside_stand(foot.x, foot.z):
			u.pos = foot
			u.moving = true
			return
		var hop := _friend_goal_cell(u.pos)
		if hop >= 0 and _friend_open_cell(hop):
			var ctr := WorldMap.cell_center(hop)
			u.pos = Vector3(ctr.x, st.ground(ctr.x, ctr.z), ctr.z)
			u.moving = true
			return
	_worker_travel(u, u.slot, dt)


## Ноги выше двора. Пока так, шаг по земле посадил бы фигуру в толщу стены.
func _feet_up(u: GameState.Soldier) -> bool:
	return u.pos.y > st.ground(u.pos.x, u.pos.z) + 1.5


func _post_high(post: Vector3) -> bool:
	return post.y > st.ground(post.x, post.z) + 2.0


func _at_raised(u: GameState.Soldier, post: Vector3) -> bool:
	return u.ladder < 0 and u.pos.distance_squared_to(post) < 0.000001


## Пока ноги не на площадке, боец привязан к одному пролёту. Даже после
## отзыва у самой земли его ещё нельзя отдать орудию или увести в бой.
func _ladder_step(u: GameState.Soldier, wall: GameState.Struct, up: bool, dt: float) -> void:
	var lip := st.ladder_end(wall, true)
	var foot := st.ladder_end(wall, false)
	var deck := Vector3(wall.pos.x, lip.y, wall.pos.z)
	var goal := deck if up else foot
	if up and u.pos.y < lip.y - 0.001:
		goal = lip
	elif not up and u.pos.y >= lip.y - 0.001 and u.pos.distance_squared_to(lip) > 0.000001:
		goal = lip
	var speed := Defs.LADDER_SPEED
	if u.slow > 0.0:
		speed *= maxf(u.slow_mul, 0.05)
	_face_soldier(u, goal if st.is_stair_wall(wall) else u.pos - st._wall_inward(wall), dt)
	u.pos = u.pos.move_toward(goal, speed * dt)
	u.moving = true
	var end := deck if up else foot
	u.ladder = -1 if u.pos.distance_squared_to(end) <= 0.000001 else wall.id


func _leave_wall(u: GameState.Soldier, speed: float, dt: float) -> void:
	if u.ladder >= 0:
		_ladder_step(u, st.structs[u.ladder], false, dt)
		return
	var wall := st.struct_at(WorldMap.cell_of(u.pos.x, u.pos.z))
	if wall != null and wall.kind == "wall":
		var access := st.ladder_access(wall)
		if access == wall:
			_ladder_step(u, wall, false, dt)
			return
		if access != null and wall.alive():
			var landing := access.pos
			landing.y = st.ground(landing.x, landing.z) + st._wall_deck(access)
			if _step_wall_top(u, landing, speed, dt):
				return
	# При перестройке стены в ворота или утрате опоры отходим к свободной кромке.
	var p := u.pos
	if absf(p.x) > absf(p.z):
		p.x = signf(p.x) * Defs.WALL
	else:
		p.z = signf(p.z) * Defs.WALL
	u.pos = u.pos.move_toward(_wall_foot(p), Defs.LADDER_SPEED * dt)
	u.moving = true


## С чужой стены сначала спускаемся у прежнего поста. Снаружи, как и
## раньше, заходим через ворота, а не пытаемся залезть со стороны поля.
func _approach_raised(u: GameState.Soldier, post: Vector3, speed: float, dt: float) -> void:
	var wall := st._outer_wall_at(post.x, post.z)
	var access := st.ladder_access(wall) if wall != null else null
	if u.ladder >= 0:
		var current := st.structs[u.ladder]
		_ladder_step(u, current, access == current, dt)
		return
	if _feet_up(u):
		if not _step_wall_top(u, post, speed, dt):
			_leave_wall(u, speed, dt)
		return
	if access == null:
		u.moving = false
		return
	var foot := st.ladder_end(access, false)
	if not st.inside_walls(u.pos):
		_approach_from_out(u, foot, dt)
	elif u.pos.distance_squared_to(foot) < 0.000001:
		_ladder_step(u, access, true, dt)
	elif _xz(u.pos, foot) <= 0.3:
		u.pos = u.pos.move_toward(foot, speed * dt)
		u.moving = true
	else:
		_step_inside(u, _yard_via(u, foot), speed, dt)


## Живую кладку проверяем до цели: у пролома развернуться к лестнице надо
## заранее, иначе боец будет по кругу идти на край и возвращаться на стену.
func _step_wall_top(u: GameState.Soldier, post: Vector3, speed: float, dt: float) -> bool:
	var here := st._outer_wall_at(u.pos.x, u.pos.z)
	var there := st._outer_wall_at(post.x, post.z)
	if here == null or there == null or st.ring_side(here) != st.ring_side(there):
		return false
	var dist := here.pos.distance_to(there.pos)
	var axis := here.pos.direction_to(there.pos)
	var offset := Defs.CELL * 2.0
	while offset < dist:
		var p := here.pos + axis * offset
		if st._outer_wall_at(p.x, p.z) == null:
			return false
		offset += Defs.CELL * 2.0
	var np := u.pos.move_toward(post, speed * dt)
	var nxt := st._outer_wall_at(np.x, np.z)
	if nxt == null:
		return false
	# Между ярусами высоту набираем постепенно, даже на стыке двух клеток.
	var deck := st.ground(np.x, np.z) + st._wall_deck(nxt)
	np.y = move_toward(u.pos.y, deck, Defs.LADDER_SPEED * dt)
	u.pos = np
	u.moving = true
	_face_soldier(u, post, dt)
	return true


## Снаружи к кромке площадки. Закрытую клетку сменяем на открытую за стеной, дальше через ворота.
func _approach_from_out(u: GameState.Soldier, foot: Vector3, dt: float) -> void:
	var cell := WorldMap.cell_of(u.pos.x, u.pos.z)
	if not _friend_open_cell(cell):
		var hop := _open_out_cell(u.pos)
		if hop >= 0:
			var ctr := WorldMap.cell_center(hop)
			u.pos = Vector3(ctr.x, st.ground(ctr.x, ctr.z), ctr.z)
			u.moving = true
			return
	_worker_travel(u, foot, dt)


## Ближайшая открытая клетка снаружи стен. Во двор сквозь кладку не прыгаем.
func _open_out_cell(pos: Vector3) -> int:
	var g := Defs.GRID
	var cell := WorldMap.cell_of(pos.x, pos.z)
	var cx := cell % g
	var cz := int(cell / g)
	var best := -1
	var best_d := 1.0e9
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
				if not _friend_open_cell(n):
					continue
				var ctr := WorldMap.cell_center(n)
				if st.inside_walls(ctr):
					continue
				var dist := _xz(ctr, pos)
				if dist < best_d:
					best_d = dist
					best = n
		if best >= 0:
			return best
	return best


## Точка во дворе у этого сегмента, откуда стрелок поднимается. Наружу двора не выбирается.
func _wall_foot(post: Vector3) -> Vector3:
	var inward := -_outward(post)
	if inward.length() < 0.5:
		inward = Vector3(0.0, 0.0, -1.0)
	var dist := 2.4
	while dist <= 6.0:
		var p := post + inward * dist
		if _inside_stand(p.x, p.z):
			return Vector3(p.x, st.ground(p.x, p.z), p.z)
		dist += 1.2
	var fall := post + inward * 4.0
	return Vector3(fall.x, st.ground(fall.x, fall.z), fall.z)


## Маг идёт на то же место у стены, что лучник, и оттуда кидает заклинания.
## Шар — если рядом стоят двое и больше. Заморозка — по самому дорогому из оставшихся.
func _move_mage(u: GameState.Soldier, spec: Dictionary, dt: float, post: Vector3) -> void:
	if _xz(u.pos, post) > Defs.ARCHER_AT:
		var via := _yard_via(u, post)
		_step_inside(u, via, float(spec["speed"]), dt)
		return
	u.moving = false
	var crowd := _mage_crowd(u, spec)
	var peril := _mage_peril(u, spec)
	if crowd.x < 1.0e7:
		_face_soldier(u, crowd, dt)
	elif peril != null:
		_face_soldier(u, peril.pos, dt)
	if u.cd > 0.0 or u.attack_t >= 0.0:
		return
	if u.ball <= 0.0 and crowd.x < 1.0e7:
		u.spell = "ball"
		u.aim_pos = crowd
		u.target = -1
		_begin_soldier(u)
		return
	if u.frost <= 0.0 and peril != null:
		u.spell = "frost"
		u.target = peril.id
		_begin_soldier(u)


func _loose_mage(u: GameState.Soldier, spec: Dictionary) -> void:
	if u.spell == "ball":
		_loose_ball(u, spec)
		u.ball = float(spec["ball_cd"])
	elif u.spell == "frost":
		_loose_frost(u, spec)
		u.frost = float(spec["frost_cd"])
	u.spell = ""


## Точка в толпе: центр кучки, где в радиусе шара стоят хотя бы двое. Нет толпы — x далеко за картой.
func _mage_crowd(u: GameState.Soldier, spec: Dictionary) -> Vector3:
	var splash := float(spec["splash"])
	var foes := _mage_foes(u, spec, true)
	var best := Vector3(1.0e8, 0.0, 0.0)
	var best_n := 1
	var best_d := 1.0e9
	for foe: GameState.Enemy in foes:
		var n := 0
		var sx := 0.0
		var sz := 0.0
		for other: GameState.Enemy in foes:
			if _xz(foe.pos, other.pos) > splash:
				continue
			n += 1
			sx += other.pos.x
			sz += other.pos.z
		if n < 2:
			continue
		var aim := Vector3(sx / float(n), 0.0, sz / float(n))
		var dist := _xz(u.pos, aim)
		if n > best_n or (n == best_n and dist < best_d):
			best_n = n
			best_d = dist
			best = aim
	return best


## Самый опасный — с самой большой ценой в ночном бюджете. При равной цене ближе к камню души.
func _mage_peril(u: GameState.Soldier, spec: Dictionary) -> GameState.Enemy:
	var best: GameState.Enemy = null
	var best_cost := -1.0
	var best_near := 1.0e9
	var stone := st.sanctuary.pos
	for foe: GameState.Enemy in _mage_foes(u, spec, false):
		var cost := float(Defs.ENEMIES[foe.kind]["cost"])
		var near := _xz(foe.pos, stone)
		if cost < best_cost or (cost == best_cost and near >= best_near):
			continue
		best = foe
		best_cost = cost
		best_near = near
	return best


## Двор — range мага. Шпиль — дальше, тем же шаром и той же заморозкой.
func _mage_range(u: GameState.Soldier, spec: Dictionary) -> float:
	if st.on_post(u) and u.crew >= 0 and u.crew < st.structs.size():
		var tower := st.structs[u.crew]
		if tower.kind == "mage_tower":
			return Defs.MAGE_SPIRE_RANGE
	return float(spec["range"])


## ground — шар достаёт только тех, кого достал бы навес. Заморозка берёт и летуна в воздухе.
func _mage_foes(u: GameState.Soldier, spec: Dictionary, ground: bool) -> Array[GameState.Enemy]:
	var reach := _mage_range(u, spec)
	var night := 1.0 if st.is_night() else 0.0
	var out: Array[GameState.Enemy] = []
	for e in st.enemies.values():
		var foe: GameState.Enemy = e
		if not foe.field_target():
			continue
		if ground and not _shot_hits(foe, "fireball"):
			continue
		if _xz(foe.pos, u.pos) > reach:
			continue
		if not st.sight_at(foe.pos.x, foe.pos.z, night):
			continue
		out.append(foe)
	return out


func _loose_ball(u: GameState.Soldier, spec: Dictionary) -> void:
	var aim := u.aim_pos
	var night := 1.0 if st.is_night() else 0.0
	if _xz(u.pos, aim) > _mage_range(u, spec) + 3.0:
		return
	if not st.sight_at(aim.x, aim.z, night):
		return
	var origin := u.pos + Vector3(0.0, 1.55, 0.0)
	var to := Vector3(aim.x, st.ground(aim.x, aim.z) + 0.5, aim.z)
	var shot := _shot("fireball", origin)
	shot.soldier_id = u.id
	shot.from = origin
	shot.to = to
	var flat := to - origin
	shot.dir = flat.normalized() if flat.length() > 0.001 else Vector3(0.0, 0.0, -1.0)
	var dist := _xz(origin, to)
	shot.dur = Defs.ARCHER_FLIGHT + dist * Defs.ARCHER_FLIGHT_M
	shot.arc = Defs.ARCHER_ARC + dist * Defs.ARCHER_ARC_M
	shot.dmg = float(spec["shot"])
	shot.radius = float(spec["splash"])
	shot.foe = false
	_fx("combat_cast", origin, "mage_fire")


func _loose_frost(u: GameState.Soldier, spec: Dictionary) -> void:
	var foe: GameState.Enemy = st.enemies.get(u.target)
	if foe == null or not foe.alive:
		foe = _mage_peril(u, spec)
	if foe == null:
		return
	var night := 1.0 if st.is_night() else 0.0
	if _xz(u.pos, foe.pos) > _mage_range(u, spec) + 1.5:
		return
	if not st.sight_at(foe.pos.x, foe.pos.z, night):
		return
	if foe.slow < float(spec["slow_time"]):
		foe.helpers[u.id] = true
	foe.slow = maxf(foe.slow, float(spec["slow_time"]))
	# Видимый импульс: chill уже на цели, шар только для глаз (и сети через shots).
	var origin := u.pos + Vector3(0.0, 1.55, 0.0)
	var to := foe.pos + Vector3(0.0, 1.1, 0.0)
	var shot := _shot("frost", origin)
	shot.from = origin
	shot.to = to
	var flat := to - origin
	shot.dir = flat.normalized() if flat.length() > 0.001 else Vector3(0.0, 0.0, -1.0)
	var dist := _xz(origin, to)
	shot.dur = 0.22 + dist / 55.0
	shot.arc = 1.2 + dist * 0.02
	shot.foe = false
	_fx("combat_cast", origin, "mage_frost")


## Снаружи — ближайшие к месту встречи. Враг уже во дворе важнее. С площадки мерим от неё.
func _archer_aim(u: GameState.Soldier, anchor: Vector3, from_pad: bool, count_targets := false) -> GameState.Enemy:
	var marked: GameState.Enemy = null
	var reach := float(Defs.SOLDIERS[u.kind]["range"])
	var origin := anchor if from_pad and u.kind != "longbow" else u.pos
	origin.y = u.pos.y
	if count_targets:
		u.bow_origin = origin
	var best: GameState.Enemy = null
	var best_priority := -1
	var best_d := 1.0e9
	var night := 1.0 if st.is_night() else 0.0
	for e in st.enemies.values():
		var foe: GameState.Enemy = e
		if not st.bow_target(foe, origin, reach, night):
			continue
		if _stone_alert and _xz(foe.pos, st.sanctuary.pos) > Defs.STONE_ALERT:
			continue
		# Считаем в том же проходе, с теми же проверками высоты, дальности и тумана.
		if count_targets:
			_bow_targets[foe.id] = true
		if marked != null:
			continue
		if _stone_alert:
			var near := _xz(foe.pos, st.sanctuary.pos)
			if near < best_d:
				best = foe
				best_d = near
			continue
		if _fire_marks.has(foe.id) and _xz(foe.pos, u.pos) <= GameState.bow_reach(reach, u.pos.y, foe.pos.y + foe.lift):
			if not count_targets:
				return foe
			marked = foe
			continue
		# Запрос отряда выше специализации. Среди равных важнее прорвавшиеся во двор.
		var priority := int(st.inside_walls(foe.pos))
		if u.kind == "longbow" and (foe.kind == "banner_orc" or Defs.ENEMIES[foe.kind]["role"] in Defs.LONGBOW_PRIORITY):
			priority += 2
		var dist := _xz(foe.pos, anchor)
		if priority < best_priority or (priority == best_priority and dist >= best_d):
			continue
		best = foe
		best_priority = priority
		best_d = dist
	return marked if marked != null else best


func _update_bow_status() -> void:
	var status := Vector2i(_bows_ready, _bow_targets.size())
	if status != st.bow_status:
		_emit(["bow_status", status])


## Живые сегменты второго яруса этой стороны, ближние к месту встречи — первыми.
func _side_platforms(side: int, near: Vector3) -> Array[GameState.Struct]:
	var list: Array[GameState.Struct] = []
	for s: GameState.Struct in st.structs:
		if s.kind != "wall" or s.tier < 2 or not s.alive():
			continue
		if _side_of(s.pos) != side or st.ladder_access(s) == null:
			continue
		list.append(s)
	list.sort_custom(func(a: GameState.Struct, b: GameState.Struct) -> bool:
		var da := Vector2(a.pos.x - near.x, a.pos.z - near.z).length()
		var db := Vector2(b.pos.x - near.x, b.pos.z - near.z).length()
		if absf(da - db) > 0.05:
			return da < db
		return a.id < b.id
	)
	return list


## Место стрелка у стены отряда. Живой второй ярус — площадка сегмента, по одному, ближние к месту встречи.
## Сегментов меньше, чем стрелков — остальные остаются в прежней шеренге во дворе.
func _archer_spot(u: GameState.Soldier, band: Band) -> Vector3:
	return _bow_place(u, band.post, false)


## Маг следует за своим командиром. Если пришёл к выбранной стене,
## делит с лучниками общий строй и не занимает ту же площадку дважды.
func _at_bow_front(u: GameState.Soldier) -> bool:
	if u.kind != "mage":
		return true
	var band: Band = _bands.get(u.squad)
	return _band_out(band) and _side_of(band.post) == st.bow_side


func _bow_place(u: GameState.Soldier, anchor: Vector3, ordered: bool) -> Vector3:
	var mates: Array[GameState.Soldier] = []
	for other in st.soldiers.values():
		var mate: GameState.Soldier = other
		if not _archer_splits(mate) or (mate.web_left > 0.0 and mate.bow_post >= 0):
			continue
		if ordered:
			if _at_bow_front(mate):
				mates.append(mate)
		elif mate.squad == u.squad and (st.bow_side < 0 or mate.kind == "mage"):
			mates.append(mate)
	mates.sort_custom(func(a: GameState.Soldier, b: GameState.Soldier) -> bool: return a.slot_i < b.slot_i or (a.slot_i == b.slot_i and a.id < b.id))
	var index := 0
	for i in mates.size():
		if mates[i] == u:
			index = i
			break
	var side := _side_of(anchor)
	var key := Vector3(anchor.x, -1.0 if ordered else float(u.squad), anchor.z)
	var plats: Array[GameState.Struct]
	if _decks_this_step.has(key):
		plats = _decks_this_step[key]
	else:
		plats = _side_platforms(side, anchor)
		# При смене приказа связанный стрелок остаётся на прежней площадке.
		for held: GameState.Soldier in st.soldiers.values():
			if held.web_left > 0.0 and held.bow_post >= 0:
				plats.erase(st.structs[held.bow_post])
		# Выживший продолжает прикрывать отряд с занятого поста. Иначе
		# из-за потери соседа он мог обойти ворота и пропустить ответный залп.
		var occupied := {}
		for i in mini(mates.size(), plats.size()):
			var held := mates[i].bow_post
			if held < 0 or occupied.has(held):
				continue
			var j := plats.find(st.structs[held])
			if j < 0:
				continue
			var spare := plats[i]
			plats[i] = plats[j]
			plats[j] = spare
			occupied[held] = true
		_decks_this_step[key] = plats
	if index < plats.size():
		var seg: GameState.Struct = plats[index]
		return Vector3(seg.pos.x, st.ground(seg.pos.x, seg.pos.z) + Defs.WALL2_TOP, seg.pos.z)
	var along := anchor.x if side <= 1 else anchor.z
	# Длинный строй заворачивает вторым рядом, не уходит за угол стены.
	var columns := 1 + int(32.0 / Defs.ARCHER_GAP)
	var row := int(index / columns)
	var width := mini(columns, mates.size() - row * columns)
	var mid := float(width - 1) * 0.5
	var half := Defs.ARCHER_GAP * mid
	along = clampf(along, -16.0 + half, 16.0 - half)
	var at := along + (float(index % columns) - mid) * Defs.ARCHER_GAP
	var depth := Defs.WALL - 1.0 - Defs.ARCHER_INSET - float(row) * Defs.SORTIE_ROW_GAP
	var p := Vector3.ZERO
	if side == 0:
		p = Vector3(at, 0.0, depth)
	elif side == 1:
		p = Vector3(at, 0.0, -depth)
	elif side == 2:
		p = Vector3(depth, 0.0, at)
	else:
		p = Vector3(-depth, 0.0, at)
	if not _inside_stand(p.x, p.z):
		p = _archer_free(side, p)
	p.y = st.ground(p.x, p.z)
	return p


func _archer_free(side: int, p: Vector3) -> Vector3:
	var axis_x := side <= 1
	var shifts: Array[float] = [2.0, -2.0, 4.0, -4.0, 6.0, -6.0]
	for delta in shifts:
		var q := p
		if axis_x:
			q.x += delta
		else:
			q.z += delta
		if _inside_stand(q.x, q.z):
			return q
	return p


func _inside_stand(x: float, z: float) -> bool:
	if not st.inside_walls(Vector3(x, 0.0, z)):
		return false
	return st.hero_fits(x, z)


func _step_inside(u: GameState.Soldier, target: Vector3, speed: float, dt: float) -> void:
	if u.slow > 0.0:
		speed *= maxf(u.slow_mul, 0.05)
	speed *= st.moat_mul(u.pos.x, u.pos.z, false)
	var to := Vector3(target.x - u.pos.x, 0.0, target.z - u.pos.z)
	var dist := to.length()
	if dist < 0.28:
		u.moving = false
		return
	var dir := to / dist
	var step := dir * minf(speed * dt, dist)
	var was := u.pos
	var np := _foot_inside(was, step)
	if _xz(np, was) < 0.001:
		var side := Vector3(-dir.z, 0.0, dir.x) * speed * dt
		np = _foot_inside(was, side)
		if _xz(np, was) < 0.001:
			np = _foot_inside(was, -side)
	if _xz(np, was) < 0.001:
		u.moving = false
		return
	np = st.crater_step(was, np)
	u.pos = Vector3(np.x, st.ground(np.x, np.z), np.z)
	var face := Vector3(u.pos.x - was.x, 0.0, u.pos.z - was.z)
	if face.length() > 0.001:
		u.yaw = lerp_angle(u.yaw, atan2(-face.x, -face.z), minf(10.0 * dt, 1.0))
	u.moving = true


## Шаг только по двору: клетка ворот уже снаружи линии стен, и лучник на неё не встаёт.
func _foot_inside(pos: Vector3, step: Vector3) -> Vector3:
	if _inside_stand(pos.x + step.x, pos.z + step.z):
		return Vector3(pos.x + step.x, pos.y, pos.z + step.z)
	if _inside_stand(pos.x + step.x, pos.z):
		return Vector3(pos.x + step.x, pos.y, pos.z)
	if _inside_stand(pos.x, pos.z + step.z):
		return Vector3(pos.x, pos.y, pos.z + step.z)
	return pos


func _clear_inside(a: Vector3, b: Vector3) -> bool:
	var dist := _xz(a, b)
	if dist < 0.2:
		return true
	var steps := int(dist / 0.7) + 1
	for i in range(1, steps + 1):
		var p := a.lerp(b, float(i) / float(steps))
		if not _inside_stand(p.x, p.z):
			return false
	return true


## Прямой шаг, если двор чист. Иначе клетка поля, которое не выходит за стены.
func _yard_via(u: GameState.Soldier, dest: Vector3) -> Vector3:
	if _xz(u.pos, dest) <= 8.0 and _clear_inside(u.pos, dest):
		return dest
	var goal := _yard_goal_cell(dest)
	var rec: Dictionary = _yard_paths.get(u.id, {})
	var same := not rec.is_empty() and int(rec.get("goal", -2)) == goal
	var fresh := same and st.time - float(rec.get("at", -999.0)) < 1.0
	if not fresh:
		if _heavy:
			if same:
				return _yard_step(rec, u.pos, dest)
			return dest
		_heavy = true
		var t0 := Time.get_ticks_usec()
		var field := _dial_yard(goal, WorldMap.cell_of(u.pos.x, u.pos.z))
		_us_path = maxi(_us_path, Time.get_ticks_usec() - t0)
		rec = {"goal": goal, "at": st.time, "field": field}
		_yard_paths[u.id] = rec
	return _yard_step(rec, u.pos, dest)


func _yard_step(rec: Dictionary, pos: Vector3, dest: Vector3) -> Vector3:
	var field: PackedInt32Array = rec["field"]
	if field.is_empty():
		return dest
	var cell := WorldMap.cell_of(pos.x, pos.z)
	if cell < 0 or cell >= field.size() or field[cell] >= INF:
		var hop := _escape_cell(field, cell)
		if hop >= 0:
			return WorldMap.cell_center(hop)
		return dest
	var nxt := _yard_next(field, cell)
	if nxt < 0:
		return dest
	return WorldMap.cell_center(nxt)


func _yard_open_cell(cell: int) -> bool:
	if cell < 0 or cell >= Defs.GRID * Defs.GRID:
		return false
	var p := WorldMap.cell_center(cell)
	if not st.inside_walls(p):
		return false
	return st.hero_can_enter(cell) and not st.node_blocks(cell)


func _yard_goal_cell(p: Vector3) -> int:
	var g := Defs.GRID
	var cell := WorldMap.cell_of(p.x, p.z)
	if _yard_open_cell(cell):
		return cell
	var cx := cell % g
	var cz := int(cell / g)
	var best := -1
	var best_d := 1.0e9
	for rad in range(1, 6):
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
				if not _yard_open_cell(n):
					continue
				var ctr := WorldMap.cell_center(n)
				var dist := _xz(ctr, p)
				if dist < best_d:
					best_d = dist
					best = n
		if best >= 0:
			return best
	return cell


func _yard_next(field: PackedInt32Array, cell: int) -> int:
	var g := Defs.GRID
	var cx := cell % g
	var cz := int(cell / g)
	var best := -1
	var best_v := field[cell]
	var best_diag := true
	for k in 8:
		var dx := int(STEP_X[k])
		var dz := int(STEP_Z[k])
		var nx: int = cx + dx
		var nz: int = cz + dz
		if nx < 0 or nz < 0 or nx >= g or nz >= g:
			continue
		var n := nz * g + nx
		var v := field[n]
		if v >= INF or v > best_v:
			continue
		var diag := dx != 0 and dz != 0
		if diag and (field[cz * g + nx] >= INF or field[nz * g + cx] >= INF):
			continue
		if v == best_v and (best < 0 or not best_diag or diag):
			continue
		best_v = v
		best = n
		best_diag = diag
	return best


## Шаги до места у стены. Только клетки двора, обрыв вскоре после клетки лучника.
func _dial_yard(goal: int, home: int) -> PackedInt32Array:
	var g := Defs.GRID
	var n := g * g
	var dist := PackedInt32Array()
	dist.resize(n)
	dist.fill(INF)
	if goal < 0 or goal >= n or not _yard_open_cell(goal):
		return dist
	var q := PackedInt32Array()
	q.resize(n)
	var qh := 0
	var qt := 0
	dist[goal] = 0
	q[qt] = goal
	qt += 1
	var limit := INF
	while qh < qt:
		var c := q[qh]
		qh += 1
		if dist[c] > limit:
			break
		var cx := c % g
		var cz := int(c / g)
		var base := dist[c] + 1
		for k in 8:
			var dx := int(STEP_X[k])
			var dz := int(STEP_Z[k])
			var nx: int = cx + dx
			var nz: int = cz + dz
			if nx < 0 or nz < 0 or nx >= g or nz >= g:
				continue
			var nc := nz * g + nx
			if dist[nc] < INF or not _yard_open_cell(nc):
				continue
			if dx != 0 and dz != 0:
				if not _yard_open_cell(cz * g + nx) or not _yard_open_cell(nz * g + cx):
					continue
			dist[nc] = base
			if qt >= q.size():
				break
			q[qt] = nc
			qt += 1
		if home >= 0 and home < n and dist[home] < INF and limit == INF:
			limit = dist[home] + 4
	return dist


## Площадка своего отряда. Лучник и работяга живут не в казарме мечников — у них одна площадка.
func _yard_squad(u: GameState.Soldier) -> int:
	if u.squad <= 0 or u.home < 0 or u.home >= st.structs.size():
		return 0
	if st.structs[u.home].kind != "barracks_sword":
		return 0
	return u.squad


func _on_yard(u: GameState.Soldier) -> bool:
	if u.home < 0 or u.home >= st.structs.size():
		return false
	return _xz(u.pos, st.muster_point(st.structs[u.home], _yard_squad(u))) <= 8.0


func _is_leader(u: GameState.Soldier) -> bool:
	if u.home < 0 or u.home >= st.structs.size():
		return false
	var info: Dictionary = Defs.STRUCT.get(st.structs[u.home].kind, {})
	if not info.has("train"):
		return false
	var roster: Array = info["train"]
	# Один вид в списке — рядовые без командира. Иначе лучник перехватил бы отряд.
	if roster.size() < 2:
		return false
	return u.kind == String(roster[0])


func _wave_pending() -> bool:
	if not _queue.is_empty() or not _buried.is_empty():
		return true
	for e in st.enemies.values():
		var foe: GameState.Enemy = e
		if foe.alive and foe.camp < 0:
			return true
	return false


## Ближайший живой враг волны уже во дворе. Его важнее любого направления.
func _intruder(from: Vector3, avoid: int) -> GameState.Enemy:
	var best: GameState.Enemy = null
	var best_d := 1.0e9
	for e in st.enemies.values():
		var foe: GameState.Enemy = e
		if not foe.alive or foe.camp >= 0 or foe.retreat or foe.id == avoid or _sword_high(foe) or not st.inside_walls(foe.pos):
			continue
		var dist := _xz(foe.pos, from)
		if dist < best_d:
			best_d = dist
			best = foe
	return best


## Направление поста — как в BASES (юг, запад, восток, север).
## Боец мог обойти угол с другой базы, его lane для строя волны не меняем.
func _post_dir(at: Vector3) -> int:
	const BY_SIDE := [0, 3, 2, 1]
	return BY_SIDE[_side_of(at)]


## Расстояние до ближайшей точки квадратной стены. Если здесь есть целое
## наружное кольцо, штурм начнётся у него. За углом учитываем обе координаты.
func _front_gap(at: Vector3) -> float:
	var edge := Defs.WALL
	var x := clampf(at.x, -Defs.RING, Defs.RING)
	var z := clampf(at.z, -Defs.RING, Defs.RING)
	if x != at.x or z != at.z:
		var s := st.struct_at(WorldMap.cell_of(x, z))
		if s != null and s.blocks and s.alive() and s.kind in ["rwall", "rgate"]:
			edge = Defs.RING
	return Vector2(maxf(absf(at.x) - edge, 0.0), maxf(absf(at.z) - edge, 0.0)).length()


## Общий расчёт для обоих командиров. До первого живого противника
## остаётся прежняя подготовка по весу очереди.
func _band_fronts(siege: Array[GameState.Enemy]) -> Dictionary[int, Front]:
	var fronts: Dictionary[int, Front] = {}
	for e: GameState.Enemy in st.enemies.values():
		if not e.alive or e.camp >= 0 or e.retreat or _tail_of.has(e.id) or _sword_high(e) or st.inside_walls(e.pos):
			continue
		var at := e.pos
		var contact := _ring_at(at) <= 0.0
		# В перезарядке между ударами цель ещё актуальна. На ходу это уже старое назначение.
		if e.target_struct >= 0 and (e.attack_t >= 0.0 or (e.cd > 0.0 and not e.moving)):
			var s := st.structs[e.target_struct]
			if s.camp < 0 and s.blocks and s.alive() and WALLISH.has(s.kind):
				contact = true
				at = s.pos
				if e.kind == "cannon" and e.cannon_fired:
					siege.append(e)
		var dir_i := _post_dir(at)
		var eta := 0.0 if contact else _front_gap(at) / (float(Defs.ENEMIES[e.kind]["speed"]) * _slow_mul(e))
		var front: Front = fronts.get(dir_i)
		if front == null:
			front = Front.new()
			fronts[dir_i] = front
		if eta < front.eta:
			front.eta = eta
			front.at = at
	return fronts


func _front_choice(fronts: Dictionary[int, Front], cur: int, avoid: int) -> int:
	var best := -1
	for i: int in fronts:
		if i == avoid and fronts.size() > 1:
			continue
		if best < 0 or fronts[i].eta < fronts[best].eta:
			best = i
	if cur != avoid and fronts.has(cur):
		var soon := fronts[best].eta
		var own := fronts[cur].eta
		# Удар или прорыв (ноль) важнее даже очень близкого подхода.
		if own == soon or (soon > 0.0 and own <= soon + Defs.SORTIE_ETA_MARGIN):
			return cur
	return best


func _dir_pool() -> Array:
	if st.wave_dirs.is_empty():
		return range(Defs.BASES.size())
	return st.wave_dirs


func _lane_of(pos: Vector3) -> int:
	var best := 0
	var best_d := 1.0e20
	for d in _dir_pool():
		var i := int(d)
		var dist := _xz(pos, _base_gate(i))
		if dist < best_d:
			best_d = dist
			best = i
	return best


## Живые и ещё не вышедшие. Тяжёлого считаем по цене, не по головам.
## Направление запоминаем при первом счёте: у стены ближайший вход уже врёт.
func _dir_weights() -> PackedFloat32Array:
	var w := PackedFloat32Array()
	w.resize(Defs.BASES.size())
	w.fill(0.0)
	for e in st.enemies.values():
		var foe: GameState.Enemy = e
		if not foe.alive or foe.camp >= 0:
			continue
		if foe.lane < 0:
			if st.inside_walls(foe.pos):
				continue
			foe.lane = _lane_of(foe.pos)
		if foe.lane >= 0 and foe.lane < w.size():
			w[foe.lane] += float(Defs.ENEMIES[foe.kind]["cost"])
	for item in _queue:
		var q: Dictionary = item
		if q.has("flank"):
			break  # Отряды узнают о резерве вместе с дозором.
		var lane := int(q.get("lane", -1))
		if lane < 0:
			var at: Vector3 = q["pos"]
			lane = _lane_of(at)
		if lane < 0 or lane >= w.size():
			continue
		w[lane] += float(Defs.ENEMIES[String(q["kind"])]["cost"])
	return w


func _best_dir(weights: PackedFloat32Array) -> int:
	var best := -1
	var best_w := 0.0
	for d in _dir_pool():
		var i := int(d)
		if i < 0 or i >= weights.size():
			continue
		if weights[i] > best_w:
			best_w = weights[i]
			best = i
	return best


## Пустое своё меняем сразу. Чужое — только если заметно тяжелее, иначе отряд дёргается.
func _keep_dir(cur: int, weights: PackedFloat32Array) -> int:
	var best := _best_dir(weights)
	if cur < 0 or cur >= weights.size() or weights[cur] <= 0.001:
		return best
	if best >= 0 and best != cur and weights[best] >= weights[cur] * Defs.SORTIE_BIAS:
		return best
	return cur


## Второй отряд берёт самое тяжёлое из направлений, которые не занял первый.
## Своего не бросает, пока другое не станет заметно тяжелее. Нет иных врагов — идёт за первым.
func _keep_dir_rest(cur: int, weights: PackedFloat32Array, avoid: int) -> int:
	var masked := PackedFloat32Array()
	masked.resize(weights.size())
	for i in weights.size():
		masked[i] = 0.0 if i == avoid else weights[i]
	var best := _best_dir(masked)
	if best < 0:
		return avoid if avoid >= 0 else _keep_dir(cur, weights)
	if cur < 0 or cur >= weights.size() or cur == avoid or weights[cur] <= 0.001:
		return best
	if best != cur and weights[best] >= weights[cur] * Defs.SORTIE_BIAS:
		return best
	return cur


## То же направление, но вдоль стены: два отряда не встают в одну точку.
func _meet_aside(meet: Vector3, dir_i: int) -> Vector3:
	var spawn: Vector3 = _base_gate(dir_i)
	var out := _outward(spawn)
	var along := Vector3(-out.z, 0.0, out.x)
	var dist := Defs.SORTIE_ASIDE
	while dist <= Defs.SORTIE_ASIDE + 8.0:
		for raw in [1.0, -1.0]:
			var sign := float(raw)
			var p := meet + along * sign * dist
			p.y = st.ground(p.x, p.z)
			if st.inside_walls(p) or not st.hero_fits(p.x, p.z):
				continue
			if _xz(p, meet) < 4.0:
				continue
			return p
		dist += 2.0
	var fallback := meet + along * Defs.SORTIE_ASIDE
	fallback.y = st.ground(fallback.x, fallback.z)
	return fallback


## Кто из стрелков двора делится между отрядами. Расчёт орудия сюда не входит:
## он закреплён за башней и к стене с отрядом не идёт. Маг за ворота тоже не ходит.
func _archer_splits(u: GameState.Soldier) -> bool:
	return u.alive and u.kind in ["archer", "longbow", "mage"] and not st.on_post(u)


func _commanded_squads() -> Array[int]:
	var has0 := false
	var has1 := false
	for u: GameState.Soldier in st.soldiers.values():
		if not u.alive or not _is_leader(u):
			continue
		if u.squad == 0:
			has0 = true
		elif u.squad == 1:
			has1 = true
	var out: Array[int] = []
	if has0:
		out.append(0)
	if has1:
		out.append(1)
	return out


## Разница больше одного — переводим лишних, и только их. Уже поровну — никого не трогаем,
## иначе лучник каждый тик бегал бы от стены к стене.
func _assign_archers() -> void:
	var led := _commanded_squads()
	if led.is_empty():
		return
	_assign_split("archer", led)
	_assign_split("longbow", led)
	_assign_split("musketeer", led)


## Лучники и мушкетёры делятся между отрядами порознь: у каждого свой счёт.
func _assign_split(kind: String, led: Array[int]) -> void:
	var archers: Array[GameState.Soldier] = []
	var bow_bias := 0
	for u: GameState.Soldier in st.soldiers.values():
		if u.alive and u.kind == kind and not st.on_post(u):
			archers.append(u)
		elif kind == "longbow" and u.alive and u.kind == "archer" and not st.on_post(u):
			bow_bias += 1 if u.squad == 0 else -1
	if archers.is_empty():
		return
	if led.size() == 1:
		var only := led[0]
		for u in archers:
			if u.squad != only:
				u.squad = only
		return
	var want0 := (archers.size() + 1) >> 1
	var c0 := 0
	var c1 := 0
	var loose: Array[GameState.Soldier] = []
	for u in archers:
		if u.squad == 0:
			c0 += 1
		elif u.squad == 1:
			c1 += 1
		else:
			loose.append(u)
	# При двух нечётных группах лишний длинный лук идёт туда, где меньше обычных.
	if loose.is_empty() and absi(c0 - c1) <= 1 and absi(c0 - c1 + bow_bias) <= 1:
		return
	if bow_bias > 0:
		want0 = archers.size() >> 1
	var need0 := want0 - c0
	if need0 > 0:
		_shift_archers(archers, 1, 0, need0)
	elif need0 < 0:
		_shift_archers(archers, 0, 1, -need0)
		c0 += need0
	for u in loose:
		if c0 < want0:
			u.squad = 0
			c0 += 1
		else:
			u.squad = 1


func _shift_archers(archers: Array[GameState.Soldier], from: int, to: int, n: int) -> void:
	var pool: Array[GameState.Soldier] = []
	for u in archers:
		if u.squad == from:
			pool.append(u)
	pool.sort_custom(func(a: GameState.Soldier, b: GameState.Soldier) -> bool: return a.id > b.id)
	var moved := 0
	for u in pool:
		if moved >= n:
			break
		u.squad = to
		moved += 1


func _stone_danger() -> bool:
	if not st.is_night() or not st.sanctuary.alive():
		return false
	for foe: GameState.Enemy in st.enemies.values():
		if not foe.alive or foe.camp >= 0 or _xz(foe.pos, st.sanctuary.pos) > Defs.STONE_ALERT:
			continue
		if _shot_hits(foe, "arrow") and st.sight_at(foe.pos.x, foe.pos.z, 1.0):
			return true
	return false


## Подход машин ещё не причина бросать ворота. Когда батарея открыла
## огонь, посылаем ровно один свободный строй и не меняем его на полпути.
func _battery_order(groups: Dictionary, siege: Array[GameState.Enemy]) -> Dictionary:
	if siege.is_empty() or _stone_alert:
		return {}
	var nearest := float(INF)
	var order := {}
	for squad: int in groups:
		var band: Band = _bands.get(squad)
		var leader: GameState.Soldier = null
		var busy := band != null and (band.intruder >= 0 or band.shooter >= 0)
		for u: GameState.Soldier in groups[squad]:
			if u.kind not in Defs.SWORD_ROLES:
				continue
			if u.kind == "commander" and _is_leader(u) and not u.hidden and u.crew < 0:
				leader = u
			var foe: GameState.Enemy = st.enemies.get(u.target)
			if u.attack_t >= 0.0 or (foe != null and foe.alive and _sword_reaches(u, foe)):
				busy = true
		if leader == null:
			continue
		for gun in siege:
			if band != null and band.cannon == gun.id:
				return {squad: gun}
			var dist := _xz(leader.pos, gun.pos)
			if not busy and dist < nearest:
				nearest = dist
				order = {squad: gun}
	return order


func _prepare_bands() -> void:
	_stone_alert = _stone_danger()
	_fire_marks.clear()
	_assign_archers()
	var groups := {}
	for u: GameState.Soldier in st.soldiers.values():
		if not u.alive or u.kind == "worker" or u.kind == "griffin":
			continue
		if not groups.has(u.squad):
			var fresh: Array[GameState.Soldier] = []
			groups[u.squad] = fresh
		var list: Array[GameState.Soldier] = groups[u.squad] as Array[GameState.Soldier]
		list.append(u)
	var seen := {}
	var pending := _wave_pending()
	# Сначала первый отряд: второй смотрит, какое направление тот уже взял.
	var order: Array[int] = []
	if groups.has(0):
		order.append(0)
	if groups.has(1):
		order.append(1)
	for key in groups:
		var extra := int(key)
		if extra != 0 and extra != 1:
			order.append(extra)
	var fronts: Dictionary[int, Front] = {}
	var siege: Array[GameState.Enemy] = []
	if pending and st.phase == "night" and not groups.is_empty():
		fronts = _band_fronts(siege)
	var order_gun := _battery_order(groups, siege)
	var primary: Band = null
	for squad in order:
		var units: Array[GameState.Soldier] = groups[squad] as Array[GameState.Soldier]
		var band: Band = _bands.get(squad) as Band
		if band == null:
			band = Band.new()
			_bands[squad] = band
		seen[squad] = true
		_drive_band(band, units, pending, squad, fronts, primary, order_gun.get(squad))
		if squad == 0 and band.leader != null:
			primary = band
	var drop: Array = []
	for key in _bands.keys():
		if not seen.has(int(key)):
			drop.append(key)
	for key in drop:
		_bands.erase(key)


func _drive_band(band: Band, units: Array[GameState.Soldier], pending: bool, squad: int, fronts: Dictionary[int, Front], primary: Band, gun: GameState.Enemy) -> void:
	var followers: Array[GameState.Soldier] = []
	var leader: GameState.Soldier = null
	var home := -1
	band.guns.clear()
	for u in units:
		if home < 0:
			home = u.home
		if leader == null and _is_leader(u):
			leader = u
			home = u.home
		elif _line_shot(u):
			band.guns.append(u)
		elif _marches(u) and u.kind != "doctor":
			followers.append(u)
	followers.sort_custom(func(a: GameState.Soldier, b: GameState.Soldier) -> bool: return a.slot_i < b.slot_i)
	band.guns.sort_custom(func(a: GameState.Soldier, b: GameState.Soldier) -> bool: return a.slot_i < b.slot_i)
	if band.leader != leader:
		band.shooter = -1
	band.leader = leader
	band.followers = followers
	var muster := st.muster_point(st.structs[home], squad) if home >= 0 else Vector3.ZERO
	var away := false
	for u in units:
		# Отставший доктор и мушкетёр у своей казармы отряд из двора не выводят.
		if _line_shot(u):
			continue
		if u.kind != "doctor" and _marches(u) and _xz(u.pos, muster) > 6.5:
			away = true
			break
	var old_dir := band.dir
	var was_inside := band.intruder >= 0
	var old_gun := band.cannon
	band.cannon = -1
	band.recalled = leader != null and _stone_alert and (old_gun >= 0 or band.recalled)
	band.urgent = false
	if leader != null and st.phase == "night" and pending:
		band.mode = "out"
		var avoid := primary.dir if primary != null else -1
		var taken := primary.intruder if primary != null else -1
		var breach := _intruder(leader.pos, taken)
		# Вдвоём за одним прорвавшимся только если снаружи больше никого нет.
		if breach == null and taken >= 0 and fronts.is_empty():
			breach = st.enemies[taken]
		if band.recalled:
			# Даже если второй командир уже выбрал прорвавшегося, не оставляем
			# отозванный отряд на дальнем посту, пока Камню грозит опасность.
			breach = _intruder(st.sanctuary.pos, -1)
			band.intruder = breach.id if breach != null else -1
			band.goal = breach.pos if breach != null else st.sanctuary.pos
			band.post = band.goal
			band.dir = _post_dir(band.goal)
			band.shooter = -1
			band.arrived = false
			band.urgent = true
		elif gun != null:
			band.cannon = gun.id
			band.intruder = -1
			band.dir = _post_dir(gun.pos)
			band.goal = gun.pos
			band.post = gun.pos
			band.shooter = -1
			band.arrived = _xz(leader.pos, gun.pos) <= Defs.SORTIE_POST
			band.urgent = true
		elif breach != null:
			band.intruder = breach.id
			band.dir = _post_dir(breach.pos)
			band.goal = breach.pos
			band.arrived = false
			band.urgent = true
			band.review = 0.0
		else:
			band.intruder = -1
			var nxt := band.dir
			band.urgent = not fronts.is_empty()
			if band.urgent:
				nxt = _front_choice(fronts, band.dir, avoid)
				# Пока первый держит единственный открытый фронт, второй встречает объявленный обход.
				if nxt == avoid and st.flank_dir >= 0:
					nxt = st.flank_dir
				band.review = 0.0
			elif band.dir < 0 or st.time >= band.review:
				var weights := _dir_weights()
				nxt = _keep_dir_rest(band.dir, weights, avoid) if avoid >= 0 else _keep_dir(band.dir, weights)
				band.review = st.time + Defs.SORTIE_REVIEW
			if nxt != band.dir:
				band.shooter = -1
				band.arrived = false
			band.dir = nxt
			if band.dir < 0:
				band.mode = "back" if away else "yard"
				band.goal = muster
			else:
				var meet := _meet_point(band.dir, fronts.get(band.dir))
				if band.dir == avoid and taken < 0:
					meet = _meet_aside(meet, band.dir)
				# Место встречи сдвинулось вместе с проломом — старый «уже на месте» держит у стены.
				if _xz(meet, band.post) > Defs.SORTIE_POST + 1.5:
					band.arrived = false
				band.goal = meet
				band.post = meet
				var hold := _xz(leader.pos, meet)
				# Во дворе «уже на месте» не ставим: поводок 4 м иначе не выпускает за ворота.
				var indoors := st.inside_walls(leader.pos)
				if hold <= Defs.SORTIE_POST and not indoors:
					band.arrived = true
				elif hold > Defs.SORTIE_POST + 1.5 or indoors:
					band.arrived = false
	else:
		band.intruder = -1
		band.dir = -1
		band.review = 0.0
		band.arrived = false
		band.goal = muster
		band.mode = "back" if away else "yard"
	if band.shooter >= 0:
		_cover_band(band, muster)
	if band.mode != "yard":
		# Старый маршрут ещё секунду уводил в противоположную сторону.
		# Новый строим в первый свободный тик, как при выходе из казармы.
		if old_gun != band.cannon or (band.urgent and (old_dir != band.dir or was_inside != (band.intruder >= 0))):
			band.field = PackedInt32Array()
		_ensure_field(band, units)


## Урон уже прошёл. Стрела могла попасть в соседа цели или прийти после гибели стрелка.
func _request_fire(u: GameState.Soldier, source: int) -> void:
	if u.kind not in Defs.SWORD_ROLES:
		return
	var band: Band = _bands.get(u.squad)
	if band == null or not _band_out(band) or not band.arrived or band.intruder >= 0:
		return
	var e: GameState.Enemy = st.enemies.get(source)
	if e == null or not e.field_target() or _xz(e.pos, band.leader.pos) < Defs.SORTIE_AGGRO:
		return
	# Повторные попадания не продлевают ожидание, даже если стрелков несколько.
	if band.shooter >= 0 and band.reply_by > 0.0:
		return
	band.shooter = source
	band.exposed = u.pos
	band.reply_by = st.time + Defs.SORTIE_REPLY
	band.shelter = false
	for ally: GameState.Soldier in st.soldiers.values():
		if ally.alive and ally.kind in ["archer", "longbow", "musketeer"]:
			return
	band.reply_by = st.time


func _cover_band(band: Band, muster: Vector3) -> void:
	var e: GameState.Enemy = st.enemies.get(band.shooter)
	if band.mode != "out" or band.intruder >= 0 or e == null or not e.alive:
		band.shooter = -1
		return
	# Дальность считаем до прежнего места, иначе первый шаг назад сразу отменит отход.
	var spec: Dictionary = Defs.ENEMIES[e.kind]
	var reach := float(spec["range"])
	if spec["role"] in ["incendiary", "shooter"]:
		reach = GameState.bow_reach(reach, e.pos.y, band.exposed.y)
	if _xz(e.pos, band.exposed) > reach:
		band.shooter = -1
		return
	if band.shelter:
		# Подошедшего к посту стрелка встретят в ближнем бою, но сначала пропустят весь строй за ворота.
		if _xz(e.pos, band.post) < Defs.SORTIE_AGGRO and st.inside_walls(band.leader.pos):
			var inside := true
			for u in band.followers:
				if not st.inside_walls(u.pos):
					inside = false
					break
			if inside:
				band.shooter = -1
				return
	else:
		if not band.arrived or _xz(e.pos, band.leader.pos) < Defs.SORTIE_AGGRO:
			band.shooter = -1
			return
		if band.reply_by <= 0.0 or st.time < band.reply_by:
			_fire_marks[e.id] = true
			return
		# В схватке продолжаем защищать пост. После неё снова проверим ответ стрелков.
		for foe: GameState.Enemy in st.enemies.values():
			if foe.field_target() and not _sword_high(foe) and _xz(foe.pos, band.leader.pos) < Defs.SORTIE_AGGRO:
				return
		band.shelter = true
	band.mode = "back"
	band.arrived = false
	band.goal = muster


func _move_march(u: GameState.Soldier, band: Band, spec: Dictionary, dt: float) -> void:
	_unstick(u)
	var speed := float(spec["speed"])
	var leader: GameState.Soldier = band.leader
	var foe: GameState.Enemy = null
	var chase := band.mode == "out" and leader != null and (band.arrived or band.intruder >= 0)
	if band.recalled and _xz(u.pos, st.sanctuary.pos) > Defs.STONE_ALERT:
		u.target = -1
	elif chase:
		var guard := band if u == leader and band.arrived and band.intruder < 0 else null
		foe = _soldier_foe(u, leader.pos, Defs.SORTIE_AGGRO, Defs.SORTIE_LEASH, guard)
	else:
		foe = _touch_foe(u, spec)
	if foe != null:
		var dist := _xz(u.pos, foe.pos)
		var reach := float(spec["reach"]) + float(Defs.ENEMIES[foe.kind]["r"])
		# Прямая сквозь стену цитадели или камень души упирается, и солдат стоит.
		# Поле отряда уже ведёт к врагу командира тем же обходом, что прошёл бы герой.
		# Чужой враг, до которого поле не идёт, — не цель: дальше шагаем за командиром.
		var blocked := chase and dist > reach and not _clear_line(u.pos, foe.pos)
		if blocked and band.intruder != foe.id and _xz(foe.pos, band.goal) > 4.0:
			foe = null
		else:
			var leash_at := u.pos
			var leash_r := float(spec["reach"]) + 2.0
			if chase and u == leader and band.arrived and band.intruder < 0:
				leash_at = band.post
				leash_r = Defs.SORTIE_POST
			elif chase:
				leash_at = leader.pos if leader != null else u.pos
				leash_r = Defs.SORTIE_LEASH
			foe = _spread_foe(u, foe, spec, leash_at, leash_r)
			dist = _xz(u.pos, foe.pos)
			reach = float(spec["reach"]) + float(Defs.ENEMIES[foe.kind]["r"])
			var spot := _melee_spot(u, foe, spec)
			_face_soldier(u, foe.pos, dt)
			var chase_at := spot
			# До своего места сквозь стену не режем: поле уже ведёт к врагу через дверь.
			if chase and not _clear_line(u.pos, spot):
				chase_at = _field_aim(band, u.pos)
			var there := false
			if u == leader and band.arrived and band.intruder < 0:
				there = _closing(u, spot, chase_at, speed, dt, band.post, true, Defs.SORTIE_POST)
			elif chase:
				var hold := leader.pos if leader != null else u.pos
				there = _closing(u, spot, chase_at, speed, dt, hold, true, Defs.SORTIE_LEASH)
			else:
				there = _closing(u, spot, chase_at, speed, dt, u.pos, false)
			if not there:
				if dist <= reach and not u.moving:
					_begin_soldier(u)
				return
			u.moving = false
			if dist <= reach or not chase:
				_begin_soldier(u)
			return
	if u == leader and _waiting(band):
		u.moving = false
		return
	var dest := band.goal
	if band.mode == "back":
		dest = u.slot
	elif u != leader and leader != null:
		# Близко — место в шеренге. Отстал или забежал — к командиру, не к своей цели.
		if _xz(u.pos, leader.pos) <= 5.5 or (band.arrived and u.kind == "guardian"):
			dest = _form_point(leader, u, band)
		else:
			dest = leader.pos
	if _xz(u.pos, dest) <= 0.4:
		if u.kind == "guardian" and band.arrived:
			_face_soldier(u, u.pos + _outward(band.post), dt)
		u.moving = false
		return
	var via := dest
	# Последние метры домой — скользим к своему месту: поле ведёт к площадке, не в слот.
	var home_last := band.mode == "back" and _xz(u.pos, dest) <= 10.0
	var far := _xz(u.pos, dest) >= 16.0 or not _clear_line(u.pos, dest)
	if far and not home_last:
		var follow := u == leader or leader == null or band.mode == "back" or _behind_leader(band, u, leader)
		if follow:
			via = _field_aim(band, u.pos)
	var leash := false
	var leash_r := -1.0
	var anchor := band.post
	if u == leader and band.arrived and band.intruder < 0 and band.mode == "out":
		leash = true
		leash_r = Defs.SORTIE_POST
	var was := u.pos
	_step_soldier(u, via, speed, dt, anchor, leash, leash_r)
	# Центр следующей клетки попал в угол башни. Прямой шаг — только если до цели чисто,
	# иначе северный обход упирается в стену цитадели вместо ворот.
	if _xz(u.pos, was) < 0.001 and _xz(via, dest) > 0.2 and _clear_line(u.pos, dest):
		_step_soldier(u, dest, speed, dt, anchor, leash, leash_r)


## В упор — бьём в ответ. Дальше не идём: по дороге домой и на марше не гоняемся.
func _touch_foe(u: GameState.Soldier, spec: Dictionary) -> GameState.Enemy:
	# Пока прежний враг под мечом, доводим шаг до удара. Иначе между двумя
	# врагами каждый шаг меняет ближайшего и вместе с ним место в первом ряду.
	var current: GameState.Enemy = st.enemies.get(u.target) if u.target >= 0 else null
	if current != null and current.field_target() and not _sword_high(current) and _sword_reaches(u, current):
		return current
	var best: GameState.Enemy = null
	var best_d := 1.0e9
	var g := Defs.GRID
	var cell := WorldMap.cell_of(u.pos.x, u.pos.z)
	var cx := cell % g
	var cz := int(cell / g)
	var reach := int(ceil(Defs.SORTIE_BACK_FIGHT / Defs.CELL)) + 1
	for dz in range(-reach, reach + 1):
		var nz: int = cz + dz
		if nz < 0 or nz >= g:
			continue
		for dx in range(-reach, reach + 1):
			var nx: int = cx + dx
			if nx < 0 or nx >= g:
				continue
			var list: Array = _hash.get(nz * g + nx, [])
			for e: GameState.Enemy in list:
				if not e.field_target() or _sword_high(e):
					continue
				var dist := _xz(e.pos, u.pos)
				var arm := float(spec["reach"]) + float(Defs.ENEMIES[e.kind]["r"]) + 0.15
				if dist > arm or dist >= best_d:
					continue
				if u.kind == "greatsword" and not _blade_clear(u, e):
					continue
				best_d = dist
				best = e
	if best != null:
		u.target = best.id
	else:
		u.target = -1
	return best


func _waiting(band: Band) -> bool:
	# Только вылазка. Домой мечники уже на площадке, и те же 12 м держат командира вдали от лазарета.
	if band.mode != "out" or band.urgent:
		return false
	var leader: GameState.Soldier = band.leader
	if leader == null:
		return false
	for u in band.followers:
		if u.web_left <= 0.0 and _xz(u.pos, leader.pos) > Defs.SORTIE_WAIT:
			return true
	for u in band.guns:
		if u.web_left <= 0.0 and _xz(u.pos, leader.pos) > Defs.SORTIE_WAIT:
			return true
	return false


## Через ворота идут общим строем. На посту щиты занимают отдельный ряд
## лицом от стены, даже если командир подошёл вдоль неё или повернулся в бою.
func _form_point(leader: GameState.Soldier, u: GameState.Soldier, band: Band) -> Vector3:
	var shield := u.kind == "guardian"
	var index := 0
	var count := 0
	for mate in band.followers:
		if band.arrived and (mate.kind == "guardian") != shield:
			continue
		if mate == u:
			index = count
		count += 1
	if band.arrived and shield:
		var ahead := _rank_point(leader, index, count, -Defs.GUARDIAN_LEAD, _outward(band.post))
		if _clear_line(leader.pos, ahead):
			return ahead
	return _rank_point(leader, index, count, Defs.SORTIE_FORM_BACK)


func _clear_line(a: Vector3, b: Vector3) -> bool:
	var dist := _xz(a, b)
	if dist < 0.2:
		return true
	var steps := int(dist / 0.7) + 1
	for i in range(1, steps + 1):
		var p := a.lerp(b, float(i) / float(steps))
		if not st.hero_fits(p.x, p.z):
			return false
	return true


## Оказался в преграде — ближайшая точка, куда герой уже помещается.
func _unstick(u: GameState.Soldier) -> void:
	if st.hero_fits(u.pos.x, u.pos.z):
		return
	for ring in range(1, 8):
		var r := float(ring) * 0.7
		for k in 10:
			var a := TAU * float(k) / 10.0
			var x := u.pos.x + cos(a) * r
			var z := u.pos.z + sin(a) * r
			if st.hero_fits(x, z):
				u.pos = Vector3(x, st.ground(x, z), z)
				return


## Мечник ещё не обогнал командира по полю — ему по пути как раз к нему.
func _behind_leader(band: Band, u: GameState.Soldier, leader: GameState.Soldier) -> bool:
	var field := band.field
	if field.is_empty():
		return true
	var n := field.size()
	var cu := WorldMap.cell_of(u.pos.x, u.pos.z)
	var cl := WorldMap.cell_of(leader.pos.x, leader.pos.z)
	var du := field[cu] if cu < n else INF
	var dl := field[cl] if cl < n else INF
	return du >= dl


func _field_aim(band: Band, pos: Vector3) -> Vector3:
	var field := band.field
	if field.is_empty():
		return band.goal
	var cell := WorldMap.cell_of(pos.x, pos.z)
	if cell >= field.size() or field[cell] >= INF:
		var hop := _escape_cell(field, cell)
		if hop >= 0:
			return WorldMap.cell_center(hop)
		return band.goal
	var nxt := _friend_next(field, cell)
	# Нет спуска — мы на клетке цели. Центр текущей клетки тянет назад и отряд топчется на месте.
	if nxt < 0:
		return band.goal
	return WorldMap.cell_center(nxt)


func _escape_cell(field: PackedInt32Array, cell: int) -> int:
	var g := Defs.GRID
	var cx := cell % g
	var cz := int(cell / g)
	var best := -1
	var best_v := INF
	for rad in range(1, 10):
		var found := false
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
				if n >= field.size() or field[n] >= INF:
					continue
				if field[n] < best_v:
					best_v = field[n]
					best = n
					found = true
		if found:
			return best
	return best


func _friend_next(field: PackedInt32Array, cell: int) -> int:
	var g := Defs.GRID
	var cx := cell % g
	var cz := int(cell / g)
	var best := -1
	var best_v := field[cell]
	var best_diag := true
	var use_open := _open_gen == _pass_gen and _open.size() == g * g
	for k in 8:
		var dx := int(STEP_X[k])
		var dz := int(STEP_Z[k])
		var nx: int = cx + dx
		var nz: int = cz + dz
		if nx < 0 or nz < 0 or nx >= g or nz >= g:
			continue
		var n := nz * g + nx
		var v := field[n]
		if v >= INF or v > best_v:
			continue
		var diag := dx != 0 and dz != 0
		if diag:
			# Сторона без числа — ещё не посчитана, а не стена. Режем угол только о настоящую преграду.
			var s1 := cz * g + nx
			var s2 := nz * g + cx
			if use_open:
				if _open[s1] != 1 or _open[s2] != 1:
					continue
			elif field[s1] >= INF or field[s2] >= INF:
				continue
		# Цена шага здесь 1. Добавка больше шага прячет единственный диагональный спуск, и отряд встаёт.
		if v == best_v and (best < 0 or not best_diag or diag):
			continue
		best_v = v
		best = n
		best_diag = diag
	return best


## Не чаще раза в секунду на отряд и не в тот тик, где уже был обход своих.
func _ensure_field(band: Band, units: Array[GameState.Soldier]) -> void:
	var goal := _friend_goal_cell(band.goal)
	var changed := band.field.is_empty() or band.field_goal != goal or band.field_gen != _pass_gen
	if not changed:
		return
	var due := band.field.is_empty() or st.time - band.field_at >= Defs.SORTIE_PATH_EVERY
	# Поле врагов, поле лучников и обход двора уже заняли тяжёлый слот.
	# Путь отряда подождёт секунду: иначе оба обхода складываются в один тик.
	# Работяги этот флаг не смотрят — у валуна его ставят заранее, и путь всё равно нужен.
	if not due or _friend_dial_at == st.time or _heavy:
		return
	var need := PackedInt32Array()
	for u in units:
		if not _marches(u) and u != band.leader:
			continue
		var cell := WorldMap.cell_of(u.pos.x, u.pos.z)
		# Боец может стоять в закрытой клетке: пустой need не обрывает обход,
		# и тот заливает всю карту. Стартуем из ближайшей проходимой.
		if not _friend_open_cell(cell):
			cell = _friend_goal_cell(u.pos)
		if _friend_open_cell(cell):
			need.append(cell)
	if need.is_empty():
		# Стартовать негде. Пустой список залил бы карту — поле отряда остаётся прежним.
		return
	_friend_dial_at = st.time
	_heavy = true
	if _tick_fields > 0:
		_path_overlap += 1
	var t_path := Time.get_ticks_usec()
	band.field = _dial_friend(goal, need)
	_us_path = maxi(_us_path, Time.get_ticks_usec() - t_path)
	band.field_goal = goal
	band.field_at = st.time
	band.field_gen = _pass_gen


func _open_grid() -> PackedByteArray:
	if _open_gen == _pass_gen and not _open.is_empty():
		return _open
	var g := Defs.GRID
	var n := g * g
	var grid := PackedByteArray()
	grid.resize(n)
	var cells := map.cells
	var block := st.block
	var nodes := st.node_block
	var bridges := st.bridge_at
	var craters := map.deep_cells > 0
	# Сетка большая. Для обычных клеток достаточно четырёх локальных массивов.
	# Учитываем и круг героя у края залежи, иначе работяга упрётся в камень.
	var fit := st.node_fit
	grid.fill(2)
	for c in n:
		var t := cells[c]
		if t == WorldMap.ROCK or nodes[c] != 0 or fit[c] != 0:
			continue
		if t == WorldMap.WATER:
			var b := bridges[c]
			if b <= 0 or not st.structs[b - 1].alive():
				continue
		if craters and map.crater_blocks(c):
			continue
		var sb := block[c]
		if sb > 0:
			var s := st.structs[sb - 1]
			if s.blocks and s.alive() and s.kind != "gate" and s.kind != "cdoor" and s.kind != "rgate":
				continue
		grid[c] = 1
	for c: int in st.moat_owner:
		if st.moat[c] == GameState.CLIFF:
			grid[c] = 2
	_open = grid
	_open_gen = _pass_gen
	return _open


func _friend_open_cell(cell: int) -> bool:
	if cell < 0 or cell >= Defs.GRID * Defs.GRID:
		return false
	if _open_gen == _pass_gen and not _open.is_empty():
		return _open[cell] == 1
	return st.hero_can_enter(cell) and not st.node_blocks(cell) and st.node_fit[cell] == 0


func _friend_goal_cell(p: Vector3) -> int:
	var g := Defs.GRID
	var cell := WorldMap.cell_of(p.x, p.z)
	if _friend_open_cell(cell):
		return cell
	var cx := cell % g
	var cz := int(cell / g)
	var best := cell
	var best_d := 1.0e9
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
				if not _friend_open_cell(n):
					continue
				var ctr := WorldMap.cell_center(n)
				var dist := _xz(ctr, p)
				if dist < best_d:
					best_d = dist
					best = n
		if best_d < 1.0e8:
			return best
	return best


## Шаги до цели. Диагональ не срезает угол преграды. Обход кончаем, когда все свои досчитаны.
## marks — цели. 1 останавливает обход на этом слое, больше 1 даёт ещё (метка − 1) шагов.
## span — потолок шагов (кристаллы). Меньше нуля — без потолка.
func _dial_friend(goal: int, need: PackedInt32Array, marks: PackedByteArray = PackedByteArray(), span: int = -1) -> PackedInt32Array:
	var g := Defs.GRID
	var n := g * g
	var open := _open_grid()
	var dist := PackedInt32Array()
	dist.resize(n)
	dist.fill(INF)
	if goal < 0 or goal >= n or open[goal] != 1:
		_dial_full = true
		return dist
	# При неизменной цели отряд использует поле и для тех, кто позже выйдет
	# из казармы. Если все уже на цели, как и при пустом списке, оставляем полное поле.
	var seek_units := false
	for i in need:
		if i >= 0 and i < n and i != goal:
			seek_units = true
			break
	# В копии сетки 1 — свободна, 2 — закрыта, 0 — уже в очереди. Каждая
	# клетка попадает туда один раз, поэтому места под всю карту достаточно.
	var pending := open.duplicate()
	pending[goal] = 0
	var q := PackedInt32Array()
	q.resize(n)
	q[0] = goal
	dist[goal] = 0
	var qh := 0
	var qt := 1
	var depth := 0
	var limit := INF
	var best := INF
	var marks_size := marks.size()
	var full := true
	while qh < qt:
		# В очереди целиком лежит слой одной длины. Проверяем остановку для
		# всего слоя до раскрытия соседей, чтобы не захватить лишнюю полосу.
		var end := qt
		if marks_size > 0:
			for i in range(qh, end):
				var at := q[i]
				if at < marks_size and marks[at] > 0:
					best = mini(best, depth + marks[at] - 1)
		if depth >= limit or depth >= best:
			full = false
			break
		if span >= 0 and depth >= span:
			break
		if seek_units and limit == INF:
			# За последним бойцом оставляем прежние шесть шагов на обход ворот.
			limit = depth + 6
			for i in need:
				if i >= 0 and i < n and dist[i] == INF:
					limit = INF
					break
		depth += 1
		while qh < end:
			var c := q[qh]
			qh += 1
			# На краю карты заменяем отсутствующий шаг нулевым.
			# В таком случае диагональ совпадёт с уже проверенной прямой.
			var x := c % g
			var east := 1 if x < g - 1 else 0
			var west := 1 if x > 0 else 0
			var right := c + east
			var left := c - west
			var down := c + g if c < n - g else c
			var up := c - g if c >= g else c
			if pending[right] == 1:
				pending[right] = 0
				dist[right] = depth
				q[qt] = right
				qt += 1
			if pending[left] == 1:
				pending[left] = 0
				dist[left] = depth
				q[qt] = left
				qt += 1
			if pending[down] == 1:
				pending[down] = 0
				dist[down] = depth
				q[qt] = down
				qt += 1
			if pending[up] == 1:
				pending[up] = 0
				dist[up] = depth
				q[qt] = up
				qt += 1
			# Все проходимые стороны уже отмечены нулём. Диагональ разрешена,
			# только если обе её стороны открыты.
			if pending[down + east] == 1 and pending[down] == 0 and pending[right] == 0:
				pending[down + east] = 0
				dist[down + east] = depth
				q[qt] = down + east
				qt += 1
			if pending[up + east] == 1 and pending[up] == 0 and pending[right] == 0:
				pending[up + east] = 0
				dist[up + east] = depth
				q[qt] = up + east
				qt += 1
			if pending[down - west] == 1 and pending[down] == 0 and pending[left] == 0:
				pending[down - west] = 0
				dist[down - west] = depth
				q[qt] = down - west
				qt += 1
			if pending[up - west] == 1 and pending[up] == 0 and pending[left] == 0:
				pending[up - west] = 0
				dist[up - west] = depth
				q[qt] = up - west
				qt += 1
	_dial_full = full
	return dist


func _meet_point(dir_i: int, front: Front = null) -> Vector3:
	# Пока идут издалека, встречаем на пути от базы. Вблизи встаём напротив
	# места удара, даже если на соседнюю стену вышло больше бойцов той же базы.
	if front != null and _ring_at(front.at) <= Defs.SORTIE_MEET + 4.0:
		return _meet_on_side(_side_of(front.at), front.at)
	if _meet_gen != _pass_gen:
		_meet_cache = {}
		_meet_gen = _pass_gen
	if _meet_cache.has(dir_i):
		var cached: Vector3 = _meet_cache[dir_i]
		return cached
	var p := _trace_meet(dir_i)
	_meet_cache[dir_i] = p
	return p


## SORTIE_MEET метров снаружи выбранной стороны, поперёк стены — где стоит толпа.
func _meet_on_side(side: int, center: Vector3) -> Vector3:
	var out := Vector3(0.0, 0.0, 1.0)
	match side:
		1:
			out = Vector3(0.0, 0.0, -1.0)
		2:
			out = Vector3(1.0, 0.0, 0.0)
		3:
			out = Vector3(-1.0, 0.0, 0.0)
	var along := Vector3(-out.z, 0.0, out.x)
	var base := out * (Defs.WALL + Defs.SORTIE_MEET)
	if absf(out.x) > 0.5:
		base.z = clampf(center.z, -(Defs.WALL - 4.0), Defs.WALL - 4.0)
	else:
		base.x = clampf(center.x, -(Defs.WALL - 4.0), Defs.WALL - 4.0)
	var shift := 0.0
	while shift <= 10.0:
		for raw in [0.0, 1.0, -1.0]:
			var sign := float(raw)
			if shift == 0.0 and sign != 0.0:
				continue
			var p := base + along * sign * shift
			p.y = st.ground(p.x, p.z)
			if st.inside_walls(p) or not st.hero_fits(p.x, p.z):
				continue
			return p
		shift += 2.0
	base.y = st.ground(base.x, base.z)
	return base


## Точка на пути врага от входа, в SORTIE_MEET метрах снаружи стены или ворот.
func _trace_meet(dir_i: int) -> Vector3:
	var spawn: Vector3 = _base_gate(dir_i)
	var cell := _field_near(spawn)
	if cell < 0:
		return _meet_fallback(dir_i)
	var path: Array[int] = []
	var contact := -1
	for _i in 420:
		path.append(cell)
		var nxt := _best_neighbor(_field, cell)
		if nxt < 0:
			break
		var here := WorldMap.cell_center(cell)
		var there := WorldMap.cell_center(nxt)
		if _outer_contact(nxt, here, there):
			contact = nxt
			break
		cell = nxt
	if contact < 0 or path.is_empty():
		return _meet_fallback(dir_i)
	var at := _retreat_along(path, WorldMap.cell_center(contact), Defs.SORTIE_MEET)
	at.y = st.ground(at.x, at.z)
	if st.inside_walls(at):
		return _meet_fallback(dir_i)
	# Западные ворота на одной линии с южной стеной: след упирается в её торец,
	# и отряд остаётся у угла, не выходя к западной стене.
	if _side_of(at) != _side_of(spawn):
		return _meet_fallback(dir_i)
	return at


func _outer_contact(nxt: int, here: Vector3, there: Vector3) -> bool:
	var s := st.struct_at(nxt)
	if s != null and s.blocks and s.alive():
		if s.kind == "wall" or s.kind == "gate" or s.kind == "tower" or s.kind == "gatetower":
			if _ring_at(there) < 8.0:
				return true
	return _ring_at(here) >= -0.2 and _ring_at(there) < -0.2 and _ring_at(here) < 8.0


func _field_near(pos: Vector3) -> int:
	var g := Defs.GRID
	var cell := WorldMap.cell_of(pos.x, pos.z)
	if cell < _field.size() and _field[cell] < INF:
		return cell
	var cx := cell % g
	var cz := int(cell / g)
	var best := -1
	var best_d := 999
	for dz in range(-8, 9):
		var nz: int = cz + dz
		if nz < 0 or nz >= g:
			continue
		for dx in range(-8, 9):
			var nx: int = cx + dx
			if nx < 0 or nx >= g:
				continue
			var n := nz * g + nx
			if _field[n] >= INF:
				continue
			var d := dx * dx + dz * dz
			if d < best_d:
				best_d = d
				best = n
	return best


func _retreat_along(path: Array[int], contact: Vector3, dist: float) -> Vector3:
	var prev := contact
	var prev_d := 0.0
	for i in range(path.size() - 1, -1, -1):
		var p := WorldMap.cell_center(int(path[i]))
		var d := _xz(p, contact)
		if d >= dist and d > prev_d + 0.001:
			var t := (dist - prev_d) / (d - prev_d)
			return prev.lerp(p, t)
		prev = p
		prev_d = d
	return prev


func _meet_fallback(dir_i: int) -> Vector3:
	var spawn: Vector3 = _base_gate(dir_i)
	var out := _outward(spawn)
	var p := out * (Defs.WALL + Defs.SORTIE_MEET)
	if absf(out.x) > 0.5:
		p.z = clampf(spawn.z, -(Defs.WALL - 6.0), Defs.WALL - 6.0)
	else:
		p.x = clampf(spawn.x, -(Defs.WALL - 6.0), Defs.WALL - 6.0)
	p.y = st.ground(p.x, p.z)
	return p


# ---------- поля путей ----------

func _penalty(s: GameState.Struct) -> int:
	var p := 120
	match s.kind:
		"wall":
			p = 450 if s.tier == 2 else 220
		"cwall":
			p = 260
		"gate", "cdoor":
			p = 150
		"rwall":
			if s.moat_fill >= Defs.RING_LOADS:
				return Defs.RING_BREACH_PEN
			# Не клетка пути. Иначе у рва сосед с меньшей ценой — сама секция, и враг бьёт её,
			# хотя пустая сторона дешевле. Дыра и деревянные ворота в поле остаются.
			return -1
		"rgate":
			p = Defs.RING_GATE_PEN
		"watchtower":
			p = 60
	if s.hp < s.max_hp * 0.4:
		p = p / 2
	return p


func _rebuild_fields() -> void:
	# Срубка клетку открывает и готовый путь работяги не ломает. Поколение путей
	# растёт только если клетка закрылась: стройка, воронка или выросший саженец.
	var shut := _dirty or _sprout_dirty
	_field_job = 0
	_dirty = false
	_nodes_dirty = false
	_sprout_dirty = false
	_field_shut = false
	_field_wait = 0.35
	_nodes_ready = st.time + 1.0
	_pass_gen += 1
	if shut:
		_wpath_gen += 1
	_field = _dial(false)
	_field_climb = _dial(true)
	_route_stamp += 1


## Тик не тянет оба обхода целиком. Сначала дописываем поле идущих, потом лезущих;
## пока новое не готово целиком, враги идут по предыдущему.
func _field_start() -> void:
	# Запоминаем, закрываются ли клетки этой пересборкой: срубка их только открывает,
	# а вот стройка, воронка и выросший саженец ломают готовые пути своих.
	_field_shut = _dirty or _sprout_dirty
	_dirty = false
	_nodes_dirty = false
	_sprout_dirty = false
	_field_wait = 0.35
	_nodes_ready = st.time + 1.0
	_dial_begin(_dial_pen_of(false))
	_field_job = 1


func _field_slice(budget_cells: int) -> void:
	if _belt_arm:
		_belt_arm = false
		_dial_begin(_dial_pen_of(true))
	if _belt_on:
		_seal_part(_BELT_STEP)
		if _belt_on:
			return
		_publish_dial()
		return
	var left := budget_cells
	while _field_job != 0 and left > 0:
		if not _dial_pump(left):
			return
		left -= _dial_used
		_belt_begin()
		if _belt_on:
			return
		_publish_dial()
		return


func _publish_dial() -> void:
	if _field_job == 1:
		_field = _dial_take()
		_pass_gen += 1
		# Клетки закрылись: старые обходы своих могут вести сквозь новую преграду.
		# Растим поколение вместе с полем, чтобы кэш проходимости к пересчёту был свежим.
		if _field_shut:
			_wpath_gen += 1
			_field_shut = false
		_route_stamp += 1
		_field_job = 2
		_belt_arm = true
	else:
		_field_climb = _dial_take()
		_field_job = 0


func _belt_begin() -> void:
	var inner := _belt_span(_OLD_RIM)
	var outer := _belt_span(Defs.HALF - 8.0)
	_belt_ilo = inner.x
	_belt_ihi = inner.y
	_belt_olo = outer.x
	_belt_ohi = outer.y
	_belt_stage = 0
	_belt_cursor = _belt_ihi + 1
	_belt_on = false
	if _belt_cursor <= _belt_ohi or _belt_ilo - 1 >= _belt_olo:
		_belt_on = true
		if _belt_cursor > _belt_ohi:
			_belt_stage = 1
			_belt_cursor = _belt_ilo - 1


## Полоса пояса. Восток и запад раньше юга и севера: те опираются на их цену у кромки.
func _seal_part(budget: int) -> void:
	var dist := _dial_dist
	var pen := _belt_pen
	if pen.size() != dist.size() or dist.is_empty():
		_belt_on = false
		return
	var g := Defs.GRID
	var used := 0
	var guard := 0
	while used < budget and _belt_stage < 4 and guard < 8:
		guard += 1
		if _belt_stage == 0:
			if _belt_cursor > _belt_ohi:
				_belt_stage = 1
				_belt_cursor = _belt_ilo - 1
				continue
			var width := _belt_ihi - _belt_ilo + 1
			var cx1 := _belt_cursor
			while cx1 <= _belt_ohi and (used == 0 or used + width <= budget):
				used += width
				cx1 += 1
			pen = _pen_fill(pen, _belt_climb, _belt_cursor, cx1 - 1, _belt_ilo, _belt_ihi)
			dist = _belt_cols(dist, pen, g, _belt_cursor, cx1 - 1, 1, _belt_ilo, _belt_ihi)
			_belt_cursor = cx1
		elif _belt_stage == 1:
			if _belt_cursor < _belt_olo:
				_belt_stage = 2
				_belt_cursor = _belt_ihi + 1
				continue
			var width1 := _belt_ihi - _belt_ilo + 1
			var cx2 := _belt_cursor
			while cx2 >= _belt_olo and (used == 0 or used + width1 <= budget):
				used += width1
				cx2 -= 1
			pen = _pen_fill(pen, _belt_climb, cx2 + 1, _belt_cursor, _belt_ilo, _belt_ihi)
			dist = _belt_cols(dist, pen, g, _belt_cursor, cx2 + 1, -1, _belt_ilo, _belt_ihi)
			_belt_cursor = cx2
		elif _belt_stage == 2:
			if _belt_cursor > _belt_ohi:
				_belt_stage = 3
				_belt_cursor = _belt_ilo - 1
				continue
			var width2 := _belt_ohi - _belt_olo + 1
			var cz1 := _belt_cursor
			while cz1 <= _belt_ohi and (used == 0 or used + width2 <= budget):
				used += width2
				cz1 += 1
			pen = _pen_fill(pen, _belt_climb, _belt_olo, _belt_ohi, _belt_cursor, cz1 - 1)
			dist = _belt_rows(dist, pen, g, _belt_cursor, cz1 - 1, 1, _belt_olo, _belt_ohi)
			_belt_cursor = cz1
		else:
			if _belt_cursor < _belt_olo:
				_belt_stage = 4
				continue
			var width3 := _belt_ohi - _belt_olo + 1
			var cz2 := _belt_cursor
			while cz2 >= _belt_olo and (used == 0 or used + width3 <= budget):
				used += width3
				cz2 -= 1
			pen = _pen_fill(pen, _belt_climb, _belt_olo, _belt_ohi, cz2 + 1, _belt_cursor)
			dist = _belt_rows(dist, pen, g, _belt_cursor, cz2 + 1, -1, _belt_olo, _belt_ohi)
			_belt_cursor = cz2
	if _belt_stage >= 4:
		dist = _belt_holes(dist, pen)
	_dial_dist = dist
	_belt_pen = pen
	if _belt_stage >= 4:
		_belt_on = false


## Кратчайшая «цена пути» от каждой клетки до камня души. Ломаемые преграды проходимы,
## но дороги: враг сам выбирает, идти в обход к пролому или ломать стену перед собой.
func _dial(climb: bool) -> PackedInt32Array:
	_field_job = 0
	_dial_begin(_dial_pen_of(climb))
	while not _dial_pump(1 << 30):
		pass
	_seal_belt()
	return _dial_take()


func _dial_take() -> PackedInt32Array:
	var out := _dial_dist
	_dial_dist = PackedInt32Array()
	# Обратный обход включил цену входа в расстояния предшественников.
	# При выборе соседа нужна и цена входа в него самого, иначе с соседней
	# клетки срежут через яму. Добавляем один раз при публикации поля.
	for c: int in _dial_craters:
		if _dial_craters[c] > 0 and st.bridge_at[c] == 0 and out[c] < INF:
			out[c] += _dial_craters[c]
	return out


func _dial_pen_of(climb: bool) -> PackedInt32Array:
	# В тяжёлый обход входит только прежний квадрат. Пояс за 88 м дописывается полосой,
	# иначе старт поля читает всю новую сетку и не влезает в долгий тик.
	_belt_climb = climb
	_dial_craters = map.crater_cost.duplicate()
	var n := Defs.GRID * Defs.GRID
	var pen := PackedInt32Array()
	pen.resize(n)
	pen.fill(-1)
	var span := _belt_span(_OLD_RIM)
	pen = _pen_fill(pen, climb, span.x, span.y, span.x, span.y)
	for c: int in st.moat_owner:
		if st.moat[c] == GameState.CLIFF:
			pen[c] = -1
	_belt_pen = pen.duplicate()
	return pen


## Штраф клеток прямоугольника. Снаружи кромки в поясе тот же расчёт, но отдельным куском.
func _pen_fill(pen: PackedInt32Array, climb: bool, cx0: int, cx1: int, cz0: int, cz1: int) -> PackedInt32Array:
	var xa := mini(cx0, cx1)
	var xb := maxi(cx0, cx1)
	var za := mini(cz0, cz1)
	var zb := maxi(cz0, cz1)
	if xa > xb or za > zb:
		return pen
	var g := Defs.GRID
	var cells := map.cells
	var block := st.block
	var bridges := st.bridge_at
	var nodes := st.node_block
	var structs := st.structs
	var cz := za
	while cz <= zb:
		var row := cz * g
		var cx := xa
		while cx <= xb:
			var c := row + cx
			var t: int = cells[c]
			var sb: int = block[c]
			var nb: int = nodes[c]
			if t == 0 and sb == 0 and nb == 0:
				pen[c] = 0
				cx += 1
				continue
			var p := 0
			if t == WorldMap.ROCK:
				p = -1
			elif t == WorldMap.WATER:
				var b: int = bridges[c]
				if b > 0:
					var br: GameState.Struct = structs[b - 1]
					p = 0 if br.alive() else -1
				else:
					p = -1
			elif t == WorldMap.FORD:
				p = 12
			if sb > 0:
				var s: GameState.Struct = structs[sb - 1]
				if s.blocks and s.alive():
					if s.kind == "sanctuary":
						p = 0
					elif not s.breakable():
						p = -1
					elif climb and WALLISH.has(s.kind):
						p = 40
					else:
						p = _penalty(s)
			pen[c] = -1 if nb != 0 else p
			cx += 1
		cz += 1
	# Цена ямы складывается с ценой брода или преграды. Глубокая
	# воронка закрывает даже клетку руин и проход под воротами.
	for c: int in _dial_craters:
		var x := c % g
		var z := c / g
		if x < xa or x > xb or z < za or z > zb or pen[c] < 0:
			continue
		var cost := _dial_craters[c]
		if cost < 0:
			pen[c] = -1
		elif bridges[c] == 0:
			pen[c] += cost
	return pen


## Первая и последняя клетка, чей центр не дальше limit от середины поля.
func _belt_span(limit: float) -> Vector2i:
	var g := Defs.GRID
	var lo := 0
	while lo < g:
		var x := (float(lo) + 0.5) * Defs.CELL - Defs.HALF
		if absf(x) <= limit:
			break
		lo += 1
	var hi := g - 1
	while hi >= 0:
		var xh := (float(hi) + 0.5) * Defs.CELL - Defs.HALF
		if absf(xh) <= limit:
			break
		hi -= 1
	return Vector2i(lo, hi)


## Клетки за старой кромкой. Река режет пояс, обхода через внешний край нет,
## поэтому цена внутри кромки уже верная, а снаружи её дописывает обход от кромки.
func _seal_belt() -> void:
	var dist := _dial_dist
	var pen := _belt_pen
	if pen.size() != dist.size() or dist.is_empty():
		return
	var g := Defs.GRID
	var inner := _belt_span(_OLD_RIM)
	var outer := _belt_span(Defs.HALF - 8.0)
	var ilo := inner.x
	var ihi := inner.y
	var olo := outer.x
	var ohi := outer.y
	# Сначала боковые полосы: южный и северный ряды опираются на их цену у кромки.
	if ihi + 1 <= ohi:
		pen = _pen_fill(pen, _belt_climb, ihi + 1, ohi, ilo, ihi)
		dist = _belt_cols(dist, pen, g, ihi + 1, ohi, 1, ilo, ihi)
	if ilo - 1 >= olo:
		pen = _pen_fill(pen, _belt_climb, olo, ilo - 1, ilo, ihi)
		dist = _belt_cols(dist, pen, g, ilo - 1, olo, -1, ilo, ihi)
	if ihi + 1 <= ohi:
		pen = _pen_fill(pen, _belt_climb, olo, ohi, ihi + 1, ohi)
		dist = _belt_rows(dist, pen, g, ihi + 1, ohi, 1, olo, ohi)
	if ilo - 1 >= olo:
		pen = _pen_fill(pen, _belt_climb, olo, ohi, olo, ilo - 1)
		dist = _belt_rows(dist, pen, g, ilo - 1, olo, -1, olo, ohi)
	dist = _belt_holes(dist, pen)
	_dial_dist = dist
	_belt_pen = pen


## Полосы идут только наружу. Карман в роще, куда вход лишь шагом к замку, остаётся без цены,
## и враг в нём встал бы. Такие клетки дописываем от соседей, пока цена меняется.
func _belt_holes(dist: PackedInt32Array, pen: PackedInt32Array) -> PackedInt32Array:
	var g := Defs.GRID
	var inner := _belt_span(_OLD_RIM)
	var outer := _belt_span(Defs.HALF - 8.0)
	var holes := PackedInt32Array()
	for cz in range(outer.x, outer.y + 1):
		var row := cz * g
		var mid := cz >= inner.x and cz <= inner.y
		for cx in range(outer.x, outer.y + 1):
			if mid and cx >= inner.x and cx <= inner.y:
				continue
			var c := row + cx
			if pen[c] >= 0 and dist[c] >= INF:
				holes.append(c)
	var changed := not holes.is_empty()
	var guard := 0
	while changed and guard < holes.size() + 1:
		guard += 1
		changed = false
		for c in holes:
			var cx := c % g
			var cz := int(c / g)
			var best: int = dist[c]
			for dz in [-1, 0, 1]:
				var nz: int = cz + int(dz)
				if nz < 0 or nz >= g:
					continue
				for dx in [-1, 0, 1]:
					var nx: int = cx + int(dx)
					if (dx == 0 and dz == 0) or nx < 0 or nx >= g:
						continue
					var nc: int = nz * g + nx
					if pen[nc] < 0 or dist[nc] >= INF:
						continue
					var step := 10
					if dx != 0 and dz != 0:
						if pen[cz * g + nx] != 0 or pen[nz * g + cx] != 0:
							continue
						step = 14
					var nd: int = dist[nc] + pen[nc] + step
					if nd < best:
						best = nd
			if best < dist[c]:
				dist[c] = best
				changed = true
	return dist


## Столбцы пояса от внутренней кромки наружу. step +1 — восток, −1 — запад.
func _belt_cols(dist: PackedInt32Array, pen: PackedInt32Array, g: int, cx0: int, cx1: int, step: int, cz0: int, cz1: int) -> PackedInt32Array:
	var cx := cx0
	while (step > 0 and cx <= cx1) or (step < 0 and cx >= cx1):
		var prev := cx - step
		var cz := cz0
		while cz <= cz1:
			var cell := cz * g + cx
			if pen[cell] >= 0:
				var best: int = dist[cell]
				var src := cz * g + prev
				if pen[src] >= 0 and dist[src] < INF:
					var nd := dist[src] + pen[src] + 10
					if nd < best:
						best = nd
				if cz > cz0:
					var diag := (cz - 1) * g + prev
					if pen[cz * g + prev] == 0 and pen[(cz - 1) * g + cx] == 0 and pen[diag] >= 0 and dist[diag] < INF:
						var ndd := dist[diag] + pen[diag] + 14
						if ndd < best:
							best = ndd
				if cz < cz1:
					var diag2 := (cz + 1) * g + prev
					if pen[cz * g + prev] == 0 and pen[(cz + 1) * g + cx] == 0 and pen[diag2] >= 0 and dist[diag2] < INF:
						var ndd2 := dist[diag2] + pen[diag2] + 14
						if ndd2 < best:
							best = ndd2
				dist[cell] = best
			cz += 1
		cz = cz0 + 1
		while cz <= cz1:
			var down := cz * g + cx
			var up := (cz - 1) * g + cx
			if pen[down] >= 0 and pen[up] >= 0 and dist[up] < INF:
				var ndu := dist[up] + pen[up] + 10
				if ndu < dist[down]:
					dist[down] = ndu
			cz += 1
		cz = cz1 - 1
		while cz >= cz0:
			var up2 := cz * g + cx
			var down2 := (cz + 1) * g + cx
			if pen[up2] >= 0 and pen[down2] >= 0 and dist[down2] < INF:
				var ndn := dist[down2] + pen[down2] + 10
				if ndn < dist[up2]:
					dist[up2] = ndn
			cz -= 1
		cx += step
	return dist


## Ряды пояса от внутренней кромки наружу. step +1 — юг, −1 — север.
func _belt_rows(dist: PackedInt32Array, pen: PackedInt32Array, g: int, cz0: int, cz1: int, step: int, cx0: int, cx1: int) -> PackedInt32Array:
	var cz := cz0
	while (step > 0 and cz <= cz1) or (step < 0 and cz >= cz1):
		var prev := cz - step
		var cx := cx0
		while cx <= cx1:
			var cell := cz * g + cx
			if pen[cell] >= 0:
				var best: int = dist[cell]
				var src := prev * g + cx
				if pen[src] >= 0 and dist[src] < INF:
					var nd := dist[src] + pen[src] + 10
					if nd < best:
						best = nd
				if cx > cx0:
					var diag := prev * g + (cx - 1)
					if pen[prev * g + cx] == 0 and pen[cz * g + (cx - 1)] == 0 and pen[diag] >= 0 and dist[diag] < INF:
						var ndd := dist[diag] + pen[diag] + 14
						if ndd < best:
							best = ndd
				if cx < cx1:
					var diag2 := prev * g + (cx + 1)
					if pen[prev * g + cx] == 0 and pen[cz * g + (cx + 1)] == 0 and pen[diag2] >= 0 and dist[diag2] < INF:
						var ndd2 := dist[diag2] + pen[diag2] + 14
						if ndd2 < best:
							best = ndd2
				dist[cell] = best
			cx += 1
		cx = cx0 + 1
		while cx <= cx1:
			var right := cz * g + cx
			var left := cz * g + (cx - 1)
			if pen[right] >= 0 and pen[left] >= 0 and dist[left] < INF:
				var ndl := dist[left] + pen[left] + 10
				if ndl < dist[right]:
					dist[right] = ndl
			cx += 1
		cx = cx1 - 1
		while cx >= cx0:
			var left2 := cz * g + cx
			var right2 := cz * g + (cx + 1)
			if pen[left2] >= 0 and pen[right2] >= 0 and dist[right2] < INF:
				var ndr := dist[right2] + pen[right2] + 10
				if ndr < dist[left2]:
					dist[left2] = ndr
			cx -= 1
		cz += step
	return dist


func _dial_begin(pen: PackedInt32Array) -> void:
	var n := Defs.GRID * Defs.GRID
	var dist := PackedInt32Array()
	dist.resize(n)
	dist.fill(INF)
	if _dial_cnt.size() > 0:
		_dial_cnt.fill(0)
	_dial_extra.clear()
	_dial_dist = dist
	_dial_pen = pen
	_dial_idx = 0
	_dial_at = 0
	_dial_max = 0
	var seeds := st.sanctuary.cells
	var si := 0
	while si < seeds.size():
		var seed: int = seeds[si]
		si += 1
		_dial_dist[seed] = 0
		_dial_push(0, seed)


func _dial_grow(nd: int) -> void:
	var lim := _dial_lim
	if lim < 2048:
		lim = 2048
	while lim <= nd:
		lim *= 2
	_dial_cnt.resize(lim)
	_dial_cells.resize(lim * _DIAL_W)
	_dial_lim = lim


func _dial_extra_push(nd: int, nc: int) -> void:
	if _dial_extra.size() <= nd:
		_dial_extra.resize(nd + 1)
	var raw: Variant = _dial_extra[nd]
	var bucket: Array = raw if raw is Array else []
	bucket.append(nc)
	_dial_extra[nd] = bucket


## Корзина по точной цене. Пишем в поля объекта: локальная копия упакованного массива
## при записи отщепляется и правки теряются.
func _dial_push(nd: int, nc: int) -> void:
	if nd >= _dial_lim:
		_dial_grow(nd)
	var cntp: int = _dial_cnt[nd]
	if cntp < _DIAL_W:
		_dial_cells[nd * _DIAL_W + cntp] = nc
		_dial_cnt[nd] = cntp + 1
	else:
		_dial_extra_push(nd, nc)


func _dial_pump(budget_cells: int) -> bool:
	var dist := _dial_dist
	_dial_dist = PackedInt32Array()
	var pen := _dial_pen
	_dial_pen = PackedInt32Array()
	var cells := _dial_cells
	_dial_cells = PackedInt32Array()
	var cnts := _dial_cnt
	_dial_cnt = PackedInt32Array()
	var g := Defs.GRID
	var idx := _dial_idx
	var max_d := _dial_max
	var resume := _dial_at
	var expanded := 0
	var done := false
	var stop := false
	while true:
		if idx > max_d:
			done = true
			break
		var ncell: int = cnts[idx] if idx < cnts.size() else 0
		var extra_n := 0
		var extra_bucket: Array = []
		if idx < _dial_extra.size():
			var raw: Variant = _dial_extra[idx]
			if raw is Array:
				extra_bucket = raw
				extra_n = extra_bucket.size()
		var total := ncell + extra_n
		var i := resume
		resume = 0
		if total > 0:
			var base_i: int = idx * _DIAL_W
			while i < total:
				var cell: int = cells[base_i + i] if i < ncell else int(extra_bucket[i - ncell])
				i += 1
				if dist[cell] != idx:
					continue
				expanded += 1
				var cx: int = cell % g
				var cz: int = int(cell / g)
				var base: int = idx + pen[cell]
				var row: int = cz * g
				var nx: int = cx + 1
				if nx < g:
					var nc: int = row + nx
					if pen[nc] >= 0:
						var nd: int = base + 10
						if nd < dist[nc]:
							dist[nc] = nd
							if nd >= cnts.size():
								_dial_cnt = cnts
								_dial_cells = cells
								_dial_grow(nd)
								cnts = _dial_cnt
								cells = _dial_cells
								_dial_cnt = PackedInt32Array()
								_dial_cells = PackedInt32Array()
							var cntp: int = cnts[nd]
							if cntp < _DIAL_W:
								cells[nd * _DIAL_W + cntp] = nc
								cnts[nd] = cntp + 1
							else:
								_dial_extra_push(nd, nc)
							if nd > max_d:
								max_d = nd
				nx = cx - 1
				if nx >= 0:
					var nc2: int = row + nx
					if pen[nc2] >= 0:
						var nd2: int = base + 10
						if nd2 < dist[nc2]:
							dist[nc2] = nd2
							if nd2 >= cnts.size():
								_dial_cnt = cnts
								_dial_cells = cells
								_dial_grow(nd2)
								cnts = _dial_cnt
								cells = _dial_cells
								_dial_cnt = PackedInt32Array()
								_dial_cells = PackedInt32Array()
							var cntp2: int = cnts[nd2]
							if cntp2 < _DIAL_W:
								cells[nd2 * _DIAL_W + cntp2] = nc2
								cnts[nd2] = cntp2 + 1
							else:
								_dial_extra_push(nd2, nc2)
							if nd2 > max_d:
								max_d = nd2
				var nz: int = cz + 1
				if nz < g:
					var nc3: int = nz * g + cx
					if pen[nc3] >= 0:
						var nd3: int = base + 10
						if nd3 < dist[nc3]:
							dist[nc3] = nd3
							if nd3 >= cnts.size():
								_dial_cnt = cnts
								_dial_cells = cells
								_dial_grow(nd3)
								cnts = _dial_cnt
								cells = _dial_cells
								_dial_cnt = PackedInt32Array()
								_dial_cells = PackedInt32Array()
							var cntp3: int = cnts[nd3]
							if cntp3 < _DIAL_W:
								cells[nd3 * _DIAL_W + cntp3] = nc3
								cnts[nd3] = cntp3 + 1
							else:
								_dial_extra_push(nd3, nc3)
							if nd3 > max_d:
								max_d = nd3
				nz = cz - 1
				if nz >= 0:
					var nc4: int = nz * g + cx
					if pen[nc4] >= 0:
						var nd4: int = base + 10
						if nd4 < dist[nc4]:
							dist[nc4] = nd4
							if nd4 >= cnts.size():
								_dial_cnt = cnts
								_dial_cells = cells
								_dial_grow(nd4)
								cnts = _dial_cnt
								cells = _dial_cells
								_dial_cnt = PackedInt32Array()
								_dial_cells = PackedInt32Array()
							var cntp4: int = cnts[nd4]
							if cntp4 < _DIAL_W:
								cells[nd4 * _DIAL_W + cntp4] = nc4
								cnts[nd4] = cntp4 + 1
							else:
								_dial_extra_push(nd4, nc4)
							if nd4 > max_d:
								max_d = nd4
				nx = cx + 1
				nz = cz + 1
				if nx < g and nz < g and pen[row + nx] == 0 and pen[nz * g + cx] == 0:
					var nc5: int = nz * g + nx
					if pen[nc5] >= 0:
						var nd5: int = base + 14
						if nd5 < dist[nc5]:
							dist[nc5] = nd5
							if nd5 >= cnts.size():
								_dial_cnt = cnts
								_dial_cells = cells
								_dial_grow(nd5)
								cnts = _dial_cnt
								cells = _dial_cells
								_dial_cnt = PackedInt32Array()
								_dial_cells = PackedInt32Array()
							var cntp5: int = cnts[nd5]
							if cntp5 < _DIAL_W:
								cells[nd5 * _DIAL_W + cntp5] = nc5
								cnts[nd5] = cntp5 + 1
							else:
								_dial_extra_push(nd5, nc5)
							if nd5 > max_d:
								max_d = nd5
				nx = cx + 1
				nz = cz - 1
				if nx < g and nz >= 0 and pen[row + nx] == 0 and pen[nz * g + cx] == 0:
					var nc6: int = nz * g + nx
					if pen[nc6] >= 0:
						var nd6: int = base + 14
						if nd6 < dist[nc6]:
							dist[nc6] = nd6
							if nd6 >= cnts.size():
								_dial_cnt = cnts
								_dial_cells = cells
								_dial_grow(nd6)
								cnts = _dial_cnt
								cells = _dial_cells
								_dial_cnt = PackedInt32Array()
								_dial_cells = PackedInt32Array()
							var cntp6: int = cnts[nd6]
							if cntp6 < _DIAL_W:
								cells[nd6 * _DIAL_W + cntp6] = nc6
								cnts[nd6] = cntp6 + 1
							else:
								_dial_extra_push(nd6, nc6)
							if nd6 > max_d:
								max_d = nd6
				nx = cx - 1
				nz = cz + 1
				if nx >= 0 and nz < g and pen[row + nx] == 0 and pen[nz * g + cx] == 0:
					var nc7: int = nz * g + nx
					if pen[nc7] >= 0:
						var nd7: int = base + 14
						if nd7 < dist[nc7]:
							dist[nc7] = nd7
							if nd7 >= cnts.size():
								_dial_cnt = cnts
								_dial_cells = cells
								_dial_grow(nd7)
								cnts = _dial_cnt
								cells = _dial_cells
								_dial_cnt = PackedInt32Array()
								_dial_cells = PackedInt32Array()
							var cntp7: int = cnts[nd7]
							if cntp7 < _DIAL_W:
								cells[nd7 * _DIAL_W + cntp7] = nc7
								cnts[nd7] = cntp7 + 1
							else:
								_dial_extra_push(nd7, nc7)
							if nd7 > max_d:
								max_d = nd7
				nx = cx - 1
				nz = cz - 1
				if nx >= 0 and nz >= 0 and pen[row + nx] == 0 and pen[nz * g + cx] == 0:
					var nc8: int = nz * g + nx
					if pen[nc8] >= 0:
						var nd8: int = base + 14
						if nd8 < dist[nc8]:
							dist[nc8] = nd8
							if nd8 >= cnts.size():
								_dial_cnt = cnts
								_dial_cells = cells
								_dial_grow(nd8)
								cnts = _dial_cnt
								cells = _dial_cells
								_dial_cnt = PackedInt32Array()
								_dial_cells = PackedInt32Array()
							var cntp8: int = cnts[nd8]
							if cntp8 < _DIAL_W:
								cells[nd8 * _DIAL_W + cntp8] = nc8
								cnts[nd8] = cntp8 + 1
							else:
								_dial_extra_push(nd8, nc8)
							if nd8 > max_d:
								max_d = nd8
				if expanded >= budget_cells:
					_dial_at = i
					stop = true
					break
		if stop:
			break
		idx += 1
	if done:
		_dial_at = 0
	_dial_used = expanded
	_dial_idx = idx
	_dial_max = max_d
	_dial_dist = dist
	_dial_pen = pen
	_dial_cells = cells
	_dial_cnt = cnts
	return done
