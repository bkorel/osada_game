#!/bin/zsh
# Проверка правил игры без графики. Полный прогон ещё поднимает игру на пару кадров:
# sim_test главную сцену не грузит, и ошибка разбора иначе проходит как «SIM ok».
#   tools/check.sh                     — все проверки, предел 900 с
#   tools/check.sh 120                 — все проверки, свой предел
#   tools/check.sh 120 hut_wide        — только _hut_wide
#   tools/check.sh hut_wide knife_buy  — предел 900, несколько имён
# Первое слово из цифр — предел в секундах, дальше имена. Если первое слово
# не число, предел 900, а все аргументы — имена. Имя — функция без
# подчёркивания впереди. В Godot имена уходят через OSADA_CHECKS.
# Двадцать ночей в проверке залипания длиннее 150 с, прежних 180 не хватает.
# Код возврата: 0 — «SIM ok», 1 — проверка не прошла или в журнале есть ошибки скриптов, 2 — зависла.
# Предел по времени обязателен: если скрипт не компилируется, Godot без окна не падает, а молча висит.
# Очередь одна на все копии: второй прогон ждёт. Иначе часы долгого тика врут.
# Сам полный прогон режет проверки правил на несколько процессов: по числу
# ядер производительности, не больше 8. Своё число — OSADA_JOBS=1, тогда как раньше,
# одним процессом. Часы wood_slow и army_slow идут одним процессом после остальных.
# Кадр и именная проверка проходят вперёд полного прогона, который ещё только ждёт.
# «SIM ok» / «SIM FAIL» в журнале — итог. Если процесс после этого не вышел, это зависание
# на quit(), его убиваем и код берём из строки, а не из сигнала.
cd "$(dirname "$0")/.."
LIMIT=900
if [[ $# -gt 0 && "$1" == <0-> ]]; then
	LIMIT=$1
	shift
fi
# Без имён переменную гасим: иначе чужое окружение сузит полный прогон.
# Части полного прогона задаёт сам скрипт, чужое окружение сюда не протекает.
if [[ $# -gt 0 ]]; then
	export OSADA_CHECKS="${(j: :)@}"
else
	unset OSADA_CHECKS
fi
unset OSADA_PART OSADA_SHARD
GODOT_LOCK_PRIO=2
if [[ -n "${OSADA_CHECKS:-}" ]]; then
	GODOT_LOCK_PRIO=1
fi
source tools/godot_lock.zsh
godot_lock_acquire
trap 'godot_lock_release' EXIT INT TERM
# Свежая копия или новый скрипт: без импорта Godot не знает классов проекта.
# Кэш, собранный до нового class_name, игру уже не пускает: main.gd не видит поле.
CACHE=.godot/global_script_class_cache.cfg
need_import=0
if [[ ! -f $CACHE ]]; then
	need_import=1
elif [[ -n $(find scripts -name '*.gd' -newer $CACHE -print -quit) ]]; then
	need_import=1
fi
# Журнал лежит внутри копии, чтобы параллельные прогоны из разных копий не затирали друг друга.
LOG=${OSADA_LOG:-.godot/check.log}
# Полный прогон поднимает игру. sim_test главную сцену не грузит, и ошибка разбора
# main.gd иначе заканчивается строкой «SIM ok».
if [[ -z "${OSADA_CHECKS:-}" ]]; then
	need_import=1
fi
if [[ $need_import -eq 1 ]]; then
	godot --headless --path . --import > "$LOG" 2>&1
	if grep -q -E 'SCRIPT ERROR|Parse Error|Failed to load script' "$LOG"; then
		echo "ИГРА НЕ СОБРАЛАСЬ:"
		grep -E -A 2 'SCRIPT ERROR|Parse Error|Failed to load script' "$LOG" | head -20
		exit 1
	fi
fi
if [[ -z "${OSADA_CHECKS:-}" ]]; then
	echo "запускаю игру"
	: > "$LOG"
	godot --headless --path . --quit-after 2 > "$LOG" 2>&1 &
	BPID=$!
	for i in $(seq 1 45); do
		if ! kill -0 $BPID 2>/dev/null; then
			break
		fi
		if grep -q -E 'SCRIPT ERROR|Parse Error|Failed to load script' "$LOG" 2>/dev/null; then
			sleep 1
			kill $BPID 2>/dev/null
			break
		fi
		sleep 1
	done
	if kill -0 $BPID 2>/dev/null; then
		kill $BPID 2>/dev/null
		sleep 1
		kill -0 $BPID 2>/dev/null && kill -9 $BPID 2>/dev/null
		wait $BPID 2>/dev/null
		echo "ЗАПУСК ИГРЫ ЗАВИС. Чаще всего это ошибка компиляции скрипта:"
		grep -E 'ERROR|Parse Error|Cannot infer' "$LOG" | head -20
		exit 2
	fi
	wait $BPID 2>/dev/null
	if grep -q -E 'SCRIPT ERROR|Parse Error|Failed to load script' "$LOG"; then
		echo "ИГРА НЕ ЗАПУСТИЛАСЬ:"
		grep -E -A 2 'SCRIPT ERROR|Parse Error|Failed to load script' "$LOG" | head -20
		exit 1
	fi
	echo "игра запустилась"
fi
# 0 — процесс кончился или после строки SIM завис на quit(). 2 — вышел предел.
wait_sim() {
	local pid=$1
	local log=$2
	local deadline=$3
	local seen=0
	while kill -0 $pid 2>/dev/null; do
		if grep -q -E '^SIM (ok|FAIL)$' "$log" 2>/dev/null; then
			seen=$((seen + 1))
			if (( seen >= 5 )); then
				kill $pid 2>/dev/null
				sleep 1
				kill -0 $pid 2>/dev/null && kill -9 $pid 2>/dev/null
				wait $pid 2>/dev/null
				return 0
			fi
		fi
		if (( SECONDS >= deadline )); then
			kill $pid 2>/dev/null
			sleep 1
			kill -0 $pid 2>/dev/null && kill -9 $pid 2>/dev/null
			wait $pid 2>/dev/null
			return 2
		fi
		sleep 1
	done
	wait $pid 2>/dev/null
	return 0
}

finish_log() {
	local log=$1
	if grep -q -E '^SIM ok$' "$log"; then
		CODE=0
	elif grep -q -E '^SIM FAIL$' "$log"; then
		CODE=1
	fi
	grep -v -E 'RID alloc|Leaked|leaked|PagedAlloc|^\s*$|resources still|ObjectDB|at: (cleanup|clear|~)' "$log" | tail -${OSADA_LINES:-25}
	if grep -q -E 'SCRIPT ERROR|Parse Error' "$log"; then
		echo "В ЖУРНАЛЕ ЕСТЬ ОШИБКИ СКРИПТОВ:"
		grep -E -A 2 'SCRIPT ERROR|Parse Error' "$log" | head -20
		exit 1
	fi
	exit ${CODE:-1}
}

# Ядра производительности. На машине без такого счётчика — все ядра. Потолок 8.
rule_jobs() {
	local jobs=${OSADA_JOBS:-}
	if [[ -z $jobs ]]; then
		jobs=$(sysctl -n hw.perflevel0.physicalcpu 2>/dev/null || true)
		if [[ -z $jobs ]]; then
			jobs=$(sysctl -n hw.ncpu 2>/dev/null || nproc 2>/dev/null || echo 1)
		fi
	fi
	if [[ $jobs != <-> ]]; then
		echo "OSADA_JOBS должен быть целым числом" >&2
		exit 1
	fi
	if (( jobs > 8 )); then
		jobs=8
	fi
	if (( jobs < 1 )); then
		jobs=1
	fi
	echo $jobs
}

typeset -a PIDS LOGS NAMES
launch_part() {
	local name=$1
	local part=$2
	local shard=$3
	local log=".godot/check-${name}.log"
	: > "$log"
	echo "стартую $name"
	if [[ -n $shard ]]; then
		OSADA_PART=$part OSADA_SHARD=$shard godot --headless --path . -s tools/sim_test.gd > "$log" 2>&1 &
	else
		OSADA_PART=$part godot --headless --path . -s tools/sim_test.gd > "$log" 2>&1 &
	fi
	PIDS+=($!)
	LOGS+=("$log")
	NAMES+=("$name")
}

# Ждёт уже запущенные части. HUNG=1, если кто-то упёрся в предел.
wait_group() {
	local deadline=$1
	typeset -A grace
	typeset -A done
	while true; do
		local pending=0
		local i=1
		while (( i <= ${#PIDS} )); do
			local pid=${PIDS[$i]}
			local log=${LOGS[$i]}
			local name=${NAMES[$i]}
			if [[ -n ${done[$i]:-} ]]; then
				i=$((i + 1))
				continue
			fi
			if ! kill -0 $pid 2>/dev/null; then
				wait $pid 2>/dev/null
				done[$i]=1
				echo "готово: $name"
			elif grep -q -E '^SIM (ok|FAIL)$' "$log" 2>/dev/null; then
				if [[ -z ${grace[$pid]:-} ]]; then
					grace[$pid]=$SECONDS
				fi
				if (( SECONDS - grace[$pid] >= 5 )); then
					kill $pid 2>/dev/null
					sleep 1
					kill -0 $pid 2>/dev/null && kill -9 $pid 2>/dev/null
					wait $pid 2>/dev/null
					done[$i]=1
					echo "готово: $name"
				else
					pending=1
				fi
			elif (( SECONDS >= deadline )); then
				echo "ПРОВЕРКА ЗАВИСЛА: $name не закончился за $LIMIT с. Чаще всего это ошибка компиляции скрипта:"
				grep -E 'ERROR|Parse Error|Cannot infer' "$log" | head -20
				kill $pid 2>/dev/null
				sleep 1
				kill -0 $pid 2>/dev/null && kill -9 $pid 2>/dev/null
				wait $pid 2>/dev/null
				done[$i]=1
				HUNG=1
			else
				pending=1
			fi
			i=$((i + 1))
		done
		if (( pending == 0 )); then
			break
		fi
		sleep 1
	done
}

summarize_parts() {
	local bad=0
	local i=1
	while (( i <= ${#NAMES} )); do
		local name=${NAMES[$i]}
		local log=${LOGS[$i]}
		if grep -q -E '^SIM ok$' "$log"; then
			echo "$name: SIM ok"
		elif grep -q -E '^SIM FAIL$' "$log"; then
			echo "$name: SIM FAIL"
			grep '^УПАЛИ:' "$log" || true
			bad=1
		else
			echo "$name: нет итога"
			grep -E 'ERROR|Parse Error|Cannot infer' "$log" | head -20
			bad=1
		fi
		if grep -q -E 'SCRIPT ERROR|Parse Error' "$log"; then
			echo "В ЖУРНАЛЕ ЕСТЬ ОШИБКИ СКРИПТОВ ($name):"
			grep -E -A 2 'SCRIPT ERROR|Parse Error' "$log" | head -20
			bad=1
		fi
		i=$((i + 1))
	done
	grep -h -E 'поле лучников:|долгий тик с отрядом:' "${LOGS[@]}" || true
	local slots=""
	local sum=0
	local rules=0
	local name=""
	local log=""
	local line=""
	local s=""
	local d=""
	i=1
	while (( i <= ${#NAMES} )); do
		name=${NAMES[$i]}
		log=${LOGS[$i]}
		if [[ $name == rules-* ]]; then
			line=$(grep '^кусок:' "$log" | tail -1)
			s=${line##*слотов }
			s=${s%%,*}
			d=${line##*сделано }
			if [[ $s != <-> || $d != <-> ]]; then
				echo "нет счёта проверок в $name"
				bad=1
			else
				if [[ -z $slots ]]; then
					slots=$s
				elif [[ $slots != $s ]]; then
					echo "куски видят разное число слотов: $slots и $s"
					bad=1
				fi
				sum=$((sum + d))
				rules=$((rules + 1))
			fi
		fi
		i=$((i + 1))
	done
	if (( rules > 0 && bad == 0 )); then
		local expect=$((slots - 2))
		if (( sum != expect )); then
			echo "проверки разошлись: сделано $sum, слотов без часов $expect"
			bad=1
		else
			echo "проверки правил: $sum, каждая в одном процессе"
		fi
	fi
	if (( bad )); then
		echo "SIM FAIL"
		return 1
	fi
	echo "SIM ok"
	return 0
}

JOBS=1
if [[ -z ${OSADA_CHECKS:-} ]]; then
	JOBS=$(rule_jobs) || exit 1
fi
if (( JOBS <= 1 )); then
	: > "$LOG"
	godot --headless --path . -s tools/sim_test.gd > "$LOG" 2>&1 &
	PID=$!
	DEADLINE=$((SECONDS + LIMIT))
	wait_sim $PID "$LOG" $DEADLINE
	if [[ $? -eq 2 ]]; then
		echo "ПРОВЕРКА ЗАВИСЛА: не закончилась за $LIMIT с. Чаще всего это ошибка компиляции скрипта:"
		grep -E 'ERROR|Parse Error|Cannot infer' "$LOG" | head -20
		exit 2
	fi
	finish_log "$LOG"
fi

echo "правила: $JOBS процессов, начало партии отдельно, часы после"
HUNG=0
DEADLINE=$((SECONDS + LIMIT))
launch_part prelude prelude ""
for ((i = 0; i < JOBS; i++)); do
	launch_part "rules-$i" rules "$i/$JOBS"
done
wait_group $DEADLINE
if (( HUNG )); then
	summarize_parts || true
	exit 2
fi
if grep -q -E 'SCRIPT ERROR|Parse Error' "${LOGS[@]}"; then
	summarize_parts || true
	exit 1
fi
launch_part clocks clocks ""
wait_sim ${PIDS[-1]} ${LOGS[-1]} $DEADLINE
if [[ $? -eq 2 ]]; then
	echo "ПРОВЕРКА ЗАВИСЛА: clocks не закончился за $LIMIT с. Чаще всего это ошибка компиляции скрипта:"
	grep -E 'ERROR|Parse Error|Cannot infer' "${LOGS[-1]}" | head -20
	summarize_parts || true
	exit 2
fi
summarize_parts
exit $?
