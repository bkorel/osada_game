class_name GameState
extends RefCounted
## Состояние партии. На сервере его меняет Sim, у клиента оно зеркалится из сети.
## Отрисовка читает только отсюда.

class Struct:
	var id := 0
	var kind := ""
	var pos := Vector3.ZERO
	var yaw := 0.0
	var cells := PackedInt32Array()
	var hp := 0.0
	var max_hp := 0.0
	var tier := 1
	var built := true
	var blocks := true
	var burn := 0.0                # секунд горения осталось; 0 — не горит
	var slot := false
	var top := 0.0
	var weapon := ""
	var cd := 0.0
	var user := -1
	var model := "?"
	var model_at := Vector3.ZERO

	func alive() -> bool:
		return built and (max_hp <= 0.0 or hp > 0.0)

	func breakable() -> bool:
		return max_hp > 0.0


class ResNode:
	var id := 0
	var kind := ""
	var model := ""
	var pos := Vector3.ZERO
	var yaw := 0.0
	var scale := 1.0
	var left := 0


class Hero:
	var id := 1
	var slot := 0                  # 0 — синий, 1 — красный
	var pos := Vector3.ZERO
	var yaw := 0.0
	var moving := false
	var hp := Defs.HERO_HP
	var alive := true
	var respawn := 0.0
	var carry := {"wood": 0, "stone": 0, "iron": 0, "crystal": 0}
	var mount := -1                # id башни, на которой герой стоит у орудия
	var aim := Vector3.ZERO
	var act := ""                  # последняя разовая анимация: attack, shoot, work
	var act_seq := 0
	var attack_cd := 0.0
	var shoot_cd := 0.0
	var dodge_cd := 0.0
	var dodge_left := 0.0
	var swing := -1.0              # время до удара после замаха
	var swing_dir := Vector3.ZERO
	var repair_until := 0.0
	var repair_acc := 0.0
	var working := false

	func carried() -> int:
		var total := 0
		for key in carry:
			total += int(carry[key])
		return total


class Enemy:
	var id := 0
	var kind := ""
	var pos := Vector3.ZERO
	var yaw := 0.0
	var hp := 1.0
	var max_hp := 1.0
	var alive := true
	var moving := false
	var act_seq := 0               # растёт с каждой атакой — отрисовка запускает анимацию
	var attack_t := -1.0
	var hit_done := false
	var cd := 0.0
	var lift := 0.0                # высота над землёй (лезет по стене, летит)
	var camp := -1                 # индекс стоянки для диких тварей, -1 — участник штурма
	var home := Vector3.ZERO
	var target_struct := -1
	var target_hero := -1
	var next_cell := -1
	var repath := 0.0
	var stuck := 0.0


class Shot:
	var id := 0
	var kind := ""                 # arrow, bolt, boulder, keg
	var pos := Vector3.ZERO
	var from := Vector3.ZERO
	var to := Vector3.ZERO
	var dir := Vector3.ZERO
	var t := 0.0
	var dur := 1.0
	var arc := 0.0
	var speed := 0.0
	var foe := false               # выпущен врагом
	var dmg := 0.0
	var struct_dmg := 0.0
	var radius := 0.0
	var pierce := 1
	var owner := -1
	var launch := -1               # строение, с площадки которого вылетел; свои клетки его не гасят
	var target_struct := -1
	var hit := {}


class Bag:
	var id := 0
	var pos := Vector3.ZERO
	var carry := {}


var map: WorldMap
var time := 0.0
var day := 1
var phase := "day"                 # day | night
var phase_left := Defs.FIRST_DAY
var night_time := 0.0
var stock := {}
var structs: Array[Struct] = []
var nodes: Array[ResNode] = []
var heroes := {}
var enemies := {}
var shots := {}
var bags := {}
var craters: Array = []
var over := ""
var wave_left := 0
var wave_total := 0
var wave_dirs: Array = []
var wave_faction := ""

var block := PackedInt32Array()    # клетка -> id строения + 1, если оно стоит на клетке
var bridge_at := PackedInt32Array()
var sanctuary: Struct
var node_block := PackedByteArray() # клетка закрыта живой залежью: для врагов
var _node_bin := {}                  # клетка -> залежи, чей центр в ней: для круга героя


func _init(p_map: WorldMap) -> void:
	map = p_map
	stock = Defs.START_STOCK.duplicate()
	block.resize(Defs.GRID * Defs.GRID)
	bridge_at.resize(Defs.GRID * Defs.GRID)
	for i in map.structs.size():
		var d: Dictionary = map.structs[i]
		var s := Struct.new()
		s.id = i
		s.kind = d["kind"]
		s.pos = d["pos"]
		s.yaw = d["yaw"]
		s.cells = d["cells"]
		s.max_hp = d["hp"]
		s.hp = s.max_hp
		s.built = d["built"]
		s.blocks = d["blocks"]
		s.slot = d["slot"]
		s.top = d["top"]
		s.weapon = d["weapon"]
		s.model = d.get("model", "?")
		s.model_at = d.get("model_at", s.pos)
		structs.append(s)
		for cell in s.cells:
			if s.kind == "bridge":
				bridge_at[cell] = i + 1
			else:
				block[cell] = i + 1
		if s.kind == "sanctuary":
			sanctuary = s
	for i in map.nodes.size():
		var d: Dictionary = map.nodes[i]
		var n := ResNode.new()
		n.id = i
		n.kind = d["kind"]
		n.model = d["model"]
		n.pos = d["pos"]
		n.yaw = d["yaw"]
		n.scale = d["scale"]
		n.left = d["left"]
		nodes.append(n)
	_index_nodes()


# ---------- вопросы к состоянию ----------

func ground(x: float, z: float) -> float:
	var y := map.height(x, z)
	var b := bridge_at[WorldMap.cell_of(x, z)]
	if b > 0 and structs[b - 1].alive():
		return maxf(y, 0.6)
	return y


func struct_at(cell: int) -> Struct:
	var b := block[cell]
	return structs[b - 1] if b > 0 else null


## Может ли герой стоять в клетке. Свои ворота и двери героя пропускают.
func hero_can_enter(cell: int) -> bool:
	var kind := map.cells[cell]
	if kind == WorldMap.ROCK:
		return false
	if kind == WorldMap.WATER:
		var b := bridge_at[cell]
		return b > 0 and structs[b - 1].alive()
	var s := struct_at(cell)
	if s == null or not s.blocks or not s.alive():
		return true
	return s.kind == "gate" or s.kind == "cdoor"


## Помещается ли герой в точке целиком: четыре угла следа и круги живых залежей.
func hero_fits(x: float, z: float) -> bool:
	var r := Defs.HERO_RADIUS
	for off in [Vector2(r, r), Vector2(-r, r), Vector2(r, -r), Vector2(-r, -r)]:
		if not hero_can_enter(WorldMap.cell_of(x + off.x, z + off.y)):
			return false
	return not _hits_node(x, z)


## Радиус круга преграды: базовый из Defs, умноженный на масштаб этой залежи.
func node_radius(n: ResNode) -> float:
	var base: float = float(Defs.NODES[n.kind]["r"])
	return base * n.scale


func node_blocks(cell: int) -> bool:
	return cell >= 0 and cell < node_block.size() and node_block[cell] != 0


## Круг героя пересекает круг живой залежи. Смотрим только клетку точки и соседние:
## радиус с масштабом плюс радиус героя меньше стороны клетки, дальше залежь не достаёт.
func _hits_node(x: float, z: float) -> bool:
	var g := Defs.GRID
	var cell := WorldMap.cell_of(x, z)
	var cx := cell % g
	var cz := int(cell / g)
	var hr := Defs.HERO_RADIUS
	for dz in [-1, 0, 1]:
		var nz: int = cz + int(dz)
		if nz < 0 or nz >= g:
			continue
		for dx in [-1, 0, 1]:
			var nx: int = cx + int(dx)
			if nx < 0 or nx >= g:
				continue
			var bin: Array = _node_bin.get(nz * g + nx, [])
			for n: ResNode in bin:
				if n.left <= 0:
					continue
				var rad := node_radius(n)
				var ddx := n.pos.x - x
				var ddz := n.pos.z - z
				var lim := hr + rad
				if ddx * ddx + ddz * ddz < lim * lim:
					return true
	return false


func _index_nodes() -> void:
	_node_bin = {}
	node_block.resize(Defs.GRID * Defs.GRID)
	for n in nodes:
		var c := WorldMap.cell_of(n.pos.x, n.pos.z)
		var bin: Array = _node_bin.get(c, [])
		bin.append(n)
		_node_bin[c] = bin
	_rebuild_node_block()


## Клетка, где стоит живая залежь, закрыта всегда. Соседняя — только если круг
## дотягивается до её центра. До центра соседней клетки больше метра, поэтому
## ствол (около полуметра) её не занимает, а крупный валун у самого края — занимает.
## Иначе лес запечатал бы проходы: враги идут в центр клетки, а не в каждый угол.
func _rebuild_node_block() -> void:
	node_block.fill(0)
	var g := Defs.GRID
	for n in nodes:
		if n.left <= 0:
			continue
		var home := WorldMap.cell_of(n.pos.x, n.pos.z)
		node_block[home] = 1
		var rad := node_radius(n)
		if rad <= 1.0:
			continue
		var cx := home % g
		var cz := int(home / g)
		for dz in [-1, 0, 1]:
			var nz: int = cz + int(dz)
			if nz < 0 or nz >= g:
				continue
			for dx in [-1, 0, 1]:
				if int(dx) == 0 and int(dz) == 0:
					continue
				var nx: int = cx + int(dx)
				if nx < 0 or nx >= g:
					continue
				var nc: int = nz * g + nx
				var c := WorldMap.cell_center(nc)
				var ddx := n.pos.x - c.x
				var ddz := n.pos.z - c.z
				if ddx * ddx + ddz * ddz <= rad * rad:
					node_block[nc] = 1


## Залежь или дерево, по которым попадёт удар героя в сторону dir. Одно правило для сервера и подсказки.
func node_in_reach(h: Hero, dir: Vector3) -> ResNode:
	var best: ResNode = null
	var best_d := Defs.GATHER_REACH
	for n in nodes:
		if n.left <= 0:
			continue
		var to := Vector3(n.pos.x - h.pos.x, 0, n.pos.z - h.pos.z)
		var d := to.length()
		if d < best_d and (d < 1.0 or to.dot(dir) / d > 0.1):
			best_d = d
			best = n
	return best


func inside_walls(p: Vector3) -> bool:
	return absf(p.x) < Defs.WALL - 1.0 and absf(p.z) < Defs.WALL - 1.0


func has_building(kind: String) -> bool:
	for s in structs:
		if s.kind == kind and s.built and s.alive():
			return true
	return false


func carry_cap() -> int:
	return Defs.HERO_CARRY_STORE if has_building("storehouse") else Defs.HERO_CARRY


func is_night() -> bool:
	return phase == "night"


## Что герой может сделать прямо сейчас с тем, что рядом. Одна логика для сервера и подсказок.
## Возвращает {"use": {...}, "repair": Struct, "upgrade": Struct, "weapons": Struct}
func options_for(h: Hero) -> Dictionary:
	var out := {}
	if not h.alive:
		return out
	if h.mount >= 0:
		out["use"] = {"what": "dismount", "s": structs[h.mount], "text": "Отойти от орудия"}
		return out
	var best_use := 1e9
	var best_rep := 1e9
	var best_up := 1e9
	for s in structs:
		var d := Vector2(s.pos.x - h.pos.x, s.pos.z - h.pos.z).length()
		var reach := Defs.REACH
		if s.kind == "tower" or s.kind == "gatetower":
			reach = 6.5
		elif s.kind == "bridge":
			reach = 9.0
		elif s.kind == "sanctuary":
			reach = 6.0
		elif s.cells.size() >= 9:
			reach = 6.5
		if d > reach:
			continue
		if s.slot:
			if s.weapon != "" and s.user < 0 and d < best_use:
				best_use = d
				out["use"] = {"what": "mount", "s": s, "text": "Встать к орудию: %s" % String(Defs.WEAPONS[s.weapon]["name"]).to_lower()}
			elif s.weapon == "":
				out["weapons"] = s
		elif not s.built:
			var cost: Dictionary = Defs.STRUCT[s.kind]["cost"]
			if d < best_use:
				best_use = d
				out["use"] = {"what": "build", "s": s, "cost": cost, "text": "Построить: %s (%s) — %s" % [Defs.STRUCT[s.kind]["name"], Defs.cost_text(cost), Defs.STRUCT[s.kind]["hint"]]}
		elif s.kind == "bridge" and not s.alive():
			if d < best_use:
				best_use = d
				out["use"] = {"what": "bridge", "s": s, "cost": Defs.BRIDGE_COST, "text": "Восстановить мост (%s)" % Defs.cost_text(Defs.BRIDGE_COST)}
		elif s.kind == "sanctuary" and s.hp < s.max_hp and d < best_use:
			best_use = d
			out["use"] = {"what": "heal", "s": s, "cost": Defs.SOUL_HEAL_COST, "text": "Исцелить камень души (%s)" % Defs.cost_text(Defs.SOUL_HEAL_COST)}
		if s.built and s.breakable() and s.hp < s.max_hp and Defs.STRUCT[s.kind].has("repair") and s.kind != "bridge" and d < best_rep:
			best_rep = d
			out["repair"] = s
		if s.kind == "wall" and s.tier == 1 and s.alive() and d < best_up:
			best_up = d
			out["upgrade"] = s
	return out


# ---------- зеркалирование: разовые изменения ----------

## Применить событие к состоянию. Сервер вызывает это сам, клиент — получив событие по сети.
func apply(ev: Array) -> void:
	match ev[0]:
		"struct":
			var s := structs[ev[1]]
			s.hp = ev[2]
			s.max_hp = ev[3]
			s.tier = ev[4]
			s.built = ev[5]
			s.weapon = ev[6]
			s.user = ev[7]
			s.blocks = ev[8]
			s.burn = float(ev[9])
		"node":
			nodes[ev[1]].left = ev[2]
			_rebuild_node_block()
		"crater":
			craters.append([ev[1], ev[2], ev[3], ev[4]])
			map.dig(ev[1], ev[2], ev[3], ev[4])
		"stock":
			stock = ev[1]
		"phase":
			phase = ev[1]
			day = ev[2]
			phase_left = ev[3]
		"wave":
			wave_faction = ev[1]
			wave_dirs = ev[2]
			wave_total = ev[3]
		"over":
			over = ev[1]
		"bag":
			if ev[2] == null:
				bags.erase(ev[1])
			else:
				var b := Bag.new()
				b.id = ev[1]
				b.pos = ev[2]
				b.carry = ev[3]
				bags[b.id] = b


func struct_event(s: Struct) -> Array:
	return ["struct", s.id, s.hp, s.max_hp, s.tier, s.built, s.weapon, s.user, s.blocks, s.burn]


# ---------- зеркалирование: подвижные сущности ----------

const SNAP_ENEMIES := 90        # врагов в одном пакете, чтобы пакет помещался в MTU

var _snap_seq := 0
var _snap_seen := {}
var _snap_cur := -1


## Снимок подвижных сущностей: массив пакетов. Враги упакованы в байты по 12 на штуку.
func pack_dynamic() -> Array:
	var hs := []
	for id in heroes:
		var h: Hero = heroes[id]
		hs.append([h.id, h.slot, h.pos, h.yaw, h.moving, h.hp, h.alive, h.respawn, h.carry, h.mount, h.aim, h.act, h.act_seq, h.attack_cd, h.shoot_cd, h.dodge_cd, h.dodge_left, h.working])
	var ss := []
	for id in shots:
		var s: Shot = shots[id]
		ss.append([s.id, s.kind, s.pos, s.dir])
	var kinds: Array = Defs.ENEMIES.keys()
	var list: Array = enemies.values()
	var parts := maxi(int(ceil(list.size() / float(SNAP_ENEMIES))), 1)
	_snap_seq += 1
	var out := []
	for part in parts:
		var buf := StreamPeerBuffer.new()
		for i in range(part * SNAP_ENEMIES, mini((part + 1) * SNAP_ENEMIES, list.size())):
			var e: Enemy = list[i]
			buf.put_u16(e.id & 0xffff)
			buf.put_u8(kinds.find(e.kind))
			buf.put_16(clampi(int(round(e.pos.x * 100.0)), -32767, 32767))
			buf.put_16(clampi(int(round(e.pos.z * 100.0)), -32767, 32767))
			buf.put_u8(int(fposmod(e.yaw, TAU) / TAU * 255.0))
			buf.put_u8(int(clampf(e.hp / e.max_hp, 0.0, 1.0) * 255.0))
			buf.put_u8((1 if e.alive else 0) | (2 if e.moving else 0))
			buf.put_u8(e.act_seq & 0xff)
			buf.put_u8(int(clampf(e.lift, 0.0, 25.0) * 10.0))
		out.append([_snap_seq, part, parts, time, phase_left, wave_left, hs if part == 0 else [], buf.data_array, ss if part == 0 else []])
	return out


func unpack_dynamic(data: Array, own_id: int) -> void:
	var seq: int = data[0]
	if seq != _snap_cur:
		_snap_cur = seq
		_snap_seen = {}
	time = data[3]
	phase_left = data[4]
	wave_left = data[5]
	if data[1] == 0:
		_unpack_heroes(data[6], own_id)
		_unpack_shots(data[8])
	var kinds: Array = Defs.ENEMIES.keys()
	var buf := StreamPeerBuffer.new()
	buf.data_array = data[7]
	while buf.get_available_bytes() >= 12:
		var id := buf.get_u16()
		var kind: String = kinds[buf.get_u8()]
		var x := buf.get_16() / 100.0
		var z := buf.get_16() / 100.0
		var yaw := buf.get_u8() / 255.0 * TAU
		var hp := buf.get_u8() / 255.0
		var flags := buf.get_u8()
		var act := buf.get_u8()
		var lift := buf.get_u8() / 10.0
		var e: Enemy = enemies.get(id)
		if e == null:
			e = Enemy.new()
			e.id = id
			e.kind = kind
			e.act_seq = act
			enemies[id] = e
		_snap_seen[id] = true
		e.pos = Vector3(x, ground(x, z), z)
		e.yaw = yaw
		e.max_hp = 1.0
		e.hp = hp
		e.alive = (flags & 1) != 0
		e.moving = (flags & 2) != 0
		e.act_seq = act
		e.lift = lift
	if data[1] == data[2] - 1:
		for id in enemies.keys():
			if not _snap_seen.has(id):
				enemies.erase(id)


func _unpack_heroes(list: Array, own_id: int) -> void:
	var seen := {}
	for a in list:
		var h: Hero = heroes.get(a[0])
		if h == null:
			h = Hero.new()
			h.id = a[0]
			h.pos = a[2]
			heroes[h.id] = h
		seen[h.id] = true
		h.slot = a[1]
		if h.id != own_id or not a[6] or a[9] >= 0 or not h.alive:
			h.pos = a[2]
			h.yaw = a[3]
			h.moving = a[4]
		h.hp = a[5]
		h.alive = a[6]
		h.respawn = a[7]
		h.carry = a[8]
		h.mount = a[9]
		if h.id != own_id:
			h.aim = a[10]
		h.act = a[11]
		h.act_seq = a[12]
		if h.id != own_id:
			h.attack_cd = a[13]
			h.shoot_cd = a[14]
			h.dodge_cd = a[15]
		else:
			h.attack_cd = maxf(h.attack_cd, a[13]) if a[13] > 0.0 else minf(h.attack_cd, 0.12)
			h.shoot_cd = maxf(h.shoot_cd, a[14]) if a[14] > 0.0 else minf(h.shoot_cd, 0.12)
			h.dodge_cd = maxf(h.dodge_cd, a[15]) if a[15] > 0.0 else minf(h.dodge_cd, 0.12)
		h.dodge_left = a[16]
		h.working = a[17]
	for id in heroes.keys():
		if not seen.has(id):
			heroes.erase(id)


func _unpack_shots(list: Array) -> void:
	var seen := {}
	for a in list:
		var s: Shot = shots.get(a[0])
		if s == null:
			s = Shot.new()
			s.id = a[0]
			s.kind = a[1]
			shots[s.id] = s
		seen[s.id] = true
		s.pos = a[2]
		s.dir = a[3]
	for id in shots.keys():
		if not seen.has(id):
			shots.erase(id)


## Полный снимок для подключившегося игрока.
func pack_full() -> Dictionary:
	var ss := []
	for s in structs:
		ss.append(struct_event(s))
	var ns := PackedInt32Array()
	for n in nodes:
		ns.append(n.left)
	var bs := []
	for id in bags:
		bs.append(["bag", id, bags[id].pos, bags[id].carry])
	return {"seed": map.seed_value, "structs": ss, "nodes": ns, "craters": craters, "stock": stock, "phase": ["phase", phase, day, phase_left], "wave": ["wave", wave_faction, wave_dirs, wave_total], "over": over, "bags": bs}


func unpack_full(data: Dictionary) -> void:
	for ev in data["structs"]:
		apply(ev)
	var ns: PackedInt32Array = data["nodes"]
	for i in ns.size():
		nodes[i].left = ns[i]
	_rebuild_node_block()
	for c in data["craters"]:
		apply(["crater", c[0], c[1], c[2], c[3]])
	stock = data["stock"]
	apply(data["phase"])
	apply(data["wave"])
	over = data["over"]
	for ev in data["bags"]:
		apply(ev)
