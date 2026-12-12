#!/bin/zsh
# Б3. Все сцены или названные, например tools/siege_routes.sh gate close
cd "$(dirname "$0")/.." || exit 1
GODOT_LOCK_PRIO=2
source tools/godot_lock.zsh
godot_lock_acquire
trap 'godot_lock_release' EXIT

# Ограничиваем и первый импорт. При таймауте дожидаемся остановки до сдачи очереди.
python3 - "$@" <<'PY'
import os
import pathlib
import subprocess
import sys

log = pathlib.Path(os.environ.get("OSADA_LOG", ".godot/siege_routes.log"))
log.parent.mkdir(parents=True, exist_ok=True)

def run(limit, *args):
    with log.open("w") as out:
        try:
            result = subprocess.run(["godot", "--headless", "--path", ".", *args],
                                    stdout=out, stderr=subprocess.STDOUT, timeout=limit)
        except subprocess.TimeoutExpired:
            print(f"ПРОГОН ЗАВИС за {limit} с, журнал {log}")
            sys.exit(2)
    output = log.read_text(errors="replace")
    if result.returncode or any(s in output for s in ("SCRIPT ERROR", "Parse Error", "Failed to load script")):
        print(output if args[0] == "-s" else output[-4000:], end="")
        sys.exit(1)
    return output

if not pathlib.Path(".godot/global_script_class_cache.cfg").exists() or not pathlib.Path("tools/siege_routes.gd.uid").exists():
    run(300, "--import")
output = run(180, "-s", "tools/siege_routes.gd", "--", *sys.argv[1:])
print(output, end="")
sys.exit(0 if "ROUTES ok" in output.splitlines() else 1)
PY
