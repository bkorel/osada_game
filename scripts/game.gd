class_name Game
extends Node3D
## Партия: связывает правила (Sim), состояние (GameState), сеть и отрисовку.
## Режимы: solo — один игрок; host — игрок и сервер в одном окне;
## client — подключён к хосту; server — выделенный сервер без графики.

signal finished
signal pause_requested
## Лобби выбора собрало вид партии: меню убирает экран фигур.
signal entered

const _ShooterTrim := preload("res://scripts/view/shooter_trim.gd")
const _ArchlichView := preload("res://scripts/view/archlich_view.gd")
const _WaveAura := preload("res://scripts/view/wave_aura.gd")
const BerryView := preload("res://scripts/view/berry_view.gd")
const _FlierView := preload("res://scripts/view/flier_view.gd")
const _CyclopsView := preload("res://scripts/view/cyclops_view.gd")
const _DragonView := preload("res://scripts/view/dragon_view.gd")
const _CentipedeView := preload("res://scripts/view/centipede_view.gd")
const _BurrowView := preload("res://scripts/view/burrow_view.gd")
const _PhoenixView := preload("res://scripts/view/phoenix_view.gd")
const CartView := preload("res://scripts/view/cart_view.gd")
const EscortView := preload("res://scripts/view/escort_view.gd")
const MasonView := preload("res://scripts/view/mason_view.gd")
const WildView := preload("res://scripts/view/wild_view.gd")
const PowderView := preload("res://scripts/view/powder_view.gd")
const BellView := preload("res://scripts/view/lost_bell_view.gd")
const FalseFlagView := preload("res://scripts/view/false_flag_view.gd")
const TrophyView := preload("res://scripts/view/trophy_view.gd")
const DecoyView := preload("res://scripts/view/decoy_view.gd")
const OathFeather := preload("res://scripts/view/oath_feather.gd")
const DepotPlacement := preload("res://scripts/view/depot_placement.gd")
const _SoloSave := preload("res://scripts/core/solo_save.gd")
const _AutoTechniques := preload("res://scripts/core/auto_techniques.gd")

var mode := "solo"
var touch_menu_open := false
var my_id := 1
var args := {}
## Пусто — как ключи запуска: первый герой рыцарь. Экран выбора пишет модель сам.
var chosen_look := ""
## Пока лобби ждёт «В бой» друга, сим есть, а день и картинка партии не идут.
var _live := true
var _shown := false
var map: WorldMap
var st: GameState
var sim: Sim
var net: NetSession

var terrain: TerrainView
var nature: NatureView
var _berry_view: BerryView
var _escort_view: EscortView
var _mason_view: MasonView
var _wild_view: WildView
var _powder_view: PowderView
var _bell_view: BellView
var _flag_view: FalseFlagView
var _trophy_view: TrophyView
var _decoy_view: DecoyView
var _feather: OathFeather
var critters: CrittersView
var castle_torches: CastleTorchesView
var fx: Fx
var _hero_effects: HeroEffects
var _magic: MagicEffects
var _numbers: CombatNumbers
var _impacts: Array[Array] = []
var _blade_contacts := {}
var _howdah_fire := {}
var sfx: Sfx
var ambient: Ambient
var fog: FogView
var hud: Hud
var music: Music
var cam: Camera3D
var sun: DirectionalLight3D
var env: Environment
var sky_mat: ProceduralSkyMaterial

var _placement: DepotPlacement
var _structs: Array[StructView] = []
var _outer_sites: Array[StructView] = []
var _wall_combat_until := 0.0
var _heroes := {}
var _enemies := {}
var _wave_aura: _WaveAura
var _burrow_view: _BurrowView
var _ladders := {}               # участки с действующими приставными лестницами
var _soldiers := {}
var _rising := {}             # id врага, для которого rise пришёл раньше фигуры
var _shots := {}
var _arrow_glint_mesh: PlaneMesh
var _bags := {}
var _acc := 0.0
var _snap := 0.0
var _aim := Vector3.ZERO
var _swing_dir := Vector3.ZERO   # направление своей команды: в снимке есть время замаха, но нет вектора
var _cam_at := Vector3.ZERO
var _spawn_view := 0.0
var _zoom := 30.0
var _night := 0.0
var _dusk := 0.0
var _face_lock := 0.0
var _dodge := 0.0
var _dodge_dir := Vector3.ZERO
var _repair_wait := 0.0
var _wait_mouse_release := false
var _held_in_menu: Array[Key] = []
var _revive_wait := 0.0
var _hero_light: OmniLight3D
var _clock := 0.0
var _shot_done := false
var _free_cam := false
var _auto_wait := 0.0
var _ability_mouse := Vector2.INF # до движения мыши в окне приём идёт по взгляду
var _kb_aim := false            # прицел с клавиатуры: включается клавишами P и O, выключается движением мыши
var _catapult_mouse := Vector2.INF
var _look := false              # обзор: Z зажата, мышь двигает камеру, курсор захвачен
var _look_back := 0.0           # секунд до возврата камеры к герою после отпускания Z; 0 — следим
var _look_mouse := Vector2.ZERO # где был курсор до захвата, туда вернём при отпускании
var _cam_yaw := 0.0             # текущий поворот обзора, догоняет _cam_yaw_goal
var _cam_yaw_goal := 0.0        # цель поворота от X/C; текущий идёт к ней 45° за 1 с
var _yaw_back := 0.0            # секунд до плавного сброса поворота
var _aim_mark: MeshInstance3D
var _loaded_at: Dictionary[int, float] = {}  # на клиенте нет таймера орудия в снимке
var _boulder_marks: Dictionary[int, MeshInstance3D] = {}  # номер выпущенного валуна → точка удара
var _hover_ring: MeshInstance3D
var _shadow_tick := 0.0
var _frame_start_us := 0
var _frame_game_us := 0
var _frame_sim_us := 0
var _next_stall_us := 0
var _perf_frames: Array[float] = [] # мс кадров текущей секунды (ключ запуска perf)
var _perf_sec := 0.0
var _warm: Array[String] = []   # модели врагов, которые ещё не прогреты; по одной за кадр
var _perf_sim := 0.0              # суммарные мс симуляции за секунду
var _perf_sim_max := 0.0          # худший тик симуляции за секунду
var _perf_path := 0.0             # худший поиск пути своих за секунду, мс
var _victory_wait := -1.0
var _victory_result: VictoryScene.Result
var _victory_cut := false
var _victory_veil: ColorRect
var _victory_fade: Tween

# Сколько огоньков врагов одновременно бросают тень. Ближе к герою — важнее.
const ENEMY_SHADOW_LIGHTS := 4
## Чтобы огни не мигали на границе отбора, новичок должен быть на метр ближе.
const _LIGHT_MARGIN := 1.0
## Запас вокруг вьюпорта, px: фигура у кромки не щёлкает, пока камера догоняет.
const _FRAME_PAD := 160.0
## Не возвращаем стену между соседними ударами.
const _WALL_COMBAT_HOLD := 1.5


func start(p_mode: String, seed_value: int, lobby: bool = false) -> void:
	mode = p_mode
	map = WorldMap.new(seed_value)
	st = GameState.new(map)
	st.wild_layout()
	st.mason_layout()
	sim = Sim.new(st, seed_value)
	sim.require_horn_day = true
	if args.has("army2"):
		sim.fill_army2()
	elif args.has("army"):
		sim.fill_barracks(true)
	if args.has("workers6"):
		sim.fill_hut6()
	elif args.has("workers"):
		sim.fill_hut()
	if args.has("knives"):
		sim.fill_knives()
	if args.has("forge_arms"):
		var raw := String(args["forge_arms"])
		if raw == "1" or raw == "":
			sim.fill_forge_arms()
		else:
			var parts: PackedStringArray = raw.split(",")
			var sw := int(parts[0]) if parts.size() > 0 else 1
			var bw := int(parts[1]) if parts.size() > 1 else 1
			var mk := int(parts[2]) if parts.size() > 2 else 1
			sim.fill_forge_arms(sw, bw, mk)
	if args.has("crew"):
		sim.fill_crew()
	if args.has("watch"):
		sim.fill_watch()
	if args.has("siege"):
		sim.fill_siege()
	if args.has("train"):
		for s: GameState.Struct in st.structs:
			var info: Dictionary = Defs.STRUCT.get(s.kind, {})
			if not info.has("train"):
				continue
			s.built = true
			s.blocks = true
			s.hp = s.max_hp
		st.stock["wood"] = maxi(int(st.stock.get("wood", 0)), 80)
		st.stock["stone"] = maxi(int(st.stock.get("stone", 0)), 80)
		# Кристаллы — чтобы башня магов реально готовила мага на снимках/проверках.
		st.stock["crystal"] = maxi(int(st.stock.get("crystal", 0)), 12)
	if args.has("quarry"):
		sim.fill_quarry()
	if (args.has("workers") or args.has("workers6")) and args.has("quarry"):
		for s in st.structs:
			if s.kind == "hut" and s.built:
				s.mode = 1
	if args.has("mine"):
		sim.fill_mine()
	if (args.has("workers") or args.has("workers6")) and args.has("mine"):
		for s in st.structs:
			if s.kind == "hut" and s.built:
				s.mode = 3
	if args.has("northgate"):
		sim.open_gate_cuts()
	if args.has("pitch"):
		for s: GameState.Struct in st.structs:
			if s.kind == "wall":
				s.tier = 2
			elif s.kind == "barracks_bow":
				s.built = true
				s.blocks = true
				s.hp = s.max_hp
				s.tier = 2
	if args.has("day"):
		st.day = maxi(int(args["day"]), 1)
		st.berries = map.berry_sites(st.day)
	if args.has("night"):
		st.phase_left = 0.5
	if mode == "server":
		my_id = 0
		return
	my_id = 1
	var hero := sim.add_hero(1, chosen_look)
	if args.has("hero"):
		var at: PackedStringArray = String(args["hero"]).split(",")
		hero.pos = Vector3(float(at[0]), 0, float(at[1]))
		if at.size() > 2:
			_zoom = float(at[2])
	# Кадр без зависимости от состава волны: solo archlich hero=0,-31,13.
	if mode == "solo" and args.has("archlich"):
		var leader := sim.spawn_enemy("archlich", Vector3(0, 0, -40))
		leader.cd = 0.0
		for side in [-1, 1]:
			var guard := sim.spawn_enemy("cursed_archer" if side < 0 else "cursed_swordsman", Vector3(side * 3, 0, -37))
			guard.risen = true
	if mode == "solo" and args.get("auto") in ["broodmother", "broodmother_fire"]:
		_brood_scene(hero)
	# «Ждать друга»: порт уже слушает, фазу дня не запускаем, пока друг не нажмёт «В бой».
	if lobby:
		_live = false
		return
	_build_view()


## Движение при рывке и выбор оружия ведёт местный игрок, их нет в Sim.
const _LOCAL_FIELDS := ["_aim", "_kb_aim", "_swing_dir", "_dodge", "_dodge_dir", "_face_lock",
	"_auto_wait", "_repair_wait", "_night", "_dusk", "_zoom", "_cam_yaw", "_cam_yaw_goal", "_yaw_back"]


func _save_dawn() -> void:
	var save := _SoloSave.new()
	if not save.can_write(sim, mode) or net != null:
		return
	var local := {
		"known": fog.explored(), "auto": hud.abilities.auto_mask, "ranged": hud.ranged_primary,
		"target": hud.plan.target.id if hud.plan.target != null else -1,
		"journal": hud.journal.bookmark(st.heroes[my_id]),
	}
	for key in _LOCAL_FIELDS:
		local[key] = get(key)
	hud.toast("Игра сохранена" if save.write(sim, mode, local) else "Не удалось сохранить игру")


func resume_solo(saved: Sim, local: Dictionary) -> void:
	mode = "solo"
	my_id = 1
	sim = saved
	st = sim.st
	map = st.map
	for key in _LOCAL_FIELDS:
		if typeof(local.get(key)) == typeof(get(key)):
			set(key, local[key])
	# Как при позднем входе, трава сеется на исходных склонах, затем выгорает в воронках.
	if not st.craters.is_empty():
		_prepare_terrain(WorldMap.new(map.seed_value))
	_build_view(local)
	hud.ranged_primary = local.ranged
	hud._refresh_primary()
	hud.abilities.auto_mask = local.auto
	hud.journal.restore_bookmark(local.get("journal", []))
	var target := int(local.target)
	if target >= 0 and target < st.structs.size():
		hud.plan.target = st.structs[target]
		hud.plan._building = not hud.plan.target.built
		hud.plan._update_hint()
	for shot: GameState.Shot in st.shots.values():
		if shot.kind == "boulder" and shot.owner == my_id and not shot.foe:
			_mark_boulder(shot.id, shot.to)
	hud.dawn()


func start_client(full: Dictionary, id: int, lobby: bool = false) -> void:
	mode = "client"
	my_id = id
	map = WorldMap.new(int(full["seed"]))
	st = GameState.new(map)
	# Склоны влияют на посев и следующие выборы генератора. У хоста трава
	# выросла до первой воронки, а распаковка уже изменит высоты.
	_prepare_terrain()
	st.unpack_full(full)
	if lobby:
		_live = false
		return
	_build_view()


## Друг нажал «В бой»: день идёт, оба входят в партию.
## Если партия уже на экране (ключ host), только пускаем ждущего друга.
func begin_match() -> void:
	if mode == "server":
		if net != null:
			net.rpc("match_begin")
		return
	if _shown:
		if net != null and mode == "host":
			net.rpc("match_begin")
		return
	_live = true
	_build_view()
	entered.emit()
	if net != null and mode == "host":
		net.rpc("match_begin")


# ---------- сборка сцены ----------

## Начальная расстановка и новые постройки из событий хоста сохраняют индексы GameState.
func _append_struct_views() -> void:
	while _structs.size() < st.structs.size():
		var s := st.structs[_structs.size()]
		var view := StructView.new()
		add_child(view)
		view.setup(s, st, fx)
		_structs.append(view)
		if s.kind == "rwall" and not s.built:
			_outer_sites.append(view)
		elif s.kind == "rwall":
			_clear_moat(s)


func _clear_moat(wall: GameState.Struct) -> void:
	if wall.built and wall.tier >= 2 and terrain.sync_moat(st, wall):
		nature.clear_moat()


func _prepare_terrain(before: WorldMap = null) -> void:
	terrain = TerrainView.new()
	terrain.hide()  # Клиент ещё может выбирать героя.
	add_child(terrain)
	terrain.prepare_grass(before if before != null else map)
	terrain.map = map


func _build_view(local: Dictionary = {}) -> void:
	_ShooterTrim.prepare()
	env = Environment.new()
	sky_mat = ProceduralSkyMaterial.new()
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_white = 6.0
	env.glow_intensity = 0.4
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.3
	GfxSettings.apply_environment(env)
	env.fog_enabled = true
	env.fog_sky_affect = 0.2
	env.adjustment_enabled = true
	env.ambient_light_color = Color(0.34, 0.46, 0.78)
	var world := WorldEnvironment.new()
	world.environment = env
	add_child(world)
	sun = DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.directional_shadow_split_1 = 0.12
	sun.directional_shadow_split_2 = 0.3
	sun.directional_shadow_split_3 = 0.6
	GfxSettings.apply_sun(sun)
	add_child(sun)
	cam = Camera3D.new()
	cam.fov = 40.0
	cam.near = 0.5
	cam.far = 420.0
	cam.current = true
	add_child(cam)

	if terrain == null:
		_prepare_terrain()
	terrain.build_ground(st.craters)
	terrain.show()
	fx = Fx.new()
	fx.ground = st.ground
	add_child(fx)
	_hero_effects = HeroEffects.new()
	add_child(_hero_effects)
	_magic = MagicEffects.new()
	add_child(_magic)
	_numbers = CombatNumbers.new()
	add_child(_numbers)
	nature = NatureView.new()
	add_child(nature)
	nature.build(st, fx)
	_berry_view = BerryView.new()
	add_child(_berry_view)
	_escort_view = EscortView.new(self)
	st.mason_layout()
	_mason_view = MasonView.new()
	add_child(_mason_view)
	_flag_view = FalseFlagView.new()
	add_child(_flag_view)
	_wild_view = WildView.new()
	add_child(_wild_view)
	critters = CrittersView.new()
	add_child(critters)
	critters.build(st)
	castle_torches = CastleTorchesView.new()
	add_child(castle_torches)
	_append_struct_views()
	fog = FogView.new()
	fx.seen = fog.seen
	_magic.ground = st.ground
	_magic.seen = fog.seen
	add_child(fog)
	fog.setup(terrain.noise_tex, cam, local.get("known", PackedByteArray()))
	nature.fog = fog
	_prepare_arrow()
	UnitView.bind_fog(fog)
	fog.reveal_all = args.has("reveal")
	castle_torches.build(st, fog)
	hud = Hud.new()
	add_child(hud)
	hud.setup(st, fog, my_id, OS.has_feature("android") or args.has("touch"))
	if hud.touch:
		hud.touch.network_game = mode != "solo"
		hud.touch.action.connect(_touch_action)
		hud.touch.field.connect(_touch_field)
		hud.touch.pan.connect(_touch_pan)
		hud.touch.pinch.connect(_touch_pinch)
		get_window().focus_exited.connect(hud.touch.reset)
		hud.choice_closed.connect(hud.touch.reset)
		hud.plan.touch_command.connect(_cmd)
	hud.in_close_combat = _wall_in_combat
	_numbers.panels = hud.number_panels()
	hud.hero_rects = _numbers.hero_rects
	if args.has("plan"):
		hud.plan.open_plan()
	get_window().focus_exited.connect(hud.plan.hide)
	get_window().mouse_exited.connect(_clear_ability_mouse)
	hud.weapon_chosen.connect(func(kind: String, tower_id: int) -> void:
		_cmd(["weapon", kind, tower_id]))
	hud.growth_requested.connect(_cmd)
	hud.journal.requested.connect(_cmd)
	hud.spell_requested.connect(_select_spell)
	hud.abilities.dash_requested.connect(_shield_dash)
	hud.army_requested.connect(_cmd)
	hud.choice_closed.connect(func() -> void:
		if _placement != null:
			_placement.hide()
			_placement.queue_free()
			_placement = null
			var h: GameState.Hero = st.heroes.get(my_id)
			if h != null:
				_cam_at = h.pos
		# Удержание не должно превращаться в шаг, удар или рывок после Esc.
		for code: Key in [KEY_W, KEY_A, KEY_S, KEY_D, KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT, KEY_P, KEY_O, KEY_SPACE, KEY_R, KEY_E]:
			if Input.is_physical_key_pressed(code) and code not in _held_in_menu:
				_held_in_menu.append(code)
		_wait_mouse_release = Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) or Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT))
	hud.restart_pressed.connect(func() -> void: finished.emit())
	_hero_light = OmniLight3D.new()
	_hero_light.light_color = Color(1.0, 0.75, 0.45)
	_hero_light.omni_range = 13.0
	_hero_light.light_energy = 0.0
	_hero_light.shadow_enabled = false
	add_child(_hero_light)
	_aim_mark = _make_aim_mark()
	_aim_mark.visible = false
	# Кольцо на земле, не подмена материала фигуры: без записи в трафарет
	# силуэт сквозь стену закрыл бы всю модель.
	_hover_ring = MeshInstance3D.new()
	_hover_ring.mesh = ImmediateMesh.new()
	var hover_mat := StandardMaterial3D.new()
	hover_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hover_mat.albedo_color = Color(1.0, 0.84, 0.32)
	hover_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_hover_ring.material_override = hover_mat
	_hover_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_hover_ring.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_hover_ring.visible = false
	add_child(_hover_ring)
	var me: GameState.Hero = st.heroes.get(my_id)
	_cam_at = me.pos if me != null else Defs.HERO_SPAWN
	if local.is_empty() and me != null and me.pos.distance_to(Defs.HERO_SPAWN) < 2.0 and not args.has("cam") and not args.has("yaw"):
		_spawn_view = 1.0
	_update_light(100.0 if local.is_empty() else 0.0)
	if local.is_empty() and not st.is_night():
		var first := "Собери дерево и камень, укрепи замок. Ночью придёт орда."
		var hint: String = first if st.day == 1 else "Дневник  ·  [J]  " + Chronicle.TITLES[Chronicle.chapter(st.day)]
		if st.day > Defs.NIGHTS:
			hint = Defs.rank_note(Defs.wave_rank(st.day))
		hud.banner("День %d" % st.day, hint, 6.0)
	if args.has("cam"):
		var parts: PackedStringArray = String(args["cam"]).split(",")
		_free_cam = true
		_cam_at = Vector3(float(parts[0]), 0, float(parts[1]))
		_zoom = float(parts[2]) if parts.size() > 2 else 30.0
	if args.has("yaw"):
		# Проверка поворота обзора (X/C) кадром: yaw=45 — как после одного нажатия.
		_cam_yaw = deg_to_rad(float(args["yaw"]))
		_cam_yaw_goal = _cam_yaw
		_yaw_back = 1000.0
	apply_gfx()
	# Прогрев моделей врагов: по одной за кадр в _process, иначе первый выход
	# нового вида в ночной волне встаёт кадром на загрузку glb.
	for kind in Defs.ENEMIES:
		if kind in ["cursed_swordsman", "cursed_archer"]:
			_warm.append(Models.soldier_model(String(kind).trim_prefix("cursed_")))
		elif kind != "archlich": # lich уже в списке
			_warm.append(kind)
	_warm.append("skeleton_archer")
	_warm.append("vurdalak_wolf")
	_warm.append("vampire_bat")
	# Рестайлинг Некрополиса от Meshy: если не зайдёт, убрать этот блок и правку в _enemy_model.
	for kind in ["skeleton", "skel_archer", "necromancer", "vampire"]:
		_warm.append("restyle_necro/" + kind + "_meshy")
	_warm.append("restyle_necro/vampire_bat_meshy")
	_warm.append("restyle_necro/griffin_meshy")
	_warm.append("restyle_necro/dragon_meshy")
	_warm.append("restyle_necro/ice_dragon_meshy")
	_warm.append("restyle_necro/mage_meshy")
	_warm.append("restyle_necro/dark_mage_meshy")
	_warm.append("restyle_necro/worker_meshy")
	_warm.append("ogre_afk")
	_warm.append("restyle_necro/cyclops_meshy")
	sfx = Sfx.new()
	sfx.st = st
	sfx.hear_id = my_id
	sfx.seen = fog.seen
	add_child(sfx)
	ambient = Ambient.new()
	ambient.name = "Ambient"
	add_child(ambient)
	ambient.start(st, my_id, st.phase)
	music = Music.new()
	music.name = "Music"
	add_child(music)
	music.start(st.phase, st.wave_faction)
	# Маска и камера до первого синхрона: иначе все фигуры один кадр считаются за кадром.
	_update_camera(0.0)
	_update_fog(0.0)
	terrain.tick_water(_clock, cam, fog, _night)
	_shown = true
	# При позднем входе исход уже в полном снимке, повторного события over не будет.
	if st.over != "":
		_show_end()

## Поле уже на экране, а симуляция ещё не шагнула.
## Ключ pause ставит дерево на паузу сразу после сборки, и _process не придёт:
## героя, камеру, туман и подписи ставим здесь, без хода партии.
func ready_view() -> void:
	if st == null or cam == null:
		return
	# Пауза не получает _process: камера и маска должны уже быть, иначе герой спрячется.
	_update_camera(0.0)
	_update_fog(0.0)
	_sync_heroes(0.0)
	_sync_enemies(0.0)
	_sync_soldiers(0.0)
	_escort_view.sync(0.0)
	_wild_view.sync(st, st.heroes.get(my_id), fog, 0.0)
	_flag_view.sync(st, fog)
	_sync_trophy(0.0)
	_sync_decoy()
	_sync_feather()
	_sync_shots(0.0)
	_sync_hero_effects(0.0)
	_sync_bags()
	_sync_burn()
	_preview_outer_wall()
	if hud != null:
		hud._process(0.0)
		if hud.minimap != null:
			hud.minimap._process(0.0)


# ---------- кадр ----------

## Кадр уже нарисованного вьюпорта в png и выход. tail дописывается в строку «СНИМОК».
## Меню зовёт то же самое: второй копии снимка нет.
static func save_shot(from: Node, path: String, tail: String = "") -> void:
	await RenderingServer.frame_post_draw
	from.get_viewport().get_texture().get_image().save_png(path)
	print("СНИМОК ", path, "  кадров/с: ", Engine.get_frames_per_second(), tail)
	from.get_tree().quit()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_frame_start_us = 0
		if hud != null and hud.touch != null:
			hud.touch.reset()


## В обычном запуске оставляем в журнале только заметные задержки.
## Интервал между началами кадров включает и ожидание вывода картинки.
func _watch_frame() -> void:
	var now := Time.get_ticks_usec()
	var elapsed := now - _frame_start_us
	if _frame_start_us > 0 and elapsed >= 50000 and _clock > 2.0 and now >= _next_stall_us and get_window().has_focus():
		_next_stall_us = now + 1000000
		print("ДОЛГИЙ КАДР t=%.2f день=%d фаза=%s режим=%s графика=%d кадр=%.1f мс Game=%.1f из них сим=%.1f врагов=%d своих=%d снарядов=%d" % [
			_clock, st.day, st.phase, mode, GfxSettings.level, elapsed / 1000.0, _frame_game_us / 1000.0,
			_frame_sim_us / 1000.0, st.enemies.size(), st.soldiers.size(), st.shots.size()])
	_frame_start_us = now


## Ключ запуска perf: раз в секунду печатает статистику длины кадра,
## а кадры длиннее 33 мс — сразу отдельной строкой, чтобы поймать всплески.
func _perf(dt: float) -> void:
	var ms := dt * 1000.0
	if ms > 33.0:
		print("ВСПЛЕСК t=%.1f кадр=%.0f мс врагов=%d фаза=%s" % [_clock, ms, st.enemies.size(), st.phase])
	_perf_frames.append(ms)
	_perf_sec += dt
	if _perf_sec >= 1.0:
		_perf_frames.sort()
		var avg := 0.0
		for f in _perf_frames:
			avg += f
		avg /= _perf_frames.size()
		var p95: float = _perf_frames[mini(int(_perf_frames.size() * 0.95), _perf_frames.size() - 1)]
		var wood_ms := 0.0
		var path_ms := _perf_path
		if sim != null:
			wood_ms = sim._us_wood / 1000.0
			sim._us_wood = 0
			path_ms = maxf(path_ms, sim._us_path / 1000.0)
			sim._us_path = 0
		print("PERF t=%.0f кадров=%d ср=%.1f п95=%.1f худший=%.1f сим_ср=%.1f сим_худший=%.1f лес=%.1f путь=%.1f врагов=%d фаза=%s" % [_clock, _perf_frames.size(), avg, p95, _perf_frames[-1], _perf_sim / _perf_frames.size(), _perf_sim_max, wood_ms, path_ms, st.enemies.size(), st.phase])
		_perf_frames.clear()
		_perf_sec = 0.0
		_perf_sim = 0.0
		_perf_sim_max = 0.0
		_perf_path = 0.0


func _process(dt: float) -> void:
	if st == null:
		return
	if mode == "server":
		if _live and st.heroes.size() > 0:
			_tick_sim(dt)
		return
	# Лобби: слушать можно, а день и поле не запускаются, пока друг не нажмёт «В бой».
	if not _shown or not _live:
		return
	_watch_frame()
	_clock += dt
	if not _warm.is_empty():
		# У сборных моделей основное время при первом появлении уходит на сетку.
		match _warm[0]:
			"broodmother":
				Models.BroodView.prime()
			"centipede":
				CentipedeMesh.prime()
			"phoenix":
				_PhoenixView.prime()
			_:
				Models.scene(_warm[0])
		_warm.remove_at(0)
	if args.has("perf"):
		_perf(dt)
	_input_frame(dt)
	if hud.touch:
		hud.touch.next_frame()
	if args.has("auto"):
		_auto()
	if sim != null:
		var sim_t0 := Time.get_ticks_usec()
		_tick_sim(dt)
		_frame_sim_us = Time.get_ticks_usec() - sim_t0
		_perf_sim += _frame_sim_us / 1000.0
		_perf_sim_max = maxf(_perf_sim_max, _frame_sim_us / 1000.0)
		_perf_path = maxf(_perf_path, sim._us_path / 1000.0)
	_finish_impacts()
	_sync_heroes(dt)
	_sync_enemies(dt)
	_sync_soldiers(dt)
	# Удара, шага и крыла в fx нет: они уже в снимке фигур.
	if sfx != null:
		sfx.tick_voices(_heroes, dt)
	_sync_shots(dt)
	_sync_bags()
	_update_camera(dt)
	_update_fog(dt)
	terrain.tick_water(_clock, cam, fog, _night)
	_escort_view.sync(dt)
	_mason_view.sync(st, fog)
	_wild_view.sync(st, st.heroes.get(my_id), fog, dt)
	_flag_view.sync(st, fog)
	_sync_trophy(dt)
	if _bell_view == null and (not st.bell_tags.is_empty() or not st.bell_names.is_empty()):
		_bell_view = BellView.new()
		add_child(_bell_view)
	if _bell_view != null:
		_bell_view.sync(st, fog, _clock, st.heroes.get(my_id))
	_sync_decoy()
	_sync_feather()
	_berry_view.sync(st.berries, fog)
	if st.over == "":
		_sync_hero_effects(dt)
		_numbers.advance(dt, cam, _heroes, fog, _soldiers, _enemies)
	elif _numbers.visible:
		_numbers.hide()
		_hero_effects.hide()
		# Метки на поле могут появиться в том же кадре, что и итог партии.
		_hide_world_hints.call_deferred()
	_sync_burn()
	_preview_outer_wall()
	_preview_yards()
	_update_light(dt)
	_update_enemy_shadows(dt)
	if st.over == "":
		_update_hover()
	_watch_victory(dt)
	_frame_game_us = Time.get_ticks_usec() - _frame_start_us
	if args.has("nettest") and not _shot_done and _clock >= 9.0:
		_shot_done = true
		var me: GameState.Hero = st.heroes.get(my_id)
		var broken := 0
		for s in st.structs:
			if s.breakable() and s.built and s.hp < s.max_hp:
				broken += 1
		var troops := 0
		for u in st.soldiers.values():
			if u.alive:
				troops += 1
		print("NETTEST режим=%s мой_id=%d героев=%d врагов=%d солдат=%d фаза=%s день=%d осталось_врагов=%d повреждено_строений=%d мой_герой=%s" % [mode, my_id, st.heroes.size(), st.enemies.size(), troops, st.phase, st.day, st.wave_left, broken, "есть" if me != null else "нет"])
		get_tree().quit()
	if args.has("shot") and not _shot_done and _clock >= float(args.get("at", "3")):
		_shot_done = true
		await save_shot(self, String(args["shot"]), "  врагов: %d" % st.enemies.size())


## solo auto=broodmother night day=10 — обычное управление, огонь уже на мече.
func _brood_scene(hero: GameState.Hero) -> void:
	hero.pos = Vector3(2, st.ground(2, 40), 40)
	hero.enchant = "fire"
	sim.fill_barracks()
	for guard: GameState.Soldier in st.soldiers.values():
		if guard.kind == "commander":
			guard.pos = Vector3(0, st.ground(0, 40), 40)
			break
	sim.spawn_enemy("broodmother", Vector3(-5, 0, 37))


## auto=mason|mason_book|mason_roof|mason_moat — только одиночный кадр.
func _mason_shot(h: GameState.Hero, what: String) -> void:
	if st.mason.sites.is_empty():
		return
	for i in 5:
		if i == 2:
			for part in range(1, 4):
				h.pos = MasonQuest.rope_tip(st, part)
				MasonQuest.tick(sim)
			if what in ["mason", "mason_book"]:
				h.pos = st.mason.sites[2] + Vector3.LEFT * 0.8
				return
		var row := st.mason_entry(h)
		if row.actions.is_empty():
			return
		h.pos = row.target
		sim.command(h.id, row.actions[0].cmd)
	for s: GameState.Struct in st.structs:
		var roof := what == "mason_roof"
		if roof and s.kind != "infirmary":
			continue
		if not roof and (s.kind != "rwall" or s.pos.z != Defs.RING or s.pos.x < 0):
			continue
		s.built = true
		if not roof:
			s.tier = 3
		sim._struct_changed(s)
		h.pos = s.pos + (Vector3.BACK * 4 if roof else Vector3.FORWARD * 2)
		var row := st.mason_entry(h)
		if not row.actions.is_empty():
			sim.command(h.id, row.actions[0].cmd)
		return


## Сценарий без игрока — только для проверочных снимков (ключ auto=catapult|ballista|yard_cannon|chop|mine|fight|keys|horn|die).
func _auto() -> void:
	var h: GameState.Hero = st.heroes.get(my_id)
	if h == null or sim == null:
		return
	var what := String(args["auto"])
	if what in ["mason", "mason_book", "mason_roof", "mason_moat"] and mode == "solo" and args.has("shot"):
		if st.mason.step == 0:
			_mason_shot(h, what)
		elif what == "mason_book" and _clock > 1.0 and not hud.journal.visible:
			hud.open_journal()
		return
	if what == "tusk_breech" and mode == "solo" and args.has("shot"):
		if not st.cannon_unlocked:
			sim._emit(["cannon_unlocked", true])
			sim._emit(["stock", st.stock.merged({"wood": 200, "stone": 200, "iron": 100}, true)])
			h.pos = Vector3(-9, 0, 15)
			sim.command(my_id, ["yard", -1, h.pos])
			Sim.CopperBreech.recover(sim)
			h.pos = Vector3(5, 0, 17)
			if args.has("plan"):
				hud.plan.pin(CastlePlan.FIELD.get_center())
				hud.plan.command_at(CastlePlan.ORIGIN + Vector2(5, 17) * CastlePlan.SCALE)
			else:
				sim.command(my_id, ["yard", -2, h.pos])
				if args.has("field"):
					sim.command(my_id, ["breech", st.structs.size() - 1])
		elif args.has("plan"):
			hud.plan.show()
		return
	if what in ["lost_bell", "bell_tree"] and mode == "solo" and args.has("shot"):
		var memorial := what == "bell_tree"
		if not has_meta("bell_demo"):
			set_meta("bell_demo", true)
			h.pos = Vector3(0, st.ground(0, 40), 40)
			for yard: GameState.Struct in st.structs:
				if yard.kind == "barracks_sword" or (memorial and yard.kind == "infirmary"):
					yard.built = true
					yard.hp = yard.max_hp
					yard.blocks = true
					sim._struct_changed(yard)
			if memorial:
				h.pos = st.bell_point() + Vector3.RIGHT * 4
			for i in 2:
				var u := sim._spawn_soldier(st.sword_barracks(), "swordsman")
				u.pos = h.pos + Vector3(1.5 + i * 4, 0, 0) if not memorial else h.pos + Vector3.BACK * i
				sim._earn_xp(u, Defs.VETERAN_XP)
				sim._damage_soldier(u, u.hp)
		if memorial and _clock > 1.0 and h.pos.distance_to(st.bell_point()) > 2.2:
			h.pos = h.pos.move_toward(st.bell_point(), 0.08)
		if memorial or _clock > 2.0:
			var action := st.bell_action(h)
			if action.has("cmd"):
				_cmd(action.cmd)
		if memorial and _clock > 2.5 and st.day == 1 and not st.is_night():
			sim._start_night()
			st.night_time = Defs.NIGHT_MAX
		return
	if what == "yard_cannon" and mode == "solo" and args.has("shot"):
		if not st.cannon_unlocked:
			sim._emit(["cannon_unlocked", true])
			sim._emit(["stock", st.stock.merged(Defs.GUN_COST, true)])
			h.pos = Vector3(-9, 0, 15)
			sim.command(my_id, ["yard", -1, h.pos])
			if args.has("plan"):
				hud.plan.pin(CastlePlan.CANNON.get_center())
				hud.plan.command_at(CastlePlan.ORIGIN + Vector2(9, 15) * CastlePlan.SCALE)
		elif args.has("plan"):
			hud.plan.show()
		elif not args.has("cam") and _clock > 0.5:
			if h.mount < 0:
				sim.command(my_id, ["use"])
			_aim = Vector3(-9, 0, 27)
			h.aim = _aim
			hud.crossbow_cursor = cam.unproject_position(_aim)
			if _clock > 1.5 and _clock < 2.0:
				sim.command(my_id, ["fire", _aim])
		return
	if what == "broodmother_fire" and mode == "solo" and _clock >= 5.4 and not has_meta("web_burn"):
		set_meta("web_burn", true)
		sim.command(my_id, ["atk", Vector3.LEFT])
	elif what == "catapult" or what == "ballista":
		var tower_x := 4.0 if what == "catapult" else -4.0
		if h.mount < 0 and _clock > 0.5:
			h.pos = Vector3(tower_x, 0, 20.0)
			sim.command(my_id, ["use"])
		elif h.mount >= 0:
			var target := Vector3(tower_x * 0.6, 0, 46.0)
			for e in st.enemies.values():
				var enemy: GameState.Enemy = e
				if enemy.alive and enemy.camp < 0 and enemy.pos.z > 30.0:
					target = enemy.pos
					break
			# На дневном проверочном кадре после выстрела переводим прицел с дороги на свою стену.
			if what == "catapult" and st.phase == "day" and st.structs[h.mount].cd > 0.0:
				target = Vector3(14, 0, Defs.WALL)
			_aim = target
			h.aim = target
			sim.command(my_id, ["fire", target])
	elif what == "chop" or what == "mine":
		var tree: GameState.ResNode = null
		for n in st.nodes:
			if n.left > 0 and n.kind == ("tree" if what == "chop" else "rock") and (tree == null or n.pos.distance_to(Vector3(0, 0, 40)) < tree.pos.distance_to(Vector3(0, 0, 40))):
				tree = n
		if tree != null:
			h.pos = tree.pos + Vector3(1.6, 0, 0.6)
			_free_cam = false
			var dir := Vector3(-1, 0, -0.3).normalized()
			hud.gather_dir = dir
			sim.command(my_id, ["atk", dir])
	elif what == "keys":
		# нажимаем P, потом O так же, как это сделала бы клавиатура
		for item in [[KEY_P, 1.0, 1.5], [KEY_O, 2.0, 2.5]]:
			var ev := InputEventKey.new()
			ev.physical_keycode = item[0]
			ev.keycode = item[0]
			ev.pressed = _clock > float(item[1]) and _clock < float(item[2])
			if ev.pressed != Input.is_physical_key_pressed(item[0]):
				Input.parse_input_event(ev)
		if _clock > 3.0 and not has_meta("keys_said"):
			set_meta("keys_said", true)
			print("КЛАВИШИ действий героя: %d (ждём не меньше 2: удары по P и выстрел по O), прицел с клавиатуры: %s" % [h.act_seq, _kb_aim])
	elif what == "fight":
		h.pos = Vector3(0, 0, 31.0)
		sim.command(my_id, ["atk", Vector3(0, 0, 1)])
		h.hp = h.max_hp
	elif what == "horn":
		# Один раз через две секунды — для снимка перехода от рога.
		if _clock >= 2.0 and not has_meta("horn_done"):
			set_meta("horn_done", true)
			_press_horn()
	elif what == "die":
		# Гибель через секунду после старта и ещё раз через секунду после первого возрождения.
		if not has_meta("die_n"):
			set_meta("die_n", 0)
			set_meta("die_said", 0)
			set_meta("die_alive", true)
			set_meta("die_back", -1.0)
		var deaths := int(get_meta("die_n"))
		var said := int(get_meta("die_said"))
		if deaths == 0 and _clock >= 1.0 and h.alive:
			sim._damage_hero(h, h.hp)
			deaths = 1
			set_meta("die_n", deaths)
		var was_alive := bool(get_meta("die_alive"))
		if h.alive and not was_alive:
			set_meta("die_back", _clock)
		var back := float(get_meta("die_back"))
		if said < 2 and back >= 0.0 and _clock >= back + 1.0:
			said += 1
			set_meta("die_said", said)
			var got: Variant = _heroes.get(my_id)
			var here := is_instance_valid(got)
			var shown := false
			var lying := false
			var dist := -1.0
			if here:
				var figure: UnitView = got
				shown = figure.visible
				lying = figure.is_dead()
				dist = figure.position.distance_to(h.pos)
			print("ВОЗРОЖДЕНИЕ %d: фигура есть=%s, видима=%s, лежит=%s, до героя %.1f м" % [said, here, shown, lying, dist])
			set_meta("die_back", -1.0)
		if deaths == 1 and said >= 1 and h.alive:
			sim._damage_hero(h, h.hp)
			set_meta("die_n", 2)
		set_meta("die_alive", h.alive)


func continue_siege() -> void:
	if sim != null and mode in ["solo", "host"] and _victory_cut and st.over == "victory":
		# Возобновляем тем же путём, что обычный рассвет, включая отправку событий.
		_tick_sim(Defs.TICK, true)


func _tick_sim(dt: float, after_victory := false) -> void:
	# Долг не больше двух шагов: иначе один поиск залежи ставит в тот же кадр ещё несколько.
	_acc = minf(_acc + dt, Defs.TICK_DEBT)
	while _acc >= Defs.TICK:
		_acc -= Defs.TICK
		var day := st.day
		if after_victory:
			after_victory = false
			if not sim.continue_siege():
				return
		else:
			sim.tick(Defs.TICK)
		if not sim.events.is_empty():
			var evs := sim.events.duplicate()
			sim.events.clear()
			if net != null:
				net.send_events(evs)
			if mode != "server":
				_show_events(evs, false)
		# После всех действий тика. Рог тоже шлёт дневную фазу, но номер дня не меняет.
		if st.day != day and mode == "solo" and not args.has("shot") and not args.has("auto"):
			_save_dawn()
	if net != null:
		_snap -= dt
		if _snap <= 0.0:
			_snap = NetSession.SNAP_EVERY
			for packet in st.pack_dynamic():
				net.send_snapshot(packet)


func net_events(evs: Array) -> void:
	_show_events(evs, true)


func _show_events(evs: Array, remote: bool) -> void:
	for i in evs.size():
		var ev: Array = evs[i]
		if remote:
			st.apply(ev)
		var following: Array = evs[i + 1] if i + 1 < evs.size() else []
		_on_event(ev, following)


func net_snapshot(data: Array) -> void:
	st.unpack_dynamic(data, my_id)


func _cmd(cmd: Array) -> void:
	if sim != null:
		sim.command(my_id, cmd)
	elif net != null:
		net.send_command(cmd)


# ---------- управление ----------

func _press_horn() -> void:
	var cmd: Array = st.horn_offer(my_id).cmd
	if not cmd.is_empty():
		_cmd(cmd)


func _key(code: Key) -> bool:
	if touch_menu_open:
		return false
	if hud.touch and hud.touch.held(code):
		return true
	return code not in _held_in_menu and Input.is_physical_key_pressed(code)


func _clear_ability_mouse() -> void:
	_ability_mouse = Vector2.INF


func _movement_input() -> Vector3:
	var arrows := not hud.choice_open()
	var dir := Vector3.ZERO
	if hud.touch:
		dir = Vector3(hud.touch.move_dir.x, 0, hud.touch.move_dir.y)
	if _key(KEY_W) or (arrows and _key(KEY_UP)):
		dir.z -= 1.0
	if _key(KEY_S) or (arrows and _key(KEY_DOWN)):
		dir.z += 1.0
	if _key(KEY_A) or (arrows and _key(KEY_LEFT)):
		dir.x -= 1.0
	if _key(KEY_D) or (arrows and _key(KEY_RIGHT)):
		dir.x += 1.0
	return dir.normalized().rotated(Vector3.UP, _cam_yaw)


func _shield_dash() -> void:
	_cast_ability(2, Vector2.INF, false)


func _select_spell() -> void:
	var h: GameState.Hero = st.heroes.get(my_id)
	if h == null or hud.choice_open() or st.over != "":
		return
	if hud.abilities.selected == 4:
		hud.abilities.selected = 0
	elif st.can_cast_spell(h):
		hud.abilities.selected = 4
		_kb_aim = false
		_ability_mouse = get_viewport().get_mouse_position()
	elif h.spell != "" and st.phase != "night":
		hud.toast("Заклинание можно применить ночью")


func _cast_spell(mouse: Vector2) -> void:
	var h: GameState.Hero = st.heroes.get(my_id)
	if h == null or not st.can_cast_spell(h):
		hud.abilities.selected = 0
		return
	if _look or hud.over_panel(mouse) or not get_viewport().get_visible_rect().has_point(mouse):
		return
	var point: Variant = terrain.pick(cam.project_ray_origin(mouse), cam.project_ray_normal(mouse))
	if point == null or not st.spell_target_visible(point):
		hud.toast("Выбери видимый участок земли")
		return
	hud.abilities.selected = 0
	_auto_wait = Defs.ABILITY_LOCK
	_cmd(["spell", point, st.day])


func _cast_ability(slot: int, mouse: Vector2, click: bool) -> void:
	var h: GameState.Hero = st.heroes.get(my_id)
	if h == null or st.over != "" or not HeroTechniques.ready(h, slot):
		return
	var point: Variant = null
	if slot == 2 and h.look != "hero_red":
		hud.abilities.selected = 0
		# Угол разворота догоняет шаг и во время удара смотрит на врага.
		var dir := _movement_input()
		if dir == Vector3.ZERO:
			hud.toast("Для рывка начни движение")
			return
		point = h.pos + dir * Defs.SHIELD_RANGE
	elif not _look and not _kb_aim and get_viewport().get_visible_rect().has_point(mouse) and not hud.over_panel(mouse):
		point = _combat_point(mouse)
	if point == null:
		if click:
			return
		var forward := Vector3(-sin(h.yaw), 0, -cos(h.yaw))
		point = h.pos + forward * Defs.BOLT_RANGE
		point.y = st.ground(point.x, point.z)
	hud.abilities.selected = 0
	_auto_wait = Defs.ABILITY_LOCK
	_cmd(["ability", slot, point])


## Выбор остаётся личным. Хост проверяет тот же запрос, что и при нажатии 1–3.
func _auto_ability(h: GameState.Hero, dt: float, movement: Vector3 = Vector3.ZERO) -> void:
	_auto_wait = maxf(0.0, _auto_wait - dt)
	var mask := hud.abilities.auto_mask
	if mask == 0 or _auto_wait > 0.0 or hud.abilities.selected != 0 or _dodge > 0.0:
		return
	if h.mount >= 0 or _key(KEY_SPACE) or _key(KEY_E) or _key(KEY_R):
		return
	# Не сканируем толпу каждый кадр и не повторяем заявку между сетевыми снимками.
	_auto_wait = 0.12
	var ready := false
	for i in 3:
		if mask & (1 << i) and HeroTechniques.ready(h, i + 1):
			ready = true
			break
	if not ready:
		return
	var targets: Array[GameState.Enemy] = []
	for e: GameState.Enemy in st.enemies.values():
		if e.alive and fog.seen(e.pos.x, e.pos.z):
			targets.append(e)
	var cmd := _AutoTechniques.choose(st, h, mask, targets, movement)
	if not cmd.is_empty():
		_auto_wait = Defs.ABILITY_LOCK
		_cmd(cmd)


## Луч сквозь дозорного попадает в землю на несколько метров дальше вышки.
## Для выстрела по фигуре нужен её центр в плане. Высоту подбирает сама симуляция.
func _combat_point(mouse: Vector2) -> Variant:
	var origin := cam.project_ray_origin(mouse)
	var dir := cam.project_ray_normal(mouse)
	var hit: Variant = terrain.pick(origin, dir)
	var h: GameState.Hero = st.heroes.get(my_id)
	var cannon := h != null and h.mount >= 0 and st.structs[h.mount].weapon in Defs.CANNONS
	for e: GameState.Enemy in st.enemies.values():
		if (e.watch_id < 0 and not (cannon and st.flies(e))) or not e.alive or not fog.seen(e.pos.x, e.pos.z):
			continue
		var t := _ray_enemy(origin, dir, e)
		if t >= 0.0 and (hit == null or t < origin.distance_to(hit)):
			return e.pos
	return hit


func _input_frame(dt: float) -> void:
	var h: GameState.Hero = st.heroes.get(my_id)
	hud.crossbow_cursor = Vector2.INF
	if h == null or st.over != "":
		return
	if hud.touch:
		_kb_aim = hud.abilities.selected == 0
	elif not hud.placing_depot() and hud.abilities.selected == 0 and (_key(KEY_P) or _key(KEY_O)):
		_kb_aim = true
	# Пока камера догоняет метку, неподвижный курсор не должен выбирать новую цель.
	var hold_target := h.mount >= 0 and st.structs[h.mount].weapon == "catapult" and not _kb_aim and _following()
	if not hold_target:
		_catapult_mouse = Vector2.INF
	if not hud.placing_depot() and not _kb_aim and not _look and not hud.plan.visible:
		var mouse := _ability_mouse if hud.abilities.selected != 0 else get_viewport().get_mouse_position()
		if mouse.is_finite() and mouse != _catapult_mouse:
			var hit: Variant = _combat_point(mouse)
			if hit != null:
				_aim = hit
				hud.crossbow_cursor = mouse
				if hold_target:
					_catapult_mouse = mouse
	var dir := _movement_input()
	if hud.placing_depot():
		_cam_at = DepotPlacement.pan(_cam_at, dir, _cam_yaw, _zoom, dt, st)
	if hud.choice_open() and not hud.choosing_weapon():
		dir = Vector3.ZERO
		_dodge = 0.0
	if _kb_aim:
		if h.mount >= 0:
			# у орудия без мыши прицел по земле водят клавиши движения
			var tower := st.structs[h.mount]
			var reach := st.gun_range(tower) if tower.weapon != "" else 40.0
			var off := Vector3(_aim.x - tower.pos.x, 0, _aim.z - tower.pos.z) + dir * 34.0 * dt
			if hud.touch and hud.touch.aim_dir != Vector2.ZERO:
				var axis := hud.touch.aim_dir
				off = Vector3(axis.x, 0, axis.y).rotated(Vector3.UP, _cam_yaw) * maxf(1.0, off.length())
			off = off.limit_length(reach)
			_aim = Vector3(tower.pos.x + off.x, 0, tower.pos.z + off.z)
		else:
			# пешком без мыши герой бьёт и стреляет туда, куда смотрит
			var forward := Vector3(-sin(h.yaw), 0, -cos(h.yaw))
			if hud.touch and hud.touch.aim_dir != Vector2.ZERO:
				var axis := hud.touch.aim_dir
				forward = Vector3(axis.x, 0, axis.y).rotated(Vector3.UP, _cam_yaw)
			_aim = h.pos + forward * 6.0
		_aim.y = st.ground(_aim.x, _aim.z)
		if ((hud.ranged_primary and h.mount < 0) or (h.mount >= 0 and st.structs[h.mount].weapon in Defs.CANNONS)) and not cam.is_position_behind(_aim):
			hud.crossbow_cursor = cam.unproject_position(_aim)
	var aim_dir := Vector3(_aim.x - h.pos.x, 0, _aim.z - h.pos.z)
	aim_dir = aim_dir.normalized() if aim_dir.length() > 0.2 else Vector3(0, 0, -1)
	# На клиенте холод тикает между снимками; хост подставит своё значение следующим пакетом.
	if sim == null and h.slow > 0.0:
		h.slow = maxf(h.slow - dt, 0.0)
	if h.alive and h.mount < 0:
		var speed := Defs.HERO_SPEED
		if h.slow > 0.0:
			speed = Defs.HERO_SPEED * maxf(h.slow_mul, 0.05)
		# Хост принимает уже посчитанный шаг. Ров режет и клиента, и хоста одной функцией.
		speed *= st.moat_mul(h.pos.x, h.pos.z, false)
		if st.powder.get("carrier", 0) == h.id:
			speed *= Defs.POWDER_TOW
		var move := dir * speed
		var dodging := _dodge > 0.0
		if dodging:
			_dodge -= dt
			# Рывок тоже в потолок холода: иначе клиент ускачет, а хост оттянет.
			var dodge_speed := Defs.DODGE_SPEED
			if h.slow > 0.0:
				dodge_speed = Defs.HERO_SPEED * maxf(h.slow_mul, 0.05)
			dodge_speed *= st.moat_mul(h.pos.x, h.pos.z, false)
			move = _dodge_dir * dodge_speed
		var from := h.pos
		var pos := _slide(from, move * dt, dodging)
		h.pos = Vector3(pos.x, st.hero_surface_y(pos.x, pos.z, from), pos.z)
		# Для ног важен пройденный путь. Поворачиваться к стене можно и на месте.
		h.moving = not dodging and not Vector2(pos.x - from.x, pos.z - from.z).is_zero_approx()
		_face_lock -= dt
		var yaw := h.yaw
		if _face_lock > 0.0:
			yaw = atan2(-aim_dir.x, -aim_dir.z)
		elif h.moving:
			yaw = atan2(from.x - pos.x, from.z - pos.z)
		elif move.length() > 0.1:
			yaw = atan2(-move.x, -move.z)
		h.yaw = lerp_angle(h.yaw, yaw, minf(dt * 16.0, 1.0))
	h.aim = _aim
	if sim != null:
		sim.command(my_id, ["move", h.pos, h.yaw, h.moving, _aim])
	elif net != null:
		net.send_move(h.pos, h.yaw, h.moving, _aim)
		h.attack_cd = maxf(h.attack_cd - dt, 0.0)
		h.shoot_cd = maxf(h.shoot_cd - dt, 0.0)
		h.dodge_cd = maxf(h.dodge_cd - dt, 0.0)
	# GUI поглощает события, но опрос Input продолжает видеть зажатую кнопку.
	var left := not hud.touch and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	var right := not hud.touch and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
	if not left and not right:
		_wait_mouse_release = false
	if not h.alive or hud.choice_open() or (hud.touch and hud.touch.growth):
		return
	_auto_ability(h, dt, dir)
	if hud.plan.visible:
		return
	var can_attack := hud.abilities.selected == 0
	var primary := can_attack and ((left and not _wait_mouse_release) or _key(KEY_P))
	var shoot := can_attack and ((right and not _wait_mouse_release) or _key(KEY_O))
	if primary:
		if h.mount >= 0:
			if st.structs[h.mount].cd <= 0.0 and st.structs[h.mount].hot_until <= st.time:
				_cmd(["fire", _aim])
		elif hud.ranged_primary and hud.primary_gather_target(h, aim_dir).is_empty():
			shoot = true
		elif h.attack_cd <= 0.0:
			_swing_dir = aim_dir
			_cmd(["atk", aim_dir])
			h.attack_cd = Defs.SWORD_CD
			_face_lock = 0.34
	# До попадания инструмент идёт по замаху, даже если игрок уже перевёл мышь.
	hud.gather_dir = _swing_dir if h.swing >= 0.0 else aim_dir
	# ПКМ и O исключают добычу, но направление нужно для метки преграды.
	hud.shoot_only = shoot and not primary
	if _look or (_wait_mouse_release and not primary):
		hud.gather_dir = Vector3.ZERO
	if shoot and h.mount < 0 and h.shoot_cd <= 0.0:
		_cmd(["shoot", aim_dir])
		h.shoot_cd = h.shoot_interval()
		_face_lock = 0.34
	_repair_wait -= dt
	if _key(KEY_R) and h.mount < 0 and _repair_wait <= 0.0:
		_repair_wait = 0.1
		_cmd(["repair"])
	# Удержание E у лежащего напарника — подъём. Шлём, только когда это видит и подсказка.
	_revive_wait -= dt
	if _key(KEY_E) and h.mount < 0 and _revive_wait <= 0.0 and not st.revive_offer(h).is_empty():
		_revive_wait = 0.1
		_cmd(["revive"])
	if _key(KEY_SPACE) and h.mount < 0 and h.dodge_cd <= 0.0 and _dodge <= 0.0:
		_dodge = Defs.DODGE_TIME
		_dodge_dir = dir if dir.length() > 0.1 else aim_dir
		h.dodge_cd = h.dodge_interval()
		_cmd(["dodge", _dodge_dir])
		fx.puff(h.pos + Vector3(0, 0.3, 0), Color(0.6, 0.55, 0.45), 6, 1.2, 0.5)


func _bell_or_breech() -> void:
	var h: GameState.Hero = st.heroes.get(my_id)
	if h != null:
		var action := st.bell_action(h)
		if action.has("cmd"):
			_cmd(action.cmd)
		else:
			var gun := st.breech_target(h)
			if gun != null and gun.id != st.breech:
				_cmd(["breech", gun.id])


func _use_nearby() -> void:
	var h: GameState.Hero = st.heroes.get(my_id)
	if h == null or st.over != "":
		return
	var opts := hud.plan.options_for(h)
	if opts.has("weapons"):
		drop_look()
		hud.open_choice(opts["weapons"])
	elif hud.offers_army(opts):
		drop_look()
		hud.open_army(opts)
	elif hud.offers_spells(opts):
		drop_look()
		hud.open_spells(opts)
	elif hud.offers_storehouse(opts):
		_storehouse_action(h, opts.storehouse)
	elif hud.offers_gear(opts):
		drop_look()
		hud.open_forge(opts)
	elif not opts.has("revive") and opts.has("use"):
		_cmd(opts.use.get("cmd", ["use"]))


func _upgrade_nearby() -> void:
	var h: GameState.Hero = st.heroes.get(my_id)
	if h != null and st.upgrade_offer(h).get("what", "") != "forge":
		_cmd(["upgrade"])


func _storehouse_action(h: GameState.Hero, storehouse: GameState.Struct) -> void:
	if storehouse.tier < 2:
		var offer: Dictionary = st.storehouse_offer(h)
		if offer.ok:
			_cmd(offer.cmd)
		else:
			hud.toast(offer.reason)
		return
	drop_look()
	_kb_aim = false
	_placement = DepotPlacement.new()
	add_child(_placement)
	hud.open_depot(h)


func _depot_click(event: InputEventMouseButton) -> void:
	if event.button_index == MOUSE_BUTTON_RIGHT:
		hud.close_choice()
	elif event.button_index == MOUSE_BUTTON_LEFT:
		if hud.minimap.get_global_rect().has_point(event.position):
			_cam_at = hud.depot_map_point(event.position)
			return
		_place_depot(event.position)


func _place_depot(point: Vector2) -> void:
	# Перепроверяем под самим щелчком, даже если мышь не двигалась с прошлого кадра.
	var offer := _placement.preview(hud, terrain, cam, point, true)
	if offer.get("ok", false):
		hud.close_choice()
		_cmd(offer.cmd)


## Системная кнопка «Назад» сначала закрывает верхний слой управления.
func touch_back() -> bool:
	if hud == null or not hud.touch:
		return false
	hud.touch.reset()
	if hud.plan.visible:
		hud.plan.hide()
	elif hud.choice_open():
		hud.cancel_choice()
	elif hud.touch.growth:
		hud.touch.growth = false
	elif hud.abilities.selected != 0:
		hud.abilities.selected = 0
		_clear_ability_mouse()
	elif _look_back > 0 or _look or _yaw_back > 0:
		drop_look()
		_yaw_back = 0
	else:
		return false
	return true


func _touch_action(id: String) -> void:
	var h: GameState.Hero = st.heroes.get(my_id)
	if h == null or st.over != "" or hud.plan.visible:
		return
	var t := hud.touch
	match id:
		"pause":
			pause_requested.emit()
		"cancel":
			touch_back()
		"plan":
			t.reset()
			drop_look()
			hud.plan.open_plan()
		"book":
			t.reset()
			drop_look()
			hud.open_journal()
		"growth":
			t.reset()
			t.growth = true
		"swap":
			hud.toggle_primary()
		"horn":
			_press_horn()
		"E":
			_use_nearby()
		"F":
			_upgrade_nearby()
		"B":
			_bell_or_breech()
		"C":
			_cmd(["crew"])
		"place":
			if hud.placing_depot() and t.depot_at.is_finite():
				_place_depot(t.depot_at)
		"1", "2", "3":
			var slot := int(id)
			if HeroTechniques.ready(h, slot):
				if slot == 2 and h.look != "hero_red":
					_shield_dash()
				else:
					hud.abilities.selected = slot
					_clear_ability_mouse()
		"4":
			_select_spell()
			_clear_ability_mouse()
		"up0", "up1", "up2", "master0", "master1", "master2":
			var i := int(id.right(1))
			var offer := st.ability_offer(h, i + 1) if id.begins_with("up") else st.mastery_offer(h, ["health", "damage", "recovery"][i])
			if t.growth and offer.ok:
				_cmd(offer.cmd)
		"auto0", "auto1", "auto2":
			var i := int(id.right(1))
			if t.growth and h.ability_levels[i] > 0:
				hud.abilities.auto_mask ^= 1 << i


func _touch_field(point: Vector2, released: bool) -> void:
	if hud.placing_depot():
		if hud.minimap.get_global_rect().has_point(point):
			_cam_at = hud.depot_map_point(point)
			hud.touch.depot_at = get_viewport().get_visible_rect().get_center()
		elif not hud.over_panel(point):
			hud.touch.depot_at = point
		return
	if hud.over_panel(point):
		return
	if hud.abilities.selected != 0:
		_ability_mouse = point
		_kb_aim = false
		if released:
			if hud.abilities.selected == 4:
				_cast_spell(point)
			else:
				_cast_ability(hud.abilities.selected, point, true)
		return
	var h: GameState.Hero = st.heroes.get(my_id)
	if h != null and h.mount >= 0:
		var hit: Variant = _combat_point(point)
		if hit != null:
			_aim = hit


func _touch_pan(delta: Vector2) -> void:
	var shift := Vector3(delta.x, 0, delta.y).rotated(Vector3.UP, _cam_yaw) * (0.0016 * _zoom)
	_cam_at.x = clampf(_cam_at.x - shift.x, -200.0, 200.0)
	_cam_at.z = clampf(_cam_at.z - shift.z, -200.0, 200.0)
	_look_back = 10.0


func _touch_pinch(ratio: float, turn: int) -> void:
	_zoom = clampf(_zoom * ratio, 16.0, 52.0)
	if turn != 0 and not hud.placing_depot():
		_cam_yaw_goal += turn * PI / 4.0
		_yaw_back = 10.0


func _input(event: InputEvent) -> void:
	if touch_menu_open or not _shown:
		return
	if hud.touch and (event is InputEventScreenTouch or event is InputEventScreenDrag or event is InputEventMouse):
		# Окнам оставляем штатные события Control. Эмуляцию мыши в бою не опрашиваем.
		if not _live or st.over != "" or hud.plan.visible or (hud.choice_open() and not hud.placing_depot()):
			return
		get_viewport().set_input_as_handled()
		hud.touch.handle(event)
		return
	if event is InputEventKey and not event.echo:
		_held_in_menu.erase(event.physical_keycode)
	if event is InputEventKey and event.physical_keycode == KEY_J and event.pressed and not event.echo:
		if hud.journal.visible:
			hud.close_choice()
		elif _live and not hud.plan.visible and not hud.choice_open() and not _look and st.over == "":
			hud.open_journal()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.physical_keycode == KEY_TAB:
		if not event.pressed:
			hud.plan.hide()
		elif not event.echo and _live and not hud.choice_open() and not _look and st.over == "":
			hud.plan.open_plan()
		get_viewport().set_input_as_handled()
		return
	if hud.plan.visible:
		if event is InputEventMouseMotion:
			hud.plan.inspect(event.position - hud.plan.position)
		elif event is InputEventMouseButton and event.pressed:
			_wait_mouse_release = true
			if event.button_index == MOUSE_BUTTON_LEFT:
				hud.plan.pin(event.position - hud.plan.position)
			elif event.button_index == MOUSE_BUTTON_RIGHT:
				var order := hud.plan.command_at(event.position - hud.plan.position)
				if not order.is_empty():
					_cmd(order)
		elif event is InputEventKey and event.pressed and event.physical_keycode == KEY_ESCAPE:
			hud.plan.hide()
		get_viewport().set_input_as_handled()
		return
	if hud.choice_open():
		if hud.placing_depot() and event is InputEventMouseButton and event.pressed \
				and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			get_viewport().set_input_as_handled()
			_depot_click(event)
			return
		if event is InputEventKey and event.pressed:
			if event.physical_keycode == KEY_ESCAPE:
				get_viewport().set_input_as_handled()
				hud.cancel_choice()
			elif not hud.choosing_weapon() and event.physical_keycode == KEY_SPACE:
				# Пробел для рывка не должен подтвердить покупку через ui_accept.
				get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseMotion or event is InputEventMouseButton:
		_ability_mouse = event.position
		_kb_aim = false
	var targeting := hud.abilities.selected != 0
	if targeting and event is InputEventKey and event.pressed and event.physical_keycode == KEY_ESCAPE:
		hud.abilities.selected = 0
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton and event.pressed:
		# Включая закрытые кнопки: их pressed не придёт, но Input видит нажатие.
		if event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			if targeting or (hud.abilities.visible and hud.abilities.get_global_rect().has_point(event.position)) \
					or (hud.primary_button.visible and hud.primary_button.get_global_rect().has_point(event.position)):
				_wait_mouse_release = true
			if targeting and event.button_index == MOUSE_BUTTON_RIGHT:
				hud.abilities.selected = 0
				get_viewport().set_input_as_handled()
				return
	# Обзор: зажатая Z — движение мыши таскает камеру по земле, курсор захвачен в центре.
	if _look and event is InputEventMouseMotion:
		var sens := 0.0035 * _zoom
		var fwd := Vector3(-sin(_cam_yaw), 0, -cos(_cam_yaw))
		var right := Vector3(-fwd.z, 0, fwd.x)
		_cam_at += (right * event.relative.x + fwd * -event.relative.y) * sens
		_cam_at.x = clampf(_cam_at.x, -200.0, 200.0)
		_cam_at.z = clampf(_cam_at.z, -200.0, 200.0)


## Сброс обзора извне (меню паузы, выход из партии): курсор нельзя оставлять захваченным.
func drop_look() -> void:
	if _look or Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_look = false
	_look_back = 0.0


func _unhandled_input(event: InputEvent) -> void:
	if touch_menu_open or st == null or mode == "server" or not _shown:
		return
	if hud.touch and event is InputEventMouse:
		return
	if hud.choice_open():
		if not hud.placing_depot():
			return
		if event is InputEventKey and event.physical_keycode not in [KEY_MINUS, KEY_EQUAL]:
			return
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT and hud.abilities.selected != 0:
			if hud.abilities.selected == 4:
				_cast_spell(event.position)
			else:
				_cast_ability(hud.abilities.selected, event.position, true)
			get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom = maxf(_zoom - 2.5, 16.0)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom = minf(_zoom + 2.5, 52.0)
	if event is InputEventKey and not event.echo:
		match event.physical_keycode:
			KEY_Z:
				# Обзор: зажал — мышь таскает камеру; отпустил — через 10 с камера сама
				# вернётся к герою, а если герой пошёл — сразу.
				if event.pressed and not _look:
					_look = true
					_look_back = 0.0
					_look_mouse = get_viewport().get_mouse_position()
					Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
				elif not event.pressed and _look:
					_look = false
					_look_back = 10.0
					Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
					get_viewport().warp_mouse(_look_mouse)
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_V:
				hud.toggle_primary()
				get_viewport().set_input_as_handled()
			KEY_4:
				_select_spell()
				get_viewport().set_input_as_handled()
			KEY_1, KEY_2, KEY_3:
				var slot: int = event.physical_keycode - KEY_1 + 1
				if event.shift_pressed:
					hud.abilities.upgrade_mastery(slot - 1)
				else:
					_cast_ability(slot, _ability_mouse, false)
			KEY_X:
				# Поворот обзора на 45° влево; живёт только при зажатой Z.
				# Крутится не сразу: текущий угол догоняет цель в _update_camera.
				if _look:
					_cam_yaw_goal -= PI / 4.0
					_yaw_back = 10.0
			KEY_C:
				if _look:
					_cam_yaw_goal += PI / 4.0
					_yaw_back = 10.0
				else:
					_cmd(["crew"])
			KEY_B:
				_bell_or_breech()
			KEY_E:
				_use_nearby()
			KEY_F:
				_upgrade_nearby()
			KEY_Q:
				_press_horn()
			KEY_MINUS:
				_zoom = minf(_zoom + 2.5, 52.0)
			KEY_EQUAL:
				_zoom = maxf(_zoom - 2.5, 16.0)


## Шаг героя: земля, лестница во двор и верх стены. Правило одно с сервером.
func _slide(pos: Vector3, step: Vector3, dodging := false) -> Vector3:
	var to := st.hero_try_step(pos, step) if dodging else st.hero_walk_step(pos, step)
	if dodging or st.craters.is_empty() or st.on_wall_walk(pos):
		return to
	return st.crater_step(pos, to)


func _sync_decoy() -> void:
	if _decoy_view == null:
		if st.decoy.is_empty():
			return
		_decoy_view = DecoyView.new()
		add_child(_decoy_view)
	_decoy_view.sync(st, fog)


func _sync_feather() -> void:
	var h: GameState.Hero = st.heroes.get(my_id)
	var row: Dictionary = st.fire_oaths.get(h.look, {}) if h != null else {}
	if row.get("stage") != "offered" or st.over != "" or not fog.seen(row.pos.x, row.pos.z):
		if _feather != null:
			_feather.hide()
		return
	if _feather == null:
		_feather = OathFeather.new()
		add_child(_feather)
	_feather.position = row.pos + Vector3.UP * (1.25 + 0.11 * sin(_clock * 3.0))
	_feather.show()


func _sync_trophy(dt: float) -> void:
	if _powder_view == null and st.powder.get("status") in ["supply", "towed", "dropped"]:
		_powder_view = PowderView.new()
		add_child(_powder_view)
	if _powder_view != null:
		_powder_view.sync_wagon(st, fog, dt)
	if _trophy_view == null:
		if st.trophy.is_empty() or st.cannon_unlocked:
			return
		_trophy_view = TrophyView.new()
		add_child(_trophy_view)
	_trophy_view.sync_trophy(st, fog, dt)


# ---------- события ----------

func _on_event(ev: Array, following: Array) -> void:
	match ev[0]:
		"struct":
			_append_struct_views()
			var view := _structs[ev[1]]
			if view.s.kind == "rwall":
				_clear_moat(view.s)
			view.quiet = not fog.known(view.s.pos.x, view.s.pos.z)
			view.refresh()
			view.quiet = false
		"sprout":
			if _shown:
				hud.minimap.resources_changed()
		"node":
			var n := st.nodes[ev[1]]
			if _shown and n.left <= 0:
				hud.minimap.resources_changed()
			nature.node_changed(ev[1], fog.known(n.pos.x, n.pos.z))
		"crater":
			# До входа в партию событие уже попало в st.craters.
			if _shown:
				terrain.crater(ev[1], ev[2], ev[3], ev[4])
				nature.crater(ev[1], ev[2], ev[3])
		"bow_order":
			hud.plan.queue_redraw()
			hud.toast(hud.plan.order_label(ev[1]))
		"volley":
			if ev[1] != st.day or ev[5] == "":
				return
			if ev[4] == my_id:
				hud.volley_notice(ev[5], ev[3].size(), ev[6])
			# Готовый к выстрелу лучник может потратить заряд в тот же тик.
			for id: int in ev[3]:
				var u: GameState.Soldier = st.soldiers.get(id)
				if u != null and u.alive and not u.hidden and u.crew < 0 and fog.seen(u.pos.x, u.pos.z):
					_magic.play(ev[5], u.pos + Vector3.UP * 0.65, 0.5)
		"powder":
			if not _shown:
				return
			match ev[1].status:
				"burned":
					hud.toast("Боезапас взорван · залп батареи сорван")
				"towed":
					if ev[1].carrier == my_id:
						hud.toast("Уведите боезапас во двор до следующего заката · шаг медленнее")
					else:
						hud.toast("Напарник везёт боезапас · прикройте его")
				"dropped":
					hud.toast("Боезапас остался на дороге · [E] Подхватить")
				"delivered":
					hud.toast("Боезапас во дворе · порох %d/%d · перезарядка пушек −%d%%" % [
						ev[2], Defs.POWDER_MAX, roundi(ev[2] * Defs.POWDER_RELOAD * 100.0)])
		"breech":
			if _shown:
				hud.plan.queue_redraw()
				if ev.size() > 2 and ev[2]:
					hud.toast("С будки слона снят медный затвор · " + ("на помосте" if ev[1] >= 0 else "в запасе") + " · B у пушки днём")
				else:
					hud.toast(st.gun_label(st.structs[ev[1]]) + " · B у другой пушки днём")
		"decoy":
			if not _shown:
				return
			match ev[1].get("mode", ""):
				"ready":
					hud.toast("Обманка у южных ворот · перед первым налётом зажгите фонарь [E]")
				"lit":
					hud.toast("Сигнальный огонь · %d с" % Defs.DECOY_BURN)
				"caught":
					hud.toast("Феникс на земле · бейте мечом!")
				"":
					if ev[2]:
						hud.toast("Огонь погас · обманка не сработала")
		"oath":
			var hero: GameState.Hero = st.heroes.get(my_id)
			var task: Dictionary = ev[2]
			if not _shown or hero == null or hero.look != ev[1] or st.fire_oaths.get(hero.look) != task:
				return
			match task.stage:
				"offered":
					hud.toast("На месте яйца осталось перо Феникса · [J] Клятва огня")
				"active":
					hud.toast("Клятва огня · освобождено %d/%d до конца ночи %d" % [task.count, Defs.OATH_RESCUES, task.deadline])
				"done":
					if task.used == 0:
						hud.toast("Клятва исполнена · получено Перо Феникса")
				"expired":
					hud.toast("Клятва огня · срок истёк")
		"trophy":
			if not _shown:
				return
			var task: Dictionary = ev[1]
			if ev[2]:
				hud.toast("Станок доставлен · Tab → помост или полевая пушка")
			elif task.rev == 1:
				hud.toast("У разбитой пушки уцелел станок · [J] Дневник")
			elif task.carrier == my_id:
				hud.toast("Тележка за вами · ведите её через ворота во двор")
			elif task.carrier == 0 and task.guards.is_empty() and not st.is_night():
				hud.toast("Тележка ждёт у отметки колеса · [J] Повести")
		"wild":
			var hero: GameState.Hero = st.heroes.get(my_id)
			if _shown and hero != null and hero.look == ev[1]:
				if ev[3].get("done", false):
					hud.toast("Артефакт · " + WildQuests.ITEMS[ev[1]][ev[2]][1])
				elif ev[3].has("lost"):
					hud.toast(ev[3].lost)
		"say":
			if ev[1] == my_id:
				hud.toast(ev[2])
		"warp":
			var h: GameState.Hero = st.heroes.get(ev[1])
			if h != null:
				h.pos = ev[2]
				if _heroes.has(ev[1]) and is_instance_valid(_heroes[ev[1]]):
					_heroes[ev[1]].place(ev[2], h.yaw)
		"fire":
			if ev.size() > 2:
				_structs[ev[1]].aim_at(ev[2])
			if ev.size() >= 6 and ev[3] == my_id:
				_mark_boulder(ev[4], ev[5])
			if st.structs[ev[1]].weapon in Defs.CANNONS:
				var muzzle := _structs[ev[1]].weapon_muzzle() + Vector3(ev[2]) * 2.0
				if fog.seen(muzzle.x, muzzle.z):
					fx.puff(muzzle, Color("d3b794"), 16, 3.5, 1.5)
					fx.burst(muzzle, Color("ffae42"), 9, 4.0, 0.13, 0.32, 1.2, 60.0, false, 1.5)
				if sim == null:
					_loaded_at[ev[1]] = _clock + st.weapon_reload(st.structs[ev[1]].weapon) * (1.0 if st.structs[ev[1]].user >= 0 else Defs.CREW_CD)
			if sim == null and st.structs[ev[1]].weapon == "catapult":
				var duration := st.weapon_reload("catapult")
				_loaded_at[ev[1]] = _clock + (duration if ev.size() >= 6 else duration * Defs.CREW_CD)
			_structs[ev[1]].fire()
			fx.shake = maxf(fx.shake, 0.12)
			if sfx != null:
				sfx.on_fire(String(st.structs[ev[1]].weapon), st.structs[ev[1]].pos)
		"phase":
			# Рог тоже присылает дневную фазу. Уже полученный доклад остаётся до ночи.
			if ev[1] == "day" and ev[3] == Defs.DAY_LEN:
				if hud.minimap != null:
					hud.minimap.scout_dirs = []
				hud.dawn()
			if sfx != null:
				sfx.on_phase(String(ev[1]), ev[2], ev[3])
		"torch", "torches":
			if castle_torches != null:
				castle_torches.sync()
		"scout":
			hud.scout(ev[4], ev[5], ev[2])
		"wave":
			if hud.minimap != null:
				hud.minimap.scout_dirs = []
			var names: Array[String] = []
			for d in ev[2]:
				names.append(Minimap.gate_side(int(d)))
			hud.banner("Ночь %d: %s" % [st.day, Defs.FACTION_NAME.get(ev[1], "")], "Враг идёт %s. Числом: %d" % [" и ".join(names), int(ev[3])], 6.0)
		"continue_siege":
			if _shown:
				_resume_field()
		"over":
			if _shown:
				_show_end()
		"rise":
			_queue_rise(int(ev[1]))
			if ev.size() > 3 and ev[3] in ["cursed_swordsman", "cursed_archer"]:
				var at: Vector3 = ev[2]
				if fog.seen(at.x, at.z):
					fx.burst(at, _ArchlichView.VIOLET, 16, 3.0, 0.12, 0.65, -5.0, 35.0, false, 1.5)
		"fx":
			var boulder: Array = ev[5] if ev[1] == "num" and ev.size() > 5 else []
			var gain2 := int(ev[5]) if ev[1] == "chop" and ev.size() > 5 else 0
			_on_fx(ev[1], ev[2], ev[3], ev[4], following, boulder, gain2)
		"mason":
			if ev[1].step == 6:
				for view: StructView in _structs:
					if st.clay_protects(view.s):
						if view.s.kind == "rwall":
							_clear_moat(view.s)
						else:
							view.refresh()
			if _shown and (ev[1].step != 2 or ev[1].rope in [0, 3]):
				hud.toast(["", "Закрепите верёвку у крюка", "Пройдите по кромке" if st.mason.rope < 3 else "Вытяните ученика · J",
					"Ученик спасён! Вернитесь к мастеру", "Открыта жила глины", "Глина у героев · выбор в J", "Глина нанесена"][st.mason.step])
		"chronicle":
			for view: StructView in _structs:
				view.sync_chapter()
		"forge_arms":
			# Уровни уже в состоянии через apply; вид кузницы включает вымпелы.
			for view: StructView in _structs:
				if view != null and view.s.kind == "forge":
					view.refresh()
	if music != null:
		music.on_event(ev)


## К концу кадра уже известна главная цель каждого залпа. Остальным
## оставляем лёгкую подсветку, чтобы строй не превращался в белую полосу.
func _finish_impacts() -> void:
	for impact in _impacts:
		var pos: Vector3 = impact[0]
		var id: int = impact[1]
		var main := _numbers.primary(id)
		if fog.seen(pos.x, pos.z) and is_instance_valid(_enemies.get(id)):
			_enemies[id].hit_flash(0.38 if main else 0.055)
			var foe: GameState.Enemy = st.enemies.get(id)
			# В событии ещё точка контакта, а в состоянии уже конец толчка.
			# Один кадр ведём фигуру к удару, затем снова к позиции из снимка.
			if impact[2] == "sword" and foe != null and foe.alive and foe.lift == 0.0 and not foe.air:
				var contact := pos - Vector3.UP
				var shift := Vector2(foe.pos.x - contact.x, foe.pos.z - contact.z).length()
				if shift > Defs.COMBO_PUSH * 0.5 and shift <= Defs.SHIELD_PUSH + Defs.COMBO_PUSH:
					_blade_contacts[id] = contact
			if main and foe != null and foe.alive and foe.kind in ["knight", "shieldbearer"] \
					and impact[2] in ["sword", "knife", "arrow", "bolt", "musket", "yard_ball"] \
					and not _enemies[id].is_dead() and _point_in_frame(pos):
				fx.armor_hit(pos, _enemies[id].rotation.y)
				continue
			if main and impact[2] == "sword":
				fx.burst(pos, HeroEffects.GOLD, 5, 3.5, 0.075, 0.22, -9.0, 75.0, false, 1.3)
		if main and fog.known(pos.x, pos.z):
			fx.burst(pos, Color(0.55, 0.08, 0.06), 7, 5.0, 0.16, 0.45, -14.0, 80.0)
	_impacts.clear()


## У стрелы, взрыва и заклинания по своим одинаковый пустой источник.
## Берём только опознанные удары оружием в ближнем бою.
func _armor_contact(kind: String, pos: Vector3, id: int, by: Variant) -> bool:
	if by not in ["knight", "shieldbearer", "orc", "banner_orc", "goblin", "skeleton", "ogre", "cyclops"]:
		return false
	var hero := kind == "hero_hit"
	var view: Variant = _heroes.get(id) if hero else _soldiers.get(id)
	if not is_instance_valid(view) or view.is_dead() or not _point_in_frame(pos):
		return false
	var yaw: float = view.rotation.y
	if hero:
		var h: GameState.Hero = st.heroes.get(id)
		if h == null or not h.alive or h.look != "hero_meshy" or h.mount >= 0:
			return false
		if view.get_meta("gear_state", "") != "sword":
			yaw += PI # Между взмахами щит на спине.
	else:
		var u: GameState.Soldier = st.soldiers.get(id)
		if u == null or not u.alive or u.hidden or u.kind not in Defs.SWORD_ROLES:
			return false
	fx.armor_hit(pos, yaw)
	return true


func _stone_contact(pos: Vector3, wall: GameState.Struct) -> void:
	# У длинного участка кольца направление от центра почти параллельно кладке.
	var normal := Vector3.FORWARD.rotated(Vector3.UP, wall.yaw)
	fx.dust_hit(pos, normal if normal.dot(pos - wall.pos) >= 0.0 else -normal)


## stick приходит и в конце дальности. Не поднимаем пыль в воздухе над стеной.
func _shot_contact(pos: Vector3) -> void:
	var floor_y := st.ground(pos.x, pos.z)
	if pos.y <= floor_y + 0.12:
		if map.cells[WorldMap.cell_of(pos.x, pos.z)] not in [WorldMap.WATER, WorldMap.FORD]:
			fx.dust_hit(Vector3(pos.x, floor_y + 0.045, pos.z))
		return
	# Прямой выстрел заканчивается точно на границе клетки, иногда с внешней стороны.
	for offset: Vector2 in [Vector2.ZERO, Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		var block := st.struct_at(WorldMap.cell_of(pos.x + offset.x * 0.01, pos.z + offset.y * 0.01))
		if block == null or not block.blocks or not block.alive():
			continue
		var top := block.pos.y + block.top
		if block.kind == "wall":
			top = Defs.WALL2_CREST if block.tier == 2 else Defs.WALL_TOP
		elif block.kind == "cwall":
			top = 3.7 # Высота кладки цитадели в Sim._wall_top.
		if pos.y > top + 0.01:
			continue
		if Defs.STRUCT[block.kind].get("repair", "") == "stone":
			_stone_contact(pos, block)
		else:
			fx.puff(pos, Color(0.55, 0.5, 0.42), 3, 0.5, 0.4)
		return


func _on_fx(kind: String, pos: Vector3, a: Variant, b: Variant, following: Array = [], boulder: Array = [], gain2: int = 0) -> void:
	if sfx != null:
		sfx.on_fx(kind, pos, a, b)
	# У выделенного сервера вида нет: туман и вспышки не трогаем, иначе упадёт.
	if kind == "num":
		if _numbers != null and fog.seen(pos.x, pos.z):
			_numbers.number(pos, int(a), String(b), following, _aim, boulder)
		if music != null:
			music.on_fx(kind)
		return
	var known := fog.known(pos.x, pos.z)
	var seen := fog.seen(pos.x, pos.z)
	# Событие может опередить первый снимок слона. Дожидаемся появления
	# его фигуры, не запуская заново walk или удар бивнями.
	if kind == "cannon_fire" and seen:
		_howdah_fire[int(b)] = _clock
	match kind:
		"cannon_fire":
			if seen:
				fx.cannon_fire(pos, a)
		"cannon_impact":
			if seen:
				var outward: Vector3 = -a
				fx.dust_hit(pos, outward)
				fx.burst(pos, Color("d4b691"), 12, 5.5, 0.20, 0.7, -13.0, 60.0, true, 0.0, outward)
				fx.puff(pos, Color("a39684"), 9, 1.1, 0.85)
		"curse":
			if seen:
				fx.burst(pos + Vector3.UP * 0.25, _ArchlichView.MINT, 24, 6.0, 0.16, 0.55, -8.0, 80.0, false, 2.0)
		"dig_start":
			if seen and hud != null:
				hud.toast("Сколопендра роет ход! Обруши его у входа или выхода клавишей E.")
		"dig_in", "dig_out", "dig_close":
			if seen:
				fx.puff(pos + Vector3.UP * 0.3, Color("a57655"), 12, 2.1, 1.15)
				fx.burst(pos, Color("764733"), 16, 5.8, 0.27, 0.85, -14.0, 68.0, true)
		"phoenix":
			if seen:
				var burst: bool = a in ["rise", "broken"]
				fx.puff(pos + Vector3.UP * 0.65, Color("#ff7323"), 19 if burst else 10, 2.35 if burst else 1.35, 0.61)
				fx.puff(pos + Vector3.UP, Color("#fff8ae"), 9, 1.35, 0.38)
				if a == "heat":
					hud.toast("Феникс перегрел орудие · %d с" % ceili(Defs.PHOENIX_HEAT))
		"combat_sound":
			if seen and a == "watch_bow":
				# У эффекта есть точка выстрела, но нет номера расчёта.
				for view in _structs:
					if view.s.kind == "watchtower" and Vector2(view.s.pos.x - pos.x, view.s.pos.z - pos.z).length_squared() < 0.25:
						view.watch_fired()
						break
		"magic":
			if seen:
				_magic.play(String(a), pos, float(b))
				if sfx != null and a in ["meteor", "heal"]:
					sfx.play_cue("keg_boom" if a == "meteor" else "mage_cast_frost", 0.65)
		"ability":
			var hero: GameState.Hero = st.heroes.get(a)
			if seen and hero != null:
				_hero_effects.cast(fx, hero, pos, int(b[0]), b[1])
		"rain":
			if seen:
				fx.burst(pos + Vector3.UP * 0.25, HeroEffects.FIRE, 6, 3.2, 0.07, 0.3, -9.0, 65.0, false, 1.2)
		"bridge_work":
			if seen and _point_in_frame(pos):
				fx.burst(pos, Color("e8b477"), 7, 2.8, 0.09, 0.48, -9.0, 65.0, true)
		"hit":
			if known:
				_impacts.append([pos, a, b])
		"die":
			if known:
				var machine: bool = Defs.ENEMIES[b].get("machine", false)
				if machine:
					fx.burst(pos + Vector3(0, 1.5, 0), Color(0.42, 0.28, 0.16), 26, 9.0, 0.4, 1.3, -20.0, 90.0, true)
					fx.puff(pos + Vector3(0, 1.0, 0), Color(0.4, 0.36, 0.3), 14, 3.0, 1.6)
				else:
					fx.puff(pos + Vector3(0, 0.6, 0), Color(0.5, 0.46, 0.4), 6, 1.2, 0.7)
		"struct_hit":
			if known:
				var s := st.structs[a]
				var repair: String = Defs.STRUCT[s.kind].get("repair", "")
				if repair == "stone" and b is String:
					if seen and _point_in_frame(pos):
						_stone_contact(pos, s)
				else:
					var col := Color(0.5, 0.34, 0.2) if repair == "wood" else Color(0.66, 0.63, 0.57)
					fx.burst(pos, col, 6, 5.0, 0.2, 0.7, -18.0, 90.0, true)
					fx.puff(pos, Color(col.r, col.g, col.b).lightened(0.15), 4, 0.9, 0.6)
		"collapse":
			if fog.known(pos.x, pos.z):
				fx.puff(pos + Vector3(0, 1.5, 0), Color(0.62, 0.59, 0.54), 22, 4.2, 2.2)
				fx.shake = maxf(fx.shake, 0.45)
		"boom":
			# Даже при стрельбе вслепую снимаем свою метку. Сам взрыв остаётся за туманом.
			if b is int and _boulder_marks.has(b):
				_boulder_marks[b].queue_free()
				_boulder_marks.erase(b)
			if known:
				fx.boom(pos, float(a))
		"berry":
			if seen:
				fx.text(pos + Vector3.UP * 1.9, "+%d еды" % int(a), Defs.RES_COLOR["food"])
				fx.burst(pos + Vector3.UP, Color("ef3659"), 8, 2.4, 0.07, 0.48, -7.0, 100.0)
		"chop":
			var idx := int(a)
			var col := Defs.RES_COLOR["iron"] if idx == -3 else Defs.RES_COLOR["stone"]
			var house := ""
			if idx >= 0 and idx < st.nodes.size():
				var node_kind := st.nodes[idx].kind
				var info: Dictionary = Defs.NODES[node_kind]
				col = Defs.RES_COLOR[info.res]
				if info.has("res2"):
					house = node_kind
			fx.burst(pos + Vector3(0, 1.2, 0), col, 8, 5.5, 0.17, 0.6, -16.0, 90.0, true)
			if int(b) > 0 and (house.is_empty() or seen):
				var label := "+%d" % int(b) if house.is_empty() else Hud.dismantle_gain(house, int(b), gain2)
				if house.is_empty():
					fx.text(pos + Vector3(0, 2.4, 0), label, col.lightened(0.25))
				else:
					fx.text(pos + Vector3(0, 3.1, 0), label, col.lightened(0.25), 32)
		"crystal":
			var gem: Color = Defs.RES_COLOR["crystal"]
			fx.text(pos + Vector3(0, 2.4, 0), "+%d" % int(a), gem.lightened(0.15))
			fx.burst(pos + Vector3(0, 1.0, 0), gem, 8, 3.2, 0.1, 0.45, 0.6, 180.0, false, 1.4)
		"deposit":
			if a == my_id and b is Dictionary:
				hud.deposit(b)
			fx.burst(pos + Vector3(0, 1.2, 0), Color(1.0, 0.85, 0.4), 12, 4.0, 0.12, 0.6, -3.0, 180.0, false, 1.8)
		"built":
			fx.puff(pos + Vector3(0, 1.0, 0), Color(0.75, 0.7, 0.6), 16, 3.2, 1.3)
			fx.burst(pos + Vector3(0, 2.0, 0), Color(1.0, 0.85, 0.4), 16, 6.0, 0.14, 0.8, -4.0, 180.0, false, 1.8)
		"repair":
			fx.burst(pos, Color(0.8, 0.75, 0.62), 4, 3.0, 0.14, 0.5, -10.0, 120.0, true)
		"shovel":
			if known:
				fx.puff(pos, Color(0.45, 0.36, 0.26), 5, 1.1, 0.5)
		"frost_hit":
			if known:
				fx.burst(pos, Color(0.55, 0.85, 1.0), 14, 4.5, 0.12, 0.55, 0.8, 160.0, false, 1.6)
				fx.flash(pos, Color(0.45, 0.8, 1.0), 3.5, 8.0, 0.35)
		"heal":
			fx.burst(pos, Color(0.45, 0.9, 1.0), 26, 7.0, 0.16, 1.0, 1.0, 180.0, false, 2.2)
			fx.flash(pos, Color(0.45, 0.9, 1.0), 6.0, 16.0, 0.6)
		"mend":
			if known:
				fx.flash(pos, Color(0.35, 0.95, 0.42), 4.0, 7.0, 0.4)
				fx.burst(pos, Color(0.3, 0.9, 0.38), 14, 3.2, 0.12, 0.5, 1.4, 180.0, false, 1.6)
			if a is Array:
				for p in a:
					var at: Vector3 = p
					if fog.known(at.x, at.z):
						fx.burst(at, Color(0.55, 1.0, 0.6), 5, 2.4, 0.07, 0.22, 1.8, 140.0, false, 1.5)
		"hero_hit":
			if a == my_id:
				_wall_combat_until = _clock + _WALL_COMBAT_HOLD
				hud.hurt()
				fx.shake = maxf(fx.shake, 0.18)
			if seen and is_instance_valid(_heroes.get(a)):
				_heroes[a].hit_flash(0.30, HeroTools.impact_direction(st, fog, a, b, _enemies, _shots))
			if seen and not _armor_contact(kind, pos, a, b):
				fx.burst(pos, Color(0.7, 0.1, 0.08), 6, 4.5, 0.15, 0.45, -14.0, 80.0)
		"hero_down":
			fx.puff(pos + Vector3(0, 0.8, 0), Color(0.5, 0.2, 0.2), 10, 1.6, 0.9)
		"soldier_hit":
			if seen and is_instance_valid(_soldiers.get(a)):
				_soldiers[a].hit_flash(0.18)
			if seen and not _armor_contact(kind, pos, a, b):
				fx.burst(pos, Color(0.45, 0.55, 0.85), 5, 4.0, 0.12, 0.4, -12.0, 80.0)
		"soldier_down":
			fx.puff(pos + Vector3(0, 0.7, 0), Color(0.35, 0.45, 0.7), 8, 1.4, 0.8)
		"respawn":
			fx.burst(pos + Vector3(0, 1.0, 0), Color(0.45, 0.9, 1.0), 20, 6.0, 0.15, 0.9, 2.0, 180.0, false, 2.2)
		"dusk":
			fx.shake = maxf(fx.shake, 0.1)
		"horn":
			hud.toast("Рог протрубил — ночь близко")
		"bell_rest":
			if sfx != null:
				sfx.play("bell")
			hud.toast("%s · Лич его не поднимет. На рассвете имя появится на дереве" % a)
		"bell":
			hud.bell()
		"stick":
			if seen and a in ["arrow", "bolt", "musket", "yard_ball"] and _point_in_frame(pos):
				_shot_contact(pos)
	if music != null:
		music.on_fx(kind)


# ---------- фигуры ----------

## Гибель врага. Высоту земли берём в точке, где он есть: вид сам карту не спрашивает.
## Свои так не падают: они выше земли только на башне, и тело должно остаться наверху.
## bury выключен у трупа: лежит, пока запись жива. settled — увидели уже мёртвым.
func _figure_die(view: UnitView, bury: bool = true, settled: bool = false) -> void:
	if view == null or view.is_dead():
		return
	if not settled and not view.landed.is_connected(_land_dust):
		view.landed.connect(_land_dust)
	view.die(bury, st.ground(view.position.x, view.position.z), settled)


## Подъём из земли. В том же тике фигуры ещё нет — клип дождётся синхрона.
## Нет клипа (дракон, волк) — play_rise ничего не делает: простой и обычная смерть.
func _queue_rise(id: int) -> void:
	var got: Variant = _enemies.get(id)
	if is_instance_valid(got):
		(got as UnitView).play_rise()
		return
	_rising[id] = true


## Вид в файле не равен виду в правилах. Мышь и волк — та же запись, другая модель.
func _enemy_model(e: GameState.Enemy) -> String:
	if e.kind == "archlich":
		return "lich"
	if e.kind in ["cursed_swordsman", "cursed_archer"]:
		return Models.soldier_model(e.kind.trim_prefix("cursed_"))
	# Проба зомби от Meshy (adapt_ai.py): если не зайдёт, убрать эти две строки.
	if e.kind == "zombie":
		return "zombie_meshy"
	# Рестайлинг Некрополиса от Meshy: если не зайдёт, убрать этот блок.
	if e.kind == "skeleton":
		return "restyle_necro/skeleton_meshy"
	if e.kind == "skel_archer":
		return "restyle_necro/skel_archer_meshy"
	if e.kind == "necromancer":
		return "restyle_necro/necromancer_meshy"
	if e.kind == "vampire":
		return "restyle_necro/vampire_bat_meshy" if e.air else "restyle_necro/vampire_meshy"
	if e.kind == "ghoul":
		return "vurdalak_wolf" if e.form else "vurdalak"
	# Рестайлинг драконов от Meshy: если не зайдёт, убрать этот блок.
	if e.kind == "dragon":
		return "restyle_necro/dragon_meshy"
	if e.kind == "ice_dragon":
		return "restyle_necro/ice_dragon_meshy"
	# Рестайл огра и циклопа от Meshy: если не зайдёт, убрать этот блок.
	if e.kind == "ogre":
		return "ogre_afk"
	if e.kind == "cyclops":
		return "restyle_necro/cyclops_meshy"
	return e.kind


func _make_enemy(e: GameState.Enemy, model_name: String) -> UnitView:
	var d: Dictionary = Defs.ENEMIES[e.kind]
	var view: UnitView
	if e.kind == "cyclops":
		view = _CyclopsView.new()
	elif e.kind == "centipede":
		view = _CentipedeView.new(st, e.id)
	elif d["role"] == "drake":
		view = _DragonView.new(st, e, _structs)
	elif e.kind == "phoenix":
		view = _PhoenixView.new(e.egg_time > 0.0)
	elif e.kind == "vampire" and e.air:
		view = _FlierView.new(st, e.id, true)
	else:
		view = UnitView.new()
	add_child(view)
	# У пехоты без факелов тёмный металл теряется на траве.
	if not d.has("light"):
		view.moon_rim = 1.0 if d["faction"] == "beasts" or e.kind in ["knight", "shieldbearer"] else 0.78
	var big: bool = float(d.get("h", 1.8)) > 2.4 or float(d["r"]) > 0.7
	# Ствол батареи терялся за ветками. Силуэт работает только в текущем
	# обзоре, как у пехоты. Кроны не раздвигаем за пределами лесного задания.
	var tint := Color(1.0, 0.25, 0.2, 0.0 if big else 0.26)
	if e.kind == "cannon":
		tint = Color(1.0, 0.42, 0.13, 0.14)
	view.setup(model_name, Color(0.7, 0.2, 0.2), Color(0.86, 0.2, 0.15), float(d.get("h", 1.8)), tint, true)
	if e.kind in ["archlich", "cursed_swordsman", "cursed_archer"]:
		_ArchlichView.dress(view, e.kind, fog)
	view.walk_speed = clampf(float(d["speed"]) / float(d.get("pace", 1.3 * pow(view.height, 0.7))), 0.45, 2.3)
	if view is _DragonView:
		view.bind_body()
	if e.wave_rank > 0:
		_WaveAura.mark(view, e)
	view.set_meta("seq", e.act_seq)
	view.set_meta("model", model_name)
	view.reel(e.id)
	if e.bridge_builder:
		view.add_mallet()
	if d.has("light"):
		var light: Dictionary = d["light"]
		view.add_light(light)
		# На низком новый факел ждёт отбора, иначе на четверть секунды он сверх лимита.
		if UnitView.night >= 0.5 and st.heroes.has(my_id) and GfxSettings.night_lights() >= 0:
			view.set_light_active(false)
	view.place(e.pos + Vector3(0, e.lift, 0), e.yaw)
	return view


func _land_dust(at: Vector3) -> void:
	if fog.known(at.x, at.z):
		fx.puff(at + Vector3(0, 0.35, 0), Color(0.5, 0.46, 0.4), 6, 1.0, 0.6)


## Рыцарь убирает щит за спину вместе с мечом на поясе.
## У следопытки клинок остаётся в руке, пока не нужна кирка или арбалет.
func _set_hero_gear(view: UnitView, state: String) -> void:
	if view.get_meta("gear_state", "") == state:
		return
	view.set_meta("gear_state", state)
	var sword_stows := view.model.find_child("sword_belt", true, false) != null
	var blade := state == "sword" or state == "dual"
	var bow := state == "crossbow" or state == "dual"
	var want := {
		"sword_hand": blade or (not sword_stows and state != "pick" and not bow),
		"sword_belt": sword_stows and not blade,
		"shield_hand": state == "sword",
		"shield_back": state != "sword",
		"crossbow_hand": bow,
		"crossbow_back": not bow,
		"pick_hand": state == "pick",
		"pick_back": state != "pick",
	}
	for node_name: String in want:
		var n: Node3D = view.model.find_child(node_name, true, false)
		if n != null:
			n.visible = want[node_name]


## Модель с поля облика. Слот остаётся местом спавна и сюда не входит.
## Сетевой ключ рыцаря остаётся hero_meshy. В партии, на заставке и при выборе героя модель — hero_knight.
func _hero_model(h: GameState.Hero) -> String:
	if h.look == "hero_meshy":
		return "hero_knight"
	if h.look == "hero_red":
		return h.look
	return "hero_meshy" if h.slot == 0 else "hero_red"


## Точка в расширенном кадре. За камерой её нет, даже если проекция попала в прямоугольник.
func _point_in_frame(point: Vector3) -> bool:
	if cam == null:
		return true
	if cam.is_position_behind(point):
		return false
	var p := cam.unproject_position(point)
	var rect := get_viewport().get_visible_rect().grow(_FRAME_PAD)
	return rect.has_point(p)


## Ноги, середина и макушка: таран и дракон не гаснут, когда ноги уже под кромкой.
func _unit_in_frame(view: UnitView, feet: Vector3) -> bool:
	if _point_in_frame(feet):
		return true
	var mid := feet
	mid.y += view.height * 0.5
	if _point_in_frame(mid):
		return true
	var crown := feet
	crown.y += view.height
	return _point_in_frame(crown)


## Две команды между кадрами дают один act, но два приращения счётчика.
## Серия отличает меч от кирки, а один новый выстрел не повторяет старый взмах.
func _hero_action(view: UnitView, h: GameState.Hero, knight: bool, changes: int) -> bool:
	var pair := changes >= 2 and h.ability_slot == 0 and h.combo > 0
	var slash := h.act == "attack" or (pair and h.act == "shoot" and h.attack_cd > Defs.SWORD_CD - HeroTools.SWING_TIME)
	var shot := h.act == "shoot" or (pair and h.act == "attack" and h.shoot_cd > h.shoot_interval() - HeroTools.OFFHAND_TIME)
	if slash:
		_hero_effects.swing(h, view)
		if knight and h.ability_slot > 0:
			view.act(["spin", "charge", "shout"][h.ability_slot - 1], Defs.ABILITY_LOCK, true)
		elif knight and h.combo > 0:
			view.act(["attack", "attack2", "attack3"][h.combo - 1], HeroTools.SWING_TIME, true)
		else:
			view.act("attack", HeroTools.SWING_TIME)
	elif shot:
		if h.ability_slot > 0 or not (view.busy() and view.player.current_animation.begins_with("attack")):
			var clip: String = HeroTools.SHOTS[h.ability_slot] if h.look == "hero_red" else "shoot"
			view.act(clip, 0.4)
	elif h.act == "work":
		# Удар кирки — кадр 17 из 32. Рубка через 0.14 с, весь клип подогнан под эту долю.
		view.act("work", 0.14 * 32.0 / 17.0)
	return shot and h.ability_slot == 0


func _sync_heroes(dt: float) -> void:
	for id in st.heroes:
		var h: GameState.Hero = st.heroes[id]
		# Удалённый узел нельзя класть в типизированную переменную: Godot обрывает функцию.
		var got: Variant = _heroes.get(id)
		var view: UnitView = null
		if is_instance_valid(got):
			view = got as UnitView
		elif _heroes.has(id):
			_heroes.erase(id)
		var model_name := _hero_model(h)
		var knight := model_name == "hero_knight"
		if view != null and String(view.get_meta("model", "")) != model_name:
			view.queue_free()
			_heroes.erase(id)
			view = null
		if view == null:
			if not h.alive:
				continue
			view = UnitView.new()
			add_child(view)
			view.moon_rim = 0.48
			view.setup(model_name, Color(0.3, 0.5, 0.9), Color(0.3, 0.8, 0.35), 1.9, Color(0.35, 0.65, 1.0, 0.7) if knight else Color(1.0, 0.45, 0.35, 0.7))
			if knight or model_name == "hero_red":
				view.hero_tools = HeroTools.new()
				view.hero_tools.setup(view, knight)
			view.run_on_move = knight
			view.walk_speed = 1.0 if knight else 2.0
			view.set_meta("seq", h.act_seq)
			view.set_meta("model", model_name)
			_heroes[id] = view
		var pos := h.pos
		var yaw := h.yaw
		if h.mount >= 0:
			var tower := st.structs[h.mount]
			var d := Vector3(h.aim.x - tower.pos.x, 0, h.aim.z - tower.pos.z)
			d = d.normalized() if d.length() > 0.5 else Vector3(0, 0, 1)
			pos = Vector3(tower.pos.x, tower.top, tower.pos.z) - d * 1.5
			yaw = atan2(-d.x, -d.z)
		# Высота уже в состоянии: земля, лестница или верх стены. Снимок её и так везёт.
		if h.alive and view.is_dead():
			view.revive()
			view.place(pos, yaw)
		# В кадре и на разведанной клетке фигура играет. Иначе стоит где сказано, без анимации.
		var shown := fog.known(pos.x, pos.z) and _unit_in_frame(view, pos)
		if not h.alive and not view.is_dead():
			_set_hero_gear(view, "sword" if knight else "stow")
		if not h.alive and not view.is_dead() and not shown:
			view.visible = false
			view.place(pos, yaw)
			view.die(false, NAN, true)
			view.set_offscreen(true)
		elif not h.alive and view.is_dead():
			view.visible = shown
			view.set_offscreen(not shown)
		else:
			view.visible = shown
			view.set_offscreen(not shown)
			var dodge := maxf(h.dodge_left, _dodge) if id == my_id else h.dodge_left
			if shown:
				var walking := h.moving and h.alive and h.mount < 0 and dodge <= 0.0 and st.over == ""
				view.follow_hero(pos, yaw, walking, id != my_id, dt)
			else:
				view.place(pos, yaw)
			if h.alive:
				view.set_hp(h.hp / h.max_hp if id != my_id and st.over == "" else 1.0)
				var fired := false
				var changes := h.act_seq - int(view.get_meta("seq"))
				if changes != 0:
					view.set_meta("seq", h.act_seq)
					if shown:
						fired = _hero_action(view, h, knight, changes)
				if shown and h.working and not view.busy():
					view.act("work", 0.55)
				if shown and view.hero_tools != null:
					view.hero_tools.animate(view, dt, dodge, fired, _dodge_dir if id == my_id else Vector3.ZERO)
				# Снаряжение показываем, только пока играет её анимация: меч — в замахе,
				# арбалет — при выстреле, кирка — в работе (и между ударами).
				var gear := "stow"
				if view.player != null and view.player.is_playing():
					var anim := view.player.current_animation
					if anim.begins_with("attack") or anim in ["spin", "charge", "shout"]:
						gear = "sword"
					elif anim.begins_with("shoot"):
						gear = "crossbow"
					elif anim.begins_with("work"):
						gear = "pick"
				elif h.working:
					gear = "pick"
				if view.hero_tools != null and view.hero_tools.offhand:
					gear = "dual" if gear == "sword" else "crossbow"
				_set_hero_gear(view, gear)
			if not h.alive and not view.is_dead():
				# Героя у орудия убивают на верху башни: тело остаётся там, а не падает внутрь её модели.
				view.die(false)
		HeroGearView.sync(view, h.gear, h)
		if id == my_id:
			_hero_light.position = pos + Vector3(0, 2.6, 0)
	for id in _heroes.keys():
		if not st.heroes.has(id):
			if is_instance_valid(_heroes[id]):
				_heroes[id].queue_free()
			_heroes.erase(id)


## У правого края макушка проецируется правее ног. Берём обе границы
## фигуры после сглаживания движения, даже если ноги уже ниже строки.
func _under_roster(view: UnitView, radius: float, rect: Rect2) -> bool:
	if not view.is_visible_in_tree() or view.is_dead():
		return false
	var feet := view.global_position
	var up := Vector3.UP * view.height
	var side := cam.global_basis.x * radius
	var low := cam.unproject_position(feet - side)
	var high := cam.unproject_position(feet + up + side)
	# _unit_in_frame допускает запас за краем экрана. Здесь нужен сам кадр.
	return rect.intersects(Rect2(low, high - low).abs()) and cam.is_position_in_frustum(feet + up * 0.5)


func _sync_enemies(dt: float) -> void:
	if _burrow_view == null and not st.burrows.is_empty():
		_burrow_view = _BurrowView.new()
		add_child(_burrow_view)
	if _burrow_view != null:
		_burrow_view.sync(st, fog, fx)
	var wielder: GameState.Hero = st.heroes.get(my_id)
	var blade := wielder != null and wielder.alive and wielder.mount < 0 and st.over == "" \
		and hud != null and not hud.ranged_primary and not hud.plan.visible and hud.abilities.selected == 0 \
		and not hud.choice_open() and not hud.gather_dir.is_zero_approx()
	var roster: Hud.Roster = hud.battle_roster() if hud != null and cam != null else null
	var roster_rect := roster.get_global_rect() if roster != null else Rect2()
	for id in st.enemies:
		var e: GameState.Enemy = st.enemies[id]
		var model_name := _enemy_model(e)
		var got: Variant = _enemies.get(id)
		var view: UnitView = null
		if is_instance_valid(got):
			view = got as UnitView
		elif _enemies.has(id):
			_enemies.erase(id)
		# Мышь и волк меняют модель на той же фигуре, как нож у работяги. Мёртвую не пересобираем.
		var held := false
		var held_pos := Vector3.ZERO
		var held_yaw := 0.0
		var held_seq := 0
		if view != null and String(view.get_meta("model", "")) != model_name and not view.is_dead():
			held = true
			held_pos = view.position
			held_yaw = view.rotation.y
			held_seq = int(view.get_meta("seq"))
			view.visible = false
			view.queue_free()
			_enemies.erase(id)
			view = null
		var fresh := view == null
		if fresh:
			view = _make_enemy(e, model_name)
			if held:
				# Удар в этот же кадр не глотаем: счётчик на новой модели ещё прежний.
				view.place(held_pos, held_yaw)
				view.set_meta("seq", held_seq)
			_enemies[id] = view
		var eid := int(id)
		var want_rise := _rising.has(eid)
		if want_rise:
			_rising.erase(eid)
		var pos := e.pos + Vector3(0, e.lift, 0)
		var feet := view.position if view is _DragonView and not e.alive else pos
		var known := fog.seen(e.pos.x, e.pos.z) if view is _PhoenixView else fog.known(e.pos.x, e.pos.z)
		var shown := known and _unit_in_frame(view, feet)
		if e.kind == "archlich":
			view.get_node("Aura").visible = e.alive and fog.seen(e.pos.x, e.pos.z)
		if not e.alive:
			if not view.is_dead():
				# За кадром труп уже лежит. В кадре — одно падение, свежий труп сразу на земле.
				if not shown:
					view.visible = false
					view.place(pos, e.yaw)
					_figure_die(view, false, true)
					view.set_offscreen(true)
				else:
					view.visible = true
					view.set_offscreen(false)
					if fresh and not held:
						_figure_die(view, false, true)
					else:
						if not fresh and not view is _DragonView:
							view.follow(pos, e.yaw, false, dt)
						_figure_die(view, false)
			else:
				view.visible = shown
				view.set_offscreen(not shown)
			if view is _DragonView:
				view.fall_step(dt)
			continue
		view.visible = shown
		view.set_offscreen(not shown)
		if shown:
			# В серой зоне фигура есть, но полоска и силуэт поверх тумана не рисуются. Факел остаётся.
			var seen := fog.seen(e.pos.x, e.pos.z)
			view.set_marks(seen and st.over == "")
			if e.kind == "elephant" and seen and _howdah_fire.erase(eid):
				view.howdah_recoil()
			view.sword_light(blade and seen and st.sword_reaches(wielder, e, hud.gather_dir))
			if e.kind == "shieldbearer":
				view.shield_down = e.shield_down
			var spec: Dictionary = Defs.ENEMIES[e.kind]
			if spec["move"] == "fly" or e.air:
				view.follow(pos, e.yaw, e.moving, dt)
				if view is _PhoenixView:
					view.animate(st, e, fog, dt, seen and st.over == "")
			else:
				view.follow_ground(_blade_contacts.get(eid, pos), e.yaw, e.moving, dt, st.time, spec)
			if seen and roster != null and _under_roster(view, float(spec["r"]), roster_rect):
				roster.mark_enemy_overlap()
				roster = null # Для всей сводки достаточно одного пересечения за кадр.
			var show_bar: bool = e.bridge_builder or spec.get("bar", false)
			view.set_hp(e.hp / e.max_hp, show_bar)
			if e.wave_rank > 0 and seen and st.over == "":
				if _wave_aura == null:
					_wave_aura = _WaveAura.new()
					add_child(_wave_aura)
					_wave_aura.setup(fog)
				_wave_aura.add_ring(view.position, spec.r, e.wave_rank)
		else:
			view.place(pos, e.yaw)
		if e.act_seq != int(view.get_meta("seq")):
			view.set_meta("seq", e.act_seq)
			if shown:
				if e.kind == "dark_mage":
					view.charge_spell("blob")
				var d: Dictionary = Defs.ENEMIES[e.kind]
				if view is _CyclopsView:
					view.strike(e.cyclops_throw, float(d["alen"]))
				else:
					view.act(d.get("anim_attack", "attack"), float(d.get("alen", 0.7)))
				# На гребне тоже выше меча, но там укус. Высота снимка округлена до дециметра.
				if view is _DragonView and e.lift >= float(d["alt"]) - 0.1:
					view.breathe("frost" if e.kind == "ice_dragon" else "fire")
		if e.kind == "dark_mage" and e.attack_t < 0.0:
			view.charge_spell("")
		if shown:
			view.set_pose(e.pose)
			if want_rise:
				view.play_rise()
	if _wave_aura != null:
		_wave_aura.finish()
	_blade_contacts.clear()
	for id in _howdah_fire.keys():
		if st.enemies.has(id) or _clock - float(_howdah_fire[id]) > 0.2:
			_howdah_fire.erase(id)
	for id in _enemies.keys():
		if st.enemies.has(id):
			continue
		var gone: Variant = _enemies[id]
		if is_instance_valid(gone) and gone is _CentipedeView and st.burrows.has(id):
			var hole: Dictionary = st.burrows[id]
			if hole.sent > 0:
				var at: Vector3 = hole.entry
				gone.visible = fog.known(at.x, at.z)
				gone.dive(hole, dt)
				continue
		if is_instance_valid(gone):
			var node := gone as Node3D
			node.visible = false
			node.queue_free()
		_enemies.erase(id)
		_rising.erase(int(id))


func _sync_hero_effects(dt: float) -> void:
	var aim: GameState.Hero = null
	if hud != null and hud.abilities.selected == 3 and not _look and st.over == "":
		aim = st.heroes.get(my_id)
	_hero_effects.sync(st, fog, dt, _enemies, cam.global_basis, _soldiers, _shots, aim)


## За двумя бойцами, поднимающимися у одного участка, остаётся одна лестница.
## Занятый пост сохраняет её до отзыва даже у подключившегося в середине ночи.
func _wall_ladder(u: GameState.Soldier) -> GameState.Struct:
	var wall: GameState.Struct
	if u.ladder >= 0 and u.ladder < st.structs.size():
		wall = st.structs[u.ladder]
	elif u.crew < 0 and u.pos.y > Defs.WALL_TOP:
		wall = st._outer_wall_at(u.pos.x, u.pos.z)
		if wall != null:
			wall = st.ladder_access(wall)
	if wall == null or wall.kind != "wall" or wall.tier < 2 or not wall.alive() or st.is_stair_wall(wall):
		return null
	return wall


func _sync_soldiers(dt: float) -> void:
	var occupied := {}
	for id in st.soldiers:
		var u: GameState.Soldier = st.soldiers[id]
		var got: Variant = _soldiers.get(id)
		var view: UnitView = null
		if is_instance_valid(got):
			view = got as UnitView
		elif _soldiers.has(id):
			_soldiers.erase(id)
		if u.hidden:
			if view != null:
				view.queue_free()
				_soldiers.erase(id)
			continue
		var model_name := Models.soldier_model(u.kind, u.kind == "worker" and st.knives())
		var veteran := u.veteran()
		var veteran_model := veteran and u.kind == "swordsman" and Models.has("swordsman_veteran")
		if veteran_model:
			model_name = "swordsman_veteran"
			# Опыт приходит в момент попадания. Дадим мечнику закончить взмах в прежнем облике.
			if view != null and view.busy() and view.visible and u.alive:
				model_name = String(view.get_meta("model"))
		var replaced := false
		var held_seq := 0
		if view != null and String(view.get_meta("model", "")) != model_name and not view.is_dead():
			replaced = true
			held_seq = int(view.get_meta("seq"))
			view.visible = false
			view.queue_free()
			_soldiers.erase(id)
			view = null
		var fresh := view == null
		if fresh:
			var spec: Dictionary = Defs.SOLDIERS[u.kind]
			view = _FlierView.new(st, u.id, false) if u.kind == "griffin" else UnitView.new()
			add_child(view)
			# В тени стены лунный блик отделяет шлемы и щиты от земли.
			if u.kind != "worker":
				view.moon_rim = 0.82
			# Синий силуэт как у героя, но слабее: за стеной свой строй читается, героя не перекрывает.
			view.setup(model_name, Color(0.3, 0.5, 0.9), Color(0.35, 0.75, 1.0), float(spec["h"]), Color(0.35, 0.65, 1.0, 0.32), true)
			view.walk_speed = clampf(float(spec["speed"]) / 2.4, 0.6, 2.2)
			view.set_meta("seq", u.act_seq if not replaced else held_seq)
			view.set_meta("model", model_name)
			view.place(u.pos, u.yaw)
			_soldiers[id] = view
		var shown := fog.known(u.pos.x, u.pos.z) and _unit_in_frame(view, u.pos)
		if u.web_left > 0.0 or view.has_node("Silk"):
			Models.BroodView.sync(view, u.alive and u.web_left > 0.0 and shown and fog.seen(u.pos.x, u.pos.z))
		if not veteran_model and (veteran or view.has_meta("veteran_mark")):
			_soldier_mark(view, st.over == "" and veteran and u.alive and shown and fog.seen(u.pos.x, u.pos.z))
		if not u.alive:
			if not view.is_dead():
				if u.kind in ["archer", "longbow", "mage"]:
					view.ladder_pose(false, 0.0)
				if u.kind == "worker":
					_sync_cart(view, u, dt, false)
				if not shown or (fresh and not replaced):
					view.visible = shown
					view.place(u.pos, u.yaw)
					view.die(false, NAN, true)
					view.set_offscreen(not shown)
				else:
					view.visible = true
					view.set_offscreen(false)
					if not fresh:
						view.follow(u.pos, u.yaw, false, dt)
					view.die(false)
			else:
				view.visible = shown
				view.set_offscreen(not shown)
			continue
		view.visible = shown
		view.set_offscreen(not shown)
		if shown:
			view.follow(u.pos, u.yaw, u.moving, dt)
		else:
			view.place(u.pos, u.yaw)
		if u.kind in ["archer", "longbow", "mage"]:
			var wall := _wall_ladder(u)
			if wall != null:
				occupied[wall.id] = true
			var climbing := shown and u.ladder >= 0 and wall != null
			var lift := 0.0
			if climbing:
				var foot := st.ladder_end(wall, false)
				lift = (view.position.y - foot.y) * Defs.WALL2_TOP / (st.ladder_end(wall, true).y - foot.y)
			# От верхней перекладины до центра площадки ноги уже идут по настилу.
			view.ladder_pose(climbing and lift < Defs.WALL2_TOP - 0.04, lift)
		view.set_hp(u.hp / u.max_hp if st.over == "" else 1.0)
		if u.kind == "worker":
			_sync_cart(view, u, dt, shown)
			if u.act_seq != int(view.get_meta("seq")):
				view.set_meta("seq", u.act_seq)
				if shown and u.attack_t >= 0.0:
					view.act("attack", Defs.KNIFE_ALEN)
			if shown and u.working and u.attack_t < 0.0 and not view.busy():
				view.act("work", Defs.WORKER_STRIKE)
		elif u.act_seq != int(view.get_meta("seq")):
			view.set_meta("seq", u.act_seq)
			if shown:
				var spec: Dictionary = Defs.SOLDIERS[u.kind]
				view.act("attack", float(spec["alen"]))
				if u.kind == "mage":
					view.charge_spell("frost" if u.spell == "frost" else "ball")
				elif u.kind == "dark_mage":
					view.charge_spell("blob")
		if u.kind == "mage" or u.kind == "dark_mage":
			if u.attack_t < 0.0:
				view.charge_spell("")
			elif shown and u.kind == "mage" and u.spell != "":
				view.charge_spell("frost" if u.spell == "frost" else "ball")
	for id: int in _ladders:
		if not occupied.has(id):
			_structs[id].show_ladder(false)
	for id: int in occupied:
		if not _ladders.has(id):
			_structs[id].show_ladder(true)
	_ladders = occupied
	for id in _soldiers.keys():
		if st.soldiers.has(id):
			continue
		var gone: Variant = _soldiers[id]
		if is_instance_valid(gone):
			var node := gone as Node3D
			node.visible = false
			node.queue_free()
		_soldiers.erase(id)


func _sync_cart(view: UnitView, u: GameState.Soldier, dt: float, shown: bool) -> void:
	var cart := view.get_node_or_null("Cart") as CartView
	if not u.alive or u.depot_id < 0:
		if cart != null:
			cart.queue_free()
		return
	if not shown:
		return
	if cart == null:
		cart = CartView.new()
		cart.name = "Cart"
		view.add_child(cart)
	cart.sync(u.cart_wood, u.cart_stone, u.cart_iron, dt)


## Знак следует за фигурой и удаляется вместе с ней. В тумане и после гибели его нет.
func _soldier_mark(view: UnitView, show_mark: bool) -> void:
	var mark: Label3D
	if view.has_meta("veteran_mark"):
		mark = view.get_meta("veteran_mark")
		mark.visible = show_mark
	elif show_mark:
		mark = Label3D.new()
		mark.text = "★"
		mark.font_size = 48
		mark.pixel_size = 0.008
		# Смещение на самой надписи сохраняет знамя командира при повороте камеры.
		mark.offset = Vector2(-72, 0)
		mark.modulate = Color(1.0, 0.8, 0.16)
		mark.outline_size = 10
		mark.outline_modulate = Color(0.18, 0.09, 0.02)
		mark.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		mark.position.y = view.height + 1.05
		view.add_child(mark)
		view.set_meta("veteran_mark", mark)


func _sync_shots(dt: float) -> void:
	for id in st.shots:
		var s: GameState.Shot = st.shots[id]
		var pos := _CyclopsView.flight(s) if s.foe_kind == "cyclops" else s.pos
		var node: Node3D = _shots.get(id)
		if node == null:
			node = _make_shot(s.kind)
			# На клиенте в снимке нет стороны выстрела.
			if s.kind == "boulder" or ((s.foe or sim == null) and s.kind in ["arrow", "fire_arrow", "blob"]):
				node.set_meta("incoming", s)
			add_child(node)
			node.position = pos
			_shots[id] = node
			if s.foe_kind == "cyclops":
				var caster := _enemies.get(s.owner) as _CyclopsView
				if is_instance_valid(caster):
					caster.release(dt)
		node.position = node.position.lerp(pos, minf(dt * 40.0, 1.0)) if sim == null else pos
		if s.kind == "curse":
			(node as _ArchlichView).sync(s, st, fog)
			continue
		if s.kind == "cloud":
			# На земле нельзя ни наклонять круг по последней касательной, ни догонять центр.
			node.visible = fog.known(s.pos.x, s.pos.z)
			if node.visible:
				if s.arc == 0.0:
					node.position = s.pos
				(node as LichCloud).sync(s, st)
			continue
		if s.dir.length() > 0.01 and absf(s.dir.normalized().y) < 0.99:
			node.look_at(node.position + s.dir, Vector3.UP)
		if s.kind == "boulder":
			node.rotate_object_local(Vector3.RIGHT, _clock * 5.0)
		if s.kind == "enemy_ball":
			node.visible = fog.seen(s.pos.x, s.pos.z) and fog.seen(node.position.x, node.position.z)
			continue
		node.visible = fog.known(s.pos.x, s.pos.z)
		if s.kind == "fire_arrow":
			_arrow_lit(node, node.visible)
		elif s.kind == "arrow" or s.kind == "bolt":
			_sync_arrow_glint(node, s)
	for id in _shots.keys():
		if not st.shots.has(id):
			_shots[id].queue_free()
			_shots.erase(id)


func _sync_arrow_glint(node: Node3D, s: GameState.Shot) -> void:
	var glint := node.get_node_or_null(^"Glint") as MeshInstance3D
	# Модель видна и на разведанной земле. Блик — только в текущем обзоре,
	# в том числе в точке, до которой клиент уже довёл модель.
	if _night <= 0.0 or not fog.seen(s.pos.x, s.pos.z) \
			or (sim == null and not fog.seen(node.position.x, node.position.z)):
		if glint != null:
			glint.hide()
		return
	if glint == null:
		glint = _add_arrow_glint(node, s.kind)
	glint.show()
	glint.transparency = 1.0 - smoothstep(0.0, 1.0, _night)


## При первой видимой стреле Metal может задержать кадр на подготовку
## материала блика. Собираем образец при загрузке, вне всех слоёв камеры.
func _prepare_arrow() -> void:
	var arrow := _make_shot("arrow")
	_add_arrow_glint(arrow, "arrow")
	for part: MeshInstance3D in arrow.find_children("*", "MeshInstance3D", true, false):
		part.layers = 0
	add_child(arrow)
	# Держим до отрисовки первого кадра, иначе Godot успеет подготовить только сетку.
	RenderingServer.frame_post_draw.connect(arrow.queue_free, CONNECT_ONE_SHOT)


func _add_arrow_glint(node: Node3D, kind: String) -> MeshInstance3D:
	if _arrow_glint_mesh == null:
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://shaders/arrow_glint.gdshader")
		mat.set_shader_parameter("fog_tex", fog.tex)
		mat.set_shader_parameter("half_size", Defs.HALF)
		_arrow_glint_mesh = PlaneMesh.new()
		_arrow_glint_mesh.size = Vector2(0.24, 1.45)
		_arrow_glint_mesh.material = mat
	var glint := MeshInstance3D.new()
	glint.name = "Glint"
	glint.mesh = _arrow_glint_mesh
	glint.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	glint.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	# Остриё смотрит в −Z, начало блика чуть заходит на оперение.
	glint.position.z = (0.66 if kind == "bolt" else 0.31) + _arrow_glint_mesh.size.y * 0.5
	node.add_child(glint)
	return glint


func _make_shot(kind: String) -> Node3D:
	if kind == "enemy_ball":
		return Fx.enemy_ball()
	if kind == "curse":
		return _ArchlichView.new()
	if kind == "cloud":
		return LichCloud.new(fog.tex, terrain.noise_tex)
	# У горящей стрелы и сгустков нет glb: собираются ниже. has() на пустое имя пишет «Нет модели».
	if kind not in ["fire_arrow", "fireball", "blob", "yard_ball"] and Models.has(kind):
		return Models.make(kind)
	if kind == "fireball" or kind == "blob" or kind == "frost":
		return _make_spell_orb(kind)
	var node := Node3D.new()
	var mi := MeshInstance3D.new()
	var mat := StandardMaterial3D.new()
	if kind == "yard_ball":
		var ball := SphereMesh.new()
		ball.radius = 0.26
		ball.height = 0.52
		mi.mesh = ball
		mat.albedo_color = Color("302b28")
		mat.metallic = 0.65
		mat.roughness = 0.36
		mat.emission_enabled = true
		mat.emission = Color("993812")
	elif kind == "boulder":
		var ball := SphereMesh.new()
		ball.radius = 0.42
		ball.height = 0.84
		mi.mesh = ball
		mat.albedo_color = Color(0.5, 0.48, 0.45)
	else:
		var box := BoxMesh.new()
		box.size = Vector3(0.07, 0.07, 1.4 if kind == "bolt" else 0.8)
		mi.mesh = box
		mat.albedo_color = Color(0.75, 0.62, 0.4)
		if kind == "fire_arrow":
			mat.albedo_color = Color(1.0, 0.55, 0.16)
			mat.emission_enabled = true
			mat.emission = Color(1.0, 0.42, 0.06)
			mat.emission_energy_multiplier = 3.2
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.material_override = mat
	node.add_child(mi)
	if kind == "fire_arrow":
		_dress_fire_arrow(node)
	return node


## Огненный шар, фиолетовый сгусток и морозный импульс: шар со свечением и OmniLight.
func _make_spell_orb(kind: String) -> Node3D:
	var node := Node3D.new()
	# Огненный шар чуть крупнее и ярче blob/frost: с игровой камеры иначе теряется.
	var col := Color(1.0, 0.45, 0.12)
	var emit := Color(1.0, 0.35, 0.05)
	var radius := 0.48
	var energy := 3.0
	var reach := 9.0
	var glow := 5.0
	match kind:
		"blob":
			col = Color(0.62, 0.22, 1.0)
			emit = Color(0.55, 0.15, 1.0)
			radius = 0.32
			energy = 1.7
			reach = 5.5
			glow = 4.2
		"frost":
			col = Color(0.55, 0.85, 1.0)
			emit = Color(0.35, 0.75, 1.0)
			radius = 0.28
			energy = 1.9
			reach = 5.0
			glow = 4.2
	var ball := SphereMesh.new()
	ball.radius = radius
	ball.height = radius * 2.0
	var mi := MeshInstance3D.new()
	mi.mesh = ball
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.emission_enabled = true
	mat.emission = emit
	mat.emission_energy_multiplier = glow
	mat.roughness = 0.35
	mi.material_override = mat
	node.add_child(mi)
	var light := OmniLight3D.new()
	light.light_color = col
	light.omni_range = reach
	light.omni_attenuation = 1.35
	light.light_energy = energy
	light.shadow_enabled = false
	node.add_child(light)
	return node


## Наконечник светится, а уже выпущенные частицы остаются в мире: стрела уходит, хвост короткий.
func _dress_fire_arrow(node: Node3D) -> void:
	var tip := Vector3(0, 0, -0.35)
	var light := OmniLight3D.new()
	light.light_color = Defs.TORCH_COLOR
	light.omni_range = 3.6
	light.omni_attenuation = 1.5
	light.light_energy = 1.35
	light.shadow_enabled = false
	light.position = tip
	node.add_child(light)
	var parts: Array = UnitView.make_flames()
	var flame: CPUParticles3D = parts[0]
	var sparks: CPUParticles3D = parts[1]
	flame.position = tip
	flame.amount = 9
	flame.lifetime = 0.18
	flame.initial_velocity_min = 0.35
	flame.initial_velocity_max = 0.8
	flame.scale_amount_min *= 0.75
	flame.scale_amount_max *= 0.75
	flame.preprocess = 0.0
	flame.local_coords = false
	sparks.position = tip
	sparks.amount = 5
	sparks.lifetime = 0.22
	sparks.initial_velocity_min = 0.25
	sparks.initial_velocity_max = 0.7
	sparks.spread = 22.0
	sparks.scale_amount_min *= 0.55
	sparks.scale_amount_max *= 0.55
	sparks.preprocess = 0.0
	sparks.local_coords = false
	node.add_child(flame)
	node.add_child(sparks)
	node.set_meta("lit", false)


func _arrow_lit(node: Node3D, on: bool) -> void:
	if bool(node.get_meta("lit", false)) == on:
		return
	node.set_meta("lit", on)
	for c in node.get_children():
		if c is CPUParticles3D:
			var p := c as CPUParticles3D
			p.emitting = on
			if on:
				p.restart()


func _preview_yards() -> void:
	for s in st.yards.houses:
		var view := _structs[s.id]
		if s.built:
			view.visible = true
			continue
		var pos := hud.plan.plot_position(s)
		view.visible = pos.is_finite()
		if view.visible:
			view.position = pos


func _preview_outer_wall() -> void:
	var hero: GameState.Hero = st.heroes.get(my_id)
	var nearest: StructView = null
	var distance := INF
	if hero != null and hero.alive and hero.mount < 0 and st.over == "":
		for view in _outer_sites:
			var site := view.s
			if site.built or not fog.seen(site.pos.x, site.pos.z):
				continue
			var d := Vector2(site.pos.x - hero.pos.x, site.pos.z - hero.pos.z).length()
			if d < distance:
				distance = d
				nearest = view
	for view in _outer_sites:
		if view != nearest and view.wall_preview_visible():
			view.preview_wall(0.0, false)
	if nearest == null:
		return
	var reach := st._use_reach(nearest.s)
	var strength := 1.0 - smoothstep(reach, reach + 4.0, distance)
	var volume := distance <= reach and not st.is_night() and Defs.can_pay(st.stock, Defs.RING_COST) \
		and not _wall_in_combat(hero)
	nearest.preview_wall(strength, volume)


## Учитываем только бой у своего героя. Нападение на дальний пост не мешает стройке.
func _wall_in_combat(hero: GameState.Hero) -> bool:
	if (hero.attack_cd > 0.0 and hero.act != "work") or hero.shoot_cd > 0.0 or hero.ability_lock > 0.0:
		_wall_combat_until = _clock + _WALL_COMBAT_HOLD
	if _clock < _wall_combat_until:
		return true
	for id in st.enemies:
		var e: GameState.Enemy = st.enemies[id]
		if not e.alive:
			continue
		var gap := Vector2(e.pos.x - hero.pos.x, e.pos.z - hero.pos.z)
		if gap.length_squared() <= Defs.AUTO_THREAT_RANGE * Defs.AUTO_THREAT_RANGE and fog.seen(e.pos.x, e.pos.z):
			_wall_combat_until = _clock + _WALL_COMBAT_HOLD
			return true
	return false


func _sync_burn() -> void:
	for view in _structs:
		if view.has_burn():
			view.show_burn(fog.known(view.s.pos.x, view.s.pos.z))


func _sync_bags() -> void:
	for id in st.bags:
		if not _bags.has(id):
			var bag: GameState.Bag = st.bags[id]
			var node := _crystal_pile() if bag.kind == "crystal" else (Models.make("loot_bag") if Models.has("loot_bag") else _make_shot("boulder"))
			var p := bag.pos
			node.position = Vector3(p.x, st.ground(p.x, p.z), p.z)
			add_child(node)
			_bags[id] = node
	for id in _bags.keys():
		if not st.bags.has(id):
			_bags[id].queue_free()
			_bags.erase(id)


## Россыпь — та же модель, что залежь кристаллов, только мельче и горсткой, чтобы не спутать с мешком.
func _crystal_pile() -> Node3D:
	var root := Node3D.new()
	var spots: Array[Vector3] = []
	spots.append(Vector3(0.0, 0.0, 0.0))
	spots.append(Vector3(0.34, 0.0, 0.16))
	spots.append(Vector3(-0.22, 0.0, 0.28))
	var yaws: Array[float] = []
	yaws.append(0.2)
	yaws.append(1.7)
	yaws.append(2.8)
	for i in spots.size():
		var gem := Models.make("crystal_node") if Models.has("crystal_node") else _make_shot("boulder")
		gem.scale = Vector3.ONE * 0.38
		gem.position = spots[i]
		gem.rotation.y = yaws[i]
		root.add_child(gem)
	var light := OmniLight3D.new()
	light.light_color = Defs.RES_COLOR["crystal"]
	light.light_energy = 0.55
	light.omni_range = 3.4
	light.shadow_enabled = false
	light.position = Vector3(0.0, 0.45, 0.0)
	root.add_child(light)
	return root


# ---------- камера, туман, свет ----------

func _following() -> bool:
	return not hud.placing_depot() and not _free_cam and not _look and _look_back <= 0.0


func _update_camera(dt: float) -> void:
	var h: GameState.Hero = st.heroes.get(my_id)
	var mounted := h != null and h.mount >= 0
	# метка прицела у орудия: видно, куда упадёт снаряд, и можно целиться без мыши
	var show_reload := false
	var risk := false
	_aim_mark.visible = mounted and h.alive and st.over == ""
	if _aim_mark.visible:
		var weapon: String = st.structs[h.mount].weapon
		var spread := float(Defs.WEAPONS[weapon].get("radius", 1.2)) if weapon != "" else 1.2
		var target := st.weapon_target(st.structs[h.mount], _aim)
		show_reload = (weapon in ["catapult", "yard_cannon", "field_cannon"] or st.structs[h.mount].hot_until > st.time) and not hud.plan.visible and st.over == ""
		risk = weapon == "catapult" and st.boulder_risk(target)
		if risk:
			_draw_aim_mark(target, spread, Color("ff332b", 0.97))
		else:
			_draw_aim_mark(target, spread)
	elif h != null and h.alive and hud.abilities.selected != 0 and st.over == "" and not _look:
		_aim_mark.visible = get_viewport().get_visible_rect().has_point(_ability_mouse) and not hud.over_panel(_ability_mouse)
		if _aim_mark.visible:
			if hud.abilities.selected == 4:
				var radius := float(Defs.SPELL_RADIUS.get(h.spell, 0.0))
				var valid := st.spell_target_visible(_aim)
				var tint := Color("78f5b2") if h.spell == "heal" else Color("ffac51")
				_draw_aim_mark(_aim, radius, Color(tint if valid else Color("d45e65"), 0.8), 0.105)
			else:
				_draw_aim_mark(_aim, 0.65)
	var follow := h != null and _following()
	if follow:
		var focus := h.pos
		if mounted:
			var tower := st.structs[h.mount]
			focus = Vector3(tower.pos.x, tower.top, tower.pos.z)
		var lead := Vector3(_aim.x - focus.x, 0, _aim.z - focus.z)
		lead = lead.limit_length(26.0 if mounted else 7.0) * (0.42 if mounted else 0.14)
		_cam_at = _cam_at.lerp(focus + lead * (1.0 - _spawn_view), minf(dt * 6.0, 1.0))
	# Возврат из обзора: 10 с после отпускания Z; если герой пошёл — сразу.
	if not _look and _look_back > 0.0:
		if h != null and h.moving:
			_look_back = 0.0
		else:
			_look_back = maxf(_look_back - dt, 0.0)
	# Поворот обзора: 10 с держится, потом цель сходит на нет.
	# Текущий угол всегда догоняет цель с одной скоростью: 45° за секунду.
	if hud.placing_depot():
		_cam_yaw_goal = _cam_yaw
	elif _yaw_back > 0.0:
		_yaw_back = maxf(_yaw_back - dt, 0.0)
	else:
		_cam_yaw_goal = 0.0
	_cam_yaw = move_toward(_cam_yaw, _cam_yaw_goal, dt * (PI / 4.0))
	var dist := _zoom * (1.8 if mounted else 1.0)
	var pitch := deg_to_rad(60.0 if mounted else 56.0)
	# В первый раз смотрим поверх зубцов цитадели. После выхода со старта
	# плавно возвращаем обычный наклон, не поворачивая оси движения.
	if _spawn_view > 0.0:
		if _spawn_view < 1.0 or _look or mounted or h == null or h.pos.distance_to(Defs.HERO_SPAWN) > 3.0:
			_spawn_view = move_toward(_spawn_view, 0.0, dt)
		pitch = lerpf(pitch, deg_to_rad(75.0), _spawn_view)
		dist *= lerpf(1.0, 0.9, _spawn_view)
	var shake := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * fx.shake * 0.6
	cam.position = _cam_at + Vector3(sin(_cam_yaw) * cos(pitch), sin(pitch), cos(_cam_yaw) * cos(pitch)) * dist + shake
	# у южного края камера висит уже над горами за полем — не даём ей уйти в склон
	cam.position.y = maxf(cam.position.y, map.height_any(cam.position.x, cam.position.z) + 3.0)
	cam.look_at(_cam_at + shake * 0.5, Vector3.UP)
	if follow and show_reload and st.structs[h.mount].weapon == "catapult":
		_frame_catapult()
	if sfx != null:
		sfx.camera_right = cam.global_basis.x
	if show_reload and not cam.is_position_behind(_aim_mark.position):
		var left := st.structs[h.mount].cd if sim != null else float(_loaded_at.get(h.mount, 0.0)) - _clock
		left = maxf(left, st.structs[h.mount].hot_until - st.time)
		hud.catapult_hint(cam.unproject_position(_aim_mark.position), left, risk)
	else:
		hud.catapult_hint(Vector2.ZERO, 0.0, false)


## Дотягиваем камеру только у края. Лучи через углы свободной части кадра
## задают четыре плоскости даже тогда, когда цель уже за камерой.
func _frame_catapult() -> void:
	var area := hud.catapult_frame()
	if not area.has_area():
		return
	var box := _aim_mark.get_aabb()
	box.position += _aim_mark.position
	var upper_left := cam.project_ray_normal(area.position)
	var lower_right := cam.project_ray_normal(area.end)
	var right := cam.basis.x
	var back := right.cross(Vector3.UP)
	# Сначала вдоль земли в глубину: от неё зависит доступная ширина.
	_fit_aim_edge(box, right.cross(upper_left), back)
	_fit_aim_edge(box, lower_right.cross(right), back)
	_fit_aim_edge(box, cam.basis.y.cross(upper_left), right)
	_fit_aim_edge(box, lower_right.cross(cam.basis.y), right)


func _fit_aim_edge(box: AABB, normal: Vector3, axis: Vector3) -> void:
	# Нормаль смотрит наружу. Переносим край до самой выступающей точки кольца.
	var excess := normal.dot(box.get_support(normal) - cam.position)
	if excess > 0.0:
		var shift := axis * (excess / normal.dot(axis))
		cam.position += shift
		_cam_at += shift


func _make_aim_mark() -> MeshInstance3D:
	var mark := MeshInstance3D.new()
	mark.mesh = ImmediateMesh.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.no_depth_test = true  # метка — часть интерфейса, её не должны закрывать кочки и деревья
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mark.material_override = mat
	mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mark)
	return mark


## Четыре дуги и ромб видны и внутри кольца, пока игрок ещё не сдвинул прицел.
func _mark_boulder(id: int, at: Vector3) -> void:
	var mark := _make_aim_mark()
	_boulder_marks[id] = mark
	mark.position = at
	var mat := mark.material_override as StandardMaterial3D
	mat.albedo_color = Color("78f7ff", 0.96)
	var mesh: ImmediateMesh = mark.mesh
	var radius := float(Defs.WEAPONS["catapult"]["radius"]) - 1.0
	for i in 4:
		_mark_arc(mesh, at, radius, 0.22, i * 12 + 2, 8)
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for dir: Vector3 in [Vector3.FORWARD, Vector3.LEFT, Vector3.RIGHT, Vector3.BACK]:
		mesh.surface_add_vertex(dir * 0.85 + Vector3.UP * 0.2)
	mesh.surface_end()


## Кольцо на земле вокруг точки прицела; ложится по рельефу.
func _draw_aim_mark(at: Vector3, radius: float, tint: Color = Color(1.0, 0.85, 0.35, 0.9), line_width: float = 0.0) -> void:
	_aim_mark.position = at
	var mat := _aim_mark.material_override as StandardMaterial3D
	if mat != null:
		mat.albedo_color = tint
	var mesh: ImmediateMesh = _aim_mark.mesh
	mesh.clear_surfaces()
	var width := line_width if line_width > 0.0 else clampf(radius * 0.09, 0.16, 0.4)
	_mark_arc(mesh, at, radius, width, 0, 48)


func _mark_arc(mesh: ImmediateMesh, at: Vector3, radius: float, width: float, start: int, steps: int) -> void:
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in range(start, start + steps + 1):
		var a := TAU * i / 48.0
		for r in [radius - width, radius + width]:
			var x: float = at.x + cos(a) * r
			var z: float = at.z + sin(a) * r
			mesh.surface_add_vertex(Vector3(x, st.ground(x, z) + 0.2, z) - at)
	mesh.surface_end()


## Подсказка под курсором. Ключи tip= показывают её без мыши.
func _update_hover() -> void:
	if hud == null or cam == null or _hover_ring == null:
		return
	if hud.plan.visible:
		_hover_ring.visible = false
		hud.hover_tip(PackedStringArray(), Vector2.ZERO)
		return
	var mouse := hud.touch.cursor if hud.touch else get_viewport().get_mouse_position()
	if hud.placing_depot():
		_hover_ring.visible = false
		hud.depot_focus = _cam_at
		if hud.touch:
			mouse = hud.touch.depot_at if hud.touch.depot_at.is_finite() else get_viewport().get_visible_rect().get_center()
		_placement.preview(hud, terrain, cam, mouse)
		return
	if hud.abilities.visible and hud.abilities.get_global_rect().has_point(mouse):
		_hover_ring.visible = false
		hud.hover_tip(hud.abilities.tip_at(st.heroes.get(my_id), mouse, st), mouse)
		return
	var blocked := hud.choice_open() or hud.abilities.selected != 0 or hud.over_panel(mouse) or (hud.touch and (hud.touch.growth or not mouse.is_finite()))
	var pick := {} if blocked else _hover_pick()
	if pick.is_empty():
		_hover_ring.visible = false
		hud.hover_tip(PackedStringArray(), Vector2.ZERO)
		return
	var at: Vector3 = pick["at"]
	var radius: float = pick["radius"]
	var lines: PackedStringArray = pick["lines"]
	var anchor: Vector2 = pick["anchor"]
	_hover_ring.visible = radius > 0.0
	if _hover_ring.visible:
		_draw_hover_ring(at, radius)
	hud.hover_tip(lines, anchor, pick.get("structure"))


func _hover_pick() -> Dictionary:
	var forced := String(args.get("tip", ""))
	if forced == "gate":
		var gate := _south_gate()
		if gate == null:
			return {}
		return _struct_tip(gate, false)
	if forced == "enemy":
		var foe := _first_seen_enemy()
		if foe == null:
			return {}
		return _enemy_tip(foe, false)
	if forced == "soldier":
		var man := _first_soldier()
		if man == null:
			return {}
		return _soldier_tip(man, false)
	return _hover_under_cursor()


func _hover_under_cursor() -> Dictionary:
	var mouse := hud.touch.cursor if hud.touch else get_viewport().get_mouse_position()
	var origin := cam.project_ray_origin(mouse)
	var dir := cam.project_ray_normal(mouse)
	var best_t := 1.0e9
	var best: Dictionary = {}
	for s: GameState.Struct in st.structs:
		if s.kind == "watchtower" and not s.built:
			# У каждого контура свой обзор и свой объём для луча. Между ними можно навести на врага.
			for at in st.watch_candidates(s):
				if not fog.seen(at.x, at.z):
					continue
				var box := AABB(at - Vector3(1, 0, 1), Vector3(2, 1.1, 2))
				var hit := _ray_aabb(origin, dir, box)
				if hit >= 0.0 and hit < best_t:
					best_t = hit
					best = _struct_tip(s, true, box)
			continue
		if not _struct_seen(s):
			continue
		var t := _ray_aabb(origin, dir, _struct_aabb(s))
		if t < 0.0 or t >= best_t:
			continue
		best_t = t
		best = _struct_tip(s, true)
	# Защиту от орудий запрашиваем один раз, даже если луч пересёк весь строй.
	var foe: GameState.Enemy = null
	for id in st.enemies:
		var e: GameState.Enemy = st.enemies[id]
		# В серой зоне фигура ещё есть, но игрок её сейчас не разбирает — как полоску здоровья.
		if not e.alive or not fog.seen(e.pos.x, e.pos.z):
			continue
		var t := _ray_enemy(origin, dir, e)
		if t < 0.0 or t >= best_t:
			continue
		best_t = t
		foe = e
	for id in st.soldiers:
		var u: GameState.Soldier = st.soldiers[id]
		if not u.alive or u.hidden:
			continue
		var t := _ray_soldier(origin, dir, u)
		if t < 0.0 or t >= best_t or not fog.seen(u.pos.x, u.pos.z):
			continue
		best_t = t
		foe = null
		best = _soldier_tip(u, true)
	if foe != null:
		return _enemy_tip(foe, true)
	if best.is_empty() and not st.moat_owner.is_empty():
		var hit: Variant = terrain.pick(origin, dir)
		if hit is Vector3 and fog.seen(hit.x, hit.z):
			var wall: GameState.Struct = st.moat_owner.get(WorldMap.cell_of(hit.x, hit.z))
			if wall != null:
				return _struct_tip(wall, true)
	return best


## Южные ворота: их одни, северные прорубы лежат на меньшем z.
func _south_gate() -> GameState.Struct:
	var best: GameState.Struct = null
	for s: GameState.Struct in st.structs:
		if s.kind != "gate":
			continue
		if best == null or s.pos.z > best.pos.z:
			best = s
	return best


## Порядок словаря — порядок появления. Стоянки раньше волны.
func _first_seen_enemy() -> GameState.Enemy:
	for id in st.enemies:
		var e: GameState.Enemy = st.enemies[id]
		if e.alive and fog.seen(e.pos.x, e.pos.z):
			return e
	return null


## Первый живой свой боец вне укрытия — для снимка подсказки ключом tip=soldier.
func _first_soldier() -> GameState.Soldier:
	for id in st.soldiers:
		var u: GameState.Soldier = st.soldiers[id]
		if u.alive and not u.hidden and fog.seen(u.pos.x, u.pos.z):
			return u
	return null


func _struct_seen(s: GameState.Struct) -> bool:
	if not s.built and s.kind in YardSites.KINDS:
		var view := _structs[s.id]
		return view.visible and fog.seen(view.position.x, view.position.z)
	if s.kind == "depot":
		return fog.known(s.pos.x, s.pos.z)
	if s.kind == "rwall" and not s.built and not _structs[s.id].wall_preview_visible():
		return false
	if s.kind == "rgate" and not s.built:
		return false
	if s.cells.is_empty():
		return fog.seen(s.pos.x, s.pos.z)
	for i in s.cells.size():
		if fog.seen_cell(s.cells[i]):
			return true
	return false


func _struct_tip(s: GameState.Struct, follow_mouse: bool, box := AABB()) -> Dictionary:
	if not box.has_volume():
		box = _struct_aabb(s)
	var center := Vector3(box.position.x + box.size.x * 0.5, 0.0, box.position.z + box.size.z * 0.5)
	var height := box.size.y
	var radius := maxf(box.size.x, box.size.z) * 0.5 + 0.35
	# Пунктир уже очерчивает участок. Общий круг у длинной секции закрыл бы полэкрана.
	if s.kind == "rwall" and (s.built or _structs[s.id].wall_mark_visible()):
		radius = 0.0
	var focus := Vector3(center.x, st.ground(center.x, center.z) + height * 0.55, center.z)
	return {
		"at": center,
		"radius": radius,
		"structure": s,
		"lines": _struct_lines(s),
		"anchor": _tip_anchor(focus, follow_mouse),
	}


func _enemy_tip(e: GameState.Enemy, follow_mouse: bool) -> Dictionary:
	var info: Dictionary = Defs.ENEMIES[e.kind]
	var height := float(info["h"])
	var focus := Vector3(e.pos.x, e.pos.y + e.lift + height * 0.75, e.pos.z)
	var radius := maxf(float(info["r"]) * 2.2, 1.2)
	return {
		"at": Vector3(e.pos.x, 0.0, e.pos.z),
		"radius": radius,
		"lines": _enemy_lines(e),
		"anchor": _tip_anchor(focus, follow_mouse),
	}


func _soldier_tip(u: GameState.Soldier, follow_mouse: bool) -> Dictionary:
	var info: Dictionary = Defs.SOLDIERS[u.kind]
	var height := float(info["h"])
	var focus := Vector3(u.pos.x, u.pos.y + height * 0.75, u.pos.z)
	var radius := maxf(float(info["r"]) * 2.2, 1.2)
	return {
		"at": Vector3(u.pos.x, 0.0, u.pos.z),
		"radius": radius,
		"lines": _soldier_lines(u),
		"anchor": _tip_anchor(focus, follow_mouse),
	}


func _tip_anchor(focus: Vector3, follow_mouse: bool) -> Vector2:
	if follow_mouse:
		return hud.touch.cursor if hud.touch else get_viewport().get_mouse_position()
	var view := get_viewport().get_visible_rect().size
	# Цель за краем кадра: не прижимать панель к ресурсам в левом углу.
	# Объявление дня и ночи висит по центру, свободное место — под миникартой.
	if cam.is_position_behind(focus):
		return _tip_aside(view)
	var p := cam.unproject_position(focus)
	if p.x < 8.0 or p.y < 8.0 or p.x > view.x - 8.0 or p.y > view.y - 8.0:
		return _tip_aside(view)
	# Объявление по центру. Панель уводим ниже объекта, чтобы название не легло на него.
	return p + Vector2(36, 86)


func _tip_aside(view: Vector2) -> Vector2:
	return Vector2(view.x - 300.0, 250.0)


## Ярус только у того, что улучшается. У ворот и башни этой строки нет.
func _struct_has_tier(info: Dictionary, kind: String) -> bool:
	return info.has("upgrade") or info.has("forester") or kind in ["wall", "rwall"]


func _struct_lines(s: GameState.Struct) -> PackedStringArray:
	var info: Dictionary = Defs.STRUCT.get(s.kind, {})
	var lines := PackedStringArray()
	lines.append(String(info.get("name", s.kind)))
	if not s.built and s.camp < 0 and info.has("cost"):
		lines.append("Построить · " + Defs.cost_text(info.cost))
		lines.append(String(info.hint))
		return lines
	if s.max_hp > 0.0:
		lines.append("Здоровье %d / %d" % [maxi(int(ceil(s.hp)), 0), int(round(s.max_hp))])
	if s.kind == "bridge" and not s.alive():
		lines.append("Настил Некрополиса · %d из %d досок" % [s.bridge_work, Defs.BRIDGE_PLANKS])
		lines.append("Убейте строителей, чтобы задержать ремонт.")
	if s.kind == "depot":
		lines.append_array(hud.plan.depot_tip(s))
	if s.kind == "camp_workshop" and s.camp >= 0:
		_shop_tip(lines, s)
	if s.alive() and st.camp_raid_target(s):
		lines.append("Снос может отложить стройку")
		lines.append("Планы на рассвет · J — Лагеря")
	if _struct_has_tier(info, s.kind):
		lines.append("Ярус %d" % s.tier)
	if s.kind == "rwall":
		lines.append(st.moat_note(s))
		var offer := st.moat_offer(s)
		if not offer.is_empty():
			lines.append("[E] " + String(offer.text))
	# Орудие на башне. Стена и ворота оружия не несут — строки атаки у них нет.
	if s.weapon != "":
		var w: Dictionary = Defs.WEAPONS.get(s.weapon, {})
		if s.hot_until > st.time:
			lines.append("Перегрев · ещё %.1f с" % (s.hot_until - st.time))
		if s.weapon in Defs.CANNONS:
			lines.append("%s · урон %d" % [st.gun_label(s), st.gun_damage(s)])
		elif w.has("dmg"):
			lines.append("Атака %d" % roundi(st.weapon_damage(s.weapon)))
	if st.clay_protects(s):
		lines.append("Красная глина · засыпка вдвое дольше" if s.kind == "rwall" else "Красная глина · не загорается")
	var note := _structs[s.id].chapter_note()
	if note != "":
		lines.append(note)
	return lines


## Подготовка относится к лагерю целиком. Не обещаем снять бойца из волны:
## отправку подкрепления решают состав атаки и оставшийся бюджет.
func _shop_tip(lines: PackedStringArray, s: GameState.Struct) -> void:
	var faction: String = Defs.BASES[s.camp].faction
	var unit: String = Defs.CAMP_BONUS.camp_workshop[faction][0]
	lines.append("%s   ·   %s" % [Defs.CAMP_SIDES[s.camp], Defs.FACTION_NAME[faction]])
	if s.alive():
		lines.append("Возможное подкрепление — %s" % Defs.ENEMIES[unit].name)
		lines.append("Снос сбросит ступени мастерской")
		if st.is_night():
			lines.append("Текущая волна уже вышла")
	if not st.camp_intel.has(s.camp):
		lines.append("Разведка днём у ворот лагеря")
		return
	var report: Array = st.camp_intel[s.camp]
	var skill: Dictionary = Defs.CAMP_TRAINING[faction]
	var effect := String(skill.effect) % (int(skill.step) * int(report[1]))
	lines.append("Лагерь на день %d   ·   %d/%d" % [report[0], report[1], report[2]])
	lines.append("%s   ·   J — дневник" % effect)


## Клиент не получает номер цели замаха. Сравниваем дальность с ближайшим
## видимым противником, не выдавая его за выбранную стрелком цель.
func _bow_lines(lines: PackedStringArray, origin: Vector3, base: float, hostile: bool, guard := false) -> void:
	var nearest := INF
	var target := Vector3.INF
	var name_at := ""
	if hostile:
		for h: GameState.Hero in st.heroes.values():
			if not h.alive or not fog.seen(h.pos.x, h.pos.z):
				continue
			var gap := Vector2(h.pos.x - origin.x, h.pos.z - origin.z).length()
			if gap < nearest:
				target = h.pos
				name_at = "Следопытка" if h.look == "hero_red" else "Рыцарь"
				nearest = gap
		if not guard:
			for u: GameState.Soldier in st.soldiers.values():
				if not u.alive or u.hidden or not fog.seen(u.pos.x, u.pos.z):
					continue
				var gap := Vector2(u.pos.x - origin.x, u.pos.z - origin.z).length()
				if gap < nearest:
					target = u.pos
					name_at = Defs.SOLDIERS[u.kind].name
					nearest = gap
	else:
		for e: GameState.Enemy in st.enemies.values():
			if not e.field_target() or not st.shot_hits(e, "arrow") or not fog.seen(e.pos.x, e.pos.z):
				continue
			var gap := Vector2(e.pos.x - origin.x, e.pos.z - origin.z).length()
			if gap < nearest:
				target = e.pos + Vector3.UP * e.lift
				name_at = Defs.ENEMIES[e.kind].name
				nearest = gap
	if target.is_finite() and nearest <= base * (1.0 + Defs.BOW_HEIGHT_CAP):
		var reach := GameState.bow_reach(base, origin.y, target.y)
		lines.append("%s в %s м" % [name_at, _metres(nearest)])
		lines.append("Дальность %s м  ·  с высоты +%s м" % [_metres(reach), _metres(reach - base)])
	else:
		lines.append("Дальность %s м  ·  сверху до +%s м" % [_metres(base), _metres(base * Defs.BOW_HEIGHT_CAP)])


func _metres(value: float) -> String:
	return String.num(value, 1).replace(".", ",")


func _enemy_lines(e: GameState.Enemy) -> PackedStringArray:
	var info: Dictionary = Defs.ENEMIES[e.kind]
	var lines := PackedStringArray()
	lines.append("Дозорный · " + String(info["name"]) if e.watch_id >= 0 else String(info["name"]))
	if e.wave_rank > 0:
		lines.append(Defs.rank_note(e.wave_rank))
	if (e.watch_id >= 0 or e.bridge_builder or e.kind in ["archlich", "cursed_swordsman", "cursed_archer"]) and e.max_hp == 1.0:
		# Клиент получает только долю здоровья.
		lines.append("Здоровье %d%%" % ceili(e.hp * 100.0))
	else:
		lines.append("Здоровье %d / %d" % [maxi(int(ceil(e.hp)), 0), maxi(int(ceil(e.max_hp)), 1)])
	if e.bridge_builder:
		lines[0] = "Скелет-строитель"
		lines.append("Ремонтирует мосты Некрополиса")
		lines.append("Уцелевший закончит работу один.")
		return lines
	if e.kind == "elephant":
		lines.append("Бивни %d · по постройкам %d" % [roundi(e.damage(info.dmg)), roundi(e.damage(info.struct))])
		lines.append("Пушка на ходу · урон %d" % roundi(e.damage(info.howdah.damage)))
		lines.append("Стреляет прямо перед собой на %d м." % roundi(info.howdah.reach))
		return lines
	if e.kind == "phoenix":
		if e.egg_time > 0.0:
			lines[0] = "Огненное яйцо" if e.egg_time <= Defs.PHOENIX_HATCH else "Феникс падает"
			lines.append("Разбейте яйцо до вылупления!")
			lines.append("До возрождения %.1f с" % e.egg_time)
			return lines
		lines.append("Охотится на стрелков, магов и орудия.")
		lines.append("Перегревает орудия на башнях на %d с." % ceili(Defs.PHOENIX_HEAT))
		lines.append("Больше не возродится." if e.egg_time < 0.0 else "После падения разбейте яйцо.")
	lines.append("Атака %d" % roundi(e.damage(info.dmg)))
	if e.watch_id >= 0 or info.get("role", "") in ["shooter", "incendiary"]:
		var reach := Defs.CAMP_WATCH_RANGE if e.watch_id >= 0 else float(info["range"])
		_bow_lines(lines, e.pos + Vector3.UP * e.lift, reach, true, e.watch_id >= 0)
	if e.wave_rank > 0 and info.struct > 0.0:
		lines.append("По постройкам %d" % roundi(e.damage(info.struct)))
	if e.kind in ["archlich", "cursed_swordsman", "cursed_archer"]:
		lines.append_array(String(info.hint).split(". ", false))
	if e.kind == "broodmother":
		lines.append("Перелезает стены. Опутывает бойцов")
		lines.append("на %d с. Нити можно сжечь огнём." % int(Defs.WEB_TIME))
		return lines
	var reduction := _hero_effects.visible_protection(e)
	if e.kind == "shieldbearer":
		if e.shield_down:
			lines.append("Щит опущен навсегда.")
			lines.append("Расчёты наносят полный урон.")
			return lines
		lines.append("Щит поднят · урон от расчётов −%d%%" % roundi(reduction * 100.0))
		lines.append("В ближнем бою навсегда опустит щит.")
		lines.append("Удар по зданию тоже считается.")
	elif reduction > 0.0:
		lines.append("Под знаменем · урон от расчётов −%d%%" % roundi(reduction * 100.0))
		if e.kind == "banner_orc":
			lines.append("Защищает себя и наземных бойцов Орды")
			lines.append("в радиусе %d м. Защита не складывается." % roundi(Defs.BANNER_RADIUS))
		else:
			lines.append("Дальше %d м от знамени защита исчезнет." % roundi(Defs.BANNER_RADIUS))
		lines.append("Убей знаменосца, чтобы снять защиту.")
	else:
		return lines
	lines.append("При ручной стрельбе урон полный.")
	return lines


func _soldier_lines(u: GameState.Soldier) -> PackedStringArray:
	var info: Dictionary = Defs.SOLDIERS[u.kind]
	var lines := PackedStringArray()
	if u.kind == "worker" and u.depot_id >= 0:
		lines.append("Возчик")
		lines.append("Дерево %d   ·   Камень %d   ·   Железо %d" % [u.cart_wood, u.cart_stone, u.cart_iron])
	else:
		var who := LostBell.veteran_name(u)
		if who != "":
			lines.append(who)
		lines.append("%s · %s" % [info["name"], "Ветеран" if u.veteran() else "Новичок"])
	lines.append("Здоровье %d / %d" % [maxi(int(ceil(u.hp)), 0), maxi(int(ceil(u.max_hp)), 1)])
	if u.web_left > 0.0:
		lines.append("В паутине · ещё %d с" % ceili(u.web_left))
		lines.append("Взмахни огненным мечом у нитей")
		lines.append("или порази врага рядом огнём.")
	if u.volley != "":
		var key := "Огонь" if u.volley == "fire" else "Лёд"
		lines.append("%s на следующую стрелу  ·  %d с" % [key, ceili(u.volley_left)])
	# У стрелков урон в выстреле, у работяги и доктора атаки нет вовсе — строки не будет.
	var dmg := float(info.get("dmg", 0.0))
	if dmg <= 0.0 and info.has("shot"):
		dmg = float(info["shot"])
	if dmg > 0.0:
		lines.append("Атака %d" % int(round(dmg)))
	if u.kind in ["archer", "longbow"]:
		var post: GameState.Struct = st.structs[u.crew] if st.on_post(u) else null
		if post == null or (not st.watch_bow(post) and (post.weapon == "" or post.user >= 0)):
			_bow_lines(lines, u.pos, float(info["range"]), false)
	lines.append("Убийства %d" % u.kills)
	lines.append("Опыт %d" % u.xp)
	lines.append("Пережито ночей %d" % u.nights)
	return lines


func _struct_height(s: GameState.Struct) -> float:
	# Луч к скелетам за настилом не должен упираться в воздух на высоте дома.
	if s.kind == "bridge":
		return 0.8
	# Луч к врагу над разметкой не должен упираться в ещё не построенную стену.
	if s.kind == "rwall" and not s.built and _structs[s.id].wall_mark_visible():
		return StructView.WALL_MARK_LIFT
	if s.kind in ["depot", "gun_platform", "field_gun"] and not s.alive():
		return 0.75
	if s.top > 0.0:
		return s.top
	var info: Dictionary = Defs.STRUCT.get(s.kind, {})
	if info.has("top"):
		return float(info["top"])
	if s.kind == "wall":
		return Defs.WALL2_TOP if s.tier >= 2 else Defs.WALL_TOP
	if s.kind == "cwall":
		return Defs.WALL_TOP
	if s.kind == "tower":
		return Defs.TOWER_TOP
	if s.kind == "gatetower":
		return Defs.GATE_TOWER_TOP
	return 4.5


func _struct_aabb(s: GameState.Struct) -> AABB:
	if not s.built and s.kind in YardSites.KINDS:
		var plot := YardSites.bounds(s, _structs[s.id].position)
		return AABB(Vector3(plot.position.x, 0, plot.position.y), Vector3(plot.size.x, _struct_height(s), plot.size.y))
	var min_x := s.pos.x - 1.5
	var max_x := s.pos.x + 1.5
	var min_z := s.pos.z - 1.5
	var max_z := s.pos.z + 1.5
	if not s.cells.is_empty():
		min_x = 1.0e9
		max_x = -1.0e9
		min_z = 1.0e9
		max_z = -1.0e9
		for i in s.cells.size():
			var c := WorldMap.cell_center(s.cells[i])
			min_x = minf(min_x, c.x - Defs.CELL * 0.5)
			max_x = maxf(max_x, c.x + Defs.CELL * 0.5)
			min_z = minf(min_z, c.z - Defs.CELL * 0.5)
			max_z = maxf(max_z, c.z + Defs.CELL * 0.5)
	var y0 := st.ground(s.pos.x, s.pos.z)
	return AABB(Vector3(min_x, y0, min_z), Vector3(max_x - min_x, _struct_height(s), max_z - min_z))


func _ray_aabb(origin: Vector3, dir: Vector3, box: AABB) -> float:
	var tmin := 0.0
	var tmax := 1.0e9
	var b0 := box.position
	var b1 := box.position + box.size
	for axis in 3:
		var o: float = origin[axis]
		var d: float = dir[axis]
		var lo: float = b0[axis]
		var hi: float = b1[axis]
		if absf(d) < 1.0e-8:
			if o < lo or o > hi:
				return -1.0
			continue
		var t1 := (lo - o) / d
		var t2 := (hi - o) / d
		if t1 > t2:
			var swap := t1
			t1 = t2
			t2 = swap
		tmin = maxf(tmin, t1)
		tmax = minf(tmax, t2)
		if tmin > tmax:
			return -1.0
	if tmax < 0.0:
		return -1.0
	if tmin >= 0.0:
		return tmin
	return 0.0


func _ray_enemy(origin: Vector3, dir: Vector3, e: GameState.Enemy) -> float:
	var info: Dictionary = Defs.ENEMIES[e.kind]
	var radius := maxf(float(info["r"]) + 0.35, 0.7)
	var y0 := e.pos.y + e.lift
	var y1 := y0 + float(info["h"])
	return _ray_cylinder(origin, dir, e.pos.x, e.pos.z, radius, y0, y1)


func _ray_soldier(origin: Vector3, dir: Vector3, u: GameState.Soldier) -> float:
	var info: Dictionary = Defs.SOLDIERS[u.kind]
	var radius := maxf(float(info["r"]) + 0.35, 0.7)
	return _ray_cylinder(origin, dir, u.pos.x, u.pos.z, radius, u.pos.y, u.pos.y + float(info["h"]))


func _ray_cylinder(origin: Vector3, dir: Vector3, cx: float, cz: float, radius: float, y0: float, y1: float) -> float:
	var best := -1.0
	var ox := origin.x - cx
	var oz := origin.z - cz
	var a := dir.x * dir.x + dir.z * dir.z
	if a > 1.0e-8:
		var b := 2.0 * (ox * dir.x + oz * dir.z)
		var c := ox * ox + oz * oz - radius * radius
		var disc := b * b - 4.0 * a * c
		if disc >= 0.0:
			var root := sqrt(disc)
			var inv := 1.0 / (2.0 * a)
			best = _cyl_side(origin, dir, (-b - root) * inv, y0, y1, best)
			best = _cyl_side(origin, dir, (-b + root) * inv, y0, y1, best)
	best = _cyl_cap(origin, dir, cx, cz, radius, y0, best)
	best = _cyl_cap(origin, dir, cx, cz, radius, y1, best)
	return best


func _cyl_side(origin: Vector3, dir: Vector3, t: float, y0: float, y1: float, best: float) -> float:
	if t < 0.0:
		return best
	var y := origin.y + dir.y * t
	if y < y0 or y > y1:
		return best
	if best < 0.0 or t < best:
		return t
	return best


func _cyl_cap(origin: Vector3, dir: Vector3, cx: float, cz: float, radius: float, y: float, best: float) -> float:
	if absf(dir.y) < 1.0e-8:
		return best
	var t := (y - origin.y) / dir.y
	if t < 0.0:
		return best
	var px := origin.x + dir.x * t - cx
	var pz := origin.z + dir.z * t - cz
	if px * px + pz * pz > radius * radius:
		return best
	if best < 0.0 or t < best:
		return t
	return best


func _draw_hover_ring(at: Vector3, radius: float) -> void:
	var mesh: ImmediateMesh = _hover_ring.mesh
	mesh.clear_surfaces()
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var width := clampf(radius * 0.08, 0.14, 0.32)
	for i in 49:
		var a := TAU * float(i) / 48.0
		var c := cos(a)
		var s := sin(a)
		var ix := at.x + c * (radius - width)
		var iz := at.z + s * (radius - width)
		var ox := at.x + c * (radius + width)
		var oz := at.z + s * (radius + width)
		mesh.surface_add_vertex(Vector3(ix, st.ground(ix, iz) + 0.18, iz))
		mesh.surface_add_vertex(Vector3(ox, st.ground(ox, oz) + 0.18, oz))
	mesh.surface_end()


## В лесу сохраняем плотные кроны. Просвет появляется только у своей
## приметы, в бою на поляне и при переноске камня между алтарями.
func _quest_clearing() -> Vector3:
	var h: GameState.Hero = st.heroes.get(my_id)
	if h == null or not h.alive or h.mount >= 0 or st.over != "":
		return Vector3.INF
	if st.powder.get("carrier") == h.id or PowderWagon.can_take(st, h):
		return h.pos
	if not st.trophy.is_empty() and not st.cannon_unlocked and not st.is_night():
		var cart: Vector3 = st.trophy.pos
		if Vector2(h.pos.x - cart.x, h.pos.z - cart.z).length() <= Defs.TROPHY_REACH:
			return h.pos
	if not st.is_night() and st.mason.step < 5 and not st.mason.sites.is_empty():
		var site: Vector3 = st.mason.sites[MasonQuest.STOPS[st.mason.step]]
		if Vector2(h.pos.x - site.x, h.pos.z - site.z).length() <= Defs.MASON_REACH:
			return h.pos
	var book: Dictionary = st.wild.get(h.look, {})
	for q in st.wild_sites.size():
		var task: Dictionary = book.get(q, {})
		if task.get("done", false):
			continue
		if task.get("carrying", false) or not task.get("foes", []).is_empty():
			return h.pos
		if st.is_night():
			continue
		var p := WildQuests.point(st, q, task)
		if p.is_finite() and Vector2(p.x - h.pos.x, p.z - h.pos.z).length() <= Defs.WILD_REACH:
			return h.pos
	return Vector3.INF


func _update_fog(dt: float) -> void:
	nature.clearing(_quest_clearing(), dt)
	fog.mat.set_shader_parameter("night", _night)
	if not fog.due(dt):
		return
	fog.update(st.sight_sources(_night))
	if st.any_torch_lit():
		castle_torches.sync()


func _update_light(dt: float) -> void:
	_night = move_toward(_night, 1.0 if st.is_night() else 0.0, dt / 5.0)
	var n := smoothstep(0.0, 1.0, _night)
	# Вечер копим отдельно: из фазы его брать нельзя. Рог за кадр ставит phase_left
	# в 6 с, и цель прыгает почти к единице — догоняем её со скоростью 0.35/с,
	# это около 2.5 с. Обычный закат медленнее, поэтому его кривая не отстаёт.
	# В начале ночи вечер не обнуляем: _night ещё около нуля, и с вечером 0 вышел
	# бы чистый день. В полной ночи цвет от вечера уже не зависит — сбрасываем его,
	# чтобы рассвет шёл в день, а не через оранжевый.
	if st.is_night() and _night >= 1.0:
		_dusk = 0.0
	else:
		var dusk_target := _dusk
		if not st.is_night():
			dusk_target = 1.0 - smoothstep(0.0, 28.0, st.phase_left)
		_dusk = move_toward(_dusk, dusk_target, dt * 0.35)
	var dusk := _dusk
	var day_col := Color(1.0, 0.96, 0.88).lerp(Color(1.0, 0.62, 0.36), dusk)
	sun.light_color = day_col.lerp(Color(0.5, 0.63, 1.0), n)
	# Ночь — продолжение заката, а не новый свет: солнце докатывается к горизонту
	# (тени вытягиваются ещё) и гаснет. Иначе направление (-58°, 38°) перескакивало
	# на другую сторону, и в начале ночи тени бежали обратно по полю.
	sun.light_energy = lerpf(lerpf(1.08, 0.85, dusk), 0.52, n)
	sun.rotation_degrees = Vector3(lerpf(lerpf(-54.0, -30.0, dusk), -18.0, n), lerpf(lerpf(-34.0, -62.0, dusk), -78.0, n), 0)
	# У низкой луны длинные тени. Дальние концы смягчаем, сохраняя направление заката.
	sun.light_angular_distance = 1.8 * n
	sun.shadow_opacity = lerpf(0.82, 0.60, n)
	# В тени зубцов бойцы и трава раньше проваливались в чёрный.
	# Небо оставляет блики на металле, рассеянный свет возвращает цвет в тени.
	env.ambient_light_energy = lerpf(0.42, 0.65, n)
	env.ambient_light_sky_contribution = lerpf(1.0, 0.45, n)
	env.adjustment_saturation = lerpf(1.12, 1.03, n)
	env.adjustment_contrast = lerpf(1.06, 1.0, n)
	env.background_energy_multiplier = lerpf(1.0, 0.55, n)
	sky_mat.sky_top_color = Color(0.22, 0.42, 0.74).lerp(Color(0.24, 0.34, 0.58), n)
	sky_mat.sky_horizon_color = Color(0.66, 0.76, 0.84).lerp(Color(1.0, 0.66, 0.42), dusk).lerp(Color(0.37, 0.49, 0.73), n)
	sky_mat.ground_horizon_color = Color(0.5, 0.56, 0.5).lerp(Color(0.23, 0.30, 0.52), n)
	sky_mat.ground_bottom_color = Color(0.22, 0.27, 0.2).lerp(Color(0.11, 0.13, 0.25), n)
	env.fog_density = lerpf(0.0014, 0.0028, n)
	env.fog_light_color = Color(0.7, 0.78, 0.84).lerp(Color(0.95, 0.7, 0.5), dusk).lerp(Color(0.22, 0.30, 0.51), n)
	_hero_light.light_energy = 1.7 * n
	nature.set_night(n)
	critters.set_night(n)
	UnitView.night = n


## Настройки графики: дальность, тень солнца, густота травы/деревьев, SSAO/glow.
## Зовётся при сборке вида и при смене уровня в меню настроек.
func apply_gfx() -> void:
	GfxSettings.apply_render()
	GfxSettings.apply_environment(env)
	GfxSettings.apply_sun(sun)
	cam.far = GfxSettings.cam_far()
	sun.shadow_enabled = GfxSettings.sun_shadow()
	terrain.set_grass_density(GfxSettings.grass_density())
	if nature != null:
		nature.set_life_density(GfxSettings.grass_density())
		nature.set_tree_density(GfxSettings.tree_density())


## Тени и сами огоньки — только у ближайших к герою. Набор реже кадра: тень дорогая.
## На низком ещё режется число одновременных огней (GfxSettings.night_lights).
func _update_enemy_shadows(dt: float) -> void:
	_shadow_tick += dt
	if _shadow_tick < 0.25:
		return
	_shadow_tick = 0.0
	var hero: GameState.Hero = st.heroes.get(my_id)
	var night_on := hero != null and UnitView.night >= 0.5
	# Днём огонёк слабый, проходы тени ничего не дают. На слабых машинах их выключают настройки.
	var allow_shadow := night_on and GfxSettings.enemy_shadow()
	var light_cap := GfxSettings.night_lights()
	var limit_lights := night_on and light_cap > 0
	var shadow_picked: Array[UnitView] = []
	var shadow_dists: Array[float] = []
	var light_picked: Array[UnitView] = []
	var light_dists: Array[float] = []
	if allow_shadow or limit_lights:
		for id in _enemies:
			var view: UnitView = _enemies[id]
			# Слот огня не отдаём фигуре за кадром: иначе ближний таран гасит факелы в кадре.
			if not view.visible or not view.has_light() or view.is_dead():
				continue
			var e: GameState.Enemy = st.enemies[id]
			if not fog.seen(e.pos.x, e.pos.z):
				continue
			var dist := hero.pos.distance_to(e.pos)
			if allow_shadow and view.can_shadow():
				var shadow_dist := dist - _LIGHT_MARGIN if view.light_shadow_active() else dist
				_insert_nearest(shadow_picked, shadow_dists, view, shadow_dist, ENEMY_SHADOW_LIGHTS)
			if limit_lights:
				var light_dist := dist - _LIGHT_MARGIN if view.light_active() else dist
				_insert_nearest(light_picked, light_dists, view, light_dist, light_cap)
	for id in _enemies:
		var view: UnitView = _enemies[id]
		if not view.has_light():
			continue
		view.set_light_shadow(shadow_picked.has(view))
		# Днём все огни на месте (слабые). Ночью на низком — только ближайшие, с искрами.
		var lit := not night_on or light_cap < 0 or light_picked.has(view)
		view.set_light_active(lit)


func _insert_nearest(picked: Array[UnitView], dists: Array[float], view: UnitView, dist: float, cap: int) -> void:
	if cap <= 0:
		return
	var at := picked.size()
	while at > 0 and dists[at - 1] > dist:
		at -= 1
	if at >= cap:
		return
	picked.insert(at, view)
	dists.insert(at, dist)
	if picked.size() > cap:
		picked.resize(cap)
		dists.resize(cap)


func _show_end() -> void:
	# Обзор и открытый план не должны перехватить мышь у кнопки выхода.
	drop_look()
	set_process_input(false)
	set_process_unhandled_input(false)
	_hover_ring.hide()
	_aim_mark.hide()
	hud.show_end(st.over, _restart_caption())


func _restart_caption() -> String:
	# Main._restart перезагружает сцену с теми же ключами запуска.
	var caption := "В меню"
	if args.has("pick"):
		caption = "К выбору героя"
	elif not args.has("menu"):
		if args.has("join"):
			caption = "Подключиться снова"
		elif args.has("solo") or args.has("host") or args.has("shot"):
			caption = "Сыграть ещё раз"
	return caption


func _hide_world_hints() -> void:
	for mark in _boulder_marks.values():
		mark.hide()
	for node in fx.get_children():
		if node is Label3D:
			node.hide()
	# Камень может пасть и днём, пока обоз ещё в пути.
	if is_instance_valid(_powder_view):
		_powder_view.hide()
	if is_instance_valid(_bell_view):
		_bell_view.hide()
	if is_instance_valid(_feather):
		_feather.hide()
	if is_instance_valid(_trophy_view):
		_trophy_view.hide()
	if is_instance_valid(_decoy_view):
		_decoy_view.hide()
	if is_instance_valid(_escort_view._mark):
		_escort_view._mark.hide()
		for person in _escort_view._people:
			person.set_marks(false)
	for icon: Sprite3D in _berry_view.find_children("*", "Sprite3D", true, false):
		icon.hide()
	# Строения сами включают кольцо каждый кадр. Прячем только его графику и подпись.
	for view in _structs:
		if view._ring != null:
			for part: Node3D in view._ring.get_children():
				part.hide()


## Победа: пара секунд на поле, затемнение и живая сцена. У клиента тот же st.over.
func _watch_victory(dt: float) -> void:
	if _victory_cut or st.over != "victory":
		return
	if _victory_wait < 0.0:
		_victory_result = VictoryScene.Result.new(st)
		_victory_result.restart_caption = _restart_caption()
		_victory_result.can_continue = mode in ["solo", "host"]
		_victory_result.guest = mode == "client"
		_victory_wait = 0.0
	_victory_wait += dt
	if _victory_veil != null or _victory_wait < 2.0:
		return
	var layer := CanvasLayer.new()
	layer.layer = 90
	_victory_veil = ColorRect.new()
	_victory_veil.name = "Veil"
	_victory_veil.color = Color(0.012, 0.01, 0.016, 0.0)
	_victory_veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	_victory_veil.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(_victory_veil)
	add_child(layer)
	var tw := create_tween()
	_victory_fade = tw
	tw.tween_property(_victory_veil, "color:a", 1.0, 0.85)
	tw.tween_callback(_cut_to_victory)


func _resume_field() -> void:
	# Хозяин мог нажать кнопку до того, как у напарника закончилось затемнение.
	if _victory_fade != null and _victory_fade.is_valid():
		_victory_fade.kill()
	if is_instance_valid(_victory_veil):
		_victory_veil.get_parent().queue_free()
	if _victory_cut:
		get_parent().call("_leave_victory")
		for child in get_children():
			if child is WorldEnvironment:
				(child as WorldEnvironment).environment = env
		cam.current = true
		_update_light(0.0)
	_victory_cut = false
	_victory_wait = -1.0
	_victory_result = null
	_victory_veil = null
	_victory_fade = null
	visible = true
	hud.resume_after_victory()
	_numbers.show()
	_hero_effects.show()
	for view: StructView in _structs:
		if view._ring != null:
			for part: Node3D in view._ring.get_children():
				part.show()
	set_process(true)
	set_process_input(true)
	set_process_unhandled_input(true)


func _cut_to_victory() -> void:
	if st.over != "victory":
		return
	_victory_cut = true
	var layer := _victory_veil.get_parent()
	var root := get_parent()
	remove_child(layer)
	root.add_child(layer)
	if cam != null:
		cam.current = false
	for child in get_children():
		if child is WorldEnvironment:
			(child as WorldEnvironment).environment = null
	if sun != null:
		sun.light_energy = 0.0
	visible = false
	if hud != null:
		hud.visible = false
	set_process(false)
	set_process_input(false)
	set_process_unhandled_input(false)
	if root.has_method("_open_victory"):
		root.call("_open_victory", _victory_result, layer)
