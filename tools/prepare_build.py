#!/usr/bin/env python3
"""Печатает команду для отправителя сборки. Ничего не меняет в Git и GitHub."""
import json
import re
import shlex
import subprocess
from pathlib import Path

from release_plan import check_tags, from_api, parse_version, plan

REPO = "bkorel/osada_game"
REMOTE = "github"


def read(*cmd: str) -> str:
	return subprocess.check_output(cmd, cwd=Path(__file__).resolve().parents[1], text=True).strip()


def prepare(sha: str, version: str, releases: list, refs: dict) -> list:
	build = refs.get("build", "")
	# После неудачного пуша build может указывать на несобранную версию.
	# Источник прошлого номера и коммита — именно опубликованный релиз.
	steps = plan(releases, version, sha, "", None)
	after = {k: refs.get(k + "^{}", v) for k, v in refs.items() if not k.endswith("^{}")}
	after["build"] = sha
	refs_to_push = []
	old = steps["demote"]
	if old:
		tag, previous = old["to_tag"], old["target_sha"]
		if not re.fullmatch(r"[0-9]+(?:\.[0-9]+)*", tag):
			raise SystemExit("У предыдущей сборки нет числового номера.")
		a = list(map(int, version.split(".")))
		b = list(map(int, tag.split(".")))
		if a + [0] * len(b) <= b + [0] * len(a):
			raise SystemExit(f"Выпущена {tag}. Для нового коммита нужен больший номер в Defs.VERSION.")
		if tag not in refs:
			after[tag] = previous
			refs_to_push.append(f"{previous}:refs/tags/{tag}")
	check_tags(steps, releases, after, version, sha)
	if refs.get("build^{}", build) != sha:
		refs_to_push.append(sha + ":refs/tags/build")
	if not refs_to_push:
		return []
	return ["git", "push", "--atomic", "--force-with-lease=refs/tags/build:" + build, REMOTE, *refs_to_push]


def main() -> None:
	urls = read("git", "remote", "get-url", "--push", "--all", REMOTE).splitlines()
	if len(urls) != 1:
		raise SystemExit("Для сборки нужен единственный адрес отправки github.")
	if urls[0].removesuffix(".git") not in ("https://github.com/" + REPO, "git@github.com:" + REPO):
		raise SystemExit("Проверьте адрес отправки github. Нужен репозиторий " + REPO)
	sha = read("git", "rev-parse", "HEAD")
	version = parse_version(read("git", "show", "HEAD:scripts/core/defs.gd"))
	refs = {}
	for line in read("git", "ls-remote", "--tags", urls[0]).splitlines():
		commit, ref = line.split()
		refs[ref.removeprefix("refs/tags/")] = commit
	releases = from_api(json.loads(read("gh", "api", "--paginate", "--slurp",
		f"repos/{REPO}/releases?per_page=100")))
	args = prepare(sha, version, releases, refs)
	if args:
		for arg in args:
			if ":refs/tags/" in arg:
				read("git", "cat-file", "-e", arg.split(":")[0] + "^{commit}")
		print(shlex.join(args))
	if not args or not args[-1].endswith(":refs/tags/build"):
		print("Тег build уже на этом коммите. Для повторной сборки запустите Actions с тега build вручную.")


if __name__ == "__main__":
	main()
