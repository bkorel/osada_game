extends RefCounted
## Последний рассвет одиночной партии. Сетевой снимок округляет числа и не содержит
## путей, недолетевших снарядов, очередей и личных таймеров ведущего.

const PATH := "user://dawn.sav"
const LEGACY_FORMAT := "Osada dawn 1"
const FORMAT := "Osada dawn 2"
# Меняем при несовместимых правках правил, генерации карты или смысла полей,
# даже если их имена совпадают. Номер выпуска игры меняется независимо.
const STATE_SCHEMA := 1
const LIMIT := 64 * 1024 * 1024
const BAD := "Не удалось прочитать сохранение"
const OLD := "Сохранение от другой версии игры"

var error := ""


func can_write(sim: Sim, mode: String) -> bool:
	if mode != "solo" or sim == null or sim.st == null or sim.players != 1:
		return false
	var st := sim.st
	return st.heroes.size() == 1 and st.heroes.get(1) is GameState.Hero and st.over == "" \
		and st.day >= 2 and st.phase == "day" and st.phase_left == Defs.DAY_LEN


static func _digest(bytes: PackedByteArray) -> PackedByteArray:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(bytes)
	return ctx.finish()


func write(sim: Sim, mode: String, local: Dictionary, path: String = PATH) -> bool:
	if not can_write(sim, mode) or not _valid_local(local):
		return false
	var data := Snapshot.new().capture(sim)
	if data.is_empty():
		return false
	data.local = local
	return _store(data, path)


func _valid_local(local: Dictionary) -> bool:
	return local.get("known") is PackedByteArray and local.known.size() == Defs.GRID * Defs.GRID \
		and local.get("auto") is int and local.get("ranged") is bool and local.get("target") is int \
		and local.get("journal", []) is Array


func _store(data: Dictionary, path: String) -> bool:
	var raw := var_to_bytes(data)
	if raw.is_empty() or raw.size() > LIMIT:
		return false
	var bytes := PackedByteArray()
	bytes.resize(4)
	bytes.encode_u32(0, raw.size())
	bytes.append_array(raw.compress(FileAccess.COMPRESSION_FASTLZ))
	bytes.append_array(_digest(bytes))
	if bytes.size() > LIMIT:
		return false
	var slot := ProjectSettings.globalize_path(path)
	var tmp := "%s.%d.tmp" % [slot, OS.get_process_id()]
	var file := FileAccess.open(tmp, FileAccess.WRITE)
	if file == null:
		return false
	file.store_buffer(bytes)
	file.flush()
	var ok := file.get_error() == OK
	file.close()
	# Нехватка места и обрыв записи не должны уничтожать предыдущее утро.
	if ok and FileAccess.get_file_as_bytes(tmp) == bytes and DirAccess.rename_absolute(tmp, slot) == OK:
		return true
	DirAccess.remove_absolute(tmp)
	return false


func read(path: String = PATH) -> Dictionary:
	error = BAD
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() <= 36 or file.get_length() > LIMIT:
		return {}
	var bytes := file.get_buffer(file.get_length() - 32)
	var digest := file.get_buffer(32)
	file.close()
	if digest != _digest(bytes):
		return {}
	var size := bytes.decode_u32(0)
	if size == 0 or size > LIMIT:
		return {}
	var raw := bytes.slice(4).decompress(size, FileAccess.COMPRESSION_FASTLZ)
	if raw.size() != size:
		return {}
	# Только данные. Классы создаёт игра из закрытого списка, пути из файла не загружаются.
	var data: Variant = bytes_to_var(raw)
	if not data is Dictionary:
		return {}
	if not Snapshot.compatible(data):
		error = OLD
		return {}
	if not data.get("local") is Dictionary or not _valid_local(data.local):
		return {}
	var sim := Snapshot.new().restore(data)
	if not can_write(sim, "solo") or sim.st.heroes[1].look not in ["hero_meshy", "hero_red"]:
		return {}
	error = ""
	return {"sim": sim, "local": data.local}


## Таблица объектов нужна, например, чтобы командир отряда, солдат в словаре
## и человек у орудия оставались одним и тем же бойцом. Все переменные правил,
## включая внутренние, входят в снимок. Новые поля учитываются автоматически.
class Snapshot:
	var _types := [Sim, GameState, WorldMap, GameState.Struct, GameState.ResNode, GameState.Hero,
		GameState.Enemy, GameState.Soldier, GameState.Shot, GameState.Bag, GameState.TorchMount,
		Sim.Aim, Sim.Front, Sim.Band, Sim.WPath, Sim.NightTally, CampGuards, CampTraining, Escort, Depots, YardSites]
	const REF := "@dawn"
	var _objects: Array = []
	var _ids := {}
	var _fields := {}
	var _ok := true


	static func compatible(data: Dictionary) -> bool:
		var version: Variant = data.get("version")
		if not version is String or version.strip_edges().is_empty():
			return false
		if data.get("format") == LEGACY_FORMAT:
			return not data.has("state_schema") and version == Defs.VERSION
		return data.get("format") == FORMAT and data.get("state_schema") is int and data.state_schema == STATE_SCHEMA


	func _names(script: Script) -> Array:
		if _fields.has(script):
			return _fields[script]
		var names := []
		# Неизменяемый декор и шум восстанавливаются из зерна. Воронки
		# сохраняем целиком, вместе с глубиной и номерами изменений для поиска пути.
		if script == WorldMap:
			names = ["heights", "dug", "deep_cells", "crater_cost", "crater_revision", "deep_revision", "cells"]
		else:
			for p: Dictionary in script.get_script_property_list():
				if not (int(p.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE):
					continue
				var key := String(p.name)
				if script == Sim and key in ["events", "rng", "_tick_fields", "_us_wood", "_us_path", "_field_lag_msec"]:
					continue
				if script == GameState.Hero and key in ["max_hp", "level"]:
					continue
				if script == Depots and key == "paths":  # кэш AStarGrid2D строится по требованию
					continue
				names.append(key)
		_fields[script] = names
		return names


	func _pack(v: Variant) -> Variant:
		if v is Object:
			if not _ids.has(v):
				_ids[v] = _objects.size()
				_objects.append(v)
			return {REF: _ids[v]}
		if v is Array:
			var list := []
			for item in v:
				list.append(_pack(item))
			return list
		if v is Dictionary:
			var dict := {}
			for k in v:
				dict[k] = _pack(v[k])
			return dict
		return v


	## Стрелы одного веера делят список попаданий. Два разных залпа могут
	## иметь одинаковые пустые списки, поэтому сравниваем именно ссылки.
	func _fans(shots: Dictionary) -> Dictionary:
		var leaders: Array[GameState.Shot] = []
		var shared := {}
		for arrow: GameState.Shot in shots.values():
			if arrow.kind != "yard_ball" and (arrow.kind != "arrow" or arrow.foe or arrow.owner < 0):
				continue
			for first in leaders:
				if is_same(arrow.hit, first.hit):
					shared[arrow.id] = first.id
					break
			if not shared.has(arrow.id):
				leaders.append(arrow)
		return shared


	func capture(sim: Sim) -> Dictionary:
		_pack(sim)
		_pack(sim.st)
		_pack(sim.map)
		var rows := []
		var schema := {}
		while rows.size() < _objects.size():
			var obj: Object = _objects[rows.size()]
			var script: Script = obj.get_script()
			var kind := _types.find(script)
			if kind < 0:
				return {}
			var names := _names(script)
			schema[kind] = names
			var row := [kind]
			for key in names:
				row.append(_pack(obj.get(key)))
			rows.append(row)
		return {"format": FORMAT, "version": Defs.VERSION, "state_schema": STATE_SCHEMA, "seed": sim.map.seed_value,
			"rng": sim.rng.state, "rng_seed": sim.rng.seed, "schema": schema, "rows": rows, "fans": _fans(sim.st.shots)}


	func _unpack(v: Variant) -> Variant:
		if v is Dictionary and v.has(REF):
			var id: Variant = v[REF]
			if not id is int or id < 0 or id >= _objects.size():
				_ok = false
				return null
			return _objects[id]
		if v is Array:
			for i in v.size():
				v[i] = _unpack(v[i])
		elif v is Dictionary:
			for k in v:
				v[k] = _unpack(v[k])
		return v


	func restore(data: Dictionary) -> Sim:
		if not compatible(data) or not data.get("schema") is Dictionary or not data.get("rows") is Array \
				or not data.get("seed") is int or not data.get("rng") is int or not data.get("rng_seed") is int:
			return null
		for kind in data.schema:
			if not kind is int or kind < 0 or kind >= _types.size() or not data.schema[kind] is Array:
				return null
			var names := _names(_types[kind])
			if data.schema[kind] == names:
				continue
			# До разделения анимаций у врагов не было признака замаха с камнем.
			# Только для старого рассвета той же версии оставляем штатное false.
			if data.format != LEGACY_FORMAT or _types[kind] != GameState.Enemy:
				return null
			var previous := names.duplicate()
			previous.erase("cyclops_throw")
			if data.schema[kind] != previous:
				return null
		var rows: Array = data.rows
		if rows.size() < 3:
			return null
		var map := WorldMap.new(data.seed)
		var st := GameState.new(map)
		var sim := Sim.new(st, data.seed)
		_objects = [sim, st, map]
		for i in rows.size():
			var row: Variant = rows[i]
			if not row is Array or row.is_empty() or not data.schema.has(row[0]) or row.size() != data.schema[row[0]].size() + 1:
				return null
			var kind: int = row[0]
			if i < 3 or kind < 3:
				if i != kind:
					return null
			else:
				_objects.append(_types[kind].new())
		# Сначала создаём всех, затем восстанавливаем ссылки, в том числе вперёд.
		for i in rows.size():
			var obj: Object = _objects[i]
			var row: Array = rows[i]
			var names: Array = data.schema[row[0]]
			for n in names.size():
				var key: String = names[n]
				var v: Variant = _unpack(row[n + 1])
				if not _ok or (key == "cyclops_throw" and not v is bool):
					return null
				var current: Variant = obj.get(key)
				if current is Array or current is Dictionary:
					if typeof(current) != typeof(v):
						return null
					current.assign(v)
				else:
					obj.set(key, v)
		var fans: Dictionary = data.get("fans", {})
		for id in fans:
			if not st.shots.has(id) or not st.shots.has(fans[id]):
				return null
			st.shots[id].hit = st.shots[fans[id]].hit
		sim.rng.seed = data.rng_seed
		sim.rng.state = data.rng
		sim.events.clear()
		return sim
