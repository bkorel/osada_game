#!/usr/bin/env python3
"""Проверка подписи и возможности обновить предыдущий Android-пакет."""
from __future__ import annotations

import argparse
import hashlib
import re
import subprocess
from pathlib import Path


def check(apk: str, version: str | None = None, *, ci: bool = False) -> tuple[str, int]:
	if not Path(apk).is_file() or not Path(apk).stat().st_size:
		raise SystemExit("нет APK: " + apk)
	verified = subprocess.check_output(["apksigner", "verify", "--print-certs", apk], text=True, timeout=90)
	# Версия 37 пишет V3.0 Signer, старые — Signer #1. У v2/v3 ключ может повторяться.
	keys = set(re.findall(r"^(?:V[0-9.]+ )?Signer(?: #\d+)?:? certificate SHA-256 digest: ([0-9a-fA-F]{64})$", verified, re.M))
	if len(keys) != 1 or "CN=Android Debug" in verified:
		raise SystemExit("у APK нет единственной подписи выпуска")
	if not ci and "CN=Osada CI" in verified:
		raise SystemExit("временную подпись CI нельзя публиковать")
	info = subprocess.check_output(["aapt2", "dump", "badging", apk], text=True, timeout=60)
	package = re.search(r"^package: name='com\.bkorel\.osada' versionCode='([0-9]+)' versionName='([^']+)'", info, re.M)
	if not package or "application-debuggable" in info:
		raise SystemExit("неверный пакет или отладочный APK")
	if version is not None:
		if package[2] != version:
			raise SystemExit("номер APK расходится с Defs.VERSION")
		abis = re.search(r"^native-code: (.*)$", info, re.M)
		if not abis or not all("'" + arch + "'" in abis[1] for arch in ("arm64-v8a", "x86_64")):
			raise SystemExit("для телефона и эмулятора нужны arm64-v8a и x86_64 в одном APK")
	print(f"Android {package[2]} ({package[1]}) — подпись проверена")
	return keys.pop().lower(), int(package[1])


if __name__ == "__main__":
	parser = argparse.ArgumentParser(description=__doc__)
	parser.add_argument("version")
	parser.add_argument("apk")
	parser.add_argument("previous", nargs="?")
	parser.add_argument("--certificate", type=Path)
	args = parser.parse_args()
	signature, code = check(args.apk, args.version, ci=bool(args.certificate))
	if args.certificate and signature != hashlib.sha256(args.certificate.read_bytes()).hexdigest():
		raise SystemExit("APK подписан другим ключом")
	if args.previous:
		old_signature, old_code = check(args.previous)
		if signature != old_signature or code <= old_code:
			raise SystemExit("APK не обновит старую версию: проверьте сертификат и versionCode")
