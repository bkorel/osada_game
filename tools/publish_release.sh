#!/bin/bash
# Публикация выкладки на GitHub. Локально не запускается: нужны тег и токен.
# Номер — Defs.VERSION, он становится именем релиза. Тег build остаётся
# на этом коммите, предыдущий релиз остаётся под своим именем. Релизов три.
set -euo pipefail
cd "$(dirname "$0")/.."

: "${GH_TOKEN:?нужен GH_TOKEN}"
: "${GH_REPO:?нужен GH_REPO}"
: "${GITHUB_SHA:?нужен GITHUB_SHA}"
: "${GITHUB_EVENT_BEFORE:?нужен GITHUB_EVENT_BEFORE}"

test -f dist/osada-Windows/Osada-Setup.exe
test -f dist/osada-Windows/Osada.exe
test -f dist/osada-macOS/Osada-macOS.dmg
test -f dist/osada-macOS/Osada-app.tar

VER=$(python3 tools/release_plan.py version scripts/core/defs.gd)
echo "версия $VER"

rm -rf out work
mkdir -p out work/mac

python3 tools/make_patch.py zip --from dist/osada-Windows --out out/Osada-windows.zip --only Osada.exe
COPYFILE_DISABLE=1 tar -xf dist/osada-macOS/Osada-app.tar -C work/mac
test -d work/mac/Osada.app/Contents
python3 tools/make_patch.py zip --from work/mac/Osada.app --out out/Osada-macos.zip --contents
cp dist/osada-Windows/Osada-Setup.exe out/Osada-Setup.exe
cp dist/osada-macOS/Osada-macOS.dmg out/Osada-macOS.dmg

gh api --paginate --slurp "repos/${GH_REPO}/releases?per_page=100" > out/releases_api.json
python3 tools/release_plan.py from-api out/releases_api.json > out/releases.json

python3 tools/release_plan.py plan \
	--version "$VER" \
	--sha "$GITHUB_SHA" \
	--before "$GITHUB_EVENT_BEFORE" \
	--releases out/releases.json \
	> out/plan.json
python3 tools/release_plan.py field out/plan.json summary

# Описание: маркер коммита и строки «Игроку:» из коммитов после прошлой сборки.
# Повтор того же коммита описание не переписывает — его уже записали в первый раз.
: > out/players.txt
demote_line=$(python3 tools/release_plan.py field out/plan.json demote || true)
if [ -n "$demote_line" ]; then
	rest=${demote_line#*	}
	rest=${rest#*	}
	prev=${rest%%	*}
	if git cat-file -e "${prev}^{commit}" 2>/dev/null; then
		git log --reverse --format=%B "${prev}..${GITHUB_SHA}" > out/commit-log.txt || true
		python3 tools/release_plan.py player-lines out/commit-log.txt > out/players.txt
	fi
fi
python3 tools/release_plan.py notes "$GITHUB_SHA" out/players.txt > out/notes.txt

try_patch() {
	local old="$1" new="$2" out="$3"
	local rc=0
	set +e
	python3 tools/make_patch.py diff --old-zip "$old" --new-zip "$new" --out "$out"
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

# Патч от предыдущей выкладки снимаем до переименования тегов.
PATCH_FROM=$(python3 tools/release_plan.py field out/plan.json patch_from)
mkdir -p prev
if [ -n "$PATCH_FROM" ]; then
	gh release download "$PATCH_FROM" --dir prev --pattern 'Osada-windows.zip' --clobber || true
	gh release download "$PATCH_FROM" --dir prev --pattern 'Osada-macos.zip' --clobber || true
	try_patch prev/Osada-windows.zip out/Osada-windows.zip out/Osada-windows.patch
	try_patch prev/Osada-macos.zip out/Osada-macos.zip out/Osada-macos.patch
fi

# Сначала освобождаем имя, потом уводим старый релиз с тега build.
while IFS= read -r tag; do
	[ -z "$tag" ] && continue
	if [ "$tag" = "build" ]; then
		echo "отказ: план удаляет тег build" >&2
		exit 1
	fi
	echo "освобождаю тег $tag"
	gh release delete "$tag" --yes --cleanup-tag
done < <(python3 tools/release_plan.py field out/plan.json free)

demote_line=$(python3 tools/release_plan.py field out/plan.json demote)
if [ -n "$demote_line" ]; then
	id=${demote_line%%	*}
	rest=${demote_line#*	}
	to=${rest%%	*}
	rest=${rest#*	}
	sha=${rest%%	*}
	name=${rest#*	}
	enc=$(python3 -c 'import urllib.parse,sys; print(urllib.parse.quote(sys.argv[1], safe=""))' "$to")
	# Тег с именем версии указывает на коммит той сборки. Релиз переезжает на него
	# и отпускает build: ссылка releases/tags/build достанется новой выкладке.
	if gh api "repos/${GH_REPO}/git/ref/tags/${enc}" --jq .object.sha >/dev/null 2>&1; then
		gh api --method PATCH "repos/${GH_REPO}/git/refs/tags/${enc}" -f sha="$sha" -F force=true >/dev/null
	else
		gh api --method POST "repos/${GH_REPO}/git/refs" -f ref="refs/tags/${to}" -f sha="$sha" >/dev/null
	fi
	gh api --method PATCH "repos/${GH_REPO}/releases/${id}" \
		-f tag_name="$to" \
		-f target_commitish="$sha" \
		-f name="$name" \
		-F draft=false \
		-F prerelease=false >/dev/null
fi

# Смена tag_name иногда уносит ref build за старым релизом. Возвращаем его на этот коммит.
cur=$(gh api "repos/${GH_REPO}/git/ref/tags/build" --jq .object.sha 2>/dev/null || true)
if [ -z "$cur" ]; then
	gh api --method POST "repos/${GH_REPO}/git/refs" -f ref="refs/tags/build" -f sha="$GITHUB_SHA" >/dev/null
elif [ "$cur" != "$GITHUB_SHA" ]; then
	gh api --method PATCH "repos/${GH_REPO}/git/refs/tags/build" -f sha="$GITHUB_SHA" -F force=true >/dev/null
fi

files=(
	out/Osada-Setup.exe
	out/Osada-macOS.dmg
	out/Osada-windows.zip
	out/Osada-macos.zip
)
if [ -f out/Osada-windows.patch ]; then
	files+=(out/Osada-windows.patch)
fi
if [ -f out/Osada-macos.patch ]; then
	files+=(out/Osada-macos.patch)
fi

mode=$(python3 tools/release_plan.py field out/plan.json mode)
if [ "$mode" = "replace" ]; then
	gh release upload build --clobber "${files[@]}"
	gh release edit build --target "$GITHUB_SHA" --latest --title "$VER"
elif [ "$mode" = "create" ]; then
	gh release create build --target "$GITHUB_SHA" --latest --title "$VER" --notes-file out/notes.txt "${files[@]}"
else
	echo "неизвестный режим $mode" >&2
	exit 1
fi

while IFS= read -r tag; do
	[ -z "$tag" ] && continue
	if [ "$tag" = "build" ]; then
		echo "отказ: план удаляет тег build" >&2
		exit 1
	fi
	echo "удаляю старый релиз $tag"
	gh release delete "$tag" --yes --cleanup-tag
done < <(python3 tools/release_plan.py field out/plan.json drop)

echo "релиз build называется $VER"
