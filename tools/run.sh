#!/bin/zsh
# Запуск игры с ограничением по времени и чистым журналом: tools/run.sh <секунд> <ключи после -->
cd "$(dirname "$0")/.."
LIMIT=$1; shift
# Свежая копия репозитория: без импорта Godot не знает классов проекта и тест падает на «not declared».
[ -f .godot/global_script_class_cache.cfg ] || godot --headless --path . --import > /dev/null 2>&1
# Журнал лежит внутри копии, чтобы параллельные прогоны из разных копий не затирали друг друга.
LOG=${OSADA_LOG:-.godot/run.log}
godot --path . -- "$@" > "$LOG" 2>&1 &
PID=$!
for i in $(seq 1 $LIMIT); do kill -0 $PID 2>/dev/null || break; sleep 1; done
kill $PID 2>/dev/null
grep -v -E 'RID alloc|Leaked|leaked|PagedAlloc|^\s*$|resources still|ObjectDB|at: (cleanup|clear|~)' "$LOG" | head -${OSADA_LINES:-40}
