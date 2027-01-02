#!/usr/bin/env python3
"""Перед экспортом Android синхронизировать имя и код версии с Defs."""
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]


def version_code(name: str) -> int:
	match = re.fullmatch(r"(\d{1,4})\.(\d{1,3})\.(\d{1,3})", name)
	if not match:
		raise ValueError("Для Android нужна версия major.minor.patch")
	major, minor, patch = map(int, match.groups())
	code = major * 1_000_000 + minor * 1_000 + patch
	if not 1 <= code <= 2_100_000_000:
		raise ValueError("Номер сборки вне допустимого диапазона")
	return code


def sync() -> None:
	defs = (ROOT / "scripts/core/defs.gd").read_text(encoding="utf-8")
	name = re.search(r'^const VERSION := "([^"]+)"', defs, re.M).group(1)
	code = version_code(name)
	path = ROOT / "export_presets.cfg"
	text = path.read_text(encoding="utf-8")
	start = text.index('platform="Android"')
	end = text.find("\n[preset.", text.index(".options]", start))
	end = end if end >= 0 else len(text)
	part = text[start:end]
	for key, value in (("code", str(code)), ("name", f'"{name}"')):
		part, n = re.subn(rf"^version/{key}=.*$", f"version/{key}={value}", part, flags=re.M)
		if n != 1:
			raise ValueError(f"Проверьте version/{key} в пресете Android")
	new_text = text[:start] + part + text[end:]
	if new_text != text:
		path.write_text(new_text, encoding="utf-8")
	print(f"Android {name} ({code})")


if __name__ == "__main__":
	sync()
