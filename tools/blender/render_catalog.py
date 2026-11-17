"""Каталог моделей: снимок каждого assets/models/*.glb в .preview/catalog/.
Blender -b --factory-startup -P tools/blender/render_catalog.py [-- only=a,b]
Модели не пересобираются: импортируется готовый .glb, снимок тем же сетапом, что kit.preview.
"""

import os
import sys
import traceback

import bpy  # noqa: E402

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kit  # noqa: E402

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
ONLY = []
FILE = None
for a in ARGS:
    if a.startswith("only="):
        ONLY = a[5:].split(",")
    elif a.startswith("file="):
        FILE = os.path.abspath(a[5:])

if FILE:
    # Разовый снимок чужой модели: картинка кладётся рядом с файлом.
    kit.PREVIEW = os.path.dirname(FILE)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=FILE)
    kit.preview(os.path.splitext(os.path.basename(FILE))[0], yaw=35, pitch=28, size=(960, 720))
    print("СНИМОК ГОТОВ")
    sys.exit(0)

kit.PREVIEW = os.path.join(kit.PREVIEW, "catalog")
os.makedirs(kit.PREVIEW, exist_ok=True)

names = sorted(os.path.splitext(f)[0] for f in os.listdir(kit.OUT) if f.endswith(".glb"))
if ONLY:
    names = [n for n in names if n in ONLY]

bad = []
for name in names:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    try:
        bpy.ops.import_scene.gltf(filepath=os.path.join(kit.OUT, name + ".glb"))
        kit.preview(name, yaw=35, pitch=28, size=(960, 720))
    except Exception:
        traceback.print_exc()
        bad.append(name)

print("КАТАЛОГ ГОТОВ: %d шт, не удалось: %s" % (len(names) - len(bad), ", ".join(bad) or "нет"))
