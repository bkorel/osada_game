# Очередь одного Godot на все копии. Подключать после cd в корень:
#   GODOT_LOCK_PRIO=0|1|2
#   source tools/godot_lock.zsh
#   godot_lock_acquire
#   trap 'godot_lock_release' EXIT INT TERM
# 0 — кадр и окно, 1 — именная проверка, 2 — полный прогон и замер ночей.
# Уже идущий процесс не прерывается. Пока он не кончился, следующий берёт
# замок только если его билет первый: кадр раньше короткой проверки,
# короткая раньше полного прогона. Второй прогон не стартует рядом:
# часы долгого тика от этого не укладываются в предел. Внутри одного
# полного прогона процессы правил идут рядом, часы — после них.
# Каталоги можно подменить в тесте: GODOT_LOCK_DIR, GODOT_LOCK_QUEUE.

GODOT_LOCK_DIR=${GODOT_LOCK_DIR:-/tmp/osada-godot-check.d}
GODOT_LOCK_QUEUE=${GODOT_LOCK_QUEUE:-/tmp/osada-godot-queue}
GODOT_LOCK_HELD=0
GODOT_LOCK_TICKET=""

godot_lock_release() {
	rm -f "$GODOT_LOCK_TICKET"
	GODOT_LOCK_TICKET=""
	if [[ $GODOT_LOCK_HELD -eq 1 ]]; then
		rm -rf "$GODOT_LOCK_DIR"
		GODOT_LOCK_HELD=0
	fi
}

godot_lock_best() {
	setopt local_options null_glob
	local f base pid best
	best=""
	for f in "$GODOT_LOCK_QUEUE"/*; do
		[[ -f "$f" ]] || continue
		base="${f:t}"
		pid="${base##*-}"
		if [[ -z "$pid" ]] || ! kill -0 "$pid" 2>/dev/null; then
			rm -f "$f"
			continue
		fi
		if [[ -z "$best" || "$base" < "$best" ]]; then
			best="$base"
		fi
	done
	echo "$best"
}

godot_lock_acquire() {
	setopt local_options null_glob
	local prio=${GODOT_LOCK_PRIO:-2}
	local stamp best holder
	mkdir -p "$GODOT_LOCK_QUEUE"
	stamp=$(date +%s)
	GODOT_LOCK_TICKET="$GODOT_LOCK_QUEUE/${prio}-${stamp}-$$"
	echo $$ > "$GODOT_LOCK_TICKET"
	local told=0
	while true; do
		best=$(godot_lock_best)
		if [[ -n "$best" && "$best" == "${GODOT_LOCK_TICKET:t}" ]]; then
			if mkdir "$GODOT_LOCK_DIR" 2>/dev/null; then
				# Пока брали замок, мог появиться кадр. Тогда отдаём и ждём дальше.
				best=$(godot_lock_best)
				if [[ "$best" != "${GODOT_LOCK_TICKET:t}" ]]; then
					rm -rf "$GODOT_LOCK_DIR"
					continue
				fi
				echo $$ > "$GODOT_LOCK_DIR/pid"
				echo "$prio" > "$GODOT_LOCK_DIR/prio"
				rm -f "$GODOT_LOCK_TICKET"
				GODOT_LOCK_TICKET=""
				GODOT_LOCK_HELD=1
				return 0
			fi
			holder=$(cat "$GODOT_LOCK_DIR/pid" 2>/dev/null || true)
			if [[ -z "$holder" ]] || ! kill -0 "$holder" 2>/dev/null; then
				rm -rf "$GODOT_LOCK_DIR"
				continue
			fi
		fi
		if [[ $told -eq 0 ]]; then
			holder=$(cat "$GODOT_LOCK_DIR/pid" 2>/dev/null || true)
			echo "жду очередь Godot, её держит ${holder:-кто-то}; мой приоритет $prio (0 кадр, 1 своя проверка, 2 полный прогон)"
			told=1
		fi
		sleep 2
	done
}
