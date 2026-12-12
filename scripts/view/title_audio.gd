extends Node
## Заставка живёт внутри меню. Звуки уходят вместе с ним и не попадают в выбор героя или победу.

const DIR := "res://assets/audio/sfx/"
# Дневная и ночная громкость. Записи сверчков и ветра заметно громче двора.
const BEDS := {
	"amb_yard_day.wav": Vector2(0.52, 0.0),
	"amb_forest_leaf.wav": Vector2(0.46, 0.0),
	"amb_yard_night.wav": Vector2(0.0, 0.95),
	"amb_forest_night.mp3": Vector2(0.0, 0.67),
	"amb_cricket.mp3": Vector2(0.0, 0.038),
	"amb_torch.mp3": Vector2(0.0, 0.125),
	"amb_wall_wind.wav": Vector2(0.064, 0.088),
}

var _title: TitleScene
var _beds: Dictionary[AudioStreamPlayer, Vector2] = {}
var _arrows: Array[AudioStreamPlayer] = []
var _fireball: AudioStreamPlayer
var _arrow_index := 0
var _bird: AudioStreamPlayer
var _rng := RandomNumberGenerator.new()
var _next_bird := 2.4
var _fade := 0.0


func _ready() -> void:
	_title = get_parent() as TitleScene
	_rng.randomize()
	for file: String in BEDS:
		var player := _player(file, true)
		_beds[player] = BEDS[file]
		player.play()
	_bird = _player("amb_sparrow.mp3", false)

	for file: String in ["bow_loose.mp3", "bow_loose_2.mp3", "bow_loose_3.mp3"]:
		_arrows.append(_player(file, false))
	_fireball = _player("firearrow_loose.mp3", false)
	_title.title_projectile.connect(_on_projectile)


func _on_projectile(kind: String) -> void:
	var p := _fireball
	if kind == "arrow":
		p = _arrows[_arrow_index]
		_arrow_index = (_arrow_index + 1) % _arrows.size()
		p.pitch_scale = _rng.randf_range(0.86, 1.07)
		p.volume_linear = 0.057 * Ambient.LEVEL * _fade
	else:
		p.pitch_scale = _rng.randf_range(0.56, 0.69)
		p.volume_linear = 0.038 * Ambient.LEVEL * _fade
	p.play()


func _player(file: String, looped: bool) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.name = file.get_basename()
	# Партия использует те же записи. Настройки петель не должны менять её кэш.
	var clip := (load(DIR + file) as AudioStream).duplicate() as AudioStream
	if clip is AudioStreamMP3:
		clip.loop = looped
	elif clip is AudioStreamWAV and looped:
		clip.loop_begin = 0
		clip.loop_end = roundi(clip.get_length() * clip.mix_rate)
		clip.loop_mode = AudioStreamWAV.LOOP_FORWARD
	p.stream = clip
	p.volume_db = -80.0
	add_child(p)
	return p


func _process(dt: float) -> void:
	_fade = minf(_fade + dt, 1.0)
	var night := clampf(_title._NIGHT, 0.0, 1.0)
	var level := Ambient.LEVEL * smoothstep(0.0, 1.0, _fade)
	for p: AudioStreamPlayer in _beds:
		var mix: Vector2 = _beds[p]
		var gain := sqrt(lerpf(mix.x * mix.x, mix.y * mix.y, night))
		p.volume_linear = level * gain
	_next_bird -= dt
	if _next_bird <= 0.0 and night < 0.15:
		_bird.pitch_scale = _rng.randf_range(0.89, 1.13)
		_bird.volume_linear = level * _rng.randf_range(0.095, 0.16)
		_bird.play()
		_next_bird = _rng.randf_range(7.5, 15.0)
