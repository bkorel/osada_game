class_name FogMask
extends RefCounted
## Растр кругов обзора: счётчик покрытия на клетку, без узлов и без шейдера.
## Слот — индекс в массиве, не личность: снял старый круг и положил новый.

var cover := PackedInt32Array()
var target := PackedByteArray()
var seen := PackedByteArray()
var known := PackedByteArray()
## RG8: R — разведано, G — видно сейчас (затухание).
var data := PackedByteArray()

var _reveal := false
var _count := 0
var _slot_src := PackedVector3Array()
var _slot_cells: Array[PackedInt32Array] = []
var _hot := PackedInt32Array()
var _hot_flag := PackedByteArray()


func _init() -> void:
	var n := Defs.GRID * Defs.GRID
	cover.resize(n)
	target.resize(n)
	seen.resize(n)
	known.resize(n)
	data.resize(n * 2)
	_hot_flag.resize(n)


## Жёсткая маска в target. Возвращает, изменились ли seen или known — текстуру иначе не трогать.
func update(sources: PackedVector3Array, reveal_all: bool) -> bool:
	if reveal_all != _reveal or sources.size() != _count:
		_rebuild(sources, reveal_all)
	elif not reveal_all:
		for i in sources.size():
			var s := sources[i]
			if _slot_src[i].is_equal_approx(s):
				continue
			_lift(i)
			_stamp(i, s)
	return _fade()


func _rebuild(sources: PackedVector3Array, reveal_all: bool) -> void:
	# Число слотов или режим «всё видно» сменились: старые списки клеток уже не про те источники.
	_reveal = reveal_all
	_count = sources.size()
	cover.fill(0)
	_slot_src = PackedVector3Array()
	_slot_cells.clear()
	_hot = PackedInt32Array()
	_hot_flag.fill(0)
	if reveal_all:
		target.fill(255)
		known.fill(255)
	else:
		target.fill(0)
		_slot_src.resize(sources.size())
		for i in sources.size():
			_slot_cells.append(PackedInt32Array())
			_stamp(i, sources[i])
	for i in target.size():
		if int(seen[i]) != int(target[i]):
			_mark(i)


func _stamp(slot: int, s: Vector3) -> void:
	_slot_src[slot] = s
	var cells := _circle(s)
	for n in cells.size():
		var cell: int = cells[n]
		cover[cell] += 1
		if cover[cell] == 1:
			target[cell] = 255
			known[cell] = 255
			_mark(cell)
	_slot_cells[slot] = cells


func _lift(slot: int) -> void:
	var cells: PackedInt32Array = _slot_cells[slot]
	for n in cells.size():
		var cell: int = cells[n]
		cover[cell] -= 1
		if cover[cell] == 0:
			target[cell] = 0
			_mark(cell)
	_slot_cells[slot] = PackedInt32Array()


## Тот же перебор, что раньше в FogView.update: кромка на долю клетки, не центр источника.
func _circle(s: Vector3) -> PackedInt32Array:
	var cells := PackedInt32Array()
	var g := Defs.GRID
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
				cells.append(cz * g + cx)
	return cells


func _mark(cell: int) -> void:
	if _hot_flag[cell] != 0:
		return
	_hot_flag[cell] = 1
	_hot.append(cell)


## Только клетки, где цель перешла через ноль или затухание ещё не догнало цель.
func _fade() -> bool:
	var changed := false
	var next := PackedInt32Array()
	for n in _hot.size():
		var i: int = _hot[n]
		_hot_flag[i] = 0
		var t := int(target[i])
		var v := int(seen[i])
		if t > v:
			v = mini(v + 110, 255)
		elif t < v:
			v = maxi(v - 60, 0)
		seen[i] = v
		if t == 255:
			known[i] = 255
		var o := i * 2
		if int(data[o]) != int(known[i]) or int(data[o + 1]) != v:
			data[o] = known[i]
			data[o + 1] = v
			changed = true
		if v != t:
			_hot_flag[i] = 1
			next.append(i)
	_hot = next
	return changed
