#!/usr/bin/env python3
"""Ход работы исполнителя Cursor (cursor-agent) в его копии репозитория.

    tools/grok_watch.py              — список копий и время последней записи
    tools/grok_watch.py <имя>        — показать ход и следить дальше (Ctrl+C — выйти)
    tools/grok_watch.py <имя> --once — показать, что есть, и выйти
    tools/grok_watch.py --status     — сводка по работающим исполнителям: не застрял ли кто

<имя> — папка копии в ~/.cursor/worktrees/<проект>/. Cursor пишет ход каждой сессии
в ~/.cursor/projects/…/agent-transcripts/. Там есть слова агента и его вызовы
инструментов, но нет ответов инструментов: что вернула команда, отсюда не видно.
"""
import glob
import json
import os
import sys
import time

PROJECT = os.path.basename(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
ROOT = os.path.expanduser("~/.cursor/projects")
MARK = "-worktrees-%s-" % PROJECT


def transcripts(name):
    found = glob.glob(os.path.join(ROOT, "*%s%s" % (MARK, name), "agent-transcripts", "*", "*.jsonl"))
    return sorted(found, key=os.path.getmtime)


def brief(call):
    """Вызов инструмента одной строкой: имя и самое важное из аргументов."""
    args = call.get("input") or {}
    if call.get("name") == "CallDynamicTool":
        inner = args.get("arguments") or {}
        return "%s: %s" % (args.get("toolName", "?"), inner.get("description") or json.dumps(inner, ensure_ascii=False)[:160])
    for key in ("command", "path", "file_path", "target_file", "pattern", "query"):
        if key in args:
            return "%s  %s" % (call.get("name"), str(args[key]).replace("\n", " ")[:200])
    return "%s  %s" % (call.get("name"), json.dumps(args, ensure_ascii=False)[:160])


def show(line):
    try:
        row = json.loads(line)
    except ValueError:
        return
    if row.get("role") != "assistant":
        return
    for part in (row.get("message") or {}).get("content") or []:
        if not isinstance(part, dict):
            continue
        if part.get("type") == "text" and part.get("text", "").strip():
            print("\n" + part["text"].strip() + "\n", flush=True)
        elif part.get("type") == "tool_use":
            print("  → " + brief(part), flush=True)


def running():
    """Копии, в которых сейчас работает cursor-agent: имя -> секунд с запуска."""
    import subprocess
    out = subprocess.run(["ps", "-axo", "etime=,command="], capture_output=True, text=True).stdout
    found = {}
    key = "/.cursor/worktrees/%s/" % PROJECT
    for line in out.splitlines():
        if "index.js -p --trust" not in line or key not in line:
            continue
        spent, rest = line.strip().split(None, 1)
        # время в виде [[дни-]часы:]минуты:секунды
        days, _, clock = spent.rpartition("-")
        parts = [int(x) for x in clock.split(":")]
        secs = int(days or 0) * 86400
        for i, value in enumerate(reversed(parts)):
            secs += value * 60 ** i
        name = rest.split(key, 1)[1].split()[0].strip("/")
        found[name] = secs
    return found


def status():
    """По каждому работающему исполнителю: сколько идёт, когда последняя запись, как идут проверки."""
    live = running()
    if not live:
        print("Исполнителей в работе нет.")
        return
    now = time.time()
    for name in sorted(live):
        runs = transcripts(name)
        idle = now - os.path.getmtime(runs[-1]) if runs else -1
        checks, words = 0, ""
        tail = []
        if runs:
            for line in open(runs[-1], encoding="utf-8"):
                try:
                    row = json.loads(line)
                except ValueError:
                    continue
                if row.get("role") != "assistant":
                    continue
                for part in (row.get("message") or {}).get("content") or []:
                    if not isinstance(part, dict):
                        continue
                    if part.get("type") == "text" and part.get("text", "").strip():
                        words = part["text"].strip().replace("\n", " ")
                    elif part.get("type") == "tool_use":
                        text = brief(part)
                        tail.append(text)
                        if "check.sh" in text:
                            checks += 1
        log = os.path.expanduser("~/.cursor/worktrees/%s/%s/.godot/check.log" % (PROJECT, name))
        verdict = "проверку ещё не гонял"
        if os.path.exists(log):
            age = (now - os.path.getmtime(log)) / 60.0
            lines = [l.strip() for l in open(log, encoding="utf-8", errors="replace") if l.startswith("SIM ") or "Parse Error" in l or "SCRIPT ERROR" in l]
            verdict = "%s, %.0f мин назад" % (lines[-1][:40] if lines else "без итога (зависла или идёт)", age)
        flag = ""
        if idle > 300:
            flag = "  ← МОЛЧИТ %d мин" % (idle // 60)
        # Подряд одна и та же команда — признак тупика. Правки и чтения одного файла подряд — обычная работа.
        repeat = len(tail) >= 4 and len(set(tail[-4:])) == 1 and tail[-1].startswith("Shell")
        if repeat:
            flag += "  ← ПОВТОРЯЕТ ОДНО ДЕЙСТВИЕ"
        print("%-18s идёт %3d мин | запись %3d с назад | прогонов проверки %2d | последняя: %s%s" % (name, live[name] // 60, idle, checks, verdict, flag))
        print("    слова: %s" % (words[:230] or "—"))
        print("    шаг:   %s" % (tail[-1][:160] if tail else "—"))


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    if "--status" in sys.argv:
        status()
        return
    if not args:
        for path in sorted(glob.glob(os.path.join(ROOT, "*%s*" % MARK))):
            name = os.path.basename(path).split(MARK, 1)[1]
            runs = transcripts(name)
            last = time.strftime("%H:%M:%S", time.localtime(os.path.getmtime(runs[-1]))) if runs else "нет записей"
            print("%-20s последняя запись %s" % (name, last))
        return
    runs = transcripts(args[0])
    if not runs:
        sys.exit("Нет записей для «%s». Список копий: tools/grok_watch.py" % args[0])
    with open(runs[-1], encoding="utf-8") as f:
        while True:
            line = f.readline()
            if line.endswith("\n"):
                show(line)
            elif "--once" in sys.argv:
                return
            else:
                f.seek(f.tell() - len(line.encode("utf-8")))
                time.sleep(1.0)


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        pass
