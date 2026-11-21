class_name Sfx
extends Node
## Разовые звуки по событиям fx, выстрелу орудия и фазе суток.

const DIR := "res://assets/audio/sfx/"
const VOICES := 6

var _streams: Dictionary = {}
var _players: Array[AudioStreamPlayer] = []
var _next := 0


func _ready() -> void:
	for name: String in [
		"horn", "dusk", "sword", "ballista", "catapult",
		"boulder", "crack", "die_big", "dawn", "bell",
	]:
		var path: String = DIR + name + ".wav"
		if ResourceLoader.exists(path):
			_streams[name] = load(path)
	for _i in VOICES:
		var p := AudioStreamPlayer.new()
		p.bus = "Master"
		add_child(p)
		_players.append(p)


func play(name: String) -> void:
	var stream: Variant = _streams.get(name)
	if stream == null or _players.is_empty():
		return
	var p: AudioStreamPlayer = _players[_next]
	_next = (_next + 1) % _players.size()
	p.stream = stream
	p.play()


## События fx с сервера. Новых видов не выдумываем — только уже существующие.
func on_fx(kind: String, _pos: Vector3, a: Variant, b: Variant) -> void:
	match kind:
		"horn":
			play("horn")
		"dusk":
			play("dusk")
		"bell":
			play("bell")
		"hit":
			if String(b) == "sword":
				play("sword")
		"boom":
			# Валун в _land: свой 1.6, вражеский 0.8. Шар 1.1 и бочка 1.3 — нет.
			var r := float(a)
			if is_equal_approx(r, 1.6) or is_equal_approx(r, 0.8):
				play("boulder")
		"struct_hit", "collapse":
			play("crack")
		"die":
			if _big_enemy(String(b)):
				play("die_big")


## Рассвет: phase «day» с нормальной длиной дня (не укороченный рогом).
func on_phase(phase: String, _day: Variant, left: Variant) -> void:
	if phase == "day" and float(left) > 10.0:
		play("dawn")


## Выстрел орудия: событие «fire», которое вид уже крутит анимацию башни.
func on_fire(weapon: String) -> void:
	if weapon == "ballista":
		play("ballista")
	elif weapon == "catapult":
		play("catapult")


## Крупный для крика: техника, драконы, огр/циклоп/тролль. Не путать с bar (полоска HP).
func _big_enemy(kind: String) -> bool:
	if not Defs.ENEMIES.has(kind):
		return false
	if kind == "ogre" or kind == "cyclops" or kind == "troll":
		return true
	var d: Dictionary = Defs.ENEMIES[kind]
	return bool(d.get("machine", false)) or String(d.get("role", "")) == "drake"
