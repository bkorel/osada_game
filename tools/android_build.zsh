#!/bin/zsh
# Локальная подписанная сборка тем же пресетом, который используется в Actions.
set -eu
cd "$(dirname "$0")/.."
export ANDROID_HOME="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
export JAVA_HOME="${JAVA_HOME:-/Applications/Android Studio.app/Contents/jbr/Contents/Home}"
export PATH="$JAVA_HOME/bin:$ANDROID_HOME/platform-tools:$PATH"
key_dir="${OSADA_KEY_DIR:-$HOME/.android/osada}"
export GODOT_ANDROID_KEYSTORE_RELEASE_PATH="${GODOT_ANDROID_KEYSTORE_RELEASE_PATH:-$key_dir/release.p12}"
export GODOT_ANDROID_KEYSTORE_RELEASE_USER="${GODOT_ANDROID_KEYSTORE_RELEASE_USER:-osada}"
if [[ -z "${GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD:-}" ]]; then
	[[ -r "$key_dir/password" ]] || { echo "Нужен ключ подписи Android. Смотри tools/ANDROID.md."; exit 1; }
	export GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD="$(<"$key_dir/password")"
fi
[[ -r "$GODOT_ANDROID_KEYSTORE_RELEASE_PATH" ]] || { echo 'Не найден ключ подписи Android'; exit 1; }
python3 tools/android_version.py
mkdir -p build/android
GODOT_LOCK_PRIO=1
source tools/godot_lock.zsh
godot_lock_acquire
trap 'godot_lock_release' EXIT INT TERM
python3 - <<'PY'
from pathlib import Path
import subprocess, os, re
out = Path('build/android/Osada.apk')
out.unlink(missing_ok=True)
for step,args in [('import',['--import']),('export',['--export-release','Android',str(out)])]:
	log = out.parent / (step+'.log')
	with log.open('wb') as f:
		proc = subprocess.run(['godot','--headless','--path','.',*args],stdout=f,stderr=subprocess.STDOUT,timeout=360)
	text = log.read_text(errors='replace')
	errors = [x for x in text.splitlines() if re.search('SCRIPT ERROR|Parse Error|ERROR:|Error:|Failed to load script',x)]
	if proc.returncode or errors:
		print('\n'.join((errors or text.splitlines()[-12:])[:18]))
		raise SystemExit(f'Ошибка на этапе {step}, см. {log}')
if not out.is_file():
	raise SystemExit('Экспорт не создал APK')
sdk = Path(os.environ['ANDROID_HOME'])
tools = max((sdk/'build-tools').glob('*/apksigner'),key=lambda p:tuple(int(x) for x in re.findall('[0-9]+',p.parent.name))).parent
subprocess.run([str(tools/'apksigner'),'verify','--verbose',str(out)],check=True)
print(out, round(out.stat().st_size/1048576,1),'МиБ')
PY
