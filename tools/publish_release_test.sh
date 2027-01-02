#!/bin/bash
# Публикация на маленьких архивах в отдельной папке. Все вызовы gh — подмена.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d "$PWD/.publish-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp"/{tools,scripts/core,dist/osada-Windows,dist/osada-macOS,dist/osada-Android,Osada.app/Contents,tags,assets}
cp tools/{publish_release.sh,release_plan.py,make_patch.py,check_android_apk.py,android_ci_export.sh} "$tmp/tools/"
cd "$tmp"
export PATH="$tmp:$PATH" TMPDIR="$tmp" GH_REPO=test/osada GH_TOKEN=test
old=a4c5b39d2967dff7684e9116ed2bbdac6b5872d5
new=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
other=cccccccccccccccccccccccccccccccccccccccc
export GITHUB_SHA="$new" GITHUB_EVENT_BEFORE=""
echo "$new" > tags/build
printf 'setup' > dist/osada-Windows/Osada-Setup.exe
printf 'dmg' > dist/osada-macOS/Osada-macOS.dmg
python3 - <<'PY'
import random
from pathlib import Path
data = random.Random(7).randbytes(65536)
Path("dist/osada-Windows/Osada.exe").write_bytes(data)
Path("Osada.app/Contents/game").write_bytes(data)
Path("dist/osada-Android/Osada.apk").write_bytes(data)
PY
COPYFILE_DISABLE=1 tar -cf dist/osada-macOS/Osada-app.tar Osada.app

cat > apksigner <<'FAKE'
#!/bin/bash
set -eu
test "$1 $2" = "verify --print-certs"
test -s "$3"
if [ -e bad-signature ]; then exit 1; fi
if [ -e ci-key ]; then echo "V3.0 Signer: certificate DN: CN=Osada CI"; fi
id=1
if [[ -e changed-key && "$3" == work/prev/* ]]; then id=2; fi
if [[ "$3" == work/prev/* ]]; then
	printf 'Signer #1 certificate SHA-256 digest: %064d\n' "$id"
else
	printf 'V3.0 Signer: certificate SHA-256 digest: %064d\n' "$id"
fi
FAKE
cat > aapt2 <<'FAKE'
#!/bin/bash
set -eu
test "$1 $2" = "dump badging"
code=2
if [[ "$3" == work/prev/* && ! -e same-code ]]; then code=1; fi
echo "package: name='com.bkorel.osada' versionCode='$code' versionName='$VER'"
if [ ! -e missing-abi ]; then echo "native-code: 'arm64-v8a' 'x86_64'"; fi
FAKE
cat > git <<'FAKE'
#!/bin/bash
case "$1" in
	cat-file) exit 0 ;;
	log) echo "Игроку: Ворота починены." ;;
	*) exit 43 ;;
esac
FAKE
cat > gh <<'FAKE'
#!/bin/bash
set -euo pipefail
echo "$*" >> calls
case "$*" in
	"api --paginate --slurp repos/test/osada/releases?per_page=100") cat releases.json; exit ;;
	"api repos/test/osada/tags?per_page=100 --paginate --jq .[] | [.name,.commit.sha] | @tsv")
		for f in tags/*; do
			[ -f "$f" ] || continue
			printf '%s\t%s\n' "${f#tags/}" "$(cat "$f")"
		done
		exit 0 ;;
	"release download build --dir work/prev --pattern Osada.apk --clobber"|\
	"release download 0.5.3 --dir work/prev --pattern Osada.apk --clobber"|\
	"release download build --dir work/prev --pattern Osada-"*" --clobber"|\
	"release download 0.5.3 --dir work/prev --pattern Osada-"*" --clobber")
		cp "assets/$7" "work/prev/$7"; exit ;;
esac
# Фиксируем даже неудачные попытки записи, в том числе POST к git/refs.
echo "$*" >> writes
case "$*" in
	"api --method PATCH repos/test/osada/releases/42 -f tag_name=0.5.3") test -f tags/0.5.3 ;;
	"release create build --verify-tag --latest --title $VER --notes-file out/notes.txt "*)
		test "$(cat tags/build)" = "$GITHUB_SHA"
		if [ -f fail-create ]; then exit 42; fi
		if [ -f move-tag ]; then echo "$GITHUB_SHA" > tags/0.5.1; fi ;;
	"release upload build --clobber "*|"release edit build --latest --title $VER") ;;
	"release delete 0.5.1 --yes --cleanup-tag") ;;
	*) echo "Запрещён запрос: $*" >&2; exit 43 ;;
esac
FAKE
chmod +x gh git apksigner aapt2
test "$(command -v gh)" = "$tmp/gh"

for missing in ANDROID_KEYSTORE_BASE64 ANDROID_KEY_ALIAS ANDROID_KEYSTORE_PASSWORD; do
	if env ANDROID_HOME="$tmp" JAVA_HOME="$tmp" GODOT_BIN=/usr/bin/false RUNNER_TEMP="$tmp" \
		GITHUB_REF=refs/tags/build ANDROID_KEYSTORE_BASE64=fake ANDROID_KEY_ALIAS=fake \
		ANDROID_KEYSTORE_PASSWORD=fake "$missing=" bash tools/android_ci_export.sh > log 2>&1; then
		echo "Экспорт разрешён без $missing" >&2
		exit 1
	fi
	grep -Fq "нет секрета $missing" log
done
echo "Без любого из трёх секретов сборка Android по тегу остановлена до экспорта"

publish() {
	export VER="$1"
	echo "const VERSION := \"$VER\"" > scripts/core/defs.gd
	printf 'const NOTES_VERSION := "%s"\nconst NOTES_BODY := """За стенами замка\n\nВорота починены."""\n' "$VER" > scripts/game_update.gd
	: > calls
	: > writes
	bash tools/publish_release.sh > log 2>&1
}

reject() {
	if publish "$1" || [ -s writes ] || ! grep -Fq "$2" log; then
		echo "Ожидался отказ без записи ($2)" >&2
		cat log calls >&2
		exit 1
	fi
}

build='{"id":42,"tag_name":"build","name":"0.5.3","body":"Собрано из '"$old"'.","created_at":"2026-12-11"}'
archive='{"id":41,"tag_name":"0.5.2","name":"0.5.2","body":"Собрано из '"$other"'.","created_at":"2026-12-10"}'
oldest='{"id":40,"tag_name":"0.5.1","name":"0.5.1","body":"Собрано из '"$other"'.","created_at":"2026-12-09"}'
echo "[$build]" > releases.json
mv dist/osada-Android/Osada.apk android.tmp
reject 0.5.4 "нет полной сборки Android"
mv android.tmp dist/osada-Android/Osada.apk
touch missing-abi
reject 0.5.4 "в одном APK"
rm missing-abi
touch bad-signature
reject 0.5.4 "apksigner"
rm bad-signature
touch ci-key
reject 0.5.4 "временную подпись"
rm ci-key
echo "Нет APK, подписи или архитектуры — ни одного запроса на запись"
reject 0.5.4 "нет тега 0.5.3"
grep -Fq "Отправьте тег 0.5.3 на коммите $old" log
echo "Нет тега прошлой версии — отказ с нужным SHA без POST"
reject 0.5.3 "Defs.VERSION"
echo "$old" > tags/0.5.3
reject 0.5.3 "Defs.VERSION"
echo "Тот же номер на новом коммите требует сменить Defs.VERSION"

echo "$new" > tags/0.5.3
reject 0.5.4 "тег 0.5.3"
echo "$old" > tags/0.5.3
echo "$old" > tags/0.5.4
reject 0.5.4 "тег 0.5.4"
rm tags/0.5.4
echo "Конфликты тегов предыдущего и нового номера остановлены до записи"
echo "$old" > tags/build
reject 0.5.4 "тег build"
rm tags/build
reject 0.5.4 "нет тега build"
echo "$new" > tags/build
echo "Пропавший или перемещённый build остановил публикацию"

echo "[$build,{\"id\":39,\"tag_name\":\"0.5.3\",\"name\":\"0.5.3\"}]" > releases.json
reject 0.5.4 "0.5.3"
echo "[$build,{\"id\":39,\"tag_name\":\"0.5.4\",\"name\":\"0.5.4\"}]" > releases.json
reject 0.5.4 "0.5.4"
echo "Занятый другим релизом номер не освобождается удалением"

rm tags/0.5.3
echo '[]' > releases.json
echo "$old" > tags/build
GITHUB_SHA="$old" publish 0.5.3 || { cat log calls; exit 1; }
test "$(wc -l < writes)" -eq 1
grep -q '^release create build --verify-tag ' writes
cp out/*.zip out/Osada.apk assets/
grep -q '^release create build .*out/Osada.apk ' writes
cmp dist/osada-Android/Osada.apk assets/Osada.apk
echo "Первый выпуск использует только build"
echo "[$build]" > releases.json
GITHUB_SHA="$old" publish 0.5.3 || { cat log calls; exit 1; }
test "$(wc -l < writes)" -eq 2
grep -q '^release upload build --clobber ' writes
grep -q '^release edit build --latest --title 0.5.3$' writes
if grep -E 'download.*zip|--notes|patch' calls; then exit 1; fi
printf x >> dist/osada-Android/Osada.apk
GITHUB_SHA="$old" reject 0.5.3 "но APK изменился"
cp assets/Osada.apk dist/osada-Android/Osada.apk
echo "Повтор SHA и номера обновляет файлы без переноса и замены описания"

echo "$new" > tags/build
echo "$old" > tags/0.5.3
echo "$other" > tags/0.5.2
build_desktop=$build
build=$(echo "$build" | jq -c '.assets = [{"name":"Osada.apk"}]')
echo "[[$build],[$archive,$oldest]]" > releases.json
echo "$new" > tags/0.5.1
reject 0.5.4 "тег 0.5.1"
echo "Конфликт тега для очистки найден до переноса"
rm tags/0.5.1
reject 0.5.4 "нет тега 0.5.1"
echo "Пропавший тег старого релиза остановил очистку и перенос"
echo "$other" > tags/0.5.1
printf x >> dist/osada-Android/Osada.apk
mv assets/Osada.apk android.tmp
reject 0.5.4 "не загружен предыдущий APK"
mv android.tmp assets/Osada.apk
echo "Если прежний APK есть в релизе, пропускать сверку при сетевом сбое нельзя"
touch same-code
reject 0.5.4 "versionCode"
rm same-code
touch changed-key
reject 0.5.4 "сертификат"
rm changed-key
echo "Другой сертификат или прежний versionCode прерывает выпуск"
printf x >> dist/osada-Windows/Osada.exe
printf x >> Osada.app/Contents/game
COPYFILE_DISABLE=1 tar -cf dist/osada-macOS/Osada-app.tar Osada.app
unset GITHUB_EVENT_BEFORE
publish 0.5.4 || { cat log calls; exit 1; }
test "$(wc -l < writes)" -eq 3
sed -n '1p' writes | grep -Fxq 'api --method PATCH repos/test/osada/releases/42 -f tag_name=0.5.3'
sed -n '2p' writes | grep -q '^release create build .*out/Osada-windows.patch out/Osada-macos.patch$'
sed -n '3p' writes | grep -Fxq 'release delete 0.5.1 --yes --cleanup-tag'
grep -Fxq "Собрано из $new." out/notes.txt
grep -Fxq 'Ворота починены.' out/notes.txt
grep -Fxq 'За стенами замка' out/notes.txt
! grep -q 'Игроку:' out/notes.txt
test -s out/Osada-windows.patch
test -s out/Osada-macos.patch
test -s out/Osada-android.patch
grep -q '^release create build .*out/Osada-android.patch ' writes
echo "Без before перенесён только tag_name, три патча приложены, остались три релиза"

# Если после переноса создание build не завершилось, при ручном повторе
# нужны патчи и строки для игрока от уже перенесённой версии.
echo "[${build/build/0.5.3},$archive,$oldest]" > releases.json
publish 0.5.4 || { cat log calls; exit 1; }
test "$(wc -l < writes)" -eq 2
grep -q '^release download 0.5.3 ' calls
grep -q '^release create build .*out/Osada-windows.patch out/Osada-macos.patch$' writes
grep -Fxq 'Ворота починены.' out/notes.txt
grep -Fxq 'За стенами замка' out/notes.txt
! grep -q 'Игроку:' out/notes.txt
echo "Повтор после переноса сохраняет патчи и строки игрока без второго PATCH"

echo "[$build_desktop,$archive,$oldest]" > releases.json
rm assets/*.zip assets/Osada.apk
GITHUB_EVENT_BEFORE="$other" publish 0.5.4 || { cat log calls; exit 1; }
if grep -E 'patch|--target|target_commitish|git/refs' writes; then exit 1; fi
echo "После неудачной сборки SHA взят из описания, без архивов опубликован полный комплект"
touch move-tag
if publish 0.5.4; then exit 1; fi
grep -q '^release create build ' writes
grep -Fq 'тег 0.5.1' log
if grep -q '^release delete ' writes; then exit 1; fi
echo "Перемещение тега во время загрузки остановило очистку"
rm move-tag
echo "$other" > tags/0.5.1
touch fail-create
if publish 0.5.4; then exit 1; fi
grep -q '^release create build ' writes
if grep -q '^release delete ' writes; then exit 1; fi
echo "Сбой создания build не запускает очистку"
echo "ПРОВЕРКА ПУБЛИКАЦИИ OK"
