#!/usr/bin/env python3
"""Проверки уже экспортированной игры. На Android касаемся экрана через ADB."""
from __future__ import annotations

import argparse
from pathlib import Path
import re
import struct
import subprocess
import tempfile
import time
import xml.etree.ElementTree as ET

from release_plan import parse_version

PACKAGE = "com.bkorel.osada"
ERRORS = re.compile(r"SCRIPT ERROR|godot\s*: ERROR:|Parse Error:|Failed to load script|FATAL EXCEPTION|Fatal signal|ANR in com\.bkorel\.osada")
NIGHT = re.compile(r"NETTEST режим=solo .*героев=1 врагов=[1-9]\d* солдат=[1-9]\d* фаза=night день=3 .*мой_герой=есть")


def desktop(executable: Path) -> None:
	# У Windows-приложения без консоли проверяем лог Godot. Одного кода 0
	# недостаточно: движок может продолжить работу после ошибки GDScript.
	with tempfile.TemporaryDirectory() as tmp:
		log = Path(tmp, "night.log")
		cmd = [str(executable.resolve()), "--headless", "--audio-driver", "Dummy",
		       "--log-file", log.as_posix(), "--fixed-fps", "30", "--quit-after", "600",
		       "--", "solo", "seed=7", "day=3", "night", "army2", "gfx=low", "nettest"]
		p = subprocess.run(cmd, timeout=180, capture_output=True, cwd=tmp)
		output = (p.stdout + p.stderr).decode("utf-8", "replace")
		if log.exists():
			output += "\n" + log.read_text(encoding="utf-8", errors="replace")
		ok = NIGHT.search(output)
		if p.returncode or ERRORS.search(output) or not ok:
			raise SystemExit("Сборка не запустила третью ночь в проверке\n" + output[-4000:])
		print(ok.group(0))


def android(apk: Path, serial: str, evidence: Path) -> None:
	if not re.fullmatch("emulator-[0-9]+", serial):
		raise SystemExit("Для прогонов CI нужен отдельный эмулятор")
	version = parse_version(Path("scripts/core/defs.gd").read_text(encoding="utf-8"))
	evidence.mkdir(parents=True, exist_ok=True)

	def adb(*args: str, timeout: int = 25) -> bytes:
		return subprocess.check_output(["adb", "-s", serial, *args], timeout=timeout)

	def shell(*args: str, timeout: int = 25) -> str:
		return adb("shell", *args, timeout=timeout).decode("utf-8", "replace").strip()

	def launch() -> str:
		result = shell("am", "start", "-W", "-a", "android.intent.action.MAIN",
		               "-c", "android.intent.category.LAUNCHER", "-p", PACKAGE, timeout=90)
		if "Error:" in result:
			raise SystemExit(result)
		return shell("pidof", "-s", PACKAGE)

	def dismiss_immersive() -> None:
		# Android перехватывает первый тап, пока открыта подсказка о полном экране.
		# Закрываем только её кнопку System UI, независимо от языка Android.
		if "ImmersiveModeConfirmation" not in shell("dumpsys", "window", "windows"):
			return
		path = "/data/local/tmp/osada-screen.xml"
		shell("uiautomator", "dump", path)
		xml = shell("cat", path)
		shell("rm", "-f", path)
		if "immersive_cling" in xml:
			for node in ET.fromstring(xml).iter("node"):
				if node.get("package") not in ("com.android.systemui", "android"):
					continue
				if node.get("resource-id") not in ("com.android.systemui:id/ok", "android:id/ok"):
					continue
				left, top, right, bottom = map(int, re.findall(r"\d+", node.get("bounds", "")))
				shell("input", "tap", str((left + right) // 2), str((top + bottom) // 2))
				time.sleep(1)
				print("Закрыли системную подсказку о полном экране")
				return
		raise SystemExit("Системная подсказка Android закрывает меню")

	def frame(name: str) -> tuple[int, int]:
		# logcat может опередить вывод первого кадра на программном GPU.
		for _ in range(15):
			png = adb("exec-out", "screencap", "-p")
			if len(png) >= 16000:
				break
			time.sleep(1)
		(evidence / (name + ".png")).write_bytes(png)
		if not png.startswith(b"\x89PNG\r\n\x1a\n") or len(png) < 16000:
			raise SystemExit("Пустой экран Android — " + name)
		width, height = struct.unpack(">II", png[16:24])
		if width <= height:
			raise SystemExit("Ожидалась горизонтальная игра")
		print(f"{name} {width} × {height}")
		return width, height

	def wait(marker: str, button: str = "", occurrence: int = 1) -> None:
		deadline = time.monotonic() + 180
		while time.monotonic() < deadline:
			logs = adb("logcat", "-d", "--pid=" + pid).decode("utf-8", "replace")
			(evidence / "game.log").write_text(logs, encoding="utf-8")
			if ERRORS.search(logs) or shell("pidof", "-s", PACKAGE) != pid:
				raise SystemExit("Ошибка игры или перезапуск процесса во время " + marker)
			matches = re.findall(r"\b" + re.escape(marker) + r"(?![\d.])", logs)
			tap = re.search(r"\b" + button + r"\s+(\d+)\s+(\d+)\b", logs) if button else None
			if len(matches) >= occurrence and (not button or tap):
				time.sleep(2)
				if button == "OSADA_TAP_SOLO":
					dismiss_immersive()
				size = frame(marker.split()[0] + (f"-{occurrence}" if occurrence > 1 else ""))
				if tap:
					x, y = map(int, tap.groups())
					if not (0 < x < size[0] and 0 < y < size[1]):
						raise SystemExit("Кнопка вне экрана — " + button)
					print(f"{button} {x} {y}")
					shell("input", "tap", str(x), str(y))
				return
			time.sleep(2)
		raise SystemExit("Не дождались " + (button or marker))

	if "Success" not in adb("install", "-r", str(apk), timeout=150).decode():
		raise SystemExit("ADB не установил APK")
	shell("wm", "dismiss-keyguard")
	shell("am", "force-stop", PACKAGE)
	pid = launch()
	if not pid.isdecimal():
		raise SystemExit("Не запустилась Осада")
	wait("OSADA_MENU_READY " + version, "OSADA_TAP_SOLO")
	wait("OSADA_TAP_GO", "OSADA_TAP_GO")
	wait("OSADA_SOLO_READY " + version, "OSADA_TAP_PLAN")
	wait("OSADA_PLAN_OPEN")
	shell("input", "keyevent", "KEYCODE_BACK")
	wait("OSADA_PLAN_CLOSED", "OSADA_TAP_PAUSE")
	wait("OSADA_TAP_PAUSE_SETTINGS", "OSADA_TAP_PAUSE_SETTINGS")
	wait("OSADA_TAP_SETTINGS_BACK", "OSADA_TAP_SETTINGS_BACK")
	wait("OSADA_TAP_RESUME", "OSADA_TAP_RESUME")
	wait("OSADA_RESUMED")
	shell("input", "keyevent", "KEYCODE_HOME")
	time.sleep(2)
	if launch() != pid:
		raise SystemExit("При возврате Android заново запустил игру")
	wait("OSADA_TAP_RESUME", "OSADA_TAP_RESUME", 2)
	wait("OSADA_RESUMED", occurrence=2)
	frame("resume")
	logs = adb("logcat", "-d", "--pid=" + pid).decode("utf-8", "replace")
	(evidence / "game.log").write_text(logs, encoding="utf-8")
	if ERRORS.search(logs) or shell("pidof", "-s", PACKAGE) != pid:
		raise SystemExit("Сбой при возврате в игру")
	print("Android — меню, выбор героя, одиночная партия, план, системный возврат, пауза кнопкой, настройки, сворачивание и продолжение OK")


if __name__ == "__main__":
	parser = argparse.ArgumentParser(description=__doc__)
	parser.add_argument("file", type=Path)
	parser.add_argument("--emulator", help="номер эмулятора из adb devices")
	parser.add_argument("--evidence", type=Path, default=Path("build/evidence"))
	options = parser.parse_args()
	if options.emulator:
		android(options.file, options.emulator, options.evidence)
	else:
		desktop(options.file)
