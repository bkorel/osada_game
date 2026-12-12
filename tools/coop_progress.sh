#!/bin/zsh
# tools/coop_progress.sh — две партии через ENet на этой машине.
cd "$(dirname "$0")/.." || exit 1
GODOT_LOCK_PRIO=1
source tools/godot_lock.zsh || exit 1
trap 'godot_lock_release' EXIT
trap 'exit 130' INT TERM HUP
godot_lock_acquire || exit 1

python3 - <<'PY'
from pathlib import Path
import subprocess
import sys


def run(args, limit):
    try:
        p = subprocess.run(["godot", "--headless", "--path", ".", *args],
                           stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                           text=True, timeout=limit)
    except subprocess.TimeoutExpired as e:
        print((e.output or b"").decode(errors="replace")[-3000:])
        print("ПРОВЕРКА ЗАВИСЛА", *args)
        sys.exit(2)
    bad = p.returncode or any(s in p.stdout for s in ("SCRIPT ERROR", "ERROR:", "Parse Error", "Failed to load script"))
    if bad or args[0] == "-s":
        print(p.stdout, end="")
    if bad:
        sys.exit(1)
    return p.stdout


cache = Path(".godot/global_script_class_cache.cfg")
if (not cache.exists() or not Path("tools/coop_progress.gd.uid").exists()
        or any(f.stat().st_mtime > cache.stat().st_mtime for f in Path("scripts").rglob("*.gd"))):
    run(["--import"], 300)
if "COOP ok" not in run(["-s", "tools/coop_progress.gd"], 90).splitlines():
    sys.exit(1)
PY
