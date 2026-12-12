"""Стрелок гарнизона из актуального archer_grok.glb.

tools/blender.sh build_longbow.py preview
Позы снимаются с повторно загруженного результата.
"""

import os
import sys
from math import cos, pi, radians, sin

import bpy
from mathutils import Matrix, Vector

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kit import OUT, P, PREVIEW, export, join, mix, reset, rgb


BLUE = P.cloth_blue
LIGHT = "#609de6"
INK = "#122752"
GOLD = "#ffca58"
IVORY = "#fff1c6"


def load(name):
	scene = reset()
	# В исходнике 78 кадров за 3,25 с. При 30 Гц Blender сдвинет отпуск тетивы.
	scene.render.fps = 24
	bpy.ops.import_scene.gltf(filepath=os.path.join(OUT, name + ".glb"), bone_heuristic="BLENDER")
	rig = bpy.data.objects["ArcherRig"]
	for track in rig.animation_data.nla_tracks:
		track.mute = True
	return rig


class Strips:
	"""Полосы между соседними рядами вершин. Кайма делит вершины с тканью."""

	def __init__(self):
		self.points = []
		self.weights = []
		self.faces = []
		self.colors = []

	def row(self, points, bone):
		start = len(self.points)
		for p in points:
			self.points.append(p)
			self.weights.append({bone: 1.0} if isinstance(bone, str) else bone)
		return list(range(start, len(self.points)))

	def band(self, a, b, color, closed=True, reverse=False):
		for i in range(len(a) if closed else len(a) - 1):
			j = (i + 1) % len(a)
			face = (a[i], a[j], b[j], b[i])
			self.faces.append(face[::-1] if reverse else face)
			self.colors.append(color if isinstance(color, str) else color[i])

	def mesh(self, name, ob=None):
		me = bpy.data.meshes.new(name)
		me.from_pydata(self.points, [], self.faces)
		if ob is None:
			ob = bpy.data.objects.new(name, me)
			bpy.context.collection.objects.link(ob)
		else:
			ob.data = me
		me.materials.append(bpy.data.materials["matte"])
		col = me.color_attributes.new(name="Col", type="FLOAT_COLOR", domain="CORNER")
		for face, color in zip(me.polygons, self.colors):
			face.use_smooth = True
			for i in face.loop_indices:
				col.data[i].color = (*rgb(color), 1)
		for i, weights in enumerate(self.weights):
			for name, weight in weights.items():
				group = ob.vertex_groups.get(name) or ob.vertex_groups.new(name=name)
				group.add([i], weight, "REPLACE")
		return ob


def outfit(body):
	me = body.data
	col = me.color_attributes.active_color
	for loop in me.loops:
		v = me.vertices[loop.vertex_index]
		x, y, z = v.co
		c = col.data[loop.index]
		r, g, b = c.color_srgb[:3]
		# У камзола сохраняем запечённые тени, пояс и отделку груди.
		if b > r * 1.4 and b > g and z > .58:
			c.color_srgb = (.055 + .08*b, .09 + .30*b, .17 + .53*b, 1)
		elif z < .58 or (.58 < z < .91 and abs(x) > .235):
			c.color_srgb = (r*1.25, g*1.09, b*.97, 1)
	for v in me.vertices:
		x, y, z = v.co
		# Свободный конец старой шапки убираем внутрь капюшона.
		if z > 1.42 and y < -.10 and (x < .11 or z > 1.50):
			v.co.x *= .48
			v.co.y = -.10 + (y + .10) * .26
		# У колчана широкий верх и узкое дно. Отводим его от складок плаща.
		elif .77 < z < 1.49 and y < -.09 and x > -.18:
			v.co.y -= min(.088, (-y-.09)*1.5)


def hood(s):
	# Вертикальные сечения от подкладки у лица до острия на затылке.
	last = None
	for y, w, top, bottom, brow, color in [
		(.126,.143,1.63,1.24,.130,INK),
		(.188,.164,1.68,1.21,.127,INK),
		(.201,.184,1.71,1.19,.137,GOLD),
		(.186,.202,1.74,1.18,.140,IVORY),
		(.169,.216,1.754,1.18,.131,INK),
		(.142,.230,1.784,1.19,.110,LIGHT),
		(.070,.246,1.840,1.19,.044,BLUE),
		(-.024,.244,1.870,1.20,.010,BLUE),
		(-.109,.219,1.862,1.25,0,"#2758ad"),
		(-.181,.175,1.831,1.34,0,"#204e99"),
		(-.231,.112,1.798,1.49,0,"#1b4288"),
		(-.292,.056,1.772,1.63,0,"#183778"),
		(-.355,.002,1.731,1.727,0,"#142c60"),
	]:
		points = []
		for i in range(20):
			a = 2*pi*i/20
			t = cos(a)
			peak = max(t, 0)**12
			points.append((w*sin(a), y + brow*(.68*max(t, 0) + .32*peak),
						   bottom + (top-bottom)*(.5+.5*t) - .025*(max(t, 0)-peak)))
		row = s.row(points, "head")
		if last:
			colors = [mix(color, INK, .42*max(0, -cos((i+.5)*pi/10))) for i in range(20)]
			s.band(last, row, colors, reverse=True)
		last = row

	# Складки воротника остаются на плечах при повороте головы.
	last = None
	for w, d, z, drop, color in [
		(.118,.115,1.312,.026,INK), (.183,.155,1.295,.042,"#214887"),
		(.225,.179,1.268,.065,LIGHT), (.246,.184,1.230,.088,BLUE),
		(.263,.171,1.201,.097,"#1d4790"), (.275,.175,1.183,.106,IVORY),
		(.28,.166,1.167,.106,P.gold), (.234,.144,1.144,.109,INK),
	]:
		row = s.row([(w*sin(a), .044+d*cos(a), z-drop*max(cos(a),0)**3)
					 for a in (i*pi/8 for i in range(16))], "Chest")
		if last:
			s.band(last, row, color)
		last = row


def cloak(s):
	# Кромка расходится за ногами, верх проходит под колчаном.
	last = lining = None
	for z, width, back, pleat, color, weights in [
		(1.233,.176,.056,.006,INK,"Chest"),
		(1.129,.237,.099,.011,BLUE,"Chest"),
		(.965,.238,.101,.019,BLUE,{"Chest":.25,"Spine":.75}),
		(.791,.258,.130,.025,"#295ab5",{"Spine":.6,"Hips":.4}),
		(.578,.305,.217,.034,"#214e9d","Hips"),
		(.478,.328,.255,.039,"#1a418d","Hips"),
		(.452,.334,.265,.040,IVORY,"Hips"),
		(.425,.340,.273,.041,INK,"Hips"),
		(.406,.345,.280,.042,GOLD,"Hips"),
	]:
		points = []
		for i in range(19):
			u = (i-9)/9
			fold = cos(3*pi*u)
			points.append((width*u, -back + .066*u*u - pleat*fold,
						   z + max(0, .85-z)*(.21*abs(u)-.092*fold)))
		row = s.row(points, weights)
		inside = s.row([(x,y+.008,h) for x,y,h in points], weights)
		if last:
			colors = [mix(color, INK, .35*(1-cos((i-8.5)*pi/3))) for i in range(18)]
			if z > .48:
				colors[0] = colors[-1] = P.gold
			s.band(last, row, colors, closed=False, reverse=True)
			# В игре материал отсекает изнанку.
			s.band(lining, inside, INK if z > .48 else color, closed=False)
			s.band([last[0],lining[0]], [row[0],inside[0]], P.gold, closed=False)
			s.band([lining[-1],last[-1]], [inside[-1],row[-1]], P.gold, closed=False)
		last, lining = row, inside
	s.band(last, lining, P.gold, closed=False, reverse=True)


def inset(s, center, size, bone, color, slope=0, sides=8):
	x, y, z = center
	w, d, h = size
	last = None
	for r, depth in [(1,-.65),(.93,.36),(.62,.85),(.01,1)]:
		row = s.row([(x + w*r*sin(a), y + d*depth + slope*w*r*sin(a), z + h*r*cos(a))
					 for a in (2*pi*i/sides for i in range(sides))], bone)
		if last:
			s.band(last, row, color)
		last = row


def detail(s):
	# Тёмные глаза и блики остаются читаемыми под козырьком.
	for side in (-1, 1):
		inset(s, (.066*side,.211,1.467), (.029,.014,.036), "head", "#261c20", -.29*side)
		inset(s, (.066*side-.006,.225-.002*side,1.479), (.008,.004,.009), "head", IVORY, sides=5)
	inset(s, (0,.231,1.115), (.060,.020,.080), "Chest", GOLD, sides=4)
	inset(s, (0,.251,1.115), (.035,.012,.050), "Chest", "#28b9da", sides=4)
	inset(s, (0,.232,.852), (.055,.016,.047), "Spine", P.gold, sides=4)


def bow():
	# Наклон сохраняет просвет у земли в походке с низко опущенной кистью.
	s = Strips()
	def axis(z):
		return Vector((-.307 - .095*(z-.58), -.305 - .186*(z-.58), z))
	last = None
	for z, depth, width, color in [
		(.078,.000,.004,GOLD), (.105,.007,.018,GOLD), (.136,.020,.023,P.brass),
		(.177,.059,.022,INK), (.190,.076,.025,GOLD),
		(.260,.153,.030,"#bc6930"), (.355,.244,.034,"#bc6930"),
		(.401,.282,.043,BLUE), (.417,.293,.044,GOLD), (.480,.334,.028,INK),
		(.496,.338,.031,GOLD), (.528,.345,.022,P.leather_dark),
		(.580,.360,.021,P.leather_dark), (.661,.373,.022,P.leather_dark),
		(.688,.379,.032,GOLD), (.752,.390,.046,INK), (.771,.394,.046,GOLD),
		(.845,.402,.036,BLUE), (.990,.402,.033,"#b7652e"),
		(1.171,.377,.030,"#b7652e"), (1.355,.315,.026,"#b7652e"),
		(1.501,.235,.024,"#b7652e"), (1.627,.141,.023,"#b7652e"),
		(1.661,.109,.029,GOLD), (1.741,.035,.021,INK),
		(1.788,.006,.020,P.brass), (1.908,.000,.003,GOLD),
	]:
		sweep = .114 * min(1,max(0,(z-.615)/.15)) * min(1,(1.908-z)/.9)
		row = s.row([axis(z) + Vector((width*cos(a) - sweep, depth+width*1.17*sin(a), 0))
					 for a in (i*pi/4 for i in range(8))], "Bow")
		if last:
			s.band(last, row, [mix(color, IVORY, .40) if i in (1,2) else
							   mix(color, INK, .35) if i in (5,6) else color for i in range(8)])
		last = row
	s.mesh("Longbow", bpy.data.objects["BowWood"])

	# У концов вес Bow, середину уводит исходная дорожка StringDraw.
	s = Strips()
	last = None
	for z, bone in [(.078,"Bow"),(.580,"StringDraw"),(1.908,"Bow")]:
		row = s.row([axis(z) + Vector((.0035*cos(i*pi/2), .0035*sin(i*pi/2), 0))
					 for i in range(4)], bone)
		if last:
			s.band(last, row, IVORY)
		last = row
	s.mesh("String", bpy.data.objects["Taut_bowstring"])


def settle(rig):
	# Наклон вокруг оси стрелы уводит тетиву с макушки. После выстрела
	# дуга обходит колено, при падении ложится рядом с бойцом.
	bow = rig.pose.bones["Bow"]
	for name, first, last in [("attack", 0, 78), ("death", 10, 58)]:
		rig.animation_data.action = bpy.data.actions[name]
		for frame in range(first, last+1):
			bpy.context.scene.frame_set(frame)
			if name == "attack":
				u = max(0, (frame-61)/(last-61))
				t = sin(pi*u)**2
				v = min(1,max(0,(frame-56)/9))
				tilt = 1.14 * (1 - v*v*(3-2*v))
				rot = (Matrix.Rotation(-1.2*t, 4, "Z") @ Matrix.Rotation(.15*t, 4, "X")
					   @ Matrix.Rotation(tilt, 4, "Y"))
			else:
				t = min(1, (frame-first)/21)
				t = t*t*(3-2*t)
				rot = (Matrix.Rotation(-1.5*min(1,1.7*t), 4, "Z")
					   @ Matrix.Rotation(1.58*t, 4, "Y") @ Matrix.Rotation(.6*t, 4, "X"))
			matrix = rot @ bow.bone.matrix_local
			matrix.translation = bow.head
			bow.matrix = matrix
			bow.keyframe_insert(data_path="rotation_quaternion", frame=frame)
	rig.animation_data.action = None


def build():
	rig = load("archer_grok")
	for ob in rig.children:
		ob.data.color_attributes.active_color.name = "Col"
	for mat in bpy.data.materials:
		if mat.node_tree:
			for node in mat.node_tree.nodes:
				if node.type == "ATTRIBUTE":
					node.attribute_name = "Col"
	body = bpy.data.objects["ArcherBody"]
	outfit(body)
	s = Strips()
	hood(s)
	cloak(s)
	detail(s)
	join([body, s.mesh("Mantle")], "ArcherBody")
	bow()
	settle(rig)
	export("longbow", rig)



def poses():
	rig = load("longbow")
	scene = bpy.context.scene
	# Собираем лист из запечённых поз без дополнительных скелетов и действий.
	for clip, frame, yaw, pitch, x, z in [
		("idle", 0, 0, 5, 2.85, 1.33), ("idle", 20, -54, 15, .95, 1.33),
		("head_turn", 24, 155, 18, -.95, 1.33), ("walk", 7, -104, 8, -2.85, 1.33),
		("attack", 54, -32, 5, 2.85, -1.26), ("attack", 55, 134, 22, .95, -1.26),
		("attack", 69, 33, 24, -.95, -1.26), ("death", 58, 36, 54, -2.85, -1.26),
	]:
		rig.animation_data.action = bpy.data.actions[clip]
		scene.frame_set(frame)
		deps = bpy.context.evaluated_depsgraph_get()
		copies = []
		for ob in rig.children:
			mesh = bpy.data.meshes.new_from_object(ob.evaluated_get(deps))
			mesh.transform(Matrix.Rotation(-radians(pitch), 4, "X") @ Matrix.Rotation(radians(yaw), 4, "Z"))
			copy = bpy.data.objects.new("pose", mesh)
			scene.collection.objects.link(copy)
			copies.append(copy)
		for axis, center in [(0,x),(2,z)]:
			values = [v.co[axis] for o in copies for v in o.data.vertices]
			for o in copies:
				o.location[axis] = center - (max(values)+min(values))*.5
	for ob in rig.children:
		ob.hide_render = True
	scene.world = bpy.data.worlds.new("Sky")
	scene.world.color = (.14, .19, .29)
	for pos, energy, color in [
		((3,4,5), 3.7, (1,.89,.73)), ((-2,2,2), 1.6, (.66,.81,1)), ((0,-3,2), 3.8, (.78,.91,1)),
	]:
		sun = bpy.data.objects.new("lamp", bpy.data.lights.new("lamp", "SUN"))
		scene.collection.objects.link(sun)
		sun.rotation_euler = Vector(pos).to_track_quat("Z", "Y").to_euler()
		sun.data.energy = energy
		sun.data.color = color
	cam = bpy.data.objects.new("camera", bpy.data.cameras.new("camera"))
	scene.collection.objects.link(cam)
	scene.camera = cam
	cam.location = (0, 6, 0)
	cam.rotation_euler = (pi/2, 0, pi)
	cam.data.type = "ORTHO"
	cam.data.ortho_scale = 7.8
	scene.render.engine = "CYCLES"
	scene.cycles.samples = 5
	scene.cycles.max_bounces = 2
	scene.render.resolution_x = 1716
	scene.render.resolution_y = 1232
	scene.view_settings.view_transform = "Standard"
	scene.render.filepath = os.path.join(PREVIEW, "longbow-poses.png")
	bpy.ops.render.render(write_still=True)


if __name__ == "__main__":
	build()
	if "preview" in sys.argv:
		poses()
