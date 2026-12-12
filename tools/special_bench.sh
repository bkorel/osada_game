#!/bin/zsh
# tools/special_bench.sh [зерно ...] — по умолчанию 7, 11, 23. Быстро: tools/special_bench.sh 7.
# OSADA_JOBS=1 — последовательно. Пределы в секундах отсчитываются после очереди.
cd "$(dirname "$0")/.." || exit 1
GODOT_LOCK_PRIO=2
source tools/godot_lock.zsh || exit 1
typeset -a pids logs
stop_bench() {
	if (( ${#pids} )); then
		kill "${pids[@]}" 2>/dev/null
		sleep 1
		kill -KILL "${pids[@]}" 2>/dev/null
		for pid in "${pids[@]}"; do wait "$pid" 2>/dev/null; done
		pids=()
	fi
}
trap 'stop_bench; godot_lock_release' EXIT
trap 'exit 130' INT TERM HUP

wait_bench() {
	local deadline=$((SECONDS + $1))
	local code=0
	while (( ${#pids} )); do
		if ! kill -0 "$pids[1]" 2>/dev/null; then
			wait "$pids[1]" || code=1
			shift pids
		elif (( SECONDS >= deadline )); then
			echo "ПРОГОН ЗАВИС за $1 с" >&2
			stop_bench
			return 2
		else
			sleep 1
		fi
	done
	return $code
}

jobs=${OSADA_JOBS:-$(sysctl -n hw.perflevel0.physicalcpu 2>/dev/null || echo 1)}
[[ "$jobs" == <1-> ]] || { echo "OSADA_JOBS должен быть положительным целым" >&2; exit 1; }
(( jobs > 8 )) && jobs=8
for arg in "$@"; do
	[[ "$arg" == <-> || "$arg" == -<-> || "$arg" == +<-> ]] || {
		echo "Ожидается tools/special_bench.sh [зерно ...], получено $arg" >&2
		exit 1
	}
done
seeds=$#
(( seeds == 0 )) && seeds=3
(( jobs > seeds * 4 )) && jobs=$((seeds * 4))
godot_lock_acquire || exit 1
if [[ ! -f .godot/global_script_class_cache.cfg || ! -f tools/special_bench.gd.uid ]]; then
	godot --headless --path . --import >/dev/null &
	pids=($!)
	wait_bench 300 || exit $?
fi

# Как в check.sh: все части одного замера занимают одно место в очереди.
LOG=${OSADA_LOG:-.godot/special_bench.log}
start=$SECONDS
for (( i=0; i<jobs; i++ )); do
	log=".godot/special_bench-$i.log"
	logs+=("$log")
	OSADA_BENCH_PART=$i OSADA_BENCH_PARTS=$jobs godot --headless --path . -s tools/special_bench.gd -- "$@" > "$log" 2>&1 &
	pids+=($!)
done
wait_bench 1200
code=$?
grep -h -v -E 'Godot Engine|godotengine.org|^[[:space:]]*$|^Замер часть ' "${logs[@]}" > "$LOG"
filtered=$?
cat "$LOG" || exit 1
(( code == 0 )) || exit $code
(( filtered == 0 )) || exit 1
for log in "${logs[@]}"; do
	if grep -qE 'SCRIPT ERROR|Parse Error|^ERROR:' "$log" || ! grep -q '^Замер часть .* готова' "$log"; then
		exit 1
	fi
done
count=$(grep -cE '^-?[0-9]+ ' "$LOG")
(( count == seeds * 16 )) || { echo "Неполный замер, боёв $count вместо $((seeds * 16))" >&2; exit 1; }
echo "Замер готов, боёв $count за $((SECONDS - start)) с." | tee -a "$LOG"
