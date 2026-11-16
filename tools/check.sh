#!/bin/zsh
# Проверка правил игры без графики.
#   tools/check.sh                     — все проверки, предел 900 с
#   tools/check.sh 120                 — все проверки, свой предел
#   tools/check.sh 120 hut_wide        — только _hut_wide
#   tools/check.sh hut_wide knife_buy  — предел 900, несколько имён
# Первое слово из цифр — предел в секундах, дальше имена. Если первое слово
# не число, предел 900, а все аргументы — имена. Имя — функция без
# подчёркивания впереди. В Godot имена уходят через OSADA_CHECKS.
# Двадцать ночей в проверке залипания длиннее 150 с, прежних 180 не хватает.
# Код возврата: 0 — «SIM ok», 1 — проверка не прошла или в журнале есть ошибки скриптов, 2 — зависла.
# Предел по времени обязателен: если скрипт не компилируется, Godot без окна не падает, а висит молча.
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
# Свежая копия репозитория: без импорта Godot не знает классов проекта и тест падает на «not declared».
[ -f .godot/global_script_class_cache.cfg ] || godot --headless --path . --import > /dev/null 2>&1
# Журнал лежит внутри копии, чтобы параллельные прогоны из разных копий не затирали друг друга.
LOG=${OSADA_LOG:-.godot/check.log}
godot --headless --path . -s tools/sim_test.gd > "$LOG" 2>&1 &
PID=$!
for i in $(seq 1 $LIMIT); do kill -0 $PID 2>/dev/null || break; sleep 1; done
if kill -0 $PID 2>/dev/null; then
	kill $PID
	echo "ПРОВЕРКА ЗАВИСЛА: не закончилась за $LIMIT с. Чаще всего это ошибка компиляции скрипта:"
	grep -E 'ERROR|Parse Error|Cannot infer' "$LOG" | head -20
	exit 2
fi
wait $PID
CODE=$?
grep -v -E 'RID alloc|Leaked|leaked|PagedAlloc|^\s*$|resources still|ObjectDB|at: (cleanup|clear|~)' "$LOG" | tail -${OSADA_LINES:-25}
if grep -q -E 'SCRIPT ERROR|Parse Error' "$LOG"; then
	echo "В ЖУРНАЛЕ ЕСТЬ ОШИБКИ СКРИПТОВ:"
	grep -E -A 2 'SCRIPT ERROR|Parse Error' "$LOG" | head -20
	exit 1
fi
exit $CODE
