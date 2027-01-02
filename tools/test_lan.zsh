#!/bin/zsh
# После импорта проверяем обмен двух процессов на этом же компьютере.
set -eu
cd "$(dirname "$0")/.."
GODOT_LOCK_PRIO=1
source tools/godot_lock.zsh
godot_lock_acquire
trap 'godot_lock_release' EXIT INT TERM
python3 - <<'PY'
import subprocess, tempfile, time
from pathlib import Path

def start(name, args):
    log = path / (name + '.log')
    with log.open('w') as out:
        return subprocess.Popen(['godot', '--path', '.', '--audio-driver', 'Dummy', *args],
                                stdout=out, stderr=subprocess.STDOUT), log

def check(run, marker):
    process, log = run
    result = process.wait(timeout=50)
    text = log.read_text()
    print(text, end='', flush=True)
    if result or marker not in text or 'ERROR:' in text or 'ОШИБКА' in text:
        raise SystemExit('Проверка не прошла · ' + log.stem)

def close(run):
    if run and run[0].poll() is None:
        run[0].kill()
        run[0].wait()

with tempfile.TemporaryDirectory() as temp:
    path = Path(temp)
    sockets = start('sockets', ['--headless', '-s', 'tools/lan_beacon_test.gd'])
    try:
        check(sockets, 'LAN_BEACON ok')
    finally:
        close(sockets)
    for touch in (False, True):
        args = ['-s', 'tools/lan_menu_test.gd', '--', 'menu']
        if touch:
            args += ['lan_slow']
        host = start('host', ['--headless', *args, 'lan_host'])
        guest = None
        try:
            for i in range(200):
                if 'LAN_WAIT' in host[1].read_text():
                    break
                if host[0].poll() is not None:
                    break
                time.sleep(0.1)
            if 'LAN_WAIT' not in host[1].read_text():
                print(host[1].read_text())
                raise SystemExit('Ведущий не запустился')
            guest = start('guest', args + (['touch'] if touch else []))
            check(guest, 'LAN_DAY ok' if touch else 'LAN_MENU ok')
            check(host, 'LAN_DAY ok' if touch else 'LAN_MENU ok')
        finally:
            close(guest)
            close(host)
PY
