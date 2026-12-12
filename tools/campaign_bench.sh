#!/bin/zsh
# Е. Один вызов — одна непрерывная партия. Коды 0 — измерено (включая
# поражение), 1 — ошибка, 2 — лимит времени. Общая очередь как у balance.sh.
cd "${0:A:h:h}" || exit 1
usage() {
	cat <<'HELP'
tools/campaign_bench.sh [--seed 7] [--heroes 1|2] [--strategy fort|artillery]
                        [--until 7] [--timeout 1200] [--join 1] [--passive-from N]
До утра 5-го дня развитие общее. fort — укрепления и ветераны,
artillery — артиллерия и новобранцы. Покупки только при наличии ресурсов.
Сначала строим шахту. Кузницу и улучшение лучников откладываем до выбора обоих путей.
Для сравнения 5–7 с одной экономикой повторить на том же зерне с каждой
стратегией, сперва соло, затем с --heroes 2 --join 5 (второй приходит утром).
Для всей партии --until 20, вдвоём с первого дня добавить --heroes 2.
--passive-from 5 оставляет героев без команд в бою с пятой ночи.
--timeout в секундах после очереди, вместе с первым импортом. Журнал OSADA_LOG.
HELP
}
seed=7 heroes=1 strategy=fort until_night=7 limit=1200 join_day=1 passive=0
while (( $# )); do
	case "$1" in
		-h|--help) usage; exit 0 ;;
		--seed) seed=$2 ;;
		--heroes) heroes=$2 ;;
		--strategy) strategy=$2 ;;
		--until) until_night=$2 ;;
		--timeout) limit=$2 ;;
		--join) join_day=$2 ;;
		--passive-from) passive=$2 ;;
		*) usage >&2; exit 1 ;;
	esac
	(( $# >= 2 )) || { usage >&2; exit 1; }
	shift 2
done
if [[ $seed != <-> && $seed != -<-> || $heroes != [12] ||
	$strategy != (fort|artillery) || $until_night != <1-20> || $limit != <1-> ||
	$join_day != <1-20> || $passive != <0-20> ]] ||
	(( join_day > until_night || heroes == 1 && join_day != 1 || passive > until_night )); then
	usage >&2
	exit 1
fi

GODOT_LOCK_PRIO=2
source tools/godot_lock.zsh || exit 1
pid=""
stop_campaign() {
	if [[ -n "$pid" ]]; then
		kill "$pid" 2>/dev/null
		sleep 1
		kill -KILL "$pid" 2>/dev/null
		wait "$pid" 2>/dev/null
		pid=""
	fi
}
trap 'stop_campaign; godot_lock_release' EXIT
trap 'exit 130' INT TERM HUP
godot_lock_acquire || exit 1
mkdir -p .godot || exit 1
log=${OSADA_LOG:-.godot/campaign_bench.log}
deadline=$((SECONDS + limit))

# Выдаём только дописанные целые строки, в том числе перед прерыванием.
progress() {
	local -i end=$(wc -l < "$log")
	if (( end > seen )); then
		sed -n "$((seen + 1)),${end}p" "$log"
		seen=$end
	fi
}
run_limited() {
	local out=$1 seen=0 code=0
	shift
	: > "$out" || return 1
	godot --headless --path . "$@" > "$out" 2>&1 &
	pid=$!
	while kill -0 "$pid" 2>/dev/null; do
		if [[ $out == "$log" ]]; then
			progress
			if grep -qE 'SCRIPT ERROR|Parse Error|^ERROR:' "$out"; then
				stop_campaign
				progress
				return 1
			fi
		fi
		if (( SECONDS >= deadline )); then
			stop_campaign
			[[ $out == "$log" ]] && progress
			echo "ПРЕДЕЛ ВРЕМЕНИ $limit с, замер не завершён" | tee -a "$out" >&2
			return 2
		fi
		sleep 1
	done
	wait "$pid" || code=1
	pid=""
	[[ $out == "$log" ]] && progress
	if grep -qE 'SCRIPT ERROR|Parse Error|^ERROR:' "$out"; then
		[[ $out != "$log" ]] && grep -A2 -E 'SCRIPT ERROR|Parse Error|^ERROR:' "$out" | head -20 >&2
		return 1
	fi
	return $code
}

cache=.godot/global_script_class_cache.cfg
if [[ ! -s $cache || ! -s tools/campaign_bench.gd.uid ]] ||
	[[ -n $(find scripts/core -name '*.gd' -newer "$cache" -print -quit) ]]; then
	echo "Импорт Godot"
	run_limited .godot/campaign_import.log --import || exit $?
fi
run_limited "$log" -s tools/campaign_bench.gd -- "$seed" "$heroes" "$strategy" "$until_night" "$join_day" "$passive" || exit $?
grep -q '^ИТОГ ' "$log"
