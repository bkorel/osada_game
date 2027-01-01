extends RefCounted
## Следы завершённых глав. У жителя, обоза и решения разные сроки жизни.

const CartView := preload("res://scripts/view/cart_view.gd")
const WOOD := Color("#78452c")
const OAK := Color("#b9773c")
const IRON := Color("#354053")
const GOLD := Color("#ffc264")
const COPPER := Color("#b5672e")
const LINEN := Color("#ffedc8")
const WAX := Color("#b62422")
const BLUE := Color("#315490")

var _routes := [0, 0, 0, 0]
var _sites := [[], [], [], []]
var _forge: GameState.Struct
var _forge_at := Vector3.INF


## По одной непрозрачной поверхности на основание. Вся резьба попадает
## под тот же туман, что и камень здания, и не требует собственных огней.
class Carving extends MeshInstance3D:
	var parts := SurfaceTool.new()

	func _init() -> void:
		parts.begin(Mesh.PRIMITIVE_TRIANGLES)
		parts.set_material(Models.material_for(null))

	func board(p: Vector3, size: Vector3, color: Color, axes := Basis.IDENTITY) -> void:
		CartView._box(parts, p, size, color.srgb_to_linear(), axes)

	func band(p: Vector3, bottom: float, top: float, height: float, color: Color, axes := Basis.IDENTITY) -> void:
		var ring := CylinderMesh.new()
		ring.radial_segments = 12
		ring.rings = 0
		ring.bottom_radius = bottom
		ring.top_radius = top
		ring.height = height
		CartView._stamp(parts, ring, Transform3D(axes, p), color.srgb_to_linear())

	func finish() -> void:
		parts.index()
		mesh = parts.commit()
		parts = null


## У каждой опоры своя высота и свой обзор. Дальние фонари не зажигаются
## в тумане вместе с ближними, даже если игрок уже знает исход главы.
class Site extends Carving:
	var cells := PackedInt32Array()
	var half: Vector2
	var light: OmniLight3D
	var flames: Array[CPUParticles3D] = []

	func _init(at: Vector2, extent: Vector2) -> void:
		super()
		half = extent
		_set_at(at)

	func _set_at(at: Vector2) -> void:
		position = Vector3(at.x, 0, at.y)
		cells.clear()
		var lo := WorldMap.cell_of(at.x - half.x, at.y - half.y)
		var hi := WorldMap.cell_of(at.x + half.x, at.y + half.y)
		for row in range(lo / Defs.GRID, hi / Defs.GRID + 1):
			for col in range(lo % Defs.GRID, hi % Defs.GRID + 1):
				cells.append(row * Defs.GRID + col)

	# Расположение выбираем один раз по исходной сетке высот. У позднего
	# гостя и при загрузке воронки уже вырыты, в том числе земляные валы.
	func _original(map: WorldMap, x: float, z: float) -> float:
		var ix := floorf(x)
		var iz := floorf(z)
		var a := lerpf(map._raw_height(ix, iz), map._raw_height(ix + 1, iz), x - ix)
		var b := lerpf(map._raw_height(ix, iz + 1), map._raw_height(ix + 1, iz + 1), x - ix)
		return lerpf(a, b, z - iz)

	func choose(map: WorldMap, center: Vector2, offsets: Array) -> void:
		var preferred := Vector2(position.x, position.z)
		var occupied := map.cells.duplicate()
		for node: Dictionary in map.nodes:
			var p: Vector3 = node.pos
			occupied[WorldMap.cell_of(p.x, p.z)] = 1
		offsets.push_front(preferred - center)
		for offset: Vector2 in offsets:
			_set_at(center + offset)
			var clear := true
			for cell in cells:
				if occupied[cell] != WorldMap.OPEN:
					clear = false
					break
			if not clear:
				continue
			var x := position.x
			var z := position.z
			var y := _original(map, x, z)
			var west := _original(map, x - half.x, z)
			var east := _original(map, x + half.x, z)
			var north := _original(map, x, z - half.y)
			var south := _original(map, x, z + half.y)
			if _slope(y, west, east, north, south) != Vector3.ZERO:
				return
		_set_at(preferred)

	func _slope(y: float, west: float, east: float, north: float, south: float) -> Vector3:
		var normal := Vector3((west - east) / (2 * half.x), 1, (north - south) / (2 * half.y))
		if normal.length_squared() > 1.25 or absf(west + east - 2 * y) > 0.42 or absf(north + south - 2 * y) > 0.42:
			return Vector3.ZERO
		return normal

	func place(st: GameState, fog: FogView) -> bool:
		for cell in cells:
			if not fog.seen_cell(cell) or not st.hero_can_enter(cell) or st.node_blocks(cell):
				return false
		var x := position.x
		var z := position.z
		var y := st.ground(x, z)
		var west := st.ground(x - half.x, z)
		var east := st.ground(x + half.x, z)
		var north := st.ground(x, z - half.y)
		var south := st.ground(x, z + half.y)
		# На покатом месте кладём предмет по склону. Над краем свежей
		# воронки он не должен висеть мостом до следующей засыпки.
		var slope := _slope(y, west, east, north, south)
		if slope == Vector3.ZERO:
			return false
		# Широкий настил может потерять опору только под одной ногой.
		if not st.craters.is_empty():
			for i in 4:
				var dx := half.x if i % 2 else -half.x
				var dz := half.y if i < 2 else -half.y
				var gap := y - slope.x * dx - slope.z * dz - st.ground(x + dx, z + dz)
				if gap > 0.14 and st.map.crater_depth(x + dx, z + dz) > 0.08:
					return false
		var base := minf(y, minf(west + east, north + south) * 0.5) - 0.025
		var pose := Transform3D(Basis(Quaternion(Vector3.UP, slope.normalized())), Vector3(x, base, z))
		if transform != pose:
			transform = pose
		if light != null:
			light.light_energy = 1.55 * UnitView.night
		return true

	func glow(y: float, reach: float) -> void:
		light = OmniLight3D.new()
		light.position.y = y
		light.light_color = Color("#ffac52")
		light.omni_range = reach
		light.shadow_enabled = false
		add_child(light)


func sync(parent: Node3D, st: GameState, fog: FogView) -> void:
	# При подключении решение может прийти сразу в снимке, без события.
	# Положительный номер — только начало пути, его следа ещё нет.
	var moved := false
	for chapter in _routes.size():
		var route: int = st.chronicle.routes[chapter]
		var changed: bool = moved or _routes[chapter] != route
		# Как в Chronicle.entry, второй исход меняет место следующей находки.
		# Полный снимок может заменить и предыдущую главу, и текущую разом.
		moved = (_routes[chapter] == -2) != (route == -2)
		# Герои могут перенести площадку уже после того, как сорвали печати.
		if chapter == 1 and route == -1:
			if _forge == null:
				for s: GameState.Struct in st.structs:
					if s.kind == "forge":
						_forge = s
						break
			if _forge != null and _forge_at != _forge.pos:
				_forge_at = _forge.pos
				changed = true
		if changed:
			for old: Site in _sites[chapter]:
				old.hide()
				old.queue_free()
			_routes[chapter] = route
			_sites[chapter] = _build(st.map, chapter, route)
			for site: Site in _sites[chapter]:
				site.finish()
				parent.add_child(site)
		for site: Site in _sites[chapter]:
			site.visible = site.place(st, fog)
			for flame in site.flames:
				flame.emitting = site.visible


func _build(map: WorldMap, chapter: int, route: int) -> Array:
	if route != -1 and route != -2:
		return []
	var sites := []
	var other_start: bool = chapter > 0 and _routes[chapter - 1] == -2
	var first := route == -1
	# Улики остаются у исходного ориентира, даже если дозорную вышку
	# в итоге поставили на другом месте. Сами дороги и пашни свободны.
	match chapter:
		0:
			sites = _beds() if first else [_beacon()]
			var at: Vector2 = WorldMap.OUTPOSTS[0] + Vector2(3.8, 0)
			var site := _hiding_place(at) if first else _rafters(at)
			site.choose(map, WorldMap.OUTPOSTS[0], [Vector2(5.4, 0), Vector2(5.4, -2), Vector2(5.4, 2), Vector2(-5.8, 0), Vector2(-5.4, -2)])
			sites.append(site)
		1:
			sites = _seals() if first else _abandoned_cart()
			var at: Vector2 = WorldMap.OUTPOSTS[1] + Vector2(2.4, -5.0) if other_start else WorldMap.OUTPOSTS[2] + Vector2(-2.4, -4.2)
			var site := _writ(at) if first else _detour(at)
			var side := 1.0 if other_start else -1.0
			site.choose(map, WorldMap.OUTPOSTS[1 if other_start else 2], [
				Vector2(1.7 * side, -5.7), Vector2(side, -5.8), Vector2(2.8 * side, -5.2),
				Vector2(2 * side, -4.5), Vector2(1.4 * side, -5.1), Vector2(0, -5.9)])
			sites.append(site)
		2:
			sites = [_names()] if first else [_bell()]
			var at: Vector2 = WorldMap.OUTPOSTS[3] + Vector2(0, 3.6) if other_start else _field_edge(1)
			var site := _wreath(at) if first else _bell_mould(at)
			if other_start:
				site.choose(map, WorldMap.OUTPOSTS[3], [Vector2(1.5, 3.2), Vector2(-1.5, 3.2), Vector2(0, -3.8)])
			sites.append(site)
		3:
			sites = _crossing() if first else [_standard()]
			var x: float = WorldMap.BRIDGE_X[0]
			var at := _field_edge(0) if other_start else Vector2(x + 4.6, WorldMap.river_z(x) + 10.55)
			var site := _boat(at) if first else _sentries(at)
			if not other_start:
				site.choose(map, Vector2(x, WorldMap.river_z(x) + 8.0), [
					Vector2(4.6, 3.8), Vector2(4.3, 4.1), Vector2(-4.6, 2.55),
					Vector2(-4.6, 3.8), Vector2(-4.3, 4.1), Vector2(4.5, 1.5),
					Vector2(-4.5, 1.4), Vector2(4.25, 1.0), Vector2(-4.25, 1.0), Vector2(4, 0.5)])
			sites.append(site)
	return sites


func _field_edge(side: int) -> Vector2:
	# Левый конец западной ограды уже занят дощечками с именами.
	return Defs.FARM_CENTERS[side] + Vector2(1.95, Defs.FARM_HALF.y + 1.32)


## Пустой лаз под настилом. Лада оставила красный платок на крышке,
## рядом с люком — детская лошадка на полозьях.
func _hiding_place(at: Vector2) -> Site:
	var deck := Site.new(at, Vector2(1.63, 1.05))
	for side: float in [-1.0, 1.0]:
		for end: float in [-1.0, 1.0]:
			deck.board(Vector3(side * 1.42, 0.33, end * 0.84), Vector3(0.25, 0.96, 0.25), WOOD)
		deck.board(Vector3(0, 0.62, side * 0.84), Vector3(3.22, 0.26, 0.20), WOOD)
	for i in 5:
		deck.board(Vector3(-0.97, 0.81, (i - 2) * 0.40), Vector3(1.30, 0.14, 0.37), OAK)
		deck.board(Vector3(1.43, 0.81, (i - 2) * 0.40), Vector3(0.38, 0.14, 0.37), OAK)
	var lid := Transform3D(Basis(Vector3.RIGHT, -0.34), Vector3(0.46, 1.60, -0.77))
	for i in 4:
		deck.board(lid * Vector3((i - 1.5) * 0.39, 0, 0), Vector3(0.36, 1.68, 0.15), OAK, lid.basis)
	for side: float in [-1.0, 1.0]:
		deck.board(lid * Vector3(0, side * 0.61, 0.09), Vector3(1.57, 0.13, 0.07), IRON, lid.basis)
	deck.board(lid * Vector3(-0.29, 0.30, 0.14), Vector3(0.49, 1.13, 0.07), WAX, lid.basis)
	deck.board(lid * Vector3(-0.29, -0.08, 0.18), Vector3(0.50, 0.09, 0.04), LINEN, lid.basis)
	for side: float in [-1.0, 1.0]:
		deck.board(Vector3(-0.96, 0.94, side * 0.19), Vector3(1.23, 0.12, 0.13), WAX)
		deck.board(Vector3(-0.96 + side * 0.34, 1.16, 0), Vector3(0.14, 0.50, 0.35), LINEN)
	deck.board(Vector3(-0.96, 1.40, 0), Vector3(1.0, 0.32, 0.45), LINEN)
	deck.board(Vector3(-1.05, 1.54, 0), Vector3(0.42, 0.15, 0.52), BLUE)
	deck.board(Vector3(-1.51, 1.40, 0), Vector3(0.14, 0.51, 0.21), WOOD, Basis(Vector3.BACK, -0.35))
	deck.board(Vector3(-0.64, 1.75, 0), Vector3(0.29, 0.62, 0.38), LINEN)
	deck.board(Vector3(-0.76, 1.93, 0), Vector3(0.16, 0.61, 0.25), WOOD)
	deck.board(Vector3(-0.50, 2.01, 0), Vector3(0.60, 0.28, 0.35), LINEN, Basis(Vector3.BACK, -0.28))
	deck.board(Vector3(-0.54, 2.04, 0), Vector3(0.09, 0.09, 0.40), IRON)
	deck.board(Vector3(-0.34, 1.96, 0), Vector3(0.07, 0.32, 0.39), WAX, Basis(Vector3.BACK, -0.28))
	return deck


## Хуторяне ушли. От разобранной крыши остались край черепицы,
## стропила и перетянутая верёвками вязанка досок.
func _rafters(at: Vector2) -> Site:
	var roof := Site.new(at, Vector2(1.64, 1.07))
	for side: float in [-1.0, 1.0]:
		var beam := Transform3D(Basis(Vector3.BACK, -side * 0.86), Vector3(side * 0.72, 0.80, -0.46))
		roof.board(beam.origin, Vector3(2.40, 0.23, 0.82), WOOD, beam.basis)
		for i in (5 if side < 0 else 2):
			for j in 3:
				var tile := beam * Vector3(side * (i * 0.43 - 0.85), 0.18, (j - 1) * 0.36)
				roof.board(tile, Vector3(0.49, 0.14, 0.34), Color("#d05332") if (i + j) % 2 else WAX, beam.basis)
		roof.board(Vector3(side * 0.88, 0.33, 0.56), Vector3(0.14, 0.90, 0.95), LINEN)
	roof.board(Vector3(0, 0.69, -0.46), Vector3(2.0, 0.15, 0.86), OAK)
	for i in 4:
		for j in 3:
			roof.board(Vector3(0.08 * (i % 2), 0.09 + i * 0.19, 0.26 + j * 0.30), Vector3(3.0, 0.16, 0.28), OAK if (i + j) % 2 else WOOD)
	return roof


## Подложный приказ прибит к щиту двумя обрывками. На каждом осталась
## половина расколотой печати с золотым клеймом.
func _writ(at: Vector2) -> Site:
	var sign := Site.new(at, Vector2(1.36, 0.89))
	for side: float in [-1.0, 1.0]:
		sign.board(Vector3(side, 1.18, -0.18), Vector3(0.23, 2.68, 0.28), WOOD)
		var scrap := Transform3D(Basis(Vector3.RIGHT, -0.37) * Basis(Vector3.BACK, -side * 0.11), Vector3(side * 0.60, 1.61, 0.08))
		sign.board(scrap * Vector3(0, 0, -0.17), Vector3(1.23, 2.0, 0.22), OAK, scrap.basis)
		sign.board(scrap.origin, Vector3(1.01, 1.80, 0.16), LINEN, scrap.basis)
		for j in 3:
			sign.board(scrap * Vector3(0, 0.60 - 0.20 * j, 0.09), Vector3(0.78 - 0.11 * j, 0.08, 0.04), WOOD, scrap.basis)
		for j in range(-3, 4):
			var w := 0.55 - j * j * 0.034
			sign.board(scrap * Vector3(side * (w * 0.5 - 0.54), -0.40 + j * 0.15, 0.15), Vector3(w, 0.16, 0.14), WAX, scrap.basis)
		sign.board(scrap * Vector3(-side * 0.37, -0.39, 0.23), Vector3(0.24, 0.36, 0.04), GOLD, scrap.basis)
	return sign


## Ложный след обоза. Над колесом свежее указание на запад,
## прежняя стрелка сбита с гвоздя.
func _detour(at: Vector2) -> Site:
	var post := Site.new(at, Vector2(1.53, 0.95))
	post.board(Vector3(0, 1.37, 0), Vector3(0.30, 3.03, 0.30), WOOD)
	for side: float in [-1.0, 1.0]:
		var arrow := Transform3D(Basis(Vector3.BACK, -0.86 if side > 0 else 0.08), Vector3(0, 1.44 if side > 0 else 2.37, 0.23))
		var color := OAK if side > 0 else GOLD
		post.board(arrow.origin, Vector3(2.10, 0.40, 0.16), color, arrow.basis)
		for end: float in [-1.0, 1.0]:
			post.board(arrow * Vector3(side * 1.09, end * 0.23, 0), Vector3(0.78, 0.26, 0.19), color, arrow.basis * Basis(Vector3.BACK, -side * end * 0.75))
		post.band(arrow * Vector3(0, 0, 0.11), 0.17, 0.17, 0.09, WAX, Basis(Vector3.RIGHT, PI / 2))
	var axle := Basis(Vector3.UP, -1.38).scaled(Vector3.ONE * 1.90)
	CartView._stamp(post.parts, CartView._make_wheel(), Transform3D(axle, Vector3(-0.56, 0.65, 0.56)), Color.WHITE)
	return post


## Семьи связали венок из полевых цветов. Красные ленты перекликаются
## с завязками на дощечках, оставленных на западном поле.
func _wreath(at: Vector2) -> Site:
	var wreath := Site.new(at, Vector2(1.25, 0.93))
	var hoop := Transform3D(Basis(Vector3.RIGHT, -0.53), Vector3(0, 1.42, 0))
	for side: float in [-1.0, 1.0]:
		wreath.board(hoop * Vector3(side * 0.61, -0.49, 0), Vector3(0.15, 2.62, 0.18), WOOD, hoop.basis)
		wreath.board(Vector3(side * 0.61, 0.59, -0.44), Vector3(0.15, 1.67, 0.18), WOOD, Basis(Vector3.RIGHT, 0.53))
		var sash := hoop.basis * Basis(Vector3.BACK, side * 0.36)
		wreath.board(hoop * Vector3(side * 0.24, -1.20, 0.19), Vector3(0.27, 0.80, 0.08), WAX, sash)
	for i in 18:
		var piece := hoop.rotated_local(Vector3.BACK, i * TAU / 18)
		var leaf := piece.basis * Basis(Vector3.BACK, 0.27)
		wreath.board(piece * Vector3(0, 0.87, 0.04), Vector3(0.54, 0.39, 0.29), Color("#477142") if i % 2 else Color("#6a943d"), leaf)
		if i % 3 == 1:
			continue
		for petal in 5:
			var offset := Vector3(0.12, 0, 0).rotated(Vector3.BACK, petal * TAU / 5)
			wreath.band(piece * (offset + Vector3(0, 0.87, 0.21)), 0.10, 0.12, 0.11, WAX if i % 2 else LINEN, piece.basis * Basis(Vector3.RIGHT, PI / 2))
		wreath.band(piece * Vector3(0, 0.87, 0.26), 0.11, 0.075, 0.12, GOLD, piece.basis * Basis(Vector3.RIGHT, PI / 2))
	return wreath


## Звонарь забрал отливку. В земле осталась глиняная форма,
## на ней бронзовый обод и разомкнутые скобы кузнецов.
func _bell_mould(at: Vector2) -> Site:
	var mould := Site.new(at, Vector2(1.53, 1.07))
	mould.band(Vector3(0, 0.22, 0), 1.05, 0.86, 0.60, COPPER)
	mould.band(Vector3(0, 0.49, 0), 1.00, 1.00, 0.16, GOLD)
	mould.band(Vector3(0, 0.81, 0), 0.97, 0.62, 0.55, COPPER)
	mould.band(Vector3(0, 1.48, 0), 0.62, 0.54, 0.80, COPPER)
	mould.band(Vector3(0, 1.88, 0), 0.56, 0.56, 0.15, GOLD)
	mould.band(Vector3(0, 1.96, 0), 0.40, 0.40, 0.03, IRON)
	for side: float in [-1.0, 1.0]:
		var brace := Transform3D(Basis(Vector3.BACK, -side * 0.23), Vector3(side * 1.10, 0.87, 0))
		mould.board(brace.origin, Vector3(0.18, 1.97, 0.25), IRON, brace.basis)
		mould.board(brace * Vector3(-side * 0.23, 0.89, 0), Vector3(0.59, 0.19, 0.25), IRON, brace.basis)
	for i in 12:
		var strip := Transform3D(Basis(Vector3.UP, i * TAU / 12), Vector3.UP * 1.35)
		mould.board(strip * Vector3(0, 0, 0.59), Vector3(0.12, 0.24, 0.06), GOLD, strip.basis)
	return mould


## Лодка на козлах у сборного места. Светлый планширь сужается
## к обоим концам, а поперёк лавок положены два весла.
func _boat(at: Vector2) -> Site:
	var boat := Site.new(at, Vector2(1.91, 1.13))
	for side: float in [-1.0, 1.0]:
		boat.board(Vector3(side * 0.72, 0.16, 0), Vector3(0.24, 0.54, 1.86), WOOD)
		boat.board(Vector3(side * 0.64, 0.79, 0), Vector3(0.38, 0.11, 1.29), OAK)
	boat.board(Vector3(0, 0.48, 0), Vector3(2.76, 0.18, 1.23), WOOD)
	for i in range(-2, 3):
		for side: float in [-1.0, 1.0]:
			var hull := Transform3D(Basis(Vector3.UP, side * 0.29 * i), Vector3(0.69 * i, 0.75 + 0.066 * i * i, side * (0.72 - 0.11 * i * i)))
			boat.board(hull.origin, Vector3(0.86, 0.66, 0.15), Color("#288387"), hull.basis)
			boat.board(hull * Vector3(0, 0.34, 0), Vector3(0.89, 0.10, 0.19), LINEN, hull.basis)
	for side: float in [-1.0, 1.0]:
		boat.board(Vector3(side * 1.75, 1.06, 0), Vector3(0.19, 0.84, 0.23), WOOD)
		var oar := Transform3D(Basis(Vector3.UP, 0.53 * side), Vector3(0, 1.33 + 0.07 * side, 0))
		boat.board(oar.origin, Vector3(2.85, 0.12, 0.12), GOLD, oar.basis)
		boat.board(oar * Vector3(-1.58, 0, 0), Vector3(0.69, 0.18, 0.34), OAK, oar.basis)
	return boat


## Семьи стражей идут к Камню. Знакомый герб с ключом на двух
## скрещённых копьях повторяет щит у знамени в цитадели.
func _sentries(at: Vector2) -> Site:
	var rack := Site.new(at, Vector2(1.37, 1.19))
	for side: float in [-1.0, 1.0]:
		var spear := Transform3D(Basis(Vector3.BACK, -side * 0.52), Vector3(0, 1.48, side * 0.10))
		rack.board(spear.origin, Vector3(0.17, 3.95, 0.17), WOOD, spear.basis)
		rack.band(spear * Vector3(0, 1.89, 0), 0.15, 0.15, 0.20, GOLD, spear.basis)
		rack.band(spear * Vector3(0, 2.22, 0), 0.21, 0, 0.49, Color("#d0e1ea"), spear.basis)
		rack.board(Vector3(side * 0.90, 0.15, 0), Vector3(0.51, 0.45, 0.76), IRON)
		rack.board(Vector3(side * 0.66, 0.88, 0.18), Vector3(0.30, 1.24, 0.10), BLUE)
	var face := Basis(Vector3.RIGHT, 1.14).scaled(Vector3.ONE * 1.45)
	_guard(rack, Transform3D(face, Vector3(0, 1.58, 0.69)))
	return rack


## Восточная сторона донжона, напротив огорода. Одна длинная постель
## с красным одеялом и шесть детских. Между рядами оставлен проход.
func _beds() -> Array:
	var beds := []
	var quilts := [Color("#b44835"), Color("#318883"), BLUE, Color("#dc913b")]
	for i in 7:
		var at := Vector2(5.28 + i * 1.14, -8.35) if i < 4 else Vector2(5.85 + (i - 4) * 1.14, -5.65)
		var length := 1.94 if i == 0 else 1.58
		var quilt: Color = quilts[i if i < 4 else 7 - i]
		var bed := Site.new(at, Vector2(0.48, length * 0.5))
		for end: float in [-1.0, 1.0]:
			bed.board(Vector3(0, 0.24, end * (length * 0.5 - 0.06)), Vector3(0.92, 0.56, 0.12), WOOD)
		bed.board(Vector3(0, 0.27, 0), Vector3(0.91, 0.15, length), OAK)
		bed.board(Vector3(0, 0.41, 0), Vector3(0.86, 0.18, length - 0.2), LINEN)
		bed.board(Vector3(0, 0.50, 0.20), Vector3(0.90, 0.15, length - 0.62), quilt)
		bed.board(Vector3(0, 0.58, 0.5 - length * 0.5), Vector3(0.90, 0.025, 0.09), GOLD)
		var roll := Basis(Vector3.BACK, PI / 2).scaled(Vector3(1, 0.66, 1))
		bed.band(Vector3(0, 0.55, 0.29 - length * 0.5), 0.18, 0.18, 0.66, LINEN, roll)
		beds.append(bed)
	return beds


func _beacon() -> Site:
	var fire := Site.new(WorldMap.OUTPOSTS[1] + Vector2(2.6, 3.2), Vector2(0.96, 0.96))
	fire.band(Vector3(0, 0.10, 0), 0.96, 0.88, 0.46, Color("#6e6460"))
	fire.band(Vector3(0, 0.44, 0), 0.78, 0.72, 0.24, Color("#ad9880"))
	var bowl := Models.make("brazier")
	bowl.scale = Vector3.ONE * 1.58
	bowl.position.y = 0.55
	fire.add_child(bowl)
	for flame: CPUParticles3D in UnitView.make_flames():
		flame.local_coords = true
		flame.position.y = 2.35
		flame.scale = Vector3(2.25, 2.1, 2.25)
		fire.add_child(flame)
		fire.flames.append(flame)
	fire.glow(2.74, 6.0)
	return fire


## На ящиках у кузницы лежат разорванные перевязи. Половинки сургуча
## разошлись вместе с лентой, золотой оттиск тоже расколот.
func _seals() -> Array:
	var boxes := []
	if _forge == null:
		return boxes
	var edge := Vector2(_forge_at.x - 3.92, _forge_at.z - 0.05)
	for side: float in [-1.0, 1.0]:
		var box := Site.new(edge + Vector2(0, side * 0.76), Vector2(0.82, 0.82))
		var crate := Models.make("crate")
		crate.scale = Vector3.ONE * 1.65
		box.add_child(crate)
		for hand: float in [-1.0, 1.0]:
			var turn := Basis(Vector3.UP, side * hand * 0.26)
			var cut := Vector3(hand * 0.10, 1.32, hand * side * 0.09)
			box.board(cut + turn.x * hand * 0.29, Vector3(0.61, 0.05, 0.48), LINEN, turn)
			box.board(cut + turn.x * hand * 0.29, Vector3(0.61, 0.06, 0.17), WAX, turn)
			for j in 3:
				var shard := cut + turn.x * (hand * (0.05 + 0.10 * j))
				box.board(shard + Vector3.UP * 0.08, Vector3(0.105, 0.12, 0.66 - 0.07 * j * j), WAX, turn)
			box.board(cut + turn.x * hand * 0.10 + Vector3.UP * 0.15, Vector3(0.19, 0.035, 0.20), GOLD, turn)
		boxes.append(box)
	return boxes


## Съезд с западной дороги к старому карьеру. Ось легла на землю,
## колесо рядом плашмя, под откинутыми досками второго дна видна опись.
func _abandoned_cart() -> Array:
	var at := Vector2(-46.95, 10.8)
	var cart := Site.new(at, Vector2(1.00, 1.82))
	var tilt := Basis(Vector3.BACK, -0.25).scaled(Vector3.ONE * 1.2)
	var axle := Transform3D(tilt, Vector3.UP * 0.27)
	var wheel := CartView._make_wheel()
	CartView._stamp(cart.parts, CartView._make_body(), axle, Color.WHITE)
	CartView._stamp(cart.parts, wheel, axle.translated_local(Vector3.LEFT * CartView.TRACK_HALF), Color.WHITE)
	var lid := tilt * Basis(Vector3.RIGHT, 0.96)
	for side: float in [-1.0, 1.0]:
		cart.board(axle * Vector3(side * 0.235, 0.61, -0.37), Vector3(0.54, 0.075, 1.04), OAK, lid)
	cart.board(axle * Vector3(0, 0.26, 0.17), Vector3(0.78, 0.08, 0.91), LINEN, tilt)
	for i in 4:
		cart.board(axle * Vector3(-0.03, 0.30, i * 0.10), Vector3(0.49 - 0.05 * (i % 2), 0.02, 0.045), WOOD, tilt)
	cart.band(axle * Vector3(0.18, 0.31, 0.42), 0.12, 0.12, 0.04, WAX, tilt)
	var rim := Site.new(at + Vector2(0.75, 1.40), Vector2(0.54, 0.54))
	var flat := Basis(Vector3.BACK, PI / 2).scaled(Vector3.ONE * 1.2)
	CartView._stamp(rim.parts, wheel, Transform3D(flat, Vector3.UP * 0.105), Color.WHITE)
	return [cart, rim]


## У края пашни, за оградой. Светлые лицевые стороны обращены чуть
## вверх, поэтому с высоты видны и резьба, и красные завязки.
func _names() -> Site:
	var at: Vector2 = Defs.FARM_CENTERS[0] + Vector2(-2.32, Defs.FARM_HALF.y + 0.55)
	var rack := Site.new(at, Vector2(1.60, 0.55))
	_tablets(rack)
	return rack


static func _tablets(rack: Carving) -> void:
	for side: float in [-1.0, 1.0]:
		rack.board(Vector3(side * 1.35, 0.82, -0.22), Vector3(0.18, 1.92, 0.22), WOOD)
	rack.board(Vector3(0, 1.61, -0.14), Vector3(3.16, 0.20, 0.23), OAK)
	rack.board(Vector3(0, 0.53, 0), Vector3(2.86, 0.16, 0.34), WOOD)
	for i in 3:
		var x := (i - 1) * 0.82
		var face := Transform3D(Basis(Vector3.RIGHT, -0.36), Vector3(x, 0.98, 0.10))
		rack.board(face.origin, Vector3(0.70, 1.10, 0.12), WOOD, face.basis)
		rack.board(face * Vector3(0, 0, 0.065), Vector3(0.60, 1.0, 0.045), GOLD, face.basis)
		rack.board(Vector3(x, 1.52, 0), Vector3(0.15, 0.46, 0.16), WAX)
		rack.band(face * Vector3(0, 0.33, 0.10), 0.058, 0.058, 0.06, IRON, face.basis * Basis(Vector3.RIGHT, PI / 2))
		for j in 3:
			var width := 0.43 - 0.075 * ((i + j) % 3)
			rack.board(face * Vector3(0, 0.1 - j * 0.18, 0.09), Vector3(width, 0.065, 0.02), WOOD, face.basis)


func _bell() -> Site:
	var bell := Site.new(Vector2(-7.16, -3.78), Vector2(1.52, 0.91))
	_belfry(bell)
	return bell


static func _belfry(bell: Carving) -> void:
	for side: float in [-1.0, 1.0]:
		var x := side * 1.16
		bell.board(Vector3(x, 0.10, 0), Vector3(0.48, 0.34, 1.72), IRON)
		bell.board(Vector3(x, 1.53, 0), Vector3(0.27, 2.96, 0.29), WOOD)
		bell.board(Vector3(x, 2.66, 0), Vector3(0.32, 0.23, 0.33), GOLD)
	bell.board(Vector3(0, 3.02, 0), Vector3(3.02, 0.28, 0.39), OAK)
	bell.band(Vector3(0, 2.78, 0), 0.14, 0.14, 0.42, IRON)
	bell.band(Vector3(0, 2.53, 0), 0.49, 0.25, 0.25, GOLD)
	bell.band(Vector3(0, 2.03, 0), 0.59, 0.49, 0.76, COPPER)
	bell.band(Vector3(0, 2.29, 0), 0.53, 0.53, 0.09, GOLD)
	bell.band(Vector3(0, 1.44, 0), 0.88, 0.59, 0.43, COPPER)
	bell.band(Vector3(0, 1.19, 0), 0.91, 0.88, 0.12, GOLD)
	bell.band(Vector3(0, 1.03, 0), 0.08, 0.08, 0.30, IRON)
	bell.band(Vector3(0, 0.82, 0), 0.17, 0.20, 0.20, GOLD)


## Две пары фонарей на берегах восточного моста. Столбы стоят за
## перилами на суше и остаются на своём месте даже при обрушении пролёта.
func _crossing() -> Array:
	var lamps := []
	var x: float = WorldMap.BRIDGE_X[1]
	var center := Vector2(x, WorldMap.river_z(x))
	var glass := CylinderMesh.new()
	glass.radial_segments = 8
	glass.rings = 0
	glass.top_radius = 0.32
	glass.bottom_radius = 0.28
	glass.height = 0.72
	var amber := StandardMaterial3D.new()
	amber.albedo_color = Color("#ffce71")
	amber.emission_enabled = true
	amber.emission = Color("#ff9d36")
	amber.emission_energy_multiplier = 1.8
	glass.material = amber
	for bank: float in [-1.0, 1.0]:
		for side: float in [-1.0, 1.0]:
			var lamp := Site.new(center + Vector2(side * 2.75, bank * 8.25), Vector2(0.53, 0.53))
			lamp.band(Vector3(0, 0.12, 0), 0.38, 0.29, 0.44, IRON)
			lamp.band(Vector3(0, 0.89, 0), 0.17, 0.13, 1.24, WOOD)
			lamp.band(Vector3(0, 1.47, 0), 0.22, 0.4, 0.22, COPPER)
			var pane := MeshInstance3D.new()
			pane.mesh = glass
			pane.position.y = 1.93
			lamp.add_child(pane)
			for i in 4:
				var bar := Vector3(0.31, 1.93, 0).rotated(Vector3.UP, PI / 4 + i * PI / 2)
				lamp.board(bar, Vector3(0.06, 0.75, 0.06), IRON)
			lamp.band(Vector3(0, 2.39, 0), 0.46, 0.11, 0.23, IRON)
			lamp.band(Vector3(0, 2.54, 0), 0.12, 0.07, 0.14, GOLD)
			lamp.glow(1.95, 4.6)
			lamps.append(lamp)
	return lamps


## Клятва у Камня. Перед полотнищем на наклонном щите — ключ стражи.
func _standard() -> Site:
	var post := Site.new(Vector2(3.68, 6.30), Vector2(1.02, 0.96))
	var flag := Models.make("banner_blue")
	flag.rotation.y = PI
	flag.scale = Vector3(1.43, 0.88, 1)
	post.add_child(flag)
	post.band(Vector3(0, 0.10, 0), 0.63, 0.53, 0.32, IRON)
	var shield := Transform3D(Basis(Vector3.RIGHT, 1.16), Vector3(0, 0.64, 0.43))
	_guard(post, shield)
	return post


static func _guard(post: Carving, shield: Transform3D) -> void:
	post.band(shield.origin, 0.68, 0.68, 0.12, GOLD, shield.basis)
	post.band(shield * Vector3(0, 0.07, 0), 0.60, 0.60, 0.07, BLUE, shield.basis)
	post.band(shield * Vector3(0, 0.12, -0.23), 0.20, 0.20, 0.05, GOLD, shield.basis)
	post.band(shield * Vector3(0, 0.15, -0.23), 0.09, 0.09, 0.03, BLUE, shield.basis)
	post.board(shield * Vector3(0, 0.13, 0.18), Vector3(0.12, 0.05, 0.52), GOLD, shield.basis)
	post.board(shield * Vector3(0.11, 0.13, 0.34), Vector3(0.24, 0.05, 0.12), GOLD, shield.basis)


## В цитадели виден каждый исход, даже если кузницу или лазарет ещё не
## построили. Вторая пара башенок за донжоном остаётся без колоколен.
static func building_chapter(s: GameState.Struct) -> int:
	match s.kind:
		"keep":
			return 0
		"cdoor", "forge":
			return 1
		"turret":
			return 2 if s.pos.z > 0 else -1
		"infirmary":
			return 2
		"sanctuary":
			return 3
	return -1


## Все размеры здесь местные, от основания модели. У домов фасад смотрит
## в -Z. Башенки и кольцо святилища стоят без разворота к югу.
static func decorate(kind: String, route: int) -> MeshInstance3D:
	var mark := Carving.new()
	mark.name = "Chronicle"
	var first := route == -1
	match kind:
		"keep":
			mark.rotation.y = PI
			_keep(mark, first)
		"cdoor", "forge":
			mark.rotation.y = PI
			if kind == "forge":
				# На навесе горна, в стороне от трёх вымпелов оружейников.
				mark.position = Vector3(1.72, 2.27, -0.35)
				mark.scale = Vector3.ONE * 0.65
			else:
				mark.position.y = 4.72
			_seal_or_wheel(mark, first)
		"turret", "infirmary":
			if kind == "turret":
				mark.position = Vector3(0, 4.93, 2.16)
				mark.scale = Vector3.ONE * 0.88
				for side: float in [-1.0, 1.0]:
					mark.board(Vector3(side, -0.55, -0.81), Vector3(0.23, 0.21, 2.04), WOOD, Basis(Vector3.RIGHT, -0.62))
				mark.board(Vector3(0, 0, -0.43), Vector3(3.25, 0.28, 2.84), OAK)
			else:
				mark.rotation.y = PI
				mark.position = Vector3(-0.28, 4.22, 1.05)
				mark.scale = Vector3.ONE * 0.63
				mark.board(Vector3.ZERO, Vector3(3.18, 0.32, 1.55), OAK)
			if first:
				_tablets(mark)
			else:
				_belfry(mark)
		"sanctuary":
			_crown(mark, first)
	mark.finish()
	return mark


## Над дверью — полог из семи полотнищ тех же цветов, что и постели.
## Если спасли хутор, под окнами донжона подняты два сигнальных огня.
static func _keep(mark: Carving, family: bool) -> void:
	for side: float in [-1.0, 1.0]:
		var edge := Vector3(2.65 * side, 6.28, 4.48)
		mark.board(edge, Vector3(0.23, 0.22, 2.25), WOOD)
		mark.board(edge - Vector3(0, 0.57, 0.24), Vector3(0.19, 0.20, 2.04), OAK, Basis(Vector3.RIGHT, -0.64))
		mark.band(edge + Vector3(0, 0, 1.08), 0.19, 0.19, 0.08, GOLD, Basis(Vector3.RIGHT, PI * 0.5))
		if not family:
			var pan := edge + Vector3(0, 0.24, 0.16)
			mark.band(pan, 0.42, 0.91, 0.56, IRON)
			mark.band(pan + Vector3.UP * 0.32, 0.94, 0.94, 0.13, COPPER)
			# Огненный знак отлит из меди. Решётка отличает его от фонарей.
			mark.band(pan + Vector3.UP * 0.62, 0.69, 0.46, 0.69, Color("#cb3d19"))
			for i in 8:
				var brace := Vector3(0, 0.60, 0.79).rotated(Vector3.UP, i * PI / 4)
				mark.band(pan + brace, 0.07, 0.05, 0.68, IRON)
			var rim := TorusMesh.new()
			rim.rings = 16
			rim.ring_segments = 5
			rim.inner_radius = 0.72
			rim.outer_radius = 0.87
			CartView._stamp(mark.parts, rim, Transform3D(Basis.IDENTITY, pan + Vector3.UP * 0.91), IRON.srgb_to_linear())
			mark.band(pan + Vector3(0.12, 1.19, -0.05), 0.55, 0.03, 1.75, Color("#f97719"), Basis(Vector3.BACK, -0.22))
			mark.band(pan + Vector3(-0.28, 1.08, 0.18), 0.36, 0.02, 1.06, GOLD, Basis(Vector3.BACK, 0.38))
			mark.band(pan + Vector3(0.05, 1.14, 0.33), 0.22, 0.02, 0.83, Color("#fff2a2"), Basis(Vector3.BACK, -0.14))
	if not family:
		return
	var cloth := [BLUE, Color("#318883"), GOLD, WAX, GOLD, Color("#318883"), BLUE]
	mark.board(Vector3(0, 6.35, 5.43), Vector3(6.78, 0.16, 0.14), WOOD)
	for i in cloth.size():
		var x := (i - 3) * 0.94
		var tilt := Basis(Vector3.RIGHT, 0.40)
		var panel := Vector3(x, 6.90, 4.46)
		mark.board(panel, Vector3(0.94, 0.12, 2.34), cloth[i], tilt)
		mark.board(panel + tilt * Vector3(0, 0.07, 0.91), Vector3(0.94, 0.02, 0.08), LINEN, tilt)
		mark.board(panel + tilt * Vector3(0, 0.07, 0.48), Vector3(0.28, 0.03, 0.28), LINEN, tilt * Basis(Vector3.UP, PI / 4))
		mark.board(Vector3(x, 6.22, 5.54), Vector3(0.90, 0.51, 0.10), cloth[i])
		mark.board(Vector3(x, 6.00, 5.54), Vector3(0.90, 0.10, 0.13), LINEN)


## У литейщика расколотый оттиск на оборванных лентах, у подменённого
## приказа — колесо телеги над развернутой грамотой.
static func _seal_or_wheel(mark: Carving, smith: bool) -> void:
	mark.board(Vector3(0, 0.92, 0), Vector3(0.24, 2.02, 0.26), WOOD)
	mark.board(Vector3(0, 1.34, 0), Vector3(3.04, 0.21, 0.26), GOLD)
	var face := Transform3D(Basis(Vector3.RIGHT, 1.02), Vector3(0, 1.67, 0.36))
	if smith:
		for side: float in [-1.0, 1.0]:
			var ribbon := Basis(Vector3.BACK, side * 0.22)
			mark.board(Vector3(side * 0.95, 1.04, 0.23), Vector3(0.68, 1.60, 0.11), WAX, ribbon)
			mark.board(Vector3(side * 1.10, 0.43, 0.24), Vector3(0.68, 0.12, 0.14), GOLD, ribbon)
		mark.band(face.origin, 1.07, 1.05, 0.26, WAX, face.basis)
		mark.band(face * Vector3(0, 0.14, 0), 0.88, 0.84, 0.07, GOLD, face.basis)
		mark.band(face * Vector3(0, 0.18, 0), 0.75, 0.75, 0.05, WAX, face.basis)
		for side: float in [-1.0, 1.0]:
			mark.board(face * Vector3(side * 0.32, 0.22, 0.22), Vector3(0.50, 0.06, 0.20), GOLD, face.basis)
			mark.board(face * Vector3(side * 0.44, 0.22, -0.05), Vector3(0.22, 0.06, 0.55), GOLD, face.basis)
		var crack := [Vector2(-0.08, -1.07), Vector2(0.14, -0.12), Vector2(-0.14, 0.07), Vector2(0.07, 1.05)]
		for i in 3:
			var segment: Vector2 = crack[i + 1] - crack[i]
			var mid: Vector2 = (crack[i] + crack[i + 1]) * 0.5
			var axes := face.basis * Basis(Vector3.UP, atan2(segment.x, segment.y))
			mark.board(face * Vector3(mid.x, 0.26, mid.y), Vector3(0.12, 0.04, segment.length() + 0.05), IRON, axes)
	else:
		mark.board(Vector3(0, 1.20, 0.11), Vector3(2.65, 1.58, 0.12), LINEN)
		for side: float in [-1.0, 1.0]:
			mark.band(Vector3(side * 1.29, 1.20, 0.17), 0.13, 0.13, 1.69, OAK)
		var axle := face.basis * Basis(Vector3.BACK, PI * 0.5)
		CartView._stamp(mark.parts, CartView._make_wheel(), Transform3D(axle.scaled(Vector3.ONE * 2.72), face.origin), Color.WHITE)


## Открытая переправа — янтарные фонари над колоннами. Клятва стражи —
## щиты с ключом и копья. Центр кольца открыт, Камень виден с любой стороны.
static func _crown(mark: Carving, crossing: bool) -> void:
	for i in 6:
		var turn := Basis(Vector3.UP, i * TAU / 6.0)
		var p := turn * Vector3(0, 4.46, 2.30)
		if crossing:
			mark.band(p + Vector3.UP * 0.10, 0.42, 0.34, 0.22, COPPER)
			mark.band(p + Vector3.UP * 0.63, 0.37, 0.43, 0.88, Color("#ffcf56"))
			for side: float in [-1.0, 1.0]:
				mark.board(p + turn * Vector3(side * 0.38, 0.63, 0), Vector3(0.08, 0.95, 0.08), IRON, turn)
			mark.band(p + Vector3.UP * 1.24, 0.58, 0.08, 0.38, Color("#208c84"))
			mark.band(p + Vector3.UP * 1.48, 0.11, 0.04, 0.17, GOLD)
		else:
			mark.band(p + Vector3.UP * 0.90, 0.09, 0.09, 1.96, WOOD)
			mark.band(p + Vector3.UP * 1.92, 0.21, 0.015, 0.58, GOLD)
			_guard(mark, Transform3D(turn * Basis(Vector3.RIGHT, 1.02), p + turn * Vector3(0, 0.65, 0.20)))
