class_name HeroEffects
extends MeshInstance3D
## Один прозрачный слой для героев и защиты врагов. Долгие эффекты восстанавливаются
## из снимков, короткие оставляют след там, где прошёл удар или рывок.

const GOLD := Color(1.0, 0.79, 0.33)
const FROST := Color(0.44, 0.87, 1.0)
const FIRE := Color(1.0, 0.53, 0.25)
const BANNER := Color(1.0, 0.34, 0.16)
const SHIELD := Color(0.62, 0.82, 1.0)

class Trace:
	var kind := ""
	var a := Vector3.ZERO
	var b := Vector3.ZERO
	var age := 0.0
	var life := 0.0
	var step := 0
	var radius := 0.0
	var hero_id := -1
	var blade: UnitView
	var edges: Array[PackedVector3Array] = []
	var times: Array[float] = []

var _traces: Array[Trace] = []
var _batch := ImmediateMesh.new()
var _drawing := false
var _banners: Array[GameState.Enemy] = []
var _directions: Array[Vector3] = []


func _ready() -> void:
	for i in 65:
		_directions.append(Vector3.FORWARD.rotated(Vector3.UP, TAU * i / 64.0))
	mesh = _batch
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	material_override = mat


func _trace(kind: String, a: Vector3, b: Vector3, life: float, step: int = 0) -> void:
	var item := Trace.new()
	item.kind = kind
	item.a = a
	item.b = b
	item.life = life
	item.step = step
	_traces.append(item)


func swing(h: GameState.Hero, view: UnitView) -> void:
	if h.ability_slot == 0 and h.combo > 0:
		_trace("blade", h.pos, Vector3.FORWARD.rotated(Vector3.UP, h.yaw), 0.29, h.combo)
		_traces.back().hero_id = h.id
		_traces.back().blade = view


func cast(fx: Fx, h: GameState.Hero, origin: Vector3, slot: int, target: Vector3) -> void:
	var ranger := h.look == "hero_red"
	if slot == 1 and not ranger:
		_trace("spin", origin, Vector3.FORWARD, 0.42)
		_traces.back().radius = h.spin_radius()
	elif slot == 2:
		_trace("jump" if ranger else "charge", origin, target, 0.34)
		fx.puff(origin + Vector3.UP * 0.2, Color(0.7, 0.61, 0.45), 5, 1.0, 0.4)
	elif slot == 3 and not ranger:
		_trace("cry", origin, origin, 0.55)
		fx.burst(origin + Vector3.UP * 1.1, GOLD, 15, 3.2, 0.09, 0.65, -3.0, 62.0, false, 1.4)


func _vertex(pos: Vector3, color: Color, strength: float) -> void:
	if not _drawing:
		_batch.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
		_drawing = true
	_batch.surface_set_color(Color(color, strength))
	_batch.surface_add_vertex(pos)


func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color, bright: float, dim: float) -> void:
	_vertex(a, color, bright)
	_vertex(b, color, bright)
	_vertex(c, color, dim)
	_vertex(c, color, dim)
	_vertex(d, color, dim)
	_vertex(a, color, bright)


## Клич измеряет расстояние по прямой. Землю и каждый настил обводим отдельно,
## чтобы на краю стены лента не срезала угол между уровнями.
func _cry_circle(st: GameState, fog: FogView, at: Vector3, radius: float, width: float, color: Color, alpha: float) -> void:
	_circle(st, fog, at, radius, width, color, alpha, true)
	if absf(maxf(absf(at.x), absf(at.z)) - Defs.WALL) > radius + Defs.CELL * 0.5:
		return
	for deck: float in [Defs.WALL_TOP, Defs.WALL2_TOP]:
		var dy := at.y - deck
		if absf(dy) < radius:
			_circle(st, fog, at, sqrt(radius * radius - dy * dy), width, color, alpha, false, deck)


## Лента повторяет рельеф. Вне открытой части карты её сегменты не видны.
func _circle(st: GameState, fog: FogView, at: Vector3, radius: float, width: float, color: Color, alpha: float,
		spherical: bool = false, deck: float = 0.0) -> void:
	var prev := Vector3.ZERO
	var inside := Vector3.ZERO
	var visible_prev := false
	for dir in _directions:
		var point := at + dir * radius
		if deck > 0.0:
			var wall := st._outer_wall_at(point.x, point.z)
			if wall == null or st._wall_deck(wall) != deck:
				visible_prev = false
				continue
			point.y = deck
		else:
			point.y = st.ground(point.x, point.z)
			if spherical:
				# На ровном месте хватает первой высоты. На склоне уточняем её у новой границы.
				for step in 2:
					if absf(point.distance_squared_to(at) - radius * radius) < 0.01:
						break
					var dy := point.y - at.y
					point = at + dir * sqrt(maxf(0.0, radius * radius - dy * dy))
					point.y = st.ground(point.x, point.z)
				if absf(point.distance_to(at) - radius) > 0.12:
					visible_prev = false
					continue
		var shown := fog.seen(point.x, point.z)
		point.y += 0.12
		var inner := point - dir * minf(width, radius)
		if shown and visible_prev:
			_quad(prev, point, inner, inside, color, alpha, 0.0)
		prev = point
		inside = inner
		visible_prev = shown


## Узкий след тянется за остриём, включая обратный взмах и удар сверху.
## Короткая история в мировых координатах сохраняет длину следа при смене FPS.
func _blade(item: Trace, fog: FogView) -> void:
	const TRAIL := 0.075
	if not is_instance_valid(item.blade):
		return
	var v := item.blade
	if not v.visible or v.is_dead() or v.hero_tools == null:
		return
	while not item.times.is_empty() and item.age - item.times[0] > TRAIL:
		item.times.pop_front()
		item.edges.pop_front()
	if v.player.current_animation.begins_with("attack") and item.age < Defs.SWING_DELAY + TRAIL:
		var edge := v.hero_tools.blade_segment()
		if not edge.is_empty() and fog.seen(edge[0].x, edge[0].z):
			item.edges.append(edge)
			item.times.append(item.age)
	var col := GOLD if item.step == 3 else FROST
	for i in range(1, item.edges.size()):
		var prev := item.edges[i - 1]
		var next := item.edges[i]
		if not fog.seen(prev[0].x, prev[0].z) or not fog.seen(next[0].x, next[0].z):
			continue
		var fade := smoothstep(0.045, 0.12, item.times[i]) * (1.0 - smoothstep(0.17, 0.22, item.times[i]))
		var alpha := fade * (1.0 - smoothstep(0.0, TRAIL, item.age - item.times[i]))
		_quad(prev[0], next[0], next[1], prev[1], col, alpha * 0.8, 0.0)


func _sweep(item: Trace, t: float) -> void:
	var top := item.a + Vector3.UP * 1.18
	var fade := smoothstep(0.0, 0.22, t) * (1.0 - smoothstep(0.62, 1.0, t))
	var front := t * 1.6
	var prev := Vector3.ZERO
	var inside := Vector3.ZERO
	for i in 33:
		var u := i / 32.0
		var phase := clampf(front - (1.0 - u) * 0.69, 0.0, 1.0)
		var angle := lerpf(PI, -PI, phase)
		var dir := item.b.rotated(Vector3.UP, angle)
		var point := top + dir * item.radius
		var inner := point - dir * u * 0.72
		if i > 0:
			_quad(prev, point, inner, inside, GOLD, fade * u * 0.92, 0.0)
		prev = point
		inside = inner


func _rain(st: GameState, fog: FogView, h: GameState.Hero) -> void:
	var at := h.rain_pos
	_circle(st, fog, at, h.rain_radius(), 0.19, FIRE, 0.65)
	var elapsed := Defs.RAIN_TIME - h.rain_left
	var wave := floori(elapsed / Defs.RAIN_INTERVAL)
	var phase := fmod(elapsed, Defs.RAIN_INTERVAL) / Defs.RAIN_INTERVAL
	# Рисуем стрелы до прихода залпа. Разброс один для обоих экранов.
	for i in 13:
		var dir := Vector3.FORWARD.rotated(Vector3.UP, i * 2.4 + wave)
		var point := at + dir * sqrt((i + 0.5) / 13.0) * h.rain_radius()
		if not fog.seen(point.x, point.z):
			continue
		point.y = st.ground(point.x, point.z) + 0.12
		var slope := Vector3(-0.2, 1.0, 0.12)
		var low := point + slope * (1.0 - phase * phase) * 7.0
		var edge := Vector3.RIGHT * 0.07
		_quad(low - edge, low + edge, low + slope * 1.75 + edge, low + slope * 1.75 - edge, GOLD, 0.48 + 0.52 * phase, 0.05)


func visible_protection(e: GameState.Enemy) -> float:
	return GameState.protection_from(e, _banners)


## Маленький щит над полоской. Все значки входят в тот же меш, что и круг.
func _shield(view: UnitView, fog: FogView, camera: Basis, color: Color) -> void:
	# Фигура на клиенте догоняет снимок и может ещё быть по ту сторону тумана.
	if not fog.seen(view.position.x, view.position.z):
		return
	var at := view.position + Vector3.UP * (view.height + 0.45) + camera.y * 0.39
	var side := camera.x * 0.20
	var top := at + camera.y * 0.21
	var low := at - camera.y * 0.04
	_quad(top - side, top + side, low + side, low - side, color, 0.9, 0.58)
	_vertex(low - side, color, 0.58)
	_vertex(low + side, color, 0.58)
	_vertex(at - camera.y * 0.23, color, 0.83)


func _enemy_guards(st: GameState, fog: FogView, views: Dictionary, camera: Basis) -> void:
	_banners.clear()
	for id in st.enemies:
		var e: GameState.Enemy = st.enemies[id]
		if not e.alive or (e.kind != "banner_orc" and e.kind != "shieldbearer"):
			continue
		if not fog.seen(e.pos.x, e.pos.z):
			continue
		if e.kind == "banner_orc":
			_banners.append(e)
			_circle(st, fog, e.pos, Defs.BANNER_RADIUS, 0.22, BANNER, 0.42)
		elif visible_protection(e) > 0.0:
			var view: UnitView = views.get(id)
			if view != null and view.visible:
				_shield(view, fog, camera, SHIELD)
	if _banners.is_empty():
		return
	# В волне до двух знамён. Все защищённые бойцы получают метку в одном кадре.
	for id in views:
		var view: UnitView = views[id]
		if not view.visible:
			continue
		var e: GameState.Enemy = st.enemies.get(id)
		if e == null or e.kind == "shieldbearer" or not fog.seen(e.pos.x, e.pos.z):
			continue
		if visible_protection(e) > 0.0:
			_shield(view, fog, camera, BANNER)


## На светлом фоне цвет теряется. Огонь даёт наконечник, лёд — шесть лучей.
## После клича или дождя середина заполняется и появляется полоска времени.
func _bow_mark(view: UnitView, camera: Basis, color: Color, left: float) -> void:
	var at := view.position + Vector3.UP * (view.height + 0.45) + camera.y * 0.28
	if color == FROST:
		var center := at + camera.y * 0.37
		var start := 0.13 if left <= 0.0 else 0.0
		for axis: Vector2 in [Vector2.UP, Vector2(0.866, 0.5), Vector2(-0.866, 0.5)]:
			var ray := camera.x * axis.x + camera.y * axis.y
			var edge := (camera.x * axis.y - camera.y * axis.x) * 0.052
			for direction: float in [-1.0, 1.0]:
				var a := center + ray * start * direction
				var b := center + ray * 0.385 * direction
				_quad(a - edge, a + edge, b + edge, b - edge, color, 1.0, 0.9)
		if left > 0.0:
			var span := camera.x * 0.34 * left / Defs.VOLLEY_TIME
			var bar := center + camera.y * 0.48
			_quad(bar - span, bar + span, bar + span + camera.y * 0.09, bar - span + camera.y * 0.09, color, 1.0, 0.9)
		return
	var side := camera.x * 0.32
	var high := at + camera.y * 0.35
	var inner := at + camera.y * 0.13
	for sign_x: float in [-1.0, 1.0]:
		var edge := high + side * sign_x
		_quad(at, edge, edge - side * sign_x * 0.37, inner, color, 1.0, 0.82)
	if left <= 0.0:
		return
	_vertex(inner, color, 1.0)
	_vertex(high + side * 0.68, color, 0.8)
	_vertex(high - side * 0.68, color, 0.8)
	var tip := high + camera.y * (0.52 * left / Defs.VOLLEY_TIME)
	var width := camera.x * 0.075
	_quad(high - width, high + width, tip + width, tip - width, color, 1.0, 0.9)


## Два штриха у ног оставляют над головой место для личной метки стрелы.
func _haste_mark(view: UnitView, camera: Basis) -> void:
	var at := view.position + Vector3.UP * 0.18 + camera.x * 0.29
	var stroke := camera.x * 0.15 + camera.y * 0.32
	var width := camera.x * 0.11
	for i in 2:
		_quad(at + stroke, at + stroke + width, at + width, at, GOLD, 1.0, 0.55)
		at += camera.x * 0.21


func _allies(st: GameState, fog: FogView, camera: Basis, soldiers: Dictionary, shots: Dictionary,
		aim: GameState.Hero, aura: GameState.Hero) -> void:
	var preview := PackedInt32Array()
	if aim != null and HeroTechniques.ready(aim, 3):
		var tint := GOLD
		if aim.enchant != "":
			preview = st.volley_targets(aim).ids
			tint = FIRE if aim.enchant == "fire" else FROST
		if aim.look == "hero_meshy":
			aura = aim
			_cry_circle(st, fog, aim.pos, Defs.AURA_RADIUS, 0.18, tint, 0.62)
		elif aim.enchant != "":
			_circle(st, fog, aim.pos, Defs.AURA_RADIUS, 0.18, tint, 0.62)
	for u: GameState.Soldier in st.soldiers.values():
		var haste := aura != null and HeroTechniques.aura_ally(u, aura.pos)
		var bow := u.volley != "" or preview.has(u.id)
		if not haste and not bow:
			continue
		var view: UnitView = soldiers.get(u.id)
		if not u.alive or u.hidden or u.crew >= 0 or not is_instance_valid(view) or not view.visible:
			continue
		if not fog.seen(u.pos.x, u.pos.z) or not fog.seen(view.position.x, view.position.z):
			continue
		if haste:
			_haste_mark(view, camera)
		if bow:
			var key := u.volley if u.volley != "" else aim.enchant
			_bow_mark(view, camera, FIRE if key == "fire" else FROST, u.volley_left)
	for s: GameState.Shot in st.shots.values():
		if s.enchant == "" or s.soldier_id < 0 or not fog.seen(s.pos.x, s.pos.z):
			continue
		var node: Node3D = shots.get(s.id)
		if node == null or not node.visible or not fog.seen(node.position.x, node.position.z):
			continue
		var tint := MagicEffects.EMBER if s.enchant == "fire" else MagicEffects.FROST
		var side := s.dir.cross(camera.z).normalized() * 0.155
		var head := node.position
		_quad(head - camera.x * 0.16, head + camera.y * 0.22, head + camera.x * 0.16, head - camera.y * 0.22, tint, 1.0, 0.9)
		# У границы обзора обрываем хвост, даже если само остриё уже видно.
		for i in 5:
			var end := head - s.dir * 0.48
			if not fog.seen(end.x, end.z):
				break
			var narrow := side * 0.78
			_quad(head - side, head + side, end + narrow, end - narrow, tint, 1.0 - i * 0.2, 0.8 - i * 0.2)
			head = end
			side = narrow


func sync(st: GameState, fog: FogView, dt: float, views: Dictionary, camera: Basis,
		soldiers: Dictionary, shots: Dictionary, aim: GameState.Hero) -> void:
	if _batch.get_surface_count() > 0:
		_batch.clear_surfaces()
	_drawing = false
	_enemy_guards(st, fog, views, camera)
	var aura: GameState.Hero = null
	for h: GameState.Hero in st.heroes.values():
		if not h.alive:
			continue
		if h.aura_left > 0.0:
			aura = h
			var pulse := 0.52 + 0.17 * sin(h.aura_left * 4.0)
			_cry_circle(st, fog, h.pos, Defs.AURA_RADIUS, 0.28, GOLD, pulse * minf(h.aura_left * 2.0, 1.0))
		if h.rain_left > 0.0:
			_rain(st, fog, h)
	_allies(st, fog, camera, soldiers, shots, aim, aura)
	for i in range(_traces.size() - 1, -1, -1):
		var item := _traces[i]
		# До попадания герой может успеть сделать шаг. После — след остаётся на месте.
		if item.kind == "blade" and item.age < Defs.SWING_DELAY:
			var owner_hero: GameState.Hero = st.heroes.get(item.hero_id)
			if owner_hero != null and owner_hero.alive:
				item.a = owner_hero.pos
		item.age += dt
		if item.age >= item.life:
			_traces.remove_at(i)
			continue
		if not fog.seen(item.a.x, item.a.z):
			continue
		var t := item.age / item.life
		match item.kind:
			"blade":
				_blade(item, fog)
			"spin":
				_sweep(item, t)
			"cry":
				_cry_circle(st, fog, item.a, Defs.AURA_RADIUS * t, 0.64, GOLD, 1.0 - t)
			"jump", "charge":
				if not fog.seen(item.b.x, item.b.z):
					continue
				var side := (item.b - item.a).cross(Vector3.UP).normalized()
				for j: int in [-1, 1]:
					var offset := side * j * 0.46 + Vector3.UP * 0.85
					var end := item.b + offset
					var start := item.a.lerp(item.b, t) + offset
					_quad(end, end + Vector3.UP * 0.17, start + Vector3.UP * 0.17, start, FROST if item.kind == "charge" else FIRE, 1.0 - t, 0.0)
	if _drawing:
		_batch.surface_end()
