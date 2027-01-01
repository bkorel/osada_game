class_name Sfx
extends Node
## Разовые звуки по событиям fx, выстрелу орудия и фазе суток.

const DIR := "res://assets/audio/sfx/"
const VOICES := 24
## Шаги и обычные эффекты берут только каналы за резервом.
const RESERVED_VOICES := 8
const MIN_GAIN := 0.001
## Соседние кадры и сетевые пакеты могут принести части одного залпа.
const COMBAT_WINDOW_MS := 45
## У самого героя сторона меняется плавно. Даже на краю слышны оба канала.
const PAN_CENTER_M := 3.0
const PAN_LIMIT := 0.35
const IMPORTANT := {
	"horn": true, "dawn": true, "bell": true, "dusk": true, "boulder": true, "crack": true,
	"orc_hurt": true, "ogre_hurt": true, "orc_die": true, "ogre_die": true, "die_big": true,
}
const VARIANTS := {
	"ranger_rain": true,
	"step_armor": true, "step_leather": true, "step_cloth": true, "step_gob": true,
	"step_skel": true, "step_zom": true, "step_wolf": true, "sword_flesh": true, "bow_loose": true,
}
## Замах звучит под ударом. Залп и голоса магов оставляют место крикам раненых.
const COMBAT_GAIN := {
	"sword_air": 0.24, "musket_shot": 0.55, "firearrow_loose": 0.6,
	"mage_cast_fire": 0.36, "mage_cast_frost": 0.4, "dark_cast": 0.42,
	"sham_cast": 0.4, "necro_cast": 0.4, "lich_cast": 0.45,
	"ice_breath": 0.5, "dragon_fire": 0.5, "skel_rise": 0.55, "skarch_rise": 0.55,
	"zom_rise": 0.55, "lich_rise": 0.55,
}
## Крики толпы берут только последние три канала. Предупреждения сохраняют свой резерв.
const CROWD_VOICES := 3
const CRY_PITCH := [1.0, 0.96, 1.04]
enum Priority { STEP, CROWD, EFFECT, HERO, IMPORTANT }

class Voice:
	var player := AudioStreamPlayer.new()
	var priority := Priority.STEP
	var gain := 0.0
	var _side: AudioStreamPlayer2D
	var _pan := 0.0

	func playing() -> bool:
		return player.playing or (_side != null and _side.playing)

	func start(stream: AudioStream, pitch: float, pan: float, bus: StringName = &"Master") -> void:
		# Один слот играет либо обычный звук, либо направленный. Рог и голоса
		# после вытеснения удара идут через прежний проигрыватель без панорамы.
		if is_zero_approx(pan):
			if _side != null:
				_side.stop()
			player.bus = bus
			player.stream = stream
			player.pitch_scale = pitch
			player.volume_db = linear_to_db(gain)
			player.play()
			return
		player.stop()
		if _side == null:
			_side = AudioStreamPlayer2D.new()
			_side.area_mask = 0
			# Расстояние уже учтено в gain. Здесь нужна только доля ширины экрана.
			_side.attenuation = 0.0
			# При штатной силе 2D 0,5 получаем веса (1 ± pan) / 2.
			_side.panning_strength = 2.0
			player.add_child(_side)
			_side.get_viewport().size_changed.connect(_place)
		_pan = pan
		_place()
		_side.bus = bus
		_side.stream = stream
		_side.pitch_scale = pitch
		# В центре Godot 2D даёт по 0,5 на канал. Сохраняем суммарную мощность.
		_side.volume_linear = gain * 2.0 / sqrt(1.0 + pan * pan)
		_side.play()

	func _place() -> void:
		var size := _side.get_viewport_rect().size
		_side.max_distance = maxf(size.x, 1.0)
		_side.position = size * Vector2(0.5 + _pan, 0.5)

const WAR_CRY := ["for_the_castle", "for_our_own", "hold_the_line"]
const BARK_CHANCE := 0.25
const BARK_PAUSE_MS := 8000
## Доля жребия, при которой берётся свой набор, а не обычный выкрик.
const BARK_CUSTOM_CHANCE := 0.5
const BARK_LINES: Array[String] = [
	"thats_it", "take_that", "here_you_go",
	"almost", "already_done", "and_another", "back_to_the_fight",
	"break_their_line", "broke_through", "castle_stands", "caught_you",
	"come_on_then", "dont_twitch", "down_you_go", "easy",
	"enough", "fall_back", "for_our_own", "for_the_castle",
	"gate_holds", "go_to_sleep", "good_strike", "got_you",
	"had_you", "had_your_chance", "hold_the_line", "hold_the_wall",
	"in_my_sight", "keep_coming", "lie_here", "next",
	"nice", "nice_try", "not_past_me", "not_quick_enough",
	"not_so_fast", "not_today", "now_what", "off_the_walls",
	"oh_yes", "one_less", "out_of_my_way", "quiet_now",
	"right_there", "saw_that", "shouldnt_have", "stay_down",
	"stay_there", "still_here", "still_holding", "still_standing",
	"there_it_is", "to_the_ground", "too_close", "too_noisy",
	"too_slow", "try_again", "watch_your_step", "we_hold",
	"wont_get_away", "wont_pass", "wrong_way", "your_end",
]
const BARK_CUSTOM := {
	"spider": ["bugs"],
	"ram": ["fell_apart", "pile_of_sticks"],
	"trebuchet": ["fell_apart", "pile_of_sticks"],
	"siege_tower": ["fell_apart", "pile_of_sticks"],
	"zeppelin": ["fell_apart", "pile_of_sticks"],
	"dragon": ["dragon_down", "fold_wings"],
	"ice_dragon": ["dragon_down", "fold_wings"],
	"wyvern": ["wyvern_down", "from_the_sky"],
	"wolf": ["down_dog", "no_growl"],
	"bat": ["beast_down", "bat_down"],
	"goblin": ["drop_torch", "torch_out"],
	"crossbowman": ["shooter_down", "i_warned_you"],
	"fire_archer": ["shooter_down", "i_warned_you"],
	"skel_archer": ["shooter_down", "i_warned_you"],
}
const BARK_PREFIX := {"hero_meshy": "hero_m_bark_", "hero_red": "hero_f_bark_"}

var _streams: Dictionary = {}
var _voices: Array[Voice] = []
var _clips := {}
var _next_variant := {}
var _combat_pending := {}
## Состояние партии: по id в fx видно вид врага и залежи. Вид его не меняет.
var st: GameState
## Чей герой слушает. Нет героя — удар на полную, сервер без вида сюда не доходит.
var hear_id := -1
var camera_right := Vector3.ZERO
var seen: Callable
## Имя, которое выбрал SfxCombat. Пустое — у события нет отдельного удара.
var combat_cue := ""
var _hero_voice: AudioStreamPlayer
var _next_bark_at := 0
var _last_bark := ""
var _cry_pitch := {}
var _war_cry_waiting := false
var _replaced_cue := ""
var _combo_target := -1
var _combat_bus: StringName = &"Master"


## Отдельный запас по громкости для одновременных ударов и криков.
## Общую шину не трогаем: музыка и сигналы сохраняют прежнюю динамику.
func _enter_tree() -> void:
	_combat_bus = StringName("Combat_%d" % get_instance_id())
	var index := AudioServer.bus_count
	AudioServer.add_bus()
	AudioServer.set_bus_name(index, _combat_bus)
	AudioServer.set_bus_send(index, &"Master")
	var limiter := AudioEffectHardLimiter.new()
	limiter.pre_gain_db = -6.0
	limiter.ceiling_db = -7.5
	AudioServer.add_bus_effect(index, limiter)


func _exit_tree() -> void:
	var index := AudioServer.get_bus_index(_combat_bus)
	if index > 0:
		AudioServer.remove_bus(index)
	_combat_bus = &"Master"


func _ready() -> void:
	for clip: String in [
		"horn", "dusk", "sword", "ballista", "catapult",
		"boulder", "crack", "die_big", "dawn", "bell",
	]:
		_load_clip(clip)
	for clip: String in SfxCombat.CLIPS:
		_load_clip(clip)
	for _i in VOICES:
		var voice := Voice.new()
		voice.player.bus = "Master"
		add_child(voice.player)
		_voices.append(voice)

	# Отдельный голосовой канал: обычные эффекты переиспользуют свой пул.
	_hero_voice = AudioStreamPlayer.new()
	_hero_voice.bus = "Master"
	add_child(_hero_voice)
	for prefix: String in BARK_PREFIX.values():
		for line: String in _bark_names():
			var name := prefix + line
			var path := DIR + name + ".mp3"
			if ResourceLoader.exists(path):
				_streams[name] = load(path)


func _process(_dt: float) -> void:
	if _war_cry_waiting and not _hero_voice.playing:
		_war_cry()
	var now := Time.get_ticks_msec()
	for name: String in _combat_pending.keys():
		_flush_combat(name, now)


## Оставляем выбор двух ближайших, дальность и варианты общему микшеру шагов.
## Он сам прибавит dt. У героев порог должен сработать только в кадре касания.
func tick_voices(heroes: Dictionary, dt: float) -> void:
	SfxVoices._bind(self)
	for id in st.heroes:
		var view: UnitView = heroes.get(id)
		var step := view != null and view.visible and view.hero_tools != null and view.hero_tools.stepped
		SfxVoices._step_acc["h:%d" % id] = SfxVoices.HERO_STEP_GAP if step else -dt
	SfxVoices.tick(self, hear_id, dt)


## У каждого варианта сначала ищем wav, затем mp3. Отсутствие тоже запоминаем.
func _load_clip(name: String) -> AudioStream:
	if _streams.has(name):
		return _streams[name]
	var stream: AudioStream
	for ext in [".wav", ".mp3"]:
		var path := DIR + name + String(ext)
		if ResourceLoader.exists(path):
			stream = load(path) as AudioStream
			if stream != null:
				break
	_streams[name] = stream
	return stream


func _clip_names(name: String) -> Array[String]:
	if _clips.has(name):
		return _clips[name]
	var choices: Array[String] = []
	if not name.is_empty():
		if _load_clip(name) != null:
			choices.append(name)
		if VARIANTS.has(name):
			for suffix in ["_2", "_3"]:
				var variant := name + String(suffix)
				if _load_clip(variant) != null:
					choices.append(variant)
	_clips[name] = choices
	return choices


func has_cue(name: String) -> bool:
	return not _clip_names(name).is_empty()


func play(name: String, gain: float = 1.0, pitch: float = 1.0, priority: Priority = Priority.EFFECT, pan: float = 0.0) -> bool:
	if gain <= MIN_GAIN:
		return false
	var choices := _clip_names(name)
	if choices.is_empty():
		return false
	if IMPORTANT.has(name):
		priority = Priority.IMPORTANT
	elif priority == Priority.EFFECT and name.begins_with("step_"):
		priority = Priority.STEP
	var voice := _pick_voice(priority, gain)
	if voice == null:
		return false
	var index := int(_next_variant.get(name, 0))
	if priority == Priority.CROWD:
		var tone := int(_cry_pitch.get(name, 0))
		pitch = CRY_PITCH[tone]
		_cry_pitch[name] = (tone + 1) % CRY_PITCH.size()
	var clip := choices[index]
	var stream: AudioStream = _streams[clip]
	if choices.size() > 1:
		_next_variant[name] = (index + 1) % choices.size()
	voice.priority = priority
	voice.gain = gain
	var direct := name in ["horn", "bell", "dawn", "dusk", "crack", "boulder"]
	voice.start(stream, pitch, pan, &"Master" if direct else _combat_bus)
	return true


func play_cue(name: String, gain: float = 1.0) -> bool:
	if name.begins_with("step_") or name.begins_with("wing_") or name.begins_with("hero_") or name.begins_with("ogre_"):
		return play(name, gain)
	# Смерть пачки или взмах сразу многих бойцов не должны забить весь пул.
	var priority := Priority.IMPORTANT if IMPORTANT.has(name) else Priority.CROWD
	return gain > MIN_GAIN and _queue_combat(name, gain, 1.0, priority)


func _pick_voice(priority: Priority, gain: float) -> Voice:
	var first := 0 if priority == Priority.IMPORTANT else RESERVED_VOICES
	if priority == Priority.CROWD:
		first = maxi(first, _voices.size() - CROWD_VOICES)
	var weakest: Voice
	for i in range(first, _voices.size()):
		var voice := _voices[i]
		if not voice.playing():
			return voice
		if voice.priority == Priority.IMPORTANT or voice.priority > priority:
			continue
		if voice.priority == priority and voice.gain >= gain:
			continue
		if weakest == null or voice.priority < weakest.priority or (voice.priority == weakest.priority and voice.gain < weakest.gain):
			weakest = voice
	return weakest


func cue_length(name: String) -> float:
	var stream := _load_clip(name) if not name.is_empty() else null
	return stream.get_length() if stream != null else 0.0


## Один клип на группу совпавших ударов или выстрелов, на громкости ближайшего.
func _queue_combat(name: String, gain: float, pitch: float = 1.0, priority: Priority = Priority.EFFECT, pan: float = 0.0, group := "") -> bool:
	if not has_cue(name):
		return false
	if gain > MIN_GAIN:
		var now := Time.get_ticks_msec()
		var key := name if group.is_empty() else group
		_flush_combat(key, now)
		if _combat_pending.has(key):
			var pending: Dictionary = _combat_pending[key]
			# Сторона учитывает весь залп, даже если первый и самый громкий слева.
			pending["weight"] += gain
			pending["pan"] = lerpf(pending["pan"], pan, gain / float(pending["weight"]))
			# Громкость берём у ближайшей цели, акцент третьего удара сохраняем на весь взмах.
			var current := int(pending["priority"])
			var louder := gain > float(pending["gain"])
			pending["gain"] = maxf(float(pending["gain"]), gain)
			if priority > current or (priority == current and louder):
				pending["pitch"] = pitch
				pending["priority"] = priority
		else:
			_combat_pending[key] = {"clip": name, "until": now + COMBAT_WINDOW_MS, "gain": gain,
				"pitch": pitch, "priority": priority, "pan": pan, "weight": gain}
	return true


func _flush_combat(key: String, now: int) -> void:
	var pending: Dictionary = _combat_pending.get(key, {})
	if pending.is_empty() or now < int(pending["until"]):
		return
	_combat_pending.erase(key)
	var name: String = pending.clip
	play(name, float(pending["gain"]) * float(COMBAT_GAIN.get(name, 1.0)), pending["pitch"], pending["priority"], pending["pan"])


## События fx с сервера. Рог, колокол, закат и фраза героя без дистанции.
func on_fx(kind: String, pos: Vector3, a: Variant, b: Variant) -> void:
	var far := _hear_mul(pos)
	SfxVoices.on_fx(self, kind, a, b, far)
	SfxCombat.on_fx(self, kind, a, b)
	var cue := combat_cue
	combat_cue = ""
	# В пакете за приёмом сразу идёт его обычный взмах или выстрел. Заменяем только этот звук.
	var replaced := _replaced_cue
	_replaced_cue = ""
	if not replaced.is_empty() and cue == replaced:
		return
	if kind == "cannon_fire":
		on_fire("cannon", pos)
		return
	if kind == "ability":
		_ability(pos, a, b)
		return
	if kind == "rain":
		# Тетива уже прозвучала при выпуске. Здесь слышны подлёт и касание.
		var pitch := [1.08, 0.94, 1.0, 1.12, 0.9]
		_queue_combat("ranger_rain", far * 0.34, pitch[(int(b) - 1) % pitch.size()], Priority.HERO, _pan_at(pos))
		return
	if kind == "combo_hit":
		# Между маркером и hit может прийти цифра урона. Снимка героя не ждём.
		_combo_target = int(b)
		return
	var pan := 0.0
	match kind:
		"hit", "hero_hit", "soldier_hit", "struct_hit", "shoot", "combat_sound", "frost_hit", "boom":
			pan = _pan_at(pos)
	if kind == "hit" and _combo_target >= 0:
		var heavy: bool = a == _combo_target and b == "sword"
		_combo_target = -1
		if heavy and _queue_combat(cue, far, 0.78, Priority.HERO, pan):
			return
	# Каталог играет сам. Меч, баллиста и катапульта не дублируют его своим старым файлом.
	var has_combat := _queue_combat(cue, far, 1.0, Priority.EFFECT, pan)
	match kind:
		"horn":
			play("horn")
		"dusk":
			play("dusk")
		"bell":
			play("bell")
		"hit":
			# Валун здесь не подменяем. Старый меч — только если каталожного файла нет.
			if String(b) == "sword" and not has_combat:
				_queue_combat("sword", far, 1.0, Priority.EFFECT, pan)
		"boom":
			# Валун в _land: свой 1.6, вражеский 0.8. Шар 1.1 и бочка 1.3 — звук каталога выше.
			var r := float(a)
			if is_equal_approx(r, 1.6) or is_equal_approx(r, 0.8):
				_queue_combat("boulder", far)
		"struct_hit":
			# Новый удар уже звучит сам. Треск — только там, где своего клипа нет.
			if not has_combat:
				_queue_combat("crack", far)
		"collapse":
			_queue_combat("crack", far)
		"die":
			# Свой крик смерти уже сыграл SfxVoices. Нет файла — крупный враг как раньше.
			if _big_enemy(String(b)) and not SfxVoices.has_death(String(b)):
				_queue_combat("die_big", far)
		"hero_kill":
			_bark(String(a), String(b))


## Выбираем по облику, а не по номеру игрока. Рывок и отскок слышны там, где он приземлился.
func _ability(origin: Vector3, id: Variant, data: Variant) -> void:
	if st == null or not data is Array or data.size() < 2 or not data[1] is Vector3:
		return
	var h: GameState.Hero = st.heroes.get(id)
	if h == null:
		return
	var slot := int(data[0])
	var target: Vector3 = data[1]
	if h.look == "hero_meshy":
		match slot:
			1:
				if _queue_combat("sword_air", _hear_mul(origin) * 1.6, 0.76, Priority.HERO, _pan_at(origin)):
					_replaced_cue = "sword_air"
			2:
				_queue_combat("step_armor", _hear_mul(target) * 0.72, 0.8, Priority.HERO)
			3:
				_war_cry()
	elif h.look == "hero_red":
		match slot:
			1, 3:
				var pitch := 1.16 if slot == 1 else 0.84
				if _queue_combat("bow_loose", _hear_mul(origin), pitch, Priority.HERO, _pan_at(origin)):
					_replaced_cue = "xbow_hero"
			2:
				# Сам выстрел уже приходит с места отскока.
				_queue_combat("step_leather", _hear_mul(target) * 0.6, 0.9, Priority.HERO)


## Без слушателя ранний fx остаётся в центре на полной громкости.
func _hear_offset(pos: Vector3) -> Vector3:
	if hear_id < 0 or st == null:
		return Vector3.ZERO
	var h: GameState.Hero = st.heroes.get(hear_id)
	if h == null:
		return Vector3.ZERO
	return Vector3(pos.x - h.pos.x, 0.0, pos.z - h.pos.z)


func _hear_mul(pos: Vector3) -> float:
	return SfxCombat.hear_gain(_hear_offset(pos).length())


func _pan_at(pos: Vector3) -> float:
	# В тумане сохраняем прежнюю слышимость, но не выдаём сторону цели.
	if not seen.is_valid() or not seen.call(pos.x, pos.z):
		return 0.0
	var offset := _hear_offset(pos)
	return PAN_LIMIT * offset.dot(camera_right) / sqrt(offset.length_squared() + PAN_CENTER_M * PAN_CENTER_M)


func _bark(look: String, enemy: String) -> void:
	var now := Time.get_ticks_msec()
	if _war_cry_waiting or _hero_voice.playing or now < _next_bark_at or randf() >= BARK_CHANCE:
		return
	var prefix: String = BARK_PREFIX.get(look, "")
	if prefix.is_empty():
		return
	var general := _ready_lines(prefix, BARK_LINES)
	var custom_lines: Array = BARK_CUSTOM.get(enemy, [])
	var custom := _ready_lines(prefix, custom_lines)
	# Свой набор не вытесняет обычный выкрик: жребий делит их пополам.
	var pool := bark_pool(enemy, randf(), not custom.is_empty(), not general.is_empty())
	var choices := custom if pool == "custom" else general
	_say(prefix, choices)


func _war_cry() -> void:
	# Клич — команда игрока. Если ещё звучит добивание, даём ему договорить.
	_war_cry_waiting = _hero_voice.playing
	if not _war_cry_waiting:
		var prefix: String = BARK_PREFIX["hero_meshy"]
		_say(prefix, _ready_lines(prefix, WAR_CRY))


func _say(prefix: String, choices: Array[String]) -> void:
	if choices.is_empty():
		return
	var line: String = choices.pick_random()
	_hero_voice.stream = _streams[prefix + line]
	_hero_voice.play()
	_last_bark = line
	_next_bark_at = Time.get_ticks_msec() + BARK_PAUSE_MS


## «custom», если у врага есть загруженные свои реплики и выпал их жребий.
## Иначе «general»: у врага нет своего набора, он не загружен, либо выпал обычный выкрик.
static func bark_pool(enemy: String, roll: float, custom_ready: bool, general_ready: bool) -> String:
	if custom_ready and BARK_CUSTOM.has(enemy) and (not general_ready or roll < BARK_CUSTOM_CHANCE):
		return "custom"
	return "general"


func _bark_names() -> Array[String]:
	var names: Array[String] = []
	var seen := {}
	for line: String in BARK_LINES:
		seen[line] = true
		names.append(line)
	for kind: String in BARK_CUSTOM:
		var lines: Array = BARK_CUSTOM[kind]
		for line: String in lines:
			if seen.has(line):
				continue
			seen[line] = true
			names.append(line)
	return names


func _ready_lines(prefix: String, lines: Array) -> Array[String]:
	var out: Array[String] = []
	for line: String in lines:
		if line == _last_bark:
			continue
		if _streams.has(prefix + line):
			out.append(line)
	return out


## Рассвет: phase «day» с нормальной длиной дня (не укороченный рогом).
func on_phase(phase: String, _day: Variant, left: Variant) -> void:
	if phase == "day" and float(left) > 10.0:
		play("dawn")


## Выстрел орудия: событие «fire», которое вид уже крутит анимацию башни.
func on_fire(weapon: String, at: Vector3) -> void:
	var far := _hear_mul(at)
	var name := SfxCombat.fire(weapon)
	var pan := _pan_at(at)
	if weapon in ["cannon", "field_cannon", "yard_cannon"]:
		# Два встречных залпа не должны сливаться в центре. Внутри одного фланга
		# оставляем общий звук батареи. В тумане сторона намеренно неизвестна.
		var side := "left" if pan < -0.1 else ("right" if pan > 0.1 else "center")
		var pitch := 0.87 if weapon == "field_cannon" else 0.72
		var clip := name if has_cue(name) else "catapult"
		_queue_combat(clip, far * 0.76, pitch, Priority.EFFECT, pan, "cannon_" + side)
		return
	if _queue_combat(name, far, 1.0, Priority.EFFECT, pan):
		return
	if weapon == "ballista":
		_queue_combat("ballista", far, 1.0, Priority.EFFECT, pan)
	elif weapon == "catapult":
		_queue_combat("catapult", far, 1.0, Priority.EFFECT, pan)


## Крупный для крика: техника, драконы, огр/циклоп/тролль. Не путать с bar (полоска HP).
func _big_enemy(kind: String) -> bool:
	if not Defs.ENEMIES.has(kind):
		return false
	if kind == "ogre" or kind == "cyclops" or kind == "troll":
		return true
	var d: Dictionary = Defs.ENEMIES[kind]
	return bool(d.get("machine", false)) or String(d.get("role", "")) == "drake"
