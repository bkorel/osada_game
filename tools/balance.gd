extends SceneTree
# Сила ночей без графики: godot --headless --path . -s tools/balance.gd -- [ночь ...]
# Ничего не проверяет: печатает таблицу и выходит с кодом 0.

const SEEDS: Array[int] = [7, 11, 23, 42, 99]
const CAP := 360.0
const YARD_X := 0.0
const YARD_Z := 18.0
const TIME_SPREAD := 20.0
const COUNT_SPREAD_ABS := 4.0
const COUNT_SPREAD_REL := 0.25
const HP_SPREAD_ABS := 400.0
const HP_SPREAD_REL := 0.12


func _initialize() -> void:
	_main()
	quit(0)


func _main() -> void:
	var nights: Array[int] = _nights()
	if nights.is_empty():
		print("Нет ночей для прогона: номера с 1 по %d." % Defs.NIGHTS)
		return
	var t0 := Time.get_ticks_msec()
	print("Сила ночей без защитников. Зёрна %s. Предел ночи %d с." % [_seed_text(), int(CAP)])
	print("Герой один стоит во дворе у (%.0f, %.0f) и не действует, здоровье полное каждый тик. Строения в начале ночи целые, ничего не построено и не улучшено." % [YARD_X, YARD_Z])
	print("Колонки: враги | пролом наружу | первый внутри | цитадель | камень души | потери стен и ворот | исход. В скобках — разброс по зёрнам, если он велик.")
	var table: Array = []
	var ticks := 0
	for day in nights:
		var d: int = int(day)
		var rows: Array = []
		for seed in SEEDS:
			var s: int = int(seed)
			var run: Dictionary = _run(d, s)
			ticks += int(run["ticks"])
			rows.append(run)
		print(_line(d, rows))
		table.append({"day": d, "rows": rows, "metrics": _metrics(rows)})
	_summary(table)
	var sec := float(Time.get_ticks_msec() - t0) / 1000.0
	var ms := 0.0
	if ticks > 0:
		ms = sec * 1000.0 / float(ticks)
	print("Прогон: %.1f с, %.2f мс/тик." % [sec, ms])


func _nights() -> Array[int]:
	var raw := OS.get_cmdline_user_args()
	if raw.is_empty():
		return _all_nights()
	var out: Array[int] = []
	var skipped: Array[String] = []
	for a in raw:
		var text: String = str(a)
		if not text.is_valid_int():
			skipped.append(text)
			continue
		var n: int = int(text)
		if n < 1 or n > Defs.NIGHTS:
			skipped.append(text)
			continue
		if not out.has(n):
			out.append(n)
	if not skipped.is_empty():
		print("Пропущены аргументы: %s." % ", ".join(skipped))
	return out


func _all_nights() -> Array[int]:
	var out: Array[int] = []
	for i in Defs.NIGHTS:
		out.append(i + 1)
	return out


func _seed_text() -> String:
	var parts: Array[String] = []
	for seed in SEEDS:
		parts.append(str(int(seed)))
	return ", ".join(parts)


# Южный двор: между вратами цитадели и наружными воротами.
# Точка появления героя внутри цитадели, для замера «стоит во дворе» она не годится.
func _yard_spot(st: GameState) -> Vector3:
	if st.hero_fits(YARD_X, YARD_Z):
		return Vector3(YARD_X, 0.0, YARD_Z)
	var ring := 0
	while ring < 4:
		var radius: float = 2.0 * float(ring + 1)
		var step := 0
		while step < 8:
			var ang: float = float(step) * TAU / 8.0
			var x: float = YARD_X + cos(ang) * radius
			var z: float = YARD_Z + sin(ang) * radius
			step += 1
			if absf(z) <= Defs.KEEP + 2.0:
				continue
			if not st.inside_walls(Vector3(x, 0.0, z)):
				continue
			if st.hero_fits(x, z):
				return Vector3(x, 0.0, z)
		ring += 1
	return Vector3(YARD_X, 0.0, YARD_Z)


func _run(day: int, seed: int) -> Dictionary:
	var map := WorldMap.new(seed)
	var st := GameState.new(map)
	var sim := Sim.new(st, seed)
	var hero: GameState.Hero = sim.add_hero(1)
	var spot := _yard_spot(st)
	st.day = day
	st.phase_left = 0.1
	var outer: Array[GameState.Struct] = []
	var inner: Array[GameState.Struct] = []
	var shell0 := 0.0
	for s: GameState.Struct in st.structs:
		if s.kind == "wall" or s.kind == "gate":
			outer.append(s)
			shell0 += s.max_hp
		elif s.kind == "cwall" or s.kind == "cdoor":
			inner.append(s)
			shell0 += s.max_hp
	var soul: GameState.Struct = st.sanctuary
	var seen := {}
	var kinds := {}
	var outer_t := -1.0
	var outer_what := ""
	var inside_t := -1.0
	var inner_t := -1.0
	var inner_what := ""
	var soul_hit := -1.0
	var soul_down := -1.0
	var planned := 0
	var saw_night := false
	var ended := ""
	var end_t := 0.0
	var guard := 0
	var guard_max := int((CAP + 20.0) / Defs.TICK)
	while st.over == "" and guard < guard_max:
		guard += 1
		# До тика, а не после: иначе один залп толпы уводит героя в возрождение.
		hero.pos = Vector3(spot.x, st.ground(spot.x, spot.z), spot.z)
		hero.moving = false
		hero.alive = true
		hero.hp = Defs.HERO_HP
		sim.tick(Defs.TICK)
		# Вспышки и надписи копятся всю ночь и раздувают прогон. Состоянию они не нужны.
		sim.events.clear()
		if st.phase != "night":
			if saw_night and st.phase == "day":
				ended = "dawn"
				end_t = st.night_time
				break
			continue
		if not saw_night:
			saw_night = true
			planned = st.wave_total
		for e: GameState.Enemy in st.enemies.values():
			if e.camp >= 0:
				continue
			if not seen.has(e.id):
				seen[e.id] = true
				kinds[e.kind] = int(kinds.get(e.kind, 0)) + 1
			if inside_t < 0.0 and st.inside_walls(e.pos):
				inside_t = st.night_time
		if outer_t < 0.0:
			var fell: Array[GameState.Struct] = _first_down(outer)
			if not fell.is_empty():
				outer_t = st.night_time
				outer_what = _group(fell)
		if inner_t < 0.0:
			var fell_in: Array[GameState.Struct] = _first_down(inner)
			if not fell_in.is_empty():
				inner_t = st.night_time
				inner_what = _group(fell_in)
		if soul_hit < 0.0 and soul.hp < soul.max_hp:
			soul_hit = st.night_time
		if soul_down < 0.0 and soul.hp <= 0.0:
			soul_down = st.night_time
		if st.over == "defeat":
			ended = "defeat"
			end_t = st.night_time
			break
		if st.over == "victory":
			ended = "dawn"
			end_t = st.night_time
			break
		if st.night_time >= CAP:
			ended = "cap"
			end_t = st.night_time
			break
	if ended == "":
		if st.over == "defeat":
			ended = "defeat"
		elif st.over == "victory":
			ended = "dawn"
		else:
			ended = "cap"
		end_t = st.night_time
	var shell1 := 0.0
	for s2: GameState.Struct in st.structs:
		if s2.kind == "wall" or s2.kind == "gate" or s2.kind == "cwall" or s2.kind == "cdoor":
			shell1 += maxf(s2.hp, 0.0)
	return {
		"total": seen.size(),
		"kinds": kinds,
		"planned": planned,
		"outer_t": outer_t,
		"outer_what": outer_what,
		"inside_t": inside_t,
		"inner_t": inner_t,
		"inner_what": inner_what,
		"soul_hit": soul_hit,
		"soul_down": soul_down,
		"soul_left": maxf(soul.hp, 0.0),
		"soul_max": soul.max_hp,
		"loss": shell0 - shell1,
		"ended": ended,
		"end_t": end_t,
		"ticks": guard,
	}


func _first_down(list: Array[GameState.Struct]) -> Array[GameState.Struct]:
	var out: Array[GameState.Struct] = []
	for s: GameState.Struct in list:
		if s.max_hp > 0.0 and s.hp <= 0.0:
			out.append(s)
	return out


func _group(found: Array[GameState.Struct]) -> String:
	var names: Array[String] = []
	for s: GameState.Struct in found:
		var label := _place(s)
		if not names.has(label):
			names.append(label)
	return " и ".join(names)


func _place(s: GameState.Struct) -> String:
	if s.kind == "gate":
		return "ворота"
	if s.kind == "cdoor":
		return "врата"
	return "стена " + _side(s.pos)


func _side(p: Vector3) -> String:
	if absf(p.x) > absf(p.z):
		if p.x > 0.0:
			return "восток"
		return "запад"
	if p.z > 0.0:
		return "юг"
	return "север"


func _line(day: int, rows: Array) -> String:
	var plan: Dictionary = Defs.NIGHT_PLAN[day - 1]
	var faction: String = String(Defs.FACTION_NAME[String(plan["faction"])])
	var budget := _num(float(plan["budget"]))
	var line := "ночь %d (%s, бюджет %s): %s" % [day, faction, budget, _enemies_text(day, rows)]
	line += " | пролом " + _when_what(rows, "outer_t", "outer_what")
	line += " | внутри " + _when(rows, "inside_t")
	line += " | цитадель " + _when_what(rows, "inner_t", "inner_what")
	line += " | камень " + _soul_text(rows)
	line += " | потери стен и ворот " + _loss_text(rows)
	line += " | " + _end_text(rows)
	return line


func _enemies_text(day: int, rows: Array) -> String:
	var totals: Array[float] = []
	for row in rows:
		var rec: Dictionary = row
		totals.append(float(rec["total"]))
	var text := "враги " + _spread(totals, _count_limit(totals), "")
	var note := _plan_note(rows)
	if note != "":
		text += note
	var parts: Array[String] = []
	for kind in _kind_order(day, rows):
		var vals: Array[float] = []
		var any := false
		for row in rows:
			var rec: Dictionary = row
			var got: Dictionary = rec["kinds"]
			var n: float = float(got.get(kind, 0))
			vals.append(n)
			if n > 0.0:
				any = true
		if not any:
			continue
		parts.append(_kind_name(kind) + " " + _spread(vals, _count_limit(vals), ""))
	if not parts.is_empty():
		text += " (" + ", ".join(parts) + ")"
	return text


func _plan_note(rows: Array) -> String:
	var arrived: Array[float] = []
	var planned: Array[float] = []
	for row in rows:
		var rec: Dictionary = row
		arrived.append(float(rec["total"]))
		planned.append(float(rec["planned"]))
	if absf(_mean(arrived) - _mean(planned)) < 0.8:
		return ""
	return ", в волне " + _spread(planned, _count_limit(planned), "")


func _kind_order(day: int, rows: Array) -> Array[String]:
	var plan: Dictionary = Defs.NIGHT_PLAN[day - 1]
	var mix: Dictionary = plan["mix"]
	var order: Array[String] = []
	for kind in mix:
		order.append(String(kind))
	for row in rows:
		var rec: Dictionary = row
		var got: Dictionary = rec["kinds"]
		for kind in got:
			var key: String = String(kind)
			if not order.has(key):
				order.append(key)
	return order


func _kind_name(kind: String) -> String:
	var info: Dictionary = Defs.ENEMIES[kind]
	return String(info["name"]).to_lower()


func _when(rows: Array, key: String) -> String:
	var vals: Array[float] = _times(rows, key)
	if vals.is_empty():
		return "нет"
	var text := _spread_sec(vals, TIME_SPREAD)
	if vals.size() != rows.size():
		text += " (%d/%d)" % [vals.size(), rows.size()]
	return text


func _when_what(rows: Array, time_key: String, what_key: String) -> String:
	var text := _when(rows, time_key)
	if text == "нет":
		return text
	var mix := _what_mix(rows, what_key)
	if mix != "":
		return text + " " + mix
	return text


func _times(rows: Array, key: String) -> Array[float]:
	var vals: Array[float] = []
	for row in rows:
		var rec: Dictionary = row
		var t: float = float(rec[key])
		if t >= 0.0:
			vals.append(t)
	return vals


func _what_mix(rows: Array, key: String) -> String:
	var count := {}
	var n := 0
	for row in rows:
		var rec: Dictionary = row
		var w: String = String(rec[key])
		if w == "":
			continue
		count[w] = int(count.get(w, 0)) + 1
		n += 1
	if n == 0:
		return ""
	if count.size() == 1:
		for w in count:
			return String(w)
	var keys: Array[String] = []
	for w in count:
		keys.append(String(w))
	keys.sort_custom(func(a: String, b: String) -> bool: return int(count[a]) > int(count[b]))
	var parts: Array[String] = []
	for w in keys:
		parts.append("%s %d/%d" % [w, int(count[w]), rows.size()])
	return ", ".join(parts)


func _soul_text(rows: Array) -> String:
	var hits: Array[float] = []
	var downs: Array[float] = []
	var lefts: Array[float] = []
	var soul_max := 0.0
	for row in rows:
		var rec: Dictionary = row
		soul_max = float(rec["soul_max"])
		var hit: float = float(rec["soul_hit"])
		if hit >= 0.0:
			hits.append(hit)
		var down: float = float(rec["soul_down"])
		if down >= 0.0:
			downs.append(down)
		else:
			lefts.append(float(rec["soul_left"]))
	var parts: Array[String] = []
	if hits.is_empty():
		parts.append("не тронут")
	else:
		var hit_s := _spread_sec(hits, TIME_SPREAD)
		if hits.size() != rows.size():
			hit_s += " (%d/%d)" % [hits.size(), rows.size()]
		parts.append("первая рана " + hit_s)
	if downs.size() == rows.size():
		parts.append("разрушен " + _spread_sec(downs, TIME_SPREAD))
	elif downs.is_empty():
		parts.append("осталось " + _spread(lefts, _hp_limit(lefts), "") + " из " + _num(soul_max))
	else:
		parts.append("разрушен %d/%d %s" % [downs.size(), rows.size(), _spread_sec(downs, TIME_SPREAD)])
		parts.append("иначе осталось " + _spread(lefts, _hp_limit(lefts), ""))
	return ", ".join(parts)


func _loss_text(rows: Array) -> String:
	var vals: Array[float] = []
	for row in rows:
		var rec: Dictionary = row
		vals.append(float(rec["loss"]))
	return _spread(vals, _hp_limit(vals), "")


func _end_text(rows: Array) -> String:
	var buckets := {"defeat": [], "dawn": [], "cap": []}
	for row in rows:
		var rec: Dictionary = row
		var key: String = String(rec["ended"])
		var bucket: Array = buckets[key]
		bucket.append(float(rec["end_t"]))
		buckets[key] = bucket
	var labels := {"defeat": "поражение", "dawn": "рассвет", "cap": "предел"}
	var order: Array[String] = ["defeat", "dawn", "cap"]
	var parts: Array[String] = []
	for key in order:
		var raw: Array = buckets[key]
		if raw.is_empty():
			continue
		var vals: Array[float] = []
		for x in raw:
			vals.append(float(x))
		var label: String = String(labels[key])
		if raw.size() != rows.size():
			label += " %d/%d" % [raw.size(), rows.size()]
		parts.append(label + " " + _spread_sec(vals, TIME_SPREAD))
	return ", ".join(parts)


func _spread(vals: Array[float], limit: float, suffix: String) -> String:
	var lo: float = vals[0]
	var hi: float = vals[0]
	var sum := 0.0
	for v in vals:
		var x: float = float(v)
		sum += x
		if x < lo:
			lo = x
		if x > hi:
			hi = x
	var mean := sum / float(vals.size())
	var text := _num(mean) + suffix
	if hi - lo >= limit:
		text += " [%s–%s]" % [_num(lo), _num(hi)]
	return text


func _spread_sec(vals: Array[float], limit: float) -> String:
	var lo: float = vals[0]
	var hi: float = vals[0]
	var sum := 0.0
	for v in vals:
		var x: float = float(v)
		sum += x
		if x < lo:
			lo = x
		if x > hi:
			hi = x
	var mean := sum / float(vals.size())
	var text := str(int(round(mean))) + " с"
	if hi - lo >= limit:
		text += " [%d–%d]" % [int(round(lo)), int(round(hi))]
	return text


func _num(v: float) -> String:
	var r: float = float(round(v))
	if absf(v - r) < 0.05:
		return str(int(r))
	return "%.1f" % v


func _mean(vals: Array[float]) -> float:
	var sum := 0.0
	for v in vals:
		sum += float(v)
	return sum / float(vals.size())


func _count_limit(vals: Array[float]) -> float:
	return maxf(COUNT_SPREAD_ABS, _mean(vals) * COUNT_SPREAD_REL)


func _hp_limit(vals: Array[float]) -> float:
	return maxf(HP_SPREAD_ABS, _mean(vals) * HP_SPREAD_REL)


func _metrics(rows: Array) -> Dictionary:
	var defeat_n := 0
	var defeat_sum := 0.0
	var soul_sum := 0.0
	var inner_n := 0
	var inner_sum := 0.0
	var outer_n := 0
	var outer_sum := 0.0
	var loss_sum := 0.0
	var soul_max := 1.0
	for row in rows:
		var rec: Dictionary = row
		soul_max = float(rec["soul_max"])
		soul_sum += soul_max - float(rec["soul_left"])
		loss_sum += float(rec["loss"])
		if String(rec["ended"]) == "defeat":
			defeat_n += 1
			defeat_sum += float(rec["end_t"])
		var it: float = float(rec["inner_t"])
		if it >= 0.0:
			inner_n += 1
			inner_sum += it
		var ot: float = float(rec["outer_t"])
		if ot >= 0.0:
			outer_n += 1
			outer_sum += ot
	var n := rows.size()
	var defeat_t := 10000.0
	if defeat_n > 0:
		defeat_t = defeat_sum / float(defeat_n)
	var inner_t := 10000.0
	if inner_n > 0:
		inner_t = inner_sum / float(inner_n)
	var outer_t := 10000.0
	if outer_n > 0:
		outer_t = outer_sum / float(outer_n)
	return {
		"defeat_n": defeat_n,
		"defeat_t": defeat_t,
		"soul_lost": soul_sum / float(n),
		"soul_max": soul_max,
		"inner_t": inner_t,
		"outer_t": outer_t,
		"loss": loss_sum / float(n),
		"n": n,
	}


# Тяжелее та ночь, что чаще и раньше кончается поражением.
# Дальше — урон камню, затем насколько рано пала цитадель, затем потери стен.
func _heavier(a: Dictionary, b: Dictionary) -> bool:
	var an := int(a["defeat_n"])
	var bn := int(b["defeat_n"])
	if an != bn:
		return an > bn
	if an > 0 and absf(float(a["defeat_t"]) - float(b["defeat_t"])) > 0.5:
		return float(a["defeat_t"]) < float(b["defeat_t"])
	if absf(float(a["soul_lost"]) - float(b["soul_lost"])) > 1.0:
		return float(a["soul_lost"]) > float(b["soul_lost"])
	if absf(float(a["inner_t"]) - float(b["inner_t"])) > 0.5:
		return float(a["inner_t"]) < float(b["inner_t"])
	if absf(float(a["loss"]) - float(b["loss"])) > 1.0:
		return float(a["loss"]) > float(b["loss"])
	if absf(float(a["outer_t"]) - float(b["outer_t"])) > 0.5:
		return float(a["outer_t"]) < float(b["outer_t"])
	return false


func _big_gap(a: Dictionary, b: Dictionary) -> bool:
	if int(a["defeat_n"]) != int(b["defeat_n"]):
		return true
	if int(a["defeat_n"]) > 0 and absf(float(a["defeat_t"]) - float(b["defeat_t"])) >= 20.0:
		return true
	if absf(float(a["soul_lost"]) - float(b["soul_lost"])) >= 200.0:
		return true
	var ain: float = float(a["inner_t"])
	var bin: float = float(b["inner_t"])
	if absf(ain - bin) >= 25.0 and (ain < 9000.0 or bin < 9000.0):
		return true
	if absf(float(a["loss"]) - float(b["loss"])) >= 2000.0:
		return true
	return false


func _score(m: Dictionary) -> float:
	var share: float = float(m["defeat_n"]) / float(m["n"])
	var when := CAP
	if int(m["defeat_n"]) > 0:
		when = float(m["defeat_t"])
	return share * 10000.0 + (CAP - when) + float(m["soul_lost"]) / 10.0


func _phrase(m: Dictionary) -> String:
	var n: int = int(m["n"])
	var dn: int = int(m["defeat_n"])
	if dn <= 0:
		var cit := "цитадель цела"
		if float(m["inner_t"]) < 9000.0:
			cit = "цитадель на %d с" % int(round(float(m["inner_t"])))
		return "без поражения, камень −%s, %s" % [_num(float(m["soul_lost"])), cit]
	var when := "на %d с" % int(round(float(m["defeat_t"])))
	if dn < n:
		return "поражение %d/%d %s" % [dn, n, when]
	return "поражение %s" % when


func _summary(table: Array) -> void:
	print("")
	print("Сводка")
	var defeats: Array[String] = []
	var held: Array[String] = []
	for item in table:
		var rec: Dictionary = item
		var m: Dictionary = rec["metrics"]
		var day: int = int(rec["day"])
		if int(m["defeat_n"]) <= 0:
			held.append(str(day))
		else:
			var piece := "ночь %d" % day
			if int(m["defeat_n"]) < int(m["n"]):
				piece += " %d/%d" % [int(m["defeat_n"]), int(m["n"])]
			piece += " на %d с" % int(round(float(m["defeat_t"])))
			defeats.append(piece)
	if defeats.is_empty():
		print("Поражений без защитников нет.")
	else:
		print("Поражение без защитников: %s." % ", ".join(defeats))
	if not held.is_empty():
		print("Без поражения: ночи %s." % ", ".join(held))
	_print_hardest(table)
	_print_surprises(table)


func _print_hardest(table: Array) -> void:
	var best: Dictionary = table[0]
	var tied: Array[int] = []
	tied.append(int(best["day"]))
	for i in range(1, table.size()):
		var rec: Dictionary = table[i]
		var bm: Dictionary = best["metrics"]
		var mm: Dictionary = rec["metrics"]
		if _heavier(mm, bm):
			best = rec
			tied.clear()
			tied.append(int(rec["day"]))
		elif not _heavier(bm, mm):
			tied.append(int(rec["day"]))
	if tied.size() == 1:
		var m: Dictionary = best["metrics"]
		print("Самая тяжёлая: ночь %d, %s." % [int(best["day"]), _phrase(m)])
		return
	var parts: Array[String] = []
	for id in tied:
		parts.append(str(int(id)))
	print("Самые тяжёлые: ночи %s." % ", ".join(parts))


func _print_surprises(table: Array) -> void:
	var by := {}
	var days: Array[int] = []
	for item in table:
		var rec: Dictionary = item
		var day: int = int(rec["day"])
		by[day] = rec
		days.append(day)
	days.sort()
	var notes: Array[String] = []
	var mentioned := {}
	for day in days:
		var prev: int = day - 1
		var nxt: int = day + 1
		if not by.has(prev) or not by.has(nxt):
			continue
		var cur: Dictionary = by[day]
		var left: Dictionary = by[prev]
		var right: Dictionary = by[nxt]
		var cm: Dictionary = cur["metrics"]
		var lm: Dictionary = left["metrics"]
		var rm: Dictionary = right["metrics"]
		var lighter := _heavier(lm, cm) and _heavier(rm, cm) and _big_gap(cm, lm) and _big_gap(cm, rm)
		var heavier := _heavier(cm, lm) and _heavier(cm, rm) and _big_gap(cm, lm) and _big_gap(cm, rm)
		if not lighter and not heavier:
			continue
		var word := "легче" if lighter else "тяжелее"
		notes.append("Ночь %d %s соседних %d и %d: %s; ночь %d — %s, ночь %d — %s." % [day, word, prev, nxt, _phrase(cm), prev, _phrase(lm), nxt, _phrase(rm)])
		mentioned[prev] = true
		mentioned[day] = true
		mentioned[nxt] = true
	var step_day := -1
	var step_prev := -1
	var step_gap := 0.0
	var have_step := false
	for i in range(1, days.size()):
		var day2: int = days[i]
		var prev2: int = days[i - 1]
		if day2 != prev2 + 1:
			continue
		if mentioned.has(day2) or mentioned.has(prev2):
			continue
		var later: Dictionary = by[day2]
		var earlier: Dictionary = by[prev2]
		var lm2: Dictionary = later["metrics"]
		var em2: Dictionary = earlier["metrics"]
		if not _big_gap(lm2, em2):
			continue
		var gap := absf(_score(lm2) - _score(em2))
		if not have_step or gap > step_gap:
			have_step = true
			step_gap = gap
			step_day = day2
			step_prev = prev2
	if have_step:
		var later2: Dictionary = by[step_day]
		var earlier2: Dictionary = by[step_prev]
		var lm3: Dictionary = later2["metrics"]
		var em3: Dictionary = earlier2["metrics"]
		if _heavier(lm3, em3):
			notes.append("Самый резкий шаг: ночь %d тяжелее ночи %d (%s против %s)." % [step_day, step_prev, _phrase(lm3), _phrase(em3)])
		else:
			notes.append("Самый резкий шаг: ночь %d легче ночи %d (%s против %s)." % [step_day, step_prev, _phrase(lm3), _phrase(em3)])
	if not notes.is_empty():
		for note in notes:
			print(note)
		return
	var adjacent := false
	for i in range(1, days.size()):
		if days[i] == days[i - 1] + 1:
			adjacent = true
			break
	if adjacent:
		print("Резких скачков между соседними ночами нет.")
	elif days.size() < 2:
		print("Соседние ночи в этот прогон не входят.")
	else:
		print("В прогоне нет ночей с соседними номерами, сравнивать не с чем.")
