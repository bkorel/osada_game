class_name HeroEffects
extends MeshInstance3D
## Один прозрачный слой для героев и защиты врагов. Долгие эффекты восстанавливаются
## из снимков, короткие оставляют след там, где прошёл удар или рывок.

const GOLD := Color(1.0, 0.79, 0.33)
const FROST := Color(0.44, 0.87, 1.0)
const FIRE := Color(1.0, 0.53, 0.25)
const BANNER := Color(1.0, 0.34, 0.16)
const SHIELD := Color(0.62, 0.82, 1.0)
const TRAIL_TIME := 0.055
const TRAIL_LENGTH := 1.65


## За кадр широкого взмаха остриё успевает обогнуть героя. Между двумя
## видимыми позами читаем только цепочку кисти, не двигая сам скелет.
class BladePath:
	var clip: Animation
	var hand: int
	var rest: Array[Transform3D] = []
	var positions := PackedInt32Array()
	var rotations := PackedInt32Array()
	var clip_time := 0.0
	var correction := Transform3D.IDENTITY
	var tips: Array[Vector3] = []
	var inside: Array[Vector3] = []
	var times: Array[float] = []

	func _init(player: AnimationPlayer, rig: Skeleton3D) -> void:
		clip = player.get_animation(player.current_animation)
		hand = rig.find_bone("hand_r")
		var path := player.get_node(player.root_node).get_path_to(rig)
		var bone := hand
		while bone >= 0:
			var track := NodePath("%s:%s" % [path, rig.get_bone_name(bone)])
			rest.append(rig.get_bone_rest(bone))
			positions.append(clip.find_track(track, Animation.TYPE_POSITION_3D))
			rotations.append(clip.find_track(track, Animation.TYPE_ROTATION_3D))
			bone = rig.get_bone_parent(bone)

	func wrist(time: float) -> Transform3D:
		var pose := Transform3D.IDENTITY
		for i in rest.size():
			var joint := rest[i]
			if positions[i] >= 0:
				joint.origin = clip.position_track_interpolate(positions[i], time)
			if rotations[i] >= 0:
				joint.basis = Basis(clip.rotation_track_interpolate(rotations[i], time))
			pose = joint * pose
		return pose

	func add(tip: Vector3, inner: Vector3, time: float) -> void:
		tips.append(tip)
		inside.append(inner)
		times.append(time)

	func reset() -> void:
		tips.clear()
		inside.clear()
		times.clear()

	func sample(view: UnitView, edge: PackedVector3Array, age: float) -> void:
		var rig := view.hero_tools._rig
		var grip := rig.global_transform * rig.get_bone_global_pose(hand)
		var time := view.player.current_animation_position
		# Переносим шаг, поворот героя и отклонение от попадания на всю дугу.
		var offset := grip * wrist(time).affine_inverse()
		if not times.is_empty():
			var start := times[-1]
			var span := age - start
			var jumped := correction.origin.distance_to(offset.origin) > 1.5
			if span <= 0.0 or span > TRAIL_TIME or time <= clip_time or jumped:
				reset()
			else:
				var local := grip.affine_inverse()
				var tip := local * edge[0]
				var inner := local * edge[1]
				# На развороте концы дуги могут оказаться рядом даже при быстром взмахе.
				var distance := tips[-1].distance_to(edge[0])
				var steps := clampi(ceili(maxf(span * 240.0, distance / 0.125)), 1, 24)
				for i in range(1, steps):
					var u := float(i) / steps
					var pose := correction.interpolate_with(offset, u) * wrist(lerpf(clip_time, time, u))
					add(pose * tip, pose * inner, lerpf(start, age, u))
		add(edge[0], edge[1], age)
		clip_time = time
		correction = offset
		while times.size() > 48 or (times.size() > 2 and age - times[1] >= TRAIL_TIME):
			tips.pop_front()
			inside.pop_front()
			times.pop_front()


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
	var path: BladePath

var _traces: Array[Trace] = []
var _batch := ImmediateMesh.new()
var _drawing := false
var _ink: StandardMaterial3D
var _deck_ink: StandardMaterial3D
var _on_deck := false
var _banners: Array[GameState.Enemy] = []
var _directions: Array[Vector3] = []
var _lit_bows: Array[UnitView] = []


func _ready() -> void:
	visibility_changed.connect(_release_bows)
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
	_ink = mat
	# Под крышей галереи лента на досках пропала бы. Показываем её поверх
	# крыши там же, где виден силуэт бойца. Туман по-прежнему режет дугу.
	_deck_ink = mat.duplicate()
	_deck_ink.no_depth_test = true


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
		# При наложении взмахов предыдущая дуга догорает на своём месте.
		for old in _traces:
			if old.kind == "blade" and old.hero_id == h.id:
				old.blade = null
		_trace("blade", h.pos, Vector3.ZERO, 0.22, h.combo)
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
		_batch.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _deck_ink if _on_deck else _ink)
		_drawing = true
	_batch.surface_set_color(Color(color, strength))
	_batch.surface_add_vertex(pos)


func _finish_surface() -> void:
	if _drawing:
		_batch.surface_end()
		_drawing = false


func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color, bright: float, dim: float) -> void:
	_vertex(a, color, bright)
	_vertex(b, color, bright)
	_vertex(c, color, dim)
	_vertex(c, color, dim)
	_vertex(d, color, dim)
	_vertex(a, color, bright)


## Клич и чары проверяют расстояние до бойца по прямой. Землю и каждый настил обводим отдельно,
## чтобы на краю стены лента не срезала угол между уровнями.
func _ally_circle(st: GameState, fog: FogView, at: Vector3, radius: float, width: float, color: Color, alpha: float) -> void:
	_circle(st, fog, at, radius, width, color, alpha, true)
	if absf(maxf(absf(at.x), absf(at.z)) - Defs.WALL) > radius + Defs.CELL * 0.5:
		return
	_finish_surface()
	_on_deck = true
	for deck: float in [Defs.WALL_TOP, Defs.WALL2_TOP]:
		var dy := at.y - deck
		if absf(dy) < radius:
			_circle(st, fog, at, sqrt(radius * radius - dy * dy), width, color, alpha, false, deck)
	_finish_surface()
	_on_deck = false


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


## При синхронизации фигур кисть ещё в позе прошлого кадра. Ждём позу,
## которую получит меш меча, включая поправки модификаторов скелета.
func _queue_blade(item: Trace, fog: FogView) -> bool:
	if not is_instance_valid(item.blade):
		return false
	var v := item.blade
	if not v.is_visible_in_tree() or v.is_dead() or v.hero_tools == null or v.player == null:
		return false
	var rig := v.hero_tools._rig
	if not is_instance_valid(rig) or not v.player.current_animation.begins_with("attack"):
		return false
	if item.path == null:
		item.path = BladePath.new(v.player, rig)
	elif item.path.clip != v.player.get_animation(v.player.current_animation):
		return false
	var draw := _blade.bind(item, fog)
	if not rig.skeleton_updated.is_connected(draw):
		rig.skeleton_updated.connect(draw, CONNECT_ONE_SHOT)
	return true


## У двух половин ленты общая светлая линия. Оба края сходят на нет,
## у соседних треугольников в стыке одинаковая яркость.
func _blade_side(a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color, start: float, end: float) -> void:
	_vertex(a, color, start)
	_vertex(b, color, end)
	_vertex(c, color, 0.0)
	_vertex(c, color, 0.0)
	_vertex(d, color, 0.0)
	_vertex(a, color, start)


func _blade(item: Trace, fog: FogView) -> void:
	if not _traces.has(item) or not is_instance_valid(item.blade):
		return
	var edge := item.blade.hero_tools.blade_segment()
	if edge.is_empty() or not fog.seen(edge[0].x, edge[0].z):
		item.path.reset()
		return
	var path := item.path
	path.sample(item.blade, edge, item.age)
	_draw_trail(item, fog)


func _draw_trail(item: Trace, fog: FogView) -> void:
	var path := item.path
	if path == null or path.times.size() < 2 or item.age - path.times[-1] >= TRAIL_TIME:
		return
	var fade := smoothstep(0.045, 0.12, item.age) * (1.0 - smoothstep(0.17, item.life, item.age))
	if fade <= 0.0:
		return
	var col := GOLD if item.step == 3 else FROST
	var prev_tip := path.tips[-1]
	if not fog.seen(prev_tip.x, prev_tip.z):
		return
	var prev_ridge := prev_tip
	var prev_inner := prev_tip
	var prev_alpha := fade * 0.3
	var distance := 0.0
	# Отсчёт от самого острия. На быстром развороте ограничиваем и длину,
	# чтобы даже за несколько десятков миллисекунд след не обвил героя.
	for i in range(path.times.size() - 2, -1, -1):
		var tip := path.tips[i]
		var segment := prev_tip.distance_to(tip)
		distance += segment
		var age := item.age - path.times[i]
		var tail := maxf(distance / TRAIL_LENGTH, age / TRAIL_TIME)
		if tail >= 1.0:
			var by_length := (distance - TRAIL_LENGTH) / maxf(segment, 0.00001)
			var by_time := (age - TRAIL_TIME) / (path.times[i + 1] - path.times[i])
			tip = tip.lerp(prev_tip, maxf(by_length, by_time))
		elif i == 0:
			tail = 1.0
		var width := 0.68 * smoothstep(0.0, 0.28, distance) * (1.0 - smoothstep(0.25, 1.0, tail))
		var inner := tip.lerp(path.inside[i], width)
		if not fog.seen(tip.x, tip.z) or not fog.seen(inner.x, inner.z):
			break
		var ridge := tip.lerp(inner, 0.22)
		var alpha := fade * 0.56 * (1.0 - smoothstep(0.05, 1.0, tail))
		_blade_side(prev_ridge, ridge, tip, prev_tip, col, prev_alpha, alpha)
		_blade_side(prev_ridge, ridge, inner, prev_inner, col, prev_alpha, alpha)
		if tail >= 1.0:
			break
		prev_tip = tip
		prev_ridge = ridge
		prev_inner = inner
		prev_alpha = alpha
	_finish_surface()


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


## Лучник может уйти из обзора или лишиться метки без отдельного события.
func _release_bows(keep: Array[UnitView] = []) -> void:
	for view in _lit_bows:
		if is_instance_valid(view) and not keep.has(view):
			view.set_bow_tint(Color.TRANSPARENT)
	_lit_bows = keep


func _allies(st: GameState, fog: FogView, camera: Basis, soldiers: Dictionary, shots: Dictionary,
		aim: GameState.Hero, aura: GameState.Hero) -> void:
	var lit: Array[UnitView] = []
	var preview := PackedInt32Array()
	if aim != null and HeroTechniques.ready(aim, 3):
		var tint := GOLD
		if aim.enchant != "":
			preview = st.volley_targets(aim).ids
			tint = FIRE if aim.enchant == "fire" else FROST
		if aim.look == "hero_meshy":
			aura = aim
		if aim.look == "hero_meshy" or aim.enchant != "":
			_ally_circle(st, fog, aim.pos, Defs.AURA_RADIUS, 0.18, tint, 0.62)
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
			var color := FIRE if key == "fire" else FROST
			view.set_bow_tint(Color(color, 0.94 if u.volley != "" else 0.76))
			lit.append(view)
			_bow_mark(view, camera, color, u.volley_left)
	_release_bows(lit)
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
			_ally_circle(st, fog, h.pos, Defs.AURA_RADIUS, 0.28, GOLD, pulse * minf(h.aura_left * 2.0, 1.0))
		if h.rain_left > 0.0:
			_rain(st, fog, h)
	_allies(st, fog, camera, soldiers, shots, aim, aura)
	for i in range(_traces.size() - 1, -1, -1):
		var item := _traces[i]
		# До контакта герой может сделать шаг. Затем точку удара фиксируем.
		if item.kind == "blade" and item.age < Defs.SWING_DELAY and is_instance_valid(item.blade):
			var owner_hero: GameState.Hero = st.heroes.get(item.hero_id)
			if owner_hero != null and owner_hero.alive:
				item.a = owner_hero.pos
		item.age += dt
		if item.age >= item.life:
			_traces.remove_at(i)
			continue
		if item.kind == "blade":
			var hero: GameState.Hero = st.heroes.get(item.hero_id)
			if hero == null or not hero.alive:
				_traces.remove_at(i)
			elif not fog.seen(hero.pos.x, hero.pos.z) or not fog.seen(item.a.x, item.a.z):
				if item.path != null:
					item.path.reset()
			elif not _queue_blade(item, fog):
				_draw_trail(item, fog)
			continue
		if not fog.seen(item.a.x, item.a.z):
			continue
		var t := item.age / item.life
		match item.kind:
			"spin":
				_sweep(item, t)
			"cry":
				_ally_circle(st, fog, item.a, Defs.AURA_RADIUS * t, 0.64, GOLD, 1.0 - t)
			"jump", "charge":
				if not fog.seen(item.b.x, item.b.z):
					continue
				var side := (item.b - item.a).cross(Vector3.UP).normalized()
				for j: int in [-1, 1]:
					var offset := side * j * 0.46 + Vector3.UP * 0.85
					var end := item.b + offset
					var start := item.a.lerp(item.b, t) + offset
					_quad(end, end + Vector3.UP * 0.17, start + Vector3.UP * 0.17, start, FROST if item.kind == "charge" else FIRE, 1.0 - t, 0.0)
	_finish_surface()
