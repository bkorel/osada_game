extends RefCounted
## Только подписанный APK из текущей выкладки. Прочие файлы из патча не извлекаем.
## В памяти держим разницу и небольшой кусок исходного APK.

const APK := "Osada.apk"
const PATCH := "Osada-android.patch"
const DOWNLOAD := "https://github.com/bkorel/osada_game/releases/download/build/"
const OUTPUT := "user://osada-update.apk"
const BASE := "user://osada-base.tmp"
const DELTA := "user://osada-update.patch"
const _MAX_SIZE := 1024 * 1024 * 1024
const _MAX_DIFF := 80 * 1024 * 1024
const _CHUNK := 1024 * 1024
const _PACKAGE := "com.bkorel.osada"


static func digest(asset: Dictionary, name: String, size: int) -> String:
	if size <= 0 or size > _MAX_SIZE or (name == PATCH and size > _MAX_DIFF):
		return ""
	if asset.get("state") != "uploaded" or asset.get("browser_download_url") != DOWNLOAD + name:
		return ""
	var raw: Variant = asset.get("digest")
	if not raw is String or not raw.begins_with("sha256:") or raw.length() != 71:
		return ""
	var sha: String = raw.substr(7).to_lower()
	return sha if sha.is_valid_hex_number(false) and not sha.begins_with("-") and not sha.begins_with("+") else ""


static func version_code(version: String) -> int:
	# Формула tools/android_version.py.
	var parts := version.split(".")
	if parts.size() != 3:
		return 0
	var code := 0
	for i in 3:
		var s := parts[i]
		if s.length() > (4 if i == 0 else 3) or not s.is_valid_int() or s.begins_with("-") or s.begins_with("+"):
			return 0
		code = 1000 * code + int(s)
	return code if code <= 2100000000 else 0


static func _matches(path: String, expected: Dictionary) -> bool:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_length() != expected["size"] or f.get_length() <= 0:
		return false
	f.close()
	return expected.sha256 != "" and FileAccess.get_sha256(path) == expected.sha256


## ZIPReader читает запись целиком. Ограничиваем размер до распаковки по
## центральному каталогу обычного ZIP без комментариев, который пишет make_patch.py.
static func _fits(path: String) -> bool:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_length() < 22:
		return false
	f.seek_end(-22)
	var end := f.get_buffer(22)
	if end.decode_u32(0) != 0x06054b50 or end.decode_u16(10) != 2 or end.decode_u16(20) != 0:
		return false
	var start := end.decode_u32(16)
	if start + end.decode_u32(12) != f.get_length() - 22:
		return false
	f.seek(start)
	var caps := {"manifest.json": 4096, "blobs/0": _MAX_DIFF}
	for i in 2:
		var h := f.get_buffer(46)
		if h.size() != 46 or h.decode_u32(0) != 0x02014b50:
			return false
		var name := f.get_buffer(h.decode_u16(28)).get_string_from_ascii()
		var n := h.decode_u32(24)
		if n == 0 or n > int(caps.get(name, 0)):
			return false
		caps.erase(name)
		f.seek(f.get_position() + h.decode_u16(30) + h.decode_u16(32))
	return caps.is_empty() and f.get_position() == f.get_length() - 22


static func _read_delta(path: String, base: String, target: Dictionary) -> PackedByteArray:
	var empty := PackedByteArray()
	var zip := ZIPReader.new()
	if base == "" or not _fits(path) or zip.open(path) != OK:
		return empty
	var manifest := JSON.new()
	if manifest.parse(zip.read_file("manifest.json").get_string_from_utf8()) != OK or not manifest.data is Dictionary:
		return empty
	var data: Dictionary = manifest.data
	if data.get("format") != "osada-bindiff-1" or data.get("target_size") != target["size"] or data.get("target_sha256") != target.sha256:
		return empty
	var files: Variant = data.get("files")
	if not files is Array or files.size() != 1 or not files[0] is Dictionary:
		return empty
	var item: Dictionary = files[0]
	if item.get("path") != APK or item.get("op") != "diff" or item.get("blob") != "blobs/0":
		return empty
	var old_sha := FileAccess.get_sha256(base)
	if old_sha == "" or data.get("base_sha256") != old_sha:
		return empty
	return zip.read_file("blobs/0")


static func apply_delta(base: String, output: String, blob: PackedByteArray, size: int) -> bool:
	if blob.size() < 6 or blob.slice(0, 5) != "OSDF\u0001".to_utf8_buffer():
		return false
	var src := FileAccess.open(base, FileAccess.READ)
	if src == null or output == base:
		return false
	var dst := FileAccess.open(output, FileAccess.WRITE)
	if dst == null:
		return false
	var i := 5
	while i < blob.size():
		var op := blob[i]
		i += 1
		if op == 2:
			return i == blob.size() and dst.get_position() == size and dst.get_error() == OK
		if op == 0 and i + 16 <= blob.size():
			var offset := blob.decode_u64(i)
			var count := blob.decode_u64(i + 8)
			i += 16
			if offset < 0 or count <= 0 or count > src.get_length() - offset or count > size - dst.get_position():
				return false
			src.seek(offset)
			while count > 0:
				var n := mini(count, _CHUNK)
				var bytes := src.get_buffer(n)
				if bytes.size() != n or not dst.store_buffer(bytes):
					return false
				count -= n
		elif op == 1 and i + 4 <= blob.size():
			var count := blob.decode_u32(i)
			i += 4
			if count <= 0 or count > blob.size() - i or count > size - dst.get_position():
				return false
			while count > 0:
				var n := mini(count, _CHUNK)
				if not dst.store_buffer(blob.slice(i, i + n)):
					return false
				i += n
				count -= n
		else:
			return false
	return false


## Godot ограничивает FileAccess каталогами приложения. Android даёт самому
## приложению читать sourceDir через FileInputStream без внешних разрешений.
static func _copy_installed(path: String) -> bool:
	if path == "":
		return false
	var src = JavaClassWrapper.wrap("java.io.FileInputStream").FileInputStream(path)
	if src == null or JavaClassWrapper.get_exception() != null:
		return false
	var dst = JavaClassWrapper.wrap("java.io.FileOutputStream").FileOutputStream(ProjectSettings.globalize_path(BASE))
	if dst == null or JavaClassWrapper.get_exception() != null:
		src.close()
		return false
	var reader = src.getChannel()
	var writer = dst.getChannel()
	var size: int = reader.size()
	var pos := 0
	while pos < size and size <= _MAX_SIZE:
		var count = reader.transferTo(pos, size - pos, writer)
		if count == null or count <= 0 or JavaClassWrapper.get_exception() != null:
			break
		pos += count
	src.close()
	dst.close()
	return pos == size and size > 0 and JavaClassWrapper.get_exception() == null


## В отдельном потоке без доступа к сцене. На телефоне удаляем временную
## копию исходного APK и при ошибке, и до проверки собранного пакета.
static func stage(base: String, output: String, delta: String, target: Dictionary, patch: Dictionary) -> bool:
	if not patch.is_empty():
		if not _matches(delta, patch):
			return false
		var mobile := OS.has_feature("android")
		if mobile:
			base = BASE if _copy_installed(base) else ""
		var blob := _read_delta(delta, base, target)
		var ok := apply_delta(base, output, blob, target["size"])
		if mobile:
			DirAccess.remove_absolute(BASE)
		if not ok:
			return false
	return _matches(output, target)


## JavaClassWrapper отдаёт поля экземпляра через reflection. Прямой вызов
## Field.get здесь перехватил бы Object.get самого Godot.
static func _field(obj: JavaObject, name: String) -> Variant:
	var field = obj.getClass().getField(name)
	if field == null:
		return null
	var klass = JavaClassWrapper.wrap("java.lang.Class")
	var getter = field.getClass().getMethod("get", [klass.forName("java.lang.Object")])
	return getter.invoke(field, [obj]) if getter != null else null


static func installed_path() -> String:
	if not Engine.has_singleton("AndroidRuntime"):
		return ""
	var app = Engine.get_singleton("AndroidRuntime").getActivity()
	if app == null or app.getPackageName() != _PACKAGE:
		return ""
	var source = _field(app.getApplicationInfo(), "sourceDir")
	return source.toString() if source != null and source.toString() == app.getPackageCodePath() else ""


static func _signer(info: JavaObject, modern: bool) -> Variant:
	if modern:
		var signing = _field(info, "signingInfo")
		if signing == null:
			return null
		var signers = signing.getApkContentsSigners()
		return signers[0] if signers is Array and signers.size() == 1 else null
	# Android 7 и 8 ещё не знают SigningInfo.
	var legacy = _field(info, "signatures")
	var array = JavaClassWrapper.wrap("java.lang.reflect.Array")
	return legacy if legacy != null and array.getLength(legacy) == 1 else null


static func _code(info: JavaObject, modern: bool) -> int:
	return info.getLongVersionCode() if modern else info.getClass().getField("versionCode").getInt(info)


static func _valid_package(pm: JavaObject, path: String, version: String) -> bool:
	var modern: bool = JavaClassWrapper.wrap("android.os.Build$VERSION").SDK_INT >= 28
	var flags := 0x08000000 if modern else 0x40 # GET_SIGNING_CERTIFICATES или GET_SIGNATURES
	var old = pm.getPackageInfo(_PACKAGE, flags)
	var fresh = pm.getPackageArchiveInfo(path, flags)
	if old == null or fresh == null or JavaClassWrapper.get_exception() != null:
		return false
	var pkg = _field(fresh, "packageName")
	var name = _field(fresh, "versionName")
	if pkg == null or pkg.toString() != _PACKAGE or name == null or name.toString() != version:
		return false
	var code := version_code(version)
	if code <= _code(old, modern) or code != _code(fresh, modern):
		return false
	var installed = _signer(old, modern)
	var incoming = _signer(fresh, modern)
	return installed != null and incoming != null and JavaClassWrapper.wrap("java.util.Objects").deepEquals(installed, incoming) and JavaClassWrapper.get_exception() == null


## Вызываем только штатный установщик с одноразовым чтением одного файла.
## Разрешение на источник и подтверждение замены запрашивает сама система.
static func install(version: String) -> bool:
	if installed_path() == "":
		return false
	var activity = Engine.get_singleton("AndroidRuntime").getActivity()
	var path := ProjectSettings.globalize_path(OUTPUT)
	if not _valid_package(activity.getPackageManager(), path, version):
		return false
	var provider = JavaClassWrapper.wrap("androidx.core.content.FileProvider")
	var file = JavaClassWrapper.wrap("java.io.File").File(path)
	var uri = provider.getUriForFile(activity, _PACKAGE + ".fileprovider", file)
	if uri == null or JavaClassWrapper.get_exception() != null:
		return false
	var intent = JavaClassWrapper.wrap("android.content.Intent").Intent("android.intent.action.VIEW")
	intent.setDataAndType(uri, "application/vnd.android.package-archive")
	intent.addFlags(1) # FLAG_GRANT_READ_URI_PERMISSION
	activity.startActivity(intent)
	return JavaClassWrapper.get_exception() == null
