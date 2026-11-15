#!/bin/zsh
# Сборка моделей: tools/blender.sh <скрипт из tools/blender> [аргументы скрипта]
# Пример: tools/blender.sh build_beasts.py preview wolf spider
# Blender идёт без окна и с заводскими настройками, поэтому открытую сцену пользователя не трогает.
# После сборки модели переимпортируются в Godot: без этого игра увидит старую версию.
# Код возврата: 0 — собрано и импортировано, иначе — ошибка скрипта сборки (её строки печатаются).
cd "$(dirname "$0")/.."
[ -n "$1" ] || { echo "Не назван скрипт. Пример: tools/blender.sh build_beasts.py preview wolf"; exit 1; }
SCRIPT=tools/blender/$1; shift
[ -f "$SCRIPT" ] || { echo "Нет скрипта $SCRIPT"; exit 1; }
[ -f .godot/global_script_class_cache.cfg ] || godot --headless --path . --import > /dev/null 2>&1
LOG=${OSADA_LOG:-.godot/blender.log}
/Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup --python-exit-code 1 -P "$SCRIPT" -- "$@" > "$LOG" 2>&1
CODE=$?
if [ $CODE -ne 0 ] || grep -q -E '^Traceback|^Error: ' "$LOG"; then
	echo "СБОРКА НЕ ПРОШЛА:"
	grep -E -A 12 '^Traceback|^Error: ' "$LOG" | head -40
	exit 1
fi
tail -${OSADA_LINES:-6} "$LOG"
godot --headless --path . --import > /dev/null 2>&1
echo "Модели собраны и импортированы."
