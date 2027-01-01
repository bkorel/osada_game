class_name MagicEffects
extends Node3D
## at — точка на поверхности в мировых координатах. Для неровной земли и
## границы обзора можно передать st.ground и fog.seen при сборке сцены.

const FALL := 0.19
const MAX_HITS := 24
const MAX_SPELLS := 6
const SILK_SPARKS := 24
const EMBER := Color(1.0, 0.17, 0.035)
const GOLD := Color(1.0, 0.73, 0.21)
const FROST := Color(0.18, 0.65, 1.0)
const MINT := Color(0.11, 0.94, 0.53)

class Effect:
	var kind: String
	var at: Vector3
	var radius: float
	var age := 0.0
	var life: float
	var angle: float

var ground: Callable
var seen: Callable

var _hits: Array[Effect] = []
var _spells: Array[Effect] = []
var _sparks := MultiMesh.new()
var _count := 0
var _waves := ImmediateMesh.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	set_process(not _hits.is_empty() or not _spells.is_empty())
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	# Обычное смешивание ограничивает яркость даже у целой пачки попаданий.
	var gem := SphereMesh.new()
	gem.radius = 1.0
	gem.height = 2.0
	gem.radial_segments = 6
	gem.rings = 1
	_sparks.mesh = gem
	_sparks.transform_format = MultiMesh.TRANSFORM_3D
	_sparks.use_colors = true
	_sparks.instance_count = MAX_HITS * SILK_SPARKS + MAX_SPELLS * 56
	_sparks.visible_instance_count = 0
	var sparks := MultiMeshInstance3D.new()
	sparks.multimesh = _sparks
	sparks.material_override = mat
	sparks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sparks.top_level = true
	add_child(sparks)

	var waves := MeshInstance3D.new()
	waves.mesh = _waves
	var wave_mat: StandardMaterial3D = mat.duplicate()
	wave_mat.vertex_color_is_srgb = true
	wave_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	waves.material_override = wave_mat
	waves.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	waves.top_level = true
	add_child(waves)


func play(kind: String, at: Vector3, radius: float) -> void:
	if not is_inside_tree() or is_queued_for_deletion() or not _visible_at(at):
		return
	var fx := Effect.new()
	fx.kind = kind
	fx.at = at
	fx.radius = maxf(radius, 0.1)
	fx.angle = fposmod(at.x * 2.7 + at.z * 1.3, TAU)
	match kind:
		"fire", "ice", "silk_fire":
			if _hits.size() >= MAX_HITS:
				return
			fx.life = 0.28 if kind == "fire" else 0.24
			if kind == "silk_fire":
				fx.life = 0.68
			_hits.append(fx)
		"meteor", "heal":
			if _spells.size() >= MAX_SPELLS:
				_spells.pop_front()
			fx.life = FALL + 0.83 if kind == "meteor" else 1.35
			_spells.append(fx)
		_:
			return
	set_process(true)


func _process(delta: float) -> void:
	_count = 0
	if _waves.get_surface_count() > 0:
		_waves.clear_surfaces()
	_update(_spells, delta)
	_update(_hits, delta)
	_sparks.visible_instance_count = _count
	if _hits.is_empty() and _spells.is_empty():
		set_process(false)


func _update(effects: Array[Effect], delta: float) -> void:
	for i in range(effects.size() - 1, -1, -1):
		var fx := effects[i]
		fx.age += delta
		if fx.age >= fx.life or not _visible_at(fx.at):
			effects.remove_at(i)
			continue
		match fx.kind:
			"meteor":
				_meteor(fx)
			"heal":
				_heal(fx, fx.age / fx.life)
			"silk_fire":
				_burn_silk(fx, fx.age / fx.life)
			_:
				_hit(fx, fx.age / fx.life)


func _visible_at(p: Vector3) -> bool:
	return not seen.is_valid() or seen.call(p.x, p.z)


func _surface(p: Vector3) -> Vector3:
	if ground.is_valid():
		p.y = ground.call(p.x, p.z)
	return p + Vector3.UP * 0.12


func _dir(angle: float) -> Vector3:
	return Vector3(cos(angle), 0.0, sin(angle))


## Полуось вдоль движения задаёт длину и наклон осколка.
func _spark(p: Vector3, axis: Vector3, width: float, color: Color, alpha: float) -> void:
	if alpha < 0.01 or width < 0.001:
		return
	var basis := Basis(Quaternion(Vector3.UP, axis.normalized()))
	basis.x *= width
	basis.z *= width
	basis.y = axis
	_sparks.set_instance_transform(_count, Transform3D(basis, p))
	_sparks.set_instance_color(_count, Color(color, alpha))
	_count += 1


## Полупрозрачный склон переходит в тонкий гребень над землёй.
func _wave(fx: Effect, radius: float, width: float, lift: float, color: Color, alpha: float) -> void:
	if alpha < 0.01:
		return
	_waves.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in 65:
		var dir := _dir(TAU * i / 64.0)
		var outer := _surface(fx.at + dir * radius)
		var inner := _surface(fx.at + dir * maxf(0.0, radius - width))
		_waves.surface_set_color(Color(color, alpha if _visible_at(outer) else 0.0))
		_waves.surface_add_vertex(outer + Vector3.UP * lift)
		_waves.surface_set_color(Color(color, 0.0))
		_waves.surface_add_vertex(inner)
	_waves.surface_end()


func _meteor(fx: Effect) -> void:
	var size := clampf(fx.radius * 0.16, 0.42, 0.88)
	var t := (fx.age - FALL) / (fx.life - FALL)
	if t < 0.0:
		var path := Vector3(-4.6, 7.5, -2.8)
		var head := fx.at + path * (1.0 - pow(fx.age / FALL, 1.6)) + Vector3.UP * size * 0.55
		var back := path.normalized()
		for i in 12:
			var u := i / 12.0
			var offset := _dir(i * 2.4 + fx.age * 14.0) * size * u * 0.52
			_spark(head + back * (u * 4.0) + offset, back * (size + u), size * (1.0 - u),
					GOLD.lerp(EMBER, minf(u * 3.0, 1.0)), 1.0 - u)
		return

	var spread := 1.0 - pow(1.0 - minf(t * 1.45, 1.0), 3.0)
	var fade := 1.0 - smoothstep(0.24, 0.88, t)
	var r := fx.radius * spread
	_wave(fx, r, r * 0.46, 0.42 * fade, EMBER, 0.64 * fade)
	_wave(fx, r, 0.16, 0.43 * fade, GOLD, 0.84 * fade)
	# Ядро распадается раньше, чем оседают дальние угли.
	if t < 0.44:
		var heat := 1.0 - t / 0.44
		for i in 12:
			var dir := _dir(fx.angle + i * 2.4)
			var axis := dir * 0.58 + Vector3.UP * (1.2 + 0.65 * sin(i * 3.7))
			var p := fx.at + axis * size * (1.8 - heat)
			_spark(p, axis * size * heat, size * 0.53 * heat, EMBER.lerp(GOLD, heat * heat), heat)
	for i in 32:
		var dir := _dir(fx.angle + i * 2.4 + 0.12 * sin(i * 5.2))
		var seed := fmod(i * 0.4142, 1.0)
		var u := minf(t * (1.0 + seed * 0.65), 1.0)
		var height := 2.9 - seed * 2.2
		var reach := fx.radius * (0.32 + seed * 0.65)
		var p := fx.at + dir * reach * u + Vector3.UP * (0.2 + 4.0 * u * (1.0 - u) * height)
		var axis := dir * reach + Vector3.UP * (4.0 - 8.0 * u) * height
		if _visible_at(p):
			_spark(p, axis.normalized() * size * (1.0 - u), size * (0.055 + seed * 0.13),
					GOLD.lerp(EMBER, 0.55 * seed + 0.45 * u), 1.0 - smoothstep(0.5, 1.0, u))


func _heal(fx: Effect, t: float) -> void:
	var spread := 1.0 - pow(1.0 - minf(t * 1.55, 1.0), 2.0)
	var fade := smoothstep(0.0, 0.12, t) * (1.0 - smoothstep(0.53, 1.0, t))
	var r := fx.radius * spread
	_wave(fx, r, r * 0.4, 0.32 * fade, MINT, 0.36 * fade)
	_wave(fx, r, 0.14, 0.33 * fade, Color(0.65, 1.0, 0.73), 0.76 * fade)
	_wave(fx, r * spread * 0.94, 0.11, 0.09, MINT, 0.5 * fade)
	# На гребне загораются короткие лучи, затем растворяются вместе с кругом.
	if spread > 0.4:
		var shine := fade * smoothstep(0.4, 0.86, spread)
		for i in 8:
			var dir := _dir(i * TAU / 8.0 + 0.38 * t)
			var p := _surface(fx.at + dir * r) + Vector3.UP * 0.33 * fade
			if _visible_at(p):
				_spark(p, dir * 0.27 * shine, 0.065 * shine, Color(0.85, 1.0, 0.61), shine)
	# Искры поднимаются по мере прохождения волны, от центра к краю.
	for i in 24:
		var dist := sqrt((i + 0.5) / 24.0) * 0.95
		var start := (1.0 - sqrt(1.0 - dist)) / 1.55
		var u := (t - start) / 0.5
		if u <= 0.0 or u >= 1.0:
			continue
		var p := _surface(fx.at + _dir(fx.angle + i * 2.4) * fx.radius * dist)
		if not _visible_at(p):
			continue
		p += Vector3.UP * u * (1.6 + 0.8 * sin(i * 4.1)) + _dir(i + u * PI) * 0.16
		var glow := sin(PI * u)
		var color := MINT.lerp(Color(0.98, 1.0, 0.63), glow)
		_spark(p, Vector3.UP * 0.28 * glow, 0.07 * glow, color, glow)
		_spark(p, _dir(i) * 0.14 * glow, 0.045 * glow, color, glow)


func _hit(fx: Effect, t: float) -> void:
	var ice := fx.kind == "ice"
	var spread := 1.0 - (1.0 - t) * (1.0 - t)
	var fade := 1.0 - smoothstep(0.23, 1.0, t)
	for i in 6:
		var dir := _dir(fx.angle + TAU * i / 6.0)
		var axis := dir + Vector3.UP * (0.35 + 0.44 * (i % 3))
		var p := fx.at + Vector3.UP * 0.65 + axis * (0.18 + 0.52 * spread)
		var color := FROST.lerp(Color(0.76, 0.97, 1.0), 0.28 * (i % 3))
		if not ice:
			p.y += t * 0.45
			axis = axis.lerp(Vector3.UP, spread)
			color = GOLD.lerp(EMBER, 0.25 + 0.75 * t)
		_spark(p, axis * (0.24 if ice else 0.16) * fade, 0.075 * fade, color, 0.86 * fade)


## Нити вспыхивают вокруг бойца на его высоте, в том числе на гребне стены.
func _burn_silk(fx: Effect, t: float) -> void:
	var fade := 1.0 - smoothstep(0.28, 1.0, t)
	for i in SILK_SPARKS:
		var dir := _dir(fx.angle + TAU * i / SILK_SPARKS)
		var lift := float((i * 7) % 11) * 0.13
		var p := fx.at + dir * (fx.radius + 0.64 * t) + Vector3.UP * (0.17 + lift + t * (1.4 + lift))
		var axis := (Vector3.UP + dir * 0.32) * (0.12 + 0.13 * (i % 2)) * fade
		var color := GOLD.lerp(EMBER, minf(1.0, t + 0.3 * (i % 3)))
		_spark(p, axis, 0.085 * fade, color, fade)
