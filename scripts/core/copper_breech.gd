extends RefCounted
## Установка общая для замка. Уже выпущенный снаряд сохраняет свой заряд.

static func recover(sim: Sim) -> void:
	var holder := -1
	for gun in sim.st.yards.platforms:
		if gun.weapon == "yard_cannon" and gun.alive():
			holder = gun.id
			break
	sim._emit(["breech", holder, true])


static func fire(sim: Sim, gun: GameState.Struct, target: Vector3, owner: int, soldier: int, mark: Array) -> Vector3:
	var st := sim.st
	var origin := st.cannon_origin(gun)
	var dir := (st.cannon_aim(gun, target, mark) - origin).normalized()
	var sides := Defs.GRAPE_SIDE if st.grape(gun) else 0
	var struck := {}
	for i in range(-sides, sides + 1):
		var shot := sim._shot("yard_ball", origin)
		shot.dir = dir.rotated(Vector3.UP, deg_to_rad(i * Defs.GRAPE_STEP))
		shot.speed = Defs.WEAPONS[gun.weapon].speed
		shot.dur = st.gun_range(gun) / (shot.speed * Vector2(dir.x, dir.z).length())
		shot.dmg = st.gun_damage(gun)
		shot.owner = owner
		shot.soldier_id = soldier
		shot.launch = gun.id
		if sides > 0:
			shot.hit = struck
		elif st.breech == gun.id:
			shot.pierce = 2
	return dir


static func impact(sim: Sim, shot: GameState.Shot, start: Vector3, limit: float) -> bool:
	var st := sim.st
	var gun := st.structs[shot.launch]
	var reach := shot.dur * shot.speed * Vector2(shot.dir.x, shot.dir.z).length()
	# Обе цели могут лежать на одном отрезке тика. Стена ограничивает и второе попадание.
	while true:
		var enemy := st.cannon_victim(gun, start, shot.pos, limit, false, shot.hit, reach)
		if enemy == null:
			return false
		var pierce: bool = shot.pierce > 1 and (Defs.ENEMIES[enemy.kind].has("armor") or st.artillery_protection(enemy) > 0.0)
		shot.hit[enemy.id] = true
		sim._garrison_hit(enemy, shot.dmg, shot.kind, shot.soldier_id, shot.owner, "foe", false, pierce)
		if not pierce:
			return true
		shot.pierce -= 1
		shot.dmg *= Defs.BREECH_RETAIN
	return false
