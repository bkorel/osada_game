#!/bin/zsh
# Проверяет события двух пальцев в реальной одиночной партии после импорта.
set -eu
args=()
if (( $# )); then
	mkdir -p "$1"
	args=("${1:A}")
fi
cd "$(dirname "$0")/.."
GODOT_LOCK_PRIO=0
source tools/godot_lock.zsh
godot_lock_acquire
trap 'godot_lock_release' EXIT INT TERM
python3 - "${args[@]}" <<'PY'
import subprocess, sys
cmd = ['godot','--path','.','--audio-driver','Dummy','-s','tools/touch_input_test.gd','--',*sys.argv[1:]]
run = subprocess.run(cmd, timeout=120, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
print(run.stdout, end='')
if run.returncode or 'TOUCH_INPUT ok' not in run.stdout or 'SCRIPT ERROR' in run.stdout or 'ERROR:' in run.stdout:
    sys.exit(1)
PY
