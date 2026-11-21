class_name CastleTorchesView
extends Node3D
## Ночные факелы замка: жаровни у ворот и во дворе. Состояние только читает из GameState.

var st: GameState
var _slots: Array = []   # {root, light, lit, phase}


func build(p_state: GameState) -> void:
	st = p_state
	for i in Defs.CASTLE_TORCHES.size():
		var at := st.torch_pos(i)
		var root := Node3D.new()
		root.position = at
		add_child(root)
		var bowl := Models.make("brazier")
		root.add_child(bowl)
		for p in UnitView.make_flames():
			var flame: CPUParticles3D = p
			flame.position = Vector3(0.0, 1.18, 0.0)
			flame.scale = Vector3.ONE * 0.85
			flame.emitting = false
			root.add_child(flame)
		var light := OmniLight3D.new()
		light.position = Vector3(0.0, 1.55, 0.0)
		light.light_color = Defs.TORCH_COLOR
		light.omni_range = Defs.CASTLE_TORCH_RANGE
		light.omni_attenuation = 1.3
		# Тень чаши даёт тёмный круг на земле — у жаровен замка теней нет.
		light.shadow_enabled = false
		light.light_energy = 0.0
		light.visible = false
		root.add_child(light)
		root.visible = false
		_slots.append({"root": root, "light": light, "lit": false, "phase": float(i) * 1.7})
	sync()


func sync() -> void:
	for i in _slots.size():
		var on := i < st.torch_lit.size() and st.torch_lit[i] != 0
		_set_lit(i, on)


func _set_lit(i: int, on: bool) -> void:
	var slot: Dictionary = _slots[i]
	if bool(slot["lit"]) == on:
		return
	slot["lit"] = on
	var root: Node3D = slot["root"]
	# Модель жаровни с выпеченным огнём: днём целиком прячем, иначе «горит» без света.
	root.visible = on
	var light: OmniLight3D = slot["light"]
	light.visible = on
	light.light_energy = 0.0
	light.shadow_enabled = false
	for c in root.get_children():
		if c is CPUParticles3D:
			var p := c as CPUParticles3D
			p.emitting = on
			if on:
				p.restart()


func _process(dt: float) -> void:
	if st == null or _slots.is_empty():
		return
	# Подхватить событие без отдельного вызова: lit в state меняется чаще, чем sync.
	for i in _slots.size():
		var want := i < st.torch_lit.size() and st.torch_lit[i] != 0
		if bool(_slots[i]["lit"]) != want:
			_set_lit(i, want)
	var flick: Dictionary = Defs.CASTLE_TORCH_FLICK
	for slot in _slots:
		if not bool(slot["lit"]):
			continue
		var light: OmniLight3D = slot["light"]
		slot["phase"] = float(slot["phase"]) + dt * float(flick["hz"])
		var wave := float(flick["base"]) + float(flick["a"]) * sin(float(slot["phase"])) + float(flick["b"]) * sin(float(slot["phase"]) * float(flick["k"]))
		var night_k := clampf(UnitView.night, 0.0, 1.0)
		light.light_energy = Defs.CASTLE_TORCH_ENERGY * night_k * maxf(wave, 0.0)
		light.shadow_enabled = false
