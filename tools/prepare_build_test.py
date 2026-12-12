#!/usr/bin/env python3
"""Проверка отправки на временный локальный сервер, без доступа к GitHub."""
import subprocess
import tempfile
from pathlib import Path

from prepare_build import prepare


def check(root: Path) -> None:
	def git(*args: str) -> str:
		return subprocess.check_output(["git", *args], cwd=root, text=True).strip()

	git("init", "--quiet")
	git("init", "--quiet", "--bare", "server.git")
	git("remote", "add", "github", str(root / "server.git"))

	def commit(message: str) -> str:
		git("-c", "user.email=local@test.invalid", "-c", "user.name=Test",
			"-c", "commit.gpgsign=false", "commit", "--quiet", "--allow-empty", "-m", message)
		return git("rev-parse", "HEAD")

	def tags() -> dict:
		return {ref.split("/")[-1]: sha for sha, ref in
			(line.split() for line in git("ls-remote", "--tags", "github").splitlines())}

	def push(args: list, ok: bool = True) -> None:
		assert args[:3] == ["git", "push", "--atomic"] and args[4] == "github"
		r = subprocess.run(args, cwd=root, capture_output=True, text=True)
		assert (r.returncode == 0) == ok, r.stderr

	old = commit("Выпуск")
	push(prepare(old, "0.5.3", [], {}))
	assert tags() == {"build": old}
	releases = [dict(tagName="build", name="0.5.3", databaseId=42, body=f"Собрано из {old}.")]
	assert prepare(old, "0.5.3", releases, tags()) == []
	new = commit("Обновление")
	for version, refs in [("0.5.3", tags()), ("0.5.3.0", tags()), ("0.5.2", tags()),
			("0.5.4", {"0.5.3": new}), ("0.5.4", {"0.5.4": old})]:
		try:
			prepare(new, version, releases, refs)
		except SystemExit:
			continue
		raise AssertionError("Пропущен конфликт версии или номера")
	plan = prepare(new, "0.5.4", releases, tags())
	# Пока шла подготовка, другой отправитель успел передвинуть build.
	race = commit("Параллельная сборка")
	git("push", "--quiet", "--force", "github", race + ":refs/tags/build")
	push(plan, False)
	assert tags() == {"build": race}
	push(prepare(new, "0.5.4", releases, tags()))
	assert tags() == {"build": new, "0.5.3": old}
	assert prepare(new, "0.5.4", releases, tags()) == []
	print("Подготовка сборки на локальном сервере прошла проверку")


if __name__ == "__main__":
	with tempfile.TemporaryDirectory() as tmp:
		check(Path(tmp))
