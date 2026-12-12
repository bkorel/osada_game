extends SceneTree
## Запуск через общую очередь с лимитом и ключом -s tools/music_resume_test.gd.

# Плееры и кроссфейд настоящие. Тишина в памяти не требует импорта музыки,
# а часы можно перевести за минутную границу без ожидания.
class TestMusic extends Music:
	var now := 0.0

	func _now() -> float:
		return now

	func _load_stream(_file: String, _pool_name: String) -> AudioStream:
		var wav := AudioStreamWAV.new()
		wav.format = AudioStreamWAV.FORMAT_16_BITS
		wav.mix_rate = 8000
		var samples := PackedByteArray()
		samples.resize(2 * wav.mix_rate * 30)
		wav.data = samples
		return wav


var _fails: Array[String] = []
var _completed := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var volume := GfxSettings.music_volume
	GfxSettings.music_volume = 1.0
	_dawn()
	_return_to_day(59.0, 7.0)
	_return_to_day(61.0, 0.0)
	GfxSettings.music_volume = volume
	# Звуковому потоку нужно время отпустить проигрыватели после stop().
	await create_timer(0.35).timeout
	_check(_completed == 2, "Один из переходов прервался до конца проверки")
	for message in _fails:
		print(message)
	print("MUSIC ok" if _fails.is_empty() else "MUSIC FAIL")
	quit(0 if _fails.is_empty() else 1)


func _dawn() -> void:
	var music := TestMusic.new()
	root.add_child(music)
	music.start("day")
	music._tween.custom_step(1.3)
	for fighting: bool in [false, true]:
		var last := music._last_file
		music.on_event(["phase", "night"])
		music.on_event(["wave", "horde"])
		music._tween.custom_step(1.3)
		if fighting:
			music.on_fx("hero_hit")
			music._tween.custom_step(1.3)
		music.now += 75.0
		music.on_event(["phase", "day"])
		music._tween.custom_step(1.3)
		if fighting:
			music._process(Music.BATTLE_HOLD)
			music._tween.custom_step(1.3)
		_check(music._pool == "day" and music._last_file != last and music._front.playing,
			"На рассвете повторилась вчерашняя мелодия")
		_position(music._front.get_playback_position(), 0.0, "Рассвет")
	music.free()


func _return_to_day(gap: float, expected: float) -> void:
	var music := TestMusic.new()
	root.add_child(music)
	music.start("day")
	music._tween.custom_step(1.3)
	var day := music._front
	var file := music._last_file
	day.seek(6.0)
	music.on_fx("hero_hit")
	_check(music._resume_file("day") == file and file != "", "Не сохранён дневной трек")
	_position(music._resume_pos("day"), 6.0, "При уходе из дня")

	# Разные позиции до и после затухания отличают _release_player от _remember.
	music._tween.custom_step(0.6)
	var battle := music._carrier
	_check(day != battle and day.playing and battle.playing, "Нет наложения треков")
	_check(is_equal_approx(day.volume_db, linear_to_db(0.5))
		and is_equal_approx(battle.volume_db, linear_to_db(0.5)),
		"Неверная громкость в середине кроссфейда")
	day.seek(7.0)
	music._tween.custom_step(0.7)
	_check(not day.playing and music._front == battle, "Дневной плеер не освобождён")
	_position(music._resume_pos("day"), 7.0, "После затухания")

	music.now = gap
	music._process(Music.BATTLE_HOLD)
	music._tween.custom_step(1.3)
	_check(music._pool == "day" and music._last_file == file and music._front.playing,
		"Через %d с не вернулся тот же трек" % gap)
	_position(music._front.get_playback_position(), expected, "Возврат через %d с" % gap)
	music.free()
	_completed += 1


func _position(actual: float, expected: float, stage: String) -> void:
	# Пока читаем позицию, звуковой поток может успеть обработать буфер.
	_check(absf(actual - expected) < 0.2, "%s — ожидалось %.1f с, получено %.3f с" % [
		stage, expected, actual])


func _check(ok: bool, message: String) -> void:
	if not ok:
		_fails.append(message)
