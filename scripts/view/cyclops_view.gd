extends UnitView
## До выпуска глыба привязана к кости, дальше её рисует узел снаряда.

var _rock: MeshInstance3D


func strike(toss: bool, duration: float) -> void:
	if _rock == null and model != null:
		_rock = model.find_child("rock", true, false) as MeshInstance3D
	if _rock != null:
		_rock.visible = toss
	act("throw" if toss else "attack", duration, true)


func set_hp(frac: float, show_full: bool = false) -> void:
	super.set_hp(frac, show_full)
	# На замахе ладони и камень выше полоски здоровья.
	var t := player.current_animation_position / player.current_animation_length if player != null and player.current_animation == "throw" else 0.0
	_bar.position.y = height + (0.625 if _ranked else 0.45) + 1.3 * smoothstep(0.23, 0.42, t) * (1.0 - smoothstep(0.70, 0.86, t))


func release(dt: float) -> void:
	if _rock != null:
		_rock.hide()
	# У гостя начало замаха и снаряд приходят разными снимками. Если
	# первый снимок опоздал, к моменту броска кисти уже должны разойтись.
	if player != null and player.current_animation == "throw":
		var hit := player.current_animation_length * float(Defs.ENEMIES.cyclops.hit)
		# До отрисовки AnimationPlayer ещё сделает шаг. На первом
		# броске он иногда на кадр впереди симуляции. Поздний снимок
		# уже начавшегося полёта не должен прокручивать руки назад.
		if player.current_animation_position <= hit + dt:
			player.seek(maxf(0.0, hit - dt * player.get_playing_speed()), true)


## Расчётный навес начинается у груди. До выхода над головой выводим
## глыбу из рук и плавно сводим к той же дуге. Место падения не меняется.
static func flight(s: GameState.Shot) -> Vector3:
	const JOIN := 0.42
	if s.t >= JOIN:
		return s.pos
	var forward := Vector3(s.dir.x, 0, s.dir.z).normalized()
	# Кадр выпуска REL в adapt_cyclops_throw.py.
	var offset := forward * 0.85 + Vector3.UP * (6.13 - float(Defs.ENEMIES.cyclops.h) * 0.75)
	# Уже за первый тик снаряд уходит от точки старта. В кадре
	# выпуска показываем его ровно между ладонями, без скачка вверх.
	var step := (s.pos - s.from) * (Defs.TICK / maxf(Defs.TICK, s.t))
	return s.pos + (offset - step) * (1.0 - smoothstep(Defs.TICK, JOIN, s.t))
