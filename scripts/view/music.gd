class_name Music
extends Node
## Фоновая музыка партии: пулы дня, ночи и боя.
## Кроссфейд между пулами; в пуле с несколькими треками один и тот же
## не повторяется, пока есть другой. Один файл в пуле — зацикливается.
## Разовые звуки сюда не входят.

const DIR := "res://assets/audio/music/"
## Секунды кроссфейда при смене пула.
const CROSSFADE := 1.2
## Сколько секунд без ударов по своим/замку держим бой, потом — пул фазы.
const BATTLE_HOLD := 5.0

## Списки файлов: доложить трек — дописать имя, правила не трогать.
const POOLS: Dictionary = {
	"day": ["day.ogg", "day-2.ogg"],
	"night": ["night.ogg"],
	"battle": ["battle.ogg"],
}

var _a: AudioStreamPlayer
var _b: AudioStreamPlayer
var _front: AudioStreamPlayer
var _pool := ""
var _phase_pool := "day"
var _battle_left := 0.0
var _last_file := ""
var _front_amp := 0.0
var _back_amp := 0.0
var _tween: Tween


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


## Старт после сборки вида: фаза из состояния («day» / «night»).
func start(phase: String) -> void:
	_phase_pool = _norm_phase(phase)
	_battle_left = 0.0
	_goto(_phase_pool)


func on_event(ev: Array) -> void:
	if ev.is_empty():
		return
	if String(ev[0]) == "phase" and ev.size() > 1:
		_phase_pool = _norm_phase(String(ev[1]))
		if _battle_left <= 0.0:
			_goto(_phase_pool)


## Удары врага по герою, солдату или строению — чужие ветки _on_fx не трогаем,
## нас зовут отдельным вызовом из Game.
func on_fx(kind: String) -> void:
	if kind == "hero_hit" or kind == "soldier_hit" or kind == "struct_hit":
		_battle_left = BATTLE_HOLD
		_goto("battle")


## Ползунок в меню: громкость уже в GfxSettings, подтянуть игроков.
func apply_volume() -> void:
	_write_volumes()
	if GfxSettings.music_volume <= 0.0:
		_stop_all()
		_pool = ""
		return
	if _pool == "":
		_goto(_phase_pool if _battle_left <= 0.0 else "battle")


func _process(dt: float) -> void:
	if _battle_left > 0.0:
		_battle_left -= dt
		if _battle_left <= 0.0:
			_battle_left = 0.0
			_goto(_phase_pool)


func _norm_phase(phase: String) -> String:
	return "night" if phase == "night" else "day"


func _goto(pool: String) -> void:
	if GfxSettings.music_volume <= 0.0:
		_stop_all()
		_pool = ""
		return
	if pool == _pool and _front != null and _front.playing:
		return
	var file := _pick(pool)
	if file == "":
		return
	_pool = pool
	_cross_to(file, pool)


func _pick(pool: String) -> String:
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
		if name != _last_file:
			choices.append(name)
	if choices.is_empty():
		for f in files:
			choices.append(String(f))
	return choices[randi() % choices.size()]


func _cross_to(file: String, pool: String) -> void:
	var stream := _load_stream(file, pool)
	if stream == null:
		return
	var back: AudioStreamPlayer = _b if _front == _a else _a
	back.stop()
	back.stream = stream
	back.volume_db = _db(0.0)
	back.play()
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
			_front.stop()
		_front = back
		_front_amp = 1.0
		_back_amp = 0.0
		_write_volumes()
	)


func _load_stream(file: String, pool: String) -> AudioStream:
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
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = files.size() <= 1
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
	if _tween != null:
		_tween.kill()
		_tween = null
	if _a != null:
		_a.stop()
	if _b != null:
		_b.stop()
	_front_amp = 0.0
	_back_amp = 0.0
