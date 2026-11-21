#!/bin/zsh
# Запуск игры с ограничением по времени и чистым журналом: tools/run.sh <секунд> <ключи после -->
# Та же очередь, что у tools/check.sh: один Godot на все копии, иначе кадр и проверка душат друг друга.
cd "$(dirname "$0")/.."
LIMIT=$1; shift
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
# Свежая копия или новый скрипт: без импорта Godot не знает классов и игра не находит поля.
CACHE=.godot/global_script_class_cache.cfg
if [[ ! -f $CACHE ]] || [[ -n $(find scripts -name '*.gd' -newer $CACHE -print -quit) ]]; then
	godot --headless --path . --import > /dev/null 2>&1
fi
# Журнал лежит внутри копии, чтобы параллельные прогоны из разных копий не затирали друг друга.
LOG=${OSADA_LOG:-.godot/run.log}
godot --path . -- "$@" > "$LOG" 2>&1 &
PID=$!
for i in $(seq 1 $LIMIT); do kill -0 $PID 2>/dev/null || break; sleep 1; done
kill $PID 2>/dev/null
wait $PID 2>/dev/null
grep -v -E 'RID alloc|Leaked|leaked|PagedAlloc|^\s*$|resources still|ObjectDB|at: (cleanup|clear|~)' "$LOG" | head -${OSADA_LINES:-40}
