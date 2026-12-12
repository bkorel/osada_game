class_name Ambient
extends Node
## Эмбиент места героя этого клиента: одна подложка и один ближний источник.
## Подложка кроссфейдится парой плееров, как музыка: иначе две петли не наложить.
## Ближний — один плеер, без второй подложки. Разовые (звери, ворота) — ещё один,
## чтобы скрип не обрывал петлю. Стопкой петель это не крутится.
## Ползунка эффектов в GfxSettings нет, новый не заводим. Ноль в LEVEL глушит всё.
## amb_reed скопирован, но в правилах места ему нет — не играет.

const DIR := "res://assets/audio/sfx/"
## Секунды кроссфейда подложки. У музыки 1.2, здесь около одной.
const CROSS := 1.0
## Новое место должно подержаться: на кромке рощи иначе щёлкают две петли.
const HOLD_BED := 0.4
const HOLD_NEAR := 0.25
const SENSE_EVERY := 0.2
## Линейная громкость. Отдельного ползунка нет, музыку не занимаем.
const LEVEL := 1.0
const BED_MIX := 0.5
const NEAR_MIX := 0.72
const ONCE_MIX := 0.85
## Несколько метров до строения. Ниже 5.5 м от камня души до точки появления,
## чтобы гул не звучал на всём дворе.
const NEAR_M := 5.0
## Мельница крупнее точки декора: колесо слышно чуть дальше.
const MILL_M := 8.0
## Круг базы от ворот, склада или укрытия: в него входят дома и частокол.
const BASE_R := 36.0
const FOREST_R := 12.0
## Один ствол в поле — не лес.
const FOREST_MIN := 2
## Тот же круг, что WorldMap._pick_tree: база некрополиса, 55 м.
const DRY_R := 55.0
const RIVER_M := 11.0
const FORD_HALF := 8.0
const ROAD_ON := 0.45
const EDGE_M := 18.0
const RING_M := 2.6
const GATE_LAT := 2.2
const GATE_ALONG := 2.4
const GATE_GAP := 4.0
const WILD_GAP := 8.0
const WILD_ROLL := 1.6
const WILD_P := 0.2
const CASTLE_R := 46.0
const BUSH_M := 7.0
const TREE_M := 8.0

## Эти пять остаются wav, как приняли. Остальное — mp3.
const WAV := {
	"amb_wall_wind": true,
	"amb_forest_leaf": true,
	"amb_mage": true,
	"amb_soul": true,
	"amb_nest": true,
	# Перезапись 05.12.2026 громче тихих дублей и без молота: wav, не mp3.
	"amb_quarry": true,
	"amb_yard_day": true,
	"amb_yard_night": true,
	"amb_forge": true,
}

## Имена — ключи Defs.STRUCT и Defs.NODES, не выдуманные.
const NEAR_KIND := {
	"forge": "amb_forge",
	"barracks_sword": "amb_barracks",
	"barracks_bow": "amb_bow_house",
	"barracks_musket": "amb_musket_house",
	"hut": "amb_hut",
	"infirmary": "amb_infirmary",
	"mage_tower": "amb_mage",
	"watchtower": "amb_watch",
	"quarry": "amb_quarry",
	"mine": "amb_mine",
	"sanctuary": "amb_soul",
	"griffin_nest": "amb_nest",
	"storehouse": "amb_store",
	"workshop": "amb_workshop",
	"izba": "amb_farm",
	"shed": "amb_farm",
	"cottage": "amb_farm",
	"smokehouse": "amb_smoke",
	"barn": "amb_barn",
	"granary": "amb_barn",
	"camp_palisade": "amb_palisade",
}

var _st: GameState
var _hero_id := 0
var _phase := "day"
var _a: AudioStreamPlayer
var _b: AudioStreamPlayer
var _front: AudioStreamPlayer
var _near: AudioStreamPlayer
var _once: AudioStreamPlayer
var _front_amp := 0.0
var _back_amp := 0.0
var _bed := ""
var _bed_want := ""
var _bed_held := 0.0
var _near_name := ""
var _near_want := ""
var _near_held := 0.0
var _bed_goal := ""
var _near_goal := ""
var _sense_left := 0.0
var _tween: Tween
var _near_tween: Tween
var _cache: Dictionary = {}
var _mills: Array[Vector2] = []
var _bushes: Array[Vector2] = []
var _necro := Vector2(-15.0, -150.0)
var _gate_side: Dictionary = {}
var _gate_left := 0.0
var _wild_left := 0.0
var _wild_roll := WILD_ROLL
var _place: Dictionary = {}


func _ready() -> void:
	_a = _player("BedA")
	_b = _player("BedB")
	_front = _a
	_near = _player("Near")
	_once = _player("Once")


func _player(node_name: String) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.name = node_name
	p.bus = "Master"
	p.volume_db = -80.0
	add_child(p)
	return p


## Старт после сборки вида. Фазу дальше читаем из состояния.
func start(state: GameState, hero_id: int, phase: String) -> void:
	_st = state
	_hero_id = hero_id
	_phase = phase if phase != "" else state.phase
	_cache_world()


func _process(dt: float) -> void:
	if _st == null:
		return
	if _master() <= 0.0:
		_silence()
		return
	if _st.phase != "":
		_phase = _st.phase
	var hero: GameState.Hero = _st.heroes.get(_hero_id) as GameState.Hero
	if hero == null:
		_silence()
		return
	var pos := hero.pos
	_sense_left -= dt
	if _sense_left <= 0.0:
		_sense_left = SENSE_EVERY
		_place = _sense(pos)
		_bed_goal = bed_file(_place, _phase)
		_near_goal = _near_at(pos)
	_follow_bed(_bed_goal, dt)
	_follow_near(_near_goal, dt)
	if not _gates(pos, dt):
		_wildlife(pos, hero.moving, dt)


## Место и фаза на входе, имя файла подложки на выходе. Пусто — тишина.
## Первое подходящее сверху вниз. Частокол, мельница и разовые сюда не входят.
static func bed_file(place: Dictionary, phase: String) -> String:
	var night := phase == "night"
	if night:
		var camp := _camp_file(String(place.get("camp", "")))
		if camp != "":
			return _file_name(camp)
	if bool(place.get("yard", false)):
		return _file_name("amb_yard_night" if night else "amb_yard_day")
	if bool(place.get("wall", false)):
		return _file_name("amb_wall_wind")
	if bool(place.get("moat", false)):
		return _file_name("amb_moat")
	var water := String(place.get("water", ""))
	if water == "ford":
		return _file_name("amb_ford")
	if water == "river":
		return _file_name("amb_river")
	var forest := String(place.get("forest", ""))
	if forest != "":
		if forest == "dry":
			return _file_name("amb_dry")
		if night:
			return _file_name("amb_forest_night")
		if forest == "pine":
			return _file_name("amb_forest_pine")
		return _file_name("amb_forest_leaf")
	if bool(place.get("road", false)):
		return _file_name("amb_road")
	if bool(place.get("edge", false)):
		return _file_name("amb_mountain")
	if night and bool(place.get("field", false)):
		return _file_name("amb_cricket")
	return ""


static func _camp_file(faction: String) -> String:
	match faction:
		"horde":
			return "amb_camp_horde"
		"beasts":
			return "amb_camp_beasts"
		"humans":
			return "amb_camp_humans"
		"necropolis", "dead":
			return "amb_camp_dead"
		_:
			return ""


static func _file_name(stem: String) -> String:
	if stem == "":
		return ""
	if stem.ends_with(".wav") or stem.ends_with(".mp3"):
		return stem
	if WAV.has(stem):
		return stem + ".wav"
	return stem + ".mp3"


func _sense(pos: Vector3) -> Dictionary:
	var x := pos.x
	var z := pos.z
	var on_walk := _st.on_wall_walk(pos)
	var in_moat := _st.moat_at(WorldMap.cell_of(x, z))
	# На ходу по верху — ветер стены, даже если лестница ещё внутри квадрата двора.
	# Во рву кольцо не помечаем: иначе стена перебьёт ров по приоритету.
	var yard := _st.inside_walls(pos) and not on_walk
	var wall := on_walk or (not in_moat and _on_ring(x, z))
	var water := ""
	if absf(z - WorldMap.river_z(x)) <= RIVER_M:
		water = "ford" if absf(x - WorldMap.FORD_X) <= FORD_HALF else "river"
	return {
		"camp": _camp_at(x, z),
		"yard": yard,
		"wall": wall,
		"moat": in_moat,
		"water": water,
		"forest": _forest_kind(x, z),
		"road": WorldMap.road_mask(x, z) >= ROAD_ON,
		"edge": maxf(absf(x), absf(z)) >= Defs.HALF - EDGE_M,
		"field": true,
	}


func _camp_at(x: float, z: float) -> String:
	var best := BASE_R * BASE_R
	var faction := ""
	var p := Vector2(x, z)
	for raw in Defs.BASES:
		var base: Dictionary = raw
		var gate: Vector3 = base["gate"]
		var stock: Vector3 = base["stock"]
		var shelter: Vector3 = base["shelter"]
		var d := minf(p.distance_squared_to(Vector2(gate.x, gate.z)), p.distance_squared_to(Vector2(stock.x, stock.z)))
		d = minf(d, p.distance_squared_to(Vector2(shelter.x, shelter.z)))
		if d < best:
			best = d
			faction = String(base["faction"])
	return faction


func _on_ring(x: float, z: float) -> bool:
	var lim := RING_M * RING_M
	for s: GameState.Struct in _st.structs:
		if s.kind != "rwall" and s.kind != "rgate":
			continue
		if not s.alive():
			continue
		for raw_c in s.cells:
			var at := WorldMap.cell_center(int(raw_c))
			if _d2(x, z, at.x, at.z) <= lim:
				return true
	return false


## Сухостой — в круге некрополиса есть tree_dead, и листва его не перевешивает.
## Хвоя из набора генератора сухостой не отменяет: у модели нет пометки «мёртвый».
## Нет ни сухостоя, ни перевеса хвои или листвы — «any»: днём лиственный, ночью ночной.
func _forest_kind(x: float, z: float) -> String:
	var leaf := 0
	var pine := 0
	var dead := 0
	var r2 := FOREST_R * FOREST_R
	for n: GameState.ResNode in _st.nodes:
		if n.kind != "tree" or n.left <= 0:
			continue
		if _d2(x, z, n.pos.x, n.pos.z) > r2:
			continue
		var model := n.model
		if model.begins_with("tree_dead"):
			dead += 1
		elif model.begins_with("tree_pine"):
			pine += 1
		elif model.begins_with("tree_"):
			leaf += 1
	if leaf + pine + dead < FOREST_MIN:
		return ""
	if dead > 0 and dead >= leaf and _dry_spot(x, z):
		return "dry"
	if pine > leaf and pine >= dead:
		return "pine"
	if leaf > pine and leaf >= dead:
		return "leaf"
	return "any"


func _dry_spot(x: float, z: float) -> bool:
	var dx := x - _necro.x
	var dz := z - _necro.y
	return dx * dx + dz * dz <= DRY_R * DRY_R


func _near_at(pos: Vector3) -> String:
	var best := 1.0e12
	var stem := ""
	var near2 := NEAR_M * NEAR_M
	for i in _st.torch_lit.size():
		if _st.torch_lit[i] == 0:
			continue
		var t := _st.torch_pos(i)
		# Сквозь этажи ближний звук верхней чаши не перебивает двор.
		var d := pos.distance_squared_to(t)
		if d <= near2 and d < best:
			best = d
			stem = "amb_torch"
	for s: GameState.Struct in _st.structs:
		if not s.alive() or not NEAR_KIND.has(s.kind):
			continue
		var ds := _d2(pos.x, pos.z, s.pos.x, s.pos.z)
		if ds <= near2 and ds < best:
			best = ds
			stem = String(NEAR_KIND[s.kind])
	for n: GameState.ResNode in _st.nodes:
		if n.left <= 0 or not NEAR_KIND.has(n.kind):
			continue
		var dn := _d2(pos.x, pos.z, n.pos.x, n.pos.z)
		if dn <= near2 and dn < best:
			best = dn
			stem = String(NEAR_KIND[n.kind])
	var mill2 := MILL_M * MILL_M
	for m in _mills:
		var dm := _d2(pos.x, pos.z, m.x, m.y)
		if dm <= mill2 and dm < best:
			best = dm
			stem = "amb_mill"
	return _file_name(stem)


func _follow_bed(file: String, dt: float) -> void:
	if file == _bed:
		_bed_want = file
		_bed_held = 0.0
		return
	if _bed == "" and _front_amp <= 0.001 and _back_amp <= 0.001:
		_cross_bed(file)
		_bed_want = file
		_bed_held = 0.0
		return
	if file != _bed_want:
		_bed_want = file
		_bed_held = 0.0
		return
	_bed_held += dt
	if _bed_held >= HOLD_BED:
		_cross_bed(file)
		_bed_held = 0.0


func _cross_bed(file: String) -> void:
	if file == "":
		_bed = ""
		_fade_bed_out()
		return
	var stream := _stream(file, true)
	if stream == null or _a == null or _b == null:
		return
	_bed = file
	var back: AudioStreamPlayer = _b if _front == _a else _a
	back.stop()
	back.stream = stream
	back.volume_db = _db(0.0)
	back.play()
	if _tween != null:
		_tween.kill()
	_tween = create_tween()
	_tween.set_parallel(true)
	var from_front := _front_amp
	_back_amp = 0.0
	_tween.tween_method(func(v: float) -> void:
		_front_amp = lerpf(from_front, 0.0, v)
		_back_amp = lerpf(0.0, 1.0, v)
		_write_bed()
	, 0.0, 1.0, CROSS)
	_tween.chain().tween_callback(func() -> void:
		if _front != null and _front != back:
			_front.stop()
		_front = back
		_front_amp = 1.0
		_back_amp = 0.0
		_write_bed()
	)


func _fade_bed_out() -> void:
	if _tween != null:
		_tween.kill()
	var from_front := _front_amp
	var from_back := _back_amp
	_tween = create_tween()
	_tween.tween_method(func(v: float) -> void:
		_front_amp = lerpf(from_front, 0.0, v)
		_back_amp = lerpf(from_back, 0.0, v)
		_write_bed()
	, 0.0, 1.0, CROSS)
	_tween.tween_callback(func() -> void:
		if _a != null:
			_a.stop()
		if _b != null:
			_b.stop()
		_front_amp = 0.0
		_back_amp = 0.0
	)


func _write_bed() -> void:
	var master := _master() * BED_MIX
	_set_amp(_a, master * (_front_amp if _front == _a else _back_amp))
	_set_amp(_b, master * (_front_amp if _front == _b else _back_amp))


func _follow_near(file: String, dt: float) -> void:
	if file == _near_name:
		_near_want = file
		_near_held = 0.0
		return
	if _near_name == "" and file != "":
		_apply_near(file)
		return
	if file != _near_want:
		_near_want = file
		_near_held = 0.0
		return
	_near_held += dt
	if _near_held >= HOLD_NEAR:
		_apply_near(file)


func _apply_near(file: String) -> void:
	_near_name = file
	_near_want = file
	_near_held = 0.0
	if _near_tween != null:
		_near_tween.kill()
		_near_tween = null
	if _near == null:
		return
	if file == "":
		_near.stop()
		return
	var stream := _stream(file, true)
	if stream == null:
		_near.stop()
		return
	if _near.stream == stream and _near.playing:
		_near.volume_db = _db(_master() * NEAR_MIX)
		return
	_near.stream = stream
	_near.volume_db = _db(0.0)
	_near.play()
	_near_tween = create_tween()
	_near_tween.tween_method(func(v: float) -> void:
		if _near != null:
			_near.volume_db = _db(_master() * NEAR_MIX * v)
	, 0.0, 1.0, 0.35)


## События пересечения ворот нет: створка — порог по позиции, один раз на переход.
## Сторону за створом забываем, обход вокруг ворот не скрипит.
func _gates(pos: Vector3, dt: float) -> bool:
	_gate_left = maxf(_gate_left - dt, 0.0)
	var creak := false
	for s: GameState.Struct in _st.structs:
		if s.kind != "gate" and s.kind != "cdoor" and s.kind != "rgate":
			continue
		if not s.alive():
			_gate_side.erase(s.id)
			continue
		var fwd := GameState.struct_forward(s)
		var rel_x := pos.x - s.pos.x
		var rel_z := pos.z - s.pos.z
		var along := rel_x * fwd.x + rel_z * fwd.z
		var lat := rel_x * fwd.z - rel_z * fwd.x
		if absf(along) > GATE_ALONG or absf(lat) > GATE_LAT:
			_gate_side.erase(s.id)
			continue
		var side := 1 if along >= 0.0 else -1
		var prev := int(_gate_side.get(s.id, 0))
		_gate_side[s.id] = side
		if prev != 0 and prev != side and _gate_left <= 0.0:
			creak = true
	if not creak:
		return false
	if _play_once("amb_gate"):
		_gate_left = GATE_GAP
		_wild_left = maxf(_wild_left, GATE_GAP)
	return true


func _wildlife(pos: Vector3, moving: bool, dt: float) -> void:
	_wild_left = maxf(_wild_left - dt, 0.0)
	if _wild_left > 0.0:
		return
	_wild_roll -= dt
	if _wild_roll > 0.0:
		return
	_wild_roll = WILD_ROLL
	var choices := _wild_choices(pos, moving)
	if choices.is_empty() or randf() > WILD_P:
		return
	if _play_once(choices[randi() % choices.size()]):
		_wild_left = WILD_GAP


func _wild_choices(pos: Vector3, moving: bool) -> Array[String]:
	var out: Array[String] = []
	if _phase != "night" and Vector2(pos.x, pos.z).length() <= CASTLE_R:
		out.append("amb_crow")
	if String(_place.get("water", "")) != "":
		out.append("amb_gull")
	var bush := _near_list(_bushes, pos.x, pos.z, BUSH_M)
	if bush:
		out.append("amb_sparrow")
		if moving:
			out.append("amb_wing_up")
	if moving and _near_tree(pos.x, pos.z, TREE_M):
		out.append("amb_squirrel")
	if moving and _open_ground():
		out.append("amb_hare")
	return out


func _open_ground() -> bool:
	if bool(_place.get("yard", false)) or bool(_place.get("wall", false)):
		return false
	if bool(_place.get("moat", false)) or bool(_place.get("road", false)):
		return false
	if bool(_place.get("edge", false)):
		return false
	if String(_place.get("camp", "")) != "" or String(_place.get("water", "")) != "":
		return false
	if String(_place.get("forest", "")) != "":
		return false
	return true


func _near_tree(x: float, z: float, radius: float) -> bool:
	var r2 := radius * radius
	for n: GameState.ResNode in _st.nodes:
		if n.kind != "tree" or n.left <= 0:
			continue
		if _d2(x, z, n.pos.x, n.pos.z) <= r2:
			return true
	return false


func _near_list(points: Array[Vector2], x: float, z: float, radius: float) -> bool:
	var r2 := radius * radius
	for p in points:
		if _d2(x, z, p.x, p.y) <= r2:
			return true
	return false


func _cache_world() -> void:
	_mills.clear()
	_bushes.clear()
	for raw in Defs.BASES:
		var base: Dictionary = raw
		if String(base["faction"]) != "necropolis":
			continue
		var gate: Vector3 = base["gate"]
		_necro = Vector2(gate.x, gate.z)
		break
	for raw_d in _st.map.decor:
		var d: Dictionary = raw_d
		if not d.has("pos"):
			continue
		var model := String(d.get("model", ""))
		var at: Vector3 = d["pos"]
		if model == "mill":
			_mills.append(Vector2(at.x, at.z))
		elif model.begins_with("bush"):
			_bushes.append(Vector2(at.x, at.z))


func _play_once(stem: String) -> bool:
	var stream := _stream(_file_name(stem), false)
	if stream == null or _once == null:
		return false
	_once.stream = stream
	_once.volume_db = _db(_master() * ONCE_MIX)
	_once.play()
	return true


func _stream(file: String, looped: bool) -> AudioStream:
	if file == "":
		return null
	var cached: AudioStream = _cache.get(file) as AudioStream
	if cached == null:
		if _cache.has(file):
			return null
		var path := DIR + file
		if not ResourceLoader.exists(path):
			return null
		cached = load(path) as AudioStream
		if cached == null:
			return null
		_cache[file] = cached
	_set_loop(cached, looped)
	return cached


func _set_loop(stream: AudioStream, looped: bool) -> void:
	if stream is AudioStreamMP3:
		var mp3 := stream as AudioStreamMP3
		mp3.loop = looped
	elif stream is AudioStreamWAV:
		var wav := stream as AudioStreamWAV
		if looped:
			wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
			# Импорт без петли оставляет конец нулём или −1, и движок крутит пустой кусок.
			if wav.loop_end <= wav.loop_begin:
				var frames := roundi(wav.get_length() * float(wav.mix_rate))
				wav.loop_begin = 0
				wav.loop_end = maxi(frames, 1)
		else:
			wav.loop_mode = AudioStreamWAV.LOOP_DISABLED
	elif stream is AudioStreamOggVorbis:
		var ogg := stream as AudioStreamOggVorbis
		ogg.loop = looped


func _master() -> float:
	return LEVEL


func _set_amp(p: AudioStreamPlayer, linear: float) -> void:
	if p == null:
		return
	p.volume_db = _db(linear)


func _db(linear: float) -> float:
	if linear <= 0.0001:
		return -80.0
	return linear_to_db(linear)


func _d2(x: float, z: float, px: float, pz: float) -> float:
	var dx := x - px
	var dz := z - pz
	return dx * dx + dz * dz


func _silence() -> void:
	if _tween != null:
		_tween.kill()
		_tween = null
	if _near_tween != null:
		_near_tween.kill()
		_near_tween = null
	_front_amp = 0.0
	_back_amp = 0.0
	_bed = ""
	_bed_want = ""
	_bed_goal = ""
	_near_name = ""
	_near_want = ""
	_near_goal = ""
	if _a != null:
		_a.stop()
	if _b != null:
		_b.stop()
	if _near != null:
		_near.stop()
	if _once != null:
		_once.stop()
