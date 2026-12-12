#!/bin/zsh
# Из корня проверяемой копии. Одна очередь для импорта и проверки.
cd "$(dirname "$0")/.." || exit 1
set -e
[[ -f tools/farm_plots_test.gd && -f project.godot ]]
GODOT_LOCK_PRIO=1
source tools/godot_lock.zsh
trap 'godot_lock_release' EXIT
trap 'exit 130' INT TERM
godot_lock_acquire
python3 - <<'PY'
import subprocess, sys
for args in (["--import"], ["-s", "tools/farm_plots_test.gd"]):
    try:
        run = subprocess.run(["godot", "--headless", "--path", ".", *args],
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=300)
    except subprocess.TimeoutExpired as e:
        print((e.output or b"").decode(errors="replace")[-3000:])
        print("ПРОВЕРКА ЗАВИСЛА", *args)
        sys.exit(2)
    log = run.stdout
    bad = run.returncode or any(s in log for s in ("SCRIPT ERROR", "Parse Error", "Failed to load script", "ERROR:"))
    if bad or args[0] == "-s":
        print(log, end="")
    if bad or (args[0] == "-s" and "FARM ok" not in log.splitlines()):
        sys.exit(1)
PY
