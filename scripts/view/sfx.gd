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
const IMPORTANT := {
	"horn": true, "dawn": true, "bell": true, "dusk": true, "boulder": true, "crack": true,
	"orc_hurt": true, "ogre_hurt": true, "orc_die": true, "ogre_die": true, "die_big": true,
}
const VARIANTS := {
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
enum Priority { STEP, EFFECT, IMPORTANT }

class Voice:
	var player := AudioStreamPlayer.new()
	var priority := Priority.STEP
	var gain := 0.0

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
## Имя, которое выбрал SfxCombat. Пустое — у события нет отдельного удара.
var combat_cue := ""
var _hero_voice: AudioStreamPlayer
var _next_bark_at := 0
var _last_bark := ""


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
	var now := Time.get_ticks_msec()
	for name: String in _combat_pending.keys():
		_flush_combat(name, now)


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


func play(name: String, gain: float = 1.0) -> bool:
	if gain <= MIN_GAIN:
		return false
	var choices := _clip_names(name)
	if choices.is_empty():
		return false
	var priority := Priority.EFFECT
	if IMPORTANT.has(name):
		priority = Priority.IMPORTANT
	elif name.begins_with("step_"):
		priority = Priority.STEP
	var voice := _pick_voice(priority, gain)
	if voice == null:
		return false
	var index := int(_next_variant.get(name, 0))
	var clip := choices[index]
	var stream: AudioStream = _streams[clip]
	if choices.size() > 1:
		_next_variant[name] = (index + 1) % choices.size()
	voice.priority = priority
	voice.gain = gain
	voice.player.stream = stream
	voice.player.volume_db = linear_to_db(gain)
	voice.player.play()
	return true


func play_cue(name: String, gain: float = 1.0) -> bool:
	return play(name, gain)


func _pick_voice(priority: Priority, gain: float) -> Voice:
	var first := 0 if priority == Priority.IMPORTANT else RESERVED_VOICES
	var weakest: Voice
	for i in range(first, _voices.size()):
		var voice := _voices[i]
		if not voice.player.playing:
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
func _queue_combat(name: String, gain: float) -> bool:
	if not has_cue(name):
		return false
	if gain > MIN_GAIN:
		var now := Time.get_ticks_msec()
		_flush_combat(name, now)
		if _combat_pending.has(name):
			var pending: Dictionary = _combat_pending[name]
			pending["gain"] = maxf(float(pending["gain"]), gain)
		else:
			_combat_pending[name] = {"until": now + COMBAT_WINDOW_MS, "gain": gain}
	return true


func _flush_combat(name: String, now: int) -> void:
	var pending: Dictionary = _combat_pending.get(name, {})
	if pending.is_empty() or now < int(pending["until"]):
		return
	_combat_pending.erase(name)
	play(name, float(pending["gain"]) * float(COMBAT_GAIN.get(name, 1.0)))


## События fx с сервера. Рог, колокол, закат и фраза героя без дистанции.
func on_fx(kind: String, pos: Vector3, a: Variant, b: Variant) -> void:
	var far := _hear_mul(pos)
	SfxVoices.on_fx(self, kind, a, b, far)
	SfxCombat.on_fx(self, kind, a, b)
	var cue := combat_cue
	combat_cue = ""
	# Каталог играет сам. Меч, баллиста и катапульта не дублируют его своим старым файлом.
	var has_combat := _queue_combat(cue, far)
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
				_queue_combat("sword", far)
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
				play("die_big", far)
		"hero_kill":
			_bark(String(a), String(b))


## 1, если героя этого игрока нет: сервер звук не крутит, а ранний fx не глушим в ноль.
func _hear_mul(pos: Vector3) -> float:
	if hear_id < 0 or st == null:
		return 1.0
	var h: GameState.Hero = st.heroes.get(hear_id)
	if h == null:
		return 1.0
	var dx := pos.x - h.pos.x
	var dz := pos.z - h.pos.z
	return SfxCombat.hear_gain(sqrt(dx * dx + dz * dz))


func _bark(look: String, enemy: String) -> void:
	var now := Time.get_ticks_msec()
	if _hero_voice.playing or now < _next_bark_at or randf() >= BARK_CHANCE:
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
	if choices.is_empty():
		return
	var line: String = choices.pick_random()
	_hero_voice.stream = _streams[prefix + line]
	_hero_voice.play()
	_last_bark = line
	_next_bark_at = now + BARK_PAUSE_MS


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
	if _queue_combat(name, far):
		return
	if weapon == "ballista":
		_queue_combat("ballista", far)
	elif weapon == "catapult":
		_queue_combat("catapult", far)


## Крупный для крика: техника, драконы, огр/циклоп/тролль. Не путать с bar (полоска HP).
func _big_enemy(kind: String) -> bool:
	if not Defs.ENEMIES.has(kind):
		return false
	if kind == "ogre" or kind == "cyclops" or kind == "troll":
		return true
	var d: Dictionary = Defs.ENEMIES[kind]
	return bool(d.get("machine", false)) or String(d.get("role", "")) == "drake"
