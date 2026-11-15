#!/usr/bin/env python3
"""Ход работы исполнителя Cursor (cursor-agent) в его копии репозитория.

    tools/grok_watch.py              — список копий и время последней записи
    tools/grok_watch.py <имя>        — показать ход и следить дальше (Ctrl+C — выйти)
    tools/grok_watch.py <имя> --once — показать, что есть, и выйти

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


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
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
