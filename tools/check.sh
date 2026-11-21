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
# Очередь одна на все копии: два Godot сразу раздувают часы и не укладываются в предел.
# «SIM ok» / «SIM FAIL» в журнале — итог. Если процесс после этого не вышел, это зависание
# на quit(), его убиваем и код берём из строки, а не из сигнала.
cd "$(dirname "$0")/.."
LIMIT=900
if [[ $# -gt 0 && "$1" == <0-> ]]; then
	LIMIT=$1
	shift
fi
# Без имён переменную гасим: иначе чужое окружение сузит полный прогон.
if [[ $# -gt 0 ]]; then
	export OSADA_CHECKS="${(j: :)@}"
else
	unset OSADA_CHECKS
fi
LOCKDIR=/tmp/osada-godot-check.d
told=0
while true; do
	if mkdir "$LOCKDIR" 2>/dev/null; then
		echo $$ > "$LOCKDIR/pid"
		break
	fi
	holder=$(cat "$LOCKDIR/pid" 2>/dev/null || true)
	if [[ -z "$holder" ]] || ! kill -0 "$holder" 2>/dev/null; then
		rm -rf "$LOCKDIR"
		continue
	fi
	if [[ $told -eq 0 ]]; then
		echo "жду очередь проверки, её держит $holder"
		told=1
	fi
	sleep 2
done
trap 'rm -rf "$LOCKDIR"' EXIT INT TERM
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
: > "$LOG"
godot --headless --path . -s tools/sim_test.gd > "$LOG" 2>&1 &
PID=$!
CODE=""
for i in $(seq 1 $LIMIT); do
	if ! kill -0 $PID 2>/dev/null; then
		wait $PID
		CODE=$?
		break
	fi
	if grep -q -E '^SIM (ok|FAIL)$' "$LOG" 2>/dev/null; then
		for j in 1 2 3 4 5; do
			kill -0 $PID 2>/dev/null || break
			sleep 1
		done
		if kill -0 $PID 2>/dev/null; then
			kill $PID 2>/dev/null
			sleep 1
			kill -0 $PID 2>/dev/null && kill -9 $PID 2>/dev/null
			wait $PID 2>/dev/null
		else
			wait $PID
			CODE=$?
		fi
		break
	fi
	sleep 1
done
if kill -0 $PID 2>/dev/null; then
	kill $PID 2>/dev/null
	sleep 1
	kill -0 $PID 2>/dev/null && kill -9 $PID 2>/dev/null
	wait $PID 2>/dev/null
	echo "ПРОВЕРКА ЗАВИСЛА: не закончилась за $LIMIT с. Чаще всего это ошибка компиляции скрипта:"
	grep -E 'ERROR|Parse Error|Cannot infer' "$LOG" | head -20
	exit 2
fi
if grep -q -E '^SIM ok$' "$LOG"; then
	CODE=0
elif grep -q -E '^SIM FAIL$' "$LOG"; then
	CODE=1
fi
grep -v -E 'RID alloc|Leaked|leaked|PagedAlloc|^\s*$|resources still|ObjectDB|at: (cleanup|clear|~)' "$LOG" | tail -${OSADA_LINES:-25}
if grep -q -E 'SCRIPT ERROR|Parse Error' "$LOG"; then
	echo "В ЖУРНАЛЕ ЕСТЬ ОШИБКИ СКРИПТОВ:"
	grep -E -A 2 'SCRIPT ERROR|Parse Error' "$LOG" | head -20
	exit 1
fi
exit ${CODE:-1}
