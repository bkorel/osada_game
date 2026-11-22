#!/bin/zsh
# Сила ночей без графики: tools/balance.sh [ночь ...]
# Без аргументов — все ночи. Код возврата: 0 — прогон закончился, 1 — в журнале ошибка скрипта, 2 — завис.
# Предел по времени обязателен: если скрипт не компилируется, Godot без окна не падает, а висит молча.
cd "$(dirname "$0")/.."
# Двадцать ночей на пяти зёрнах длиннее прежних девяти: прежнего предела в 6 минут не хватает.
LIMIT=1200
# Тот же один Godot, что у проверки. Замер длинный, поэтому он уступает кадру и именной проверке.
GODOT_LOCK_PRIO=2
source tools/godot_lock.zsh
godot_lock_acquire
trap 'godot_lock_release' EXIT INT TERM
# Свежая копия репозитория: без импорта Godot не знает классов проекта и скрипт падает на «not declared».
[ -f .godot/global_script_class_cache.cfg ] || godot --headless --path . --import > /dev/null 2>&1
# Журнал лежит внутри копии, чтобы параллельные прогоны из разных копий не затирали друг друга.
LOG=${OSADA_LOG:-.godot/balance.log}
godot --headless --path . -s tools/balance.gd -- "$@" > "$LOG" 2>&1 &
PID=$!
for i in $(seq 1 $LIMIT); do kill -0 $PID 2>/dev/null || break; sleep 1; done
if kill -0 $PID 2>/dev/null; then
	kill $PID
	echo "ПРОГОН ЗАВИС: не закончился за $LIMIT с. Чаще всего это ошибка компиляции скрипта:"
	grep -E 'ERROR|Parse Error|Cannot infer' "$LOG" | head -20
	exit 2
fi
wait $PID
CODE=$?
grep -v -E 'RID alloc|Leaked|leaked|PagedAlloc|^\s*$|resources still|ObjectDB|at: (cleanup|clear|~)|Godot Engine|godotengine.org' "$LOG"
if grep -q -E 'SCRIPT ERROR|Parse Error' "$LOG"; then
	echo "В ЖУРНАЛЕ ЕСТЬ ОШИБКИ СКРИПТОВ:"
	grep -E -A 2 'SCRIPT ERROR|Parse Error' "$LOG" | head -20
	exit 1
fi
exit $CODE
