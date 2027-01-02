#!/bin/bash
# Публикация выкладки на GitHub. Локально не запускается: нужны тег и токен.
# Номер — Defs.VERSION, он становится именем релиза. Тег build остаётся
# на этом коммите, предыдущий релиз остаётся под своим именем. Релизов три.
set -euo pipefail
cd "$(dirname "$0")/.."

: "${GH_TOKEN:?нужен GH_TOKEN}"
: "${GH_REPO:?нужен GH_REPO}"
: "${GITHUB_SHA:?нужен GITHUB_SHA}"
# В workflow_dispatch нет before. План берёт SHA из заметок прошлой выкладки.
: "${GITHUB_EVENT_BEFORE:=0000000000000000000000000000000000000000}"

test -s dist/osada-Windows/Osada-Setup.exe
test -s dist/osada-Windows/Osada.exe
test -s dist/osada-macOS/Osada-macOS.dmg
test -s dist/osada-macOS/Osada-app.tar

if [ ! -s dist/osada-Android/Osada.apk ]; then
	echo "нет полной сборки Android" >&2
	exit 1
fi

VER=$(python3 tools/release_plan.py version scripts/core/defs.gd)
echo "версия $VER"

rm -rf out work
mkdir -p out work/mac
cp dist/osada-Android/Osada.apk out/Osada.apk
python3 tools/check_android_apk.py "$VER" out/Osada.apk

gh api --paginate --slurp "repos/${GH_REPO}/releases?per_page=100" > out/releases_api.json
python3 tools/release_plan.py from-api out/releases_api.json > out/releases.json

python3 tools/release_plan.py plan \
	--version "$VER" \
	--sha "$GITHUB_SHA" \
	--before "$GITHUB_EVENT_BEFORE" \
	--releases out/releases.json \
	> out/plan.json
python3 tools/release_plan.py field out/plan.json summary

python3 tools/make_patch.py zip --from dist/osada-Windows --out out/Osada-windows.zip --only Osada.exe
COPYFILE_DISABLE=1 tar -xf dist/osada-macOS/Osada-app.tar -C work/mac
test -d work/mac/Osada.app/Contents
python3 tools/make_patch.py zip --from work/mac/Osada.app --out out/Osada-macos.zip --contents
cp dist/osada-Windows/Osada-Setup.exe out/Osada-Setup.exe
cp dist/osada-macOS/Osada-macOS.dmg out/Osada-macOS.dmg

# Тот же текст, что виден в меню игры, с маркером коммита для повторных сборок.
python3 tools/release_plan.py edition "$GITHUB_SHA" "$VER" scripts/game_update.gd > out/notes.txt

try_patch() {
	local old="$1" new="$2" out="$3"
	local rc=0
	set +e
	if [ "$new" = out/Osada.apk ]; then
		python3 tools/make_patch.py apk "$old" "$new" "$out"
	else
		python3 tools/make_patch.py diff --old-zip "$old" --new-zip "$new" --out "$out"
	fi
	rc=$?
	set -e
	if [ "$rc" -eq 0 ]; then
		return 0
	fi
	if [ "$rc" -eq 3 ]; then
		rm -f "$out"
		return 0
	fi
	return "$rc"
}

# Архивы прежней выкладки ещё доступны по build до переноса релиза.
PATCH_FROM=$(python3 tools/release_plan.py field out/plan.json patch_from)
mkdir -p work/prev
if [ -n "$PATCH_FROM" ]; then
	gh release download "$PATCH_FROM" --dir work/prev --pattern 'Osada-windows.zip' --clobber || true
	gh release download "$PATCH_FROM" --dir work/prev --pattern 'Osada-macos.zip' --clobber || true
	# На первом выпуске Android прежнего APK нет. Если же он есть, сбой
	# загрузки не должен позволить пропустить сверку ключа и versionCode.
	has_apk=$(jq -r --arg tag "$PATCH_FROM" 'any(flatten[] | select(.tag_name == $tag) | .assets[]?; .name == "Osada.apk")' out/releases_api.json)
	if [ "$has_apk" = true ]; then
		gh release download "$PATCH_FROM" --dir work/prev --pattern Osada.apk --clobber || {
			echo "не загружен предыдущий APK для проверки обновления" >&2
			exit 1
		}
		python3 tools/check_android_apk.py "$VER" out/Osada.apk work/prev/Osada.apk
		try_patch work/prev/Osada.apk out/Osada.apk out/Osada-android.patch
	fi
	try_patch work/prev/Osada-windows.zip out/Osada-windows.zip out/Osada-windows.patch
	try_patch work/prev/Osada-macos.zip out/Osada-macos.zip out/Osada-macos.patch
fi

# В /tags у аннотированного тега тоже указан коммит, а не SHA самого объекта тега.
check_tags() {
	gh api "repos/${GH_REPO}/tags?per_page=100" --paginate --jq '.[] | [.name,.commit.sha] | @tsv' > out/tags.tsv
	python3 tools/release_plan.py check-tags out/plan.json out/releases.json out/tags.tsv "$VER" "$GITHUB_SHA"
}

mode=$(python3 tools/release_plan.py field out/plan.json mode)
if [ "$mode" = "replace" ]; then
	# Под тем же номером нельзя подменить базу патча у тех, кто уже обновился.
	gh release download build --dir work/prev --pattern Osada.apk --clobber
	cmp -s work/prev/Osada.apk out/Osada.apk || {
		echo "тот же номер выпуска, но APK изменился. Повысьте Defs.VERSION" >&2
		exit 1
	}
fi
drop=$(python3 tools/release_plan.py field out/plan.json drop)
demote_line=$(python3 tools/release_plan.py field out/plan.json demote)
check_tags
if [ -n "$demote_line" ]; then
	IFS=$'\t' read -r id to name <<< "$demote_line"
	# После смены workflow указание старого target_commitish требует прав,
	# которых нет у GITHUB_TOKEN. Для готового тега достаточно сменить tag_name.
	echo "прошлый релиз «${name}» уходит на тег $to"
	gh api --method PATCH "repos/${GH_REPO}/releases/$id" -f tag_name="$to" >/dev/null
fi

files=(
	out/Osada.apk
	out/Osada-Setup.exe
	out/Osada-macOS.dmg
	out/Osada-windows.zip
	out/Osada-macos.zip
)
if [ -f out/Osada-android.patch ]; then
	files+=(out/Osada-android.patch)
fi
if [ -f out/Osada-windows.patch ]; then
	files+=(out/Osada-windows.patch)
fi
if [ -f out/Osada-macos.patch ]; then
	files+=(out/Osada-macos.patch)
fi

if [ "$mode" = "replace" ]; then
	gh release upload build --clobber "${files[@]}"
	gh release edit build --latest --title "$VER"
elif [ "$mode" = "create" ]; then
	gh release create build --verify-tag --latest --title "$VER" --notes-file out/notes.txt "${files[@]}"
else
	echo "неизвестный режим $mode" >&2
	exit 1
fi

# Загрузка занимает минуты. Не удаляем теги, если за это время они переместились.
if [ -n "$drop" ]; then
	check_tags
fi
while IFS= read -r tag; do
	[ -z "$tag" ] && continue
	if [ "$tag" = "build" ]; then
		echo "отказ: план удаляет тег build" >&2
		exit 1
	fi
	echo "удаляю старый релиз $tag"
	gh release delete "$tag" --yes --cleanup-tag
done <<< "$drop"

echo "релиз build называется $VER"
