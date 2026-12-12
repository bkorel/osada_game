#!/bin/zsh
# Б2. tools/siege_load.sh [host] [100 200 300 500 1000]
# Обычно сначала пишем снимки без окна, затем проигрываем их с графикой.
# host — только локальные часы и объём снимков. Вывод можно перенаправить в файл.
cd "$(dirname "$0")/.." || exit 1
mode=all
if [[ ${1:-} == host ]]; then
	mode=host
	shift
fi
(( $# )) || set -- 100 200 300 500 1000
for n in "$@"; do
	case "$n" in
		100|200|300|500|1000) ;;
		*) echo "Допустимы 100, 200, 300, 500, 1000"; exit 1 ;;
	esac
done
GODOT_LOCK_PRIO=2
source tools/godot_lock.zsh
tmp=$(mktemp -d ./.siege-load.XXXXXXXX) || exit 1
pid=""
cleanup() {
	if [[ -n "$pid" ]]; then
		kill -KILL "$pid" 2>/dev/null
		wait "$pid" 2>/dev/null
	fi
	rm -rf "$tmp"
	godot_lock_release
}
trap cleanup EXIT
trap 'exit 130' INT TERM HUP
godot_lock_acquire

# Предел и для первого импорта. Не отдаём очередь, пока процесс ещё жив.
run_stage() {
	local stage=$1 limit=$2 log="$tmp/$1.log" code=0
	shift 2
	echo "Этап $stage, предел $limit с"
	godot --path . "$@" > "$log" 2>&1 &
	pid=$!
	for ((i=0; i<limit; i++)); do
		kill -0 "$pid" 2>/dev/null || break
		if grep -qE 'SCRIPT ERROR|Parse Error|Failed to load script' "$log"; then
			code=1
			break
		fi
		sleep 1
	done
	if kill -0 "$pid" 2>/dev/null; then
		(( code )) || { echo "ПРЕДЕЛ $stage"; code=2; }
		kill -KILL "$pid" 2>/dev/null
	fi
	wait "$pid" 2>/dev/null
	local result=$?
	pid=""
	if [[ "$stage" != import ]]; then
		cat "$log"
	elif (( result || code )) || grep -q 'ERROR:' "$log"; then
		tail -20 "$log"
	fi
	(( code )) && return "$code"
	if (( result )) || grep -qE 'ERROR:|Parse Error|Failed to load script' "$log"; then
		return 1
	fi
	[[ "$stage" == import ]] || grep -qx "LOAD $stage ok" "$log"
}

cache=.godot/global_script_class_cache.cfg
if [[ ! -f $cache || ! -f tools/siege_load.gd.uid ]] || [[ -n $(find scripts -name '*.gd' -newer "$cache" -print -quit) ]]; then
	run_stage import 180 --headless --import || exit $?
fi
echo "Б2 $(git rev-parse --short HEAD) режим=$mode враги=$*"
run_stage host 180 --headless -s tools/siege_load.gd -- host "$tmp" "$@" || exit $?
if [[ "$mode" == all ]]; then
	run_stage view 180 --windowed --resolution 1280x720 --disable-vsync --audio-driver Dummy \
		-s tools/siege_load.gd -- view "$tmp" "$@" || exit $?
fi
echo "LOAD ok"
