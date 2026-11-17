"""Разбор присланной модели: меши, кости, анимации, материалы, текстуры.
Запуск: tools/blender.sh inspect_glb.py <путь.glb>"""

import os
import sys

import bpy

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kit


def main() -> None:
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    path = argv[0]
    kit.reset()
    bpy.ops.import_scene.gltf(filepath=path)

    print("=== ОБЪЕКТЫ ===")
    for o in bpy.data.objects:
        if o.type == "MESH":
            tris = sum(len(p.vertices) - 2 for p in o.data.polygons)
            uv = len(o.data.uv_layers)
            vc = len(o.data.color_attributes)
            print("MESH %s: verts=%d tris=%d uv=%d vcol=%d mats=%s" % (
                o.name, len(o.data.vertices), tris, uv, vc,
                [m.name if m else "-" for m in o.data.materials]))
        elif o.type == "ARMATURE":
            print("ARMATURE %s: bones=%d" % (o.name, len(o.data.bones)))
            for b in o.data.bones:
                print("  bone %s (parent=%s)" % (b.name, b.parent.name if b.parent else "-"))
        else:
            print("%s %s" % (o.type, o.name))

    print("=== АНИМАЦИИ ===")
    for a in bpy.data.actions:
        print("ACTION %s: frames %.0f..%.0f (%.2f c)" % (
            a.name, a.frame_range[0], a.frame_range[1],
            (a.frame_range[1] - a.frame_range[0]) / bpy.context.scene.render.fps))

    print("=== ИЗОБРАЖЕНИЯ ===")
    for im in bpy.data.images:
        print("IMG %s: %sx%s" % (im.name, im.size[0], im.size[1]))

    print("=== МАТЕРИАЛЫ ===")
    for m in bpy.data.materials:
        print("MAT %s" % m.name)


main()
