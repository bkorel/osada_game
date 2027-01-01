class_name StructView
extends Node3D
## Одно строение на экране: стена из блоков, ворота из досок, башня с орудием,
## постройка во дворе, мост, святилище с камнем души.

# Круг подготовки лежит перед входом: модель кончается около 2 м, строй солдат — с 6 м.
# Кольцо подготовки лежит вокруг самого здания: участок 6×6 м, до его угла 4.25 м.
# До соседней стены от центра 5 м, поэтому наружный край не шире 4.75.
# У хижины до северной стены 3 м: круг сдвинут к фасаду, см. HUT_RING_SHIFT.
const TRAIN_RADIUS := 4.5
const TRAIN_WIDTH := 0.2
# Цоколь выступает во двор до линии около 3 м от центра хижины, наружный край круга — 4.7 м.
# Два метра к фасаду оставляют дугу на брусчатке и не доводят её до стены цитадели.
const HUT_RING_SHIFT := 2.0
const TRAIN_LIFT := 0.08
const TRAIN_COLOR := Color(0.35, 0.65, 1.0)
const TRAIN_TRACK := Color(0.13, 0.2, 0.34)
const TRAIN_WAIT := Color(0.55, 0.55, 0.55)
const TRAIN_WAIT_TRACK := Color(0.32, 0.32, 0.32)
const TRAIN_FONT := 56
const TRAIN_PIXEL := 0.012
const TRAIN_LABEL_Y := 1.55
const WALL_MARK_LIFT := 0.07
const _WALL_MARK_WIDTH := 0.08
# Кончик кристалла в сырой модели башни. Отдельного шпиля нет — узкая копия башни
# растёт из крыши, и маг стоит на этом кончике, а не внутри него.
const _SPIRE_TIP := 5.69
const _SPIRE_SY := 0.51
const _SPIRE_S := 0.34

const ChronicleView := preload("res://scripts/view/chronicle_view.gd")
const DepotView := preload("res://scripts/view/depot_view.gd")

var _depot: DepotView
var s: GameState.Struct
var st: GameState
var fx: Fx
var quiet := true                # пока true — меняем вид без обломков (первичная расстановка, туман)

var _kind_model := ""
static var _masonry: StandardMaterial3D
static var _scars: Array[StandardMaterial3D] = []
var _whole: MeshInstance3D
var _set := {}
var _pieces: Array = []
var _order := PackedInt32Array()
var _rubble: Node3D
var _static: Node3D
var _bridge_deck: MultiMeshInstance3D
var _marker: Node3D
var _hinges: Array = []
var _planks: Array = []
var _plank_home: Array = []
var _plank_order := PackedInt32Array()
var _open := 0.0
var _weapon: Node3D
var _weapon_kind := ""
var _turret: Node3D
var _arm: Node3D
var _arm_rest := Vector3.ZERO
var _bolt: Node3D
var _stone: Node3D
var _recoil := 0.0
var _aim_dir := Vector3.FORWARD
var _have_aim := false
var _soul: Node3D
var _soul_light: OmniLight3D
var _soul_mat: StandardMaterial3D
var _form := ""                  # plot — площадка, house — здание, ruins — руины
var _house := ""                 # модель дома: у улучшенной хижины это hut_big
var _decor_pending := false
var _chapter := -1
var _route := 0
var _chapter_mark: MeshInstance3D
var _alive := true
var _tier := 0
var _rng := RandomNumberGenerator.new()
var _burn_root: Node3D
var _burn_light: OmniLight3D
var _burn_phase := 0.0
var _pitch_root: Node3D
var _pitch_light: OmniLight3D
var _pitch_phase := 0.0
static var _ladder_mesh: ArrayMesh
var _ladder: MeshInstance3D
var _watch_bow: Node3D
var _watch_sign: Node3D
var _watch_stock: Node3D
var _watch_bolt: Node3D
var _watch_reload := 0.0
var _watch_strings: Array[MeshInstance3D] = []
var _spire: Node3D
var _gate_ready := false
var _ring: Node3D
var _ring_track: MeshInstance3D
var _ring_arc: MeshInstance3D
var _ring_label: Label3D
var _ring_track_mesh: ImmediateMesh
var _ring_arc_mesh: ImmediateMesh
var _ring_track_mat: StandardMaterial3D
var _ring_arc_mat: StandardMaterial3D
var _outer: Array[Node3D] = []
var _outer_up := false
var _wall_ghost: Node3D
var _preview_mat: StandardMaterial3D
var _wall_mark: MeshInstance3D
var _mark_craters := -1
static var _stair_meshes := {}
var _stair: MeshInstance3D
var _stair_key := -2
var _breech: MeshInstance3D


func setup(p_struct: GameState.Struct, p_state: GameState, p_fx: Fx) -> void:
	s = p_struct
	_chapter = ChronicleView.building_chapter(s)
	st = p_state
	fx = p_fx
	_rng.seed = s.id * 977 + 13
	position = s.pos
	rotation.y = s.yaw
	match s.kind:
		"tower", "turret", "keep":
			_static = _add_model(s.kind)
			if s.kind == "keep":
				# Грядки в цитадели рядом с донжоном, вне дороги к камню души.
				var garden := _add_model("kitchen_garden")
				garden.position = (Vector3(-6.0, 0.0, -6.5) - s.pos).rotated(Vector3.UP, -s.yaw)
		"gatetower":
			if s.model != "":
				_static = _add_model(s.model)
				_static.position = (s.model_at - s.pos).rotated(Vector3.UP, -s.yaw)
		"sanctuary":
			_static = _add_model("sanctuary")
			_make_soul()
		"cdoor":
			_static = _add_model("cgate")
			_make_doors("cdoor", Vector3.ZERO)
	set_process(s.kind in ["gate", "cdoor", "sanctuary"] or s.slot)
	refresh()
	quiet = false


func _add_model(model: String) -> Node3D:
	var node := Models.make(model)
	add_child(node)
	return node


# ---------- обновление по состоянию ----------

func refresh() -> void:
	# Улучшенная хижина сдвигает свой центр вместе с клетками. setup это не повторяет.
	position = s.pos
	if _ladder != null:
		show_ladder(true)
	# Ворота собираются здесь, а не в setup: сегмент может стать ими уже после старта.
	if s.kind == "gate" and not _gate_ready:
		_mount_gate()
	# Цена в Defs — это двор или вышка. Новые постройки попадают сюда сами, без списка видов.
	if s.kind == "depot":
		if _depot == null:
			_depot = DepotView.new()
			add_child(_depot)
		position.y = st.ground(position.x, position.z)
		_depot.sync(s)
	elif s.kind in Defs.GUN_SITES:
		if _static == null or _alive != s.alive():
			if _static != null:
				_static.queue_free()
			_alive = s.alive()
			_static = _gun_platform() if _alive else _add_model(_ruins_model())
			if not _alive and s.kind == "field_gun":
				_static.scale = Vector3.ONE * 0.32
	elif _is_yard():
		_refresh_yard()
		if _form == "house" and st.clay_protects(s):
			preload("res://scripts/view/mason_view.gd").coat(_static)
		_sync_castle_decor()
	match s.kind:
		"farm":
			if _static == null or _alive != s.alive():
				if _static != null:
					_static.queue_free()
				_alive = s.alive()
				_static = _add_model("farm" if _alive else "farm_burnt")
		"griffin_nest":
			_sync_nest()
		"wall", "cwall":
			var model := "cwall" if s.kind == "cwall" else ("wall_t2" if s.tier == 2 else "wall_t1")
			if model != _kind_model:
				_load_chunks(model)
			_apply_chunks()
		"gate", "cdoor":
			_apply_planks()
		"rwall", "rgate":
			_sync_outer()
		"bridge":
			var alive := s.alive()
			if _static == null or alive != _alive:
				if _static != null:
					_static.queue_free()
					if not quiet:
						fx.puff(s.pos + Vector3(0, 0.5, 0), Color(0.5, 0.42, 0.3), 14, 3.0, 1.6)
				_static = _add_model("bridge" if alive else "bridge_broken")
				_alive = alive
			_sync_bridge_deck()
		"sanctuary":
			_update_soul()
	if s.slot and s.weapon != _weapon_kind:
		_make_weapon()
	if s.kind in Defs.GUN_SITES and _weapon != null:
		_weapon.visible = s.alive()
	_sync_stair()
	_sync_burn()
	_sync_pitch(0.0)
	_sync_forge_arms()
	sync_chapter()
	_sync_watch_bow()
	_sync_spire()
	set_process(_wants_process())


## Дело могли закончить до постройки дома или уже после. Навершие растёт
## вместе с моделью и появляется вновь при восстановлении на выбранном месте.
func sync_chapter() -> void:
	if _chapter < 0:
		return
	var route: int = st.chronicle.routes[_chapter] if s.alive() and _static != null else 0
	var attached := is_instance_valid(_chapter_mark) and _chapter_mark.get_parent() == _static
	if route == _route and (route >= 0 or attached):
		return
	if is_instance_valid(_chapter_mark):
		_chapter_mark.hide()
		_chapter_mark.queue_free()
		_chapter_mark = null
	_route = route
	if route == -1 or route == -2:
		_chapter_mark = ChronicleView.decorate(s.kind, route)
		_static.add_child(_chapter_mark)


func chapter_note() -> String:
	if not is_instance_valid(_chapter_mark):
		return ""
	return Chronicle.RESULT[_chapter][-_route - 1]


## У bridge_broken пролом от −3,2 до +3,2 м. С северного берега видны
## заготовки, балки и столько досок, сколько успели уложить строители.
func _sync_bridge_deck() -> void:
	if s.bridge_work == 0:
		if _bridge_deck != null:
			_bridge_deck.hide()
		return
	const SUPPORTS := 6
	if _bridge_deck == null:
		var pile := MultiMesh.new()
		pile.transform_format = MultiMesh.TRANSFORM_3D
		pile.use_colors = true
		pile.mesh = BoxMesh.new()
		pile.instance_count = SUPPORTS + Defs.BRIDGE_PLANKS
		for i in 3:
			var beam := Basis.from_scale(Vector3(0.21, 0.23, 6.45))
			pile.set_instance_transform(i, Transform3D(beam, Vector3((i - 1) * 1.55, 0.37, 0)))
			pile.set_instance_color(i, Color("694328").srgb_to_linear())
			var stock := Basis(Vector3.UP, 0.03 * (i - 1)).scaled_local(Vector3(3.7 - 0.12 * i, 0.18, 0.42))
			pile.set_instance_transform(i + 3, Transform3D(stock, Vector3(0, 0.59 + i * 0.19, -7.38)))
			pile.set_instance_color(i + 3, Color("b87c48").srgb_to_linear())
		var pitch := 6.4 / Defs.BRIDGE_PLANKS
		for i in Defs.BRIDGE_PLANKS:
			var at := Vector3(0.04 * sin(i * 2.4), 0.59, -3.2 + (i + 0.5) * pitch)
			var size := Vector3(4.25 + 0.08 * cos(i * 1.7), 0.14, pitch - 0.04)
			pile.set_instance_transform(SUPPORTS + i, Transform3D(Basis.from_scale(size), at))
			pile.set_instance_color(SUPPORTS + i, Color(["c3864b", "d29a5e", "b77943"][i % 3]).srgb_to_linear())
		_bridge_deck = MultiMeshInstance3D.new()
		_bridge_deck.multimesh = pile
		_bridge_deck.material_override = Models.material_for(null)
		add_child(_bridge_deck)
	_bridge_deck.multimesh.visible_instance_count = SUPPORTS + s.bridge_work
	_bridge_deck.show()


## Вымпелы на крыше кузницы: ур.1 — нижний, ур.2 — гребень. Штоки всегда видны у целой кузницы.
func _sync_forge_arms() -> void:
	if s.kind != "forge" or _static == null or _form != "house":
		return
	for branch: String in ["sword", "bow", "musket"]:
		var level := st.forge_arms_level(branch)
		for step in range(1, 3):
			var node: Node3D = _static.find_child("flag_%s_%d" % [branch, step], true, false) as Node3D
			if node != null:
				node.visible = level >= step


## Отдельной модели шпиля нет: узкая копия самой башни растёт из крыши.
func _sync_spire() -> void:
	var show := s.kind == "mage_tower" and _form == "house" and s.tier >= 2 and s.alive()
	if show and _spire != null and is_instance_valid(_spire):
		return
	_drop_spire()
	if not show:
		return
	_spire = Models.make("mage_tower")
	_spire.scale = Vector3(_SPIRE_S, _SPIRE_SY, _SPIRE_S)
	_spire.position = Vector3(0.0, Defs.MAGE_SPIRE_TOP - _SPIRE_TIP * _SPIRE_SY, 0.0)
	add_child(_spire)


func _drop_spire() -> void:
	if _spire != null and is_instance_valid(_spire):
		_spire.queue_free()
	_spire = null


## Площадка, которую ставят сами: у неё есть цена. Стены, ворота и мост сюда не входят.
## Гнездо тоже покупают, но чаша на крыше: колья двора там не к месту.
func _is_yard() -> bool:
	if s.kind == "griffin_nest" or s.kind == "rwall" or s.kind == "rgate":
		return false
	var info: Dictionary = Defs.STRUCT.get(s.kind, {})
	return info.has("cost")


## Чаша видна только у купленного гнезда. Пустая крыша — не руины и не площадка с кольями.
func _sync_nest() -> void:
	if s.built and _static != null:
		return
	if not s.built and _static == null:
		return
	if _static != null:
		_static.queue_free()
		_static = null
	if not s.built:
		return
	_static = _add_model("griffin_nest")
	if not quiet:
		_static.scale = Vector3(1, 0.05, 1)
		create_tween().tween_property(_static, "scale", Vector3.ONE, 0.5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Недостроенное место — колья. Ноль прочности при built — руины, не пустая земля.
## Недострой базы (уже оплачен, hp ещё не полный) — сам дом, растущий из земли.
func _yard_form() -> String:
	if not s.built:
		if s.camp >= 0 and s.max_hp > 0.0 and s.hp > 0.0 and s.hp < s.max_hp - 0.5:
			return "raise"
		return "plot"
	if not s.alive():
		return "ruins"
	return "house"


func _raise_scale() -> float:
	return lerpf(0.32, 0.92, clampf(s.hp / s.max_hp, 0.0, 1.0))


## Двор занимает 3×3 клетки. Вышка меньше: модель двора в её масштабе стала бы щепой.
func _ruins_model() -> String:
	if s.cells.size() >= 9:
		return "ruins_yard"
	return "ruins_small"


## Улучшенная хижина больше. Остальные дворы — по своему имени или по model.
func _yard_model() -> String:
	if s.kind == "hut" and s.tier >= 2:
		return "hut_big"
	if s.model != "" and s.model != "?":
		return s.model
	return s.kind


func _refresh_yard() -> void:
	var form := _yard_form()
	var house := _yard_model() if form == "house" or form == "raise" else ""
	if form == "raise" and _static != null and form == _form and house == _house:
		_static.scale = Vector3.ONE * _raise_scale()
		return
	if _static != null and form == _form and house == _house:
		return
	if _static != null:
		_static.visible = false
		_static.queue_free()
		_static = null
	_decor_pending = form == "house" and (s.kind == "workshop" or s.kind.begins_with("barracks_"))
	_form = form
	_house = house
	if form == "plot":
		_static = _make_plot()
		return
	if form == "raise":
		_static = _add_model(house)
		_static.scale = Vector3.ONE * _raise_scale()
		return
	if form == "ruins":
		_static = _add_model(_ruins_model())
		return
	_static = _add_model(house)
	if s.kind == "camp_watch":
		_watch_deck(_static)
	# Высота поста в симуляции абсолютная. Доски модели в 7,8 м от её
	# основания. Подгоняем высоту опор под склон, не смещая точку выстрела.
	var full := Vector3.ONE
	if s.kind == "watchtower":
		full.y = (s.top - s.pos.y) / 7.8
		_static.scale = full
	if not quiet:
		_static.scale = Vector3(1, 0.05, 1)
		create_tween().tween_property(_static, "scale", full, 0.5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Выбор приходит отдельным событием castle_paths, без обновления здания.
## Достаточно дождаться его один раз за жизнь дома: решение действует до конца партии.
func _sync_castle_decor() -> void:
	if not _decor_pending:
		return
	var path := st.workshop_path if s.kind == "workshop" else st.barracks_path
	if path == "":
		return
	# Декор растёт вместе с домом и уходит с ним при замене на руины.
	_static.add_child(Models.make("castle_" + path))
	_decor_pending = false


# Рисунок на щите. Цвета казарм повторяют вымпелы оружейных веток на кузнице.
const _PLOT_SIGNS := {
	"barracks_sword": """<g transform="rotate(40 32 30)">
		<path d="M32 5L38 16V37H26V16Z"/><path fill="#96caf5" d="M32 8L37 17V36H32Z"/>
		<path fill="#ffc556" d="M18 33L28 35H36L46 33V39L35 41V51H29V41L18 39Z"/><circle cx="32" cy="51" r="4"/></g>""",
	"barracks_bow": """<path fill="none" stroke="#fff4d9" stroke-width="2.5" d="M13 16L19 43L47 49"/>
		<path fill="none" stroke="#ffbf4c" stroke-width="5" d="M12 15Q43 14 48 50"/>
		<path d="M14 48L17 40L39 19L35 16L51 10L46 26L42 22L21 44Z"/>""",
	"barracks_musket": """<g transform="rotate(-35 32 30)">
		<path fill="#ffbf54" d="M7 28H23L29 25H49V32H26L8 39Z"/>
		<path d="M23 22H55V20H59V28H23ZM21 17H27L30 23H25Z"/>
		<path fill="none" stroke="#ffdf90" stroke-width="3" d="M22 32Q31 44 35 31"/></g>""",
	"workshop": """<g transform="rotate(38 32 30)">
		<path fill="#ffbd4b" d="M28 19H36L37 54H27Z"/>
		<path d="M14 13H21V15H25V12H36Q46 12 50 23L39 21L36 25H25V23H21V26H14Z"/></g>""",
	"forge": """<path d="M9 21H24V17H54V26H47Q34 29 40 39L46 42V46H19V42L25 39Q30 33 24 29Q13 29 9 21Z"/>
		<path fill="#ffbd4b" d="M18 7L20 12L25 14L20 16L18 20L16 16L11 14L16 12Z"/>""",
	"infirmary": """<circle cx="32" cy="29" r="21"/><path fill="#208553" d="M26 12H38V23H49V35H38V46H26V35H15V23H26Z"/>""",
	"storehouse": """<path fill="#a45b25" d="M12 17L41 20V48L12 42Z"/><path fill="#f5b553" d="M12 17L24 10L53 13V39L41 48V20Z"/>
		<path fill="none" stroke="#ffebaf" stroke-width="3.5" d="M13 17L41 20V47L13 41Z M13 17L41 47M13 41L41 20L53 13"/>""",
	"hut": """<g transform="rotate(31 32 30)"><path fill="#ffbd4b" d="M28 10H35L36 52H28Z"/>
		<path d="M18 12H35L45 7Q51 19 46 32L35 24H18Z"/></g>""",
	"mage_tower": """<path fill="#ffbf54" d="M18 20L32 27L46 20L40 31L35 34L34 52H30L29 34L24 31Z"/>
		<path fill="#70ecff" d="M32 6L41 16L32 25L23 16Z"/><path d="M32 7V23L24 16ZM15 9L17 13L21 15L17 17L15 21L13 17L9 15L13 13Z"/>""",
}


func _make_plot() -> Node3D:
	var root := Node3D.new()
	add_child(root)
	var big := s.cells.size() >= 9
	var marked := s.camp < 0 and st.inside_walls(s.pos) and _PLOT_SIGNS.has(s.kind)
	# На малых площадках передняя верёвка с игровой камеры пересекала бы рисунок.
	var half := 2.9 if big else (1.5 if marked else 0.9)
	var rope_y := 0.52 if marked and not big else 0.9
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.45, 0.3, 0.17)
	var rope := StandardMaterial3D.new()
	rope.albedo_color = Color(0.85, 0.72, 0.3)
	rope.emission_enabled = true
	rope.emission = Color(0.85, 0.65, 0.2)
	rope.emission_energy_multiplier = 0.35
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var post := MeshInstance3D.new()
			var cyl := CylinderMesh.new()
			cyl.top_radius = 0.07
			cyl.bottom_radius = 0.09
			cyl.height = rope_y + 0.2
			post.mesh = cyl
			post.material_override = wood
			post.position = Vector3(sx * half, cyl.height * 0.5, sz * half)
			root.add_child(post)
	for i in 4:
		var bar := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(half * 2.0, 0.05, 0.05)
		bar.mesh = box
		bar.material_override = rope
		bar.position = Vector3(0, rope_y, half).rotated(Vector3.UP, i * PI / 2)
		bar.rotation.y = i * PI / 2
		root.add_child(bar)
	if s.kind == "watchtower":
		# Низкие колья без указателя. Обе разметки исчезают вместе при смене формы.
		var second := root.duplicate() as Node3D
		second.scale.y = 0.65
		second.position = (st.watch_candidates(s)[1] - s.pos).rotated(Vector3.UP, -s.yaw)
		root.add_child(second)
	if marked:
		_plot_sign(root, 2.4 if big else 1.9)
		if s.kind == "workshop":
			_workshop_boards(root)
	elif Models.has("signpost"):
		var sign := Models.make("signpost")
		sign.position = Vector3(0, 0, half + 0.5) if big else Vector3(1.3, 0, 0)
		root.add_child(sign)
	return root


## Щит лежит на брусчатке и уходит вместе с кольями при постройке.
func _plot_sign(root: Node3D, size: float) -> void:
	var field: String = {"barracks_bow": "#17523c", "barracks_musket": "#753926"}.get(s.kind, "#19385e")
	var img := Image.new()
	img.load_svg_from_string("""
	<svg xmlns="http://www.w3.org/2000/svg" width="192" height="192" viewBox="0 0 64 64">
		<path fill="#a36a2d" stroke="#39251c" stroke-width="2" d="M2 3H62V28Q62 47 32 62Q2 47 2 28Z"/>
		<path fill="%s" stroke="#efc16b" stroke-width="2" d="M5 5H59V27Q59 44 32 58Q5 44 5 27Z"/>
		<g fill="#fff3d5" transform="translate(3.2 2.4) scale(0.9)">%s</g>
	</svg>""" % [field, _PLOT_SIGNS[s.kind]])
	img.generate_mipmaps()
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	mat.albedo_texture = ImageTexture.create_from_image(img)
	mat.emission_enabled = true
	mat.emission_texture = mat.albedo_texture
	mat.emission_energy_multiplier = 0.2
	var plate := PlaneMesh.new()
	plate.size = Vector2.ONE * size
	plate.material = mat
	var mark := MeshInstance3D.new()
	mark.mesh = plate
	mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mark.position.y = 0.04
	mark.rotation.y = -s.yaw
	root.add_child(mark)


func _workshop_boards(root: Node3D) -> void:
	var pile := MultiMesh.new()
	pile.transform_format = MultiMesh.TRANSFORM_3D
	pile.use_colors = true
	pile.mesh = BoxMesh.new()
	pile.instance_count = 12
	for i in 3:
		var size := Vector3(2.65 - i * 0.23, 0.13, 0.36)
		var at := Vector3(i * 0.11, 0.065 if i < 2 else 0.195, (i - 0.5) * 0.4 if i < 2 else 0.0)
		var axes := Basis(Vector3.UP, 0.16 if i == 2 else 0.0)
		pile.set_instance_transform(i, Transform3D(axes.scaled_local(size), at))
		pile.set_instance_color(i, Color(["975427", "b26b32", "d78b47"][i]).srgb_to_linear())
	for i in 9:
		var at := Vector3(1.36 + 0.55 * sin(i * 2.4), 0.03, -0.76 + 0.29 * cos(i * 1.8))
		var size := Vector3(0.13 + 0.04 * (i % 3), 0.045, 0.075)
		pile.set_instance_transform(3 + i, Transform3D(Basis(Vector3.UP, i * 1.8).scaled_local(size), at))
		pile.set_instance_color(3 + i, Color("eba854").srgb_to_linear())
	var boards := MultiMeshInstance3D.new()
	boards.multimesh = pile
	boards.material_override = Models.material_for(null)
	boards.position = Vector3(0.38, 0.0, 1.91)
	boards.rotation.y = -0.13
	root.add_child(boards)


# ---------- стены из блоков ----------

## Рисунок в метрах мира совпадает на целой секции и на каждом уцелевшем
## блоке. Соседние секции из одной модели получают разный крап.
static func _dress_wall(part: MeshInstance3D) -> void:
	if part == null or part.mesh == null:
		return
	if _masonry == null:
		var noise := FastNoiseLite.new()
		noise.seed = 81
		noise.frequency = 0.085
		noise.fractal_octaves = 4
		noise.fractal_gain = 0.58
		var ramp := Gradient.new()
		ramp.set_color(0, Color("beb8ae"))
		ramp.add_point(0.53, Color("eeeae4"))
		var grain := NoiseTexture2D.new()
		grain.width = 256
		grain.height = 256
		grain.seamless = true
		grain.color_ramp = ramp
		grain.noise = noise
		_masonry = StandardMaterial3D.new()
		_masonry.vertex_color_use_as_albedo = true
		_masonry.uv1_triplanar = true
		_masonry.uv1_world_triplanar = true
		_masonry.uv1_scale = Vector3.ONE * 0.09
		_masonry.albedo_texture = grain
		_masonry.roughness_texture = grain
		_masonry.roughness = 1.0
		_masonry.metallic_specular = 0.23
	for i in part.mesh.get_surface_count():
		var mat := part.mesh.surface_get_material(i)
		if mat != null and mat.resource_name == "matte":
			part.set_surface_override_material(i, _masonry)


func _load_chunks(model: String) -> void:
	var grew := _kind_model != ""
	_kind_model = model
	_set = Models.chunk_set(model)
	for p in _pieces:
		if p != null:
			p.queue_free()
	_pieces.clear()
	if _whole != null:
		_whole.queue_free()
	_whole = MeshInstance3D.new()
	_whole.mesh = _set["whole"]
	_dress_wall(_whole)
	add_child(_whole)
	var chunks: Array = _set["chunks"]
	_pieces.resize(chunks.size())
	var keyed: Array = []
	for i in chunks.size():
		keyed.append([i + _rng.randf() * 9.0, i])
	keyed.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	_order.resize(chunks.size())
	for i in keyed.size():
		_order[i] = keyed[i][1]
	if _rubble == null and Models.has("wall_rubble"):
		_rubble = Models.make("wall_rubble")
		_rubble.visible = false
		add_child(_rubble)
	if grew and not quiet:
		_whole.scale = Vector3(1, 0.6, 1)
		create_tween().tween_property(_whole, "scale", Vector3.ONE, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		fx.puff(s.pos + Vector3(0, 3.0, 0), Color(0.72, 0.68, 0.6), 12, 2.4, 1.2)


func _apply_chunks() -> void:
	var chunks: Array = _set["chunks"]
	var n := chunks.size()
	var frac := clampf(s.hp / s.max_hp, 0.0, 1.0)
	var missing := 0
	if frac < 0.995:
		missing = clampi(int(ceil((1.0 - frac) * n * 0.82)), 1, n - 3)
	if s.hp <= 0.0:
		missing = n
	if _rubble != null:
		_rubble.visible = s.hp <= 0.0
	if missing == 0:
		_whole.visible = true
		for i in n:
			if _pieces[i] != null:
				_pieces[i].queue_free()
				_pieces[i] = null
		return
	_whole.visible = false
	for k in n:
		var i := _order[k]
		var keep := k >= missing
		var node: MeshInstance3D = _pieces[i]
		if keep and node == null:
			node = MeshInstance3D.new()
			node.mesh = chunks[i][0]
			_dress_wall(node)
			node.transform = chunks[i][1]
			add_child(node)
			_pieces[i] = node
		elif not keep and node != null:
			if not quiet:
				var out := global_transform.basis * Vector3(_rng.randf_range(-2.5, 2.5), _rng.randf_range(2.0, 6.5), _rng.randf_range(-5.5, 5.5))
				fx.debris(node.mesh, node.global_transform, out)
			node.queue_free()
			_pieces[i] = null


# ---------- ворота из досок ----------

## Южные ворота — только створки: они стоят в проёме надвратной башни.
## Прорубленный сегмент — портал цитадели и узкие створки: портал ровно 4 м,
## как сегмент стены, и закрывает то, что одни створки оставили бы дырой.
func _mount_gate() -> void:
	_drop_masonry()
	if s.model == "cgate":
		_static = _add_model("cgate")
		_make_doors("cdoor", Vector3.ZERO)
	else:
		_make_doors("gate", Vector3(0, 0, -0.6))
	_gate_ready = true


func _drop_masonry() -> void:
	if _whole != null:
		_whole.visible = false
		_whole.queue_free()
		_whole = null
	for p in _pieces:
		if p != null:
			p.queue_free()
	_pieces.clear()
	if _rubble != null:
		_rubble.visible = false
		_rubble.queue_free()
		_rubble = null
	_kind_model = ""


func _make_doors(model: String, offset: Vector3) -> void:
	var root := Models.make(model)
	root.position = offset
	add_child(root)
	for side in ["door_l", "door_r"]:
		var hinge := root.find_child(side, true, false) as Node3D
		if hinge == null:
			continue
		_hinges.append(hinge)
		for c in hinge.get_children():
			if c is MeshInstance3D:
				_planks.append(c)
				_plank_home.append((c as MeshInstance3D).transform)
	var keyed: Array = []
	for i in _planks.size():
		keyed.append([_rng.randf(), i])
	keyed.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	_plank_order.resize(_planks.size())
	for i in keyed.size():
		_plank_order[i] = keyed[i][1]


func _apply_planks() -> void:
	var n := _planks.size()
	if n == 0:
		return
	var frac := clampf(s.hp / s.max_hp, 0.0, 1.0)
	var missing := 0
	if frac < 0.97:
		missing = clampi(int(ceil((1.0 - frac) * n * 0.8)), 1, n - 2)
	if s.hp <= 0.0:
		missing = n
	for k in n:
		var node: MeshInstance3D = _planks[_plank_order[k]]
		var keep := k >= missing
		if node.visible and not keep and not quiet:
			var out := global_transform.basis * Vector3(_rng.randf_range(-3.0, 3.0), _rng.randf_range(2.0, 6.0), _rng.randf_range(2.0, 8.0))
			fx.debris(node.mesh, node.global_transform, out)
		node.visible = keep


# ---------- орудие на башне ----------

## Винтовой марш огибает каменное ядро и целиком помещается в 3×3 клетки.
## Одинаковые ступени, столбики и кольца собираем в один меш на помост.
static var _gun_mesh: ArrayMesh


static func _gun_part(tool: SurfaceTool, size: Vector3, at: Vector3, yaw: float, color: Color, sides := 0) -> void:
	var part: PrimitiveMesh
	if sides > 0:
		var drum := CylinderMesh.new()
		drum.top_radius = size.x * 0.5
		drum.bottom_radius = size.z * 0.5
		drum.height = size.y
		drum.radial_segments = sides
		drum.rings = 0
		part = drum
	else:
		var box := BoxMesh.new()
		box.size = size
		part = box
	var basis := Basis(Vector3.UP, yaw)
	var arrays := part.get_mesh_arrays()
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var tint := color.srgb_to_linear()
	for i in arrays[Mesh.ARRAY_INDEX]:
		tool.set_normal(basis * normals[i])
		tool.set_color(tint)
		tool.add_vertex(basis * (verts[i] + at))


func _gun_platform() -> MeshInstance3D:
	var node := MeshInstance3D.new()
	add_child(node)
	if s.kind == "field_gun":
		var deck := SurfaceTool.new()
		deck.begin(Mesh.PRIMITIVE_TRIANGLES)
		for i in 5:
			_gun_part(deck, Vector3(0.36, s.top, 1.9), Vector3((i - 2) * 0.38, s.top / 2, 0), 0, Color("975a38").darkened(0.06 * (i % 3)))
		node.mesh = deck.commit()
		node.material_override = _masonry
		return node
	if _gun_mesh == null:
		var tool := SurfaceTool.new()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		var bronze := Color("bb793d")
		var brass := Color("edbd68")
		var dark := Color("544e48")
		var stone := Color("908578")
		var deck := s.top
		_gun_part(tool, Vector3(3.35, deck, 3.65), Vector3.UP * deck * 0.5, 0, dark, 16)
		for row in 14:
			var height := deck / 14.0
			for i in 10:
				var angle := TAU * (i + 0.5 * (row % 2)) / 10.0
				var shade := stone.darkened(0.055 * ((i + row * 2) % 4))
				_gun_part(tool, Vector3(1.12, height - 0.028, 0.22), Vector3(0, height * (row + 0.5), 1.67), angle, shade)
		_gun_part(tool, Vector3(4.1, 0.45, 4.45), Vector3.UP * 0.22, 0, dark, 16)
		_gun_part(tool, Vector3(5.6, 0.48, 4.2), Vector3.UP * (deck - 0.49), 0, dark, 16)
		_gun_part(tool, Vector3(5.7, 0.27, 5.7), Vector3.UP * (deck - 0.135), 0, Color("b7a88c"), 16)
		_gun_part(tool, Vector3(5.76, 0.09, 5.76), Vector3.UP * (deck - 0.26), 0, bronze, 16)
		for i in 32:
			var angle := TAU * i / 32.0
			var y := deck * (i + 1) / 32.0
			_gun_part(tool, Vector3(0.55, 0.32, 1.15), Vector3(0, y - 0.16, 2.26), angle, stone.lightened(0.12 if i % 2 else 0.0))
			if i % 2 == 0:
				_gun_part(tool, Vector3(0.12, 0.86, 0.12), Vector3(0, y + 0.37, 2.8), angle, bronze)
				_gun_part(tool, Vector3.ONE * 0.19, Vector3(0, y + 0.8, 2.8), angle, brass)
		for i in 16:
			var angle := TAU * i / 16.0
			_gun_part(tool, Vector3(0.15, 0.86, 0.15), Vector3(0, deck + 0.42, 2.66), angle, bronze)
			_gun_part(tool, Vector3.ONE * 0.24, Vector3(0, deck + 0.88, 2.66), angle, brass)
			if i != 15:
				for h in [0.37, 0.79]:
					_gun_part(tool, Vector3(1.06, 0.09, 0.09), Vector3(0, deck + h, 2.61), angle + PI / 16, bronze)
		_gun_mesh = tool.commit()
	node.mesh = _gun_mesh
	_dress_wall(node)
	node.material_override = _masonry
	return node


## Для копий без импортированного GLB сохраняем наводку и отдачу.
func _simple_cannon() -> Node3D:
	var root := Node3D.new()
	var turret := Node3D.new()
	turret.name = "turret"
	root.add_child(turret)
	var arm := Node3D.new()
	arm.name = "arm"
	arm.position.y = 1.5
	turret.add_child(arm)
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	_gun_part(tool, Vector3(2.15, 0.5, 2.5), Vector3.UP * 0.25, 0, Color("373843"), 12)
	for x in [-0.64, 0.64]:
		_gun_part(tool, Vector3(0.32, 1.24, 1.7), Vector3(x, 1.04, 0), 0, Color("925435"))
	var base := MeshInstance3D.new()
	base.mesh = tool.commit()
	base.material_override = _masonry
	turret.add_child(base)
	tool = SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	_gun_part(tool, Vector3(0.72, 3.25, 1.0), Vector3.UP * 0.65, 0, Color("493d39"), 16)
	for y in [-0.87, -0.48, 0.28, 2.16]:
		var diameter := 1.12 if y < 0.5 else 0.92
		_gun_part(tool, Vector3(diameter, 0.22, diameter), Vector3.UP * y, 0, Color("cc8845"), 16)
	_gun_part(tool, Vector3(0.52, 0.03, 0.52), Vector3.UP * 2.28, 0, Color("161516"), 16)
	var barrel := MeshInstance3D.new()
	barrel.mesh = tool.commit()
	barrel.rotation.x = -PI / 2
	barrel.material_override = _masonry
	arm.add_child(barrel)
	return root


func _make_weapon() -> void:
	if _weapon != null:
		_weapon.queue_free()
		_weapon = null
	_weapon_kind = s.weapon
	_turret = null
	_arm = null
	_bolt = null
	_stone = null
	if s.weapon == "":
		return
	if s.weapon in Defs.CANNONS:
		_weapon = Models.make("yard_cannon") if Models.has("yard_cannon") else _simple_cannon()
		if s.kind == "field_gun":
			_weapon.scale = Vector3.ONE * Defs.FIELD_SCALE
	else:
		_weapon = Models.make(s.weapon)
	_weapon.position = Vector3(0, s.top, 0)
	_weapon.rotation.y = -s.yaw + (PI if s.pos.z > 0.0 else 0.0)
	add_child(_weapon)
	_turret = _weapon.find_child("turret", true, false) as Node3D
	_arm = _weapon.find_child("arm", true, false) as Node3D
	if _arm != null:
		_arm_rest = _arm.position
		if s.weapon in Defs.CANNONS:
			_breech = _copper_lock()
			_arm.add_child(_breech)
	_bolt = _weapon.find_child("bolt", true, false) as Node3D
	_stone = _weapon.find_child("stone", true, false) as Node3D


## Казённая муфта, поперечный клин и рукоять следуют за откатом ствола.
func _copper_lock() -> MeshInstance3D:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	_gun_part(tool, Vector3(1.1, 0.5, 1.02), Vector3.UP * 0.98, 0, Color("e3632c"), 8)
	_gun_part(tool, Vector3(0.85, 0.09, 0.92), Vector3.UP * 1.27, 0, Color("753623"), 8)
	_gun_part(tool, Vector3(1.42, 0.27, 0.31), Vector3.UP * 1.08, 0, Color("ffb044"))
	_gun_part(tool, Vector3(0.17, 0.21, 0.95), Vector3(0.66, 1.08, -0.33), 0, Color("ffcb68"))
	_gun_part(tool, Vector3(0.36, 0.34, 0.32), Vector3(0.66, 1.08, -0.82), 0, Color("bd522a"), 8)
	var node := MeshInstance3D.new()
	node.mesh = tool.commit()
	node.rotation.x = PI / 2
	node.position = Vector3(0, -0.12, 0.25)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.metallic = 0.35
	mat.roughness = 0.34
	node.material_override = mat
	node.visible = st.breech == s.id
	return node


func aim_at(world_dir: Vector3) -> void:
	if _weapon == null:
		return
	_aim_dir = world_dir
	_have_aim = true
	_turn_weapon(world_dir)


func _turn_weapon(world_dir: Vector3) -> void:
	var yaw := atan2(-world_dir.x, -world_dir.z) - s.yaw
	if _turret != null:
		_turret.rotation.y = lerp_angle(_turret.rotation.y, yaw - _weapon.rotation.y, 0.35)
	else:
		_weapon.rotation.y = lerp_angle(_weapon.rotation.y, yaw, 0.35)


func fire() -> void:
	_recoil = 1.0
	if _bolt != null:
		_bolt.visible = false
	if _stone != null:
		_stone.visible = false


func weapon_muzzle() -> Vector3:
	return st.cannon_origin(s) if s.weapon in Defs.CANNONS else global_position + Vector3(0, s.top + 1.5, 0)


# ---------- камень души ----------

func _make_soul() -> void:
	_soul = Models.make("soul_stone")
	_soul.position = Vector3(0, 1.75, 0)
	add_child(_soul)
	_soul_mat = StandardMaterial3D.new()
	_soul_mat.albedo_color = Color(0.5, 0.92, 1.0)
	_soul_mat.emission_enabled = true
	_soul_mat.emission = Color(0.35, 0.85, 1.0)
	_soul_mat.emission_energy_multiplier = 3.2
	_soul_mat.roughness = 0.15
	for item in _soul.find_children("*", "MeshInstance3D", true, false):
		(item as MeshInstance3D).material_override = _soul_mat
	_soul_light = OmniLight3D.new()
	_soul_light.position = Vector3(0, 3.2, 0)
	_soul_light.light_color = Color(0.45, 0.85, 1.0)
	_soul_light.light_energy = 2.2
	_soul_light.omni_range = 22.0
	_soul_light.shadow_enabled = false
	add_child(_soul_light)


func _update_soul() -> void:
	if _soul == null:
		return
	var frac := clampf(s.hp / s.max_hp, 0.0, 1.0)
	var col := Color(1.0, 0.25, 0.2).lerp(Color(0.35, 0.85, 1.0), smoothstep(0.1, 0.7, frac))
	_soul_mat.emission = col
	_soul_mat.albedo_color = col.lerp(Color.WHITE, 0.35)
	_soul_light.light_color = col
	if s.hp <= 0.0 and _soul.visible:
		_soul.visible = false
		_soul_light.light_energy = 0.0
		if not quiet:
			for item in _soul.find_children("*", "MeshInstance3D", true, false):
				var mi: MeshInstance3D = item
				fx.debris(mi.mesh, mi.global_transform, Vector3(randf_range(-7, 7), randf_range(5, 12), randf_range(-7, 7)), 6.0)
			fx.boom(global_position + Vector3(0, 2.5, 0), 2.2)


func has_burn() -> bool:
	return _burn_root != null


## Прозрачный огонь рисуется поверх тумана, поэтому вне обзора его гасим целиком.
func show_burn(seen: bool) -> void:
	if _burn_root == null or _burn_root.visible == seen:
		return
	_burn_root.visible = seen
	for c in _burn_root.get_children():
		if c is CPUParticles3D:
			var p := c as CPUParticles3D
			p.emitting = seen
			if seen:
				p.restart()


## Кольцо на земле перед входом и подпись, кто готовится. Ночью видно: материал без света.
func _sync_ring() -> void:
	var info: Dictionary = Defs.STRUCT.get(s.kind, {})
	if not info.has("train"):
		return
	var show: Dictionary = st.train_ring(s)
	if show.is_empty():
		if _ring != null:
			_ring.visible = false
		return
	if _ring == null:
		_make_ring()
	_ring.visible = true
	var frac: float = clampf(float(show["frac"]), 0.0, 1.0)
	var paused := String(show["short"]) != ""
	var arc: Color = TRAIN_WAIT if paused else TRAIN_COLOR
	var track: Color = TRAIN_WAIT_TRACK if paused else TRAIN_TRACK
	_ring_arc_mat.albedo_color = arc
	_ring_track_mat.albedo_color = track
	_paint_ring(_ring_track_mesh, 1.0, 0.0)
	_paint_ring(_ring_arc_mesh, frac, 0.02)
	var spec: Dictionary = Defs.SOLDIERS[String(show["kind"])]
	var text := String(spec["name"])
	if paused:
		text = "%s — не хватает: %s" % [text, String(show["short"])]
	if _ring_label.text != text:
		_ring_label.text = text
	_ring_label.modulate = arc.lerp(Color.WHITE, 0.42)


## Чаша на крыше уже сама по себе мала: полный дворцовый круг с неё свисает.
func _ring_radius() -> float:
	if s.kind == "griffin_nest":
		return 2.3
	return TRAIN_RADIUS


## Хижина вплотную к северной стене, остальные постройки — нет.
func _train_ring_shift() -> float:
	if s.kind == "hut":
		return HUT_RING_SHIFT
	return 0.0


func _make_ring() -> void:
	_ring = Node3D.new()
	# Локальный −Z — фасад. У хижины это юг, прочь от северной стены.
	_ring.position = Vector3(0.0, TRAIN_LIFT, -_train_ring_shift())
	add_child(_ring)
	_ring_track_mat = _ring_mat(TRAIN_TRACK)
	_ring_arc_mat = _ring_mat(TRAIN_COLOR)
	_ring_track_mesh = ImmediateMesh.new()
	_ring_arc_mesh = ImmediateMesh.new()
	_ring_track = _ring_part(_ring_track_mesh, _ring_track_mat)
	_ring_arc = _ring_part(_ring_arc_mesh, _ring_arc_mat)
	_ring_label = Label3D.new()
	_ring_label.font_size = TRAIN_FONT
	_ring_label.pixel_size = TRAIN_PIXEL
	_ring_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_ring_label.outline_size = 14
	_ring_label.outline_modulate = Color(0.05, 0.04, 0.03)
	# Подпись над кольцом перед входом, а не над крышей: так она не закрывает здание.
	_ring_label.position = Vector3(0.0, TRAIN_LABEL_Y, -_ring_radius())
	_ring_label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring_label.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_ring.add_child(_ring_label)


func _ring_mat(col: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = col
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return mat


func _ring_part(mesh: ImmediateMesh, mat: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	node.custom_aabb = AABB(Vector3(-1.8, -0.2, -1.8), Vector3(3.6, 0.5, 3.6))
	_ring.add_child(node)
	return node


## Дуга от точки перед входом вокруг здания. Доля 1 — полный круг.
func _paint_ring(mesh: ImmediateMesh, frac: float, lift: float) -> void:
	mesh.clear_surfaces()
	if frac <= 0.001:
		return
	var steps := maxi(int(ceil(frac * 96.0)), 1)
	var radius := _ring_radius()
	var inner := radius - TRAIN_WIDTH
	var outer := radius + TRAIN_WIDTH
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in steps + 1:
		var t := frac * float(i) / float(steps)
		var a := t * TAU
		var x := -sin(a)
		var z := -cos(a)
		mesh.surface_add_vertex(Vector3(x * inner, lift, z * inner))
		mesh.surface_add_vertex(Vector3(x * outer, lift, z * outer))
	mesh.surface_end()


## Секция кольца — куски нынешней стены, ворота — те же створки. Ров остаётся в рельефе даже у руин.
func _sync_outer() -> void:
	if not s.built:
		return
	if _wall_ghost != null:
		_wall_ghost.hide()
		_wall_ghost.queue_free()
		_wall_ghost = null
		_preview_mat = null
	if _wall_mark != null:
		_wall_mark.hide()
		_wall_mark.queue_free()
		_wall_mark = null
	if s.kind == "rwall" and not _outer_up:
		_build_outer_wall()
		_outer_up = true
	if s.kind == "rgate" and not _gate_ready:
		_make_doors("gate", Vector3(0, 0, -0.6))
		_gate_ready = true
	if s.kind == "rgate":
		_apply_planks()
	_show_outer_hp()


## Лестница во двор читается из правила состояния. Мёртвый сегмент и северные ворота её убирают.
func _sync_stair() -> void:
	var show := s.kind == "wall" and s.alive() and st.is_stair_wall(s)
	var key := s.tier if show else -1
	if key == _stair_key:
		return
	_stair_key = key
	if _stair != null:
		_stair.queue_free()
		_stair = null
	if not show:
		return
	# Одинаковая кладка на всех пяти лестницах. Крап материала задаётся
	# в мировых координатах и различается даже при общей геометрии.
	var high := s.tier >= 2
	if not _stair_meshes.has(high):
		_stair_meshes[high] = _stone_steps(Defs.WALL2_TOP if high else Defs.WALL_TOP)
	var steps := MeshInstance3D.new()
	steps.mesh = _stair_meshes[high]
	steps.material_override = _masonry
	var inward := st._wall_inward(s)
	steps.rotation.y = atan2(inward.x, inward.z) - s.yaw
	_stair = steps
	add_child(_stair)


static func _stone_steps(deck: float) -> ArrayMesh:
	const COLORS := ["82796a", "776f64", "736e62", "877f72", "6d695f", "797569"]
	const RIM := 0.028
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half := Defs.STAIR_HALF
	var face := Defs.CELL * 0.5
	# По две ступени на ряд стены. Центр проступи лежит на плоскости
	# подъёма героя, верхний край вровень с площадкой.
	var count := roundi(deck / 0.37)
	var rise := deck / (count - 0.5)
	var run := Defs.STAIR_RUN / (count - 0.5)
	for i in count:
		var h := deck - rise * i
		var base := maxf(h - rise, 0.0)
		var z := face + run * (i + 0.5)
		var back := maxf(face, z - run)
		# Тёмные торцы отделяют марш от стены. Длинные камни у края
		# чередуются с короткими, чтобы не тянуть сквозной шов по всей лестнице.
		var end_step := i == 0 or i == count - 1
		var span := half - (0.42 if i % 2 else 0.29)
		var joints := [-span, -span * 0.5, span * 0.5, span, half] if i % 2 else [-span, 0.0, span, half]
		var edge := Color("595754") if i % 2 else Color("666360")
		var moss := 0.20 if i >= count - 2 else 0.0
		var left := -half
		var color: Color
		for brick in joints.size():
			var right: float = joints[brick]
			var border := brick == 0 or brick == joints.size() - 1
			var index := (i * 5 + brick * 7 + i / 3) % COLORS.size()
			color = edge if border else Color(COLORS[index])
			color = color.lerp(Color("66783f"), moss)
			# Середина стёрта до светлого камня, у входа и выхода — весь порог.
			var wear := 0.14 if border else 0.39
			if end_step:
				wear = 0.68
				color = color.darkened(0.11)
			var seam := 0.026 if brick < joints.size() - 1 else 0.0
			_stair_block(tool, left, right - seam, back, z, h, base, color, RIM, wear)
			if seam > 0.0:
				_stair_block(tool, right - seam, right, back, z, h, base, Color("393832"), RIM, 0.0)
			left = right
		# Боковой срез продолжает крайний камень с обеих сторон.
		var tint := color.srgb_to_linear()
		for side in [-1, 1]:
			var x: float = half * side
			var a := Vector3(x, h, face)
			var b := Vector3(x, h, z - RIM)
			var c := Vector3(x, h - RIM, z)
			var d := Vector3(x, base, z)
			var e := Vector3(x, base, face)
			if side > 0:
				_stair_face(tool, a, e, d, c, tint)
				_stair_face(tool, a, c, b, b, tint)
			else:
				_stair_face(tool, a, c, d, e, tint)
				_stair_face(tool, a, b, c, c, tint)
	tool.index()
	return tool.commit()


static func _stair_block(tool: SurfaceTool, x0: float, x1: float, back: float, z: float, h: float,
		base: float, color: Color, rim: float, wear: float) -> void:
	var a := Vector3(x0, h, z - rim)
	var b := Vector3(x1, h, z - rim)
	var c := Vector3(x0, h - rim, z)
	var d := Vector3(x1, h - rim, z)
	var tread := color.lerp(Color("f2e4cd"), wear).srgb_to_linear()
	_stair_face(tool, Vector3(x0, h, back), Vector3(x1, h, back), b, a, tread)
	_stair_face(tool, a, b, d, c, color.lerp(Color("fff3d9"), wear * 1.35).srgb_to_linear())
	_stair_face(tool, c, d, Vector3(x1, base, z), Vector3(x0, base, z), color.srgb_to_linear(), 0.36)


static func _stair_face(tool: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
		color: Color, shade := 0.0) -> void:
	# Мягкая тень в углу подступёнка остаётся и на низкой графике без SSAO.
	var foot := color.darkened(shade)
	tool.set_normal((c - a).cross(b - a).normalized())
	var points := [a, b, c] if c == d else [a, b, c, a, c, d]
	for p: Vector3 in points:
		tool.set_color(foot if p == c or p == d else color)
		tool.add_vertex(p)


func _cell_local(cell: int) -> Vector3:
	var c := WorldMap.cell_center(cell)
	return (c - s.pos).rotated(Vector3.UP, -s.yaw)


## Оба вида собираются по первому показу и остаются до покупки секции.
func preview_wall(weight: float, volume: bool) -> void:
	if _wall_ghost != null:
		_wall_ghost.visible = weight > 0.0 and volume
	if _wall_mark != null:
		_wall_mark.visible = weight > 0.0 and not volume
	if weight <= 0.0:
		return
	if not volume:
		_show_wall_mark(weight)
		return
	if _wall_ghost == null:
		_wall_ghost = Node3D.new()
		_wall_ghost.name = "WallPreview"
		add_child(_wall_ghost)
		_preview_mat = StandardMaterial3D.new()
		_preview_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_preview_mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
		_preview_mat.emission_enabled = true
		_preview_mat.emission = Color("6dc7d6")
		_preview_mat.emission_energy_multiplier = 0.17
		_build_outer_wall(true)
	_preview_mat.albedo_color = Color(0.41, 0.80, 0.94, 0.105 * weight)


func wall_preview_visible() -> bool:
	return (_wall_ghost != null and _wall_ghost.visible) or wall_mark_visible()


func wall_mark_visible() -> bool:
	return _wall_mark != null and _wall_mark.visible


func _show_wall_mark(weight: float) -> void:
	if _wall_mark == null:
		_wall_mark = MeshInstance3D.new()
		_wall_mark.mesh = ImmediateMesh.new()
		var mat := _ring_mat(Color(0.47, 0.82, 0.94, 0.48))
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_wall_mark.material_override = mat
		_wall_mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_wall_mark.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		add_child(_wall_mark)
	_wall_mark.transparency = 1.0 - weight
	# В списке есть и попадания, и засыпка. Между ними меняется только прозрачность.
	if _mark_craters != st.craters.size():
		_mark_craters = st.craters.size()
		_paint_wall_mark(_wall_mark.mesh)


## Точка покупки сдвинута к воротам. Края берём по клеткам в осях самой секции.
func _paint_wall_mark(mesh: ImmediateMesh) -> void:
	var half := Defs.CELL * 0.5
	var left := INF
	for cell in s.cells:
		left = minf(left, _cell_local(cell).x - half)
	var right := left + s.cells.size() * Defs.CELL
	var inner := half - _WALL_MARK_WIDTH
	mesh.clear_surfaces()
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in s.cells.size():
		var mid := left + i * Defs.CELL + half
		var a := left if i == 0 else mid - half + 0.28
		var b := right if i == s.cells.size() - 1 else mid + half - 0.28
		# На середине клетки проходит ребро метровой сетки рельефа.
		_mark_quad(mesh, a, mid, -half, -inner)
		_mark_quad(mesh, mid, b, -half, -inner)
		_mark_quad(mesh, a, mid, inner, half)
		_mark_quad(mesh, mid, b, inner, half)
	_mark_quad(mesh, left, left + _WALL_MARK_WIDTH, -inner, 0.0)
	_mark_quad(mesh, left, left + _WALL_MARK_WIDTH, 0.0, inner)
	_mark_quad(mesh, right - _WALL_MARK_WIDTH, right, -inner, 0.0)
	_mark_quad(mesh, right - _WALL_MARK_WIDTH, right, 0.0, inner)
	mesh.surface_end()


func _mark_quad(mesh: ImmediateMesh, x0: float, x1: float, z0: float, z1: float) -> void:
	var a := _mark_point(x0, z0)
	var b := _mark_point(x1, z0)
	var c := _mark_point(x1, z1)
	var d := _mark_point(x0, z1)
	mesh.surface_add_vertex(a)
	mesh.surface_add_vertex(b)
	mesh.surface_add_vertex(c)
	mesh.surface_add_vertex(a)
	mesh.surface_add_vertex(c)
	mesh.surface_add_vertex(d)


func _mark_point(x: float, z: float) -> Vector3:
	var p := transform * Vector3(x, 0.0, z)
	return Vector3(x, st.ground(p.x, p.z) - position.y + WALL_MARK_LIFT, z)


func _build_outer_wall(preview: bool = false) -> void:
	var pts: Array[Vector3] = []
	for raw in s.cells:
		pts.append(_cell_local(int(raw)))
	pts.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.x < b.x)
	var i := 0
	while i < pts.size():
		var mid := pts[i]
		if i + 1 < pts.size():
			mid = (pts[i] + pts[i + 1]) * 0.5
			i += 2
		else:
			# Нечётное число клеток: последний кусок на оставшейся, иначе у угла дыра в кладке.
			i += 1
		# Целая кладка — узел whole. Куски chunks — это уже обломки, их не показываем.
		var piece := Models.make("wall_t1")
		var chunks := piece.find_child("chunks", true, false)
		if chunks != null:
			chunks.visible = false
		piece.position = mid
		if preview:
			if chunks != null:
				chunks.free()
			for mesh: MeshInstance3D in piece.find_children("*", "MeshInstance3D", true, false):
				mesh.material_override = _preview_mat
				mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_wall_ghost.add_child(piece)
		else:
			_dress_wall(piece.find_child("whole", true, false) as MeshInstance3D)
			add_child(piece)
			_outer.append(piece)


func _show_outer_hp() -> void:
	if _outer.is_empty():
		return
	var frac := 1.0
	if s.max_hp > 0.0:
		frac = clampf(s.hp / s.max_hp, 0.0, 1.0)
	# Все клетки секции закрыты до последнего очка. Сквозные щели обещали
	# игроку проход там, где даже побитая стена ещё держит пехоту.
	for i in _outer.size():
		var piece := _outer[i]
		piece.visible = s.alive()
		if not piece.visible:
			continue
		var stone := piece.find_child("whole", true, false) as MeshInstance3D
		if stone == null or _masonry == null:
			continue
		if _scars.is_empty():
			_scars.append(_masonry)
			for tint in [Color("d1c5b4"), Color("ad9680"), Color("80695c"), Color("59473f")]:
				var scar := _masonry.duplicate() as StandardMaterial3D
				scar.albedo_color = tint
				_scars.append(scar)
		# Потемнение расползается от нескольких очагов и уходит при починке.
		var offset := float((i * 7 + s.id) % 5) / 5.0
		var level := clampi(floori((1.0 - frac) * 4.0 + offset), 0, 4)
		for j in stone.mesh.get_surface_count():
			var mat := stone.mesh.surface_get_material(j)
			if mat != null and mat.resource_name == "matte":
				stone.set_surface_override_material(j, _scars[level])


func _wants_process() -> bool:
	var info: Dictionary = Defs.STRUCT.get(s.kind, {})
	if _decor_pending or _watch_bow != null:
		return true
	var pitch := s.kind == "wall" and s.tier >= 2
	return s.kind in ["gate", "cdoor", "rgate", "sanctuary"] or s.slot or _burn_root != null or info.has("train") or pitch


func _sync_burn() -> void:
	var on := s.burn > 0.0 and s.alive()
	if on == (_burn_root != null):
		return
	if on:
		_light_burn()
	else:
		_douse_burn()


func _light_burn() -> void:
	_burn_root = Node3D.new()
	_burn_root.visible = false
	add_child(_burn_root)
	var spots: Array = _burn_spots()
	var scale := 1.9 if s.kind == "gate" or s.kind == "cdoor" else 1.5
	var sum := Vector3.ZERO
	for at in spots:
		var spot: Vector3 = at
		sum += spot
		for p in UnitView.make_flames():
			var flame: CPUParticles3D = p
			flame.position = spot
			flame.scale_amount_min *= scale
			flame.scale_amount_max *= scale
			_burn_root.add_child(flame)
	var mid := sum / float(spots.size()) + Vector3(0, 0.4, 0)
	_burn_light = OmniLight3D.new()
	_burn_light.position = mid
	_burn_light.light_color = Defs.TORCH_COLOR
	_burn_light.omni_range = 9.0
	_burn_light.omni_attenuation = 1.35
	_burn_light.shadow_enabled = false
	_burn_light.light_energy = 0.0
	_burn_root.add_child(_burn_light)
	_burn_phase = _rng.randf() * TAU


func _douse_burn() -> void:
	if _burn_root != null:
		_burn_root.queue_free()
	_burn_root = null
	_burn_light = null


## Огонь жаровни у внешней кромки. Это не пожар строения: burn его не включает и не гасит.
func _sync_pitch(dt: float) -> void:
	var on := st.pitch_ready(s)
	if on != (_pitch_root != null):
		if on:
			_light_pitch()
		else:
			_douse_pitch()
	if _pitch_light == null:
		return
	var flick: Dictionary = Defs.TORCH_FLICK
	_pitch_phase += dt * float(flick["hz"])
	var wave := float(flick["base"]) + float(flick["a"]) * sin(_pitch_phase) + float(flick["b"]) * sin(_pitch_phase * float(flick["k"]))
	_pitch_light.light_energy = lerpf(0.35, 1.8, UnitView.night) * maxf(wave, 0.0)


func _light_pitch() -> void:
	_pitch_root = Node3D.new()
	add_child(_pitch_root)
	var at := _pitch_local()
	var bowl := Models.make("brazier")
	bowl.position = at
	_pitch_root.add_child(bowl)
	for p in UnitView.make_flames():
		var flame: CPUParticles3D = p
		flame.position = at + Vector3(0.0, 1.18, 0.0)
		flame.scale = Vector3.ONE * 0.85
		_pitch_root.add_child(flame)
	_pitch_light = OmniLight3D.new()
	_pitch_light.position = at + Vector3(0.0, 1.55, 0.0)
	_pitch_light.light_color = Defs.TORCH_COLOR
	_pitch_light.omni_range = 8.0
	_pitch_light.omni_attenuation = 1.4
	_pitch_light.shadow_enabled = false
	_pitch_light.light_energy = 0.0
	_pitch_root.add_child(_pitch_light)
	_pitch_phase = _rng.randf() * TAU


func _douse_pitch() -> void:
	if _pitch_root != null:
		_pitch_root.queue_free()
	_pitch_root = null
	_pitch_light = null


## Лестницу приставляют по назначению бойца. При проломе убираем её сразу,
## даже если обновление бойцов ещё не пришло.
func show_ladder(show: bool) -> void:
	if not show or s.kind != "wall" or s.tier < 2 or not s.alive() or st.is_stair_wall(s):
		if _ladder != null:
			_ladder.hide()
			_ladder.queue_free()
			_ladder = null
		return
	if _ladder != null:
		return
	if _ladder_mesh == null:
		_ladder_mesh = _wooden_ladder()
	var inward := st._wall_inward(s)
	# Выход сбоку от внутренней жаровни, между двумя балками галереи.
	var foot := st.ladder_end(s, false)
	var lip := st.ladder_end(s, true)
	var shift := foot - s.pos - inward * Defs.LADDER_BASE
	_ladder = MeshInstance3D.new()
	_ladder.mesh = _ladder_mesh
	_ladder.rotation.y = atan2(inward.x, inward.z) - s.yaw
	_ladder.position = shift.rotated(Vector3.UP, -s.yaw)
	_ladder.scale.y = (lip.y - foot.y) / Defs.WALL2_TOP
	add_child(_ladder)


static func _wooden_ladder() -> ArrayMesh:
	const HALF := 0.53
	const RUNGS := Defs.LADDER_RUNGS
	const WOOD := ["c48140", "d39151", "bd743b", "ca8347"]
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_material(Models.material_for(null))
	var heel := Vector3(0, 0, Defs.LADDER_BASE)
	var lip := Vector3(0, Defs.WALL2_TOP, Defs.LADDER_LIP)
	var climb := lip - heel
	var tilt := Basis(Vector3.RIGHT, atan2(climb.z, climb.y))
	var iron := Color("374457")
	var steel := Color("8191a2")
	for x: float in [-HALF, HALF]:
		var base := heel + Vector3(x, 0, -0.06)
		var rise := climb.length()
		# Над полом тетивы служат поручнями. Обойма под верхней ступенью
		# сидит на скобе, второй конец скобы уходит в кладку.
		_ladder_bar(tool, base + tilt.y * (rise * 0.5 + 0.30), Vector3(0.17, rise + 0.66, 0.19), Color("965127"), tilt)
		for h: float in [0.10, rise * 0.33, rise * 0.66, rise - 0.26, rise + 0.60]:
			var band := base + tilt.y * h
			_ladder_bar(tool, band, Vector3(0.212, 0.18, 0.23), iron, tilt)
			_ladder_bar(tool, band + tilt.z * 0.119, Vector3(0.078, 0.078, 0.044), steel, tilt)
		_ladder_bar(tool, Vector3(x, lip.y - 0.25, 0.89), Vector3(0.15, 0.13, 0.48), iron)
		_ladder_bar(tool, Vector3(x, lip.y - 0.25, 0.80), Vector3(0.31, 0.42, 0.08), steel)
	for i in RUNGS:
		# Плоскость перекладины горизонтальна, её край доходит до траектории ног.
		var at := heel.lerp(lip, float(i + 1) / RUNGS) + Vector3(0, -0.067, -0.035)
		var wood := Color(WOOD[i % WOOD.size()])
		_ladder_bar(tool, at, Vector3(0.134, HALF * 2, 0.18), wood, Basis(Vector3.FORWARD, PI * 0.5))
	tool.index()
	return tool.commit()


## Брус со снятой фаской вдоль оси Y. Светлые рёбра читаются и со штатной камеры.
static func _ladder_bar(tool: SurfaceTool, at: Vector3, size: Vector3, tint: Color, axes := Basis.IDENTITY) -> void:
	var x := size.x * 0.5
	var z := size.z * 0.5
	var cut := minf(x, z) * 0.30
	var section := [Vector2(-x + cut, -z), Vector2(x - cut, -z), Vector2(x, -z + cut), Vector2(x, z - cut),
		Vector2(x - cut, z), Vector2(-x + cut, z), Vector2(-x, z - cut), Vector2(-x, -z + cut)]
	var top := PackedVector3Array()
	var bottom := PackedVector3Array()
	for p: Vector2 in section:
		var center := at + axes.x * p.x + axes.z * p.y
		top.append(center + axes.y * size.y * 0.5)
		bottom.append(center - axes.y * size.y * 0.5)
	var color := tint.srgb_to_linear()
	var rim := tint.lightened(0.18).srgb_to_linear()
	for i in 8:
		var j := (i + 1) % 8
		_stair_face(tool, bottom[i], bottom[j], top[j], top[i], rim if i % 2 else color)
	for i in [1, 3, 5]:
		_stair_face(tool, top[0], top[i], top[i + 1], top[i + 2], color)
		_stair_face(tool, bottom[0], bottom[i + 2], bottom[i + 1], bottom[i], color)


## Лёгкий самострел на площадке. Готовой модели нет — фигура из брусков, как колья площадки.
## Смотрит наружу, от замка вдоль дороги. Покупка в ярусе: руины фигуру прячут, починка возвращает.
func _sync_watch_bow() -> void:
	var on := st.watch_bow(s)
	if on == (_watch_bow != null):
		return
	if _watch_bow != null:
		_watch_bow.queue_free()
		_watch_bow = null
		_watch_sign.queue_free()
		_watch_sign = null
		_watch_stock = null
		_watch_bolt = null
		_watch_strings.clear()
		_watch_reload = 0.0
	if not on:
		return
	_watch_bow = _make_watch_bow()
	add_child(_watch_bow)
	_watch_sign = _watch_emblem()
	add_child(_watch_sign)


## У подножия орудие нередко выше края экрана. Знак под дощатым
## ограждением виден с земли даже при пустой площадке.
func _watch_emblem() -> Node3D:
	var root := Node3D.new()
	root.position = Vector3(0, (s.top - s.pos.y) * 0.56, 1.34)
	var cloth := StandardMaterial3D.new()
	cloth.albedo_color = Color("20498b")
	var gold := StandardMaterial3D.new()
	gold.albedo_color = Color("ffca55")
	_bow_bar(root, Vector3(1.42, 0.10, 0.12), Vector3(0, 0.72, 0), gold)
	_bow_bar(root, Vector3(1.14, 1.44, 0.055), Vector3.ZERO, cloth)
	_bow_bar(root, Vector3(1.15, 0.09, 0.07), Vector3(0, -0.67, 0), gold)
	_bow_bar(root, Vector3(0.11, 0.98, 0.06), Vector3(0, 0, 0.05), gold)
	for side in [-1.0, 1.0]:
		_bow_bar(root, Vector3(0.5, 0.095, 0.06), Vector3(side * 0.22, 0.16, 0.05), gold).rotation.z = -side * 0.41
		_bow_bar(root, Vector3(0.54, 0.046, 0.06), Vector3(side * 0.22, -0.11, 0.05), gold).rotation.z = side * 0.63
	return root


## У лагерной модели низкий навес. Над ним — открытый помост на продолжениях
## четырёх стоек. Он остаётся и после гибели дозорного.
func _watch_deck(root: Node3D) -> void:
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.42, 0.26, 0.13)
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.25, 0.14, 0.07)
	for side in [-0.72, 0.72]:
		for z in [-0.72, 0.72]:
			_bow_bar(root, Vector3(0.15, 1.15, 0.15), Vector3(side, s.top - 0.35, z), dark)
		_bow_bar(root, Vector3(0.16, 0.2, 2.15), Vector3(side, s.top - 0.21, 0), dark)
	for i in 7:
		_bow_bar(root, Vector3(2.12, 0.12, 0.29), Vector3(0, s.top - 0.06, (i - 3) * 0.3), wood)


func _make_watch_bow() -> Node3D:
	var root := Node3D.new()
	root.position.y = s.top - s.pos.y
	root.rotation.y = atan2(-s.pos.x, -s.pos.z) - s.yaw
	var oak := StandardMaterial3D.new()
	oak.albedo_color = Color("a15828")
	var iron := StandardMaterial3D.new()
	iron.albedo_color = Color("3d4554")
	iron.metallic = 0.35
	var band := StandardMaterial3D.new()
	band.albedo_color = Color("ffbf52")
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color("cce1ec")
	# Стойка впереди ног стрелка, жёлоб на высоте выпуска болта.
	_bow_bar(root, Vector3(0.44, 0.15, 0.50), Vector3(0, 0.08, -0.64), iron)
	_bow_bar(root, Vector3(0.22, 1.17, 0.22), Vector3(0, 0.70, -0.64), oak)
	_bow_bar(root, Vector3(0.28, 0.14, 0.28), Vector3(0, 1.16, -0.64), band)
	_watch_stock = Node3D.new()
	_watch_stock.position.y = 1.45
	root.add_child(_watch_stock)
	_bow_bar(_watch_stock, Vector3(0.26, 0.20, 1.52), Vector3(0, -0.15, -0.89), oak)
	_bow_bar(_watch_stock, Vector3(0.36, 0.17, 0.30), Vector3(0, -0.09, -1.23), iron)
	for side in [-1.0, 1.0]:
		_bow_bar(_watch_stock, Vector3(1.22, 0.15, 0.16), Vector3(0.63 * side, -0.10, -1.11), band).rotation.y = -0.22 * side
		_bow_bar(_watch_stock, Vector3(0.20, 0.19, 0.19), Vector3(1.20 * side, -0.10, -0.98), iron)
		_watch_strings.append(_bow_bar(_watch_stock, Vector3(1.2, 0.032, 0.032), Vector3(0.60 * side, 0.0, -0.67), steel))
	_draw_watch_string(1.0)
	_watch_bolt = Node3D.new()
	_watch_stock.add_child(_watch_bolt)
	_bow_bar(_watch_bolt, Vector3(0.085, 0.085, 1.52), Vector3(0, 0, -1.12), steel)
	_bow_bar(_watch_bolt, Vector3(0.16, 0.15, 0.24), Vector3(0, 0, -1.91), iron)
	return root


func _draw_watch_string(tension: float) -> void:
	var pull := 0.61 * tension
	for i in _watch_strings.size():
		var side := _watch_strings[i]
		side.position.z = -0.98 + pull * 0.5
		side.scale.x = Vector2(1.2, pull).length() / 1.2
		side.rotation.y = atan2(pull, 1.2) * (-1.0 if i == 0 else 1.0)


## Тот же сигнал, что летит клиенту при настоящем выпуске болта.
## Если цель ушла до конца замаха, ни отката, ни пропажи болта не будет.
func watch_fired() -> void:
	if _watch_bow == null:
		return
	_watch_reload = Defs.WATCH_BOW_CD
	_watch_bolt.hide()
	_draw_watch_string(0.0)


func _aim_watch_bow(dt: float) -> void:
	var man := st.crew_man(s)
	if man != null and man.kind != "mage" and st.on_platform(man):
		_watch_bow.rotation.y = lerp_angle(_watch_bow.rotation.y, man.yaw - s.yaw, minf(16.0 * dt, 1.0))
	if _watch_reload <= 0.0:
		return
	_watch_reload = maxf(0.0, _watch_reload - dt)
	var elapsed := Defs.WATCH_BOW_CD - _watch_reload
	_watch_stock.position.z = 0.16 * (1.0 - smoothstep(0.0, 0.23, elapsed))
	_draw_watch_string(smoothstep(0.35, Defs.WATCH_BOW_CD, elapsed))
	_watch_bolt.visible = _watch_reload <= 0.0


func _bow_bar(parent: Node3D, size: Vector3, at: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mi.mesh = box
	mi.material_override = mat
	mi.position = at
	parent.add_child(mi)
	return mi


## Внешняя кромка в осях сегмента. wx/wz — мировое смещение наружу, в локальные оси
## его переводит обратный поворот на yaw (узел сам повернётся на s.yaw).
## Прямой поворот здесь — ошибка: на боковых стенах жаровня уходила внутрь замка.
func _pitch_local() -> Vector3:
	var wx := 0.0
	var wz := 0.0
	if absf(s.pos.x) > absf(s.pos.z):
		wx = signf(s.pos.x) * 0.9
	else:
		wz = (1.0 if s.pos.z >= 0.0 else -1.0) * 0.9
	var yaw := s.yaw
	var c := cos(yaw)
	var sn := sin(yaw)
	return Vector3(wx * c - wz * sn, Defs.WALL2_TOP, wx * sn + wz * c)


## Три языка на воротах, чтобы огонь читался с камеры над полем. Остальное — пара языков на крыше.
func _burn_spots() -> Array:
	match s.kind:
		"depot":
			return [Vector3(-0.45, 1.55, -0.5), Vector3(0.5, 0.6, 0.3)]
		"farm":
			return [Vector3(-2.2, 0.44, 0.7), Vector3(0, 0.45, -1.05), Vector3(2.4, 0.4, 0.35)]
		"gate":
			return [Vector3(-1.15, 2.95, -0.2), Vector3(0.0, 3.2, -0.15), Vector3(1.15, 2.85, -0.2)]
		"cdoor":
			return [Vector3(-0.7, 2.55, -0.1), Vector3(0.7, 2.75, -0.1)]
		"watchtower":
			return [Vector3(0.0, 5.4, 0.0), Vector3(0.35, 4.6, 0.2)]
	var wide := s.cells.size() >= 9
	var y := 3.1 if wide else 2.3
	var x := 1.1 if wide else 0.55
	return [Vector3(-x, y, 0.0), Vector3(x, y + 0.25, 0.0)]


func _process(dt: float) -> void:
	if _watch_bow != null:
		_aim_watch_bow(dt)
	if _decor_pending:
		_sync_castle_decor()
		if not _decor_pending:
			set_process(_wants_process())
	_sync_pitch(dt)
	_sync_ring()
	if _burn_light != null and _burn_root != null and _burn_root.visible:
		var flick: Dictionary = Defs.TORCH_FLICK
		_burn_phase += dt * float(flick["hz"])
		var wave := float(flick["base"]) + float(flick["a"]) * sin(_burn_phase) + float(flick["b"]) * sin(_burn_phase * float(flick["k"]))
		_burn_light.light_energy = lerpf(0.3, 2.1, UnitView.night) * maxf(wave, 0.0)
	if _soul != null and _soul.visible:
		var t := Time.get_ticks_msec() * 0.001
		_soul.position.y = 1.75 + sin(t * 1.3) * 0.16
		_soul.rotation.y = t * 0.5
		var i := 0
		for c in _soul.get_children():
			if c is Node3D and String(c.name).begins_with("shard"):
				(c as Node3D).position.y += sin(t * 2.0 + i) * 0.0025
				i += 1
		var frac := clampf(s.hp / s.max_hp, 0.0, 1.0)
		var pulse := 1.0 + (0.35 * sin(t * 9.0) if frac < 0.35 else 0.1 * sin(t * 2.0))
		_soul_light.light_energy = 2.2 * pulse
	if not _hinges.is_empty():
		var want := 0.0
		if s.alive():
			var near := false
			for h in st.heroes.values():
				var hero: GameState.Hero = h
				if hero.alive and hero.mount < 0 and Vector2(hero.pos.x - s.pos.x, hero.pos.z - s.pos.z).length() < 6.5:
					near = true
					break
			# Створки перед своими тоже, иначе отряд проходит сквозь закрытые ворота.
			if not near:
				for u in st.soldiers.values():
					var soldier: GameState.Soldier = u
					if soldier.alive and Vector2(soldier.pos.x - s.pos.x, soldier.pos.z - s.pos.z).length() < 6.5:
						near = true
						break
			if near:
				want = 1.0
		_open = move_toward(_open, want, dt * 3.0)
		for i in _hinges.size():
			var hinge: Node3D = _hinges[i]
			var dir := 1.0 if String(hinge.name).ends_with("_l") else -1.0
			hinge.rotation.y = dir * _open * 1.45
	if _weapon != null:
		if _breech != null:
			_breech.visible = st.breech == s.id
		if s.user >= 0:
			var hero: GameState.Hero = st.heroes.get(s.user)
			if hero != null:
				if s.weapon in Defs.CANNONS:
					aim_at(st.cannon_aim(s, hero.aim) - st.cannon_origin(s))
				else:
					aim_at(Vector3(hero.aim.x - s.pos.x, 0, hero.aim.z - s.pos.z))
		elif _have_aim:
			# Выстрел расчёта задаёт направление один раз: доворот идёт теми же шагами, что у героя.
			_turn_weapon(_aim_dir)
		if s.weapon in Defs.CANNONS and _arm != null and _have_aim:
			_arm.rotation.x = lerp_angle(_arm.rotation.x, asin(_aim_dir.normalized().y), 0.35)
		if _recoil > 0.0:
			var total := st.weapon_reload(_weapon_kind)
			_recoil = maxf(_recoil - dt / total, 0.0)
			if _arm != null and s.weapon in Defs.CANNONS:
				_arm.position = _arm_rest + _arm.basis.z * (0.38 * smoothstep(0.78, 1.0, _recoil))
			elif _arm != null:
				var swing := smoothstep(1.0, 0.93, _recoil) * (1.0 - smoothstep(0.75, 0.15, _recoil))
				_arm.rotation.x = -swing * 1.257
			if _recoil < 0.3:
				if _bolt != null:
					_bolt.visible = true
				if _stone != null:
					_stone.visible = true
