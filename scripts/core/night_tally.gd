extends RefCounted
## Хост считает только эффективный урон по волне. В сеть уходит один итог за ночь.
## Личные строки артиллеристов поясняют итоги орудий и не прибавляются к ним.
var _rows := {}
var _gunners := {}
var _hits := {}
var _kills := 0


func _row(table: Dictionary, key: String) -> Dictionary:
	if not table.has(key):
		table[key] = {"damage": 0.0, "kills": 0, "assists": 0}
	return table[key]


func ice_assist(e: GameState.Enemy, look: String) -> void:
	if e.camp >= 0 or e.retreat:
		return
	# Лёд без урона не меняет источник уже записанной помощи, в том числе у орудия.
	var helpers: Dictionary = _hits.get_or_add(e.id, {})
	helpers.get_or_add(look, [look, ""])


func hit(e: GameState.Enemy, lost: float, how: String, hero: GameState.Hero, soldier: GameState.Soldier, watch: bool) -> void:
	if lost <= 0.0 or e.camp >= 0 or e.retreat or how in ["siege", "collapse"]:
		return
	var source := "other"
	var actor := ""
	if hero != null:
		actor = hero.look
		source = hero.look
	elif soldier != null:
		actor = "soldier_%d" % soldier.id
		if soldier.kind in ["archer", "longbow"]:
			source = "archer"
	if how == "boulder":
		source = "catapult"
	elif how == "bolt" and not watch:
		source = "ballista"
	var gunner := ""
	if hero != null and source != hero.look:
		gunner = hero.look
		_row(_gunners, gunner).damage += lost
	var row := _row(_rows, source)
	row.damage += lost
	if e.hp > 0.0:
		if actor != "":
			if not _hits.has(e.id):
				_hits[e.id] = {}
			# Один помощник за цель, даже если успел сменить оружие.
			_hits[e.id][actor] = [source, gunner]
		return
	_kills += 1
	row.kills += 1
	if gunner != "":
		_row(_gunners, gunner).kills += 1
	var helpers: Dictionary = _hits.get(e.id, {})
	for who in helpers:
		if who == actor:
			continue
		var hit_by: Array = helpers[who]
		_row(_rows, hit_by[0]).assists += 1
		if hit_by[1] != "":
			_row(_gunners, hit_by[1]).assists += 1
	_hits.erase(e.id)


func finish(st: GameState) -> Dictionary:
	for h: GameState.Hero in st.heroes.values():
		_row(_rows, h.look)
	for key in ["archer", "ballista", "catapult", "other"]:
		_row(_rows, key)
	return {"night": st.day, "total": _kills, "rows": _rows, "gunners": _gunners}
