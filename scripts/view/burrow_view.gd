extends Node3D
## Обе горловины строятся из состояния, в том числе при подключении посреди подкопа.
## Камни не участвуют в столкновениях и исчезают вместе с ходом.

var _mouths := {}
var _soil: Mesh
var _pit: Mesh
var _rim: Mesh


func _make_mouth(entrance: bool) -> Node3D:
	if _soil == null:
		var rock := SphereMesh.new()
		rock.radial_segments = 6
		rock.rings = 3
		var earth := StandardMaterial3D.new()
		earth.vertex_color_use_as_albedo = true
		rock.material = earth
		_soil = rock
		var disk := CylinderMesh.new()
		disk.top_radius = 1.35
		disk.bottom_radius = 1.4
		disk.height = 0.075
		var dark := StandardMaterial3D.new()
		dark.albedo_color = Color("1b1014")
		disk.material = dark
		_pit = disk
		var ring := TorusMesh.new()
		ring.inner_radius = 1.7
		ring.outer_radius = 1.81
		ring.rings = 28
		ring.ring_segments = 6
		var warning := StandardMaterial3D.new()
		warning.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		warning.albedo_color = Color(1.55, 0.42, 0.07)
		ring.material = warning
		_rim = ring
	var mouth := Node3D.new()
	var chunks := MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.mesh = _soil
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.instance_count = 19
	for i in mm.instance_count:
		var rot := Basis(Vector3.UP, TAU * i / mm.instance_count)
		var scale_at := Vector3(0.65 + 0.19 * sin(i), 0.62 + 0.26 * sin(2.7 * i), 0.72 + 0.23 * cos(i))
		var chunk := rot * Basis(Vector3.RIGHT, sin(i) * 0.38) * Basis.from_scale(scale_at)
		mm.set_instance_transform(i, Transform3D(chunk, rot * Vector3(0, 0.08, 1.28 + 0.13 * cos(i))))
		mm.set_instance_color(i, Color("814632").lerp(Color("d39959"), 0.5 + 0.5 * sin(i * 3.7)))
	chunks.multimesh = mm
	mouth.add_child(chunks)
	var pit := MeshInstance3D.new()
	pit.mesh = _pit
	pit.position.y = 0.025
	mouth.add_child(pit)
	var ring := MeshInstance3D.new()
	ring.mesh = _rim
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.position.y = 0.12
	mouth.add_child(ring)
	if not entrance:
		var label := Label3D.new()
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.position.y = 2.0
		label.font_size = 40
		label.outline_size = 10
		label.modulate = Color("ffc65b")
		label.pixel_size = 0.013
		mouth.add_child(label)
	add_child(mouth)
	return mouth


func sync(st: GameState, fog: FogView, fx: Fx) -> void:
	for id: int in _mouths.keys():
		if not st.burrows.has(id):
			for part: Node3D in _mouths[id]:
				part.queue_free()
			_mouths.erase(id)
	for id: int in st.burrows:
		var hole: Dictionary = st.burrows[id]
		if not _mouths.has(id):
			_mouths[id] = [_make_mouth(true), _make_mouth(false)]
		var left := float(hole.opens) - st.time
		for i in 2:
			var part: Node3D = _mouths[id][i]
			var at: Vector3 = hole.entry if i == 0 else hole.exit
			part.visible = fog.seen(at.x, at.z)
			if not part.visible:
				continue
			part.position = Vector3(at.x, st.ground(at.x, at.z), at.z)
			var ring := part.get_child(2) as MeshInstance3D
			ring.scale = Vector3.ONE * (1.11 + sin(7.5 * st.time) * 0.08)
			var progress := 1.0 - clampf(left / Defs.BURROW_DIG, 0.0, 1.0)
			var pit := part.get_child(1) as MeshInstance3D
			pit.scale = Vector3.ONE * (0.25 + 0.75 * progress)
			if i == 1:
				var label := part.get_child(3) as Label3D
				label.visible = left > 0.0
				if label.visible:
					label.text = "Подкоп · %d с" % ceili(left)
			if left > 0.0 and st.time >= float(part.get_meta("dust", 0.0)):
				part.set_meta("dust", st.time + 0.45)
				fx.puff(at, Color("ac845e"), 5, 1.4, 0.75)
				fx.burst(at, Color("704732"), 6, 4.0, 0.22, 0.68, -11.0, 55.0, true)
