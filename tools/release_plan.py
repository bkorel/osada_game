#!/usr/bin/env python3
"""План выкладки: номер из Defs.VERSION, три релиза, тег build на новейшем.

Клиент смотрит релиз по тегу build и берёт номер из поля name, не из тега.
Поэтому свежая сборка всегда называется номером версии и висит на теге build.
Предыдущий релиз с этого тега остаётся под своим name: тег у него становится
этим именем. Релизов на GitHub держим три, более старые удаляем. Релиз с тегом
build не удаляем. Патч считается только от предыдущей сборки — старше тройки
его не получают, их релизов к тому моменту уже нет.
"""
from __future__ import annotations

import json
import re
import sys

_VERSION_RE = re.compile(r'(?m)^const VERSION := "([^"]*)"\s*$')
_TAG_BAD = set("~^:?*[\\/")


def parse_version(text: str) -> str:
	found = _VERSION_RE.findall(text)
	if len(found) != 1:
		raise SystemExit("в defs.gd нужна одна строка const VERSION")
	ver = found[0]
	# Как у клиента: куски через точку — целые без знака. Иначе релиз он проигнорирует.
	if not re.fullmatch(r"[0-9]+(?:\.[0-9]+)*", ver):
		raise SystemExit("номер версии не из чисел через точку: %s" % ver)
	return ver


def tag_ok(name: str) -> bool:
	if not name or name in ("build", ".", ".."):
		return False
	if name != name.strip() or any(ch.isspace() for ch in name):
		return False
	if name.endswith(".lock") or name.endswith(".") or name.startswith("-"):
		return False
	if ".." in name or "@{" in name:
		return False
	if any(ch in _TAG_BAD for ch in name):
		return False
	return True


def _sha_ok(value: str) -> bool:
	return bool(re.fullmatch(r"[0-9a-fA-F]{40}", value or "")) and set(value) != {"0"}


def player_lines(text: str) -> list[str]:
	"""Строки `Игроку:` из сообщений коммитов, в том порядке, как пришли."""
	out = []
	for raw in text.splitlines():
		line = raw.strip()
		if not line.startswith("Игроку:"):
			continue
		rest = line[len("Игроку:") :].strip()
		if rest:
			out.append("Игроку: " + rest)
	return out


def notes(sha: str, players: list[str] | None = None) -> str:
	# Первая строка — маркер повторного прогона: тот же коммит не должен
	# переименовать уже опубликованный релиз и выпустить второй.
	# Дальше только фразы для игрока. Перечень файлов в тело не кладём.
	lines = ["Собрано из %s." % sha]
	for raw in players or []:
		text = raw.strip()
		if text.startswith("Игроку:"):
			text = text[len("Игроку:") :].strip()
		if text:
			lines.append("Игроку: " + text)
	return "\n".join(lines) + "\n"


def _already(build: dict, version: str, sha: str) -> bool:
	body = build.get("body") or ""
	return build.get("name") == version and ("Собрано из %s." % sha) in body


def plan(releases: list, version: str, sha: str, before: str, build_body: dict | None) -> dict:
	rels = [r for r in releases if not r.get("isDraft")]
	by_tag = {}
	for rel in rels:
		by_tag[rel["tagName"]] = rel
	build = by_tag.get("build")
	if build_body and build_body.get("tagName") == "build":
		if build:
			build = {**build, **build_body}
		else:
			build = build_body
			rels.append(build)
			by_tag["build"] = build

	demote = None
	free: list[str] = []
	if build and _already(build, version, sha):
		mode = "replace"
	elif build:
		mode = "create"
		name = (build.get("name") or "").strip()
		if not tag_ok(name):
			raise SystemExit("имя предыдущего релиза нельзя сделать тегом: %s" % (name or "пусто"))
		if "databaseId" not in build:
			raise SystemExit("у релиза build нет databaseId")
		# После неудачной сборки before указывает на неё, а не на опубликованную игру.
		marker = re.match(r"^Собрано из ([0-9a-fA-F]{40})[.]", build.get("body") or "")
		target = marker[1] if marker and _sha_ok(marker[1]) else ""
		if not target and _sha_ok(before):
			target = before
		if not target:
			prev = str(build.get("targetCommitish") or "")
			if _sha_ok(prev):
				target = prev.lower()
		if not target:
			raise SystemExit("нет коммита предыдущей сборки, релиз build некуда оставить")
		demote = {
			"id": build["databaseId"],
			"name": build.get("name") or name,
			"to_tag": name,
			"target_sha": target.lower(),
		}
		blocker = by_tag.get(name)
		if blocker is not None and blocker.get("tagName") != "build":
			free.append(name)
	else:
		mode = "create"

	if build and mode == "create":
		patch_from = "build"
	elif mode == "create" and rels:
		newest = max(rels, key=lambda r: r.get("createdAt") or "")
		patch_from = newest["tagName"]
	else:
		patch_from = None

	drop = _drop(rels, free, demote, mode)
	for tag in free + drop:
		if tag == "build":
			raise SystemExit("план собрался удалить тег build")
	if patch_from and (patch_from in free or patch_from in drop):
		raise SystemExit("план удаляет релиз, от которого считается патч: %s" % patch_from)
	return {
		"mode": mode,
		"demote": demote,
		"free": free,
		"drop": drop,
		"patch_from": patch_from,
	}


def _drop(rels: list, free: list, demote: dict | None, mode: str) -> list[str]:
	free_set = set(free)
	entries = []
	for rel in rels:
		tag = rel["tagName"]
		if tag in free_set:
			continue
		if demote and tag == "build":
			tag = demote["to_tag"]
		entries.append((rel.get("createdAt") or "", tag))
	if mode == "create":
		# «~» больше любой даты ISO, поэтому новая сборка первая в списке.
		entries.append(("~", "build"))
	tags = [tag for _, tag in entries]
	if len(tags) != len(set(tags)):
		raise SystemExit("план собрал два релиза с одним тегом: %s" % tags)
	entries.sort(key=lambda item: item[0], reverse=True)
	keep = {tag for _, tag in entries[:3]}
	keep.add("build")
	drop = []
	seen = set()
	for _, tag in entries:
		if tag in keep or tag in seen:
			continue
		seen.add(tag)
		drop.append(tag)
	return drop


def summary(data: dict) -> str:
	lines = []
	if data["mode"] == "replace":
		lines.append("эта сборка уже опубликована, файлы заменяю")
	elif data["demote"]:
		item = data["demote"]
		lines.append("предыдущий релиз «%s» остаётся тегом %s" % (item["name"], item["to_tag"]))
	else:
		lines.append("релиза build ещё нет, создаю первый")
	if data["free"]:
		lines.append("тег номера уже занят, снимаю старый: %s" % ", ".join(data["free"]))
	if data["patch_from"]:
		lines.append("патч от релиза %s" % data["patch_from"])
	else:
		lines.append("патч не из чего считать")
	if data["drop"]:
		lines.append("удаляю старые: %s" % ", ".join(data["drop"]))
	else:
		lines.append("старые релизы не удаляю")
	return "\n".join(lines) + "\n"


def _field(data: dict, field: str) -> None:
	if field == "mode":
		print(data["mode"])
	elif field == "free":
		for tag in data["free"]:
			print(tag)
	elif field == "drop":
		for tag in data["drop"]:
			print(tag)
	elif field == "patch_from":
		if data["patch_from"]:
			print(data["patch_from"])
	elif field == "demote":
		item = data["demote"]
		if item:
			print("%s\t%s\t%s\t%s" % (item["id"], item["to_tag"], item["target_sha"], item["name"]))
	elif field == "summary":
		sys.stdout.write(summary(data))
	else:
		raise SystemExit("нет поля " + field)


def from_api(payload) -> list:
	"""Страницы GitHub API /releases → поля, с которыми работает план."""
	if isinstance(payload, list) and payload and isinstance(payload[0], list):
		items = []
		for page in payload:
			items.extend(page)
	elif isinstance(payload, list):
		items = payload
	else:
		raise SystemExit("ответ GitHub по релизам не список")
	out = []
	for rel in items:
		out.append({
			"databaseId": rel["id"],
			"tagName": rel.get("tag_name") or "",
			"name": rel.get("name") or "",
			"createdAt": rel.get("created_at") or "",
			"targetCommitish": rel.get("target_commitish") or "",
			"isDraft": bool(rel.get("draft")),
			"body": rel.get("body") or "",
		})
	return out


def _load_plan(argv: list[str]) -> dict:
	version = ""
	sha = ""
	before = ""
	releases_path = ""
	build_path = ""
	i = 0
	while i < len(argv):
		if argv[i] == "--version":
			version = argv[i + 1]
			i += 2
		elif argv[i] == "--sha":
			sha = argv[i + 1]
			i += 2
		elif argv[i] == "--before":
			before = argv[i + 1]
			i += 2
		elif argv[i] == "--releases":
			releases_path = argv[i + 1]
			i += 2
		elif argv[i] == "--build":
			build_path = argv[i + 1]
			i += 2
		else:
			raise SystemExit("неизвестный аргумент " + argv[i])
	if not version or not sha or not releases_path:
		raise SystemExit("plan: нужны --version, --sha и --releases")
	with open(releases_path, encoding="utf-8") as f:
		releases = json.load(f)
	build = None
	if build_path:
		with open(build_path, encoding="utf-8") as f:
			loaded = json.load(f)
		if loaded:
			build = loaded
	return plan(releases, version, sha, before, build)


def main(argv: list[str]) -> int:
	if not argv or argv[0] in ("-h", "--help"):
		print(__doc__)
		return 0
	if argv[0] == "--self-test":
		return _self_test()
	if argv[0] == "version":
		with open(argv[1], encoding="utf-8") as f:
			print(parse_version(f.read()))
		return 0
	if argv[0] == "player-lines":
		with open(argv[1], encoding="utf-8") as f:
			text = f.read()
		for line in player_lines(text):
			print(line)
		return 0
	if argv[0] == "notes":
		players: list[str] = []
		if len(argv) > 2:
			with open(argv[2], encoding="utf-8") as f:
				players = [ln.strip() for ln in f if ln.strip()]
		sys.stdout.write(notes(argv[1], players))
		return 0
	if argv[0] == "from-api":
		with open(argv[1], encoding="utf-8") as f:
			payload = json.load(f)
		json.dump(from_api(payload), sys.stdout, ensure_ascii=False)
		sys.stdout.write("\n")
		return 0
	if argv[0] == "plan":
		data = _load_plan(argv[1:])
		json.dump(data, sys.stdout, ensure_ascii=False)
		sys.stdout.write("\n")
		return 0
	if argv[0] == "field":
		with open(argv[1], encoding="utf-8") as f:
			data = json.load(f)
		_field(data, argv[2])
		return 0
	raise SystemExit("неизвестная команда " + argv[0])


def _rel(tag: str, name: str, created: str, sha: str, ident: int, body: str = "") -> dict:
	return {
		"databaseId": ident,
		"tagName": tag,
		"name": name,
		"createdAt": created,
		"targetCommitish": sha,
		"isDraft": False,
		"body": body,
	}


def _self_test() -> int:
	text = 'const FOO := 1\nconst VERSION := "0.1"\nconst BAR := 2\n'
	if parse_version(text) != "0.1":
		raise SystemExit("номер 0.1 не прочитался")
	for bad in ('const VERSION := "beta"\n', 'const VERSION := "0.1"\nconst VERSION := "0.2"\n'):
		try:
			parse_version(bad)
		except SystemExit:
			pass
		else:
			raise SystemExit("плохой номер должен отклоняться: %s" % bad)
	print("номер из строки VERSION")

	old = "a" * 40
	new = "b" * 40
	zero = "0" * 40
	rels = [
		_rel("build", "0.3", "2026-04-01T00:00:00Z", old, 4),
		_rel("0.2", "0.2", "2026-03-01T00:00:00Z", "c" * 40, 3),
		_rel("0.1", "0.1", "2026-02-01T00:00:00Z", "d" * 40, 2),
		_rel("0.0", "0.0", "2026-01-01T00:00:00Z", "e" * 40, 1),
	]
	data = plan(rels, "0.4", new, old, None)
	if data["mode"] != "create" or data["demote"]["to_tag"] != "0.3" or data["demote"]["target_sha"] != old:
		raise SystemExit("не перенёс предыдущий релиз на его номер: %s" % data)
	if data["free"] or set(data["drop"]) != {"0.0", "0.1"} or data["patch_from"] != "build":
		raise SystemExit("не та тройка или патч: %s" % data)
	if "build" in data["drop"] or "build" in data["free"]:
		raise SystemExit("план удаляет build")
	print("четыре релиза: build остаётся, 0.1 и 0.0 удаляются, патч от build")

	# Тот же номер уже висит отдельным тегом — его снимаем, иначе тег не перенести.
	rels = [
		_rel("build", "0.2", "2026-04-01T00:00:00Z", old, 5),
		_rel("0.2", "0.2", "2026-03-01T00:00:00Z", "c" * 40, 4),
		_rel("0.1", "0.1", "2026-02-01T00:00:00Z", "d" * 40, 3),
	]
	data = plan(rels, "0.3", new, old, None)
	if data["free"] != ["0.2"] or "0.2" in data["drop"] or data["patch_from"] != "build":
		raise SystemExit("занятый номер не освободился: %s" % data)
	print("занятый номер 0.2 снимается, патч всё ещё от build")

	body = notes(new)
	rels = [
		_rel("build", "0.4", "2026-05-01T00:00:00Z", new, 9, body),
		_rel("0.3", "0.3", "2026-04-01T00:00:00Z", old, 8),
		_rel("0.0", "0.0", "2026-01-01T00:00:00Z", "e" * 40, 1),
		_rel("0.0.1", "0.0.1", "2026-01-02T00:00:00Z", "f" * 40, 2),
	]
	data = plan(rels, "0.4", new, old, rels[0])
	if data["mode"] != "replace" or data["demote"] or data["patch_from"]:
		raise SystemExit("повтор того же коммита не узнан: %s" % data)
	if "build" in data["drop"] or data["drop"] != ["0.0"]:
		raise SystemExit("повторный прогон плохо чистит релизы: %s" % data)
	print("повтор того же коммита файлы заменяет и патч заново не считает")

	previous = _rel("build", "0.3", "2026-04-01T00:00:00Z", old, 4, notes(old))
	data = plan([previous], "0.4", new, "c" * 40, None)
	if data["demote"]["target_sha"] != old:
		raise SystemExit("после сбоя нужен коммит опубликованной версии")
	print("после сбоя сохраняется коммит из описания релиза")

	# Первая выкладка и нынешний релиз «Сборка».
	data = plan([], "0.1", new, zero, None)
	if data["mode"] != "create" or data["demote"] or data["drop"] or data["patch_from"]:
		raise SystemExit("первая выкладка должна быть пустой: %s" % data)
	current = [_rel("build", "Сборка", "2026-01-01T00:00:00Z", old, 7)]
	data = plan(current, "0.1", new, old, {"tagName": "build", "name": "Сборка", "body": "Собрано из %s. Windows" % old, "databaseId": 7, "targetCommitish": old})
	if data["demote"]["to_tag"] != "Сборка" or data["drop"] or data["patch_from"] != "build":
		raise SystemExit("релиз «Сборка» не остаётся под своим именем: %s" % data)
	print("первый релиз пустой, «Сборка» остаётся своим тегом")

	# build старее остальных: всё равно не удаляем, даже если в тройку новейших он не входит.
	rels = [
		_rel("0.9", "0.9", "2026-05-01T00:00:00Z", "1" * 40, 1),
		_rel("0.8", "0.8", "2026-04-01T00:00:00Z", "2" * 40, 2),
		_rel("0.7", "0.7", "2026-03-01T00:00:00Z", "3" * 40, 3),
		_rel("build", "0.1", "2026-01-01T00:00:00Z", new, 4, notes(new)),
	]
	data = plan(rels, "0.1", new, old, rels[-1])
	if "build" in data["drop"] or data["mode"] != "replace":
		raise SystemExit("старый build нельзя удалять: %s" % data)
	print("тег build не удаляется, даже если релиз старый")

	try:
		plan([_rel("build", "build", "2026-01-01T00:00:00Z", old, 1)], "0.2", new, old, None)
	except SystemExit:
		print("имя build тегом номера не становится")
	else:
		raise SystemExit("релиз с именем build должен остановить план")

	pages = [[
		{
			"id": 7,
			"tag_name": "build",
			"name": "Сборка",
			"body": "Собрано из %s." % old,
			"draft": False,
			"created_at": "2026-01-01T00:00:00Z",
			"target_commitish": old,
		},
		{
			"id": 1,
			"tag_name": "old",
			"name": "черновик",
			"draft": True,
			"created_at": "2026-01-02T00:00:00Z",
			"target_commitish": old,
			"body": "",
		},
	]]
	norm = from_api(pages)
	data = plan(norm, "0.1", new, old, None)
	if data["demote"]["id"] != 7 or data["demote"]["to_tag"] != "Сборка" or data["drop"] or data["free"]:
		raise SystemExit("страница API не разобралась: %s" % data)
	print("страница API: id, имя и черновик")

	marker = notes(new).splitlines()[0]
	if marker != "Собрано из %s." % new:
		raise SystemExit("маркер заметок съехал")
	log = "fix\n\nИгроку: Стены держат удар.\n\nsubj\nИгроку:\nИгроку: Ворота чинятся.\n"
	got = player_lines(log)
	if got != ["Игроку: Стены держат удар.", "Игроку: Ворота чинятся."]:
		raise SystemExit("строки игрока разобраны не так: %s" % got)
	body = notes(new, got)
	if body.splitlines()[0] != "Собрано из %s." % new:
		raise SystemExit("маркер съехал, когда есть строки игрока")
	if "Игроку: Стены держат удар." not in body or "Игроку: Ворота чинятся." not in body:
		raise SystemExit("фразы игрока не попали в описание")
	if "Windows:" in body or "macOS:" in body:
		raise SystemExit("перечень файлов снова в описании")
	print("заметки: маркер и строки игрока, без перечня файлов")
	print("ПРОВЕРКА ПЛАНА OK")
	return 0


if __name__ == "__main__":
	sys.exit(main(sys.argv[1:]))
