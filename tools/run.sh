#!/bin/zsh
# Запуск игры с ограничением по времени и чистым журналом: tools/run.sh <секунд> <ключи после -->
cd "$(dirname "$0")/.."
LIMIT=$1; shift
LOG=${OSADA_LOG:-/tmp/osada_run.log}
godot --path . -- "$@" > "$LOG" 2>&1 &
PID=$!
for i in $(seq 1 $LIMIT); do kill -0 $PID 2>/dev/null || break; sleep 1; done
kill $PID 2>/dev/null
grep -v -E 'RID alloc|Leaked|leaked|PagedAlloc|^\s*$|resources still|ObjectDB|at: (cleanup|clear|~)' "$LOG" | head -${OSADA_LINES:-40}
