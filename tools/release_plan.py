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


def edition_notes(sha: str, version: str, source: str) -> str:
	"""Заметки в установщике, истории игры и на странице релиза совпадают."""
	number = re.search(r'^const NOTES_VERSION := "([0-9.]+)"$', source, re.M)
	body = re.search(r'^const NOTES_BODY := """(.*?)"""$', source, re.S | re.M)
	if not number or number[1] != version or not body or not body[1].strip():
		raise SystemExit("Подготовьте в scripts/game_update.gd описание версии " + version)
	return notes(sha) + "\n" + body[1].strip() + "\n"


def _marker(rel: dict) -> str:
	# После неудачной сборки before может указывать на неё, а не на опубликованную игру.
	match = re.match(r"^Собрано из ([0-9a-fA-F]{40})[.]", rel.get("body") or "")
	return match[1].lower() if match and _sha_ok(match[1]) else ""


def _target(rel: dict) -> str:
	value = rel.get("targetCommitish") or ""
	return value.lower() if _sha_ok(value) else ""


def plan(releases: list, version: str, sha: str, before: str, build_body: dict | None) -> dict:
	rels = [r for r in releases if not r.get("isDraft")]
	build = next((r for r in rels if r["tagName"] == "build"), None)
	if build_body and build_body.get("tagName") == "build":
		if build:
			build = {**build, **build_body}
		else:
			build = build_body
			rels.append(build)

	demote = None
	mode = "create"
	name = (build.get("name") or "").strip() if build else ""
	# before бывает SHA неудавшегося запуска. Для повтора нужен коммит самого релиза.
	if build and name == version:
		source = _marker(build) or _target(build)
		if source != sha.lower():
			raise SystemExit("номер %s уже опубликован (коммит %s), для новой сборки увеличьте Defs.VERSION"
				% (version, source or "неизвестен"))
		mode = "replace"
	elif build:
		if not tag_ok(name):
			raise SystemExit("имя предыдущего релиза нельзя сделать тегом: %s" % (name or "пусто"))
		if "databaseId" not in build:
			raise SystemExit("у релиза build нет databaseId")
		target = _marker(build) or (before.lower() if _sha_ok(before) else _target(build))
		if not target:
			raise SystemExit("нет коммита предыдущей сборки, релиз build некуда оставить")
		demote = {
			"id": build["databaseId"],
			"name": build.get("name") or name,
			"to_tag": name,
			"target_sha": target,
		}

	# Тег номера готовит отправитель. Чужой релиз на этом теге удалять нельзя.
	for rel in releases:
		tag = rel["tagName"]
		if tag == version or (demote and tag == name):
			raise SystemExit("тег %s уже занят другим релизом, проверьте историю выкладок" % tag)

	patch_from = None
	previous_sha = ""
	if demote:
		patch_from = "build"
		previous_sha = demote["target_sha"]
	elif not build and rels:
		# Перенос уже прошёл, а создание нового build могло оборваться.
		newest = max(rels, key=lambda r: r.get("createdAt") or "")
		patch_from = newest["tagName"]
		previous_sha = _marker(newest) or _target(newest)

	drop = _drop(rels, demote)
	for tag in drop:
		if tag == "build":
			raise SystemExit("план собрался удалить тег build")
	if patch_from and patch_from in drop:
		raise SystemExit("план удаляет релиз, от которого считается патч: %s" % patch_from)
	return {
		"mode": mode,
		"demote": demote,
		"drop": drop,
		"patch_from": patch_from,
		"previous_sha": previous_sha,
	}


def _drop(rels: list, demote: dict | None) -> list[str]:
	# Одно место всегда у build. При переносе второе — у источника патча,
	# даже если дата создания его коммита старше остальных.
	history = [r for r in rels if r["tagName"] != "build"]
	if len({r["tagName"] for r in rels}) != len(rels):
		raise SystemExit("план собрал два релиза с одним тегом")
	history.sort(key=lambda r: r.get("createdAt") or "", reverse=True)
	keep = 1 if demote else 2
	return [r["tagName"] for r in history[keep:]]


def check_tags(data: dict, releases: list, tags: dict, version: str, sha: str) -> None:
	def require(tag: str, expected: str) -> None:
		actual = tags.get(tag)
		if not actual:
			raise SystemExit("на GitHub нет тега %s. Отправьте тег %s на коммите %s и повторите запуск с build."
				% (tag, tag, expected))
		if actual != expected:
			raise SystemExit("отказ: тег %s указывает на %s, ожидался %s" % (tag, actual, expected))

	require("build", sha)
	if version in tags:
		require(version, sha)
	if data["demote"]:
		item = data["demote"]
		require(item["to_tag"], item["target_sha"])
	elif data["patch_from"]:
		if not data["previous_sha"]:
			raise SystemExit("нет коммита предыдущей сборки для тега %s" % data["patch_from"])
		require(data["patch_from"], data["previous_sha"])
	# --cleanup-tag удаляет сам тег. Сначала сверяем всю очередь очистки.
	by_tag = {r["tagName"]: r for r in releases if not r.get("isDraft")}
	for tag in data["drop"]:
		rel = by_tag[tag]
		source = _marker(rel) or _target(rel)
		if not tag_ok(tag) or not source or tag != rel["name"]:
			raise SystemExit("нельзя подтвердить тег %s для удаления, проверьте релиз" % tag)
		require(tag, source)


def summary(data: dict) -> str:
	lines = []
	if data["mode"] == "replace":
		lines.append("эта сборка уже опубликована, файлы заменяю")
	elif data["demote"]:
		item = data["demote"]
		lines.append("предыдущий релиз «%s» остаётся тегом %s" % (item["name"], item["to_tag"]))
	else:
		lines.append("релиза build нет, создаю его")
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
	elif field == "drop":
		for tag in data["drop"]:
			print(tag)
	elif field == "patch_from":
		if data["patch_from"]:
			print(data["patch_from"])
	elif field == "previous_sha":
		print(data["previous_sha"])
	elif field == "demote":
		item = data["demote"]
		if item:
			print("%s\t%s\t%s" % (item["id"], item["to_tag"], item["name"]))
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
	if argv[0] == "edition":
		with open(argv[3], encoding="utf-8") as f:
			sys.stdout.write(edition_notes(argv[1], argv[2], f.read()))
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
	if argv[0] == "check-tags":
		with open(argv[1], encoding="utf-8") as f:
			data = json.load(f)
		with open(argv[2], encoding="utf-8") as f:
			releases = json.load(f)
		with open(argv[3], encoding="utf-8") as f:
			tags = dict(line.rstrip("\n").split("\t") for line in f)
		check_tags(data, releases, tags, argv[4], argv[5])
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
	if set(data["drop"]) != {"0.0", "0.1"} or data["patch_from"] != "build":
		raise SystemExit("не та тройка или патч: %s" % data)
	if "build" in data["drop"]:
		raise SystemExit("план удаляет build")
	print("четыре релиза: build остаётся, 0.1 и 0.0 удаляются, патч от build")

	# На теге прошлого номера уже есть релиз — сохраняем оба и прерываем выкладку.
	rels = [
		_rel("build", "0.2", "2026-04-01T00:00:00Z", old, 5),
		_rel("0.2", "0.2", "2026-03-01T00:00:00Z", "c" * 40, 4),
		_rel("0.1", "0.1", "2026-02-01T00:00:00Z", "d" * 40, 3),
	]
	for version, expected in (("0.3", "занят"), ("0.2", "Defs.VERSION")):
		try:
			plan(rels, version, new, old, None)
		except SystemExit as error:
			if expected not in str(error):
				raise
		else:
			raise SystemExit("план не отклонил конфликт номера %s" % version)
	print("чужой релиз или другой коммит с тем же номером останавливает план")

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
	if data["drop"] != ["0.7"] or data["mode"] != "replace":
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
	if data["demote"]["id"] != 7 or data["demote"]["to_tag"] != "Сборка" or data["drop"]:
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
	sample = 'const NOTES_VERSION := "0.8.0"\nconst NOTES_BODY := """Замок\n\nНовый ров."""\n'
	if edition_notes(new, "0.8.0", sample) != notes(new) + "\nЗамок\n\nНовый ров.\n":
		raise SystemExit("изменился текст заметок или маркер")
	try:
		edition_notes(new, "0.8.1", sample)
	except SystemExit:
		pass
	else:
		raise SystemExit("старая заметка прошла в новую версию")
	print("ПРОВЕРКА ПЛАНА OK")
	return 0


if __name__ == "__main__":
	sys.exit(main(sys.argv[1:]))
