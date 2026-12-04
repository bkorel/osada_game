extends SceneTree
## Маска тумана без сцены: godot --headless --path . -s tools/fog_mask_test.gd
## Оракул — отдельный полный штамп, не вызов растра маски.

var _fails: Array[String] = []


func _initialize() -> void:
	_cases()
	_fade()
	if _fails.is_empty():
		print("FOG ok")
		quit(0)
	else:
		for line in _fails:
			print(line)
		print("FOG FAIL")
		quit(1)


func _bad(msg: String) -> void:
	_fails.append(msg)


func _cell(x: float, z: float) -> int:
	var cx := clampi(int(floor((x + Defs.HALF) / Defs.CELL)), 0, Defs.GRID - 1)
	var cz := clampi(int(floor((z + Defs.HALF) / Defs.CELL)), 0, Defs.GRID - 1)
	return cz * Defs.GRID + cx


## Дословный старый штамп FogView.update. Не зовёт FogMask.
func _oracle(sources: PackedVector3Array, reveal_all: bool) -> PackedByteArray:
	var g := Defs.GRID
	var hard := PackedByteArray()
	hard.resize(g * g)
	hard.fill(255 if reveal_all else 0)
	if reveal_all:
		return hard
	for si in sources.size():
		var s := sources[si]
		var r := s.z
		var cx0 := clampi(int(floor((s.x - r + Defs.HALF) / Defs.CELL)), 0, g - 1)
		var cx1 := clampi(int(floor((s.x + r + Defs.HALF) / Defs.CELL)), 0, g - 1)
		var cz0 := clampi(int(floor((s.y - r + Defs.HALF) / Defs.CELL)), 0, g - 1)
		var cz1 := clampi(int(floor((s.y + r + Defs.HALF) / Defs.CELL)), 0, g - 1)
		var r2 := r * r
		for cz in range(cz0, cz1 + 1):
			var dz := (cz + 0.5) * Defs.CELL - Defs.HALF - s.y
			for cx in range(cx0, cx1 + 1):
				var dx := (cx + 0.5) * Defs.CELL - Defs.HALF - s.x
				if dx * dx + dz * dz <= r2:
					hard[cz * g + cx] = 255
	return hard


func _cover_ok(mask: FogMask) -> bool:
	for i in mask.cover.size():
		if mask.cover[i] < 0:
			return false
	return true


func _same(a: PackedByteArray, b: PackedByteArray) -> int:
	for i in a.size():
		if a[i] != b[i]:
			return i
	return -1


func _cover_same(a: PackedInt32Array, b: PackedInt32Array) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		if a[i] != b[i]:
			return false
	return true


func _max_cover(mask: FogMask) -> int:
	var m := 0
	for i in mask.cover.size():
		if mask.cover[i] > m:
			m = mask.cover[i]
	return m


func _expect(mask: FogMask, title: String, sources: PackedVector3Array, reveal_all: bool) -> void:
	mask.update(sources, reveal_all)
	if not _cover_ok(mask):
		_bad("%s: счётчик ушёл ниже нуля" % title)
		return
	var oracle := _oracle(sources, reveal_all)
	var diff := _same(mask.target, oracle)
	if diff >= 0:
		_bad("%s: маска отличается в клетке %d (маска %d, оракул %d)" % [title, diff, int(mask.target[diff]), int(oracle[diff])])


func _cases() -> void:
	var mask := FogMask.new()
	var empty := PackedVector3Array()
	_expect(mask, "пусто", empty, false)
	var one := PackedVector3Array([Vector3(0.0, 0.0, 10.0)])
	_expect(mask, "один круг", one, false)
	one[0] = Vector3(3.0, 0.0, 10.0)
	_expect(mask, "сдвиг на 3 м", one, false)
	one[0] = Vector3(3.0, 0.0, 16.0)
	_expect(mask, "радиус вырос", one, false)
	var held := mask.cover.duplicate()
	_expect(mask, "тот же массив", one, false)
	if not _cover_same(held, mask.cover):
		_bad("тот же массив: счётчик дрогнул")
	var two := PackedVector3Array([Vector3(3.0, 0.0, 16.0), Vector3(8.0, 1.0, 12.0)])
	_expect(mask, "два круга", two, false)
	if _fails.is_empty() and _max_cover(mask) < 2:
		_bad("два круга: перекрытие не посчитано")
	var fewer := PackedVector3Array([two[0]])
	_expect(mask, "источников меньше", fewer, false)
	var more := PackedVector3Array([
		two[0], two[1], Vector3(-20.0, 15.0, 9.0), Vector3(24.0, -18.0, 8.0),
	])
	_expect(mask, "источников больше", more, false)
	var edge := PackedVector3Array([Vector3(Defs.HALF - 0.5, -Defs.HALF + 1.0, 22.0)])
	_expect(mask, "край карты", edge, false)
	var crowd := PackedVector3Array()
	for i in 40:
		var x := -150.0 + float(i % 8) * 40.0
		var z := -140.0 + float(int(i / 8)) * 55.0
		crowd.append(Vector3(x, z, 9.0 + float(i % 4) * 3.0))
	_expect(mask, "сорок кругов", crowd, false)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1204
	for i in crowd.size():
		var s := crowd[i]
		s.x += rng.randf_range(-8.0, 8.0)
		s.y += rng.randf_range(-8.0, 8.0)
		crowd[i] = s
	_expect(mask, "сорок сдвинулись", crowd, false)
	_expect(mask, "reveal включён", crowd, true)
	_expect(mask, "reveal выключен", crowd, false)


func _fade() -> void:
	var mask := FogMask.new()
	var src := PackedVector3Array([Vector3(0.0, 0.0, 12.0)])
	var cell := _cell(0.0, 0.0)
	# +110 к цели, потолок 255: 0 → 110 → 220 → 255. Двух прибавлений мало, третья упирается в потолок.
	mask.update(src, false)
	if int(mask.seen[cell]) != 110 or int(mask.known[cell]) != 255:
		_bad("появление: seen %d known %d, ждали 110 и 255" % [int(mask.seen[cell]), int(mask.known[cell])])
	if mask.cover[cell] != 1:
		_bad("появление: центр не покрыт одним кругом")
	mask.update(src, false)
	if int(mask.seen[cell]) != 220:
		_bad("второй шаг: seen %d, ждали 220" % int(mask.seen[cell]))
	mask.update(src, false)
	if int(mask.seen[cell]) != 255:
		_bad("третий шаг: seen %d, ждали 255" % int(mask.seen[cell]))
	if mask.update(src, false):
		_bad("круг стоит, а буфер снова изменился")
	var far := _cell(180.0, 180.0)
	if int(mask.seen[far]) != 0 or int(mask.known[far]) != 0 or mask.cover[far] != 0:
		_bad("дальняя клетка задета кругом")
	var down: Array[int] = [195, 135, 75, 15, 0]
	for expect in down:
		mask.update(PackedVector3Array(), false)
		if int(mask.seen[cell]) != expect:
			_bad("уход круга: seen %d, ждали %d" % [int(mask.seen[cell]), expect])
		if int(mask.known[cell]) != 255:
			_bad("уход круга: known погас")
	if mask.cover[cell] != 0:
		_bad("уход круга: покрытие осталось")
	if mask.update(PackedVector3Array(), false):
		_bad("после затухания буфер снова пишется")
	if not _cover_ok(mask):
		_bad("затухание: счётчик ниже нуля")
