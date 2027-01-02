#!/usr/bin/env python3
"""Бинарная разница файлов установки и архивы, которые ждёт клиент.

Почти весь билд лежит в одном pck (на Windows он внутри exe). Список хешей
файлов тогда почти всегда говорит «заменить всё». Здесь файл сравнивается
по блокам: совпавший кусок копируется из прошлого файла, остальное дописывается.
У Android сравнивается подписанный APK целиком, включая подпись и разметку.

Полный архив:
  Osada-windows.zip — Osada.exe в корне, без установщика.
  Osada-macos.zip — содержимое .app, в корне Contents/, без вложенного Osada.app.
  Osada.apk — подписанный пакет Android. Команда apk СТАРЫЙ НОВЫЙ ПАТЧ.

Патч (.patch) — тоже zip:
  manifest.json: {"format": "osada-bindiff-1", "files": [ ... ]}
  blobs/N — поток операций одного файла.

Поток, little-endian:
  magic b'OSDF\\x01'
  байт 0, затем u64 смещение и u64 длина — скопировать из старого файла
  байт 1, затем u32 длина и байты — дописать новые
  байт 2 — конец

Неизменённый файл в патч не входит. Класть файл на релиз нужно, только если
он меньше половины соответствующего zip или APK: код 0 — патч записан, код 3 — нет.
"""
from __future__ import annotations

import hashlib
import json
import os
import stat
import struct
import sys
import tempfile
import zipfile
from pathlib import Path

BLOCK = 4096
_MOD = 1 << 16
_MAGIC = b"OSDF\x01"
_FORMAT = "osada-bindiff-1"


def half_ok(patch_size: int, zip_size: int) -> bool:
	"""Строго меньше половины. Ровно половина уже не кладётся."""
	return zip_size > 0 and patch_size * 2 < zip_size


def _weak(chunk) -> tuple[int, int]:
	a = 0
	b = 0
	for v in chunk:
		a = (a + v) & 0xFFFF
		b = (b + a) & 0xFFFF
	return a, b


def _roll(a: int, b: int, leave: int, enter: int) -> tuple[int, int]:
	a = (a - leave + enter) % _MOD
	b = (b - BLOCK * leave + a) % _MOD
	return a, b


class _TooBig(Exception):
	pass


def diff_bytes(old: bytes, new: bytes, limit: int | None) -> list | None:
	"""Операции ('C', смещение, длина) и ('I', bytes). None — уже не меньше предела.

	Предел считается по сырым вставкам: pck и exe уже сжаты, второй раз они
	почти не сжимаются. Если вставок набралось на половину zip, патч не победит.
	"""
	if old == new:
		return []
	if len(old) < BLOCK or len(new) < BLOCK:
		if limit is not None and len(new) >= limit:
			return None
		return [("I", new)]

	index: dict[int, list[tuple[int, bytes]]] = {}
	for off in range(0, len(old) - BLOCK + 1, BLOCK):
		chunk = old[off : off + BLOCK]
		a, b = _weak(chunk)
		key = (a << 16) | b
		digest = hashlib.blake2s(chunk, digest_size=16).digest()
		index.setdefault(key, []).append((off, digest))

	mv = memoryview(new)
	ops: list = []
	inserted = 0
	ins_at: int | None = None
	i = 0
	a, b = _weak(mv[:BLOCK])

	def flush(pos: int) -> None:
		nonlocal inserted, ins_at
		if ins_at is None:
			return
		length = pos - ins_at
		ins_at = None
		if length <= 0:
			return
		inserted += length
		if limit is not None and inserted >= limit:
			raise _TooBig()
		ops.append(("I", mv[pos - length : pos].tobytes()))

	try:
		while i + BLOCK <= len(new):
			key = (a << 16) | b
			found = -1
			cands = index.get(key)
			if cands:
				digest = hashlib.blake2s(mv[i : i + BLOCK], digest_size=16).digest()
				for off, dig in cands:
					if dig == digest and old[off : off + BLOCK] == mv[i : i + BLOCK]:
						found = off
						break
			if found < 0:
				if ins_at is None:
					ins_at = i
				elif limit is not None and (i - ins_at) >= 65536 and inserted + (i - ins_at) >= limit:
					raise _TooBig()
				if i + BLOCK < len(new):
					a, b = _roll(a, b, mv[i], mv[i + BLOCK])
				i += 1
				continue
			flush(i)
			n = BLOCK
			end = min(len(new) - i, len(old) - found)
			while n + BLOCK <= end and old[found + n : found + n + BLOCK] == mv[i + n : i + n + BLOCK]:
				n += BLOCK
			while n < end and old[found + n] == mv[i + n]:
				n += 1
			ops.append(("C", found, n))
			i += n
			if i + BLOCK <= len(new):
				a, b = _weak(mv[i : i + BLOCK])
		tail = len(new) - i
		if tail:
			if len(old) >= tail and mv[i:].tobytes() == old[-tail:]:
				flush(i)
				ops.append(("C", len(old) - tail, tail))
			else:
				if ins_at is None:
					ins_at = i
				i = len(new)
				flush(i)
		else:
			flush(i)
	except _TooBig:
		return None
	return ops


def pack_ops(ops: list) -> bytes:
	out = bytearray(_MAGIC)
	for op in ops:
		if op[0] == "C":
			out.append(0)
			out += struct.pack("<QQ", op[1], op[2])
		elif op[0] == "I":
			data = op[1]
			if len(data) > 0xFFFFFFFF:
				raise SystemExit("кусок патча больше 4 ГБ")
			out.append(1)
			out += struct.pack("<I", len(data))
			out += data
		else:
			raise SystemExit("неизвестная операция патча")
	out.append(2)
	return bytes(out)


def apply_ops(old: bytes, blob: bytes) -> bytes:
	if not blob.startswith(_MAGIC):
		raise SystemExit("патч не нашего формата")
	p = len(_MAGIC)
	out = bytearray()
	while p < len(blob):
		tag = blob[p]
		p += 1
		if tag == 2:
			break
		if tag == 0:
			off, ln = struct.unpack_from("<QQ", blob, p)
			p += 16
			if off + ln > len(old):
				raise SystemExit("копия выходит за старый файл")
			out += old[off : off + ln]
		elif tag == 1:
			(ln,) = struct.unpack_from("<I", blob, p)
			p += 4
			out += blob[p : p + ln]
			p += ln
		else:
			raise SystemExit("битый патч")
	return bytes(out)


def encode_file(old: bytes, new: bytes, limit: int | None) -> bytes | None:
	"""Пустая строка байт — файл не менялся. None — патч этого файла уже слишком велик."""
	if old == new:
		return b""
	ops = diff_bytes(old, new, limit)
	if ops is None:
		return None
	blob = pack_ops(ops)
	raw = pack_ops([("I", new)])
	if len(raw) < len(blob):
		blob = raw
	if limit is not None and len(blob) >= limit:
		return None
	return blob


def check_rel(name: str) -> str:
	name = name.replace("\\", "/")
	if name.startswith("/") or name.startswith("../") or "/../" in name or name.endswith("/..") or name == "..":
		raise SystemExit("путь выходит из архива: %s" % name)
	parts = [p for p in name.split("/") if p not in ("", ".")]
	if any(p == ".." for p in parts):
		raise SystemExit("путь выходит из архива: %s" % name)
	return "/".join(parts)


def _zip_info(rel: str, mode: int, symlink: bool) -> zipfile.ZipInfo:
	info = zipfile.ZipInfo(rel)
	# Фиксированная дата: архив одной и той же сборки не пляшет из‑за часов раннера.
	info.date_time = (2026, 1, 1, 0, 0, 0)
	info.compress_type = zipfile.ZIP_DEFLATED
	info.create_system = 3
	info.flag_bits |= 0x800
	kind = 0o120000 if symlink else 0o100000
	info.external_attr = (kind | (mode & 0o777)) << 16
	return info


def _skip_name(name: str) -> bool:
	base = name.rsplit("/", 1)[-1]
	return base.startswith("._") or base == ".DS_Store" or name == "__MACOSX" or name.startswith("__MACOSX/")


def zip_tree(src: str, out_path: str, only: str | None, contents: bool) -> None:
	root = src
	if contents:
		if not os.path.isdir(os.path.join(src, "Contents")):
			raise SystemExit("в .app нет Contents: %s" % src)
	if only:
		path = os.path.join(src, only)
		if not os.path.isfile(path):
			raise SystemExit("нет файла установки %s" % only)
	parent = os.path.dirname(out_path)
	if parent:
		os.makedirs(parent, exist_ok=True)
	with zipfile.ZipFile(out_path, "w") as zf:
		for dirpath, dirnames, names in os.walk(src, followlinks=False):
			dirnames[:] = sorted(d for d in dirnames if d != "__MACOSX" and not d.startswith("._"))
			for name in sorted(names):
				if name.startswith("._") or name == ".DS_Store":
					continue
				path = os.path.join(dirpath, name)
				rel = os.path.relpath(path, root).replace(os.sep, "/")
				rel = check_rel(rel)
				if _skip_name(rel):
					continue
				if only and rel != only:
					continue
				st = os.lstat(path)
				mode = stat.S_IMODE(st.st_mode) or 0o644
				if stat.S_ISLNK(st.st_mode):
					info = _zip_info(rel, mode, True)
					zf.writestr(info, os.readlink(path).encode("utf-8"))
				elif stat.S_ISREG(st.st_mode):
					info = _zip_info(rel, mode, False)
					with open(path, "rb") as f:
						zf.writestr(info, f.read())
	assert_layout(out_path, "app" if contents else ("exe" if only == "Osada.exe" else ""))


def assert_layout(path: str, kind: str) -> None:
	if not kind:
		return
	with zipfile.ZipFile(path) as zf:
		names = [n for n in zf.namelist() if n and not n.endswith("/")]
	if kind == "exe":
		if names != ["Osada.exe"]:
			raise SystemExit("в Windows-архиве должен быть только Osada.exe в корне, сейчас: %s" % names[:8])
	elif kind == "app":
		if not names:
			raise SystemExit("пустой архив macOS")
		for n in names:
			if n == "Osada.app" or n.startswith("Osada.app/") or not n.startswith("Contents/"):
				raise SystemExit("macOS-архив должен начинаться с Contents/, без Osada.app: %s" % n)


def extract_zip(path: str, dest: str) -> None:
	os.makedirs(dest, exist_ok=True)
	with zipfile.ZipFile(path) as zf:
		for info in zf.infolist():
			if not info.filename or info.filename.endswith("/"):
				continue
			rel = check_rel(info.filename)
			if _skip_name(rel):
				continue
			target = os.path.join(dest, *rel.split("/"))
			os.makedirs(os.path.dirname(target), exist_ok=True)
			mode_hi = (info.external_attr >> 16) & 0o170000
			perm = (info.external_attr >> 16) & 0o777
			if mode_hi == 0o120000:
				link = zf.read(info).decode("utf-8")
				if os.path.lexists(target):
					os.remove(target)
				os.symlink(link, target)
			else:
				data = zf.read(info)
				with open(target, "wb") as f:
					f.write(data)
				if perm:
					os.chmod(target, perm)


def _load(root: str) -> dict[str, tuple]:
	found: dict[str, tuple] = {}
	for dirpath, dirnames, names in os.walk(root, followlinks=False):
		dirnames[:] = sorted(d for d in dirnames if d != "__MACOSX" and not d.startswith("._"))
		for name in sorted(names):
			if name.startswith("._") or name == ".DS_Store":
				continue
			path = os.path.join(dirpath, name)
			rel = check_rel(os.path.relpath(path, root).replace(os.sep, "/"))
			if _skip_name(rel):
				continue
			st = os.lstat(path)
			mode = stat.S_IMODE(st.st_mode) or 0o644
			if stat.S_ISLNK(st.st_mode):
				found[rel] = ("link", os.readlink(path), mode)
			elif stat.S_ISREG(st.st_mode):
				with open(path, "rb") as f:
					found[rel] = ("file", f.read(), mode)
	return found


def write_patch(old_root: str, new_root: str, out_path: str, zip_size: int, *, apk: bool = False) -> int:
	old = _load(old_root)
	new = _load(new_root)
	limit = zip_size // 2
	items = []
	blobs: list[tuple[str, bytes]] = []
	remaining = limit
	for name in sorted(set(old) | set(new)):
		o = old.get(name)
		n = new.get(name)
		if n is None:
			items.append({"path": name, "op": "delete"})
			continue
		if n[0] == "link":
			if o is not None and o[0] == "link" and o[1] == n[1] and o[2] == n[2]:
				continue
			items.append({"path": name, "op": "link", "target": n[1], "mode": n[2]})
			continue
		old_bytes = b""
		if o is not None and o[0] == "file":
			if o[1] == n[1] and o[2] == n[2]:
				continue
			if o[1] == n[1]:
				items.append({"path": name, "op": "mode", "mode": n[2]})
				continue
			old_bytes = o[1]
		blob = encode_file(old_bytes, n[1], remaining if remaining > 0 else 0)
		if blob is None:
			print(
				"патч не кладу: разница не меньше половины архива %d" % zip_size,
				file=sys.stderr,
			)
			return 3
		if blob == b"":
			continue
		remaining -= len(blob)
		blob_name = "blobs/%d" % len(blobs)
		blobs.append((blob_name, blob))
		items.append({"path": name, "op": "diff", "blob": blob_name, "mode": n[2]})

	manifest = {"format": _FORMAT, "files": items}
	if apk:
		if not items:
			return 3
		manifest.update(
			base_sha256=hashlib.sha256(old["Osada.apk"][1]).hexdigest(),
			target_sha256=hashlib.sha256(new["Osada.apk"][1]).hexdigest(),
			target_size=zip_size,
		)
	parent = os.path.dirname(out_path)
	if parent:
		os.makedirs(parent, exist_ok=True)
	part = out_path + ".part"
	try:
		with zipfile.ZipFile(part, "w", compression=zipfile.ZIP_DEFLATED) as zf:
			for blob_name, blob in blobs:
				zf.writestr(blob_name, blob)
			zf.writestr("manifest.json", json.dumps(manifest, ensure_ascii=False, indent=2).encode("utf-8"))
		size = os.path.getsize(part)
		if not half_ok(size, zip_size):
			print(
				"патч не кладу: %d байт не меньше половины архива %d" % (size, zip_size),
				file=sys.stderr,
			)
			return 3
		os.replace(part, out_path)
	finally:
		if os.path.exists(part):
			os.remove(part)
	print("патч %s: %d байт, архив %d" % (os.path.basename(out_path), size, zip_size))
	return 0


def apply_patch(old_root: str, patch_path: str, dest: str) -> None:
	old = _load(old_root)
	with zipfile.ZipFile(patch_path) as zf:
		manifest = json.loads(zf.read("manifest.json"))
		if manifest.get("format") != _FORMAT:
			raise SystemExit("чужой формат патча")
		ops = {item["path"]: item for item in manifest["files"]}
	names = set(old)
	for item in ops.values():
		if item["op"] == "delete":
			names.discard(item["path"])
		else:
			names.add(item["path"])
	for name in sorted(names):
		item = ops.get(name)
		if item is not None and item["op"] == "delete":
			continue
		target = os.path.join(dest, *name.split("/"))
		os.makedirs(os.path.dirname(target), exist_ok=True)
		if item is None:
			kind, payload, mode = old[name]
			if kind == "link":
				os.symlink(payload, target)
			else:
				with open(target, "wb") as f:
					f.write(payload)
				os.chmod(target, mode)
			continue
		if item["op"] == "link":
			os.symlink(item["target"], target)
			continue
		if item["op"] == "mode":
			with open(target, "wb") as f:
				f.write(old[name][1])
			os.chmod(target, item["mode"])
			continue
		if item["op"] != "diff":
			raise SystemExit("неизвестная операция %s" % item["op"])
		prev = b""
		if name in old and old[name][0] == "file":
			prev = old[name][1]
		with zipfile.ZipFile(patch_path) as zf:
			data = apply_ops(prev, zf.read(item["blob"]))
		with open(target, "wb") as f:
			f.write(data)
		os.chmod(target, item.get("mode") or 0o644)


def _same_tree(a: str, b: str) -> bool:
	left = _load(a)
	right = _load(b)
	return left == right


def cmd_diff(old_zip: str, new_zip: str, out_path: str) -> int:
	if not os.path.isfile(old_zip):
		print("патч не кладу: нет предыдущего архива %s" % os.path.basename(old_zip), file=sys.stderr)
		return 3
	if not os.path.isfile(new_zip):
		print("нет полного архива %s" % new_zip, file=sys.stderr)
		return 1
	zip_size = os.path.getsize(new_zip)
	with tempfile.TemporaryDirectory() as tmp:
		old_root = os.path.join(tmp, "old")
		new_root = os.path.join(tmp, "new")
		extract_zip(old_zip, old_root)
		extract_zip(new_zip, new_root)
		return write_patch(old_root, new_root, out_path, zip_size)


def cmd_apk(previous: str, current: str, out_path: str) -> int:
	"""Сохраняем оригинальную подпись: распаковка и повторная упаковка APK её нарушат."""
	import shutil

	if not os.path.isfile(current) or not os.path.getsize(current):
		raise SystemExit("нет нового APK")
	if not os.path.isfile(previous) or not os.path.getsize(previous):
		print("патч не кладу: нет предыдущего APK")
		return 3
	with tempfile.TemporaryDirectory() as tmp:
		old = Path(tmp, "old")
		new = Path(tmp, "new")
		for folder, src in [(old, previous), (new, current)]:
			folder.mkdir()
			shutil.copyfile(src, folder / "Osada.apk")
			(folder / "Osada.apk").chmod(0o644)
		patch = str(Path(tmp, "Osada-android.patch"))
		result = write_patch(str(old), str(new), patch, os.path.getsize(current), apk=True)
		if result:
			return result
		restored = Path(tmp, "restored")
		apply_patch(str(old), patch, str(restored))
		if not _same_tree(str(new), str(restored)):
			raise SystemExit("патч Android не восстановил подписанный APK побайтно")
		Path(out_path).parent.mkdir(parents=True, exist_ok=True)
		shutil.move(patch, out_path)
		return 0


def main(argv: list[str]) -> int:
	if not argv or argv[0] in ("-h", "--help"):
		print(__doc__)
		return 0
	if argv[0] == "--self-test":
		return _self_test()
	if argv[0] == "apk":
		if len(argv) != 4:
			raise SystemExit("apk: нужны старый APK, новый APK и путь к патчу")
		return cmd_apk(*argv[1:])
	if argv[0] == "zip":
		src = ""
		out = ""
		only = None
		contents = False
		i = 1
		while i < len(argv):
			if argv[i] == "--from":
				src = argv[i + 1]
				i += 2
			elif argv[i] == "--out":
				out = argv[i + 1]
				i += 2
			elif argv[i] == "--only":
				only = argv[i + 1]
				i += 2
			elif argv[i] == "--contents":
				contents = True
				i += 1
			else:
				raise SystemExit("неизвестный аргумент " + argv[i])
		if not src or not out:
			raise SystemExit("zip: нужны --from и --out")
		zip_tree(src, out, only, contents)
		return 0
	if argv[0] == "diff":
		old_zip = ""
		new_zip = ""
		out = ""
		i = 1
		while i < len(argv):
			if argv[i] == "--old-zip":
				old_zip = argv[i + 1]
				i += 2
			elif argv[i] == "--new-zip":
				new_zip = argv[i + 1]
				i += 2
			elif argv[i] == "--out":
				out = argv[i + 1]
				i += 2
			else:
				raise SystemExit("неизвестный аргумент " + argv[i])
		if not old_zip or not new_zip or not out:
			raise SystemExit("diff: нужны --old-zip, --new-zip и --out")
		return cmd_diff(old_zip, new_zip, out)
	raise SystemExit("неизвестная команда " + argv[0])


def _fail(msg: str) -> None:
	raise SystemExit(msg)


def _self_test() -> int:
	import random
	import shutil
	import subprocess

	# Скользящая сумма должна совпадать с прямой: иначе блоки не находятся.
	rng = random.Random(1)
	sample = bytes(rng.getrandbits(8) for _ in range(5000))
	a, b = _weak(sample[:BLOCK])
	for i in range(1, len(sample) - BLOCK):
		a, b = _roll(a, b, sample[i - 1], sample[i + BLOCK - 1])
		wa, wb = _weak(sample[i : i + BLOCK])
		if (a, b) != (wa, wb):
			_fail("скользящая сумма разъехалась на байте %d" % i)
	print("скользящая сумма совпала")

	if half_ok(49, 100) is not True or half_ok(50, 100) is not False or half_ok(0, 0) is not False:
		_fail("порог половины посчитан неверно")
	print("порог: 49<50 да, 50=50 нет")

	with tempfile.TemporaryDirectory() as tmp:
		old_b = rng.randbytes(180000)
		new_b = bytearray(old_b)
		new_b[4000:4060] = b"x" * 60
		# Сдвиг хвоста: вставка в начале, дальше те же байты.
		shift_old = rng.randbytes(180000)
		shift_new = b"INSERT-30-BYTES-PADDING!!" + shift_old
		other_old = rng.randbytes(80000)
		other_new = rng.randbytes(80000)

		old_apk = Path(tmp, "previous.apk")
		new_apk = Path(tmp, "current.apk")
		delta = Path(tmp, "Osada-android.patch")
		new_apk.write_bytes(new_b)
		for previous in [None, other_old, bytes(new_b)]:
			if previous is not None:
				old_apk.write_bytes(previous)
			if cmd_apk(str(old_apk), str(new_apk), str(delta)) != 3 or delta.exists():
				_fail("пустая, другая или идентичная база не должна публиковать патч APK")
		old_apk.write_bytes(old_b)
		if cmd_apk(str(old_apk), str(new_apk), str(delta)) != 0:
			_fail("нет патча APK")
		with zipfile.ZipFile(delta) as archive:
			manifest = json.loads(archive.read("manifest.json"))
			if manifest != {
				"format": _FORMAT,
				"base_sha256": hashlib.sha256(old_b).hexdigest(),
				"target_sha256": hashlib.sha256(new_b).hexdigest(),
				"target_size": len(new_b),
				"files": [{"path": "Osada.apk", "op": "diff", "blob": "blobs/0", "mode": 0o644}],
			} or apply_ops(old_b, archive.read("blobs/0")) != new_b:
				_fail("неверный манифест или восстановление APK")
		print("метаданные и побайтовое восстановление APK проверены")

		def tree(path: str, exe: bytes, extra: str | None, link: str | None) -> None:
			os.makedirs(os.path.join(path, "Contents", "MacOS"), exist_ok=True)
			exe_path = os.path.join(path, "Osada.exe")
			with open(exe_path, "wb") as f:
				f.write(exe)
			os.chmod(exe_path, 0o755)
			if extra is not None:
				with open(os.path.join(path, "note.txt"), "w", encoding="utf-8") as f:
					f.write(extra)
			if link is not None:
				os.symlink(link, os.path.join(path, "Contents", "MacOS", "alias"))

		old_dir = os.path.join(tmp, "old")
		new_dir = os.path.join(tmp, "new")
		tree(old_dir, old_b, "было", "Osada")
		tree(new_dir, bytes(new_b), None, "Osada2")
		with open(os.path.join(new_dir, "added.txt"), "w", encoding="utf-8") as f:
			f.write("новый")

		old_zip = os.path.join(tmp, "old.zip")
		new_zip = os.path.join(tmp, "new.zip")
		zip_tree(old_dir, old_zip, None, False)
		zip_tree(new_dir, new_zip, None, False)
		patch = os.path.join(tmp, "Osada-windows.patch")
		rc = write_patch(old_dir, new_dir, patch, os.path.getsize(new_zip))
		if rc != 0 or not os.path.isfile(patch):
			_fail("малая правка должна была дать патч")
		got = os.path.getsize(patch)
		full = os.path.getsize(new_zip)
		if not half_ok(got, full):
			_fail("малый патч не меньше половины: %d против %d" % (got, full))
		applied = os.path.join(tmp, "applied")
		apply_patch(old_dir, patch, applied)
		if not _same_tree(applied, new_dir):
			_fail("патч собрался, но дерево не совпало")
		print("малая правка: патч %d, архив %d, дерево совпало" % (got, full))
		border = os.path.join(tmp, "border.patch")
		rc = write_patch(old_dir, new_dir, border, got * 2)
		if rc != 3 or os.path.isfile(border):
			_fail("ровно половина не должна оставлять патч")
		rc = write_patch(old_dir, new_dir, border, got * 2 + 1)
		if rc != 0 or not half_ok(os.path.getsize(border), got * 2 + 1):
			_fail("на байт меньше половины патч должен остаться")
		print("граница половины: равно нет, на байт меньше да")

		# Сдвиг.
		s_old = os.path.join(tmp, "sold")
		s_new = os.path.join(tmp, "snew")
		os.makedirs(s_old)
		os.makedirs(s_new)
		with open(os.path.join(s_old, "Osada.exe"), "wb") as f:
			f.write(shift_old)
		with open(os.path.join(s_new, "Osada.exe"), "wb") as f:
			f.write(shift_new)
		s_old_zip = os.path.join(tmp, "sold.zip")
		s_new_zip = os.path.join(tmp, "snew.zip")
		zip_tree(s_old, s_old_zip, "Osada.exe", False)
		zip_tree(s_new, s_new_zip, "Osada.exe", False)
		s_patch = os.path.join(tmp, "shift.patch")
		rc = cmd_diff(s_old_zip, s_new_zip, s_patch)
		if rc != 0:
			_fail("сдвиг файла должен уложиться в патч, код %d" % rc)
		s_got = os.path.getsize(s_patch)
		s_full = os.path.getsize(s_new_zip)
		applied = os.path.join(tmp, "shift-applied")
		s_ext_old = os.path.join(tmp, "shift-old")
		extract_zip(s_old_zip, s_ext_old)
		apply_patch(s_ext_old, s_patch, applied)
		s_ext_new = os.path.join(tmp, "shift-new")
		extract_zip(s_new_zip, s_ext_new)
		if not _same_tree(applied, s_ext_new):
			_fail("патч сдвига не восстановил файл")
		print("сдвиг: патч %d, архив %d, меньше половины" % (s_got, s_full))

		# Совсем другой файл — патч не кладём.
		o1 = os.path.join(tmp, "r1")
		o2 = os.path.join(tmp, "r2")
		os.makedirs(o1)
		os.makedirs(o2)
		with open(os.path.join(o1, "Osada.exe"), "wb") as f:
			f.write(other_old)
		with open(os.path.join(o2, "Osada.exe"), "wb") as f:
			f.write(other_new)
		z1 = os.path.join(tmp, "r1.zip")
		z2 = os.path.join(tmp, "r2.zip")
		zip_tree(o1, z1, "Osada.exe", False)
		zip_tree(o2, z2, "Osada.exe", False)
		bad = os.path.join(tmp, "no.patch")
		rc = cmd_diff(z1, z2, bad)
		if rc != 3 or os.path.isfile(bad):
			_fail("полный разнобой должен остаться без патча, код %d" % rc)
		print("целиком другое: патч не кладётся, архив %d" % os.path.getsize(z2))

		# Нет прошлого архива.
		rc = cmd_diff(os.path.join(tmp, "missing.zip"), z2, bad)
		if rc != 3:
			_fail("без прошлого архива код должен быть 3")
		print("нет прошлого архива: патч не кладётся")

		# Windows: только exe в корне, установщик рядом не попадает.
		win = os.path.join(tmp, "win")
		os.makedirs(win)
		with open(os.path.join(win, "Osada.exe"), "wb") as f:
			f.write(b"exe-bytes")
		with open(os.path.join(win, "Osada-Setup.exe"), "wb") as f:
			f.write(b"setup")
		win_zip = os.path.join(tmp, "Osada-windows.zip")
		zip_tree(win, win_zip, "Osada.exe", False)
		with zipfile.ZipFile(win_zip) as zf:
			if zf.namelist() != ["Osada.exe"]:
				_fail("в windows zip лишнее: %s" % zf.namelist())
		print("windows zip: в корне только Osada.exe")

		# macOS: Contents/ в корне, без Osada.app. ditto кладёт это внутрь .app.
		app = os.path.join(tmp, "Osada.app")
		os.makedirs(os.path.join(app, "Contents", "MacOS"))
		bin_path = os.path.join(app, "Contents", "MacOS", "Osada")
		with open(bin_path, "wb") as f:
			f.write(b"mac-bin")
		os.chmod(bin_path, 0o755)
		with open(os.path.join(app, "Contents", "Info.plist"), "w", encoding="utf-8") as f:
			f.write("plist")
		os.symlink("Osada", os.path.join(app, "Contents", "MacOS", "alias"))
		mac_zip = os.path.join(tmp, "Osada-macos.zip")
		zip_tree(app, mac_zip, None, True)
		with zipfile.ZipFile(mac_zip) as zf:
			for n in zf.namelist():
				if n.startswith("Osada.app") or not n.startswith("Contents/"):
					_fail("плохой путь mac zip: %s" % n)
			alias = zf.getinfo("Contents/MacOS/alias")
			if not stat.S_ISLNK(alias.external_attr >> 16):
				_fail("симлинк в zip записан как обычный файл")
		print("macos zip: в корне Contents/, симлинк сохранён")
		if shutil.which("ditto"):
			installed = os.path.join(tmp, "Installed.app")
			os.makedirs(installed)
			subprocess.check_call(["ditto", "-x", "-k", mac_zip, installed])
			if os.path.exists(os.path.join(installed, "Osada.app")):
				_fail("ditto вложил Osada.app внутрь .app")
			if not os.path.isfile(os.path.join(installed, "Contents", "MacOS", "Osada")):
				_fail("ditto не положил бинарник в Contents/MacOS")
			if os.readlink(os.path.join(installed, "Contents", "MacOS", "alias")) != "Osada":
				_fail("ditto потерял симлинк")
			print("ditto разложил архив внутрь .app")

		# Чужой путь в старом архиве не распаковываем.
		evil = os.path.join(tmp, "evil.zip")
		with zipfile.ZipFile(evil, "w") as zf:
			zf.writestr("../evil", b"x")
		try:
			extract_zip(evil, os.path.join(tmp, "evil-out"))
		except SystemExit:
			print("путь с .. отклонён")
		else:
			_fail("архив с .. должен быть отвергнут")

	print("ПРОВЕРКА ПАТЧА OK")
	return 0


if __name__ == "__main__":
	sys.exit(main(sys.argv[1:]))
