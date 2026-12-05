class_name Sfx
extends Node
## Разовые звуки по событиям fx, выстрелу орудия и фазе суток.

const DIR := "res://assets/audio/sfx/"
const VOICES := 6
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
var _players: Array[AudioStreamPlayer] = []
var _next := 0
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
		var p := AudioStreamPlayer.new()
		p.bus = "Master"
		add_child(p)
		_players.append(p)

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


## Сначала wav (repair_wood, musket_shot), иначе mp3. Нет файла — имя просто не заводится.
func _load_clip(name: String) -> void:
	if _streams.has(name):
		return
	var wav := DIR + name + ".wav"
	var mp3 := DIR + name + ".mp3"
	var path := ""
	if ResourceLoader.exists(wav):
		path = wav
	elif ResourceLoader.exists(mp3):
		path = mp3
	if path == "":
		return
	var stream: Variant = load(path)
	if stream != null:
		_streams[name] = stream


func play(name: String, gain: float = 1.0) -> void:
	var stream: Variant = _streams.get(name)
	if stream == null or _players.is_empty():
		return
	var p: AudioStreamPlayer = _players[_next]
	_next = (_next + 1) % _players.size()
	p.stream = stream
	# Пул общий: громкость прошлого клипа иначе останется на этом плеере.
	p.volume_db = -80.0 if gain <= 0.0001 else linear_to_db(gain)
	p.play()


## Голос фигур в общий пул. wav, если он уже лежит, иначе mp3.
func play_cue(name: String, gain: float = 1.0) -> bool:
	if name == "":
		return false
	if not _streams.has(name):
		_streams[name] = _cue_stream(name)
	if _streams[name] == null:
		return false
	play(name, gain)
	return true


func cue_length(name: String) -> float:
	if name == "":
		return 0.0
	if not _streams.has(name):
		_streams[name] = _cue_stream(name)
	var stream: AudioStream = _streams[name]
	if stream == null:
		return 0.0
	return stream.get_length()


func _cue_stream(name: String) -> AudioStream:
	var wav := DIR + name + ".wav"
	if ResourceLoader.exists(wav):
		return load(wav) as AudioStream
	var mp3 := DIR + name + ".mp3"
	if ResourceLoader.exists(mp3):
		return load(mp3) as AudioStream
	return null


## События fx с сервера. Рог, колокол, закат и фраза героя без дистанции.
func on_fx(kind: String, pos: Vector3, a: Variant, b: Variant) -> void:
	var far := _hear_mul(pos)
	SfxVoices.on_fx(self, kind, a, b, far)
	SfxCombat.on_fx(self, kind, a, b)
	var cue := combat_cue
	combat_cue = ""
	# Каталог играет сам. Меч, баллиста и катапульта не дублируют его своим старым файлом.
	var ready: Variant = _streams.get(cue)
	var played := cue != "" and ready != null
	if played:
		play(cue, far)
	match kind:
		"horn":
			play("horn")
		"dusk":
			play("dusk")
		"bell":
			play("bell")
		"hit":
			# Валун здесь не подменяем. Старый меч — только если каталожного файла нет.
			if String(b) == "sword" and not played:
				play("sword", far)
		"boom":
			# Валун в _land: свой 1.6, вражеский 0.8. Шар 1.1 и бочка 1.3 — звук каталога выше.
			var r := float(a)
			if is_equal_approx(r, 1.6) or is_equal_approx(r, 0.8):
				play("boulder", far)
		"struct_hit":
			# Новый удар уже звучит сам. Треск — только там, где своего клипа нет.
			if not played:
				play("crack", far)
		"collapse":
			play("crack", far)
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
	var ready: Variant = _streams.get(name)
	if name != "" and ready != null:
		play(name, far)
		return
	if weapon == "ballista":
		play("ballista", far)
	elif weapon == "catapult":
		play("catapult", far)


## Крупный для крика: техника, драконы, огр/циклоп/тролль. Не путать с bar (полоска HP).
func _big_enemy(kind: String) -> bool:
	if not Defs.ENEMIES.has(kind):
		return false
	if kind == "ogre" or kind == "cyclops" or kind == "troll":
		return true
	var d: Dictionary = Defs.ENEMIES[kind]
	return bool(d.get("machine", false)) or String(d.get("role", "")) == "drake"
