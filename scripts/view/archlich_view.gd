extends MeshInstance3D
## Кромка и бегущая к центру волна повторяют землю. За укрытием
## вырезаем сектора тем же правилом, которым сервер проверяет попадание.

const WaveAura := preload("res://scripts/view/wave_aura.gd")
const MINT := Color("6dffbe")
const VIOLET := Color("be59ff")
const GOLD := Color("ffd46a")
const STEPS := 72
const BANDS := 14
var _next := -1.0
var _surface := ImmediateMesh.new()
var _ink := StandardMaterial3D.new()


func _init() -> void:
	mesh = _surface
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ink.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ink.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ink.cull_mode = BaseMaterial3D.CULL_DISABLED
	_ink.vertex_color_use_as_albedo = true


func sync(s: GameState.Shot, st: GameState, fog: FogView) -> void:
	if s.t < _next:
		return
	_next = s.t + 0.08
	_surface.clear_surfaces()
	if not st.curse_clear(s.from, s.pos):
		return
	var progress := clampf(s.t / s.dur, 0.0, 1.0)
	var begun := false
	for i in STEPS:
		var a := Vector3.FORWARD.rotated(Vector3.UP, TAU * i / STEPS) * s.radius
		var b := Vector3.FORWARD.rotated(Vector3.UP, TAU * (i + 1) / STEPS) * s.radius
		for j in BANDS:
			var lo := float(j) / BANDS
			var hi := float(j + 1) / BANDS
			var at := s.pos + (a + b) * (0.25 * (lo + hi))
			if not fog.seen(at.x, at.z) or not st.curse_exposed(s.from, s.pos, at):
				continue
			if not begun:
				_surface.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _ink)
				begun = true
			var col := Color(VIOLET, 0.19 + progress * 0.22)
			if j == BANDS - 1:
				col = Color("ff4978") if i % 6 != 0 else MINT
			elif absf(hi - (1.0 - progress)) < 0.046:
				col = Color(MINT, 0.8)
			elif i % 9 == 0 and j >= BANDS - 4:
				col = Color(VIOLET, 0.85)
			_surface.surface_set_color(col)
			var p := _floor(st, s.pos, a * lo)
			var q := _floor(st, s.pos, a * hi)
			var r := _floor(st, s.pos, b * hi)
			_surface.surface_add_vertex(p)
			_surface.surface_add_vertex(q)
			_surface.surface_add_vertex(r)
			_surface.surface_add_vertex(p)
			_surface.surface_add_vertex(r)
			_surface.surface_add_vertex(_floor(st, s.pos, b * lo))
	if begun:
		_surface.surface_end()


func _floor(st: GameState, center: Vector3, offset: Vector3) -> Vector3:
	offset.y = st.ground(center.x + offset.x, center.z + offset.z) - center.y + 0.12
	return offset


static func _bone(rig: Skeleton3D, bone: String) -> BoneAttachment3D:
	var hold := BoneAttachment3D.new()
	rig.add_child(hold)
	hold.bone_name = bone
	return hold


static func _part(parent: Node3D, shape: PrimitiveMesh, at: Vector3, color: Color, energy: float) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = energy
	shape.material = mat
	node.mesh = shape
	node.position = at
	parent.add_child(node)
	return node


static func _spike(parent: Node3D, at: Vector3, length: float, width: float, color: Color) -> MeshInstance3D:
	var spike := CylinderMesh.new()
	spike.radial_segments = 5
	spike.top_radius = 0.0
	spike.bottom_radius = width
	spike.height = length
	return _part(parent, spike, at, color, 1.2)


static func dress(view: UnitView, kind: String, fog: FogView) -> void:
	var rig := view.model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var head := _bone(rig, "head")
	if kind != "archlich":
		# Каждый материал уже пишет трафарет. Копия не перекрашивает живой гарнизон.
		for mi: MeshInstance3D in view._meshes:
			for i in mi.mesh.get_surface_count():
				var src := mi.get_surface_override_material(i) as StandardMaterial3D
				if src == null:
					continue
				var mat := src.duplicate() as StandardMaterial3D
				mat.albedo_color = Color("de47ff")
				mat.emission_enabled = true
				mat.emission = Color("620594")
				mat.emission_energy_multiplier = 0.65
				mi.set_surface_override_material(i, mat)
		# Два разогнутых рога и направленная вниз метка врага.
		for side in [-1.0, 1.0]:
			_spike(head, Vector3(side * 0.23, 0.32, 0), 0.48, 0.105, MINT).rotation.z = -side * 0.72
		_spike(head, Vector3(0, 0.68, 0), 0.32, 0.23, Color("ff2245")).rotation.z = PI
		return
	view.model.scale *= 3.0
	var band := TorusMesh.new()
	band.inner_radius = 0.15
	band.outer_radius = 0.225
	_part(head, band, Vector3.UP * 0.22, GOLD, 0.6)
	for i in 10:
		var angle := TAU * i / 10.0
		var length := 0.29 if i % 2 == 0 else 0.17
		var at := Vector3(0, 0.21 + length * 0.5, -0.203).rotated(Vector3.UP, angle)
		var tooth := _spike(head, at, length, 0.055, GOLD if i % 2 == 0 else VIOLET)
		tooth.rotation = Vector3(-0.22, angle, 0)
	var hand := _bone(rig, "hand_r")
	var gem := SphereMesh.new()
	gem.radius = 0.105
	gem.height = 0.21
	_part(hand, gem, Defs.ENEMIES.archlich.light.off, MINT, 3.2)
	var halo := TorusMesh.new()
	halo.inner_radius = 0.155
	halo.outer_radius = 0.18
	_part(hand, halo, Defs.ENEMIES.archlich.light.off, VIOLET, 2.0).rotation.x = PI / 2
	var aura := WaveAura.new()
	aura.name = "Aura"
	view.add_child(aura)
	aura.setup(fog)
	aura.add_ring(Vector3.ZERO, 1.8, 4)
	aura.finish()
