"""Проверка импорта GLB: импортирует файл и печатает число действий.
Запуск: tools/blender.sh try_import.py <путь.glb>
"""
import os
import sys

import bpy

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
SRC = os.path.abspath(argv[0])
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=SRC)
print("IMPORT OK, действий:", len(bpy.data.actions))
