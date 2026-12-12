"""Пехота замка. Оба варианта используют один каркас и движения Biped."""

from math import sin, sqrt

import bmesh

from mathutils import Matrix, Vector

from kit import (
	METAL, P, _finish, box, cyl, join, lathe, mirror, mix, move, paint_faces, paint_grad, prism, rgb,
)

BLUE = P.cloth_blue
NAVY = "#183664"
EDGE = "#e2eff7"
STEEL = "#91a6bf"
IRON = "#40516a"
HIDE = "#643c2b"
BRASS = "#ffca62"


def _mail(profile, seg, flat=1.0):
	"""Блики на звеньях сдвинуты через ряд. Не строим каждое кольцо тором."""
	ob = lathe(profile, seg=seg, scale=(1, flat, 1), col=IRON, mat=METAL())
	me = ob.data
	# Вершины соседних колец образуют мелкие дуги. Светлая нижняя
	# кромка каждого ряда перекрывает тёмную верхнюю кромку следующего.
	colors = me.color_attributes["Col"].data
	for v in me.vertices:
		row, i = divmod(v.index, seg)
		if row not in (0, len(profile) - 1) and (row + i) % 2:
			v.co.z -= .012
	for poly in me.polygons:
		if len(poly.vertices) != 4:
			continue
		top = max(i // seg for i in poly.vertices)
		for li in poly.loop_indices:
			row, i = divmod(me.loops[li].vertex_index, seg)
			tint = "#3e4c62" if row == top else ("#667992", "#a9bed1")[(row + i) % 2]
			colors[li].color = (*rgb(tint), 1)
	return ob


def _shell(rows, col, seg=12, metal=False, smooth=48):
	"""Сечения снизу вверх: высота, полуоси, сдвиги центра вправо и вперёд."""
	ob = lathe([(rx, z) for z, rx, *_ in rows], seg=seg, col=col, mat=METAL() if metal else None, smooth=smooth)
	for v in ob.data.vertices:
		_, rx, ry, x, y = rows[v.index // seg]
		v.co.x += x
		v.co.y = y + v.co.y * ry / rx
	return ob


def _face(b, veteran):
	h = b.J["head"]
	skin = "#d99469" if veteran else "#f0b588"
	hair = "#634637" if veteran else "#743b24"
	shadow = mix(skin, "#74392b", .32)
	stubble = mix(shadow, hair, .68 if veteran else .20)

	# По половине лица от переносицы до виска. Нос, глазницы и скулы
	# принадлежат одной сетке, так что в профиль виден излом переносицы.
	rows = [
		(-.158, .058, [.124, .124, .121, .114, .098, .075, .051], stubble),
		(-.139, .094, [.153, .152, .150, .142, .121, .088, .042], stubble),
		(-.111, .117, [.157, .157, .154, .145, .126, .093, .032], skin),
		(-.095, .122, [.164, .164, .162, .153, .134, .096, .030], skin),
		(-.071, .128, [.165, .164, .160, .152, .141, .103, .029], skin),
		(-.060, .131, [.193, .182, .160, .153, .145, .106, .029], skin),
		(-.049, .134, [.196, .185, .157, .154, .147, .110, .029], skin),
		(-.033, .136, [.185, .167, .149, .146, .141, .111, .027], skin),
		(-.017, .137, [.176, .158, .140, .138, .132, .105, .027], shadow),
		(.006, .138, [.168, .164, .163, .159, .145, .109, .026], skin),
		(.043, .137, [.161, .161, .160, .154, .142, .108, .026], skin),
		(.079, .132, [.150, .150, .148, .146, .137, .100, .024], shadow),
	]
	bm = bmesh.new()
	last = []
	for z, width, depths, _ in rows:
		half = [(width * t, y, z) for t, y in zip([0, .105, .207, .375, .566, .82, 1], depths)]
		line = [bm.verts.new((-x, y, z)) for x, y, z in half[::-1]]
		line.extend(bm.verts.new(p) for p in half[1:])
		for i in range(1, len(last)):
			bm.faces.new((last[i], last[i-1], line[i-1], line[i]))
		if not last:
			bm.faces.new(line)
		last = line
	face = _finish(bm, "face", skin, None, 62)
	me = face.data
	for loop in me.loops:
		row, i = divmod(loop.vertex_index, 13)
		color = rows[row][-1]
		if row == 5 and abs(i - 6) < 2:
			color = shadow
		if i in (0, 12) or (veteran and row <= 4 and abs(i - 6) >= 4):
			color = stubble
		elif veteran and (row < 3 or (row == 3 and abs(i - 6) >= 3)):
			color = mix(stubble, hair, .47)
		me.color_attributes["Col"].data[loop.index].color = (*rgb(color), 1)
	b.add(move(face, at=h), "head")

	# Тонкие клинья по дуге надбровья и века, без накладных шариков глаз.
	def detail(points, color, depth=0):
		bm = bmesh.new()
		front = [bm.verts.new(p) for p in points]
		bm.faces.new(front)
		# В глазнице достаточно цветных граней. Объём нужен бровям и усам.
		if depth:
			back = [bm.verts.new((x, y - depth, z)) for x, y, z in points]
			for i in range(len(points)):
				bm.faces.new((front[i-1], back[i-1], back[i], front[i]))
		ob = _finish(bm, "face_detail", color, None, 32, at=h)
		b.add([ob, mirror(ob)], "head")

	detail([(.023, .150, -.023), (.044, .149, -.009), (.065, .145, -.009),
		(.083, .136, -.016), (.057, .146, -.028), (.036, .149, -.027)], "#f4d9ae")
	detail([(.023, .153, -.023), (.039, .154, -.006), (.066, .148, -.004),
		(.087, .139, -.016), (.062, .148, -.012), (.044, .152, -.012)], "#42261e")
	detail([(.041, .154, -.010), (.064, .150, -.010), (.062, .150, -.022),
		(.053, .152, -.028), (.043, .154, -.024)], "#291e19")
	detail([(.046, .156, -.012), (.052, .155, -.012), (.050, .156, -.017)], EDGE)
	detail([(.012, .168, .002), (.047, .169, .020), (.080, .155, .019),
		(.101, .137, .005), (.072, .158, .008), (.046, .171, .005), (.019, .170, -.005)], hair, .013)
	detail([(0, .17, -.094), (.018, .169, -.094), (.048, .160, -.091),
		(.022, .169, -.102), (0, .17, -.101)], "#6d3429")
	if veteran:
		detail([(0, .171, -.069), (.022, .174, -.067), (.056, .166, -.077),
			(.086, .139, -.107), (.049, .164, -.096), (.018, .175, -.087), (0, .176, -.081)], hair, .023)


def _head(b, veteran):
	h = b.J["head"]
	trim = BRASS if veteran else EDGE
	_face(b, veteran)

	# Кольчужный капюшон и парные нащёчники уходят под поля котелка.
	coif = _mail([(.157, -.17), (.153, -.129), (.159, -.09), (.168, -.052),
		(.17, -.014), (.17, .048)], 12, .81)
	b.add(move(coif, at=h + Vector((0, -.042, 0))), "head")
	cheek = prism([(-.052, .058), (.069, .05), (.058, -.077),
		(-.006, -.134), (-.055, -.101)], .023, col=STEEL, mat=METAL())
	move(cheek, at=h + Vector((.154, .053, 0)), rot=(90, 0, -75))
	b.add([cheek, mirror(cheek)], "head")

	dome = lathe([(.174, .049), (.167, .102), (.15, .137), (.104, .166), (.048, .18),
		(0, .182)], seg=16, scale=(1, 1.055, 1), mat=METAL(), smooth=180)
	b.add(move(paint_grad(dome, NAVY if veteran else IRON, "#4475cc" if veteran else EDGE), at=h), "head")
	brim = lathe([(.168, .035), (.224, .018), (.228, .032), (.182, .069),
		(.184, .084), (.182, .101)], seg=20, scale=(1, 1.045, 1), mat=METAL())
	paint_faces(brim, lambda p, n: IRON if n.z < -.1 else trim if p.z < .034 else
		STEEL if p.z < .07 else NAVY if p.z < .085 else trim)
	for v in brim.data.vertices:
		v.co.z += .029 * max(0, v.co.y / .23) ** 2
	b.add(move(brim, at=h), "head")
	# Полоса поперёк светового пятна заметна даже с камеры над двором.
	# На макушке оставляем высоту прежней фаски в 4 мм без скругления всех рёбер.
	peak = .192 - .004 * .014 / sqrt(.104**2 + .014**2)
	rib = [(-.189, .08), (-.179, .11), (-.156, .146), (-.102, .178),
		(0, peak), (.104, .178), (.158, .146), (.183, .092)]
	width = .064 if veteran else .027
	strip = prism(rib + [(y * .91, z - .023) for y, z in reversed(rib)], width,
		col=trim, mat=METAL())
	move(strip, rot=(90, 0, 90))
	b.add(move(strip, at=h - Vector((width / 2, 0, 0))), "head")


def _strap(b, trim):
	# Полосу ведём вдоль поверхности, огибая плечо. Радиусы сечений
	# учитывают и кирасу, и воротник, надетый поверх неё.
	bm = bmesh.new()
	last = None
	for z, x, r, depth in [
		(.97, -.125, .18, .142), (1.019, -.111, .199, .16),
		(1.07, -.096, .19, .16), (1.15, -.05, .215, .185),
		(1.218, 0, .23, .201), (1.31, .074, .23, .202), (1.36, .116, .23, .199),
		(1.395, .141, .234, .204), (1.44, .157, .205, .18), (1.458, .162, .191, .125),
		(1.46, .167, .21, 0),
	]:
		ring = []
		for dx, dy in [(-.033, -.019), (.033, -.019), (.033, .012), (-.033, .012)]:
			y = depth * sqrt(max(0, 1 - ((x + dx) / r) ** 2))
			ring.append(bm.verts.new((x + dx, y + dy, z)))
		if last:
			for i in range(4):
				bm.faces.new((last[i - 1], last[i], ring[i], ring[i - 1]))
		else:
			bm.faces.new(ring[::-1])
		last = ring
	bm.faces.new(last)
	b.add(_finish(bm, "strap", HIDE, None, 45), "chest")
	b.add(cyl(.048, .032, at=(0, .207, 1.218), rot=(90, 0, 0), seg=10, col=trim, mat=METAL()), "chest")
	b.add(cyl(.027, .013, at=(0, .224, 1.218), rot=(90, 0, 0), seg=6, col=NAVY), "chest")


def _body(b, veteran):
	trim = BRASS if veteran else P.steel
	# Пояс остаётся на тазу. Нижний край кирасы заходит за него при скручивании.
	coat = lathe([(.178, .837), (.189, .916), (.167, 1.052)],
		seg=8, scale=(1, .75, 1))
	b.add(paint_grad(coat, BLUE, NAVY), "hips")
	belt = lathe([(.205, .914), (.214, .925), (.203, 1.003), (.193, 1.012)],
		seg=12, scale=(1, .83, 1))
	b.add(paint_grad(belt, P.leather_dark, P.leather), "hips")
	b.add(box((.127, .035, .096), at=(0, .173, .963), col=trim, mat=METAL(), bevel=.009, seg=1), "hips")
	b.add(box((.093, .015, .062), at=(0, .19, .963), col=P.leather_dark, bevel=0), "hips")
	b.add(box((.046, .011, .011), at=(.036, .2, .962), col=trim, mat=METAL(), bevel=0), "hips")
	for sx in (-1, 1):
		b.add(box((.032, .027, .094), at=(sx * .121, .141, .961),
			rot=(0, sx * 6, -sx * 32), col=HIDE, bevel=0), "hips")

	plate = _shell([
		(.981, .178, .146, 0, 0),
		(1.019, .199, .16, 0, 0), (1.038, .197, .159, 0, 0),
		(1.05, .186, .151, 0, 0), (1.125, .199, .164, 0, 0),
		(1.225, .244, .184, 0, .004), (1.306, .247, .18, 0, .005),
		(1.4, .232, .153, 0, 0), (1.458, .144, .126, 0, 0),
	], IRON, seg=12, metal=True)
	paint_grad(plate, IRON, EDGE if veteran else STEEL)
	paint_faces(plate, lambda p, n: trim if 1.019 < p.z < 1.038 else None)
	for v in plate.data.vertices:
		if v.co.y > 0:
			v.co.y *= 1 + .096 * max(0, 1 - abs(v.co.x) / .094)
	b.add(plate, "chest")
	_strap(b, trim)

	# Складки воротника провисают на груди, концы уходят под наплечники.
	cowl = lathe([(.173, 1.366), (.214, 1.38), (.223, 1.409), (.201, 1.426),
		(.226, 1.448), (.206, 1.468), (.164, 1.49), (.121, 1.482)],
		seg=12, scale=(1, .94, 1))
	paint_grad(cowl, NAVY, BLUE)
	for v in cowl.data.vertices:
		p = v.co
		front = max(0, p.y / .204)
		p.z -= (.091 - .48 * (p.z - 1.366)) * front**2
		p.z += .023 * front * sin(v.index // 12 + p.x * 11)
		p.y += .043 * front
	b.add(cowl, "chest")


def _skirt(b, thigh, sx, trim):
	# По центру передника ткань чуть длиннее, края подхвачены боковыми латами.
	hem = _mail([(.109, .62), (.112, .653), (.112, .69)], 10, 1.24)
	b.add(move(hem, at=(sx * .119, 0, 0)), thigh)
	panel = _shell([
		(.668, .125, .151, .119, .004), (.691, .126, .154, .119, .004),
		(.849, .111, .155, .11, 0), (.944, .091, .137, .098, 0),
	], BLUE)
	paint_grad(panel, BLUE, NAVY)
	paint_faces(panel, lambda p, n: trim if .668 < p.z < .69 else None)
	for v in panel.data.vertices:
		p = v.co
		if p.x < .1:
			p.x = max(.002, (p.x - .042) * 1.52)
			p.y *= 1.19
		if p.z < .71:
			p.z -= .04 * max(0, 1 - p.x / .16)
		p.x *= sx
	if sx < 0:
		panel.data.flip_normals()
	b.add(panel, thigh)
	# Боковые латы огибают бедро дугой. Срезы завёрнуты внутрь,
	# чтобы сзади и в шаге не проглядывал открытый край.
	for z, width in [(.747, .273), (.826, .257)]:
		bm = bmesh.new()
		last = []
		for dz, shrink in [(0, .92), (0, 1), (.014, 1), (.112, .81)]:
			line = []
			for x, y in [(.08, -.12), (.083, -.199), (.18, -.158), (width - .023, -.086),
					(width, 0), (width - .023, .086), (.18, .158), (.083, .199), (.08, .12)]:
				line.append(bm.verts.new((sx * x * shrink, y * shrink, z + dz + .29*(x - .16))))
			for i in range(1, len(last)):
				quad = (last[i-1], last[i], line[i], line[i-1])
				bm.faces.new(quad if sx > 0 else quad[::-1])
			last = line
		plate = _finish(bm, "tasset", STEEL, METAL(), 48)
		paint_grad(plate, STEEL, IRON)
		paint_faces(plate, lambda p, n: trim if p.z - .29*(abs(p.x) - .16) < z + .014 else None)
		b.add(plate, thigh)


def _legs(b, side, sx, trim):
	knee, ankle = b.J["knee_" + side], b.J["ankle_" + side]
	thigh, shin = "thigh_" + side, "shin_" + side
	_skirt(b, thigh, sx, trim)
	# Расставляем стопы и слегка разворачиваем носки, не двигая кости шага.
	x = knee.x + sx * .028
	pants = _shell([
		(.413, .07, .068, x, .01), (.474, .09, .09, x, .01),
		(.542, .087, .09, x, .006), (.59, .101, .092, x, .008),
		(.68, .105, .118, sx * .118, 0),
	], "#343b50", seg=8)
	b.add(pants, thigh)
	# Заострённый щиток по передней стороне колена, с ребром и узкой окантовкой.
	kneecap = lathe([(.074, -.037), (.102, 0), (.096, .013), (.081, .016),
		(.062, .038), (0, .066)], seg=8, scale=(1, 1.09, 1), mat=METAL(), smooth=32)
	paint_grad(kneecap, IRON, EDGE)
	paint_faces(kneecap, lambda p, n: trim if 0 < p.z < .016 else None)
	for v in kneecap.data.vertices:
		p = v.co
		p.x *= .86 if p.y > 0 else .96
		p.z -= .032 * (p.x / .102)**2
	b.add(move(kneecap, at=(x, .092, knee.z), rot=(-90, 0, -sx * 7)), shin)

	boot = _shell([
		(.008, .093, .163, 0, .063), (.033, .095, .165, 0, .063),
		(.094, .084, .143, 0, .058), (.112, .076, .105, 0, .019),
		(.152, .072, .084, 0, -.002), (.18, .077, .089, 0, -.006),
		(.214, .078, .089, 0, -.006), (.288, .094, .099, 0, -.009),
		(.299, .109, .114, 0, -.006), (.366, .102, .107, 0, 0),
		(.38, .089, .094, 0, 0), (.474, .081, .079, 0, .008),
	], HIDE, seg=10)
	paint_grad(boot, P.leather_dark, P.leather)
	paint_faces(boot, lambda p, n: "#33252a" if p.z < .034 else
		HIDE if .177 < p.z < .214 else P.leather if .3 < p.z < .366 else
		"#343b50" if p.z > .38 else None)
	for v in boot.data.vertices:
		p = v.co
		p.x += sx * (.052 - .024 * min(1, p.z / .47))
		if .28 < p.z < .38:
			p.z -= .013 * sx * p.x / .11
	b.add(move(boot, at=(ankle.x, .006, 0), rot=(0, 0, -sx * 9)), shin)
	b.add(box((.037, .021, .024), at=(ankle.x + sx * .088, .068, .197),
		rot=(0, 0, -sx * 32), col=trim, mat=METAL(), bevel=0), shin)


def _glove(b, side, sx):
	# Большой палец поперёк сложенных пальцев. Бороздки между ними
	# сделаны на общей поверхности, без отдельных фаланг и дополнительных костей.
	hand = b.J["hand_" + side]
	glove = _shell([
		(-.077, .042, .049, 0, 0),
		(-.042, .057, .065, 0, 0), (-.038, .054, .061, 0, 0),
		(-.006, .061, .07, 0, 0),
		(0, .057, .066, 0, 0),
		(.033, .063, .071, 0, 0), (.039, .057, .066, 0, 0),
		(.068, .059, .063, 0, 0),
		(.078, .049, .053, 0, 0),
	], HIDE, seg=6, smooth=65)
	paint_grad(glove, P.leather_dark, HIDE)
	for v in glove.data.vertices:
		p = v.co
		if p.y < 0:
			p.y = max(-.059, p.y)
		else:
			p.z *= .81
	b.add(move(glove, at=hand, rot=(-62, 0, 0)), "fore_" + side)
	thumb = lathe([(.017, -.05), (.033, -.019), (.029, .028), (.018, .046)],
		seg=6, col=P.leather, scale=(1, .84, 1))
	b.add(move(thumb, at=hand + Vector((-.048 * sx, .036, .029)),
		rot=(-32, sx * 15, 0)), "fore_" + side)


def _arms(b, side, sx, veteran):
	j = b.J
	trim = BRASS if veteran else P.steel
	shoulder, elbow = j["shoulder_" + side], j["elbow_" + side]
	arm, fore = "arm_" + side, "fore_" + side
	sleeve = _mail([(.065, -.32), (.082, -.284), (.089, -.25), (.095, -.214),
		(.099, -.178), (.093, .01)], 8)
	b.add(move(sleeve, at=shoulder, rot=(0, -11 * sx, 0)), arm)

	# Верх наплечника вытянут к шее, нижний край образует угол над бицепсом.
	# У ветерана из-под него выступает ещё одна пластина.
	if veteran:
		lame = lathe([(.107, -.191), (.109, -.176), (.098, -.094)], seg=8,
			scale=(1, 1.12, 1), col=STEEL, mat=METAL())
		paint_grad(lame, STEEL, IRON)
		b.add(move(lame, at=shoulder, rot=(0, -16 * sx, 0)), arm)
	cap = _shell([
		(-.126, .135, .142, sx * .038, 0), (-.104, .134, .143, sx * .038, 0),
		(-.094, .128, .139, sx * .034, 0), (-.03, .133, .143, sx * .016, 0),
		(.038, .125, .134, -sx * .017, 0), (.091, .093, .102, -sx * .053, 0),
		(.117, .045, .059, -sx * .076, 0),
	], BLUE, metal=True, smooth=38)
	paint_grad(cap, NAVY, "#558cff" if veteran else "#437cdd")
	paint_faces(cap, lambda p, n: trim if p.z < -.104 else IRON if p.z < -.094 else None)
	for v in cap.data.vertices:
		p = v.co
		p.z += .063 * abs(p.y / .143) * max(0, 1 - (p.z + .126) / .23)
		p.z -= .028 * max(0, p.x * sx / .17)
	b.add(move(cap, at=shoulder), arm)

	# Обтяжка локтя входит в рукав и раструб наруча при полном сгибе.
	lining = _shell([
		(-.122, .069, .067, 0, 0), (-.038, .082, .082, 0, -.006),
		(.036, .072, .065, 0, -.004),
	], P.leather_dark, seg=6, smooth=62)
	cuff = lathe([(.056, -.285), (.068, -.253), (.069, -.232), (.063, -.226),
		(.092, -.102), (.094, -.081), (.082, -.046)],
		seg=8, mat=METAL(), scale=(1, 1.05, 1))
	paint_grad(cuff, IRON if veteran else P.leather_dark, STEEL if veteran else P.leather)
	paint_faces(cuff, lambda p, n: trim if -.102 < p.z < -.081 or -.253 < p.z < -.232
		else HIDE if p.z < -.253 or p.z > -.081 else None)
	axis = Vector((0, 0, -1)).rotation_difference(j["fore_dir_" + side])
	for ob in (lining, cuff):
		ob.data.transform(Matrix.Translation(elbow) @ axis.to_matrix().to_4x4())
		b.add(ob, fore)
	_glove(b, side, sx)


def _shield(b, veteran):
	# У пехоты общий знак замковой башни. Два шеврона помещаются
	# внутри синего поля и не меняют силуэт на взмахе.
	outline = [(-.265, .252), (-.2, .309), (0, .33), (.2, .309), (.265, .252),
		(.249, -.059), (.198, -.187), (.11, -.279), (0, -.345),
		(-.11, -.279), (-.198, -.187), (-.249, -.059)]
	parts = []

	def layer(points, depth, thickness, col, metal=False, bevel=0):
		ob = prism([(x, -z) for x, z in points], thickness, at=(0, 0, depth),
			col=col, mat=METAL() if metal else None, bevel=bevel, seg=1)
		# У накладок тыльная грань утоплена в предыдущий слой. Дерево
		# набито с обратной стороны, а у металлической основы видны оба торца.
		if not metal:
			bm = bmesh.new()
			bm.from_mesh(ob.data)
			bm.normal_update()
			back = [f for f in bm.faces if f.normal.z * depth < 0]
			bmesh.ops.delete(bm, geom=back, context="FACES")
			bm.to_mesh(ob.data)
			bm.free()
		parts.append(ob)

	layer(outline, -.034, .058, BRASS if veteran else EDGE, True, .01)
	for factor, depth, col in [(.92, -.051, P.wood_dark), (.91, .017, NAVY), (.855, .032, BLUE)]:
		layer([(x * factor, z * factor) for x, z in outline], depth, .021, col)
	paint_grad(parts[-1], "#407cea", "#20469a", axis=1)
	tower = [(-.105, 0), (.105, 0), (.084, .044), (.084, .139), (.113, .16),
		(.113, .223), (.063, .223), (.063, .193), (.025, .193), (.025, .223)]
	tower += [(-x, z) for x, z in reversed(tower[2:])]
	offset = .009 if veteran else -.073
	layer([(x, z + offset) for x, z in tower], .051, .012, P.white)
	gate = [(-.03, 0), (-.03, .067), (0, .089), (.03, .067), (.03, 0)]
	layer([(x, z + offset) for x, z in gate], .062, .005, NAVY)
	if veteran:
		for z in (-.033, -.126):
			layer([(-.139, z), (0, z - .059), (.139, z), (.139, z - .055),
				(0, z - .123), (-.139, z - .055)], .051, .015, BRASS)
	for x in (-.188, .188):
		parts.append(cyl(.014, .012, at=(x, -.208, .055), seg=6,
			col=BRASS if veteran else EDGE, mat=METAL()))
	parts.append(box((.038, .23, .052), at=(0, 0, -.068), col=HIDE, bevel=0))
	ob = join(parts, "shield")
	# Компенсируем сгиб локтя в покое. Щит остаётся жёстким во всех клипах.
	orient = Matrix.Rotation(.74, 3, 'Z') @ Matrix.Rotation(-1.37, 3, 'X')
	orient = Matrix.Rotation(-.59, 3, 'X') @ orient
	center = b.J["hand_l"].lerp(b.J["elbow_l"], .23) + orient @ Vector((0, 0, .137))
	ob.data.transform(Matrix.Translation(center) @ orient.to_4x4())
	b.add(ob, "fore_l")


def dress(b, veteran):
	_head(b, veteran)
	_body(b, veteran)
	for side, sx in (("l", -1), ("r", 1)):
		_arms(b, side, sx, veteran)
		_legs(b, side, sx, BRASS if veteran else P.steel)
	_shield(b, veteran)
