class_name HeroTools
extends RefCounted
## Реквизит и клипы только для фигур в партии. Модели и библиотека меню остаются общими.

const SHOTS := ["shoot", "shoot_fan", "shoot_jump", "shoot_rain"]
const SWING_TIME := 0.36
const OFFHAND_TIME := 0.23
const FRAMES := 20
const RELEASE := .35
const RIGHT := Basis(Vector3.FORWARD, Vector3.RIGHT, Vector3.DOWN)
const LEFT := Basis(Vector3.BACK, Vector3.LEFT, Vector3.DOWN)
static var _clips := {}

var _rig: Skeleton3D
var _bind := {}
var _frame: Basis
var _knight: bool
var _right: Transform3D
var _left: Transform3D
var _bow: MeshInstance3D
var _shot_age := INF
var offhand := false
var _gait: Animation
var _root: int
var _spine: int
var _hip_track: int
var _legs := {}
var _dash_pose: Array[Quaternion] = []
var _dash_hip: Vector3
var _dash := 0.0
var _elapsed := 0.0
var _rate := 0.0
var _time := 0.0
var _shooting := false
var stepped := false


func setup(view: UnitView, knight: bool) -> void:
	var body := view.model.find_child("shield_back", true, false) as MeshInstance3D
	if body == null or body.skin == null or view.player == null:
		return
	_knight = knight
	_rig = body.get_node(body.skeleton) as Skeleton3D
	for i in body.skin.get_bind_count():
		_bind[body.skin.get_bind_name(i)] = body.skin.get_bind_pose(i)
	# У следопытки оси скелета развёрнуты относительно направления фигуры.
	# Относительные оси доступны и при подготовке поз до входа в дерево.
	var node: Node3D = _rig
	var axes := Basis.IDENTITY
	while node != view:
		axes = node.basis * axes
		node = node.get_parent() as Node3D
	_frame = axes.inverse().orthonormalized()
	# Ладони в исходной позе меша.
	var palm := Vector3(.938, 1.493, .009) if knight else Vector3(.759, 1.585, .019)
	_right = _bind["hand_r"] * Transform3D(RIGHT.inverse(), palm)
	var pick: Transform3D = _bind["hand_r"] * Transform3D(Basis.IDENTITY, palm)
	palm.x = -.914 if knight else -.75
	_left = _bind["hand_l"] * Transform3D(LEFT.inverse(), palm)
	var tools := Models.make("hero_tools")
	for part: MeshInstance3D in tools.find_children("*", "MeshInstance3D", true, false):
		if part.name == "pick_hand" and not knight:
			continue
		var hold := BoneAttachment3D.new()
		_rig.add_child(hold)
		hold.bone_name = "hand_r"
		if part.name == "crossbow_hand":
			_bow = part
		part.owner = null
		part.reparent(hold, false)
		part.hide()
		part.transform = pick if part.name == "pick_hand" else _right
		view._meshes.append(part)
	tools.free()
	view._bind_shell()
	_install(view.player)
	view.enable_reaction(_rig, knight)


## В hero_hit есть вид врага, но нет его номера. У хоста известны цель
## и время контакта, клиенту остаются видимые замахи того же вида.
static func impact_direction(st: GameState, fog: FogView, id: int, by: String, enemies: Dictionary, shots: Dictionary) -> Vector3:
	var hero: GameState.Hero = st.heroes.get(id)
	if hero == null or not hero.alive or hero.mount >= 0:
		return Vector3.ZERO
	if by.is_empty():
		return _shot_direction(hero.pos + Vector3.UP, fog, shots, st.shots)
	var best := INF
	var push := Vector3.ZERO
	var spec: Dictionary = Defs.ENEMIES.get(by, {})
	var hit := float(spec.get("hit", 0.5))
	var contact := float(spec.get("alen", 0.7)) * hit
	for e: GameState.Enemy in st.enemies.values():
		if not e.alive or e.kind != by or not fog.seen(e.pos.x, e.pos.z):
			continue
		var offset := hero.pos - e.pos
		offset.y = 0.0
		if e.target_hero == id and e.hit_done and absf(e.attack_t - contact) <= Defs.TICK + 0.001:
			return offset
		if not is_instance_valid(enemies.get(e.id)) or offset.length() > float(spec.get("reach", 2.0)) + 2.0:
			continue
		var view: UnitView = enemies[e.id]
		if not view.visible or not view.busy() or view.player == null or view.player.current_animation.is_empty():
			continue
		var phase := view.player.current_animation_position / maxf(0.001, view.player.current_animation_length)
		var facing := -view.global_basis.z.dot(offset.normalized())
		var score := offset.length() - facing + 5.0 * absf(phase - hit)
		if score < best:
			best = score
			push = offset
	return push


## Снаряд уже мог исчезнуть из состояния. До синхронизации вида ещё
## известен его последний отрезок. Источник за границей обзора не ищем.
static func _shot_direction(at: Vector3, fog: FogView, shots: Dictionary, flying: Dictionary) -> Vector3:
	var best := 1.25
	var push := Vector3.ZERO
	for node: Node3D in shots.values():
		if not node.visible or not node.has_meta("incoming") or not fog.seen(node.position.x, node.position.z):
			continue
		var shot: GameState.Shot = node.get_meta("incoming")
		# Хост уже убрал попавший снаряд. У клиента снимок может прийти позже события.
		if (shot.foe or shot.radius > 0.0) and flying.has(shot.id):
			continue
		if not fog.seen(shot.pos.x, shot.pos.z):
			continue
		if shot.kind == "boulder":
			var away := at - shot.pos
			away.y = 0.0
			if away.length() <= shot.radius and not away.is_zero_approx():
				return away
		var end := shot.pos + shot.dir * 1.5
		var gap := at.distance_to(Geometry3D.get_closest_point_to_segment(at, node.position, end))
		if gap < best:
			best = gap
			push = shot.dir
	return push


func _install(player: AnimationPlayer) -> void:
	# У экземпляров PackedScene библиотека исходных клипов общая.
	var lib := AnimationLibrary.new()
	for clip in player.get_animation_list():
		if clip != "shoot":
			lib.add_animation(clip, player.get_animation(clip))
	for slot in (1 if _knight else SHOTS.size()):
		var key: String = "knight" if _knight else SHOTS[slot]
		if not _clips.has(key):
			_clips[key] = _bake(player, slot)
		lib.add_animation(SHOTS[slot], _clips[key])
	player.stop()
	player.remove_animation_library("")
	player.add_animation_library("", lib)
	_prepare_legs(player)
	_prepare_dash(player)
	player.play("idle", 0.0)
	player.advance(0.0)
	player.mixer_applied.connect(_apply_pose.bind(player))


## Страж сохраняет родные шаг, плащ и наклон shoot. У следопытки опора и
## положение таза берутся из её idle, без переноса чужих длин костей.
func _bake(player: AnimationPlayer, slot: int) -> Animation:
	var clip := Animation.new()
	clip.length = .4
	var path := player.get_node(player.root_node).get_path_to(_rig)
	var count := _rig.get_bone_count()
	for i in count:
		var bone_path := NodePath("%s:%s" % [path, _rig.get_bone_name(i)])
		clip.track_set_path(clip.add_track(Animation.TYPE_ROTATION_3D), bone_path)
	var root := _rig.find_bone("pelvis" if _knight else "Hips")
	clip.track_set_path(clip.add_track(Animation.TYPE_POSITION_3D), clip.track_get_path(root))
	player.play("shoot" if _knight else "idle", 0.0)
	for frame in FRAMES + 1:
		# Начало клипа совпадает с выпуском. Длительность и возврат оружия прежние.
		var time := clip.length * frame / FRAMES
		var t := lerpf(RELEASE, 1.0, float(frame) / FRAMES)
		player.seek(t * clip.length, true)
		_pose(t, slot)
		for i in count:
			clip.rotation_track_insert_key(i, time, _rig.get_bone_pose_rotation(i))
		clip.position_track_insert_key(count, time, _rig.get_bone_pose_position(root))
	return clip


## Ноги на выстреле идут в той же фазе, что до него, даже в замедлении.
func _prepare_legs(player: AnimationPlayer) -> void:
	_gait = player.get_animation("run" if _knight else "walk")
	_root = _rig.find_bone("pelvis" if _knight else "Hips")
	_spine = _rig.find_bone("spine_01" if _knight else "Spine02")
	var shot := player.get_animation("shoot")
	_hip_track = _gait.find_track(shot.track_get_path(_root), Animation.TYPE_POSITION_3D)
	var legs := PackedInt32Array([_root])
	var index := 0
	while index < legs.size():
		var bone := legs[index]
		var track := _gait.find_track(shot.track_get_path(bone), Animation.TYPE_ROTATION_3D)
		if track >= 0:
			_legs[bone] = track
		for child in _rig.get_bone_children(bone):
			if child != _spine:
				legs.append(child)
		index += 1


## Один выпад из собственной походки. Ступни разведены по ходу рывка,
## а таз опускается за счёт коленей, без погружения всей фигуры в землю.
func _prepare_dash(player: AnimationPlayer) -> void:
	player.play("walk", 0.0)
	player.seek(player.current_animation_length * 0.5, true)
	_dash_hip = _rig.get_bone_pose_position(_root) - Vector3.UP * 0.25
	_rig.set_bone_pose_position(_root, _dash_hip)
	var feet := ["foot_l", "foot_r"] if _knight else ["LeftFoot", "RightFoot"]
	for i in feet.size():
		var left := i == 0
		var foot := _rig.find_bone(feet[i])
		var ankle := _bone_pose(foot)
		ankle.origin = _frame * Vector3(-0.16 if left else 0.16, 0.19 if _knight else 0.26, -0.39 if left else 0.55)
		_limb(foot, ankle, _frame * Vector3(-0.18 if left else 0.18, 0.0, -1.0))
	var tilt := _frame * Vector3.RIGHT
	_rotate(_spine, Basis(tilt, deg_to_rad(-34.0)) * _bone_pose(_spine).basis)
	var head := _rig.find_bone("head")
	_rotate(head, Basis(tilt, deg_to_rad(19.0)) * _bone_pose(head).basis)
	for bone in _rig.get_bone_count():
		_dash_pose.append(_rig.get_bone_pose_rotation(bone))


func reset_actions() -> void:
	reset_stride()
	_dash = 0.0
	_shot_age = INF
	_set_offhand(false)


func _set_offhand(left: bool) -> void:
	if offhand == left or _bow == null:
		return
	offhand = left
	var hold := _bow.get_parent() as BoneAttachment3D
	hold.bone_name = "hand_l" if left else "hand_r"
	_bow.transform = _left if left else _right


func animate(player: AnimationPlayer, dt: float, dodge_left: float, fired: bool) -> void:
	if player == null or _rig == null:
		return
	_dash = smoothstep(0.0, 0.065, dodge_left)
	_shot_age = 0.0 if fired else _shot_age + dt
	var anim := player.current_animation
	# Выстрел может прийти и на исходе взмаха. Доигрываем отдачу левой
	# рукой, не перезапуская ни меч, ни двуручный клип стрельбы.
	_set_offhand(_shot_age < OFFHAND_TIME and (anim.begins_with("attack") or offhand))
	stride(player, dt)


func _apply_pose(player: AnimationPlayer) -> void:
	if _dash > 0.0:
		var keep_upper := player.current_animation != "idle"
		var torso := _rig.get_bone_pose_rotation(_root) * _rig.get_bone_pose_rotation(_spine)
		for bone in _dash_pose.size():
			if not keep_upper or _legs.has(bone):
				var base := _rig.get_bone_pose_rotation(bone)
				_rig.set_bone_pose_rotation(bone, base.slerp(_dash_pose[bone], _dash))
		_rig.set_bone_pose_position(_root, _rig.get_bone_pose_position(_root).lerp(_dash_hip, _dash))
		if keep_upper:
			_rig.set_bone_pose_rotation(_spine, _rig.get_bone_pose_rotation(_root).inverse() * torso)
	else:
		_shot_legs(player)
	if offhand:
		var kick := smoothstep(0.0, 0.05, _shot_age) * (1.0 - smoothstep(0.05, 0.16, _shot_age))
		var lower := smoothstep(0.11, OFFHAND_TIME, _shot_age)
		var axis := _frame * Basis(Vector3.RIGHT, deg_to_rad(11.0 * kick - 31.0 * lower))
		var chest := _bone_pose(_rig.find_bone("spine_03" if _knight else "Spine"))
		var grip := chest.origin + _frame * Vector3(-0.35, -0.12 + 0.045 * kick - 0.17 * lower, -0.46 + 0.10 * kick)
		_arm(false, Transform3D(axis, grip) * _left.affine_inverse())


func _shot_legs(player: AnimationPlayer) -> void:
	if _rate <= 0.0 or not player.current_animation.begins_with("shoot"):
		return
	# Компенсируем поворот таза первым позвонком, чтобы не сбивать прицел.
	var torso := _rig.get_bone_pose_rotation(_root) * _rig.get_bone_pose_rotation(_spine)
	for bone: int in _legs:
		_rig.set_bone_pose_rotation(bone, _gait.rotation_track_interpolate(_legs[bone], _time))
	_rig.set_bone_pose_rotation(_spine, _rig.get_bone_pose_rotation(_root).inverse() * torso)
	if _hip_track >= 0:
		_rig.set_bone_pose_position(_root, _gait.position_track_interpolate(_hip_track, _time))


func reset_stride() -> void:
	_elapsed = 0.0
	_rate = 0.0
	_time = 0.0
	_shooting = false
	stepped = false


func pace(delta: Vector3, walking: bool, remote: bool, dt: float) -> float:
	if not walking or dt <= 0.0 or dt > 0.25 or _gait == null:
		reset_stride()
		return 0.0
	_elapsed += dt
	var distance := Vector2(delta.x, delta.z).length()
	# Между снимками напарника скорость держим, затем гасим при потере связи.
	if remote and distance == 0.0 and _elapsed < 2.5 * NetSession.SNAP_EVERY:
		return _rate
	var normal := Defs.HERO_SPEED * _elapsed
	var limit := maxf(normal, Defs.HERO_SPEED * NetSession.SNAP_EVERY) if remote else normal
	if distance == 0.0 or distance > limit * 1.5:
		reset_stride()
		return 0.0
	var rate := minf(distance / normal, 1.0) * (1.0 if _knight else 2.0)
	_rate = lerpf(_rate, rate, 0.5) if remote and _rate > 0.0 else rate
	_elapsed = 0.0
	return _rate


func stride(player: AnimationPlayer, dt: float) -> void:
	stepped = false
	if _rate <= 0.0 or player == null:
		return
	var speed := _rate
	var shooting := player.current_animation.begins_with("shoot")
	if not shooting:
		if player.current_animation != ("run" if _knight else "walk"):
			_time = 0.0
			_shooting = false
			return
		if _shooting:
			player.seek(_time)
		else:
			_time = player.current_animation_position
		speed = player.get_playing_speed()
	_shooting = shooting
	# Касания стоп в run рыцаря и walk следопытки, два за оборот.
	var contact := (0.30 if _knight else 0.475) * _gait.length
	var half := _gait.length * 0.5
	var next := _time + dt * speed
	stepped = floori((_time - contact) / half) != floori((next - contact) / half)
	_time = fposmod(next, _gait.length)


func _pose(t: float, slot: int) -> void:
	var lift := 1.0 - smoothstep(.63, 1.0, t)
	var kick := smoothstep(RELEASE, .46, t) * (1.0 - smoothstep(.46, .71, t))
	var arc := 33.0 * lift if slot == 3 else 0.0
	var sweep := 11.0 * sin(TAU * t) * lift if slot == 1 else 0.0
	if not _knight:
		var lean := -24.0 + 13.0 * lift + kick * 5.0 + arc * .35
		if slot == 2:
			lean += lift * 12.0
		var twist := -43.0 + 13.0 * lift + sweep * .45
		_turn("Spine02", twist - 4.0, lean * .87)
		_turn("Spine01", twist, lean)
		_turn("Spine", twist, lean)
		_turn("neck", twist * .5, lean * .55 + arc * .32)
		_turn("head", twist * .15, lean * .3 + arc * .68)
	var chest := _bone_pose(_rig.find_bone("spine_03" if _knight else "Spine"))
	var pitch := deg_to_rad(-25.0 * (1.0 - lift) + 7.0 * kick + arc)
	var axis := _frame * Basis(Vector3.UP, deg_to_rad(sweep)) * Basis(Vector3.RIGHT, pitch)
	var grip := chest.origin + _frame * Vector3(.096, -.248 + .129 * lift + .03 * kick + arc * .002, -.342 - .033 * lift + .058 * kick)
	if _knight:
		# В начале и конце клипа левое плечо уходит назад за щит.
		grip += Vector3(-.018, .046, .022) * (1.0 - lift)
	_arm(true, Transform3D(axis, grip) * _right.affine_inverse())
	var support := grip + axis * Vector3(-.052, -.014, -.229)
	_arm(false, Transform3D(axis, support) * _left.affine_inverse())


func _turn(bone: String, yaw: float, pitch: float) -> void:
	var basis := Basis(Vector3.UP, deg_to_rad(yaw)) * Basis(Vector3.RIGHT, deg_to_rad(pitch))
	var bind: Transform3D = _bind[bone]
	_rotate(_rig.find_bone(bone), _frame * basis * bind.basis.inverse())


## Хват считаем по уже изменённым в этом кадре суставам. До входа в дерево
## общий трансформ скелета ещё хранит исходное положение руки.
func _bone_pose(bone: int) -> Transform3D:
	var pose := _rig.get_bone_pose(bone)
	var parent := _rig.get_bone_parent(bone)
	while parent >= 0:
		pose = _rig.get_bone_pose(parent) * pose
		parent = _rig.get_bone_parent(parent)
	return pose


func _rotate(i: int, basis: Basis) -> void:
	var parent := _bone_pose(_rig.get_bone_parent(i))
	_rig.set_bone_pose_rotation(i, (parent.basis.inverse() * basis).orthonormalized().get_rotation_quaternion())


## Две жёсткие кости. Локоть описывает дугу снаружи, кисть не растягивается.
func _arm(right: bool, wrist: Transform3D) -> void:
	var hand := _rig.find_bone("hand_r" if right else "hand_l")
	_limb(hand, wrist, _frame * Vector3(.68 if right else -.68, -1.0, .38))


func _limb(tip: int, target: Transform3D, pole: Vector3) -> void:
	var lower := _rig.get_bone_parent(tip)
	var upper := _rig.get_bone_parent(lower)
	var start := _bone_pose(upper)
	var a := _rig.get_bone_pose_position(lower)
	var b := _rig.get_bone_pose_position(tip)
	var delta := target.origin - start.origin
	var axis := delta.normalized()
	var d := clampf(delta.length(), absf(a.length() - b.length()) + .001, a.length() + b.length() - .001)
	var along := (d*d + a.length_squared() - b.length_squared()) / (2.0*d)
	var joint := axis * along + pole.slide(axis).normalized() * sqrt(maxf(0.0, a.length_squared() - along*along))
	var swing := Basis(Quaternion((start.basis * a).normalized(), joint.normalized()))
	_rotate(upper, swing * start.basis)
	var segment := _bone_pose(lower)
	var bend := Basis(Quaternion((segment.basis * b).normalized(), (axis*d - joint).normalized()))
	_rotate(lower, bend * segment.basis)
	_rotate(tip, target.basis)
