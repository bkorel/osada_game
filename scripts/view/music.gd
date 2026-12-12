class_name Music
extends Node
## Фоновая музыка партии: пулы дня, ночи и боя.
## Ночью фракция волны берёт свой пул, «all» и пустая — общий.
## Кроссфейд между пулами; в пуле с несколькими треками один и тот же
## не повторяется, пока есть другой. Один файл в пуле — зацикливается.
## Возврат в пул раньше минуты продолжает тот же трек с места ухода,
## дольше — тот же трек с начала. На рассвете дневная мелодия меняется.
## Разовые звуки сюда не входят.

const DIR := "res://assets/audio/music/"
## Секунды кроссфейда при смене пула.
const CROSSFADE := 1.2
## Дольше этого перерыва (секунды) трек пула начинается сначала.
const RESUME_GAP := 60.0
## Сколько секунд без ударов по своим/замку держим бой, потом — пул фазы.
const BATTLE_HOLD := 5.0

## Списки файлов: доложить трек — дописать имя, правила не трогать.
## Старые ogg лежат рядом и в пулы не входят.
const POOLS: Dictionary = {
	"day": ["mus_day.mp3", "mus_day_2.mp3", "mus_day_3.mp3"],
	"night": ["mus_night.mp3", "mus_night_2.mp3", "mus_night_3.mp3"],
	"battle": ["mus_battle.mp3", "mus_battle_2.mp3", "mus_battle_3.mp3"],
	"night_horde": ["mus_night_horde.mp3", "mus_night_horde_2.mp3", "mus_night_horde_3.mp3"],
	"night_beasts": ["mus_night_beasts.wav", "mus_night_beasts_2.mp3", "mus_night_beasts_3.mp3"],
	"night_humans": ["mus_night_humans.mp3", "mus_night_humans_2.mp3", "mus_night_humans_3.mp3"],
	"night_necropolis": ["mus_night_dead.mp3", "mus_night_dead_2.mp3", "mus_night_dead_3.mp3"],
	"battle_horde": ["mus_battle_horde.mp3", "mus_battle_horde_2.mp3", "mus_battle_horde_3.mp3"],
	"battle_beasts": ["mus_battle_beasts.mp3", "mus_battle_beasts_2.mp3", "mus_battle_beasts_3.mp3"],
	"battle_humans": ["mus_battle_humans.mp3", "mus_battle_humans_2.mp3", "mus_battle_humans_3.mp3"],
	"battle_necropolis": ["mus_battle_dead.mp3", "mus_battle_dead_2.mp3", "mus_battle_dead_3.mp3"],
}

var _a: AudioStreamPlayer
var _b: AudioStreamPlayer
var _front: AudioStreamPlayer
var _pool := ""
## «day» или «night». Имя пула из этого, боя и фракции считает pool_name.
var _phase := "day"
## Фракция последней волны: horde, beasts, humans, necropolis, all или пусто.
var _faction := ""
var _battle_left := 0.0
var _last_file := ""
var _front_amp := 0.0
var _back_amp := 0.0
var _tween: Tween
## Файл, позиция и секунда ухода по пулу. Позиция нужна, чтобы короткий
## возврат продолжил тот же трек, а не запускал его с начала.
var _resume: Dictionary = {}
## Плеер активного пула: пока кроссфейд не кончился, это ещё не _front.
var _carrier: AudioStreamPlayer


func _ready() -> void:
	_a = _make_player("A")
	_b = _make_player("B")
	_front = _a


func _make_player(suffix: String) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.name = "Player" + suffix
	p.bus = "Master"
	p.volume_db = -80.0
	p.finished.connect(_on_finished.bind(p))
	add_child(p)
	return p


## Старт после сборки вида: фаза и фракция уже идущей ночи.
## Кто зашёл днём, фракция пустая — её назовёт wave.
func start(phase: String, faction: String = "") -> void:
	_phase = _norm_phase(phase)
	_faction = faction
	_battle_left = 0.0
	_goto(_current_pool())


func on_event(ev: Array) -> void:
	if ev.is_empty():
		return
	var kind := String(ev[0])
	if kind == "wave" and ev.size() > 1:
		_faction = String(ev[1])
		_goto(_current_pool())
		return
	if kind == "phase" and ev.size() > 1:
		var was_night := _phase == "night"
		_phase = _norm_phase(String(ev[1]))
		# Волна в том же ходе назовёт фракцию. До неё пул ночи не выбираем:
		# иначе кроссфейд стартует дважды.
		if _phase == "night":
			return
		# Длинная мелодия может не закончиться за день. Даже если бой ещё
		# слышен на рассвете, следующая дневная тема уже должна быть другой.
		if was_night and _resume.has("day"):
			var previous := _resume_file("day")
			_resume["day"] = {"file": _pick("day", previous), "at": _now(), "pos": 0.0}
		_goto(_current_pool())


## Удары врага по герою, солдату или строению — чужие ветки _on_fx не трогаем,
## нас зовут отдельным вызовом из Game.
func on_fx(kind: String) -> void:
	if kind == "hero_hit" or kind == "soldier_hit" or kind == "struct_hit":
		_battle_left = BATTLE_HOLD
		_goto(_current_pool())


## Ползунок в меню: громкость уже в GfxSettings, подтянуть игроков.
func apply_volume() -> void:
	_write_volumes()
	if GfxSettings.music_volume <= 0.0:
		_stop_all()
		_pool = ""
		return
	if _pool == "":
		_goto(_current_pool())


func _process(dt: float) -> void:
	if _battle_left > 0.0:
		_battle_left -= dt
		if _battle_left <= 0.0:
			_battle_left = 0.0
			_goto(_current_pool())


func _norm_phase(phase: String) -> String:
	return "night" if phase == "night" else "day"


## Имя пула: фаза «night» или день, идёт ли бой, фракция волны.
## Ночью horde, beasts, humans и necropolis — свои пулы.
## «all», пустая и любая другая — общие. Днём бой всегда общий.
static func pool_name(phase: String, battle: bool, faction: String) -> String:
	var night := phase == "night"
	var own := faction == "horde" or faction == "beasts" or faction == "humans" or faction == "necropolis"
	if battle:
		if night and own:
			return "battle_" + faction
		return "battle"
	if night and own:
		return "night_" + faction
	if night:
		return "night"
	return "day"


func _current_pool() -> String:
	return pool_name(_phase, _battle_left > 0.0, _faction)


func _goto(pool: String) -> void:
	if GfxSettings.music_volume <= 0.0:
		_stop_all()
		_pool = ""
		return
	if pool == _pool and _front != null and _front.playing:
		return
	var file := ""
	var pos := 0.0
	if pool != _pool:
		file = _resume_file(pool)
		if file != "":
			pos = _resume_pos(pool)
	if file == "":
		file = _pick(pool)
		pos = 0.0
	if file == "":
		return
	_remember(_pool)
	_pool = pool
	_cross_to(file, pool, pos)


func _pick(pool: String, previous: String = "") -> String:
	if not POOLS.has(pool):
		return ""
	var files: Array = POOLS[pool]
	if files.is_empty():
		return ""
	if files.size() == 1:
		return String(files[0])
	var choices: Array[String] = []
	for f in files:
		var name := String(f)
		if name != _last_file and name != previous:
			choices.append(name)
	if choices.is_empty():
		for f in files:
			choices.append(String(f))
	return choices[randi() % choices.size()]


func _cross_to(file: String, pool: String, pos: float) -> void:
	var stream := _load_stream(file, pool)
	if stream == null:
		return
	var back: AudioStreamPlayer = _b if _front == _a else _a
	_release_player(back)
	back.stop()
	back.stream = stream
	back.volume_db = _db(0.0)
	# Короткий возврат стартует с места ухода, долгий — с нуля.
	back.play(_in_track(stream, pos))
	_carrier = back
	_last_file = file
	if _tween != null:
		_tween.kill()
	_tween = create_tween()
	_tween.set_parallel(true)
	var from_front := _front_amp
	var from_back := 0.0
	_back_amp = from_back
	_tween.tween_method(func(v: float) -> void:
		_front_amp = lerpf(from_front, 0.0, v)
		_back_amp = lerpf(from_back, 1.0, v)
		_write_volumes()
	, 0.0, 1.0, CROSSFADE)
	_tween.chain().tween_callback(func() -> void:
		if _front != null:
			_release_player(_front)
			_front.stop()
		_front = back
		_front_amp = 1.0
		_back_amp = 0.0
		_write_volumes()
	)


## Снимок пула в момент ухода. Игрок в записи — чтобы поправить позицию,
## когда трек реально замолчит в конце кроссфейда.
func _remember(pool: String) -> void:
	if pool == "" or _last_file == "":
		return
	var p: AudioStreamPlayer = _carrier
	if p == null or not p.playing:
		return
	if not _file_in_pool(pool, _last_file):
		return
	_resume[pool] = {
		"file": _last_file,
		"pos": _in_track(p.stream, p.get_playback_position()),
		"at": _now(),
		"player": p,
	}


func _release_player(p: AudioStreamPlayer) -> void:
	if p == null:
		return
	var pos := -1.0
	if p.playing:
		pos = _in_track(p.stream, p.get_playback_position())
	for k in _resume.keys():
		var key: String = String(k)
		var info: Dictionary = _resume[key]
		var owner: AudioStreamPlayer = info.get("player") as AudioStreamPlayer
		if owner != p:
			continue
		if pos >= 0.0:
			info["pos"] = pos
		info.erase("player")
		_resume[key] = info


func _resume_file(pool: String) -> String:
	if not _resume.has(pool):
		return ""
	var info: Dictionary = _resume[pool]
	var file: String = String(info["file"])
	if not _file_in_pool(pool, file):
		return ""
	return file


func _resume_pos(pool: String) -> float:
	if not _resume.has(pool):
		return 0.0
	var info: Dictionary = _resume[pool]
	var at: float = float(info["at"])
	if _now() - at > RESUME_GAP:
		return 0.0
	return float(info["pos"])


func _file_in_pool(pool: String, file: String) -> bool:
	if not POOLS.has(pool):
		return false
	var files: Array = POOLS[pool]
	return files.has(file)


func _now() -> float:
	return float(Time.get_ticks_msec()) / 1000.0


## У зацикленного ogg позиция может уехать дальше длины файла.
func _in_track(stream: AudioStream, pos: float) -> float:
	if pos < 0.0:
		return 0.0
	if stream == null:
		return pos
	var length := stream.get_length()
	if length > 0.0 and pos > length:
		return fmod(pos, length)
	return pos


func _load_stream(file: String, pool: String) -> AudioStream:
	# Личные дневные записи остаются у игрока и не входят в экспорт игры.
	if pool == "day" and _file_in_pool(pool, file):
		var local_path := "user://music/day/" + file
		if FileAccess.file_exists(local_path):
			var track := AudioStreamMP3.load_from_file(local_path)
			if track != null and track.get_length() > 0.0:
				track.loop = false
				return track
	var path := DIR + file
	if not ResourceLoader.exists(path):
		push_warning("Музыка: нет файла %s" % path)
		return null
	var res: Resource = load(path)
	if res == null:
		push_warning("Музыка: не загрузился %s" % path)
		return null
	var stream: AudioStream = (res as AudioStream).duplicate()
	var files: Array = POOLS.get(pool, [])
	# Один трек в пуле — крутим по кругу; несколько — по окончании берём другой.
	var loop_one := files.size() <= 1
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = loop_one
	elif stream is AudioStreamMP3:
		(stream as AudioStreamMP3).loop = loop_one
	elif stream is AudioStreamWAV:
		var wav: AudioStreamWAV = stream as AudioStreamWAV
		if loop_one:
			wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
			# Импорт без петли оставляет конец нулём, и движок крутит пустой кусок.
			if wav.loop_end <= wav.loop_begin:
				var frames := roundi(wav.get_length() * float(wav.mix_rate))
				wav.loop_begin = 0
				wav.loop_end = maxi(frames, 1)
		else:
			wav.loop_mode = AudioStreamWAV.LOOP_DISABLED
	return stream


func _on_finished(p: AudioStreamPlayer) -> void:
	if p != _front:
		return
	if _tween != null and _tween.is_running():
		return
	if GfxSettings.music_volume <= 0.0 or _pool == "":
		return
	var files: Array = POOLS.get(_pool, [])
	if files.size() <= 1:
		return
	# Конец трека в многофайловом пуле: следующий без повторного кроссфейда.
	var file := _pick(_pool)
	var stream := _load_stream(file, _pool)
	if stream == null:
		return
	_front.stream = stream
	_front.volume_db = _db(GfxSettings.music_volume * _front_amp)
	_front.play()
	_last_file = file
	_carrier = _front


func _write_volumes() -> void:
	var master := GfxSettings.music_volume
	if _a != null:
		_a.volume_db = _db(master * (_front_amp if _front == _a else _back_amp))
	if _b != null:
		_b.volume_db = _db(master * (_front_amp if _front == _b else _back_amp))


func _db(linear: float) -> float:
	if linear <= 0.0001:
		return -80.0
	return linear_to_db(linear)


func _stop_all() -> void:
	_remember(_pool)
	if _tween != null:
		_tween.kill()
		_tween = null
	_release_player(_a)
	_release_player(_b)
	if _a != null:
		_a.stop()
	if _b != null:
		_b.stop()
	_front_amp = 0.0
	_back_amp = 0.0
	_carrier = null
