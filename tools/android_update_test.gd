extends SceneTree
## Локально, без сети и запуска установщика. После импорта под общей блокировкой:
## -s tools/android_update_test.gd -- СТАРЫЙ.apk ПАТЧ НОВЫЙ.apk
## Без путей проверяем только выбор вложений и операции OSDF.

const Update := preload("res://scripts/game_update.gd")
const Android := preload("res://scripts/android_update.gd")

var failed := false


func _check(ok: bool, what: String) -> void:
	if not ok:
		push_error(what)
		failed = true


func _asset(name: String, size: int) -> Dictionary:
	return {"name": name, "state": "uploaded", "size": size, "digest": "sha256:" + "a".repeat(64),
			"browser_download_url": Android.DOWNLOAD + name}


func _selection() -> void:
	var releases := [{"name": "0.8.1"}, {"name": "0.8.0"}]
	var apk := _asset(Android.APK, 100)
	var patch := _asset(Android.PATCH, 49)
	var pick := Update.choose_download([apk, patch], releases, "0.8.0", Android.APK)
	_check(pick.patch and pick.url == patch.browser_download_url, "Не выбрана разница")
	pick = Update.choose_download([apk, patch], releases, "0.7.0", Android.APK)
	_check(not pick.patch and pick.url == apk.browser_download_url, "Пропущена версия")
	patch["size"] = 50
	_check(not Update.choose_download([apk, patch], releases, "0.8.0", Android.APK).patch, "Слишком большой патч")
	patch["size"] = 49
	patch.digest = ""
	_check(Update.choose_download([apk, patch], releases, "0.8.0", Android.APK).url == apk.browser_download_url, "Без хеша разницы нужен APK")
	apk.browser_download_url = "https://example.org/Osada.apk"
	_check(Update.choose_download([apk], releases, "0.8.0", Android.APK).url == "", "Подменён адрес")
	apk = _asset(Android.APK, 100)
	apk.digest = "sha256:" + "z".repeat(64)
	_check(Update.choose_download([apk], releases, "0.8.0", Android.APK).url == "", "Нет хеша APK")
	_check(Android.version_code("0.8.1") == 8001 and Android.version_code("1.0.12") == 1000012, "Неверный код версии")
	for version in ["0.8", "0.8.1.2", "0.1000.1", "-1.1.1", "0.8.+1", "2100.0.1"]:
		_check(Android.version_code(version) == 0, "Принята версия " + version)
	print("Проверен выбор патча, полного APK и отказ от чужого источника")


func _operations(base: String, output: String) -> void:
	var f := FileAccess.open(base, FileAccess.WRITE)
	f.store_string("abc")
	f.close()
	var diff := "OSDF\u0001".to_utf8_buffer()
	diff.resize(22)
	diff[5] = 0
	diff.encode_u64(6, 1)
	diff.encode_u64(14, 2)
	diff.append_array(PackedByteArray([1, 1, 0, 0, 0, 97, 2]))
	_check(Android.apply_delta(base, output, diff, 3) and FileAccess.get_file_as_string(output) == "bca", "Копия и вставка")
	_check(not Android.apply_delta(base, output, diff, 2), "Превышен целевой размер")
	_check(not Android.apply_delta(base, output, diff.slice(0, -1), 3), "Нет конца потока")
	diff.append(1)
	_check(not Android.apply_delta(base, output, diff, 3), "Лишний байт")
	diff.resize(diff.size() - 1)
	diff.encode_u64(14, 3)
	_check(not Android.apply_delta(base, output, diff, 4), "Выход за исходный файл")
	diff.encode_u64(6, -1)
	_check(not Android.apply_delta(base, output, diff, 4), "Отрицательное смещение")
	_check(FileAccess.get_file_as_string(base) == "abc", "Изменился исходник")
	DirAccess.remove_absolute(base)
	print("Проверены границы команд OSDF")


func _metadata(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	return {"size": f.get_length(), "sha256": FileAccess.get_sha256(path)}


func _restore(args: PackedStringArray, output: String) -> void:
	var base := args[0]
	var delta := args[1]
	var apk := args[2]
	var target := _metadata(apk)
	var patch := _metadata(delta)
	var thread := Thread.new()
	_check(thread.start(Android.stage.bind(base, output, delta, target, patch)) == OK, "Не запущен поток")
	_check(thread.wait_to_finish(), "APK не собран")
	_check(FileAccess.get_sha256(output) == target.sha256, "Разные APK")
	print("Патч %d байт, APK %d байт, SHA-256 %s" % [patch["size"], target["size"], FileAccess.get_sha256(output)])
	_check(Android.stage("", output, "", target, {}), "Проверка полного файла")
	_check(not Android.stage(apk, output, delta, target, patch), "Чужая базовая версия")
	patch.sha256 = "0".repeat(64)
	_check(not Android.stage(base, output, delta, target, patch), "Подмена патча")
	target["size"] += 1
	_check(not Android.stage("", output, "", target, {}), "Неверный размер APK")
	target["size"] -= 1
	target.sha256 = "0".repeat(64)
	_check(not Android.stage("", output, "", target, {}), "Подмена APK")
	print("Проверены отказы при подмене базы, разницы и полного APK")


func _initialize() -> void:
	var temp := OS.get_temp_dir().path_join("android-update-%d" % OS.get_process_id())
	var output := temp + ".apk"
	_selection()
	_operations(temp + ".base", output)
	var args := OS.get_cmdline_user_args()
	if args.size() == 3:
		_restore(args, output)
	elif not args.is_empty():
		_check(false, "Нужны пути к старому APK, разнице и новому APK")
	DirAccess.remove_absolute(output)
	print("ANDROID UPDATE FAIL" if failed else "ANDROID UPDATE ok")
	quit(1 if failed else 0)
