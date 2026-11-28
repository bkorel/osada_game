extends Node
## Проверка выкладки и подмена папки установки.
## Ходит в сеть только собранная игра: редактор (check.sh, run.sh) сюда не попадает.
## Помощник в репозиторий не входит — пишется во временный каталог в момент обновления.
## Недокачанный архив удаляется и старую игру не трогает.

const _API := "https://api.github.com/repos/bkorel/osada_game/releases/tags/build"
const _ASSET_WIN := "Osada-windows.zip"
const _ASSET_MAC := "Osada-macos.zip"
const FAIL_DOWNLOAD := "Обновление не скачалось"
const FAIL_APPLY := "Не удалось обновить"

# Один запуск — один вопрос. Позже и сцена после партии не спрашивают снова.
static var _done := false

signal offer(version: String, url: String)
signal failed(reason: String)
signal download_ready

var _client: HTTPRequest
var _mode := ""
var _zip := ""
var _cancelled := false
var _closing := false


func start_check() -> void:
	if OS.has_feature("editor") or not OS.has_feature("template"):
		return
	if _done:
		return
	_done = true
	if _asset_name() == "":
		return
	_mode = "check"
	var http := _ensure_client()
	http.timeout = 15.0
	http.accept_gzip = true
	http.body_size_limit = 1024 * 1024
	http.download_file = ""
	var err := http.request(_API, _api_headers())
	if err != OK:
		_mode = ""


func start_download(url: String) -> void:
	if _mode == "file" or _closing:
		return
	if not _url_ok(url):
		failed.emit(FAIL_DOWNLOAD)
		return
	var dir := _install_dir()
	# Игру не закрываем, если в папку установки нечем писать: архив ещё не трогаем.
	if dir == "" or not _can_write(dir):
		failed.emit(FAIL_APPLY)
		return
	_zip = OS.get_temp_dir().path_join("osada-update-%d.zip" % OS.get_process_id())
	_wipe(_zip)
	_cancelled = false
	_mode = "file"
	var http := _ensure_client()
	# Сжатие выключили: иначе размер файла не совпадёт с Content-Length.
	http.timeout = 0.0
	http.accept_gzip = false
	http.body_size_limit = -1
	http.download_file = _zip
	var err := http.request(url, _file_headers())
	if err != OK:
		_mode = ""
		_wipe(_zip)
		failed.emit(FAIL_DOWNLOAD)


func cancel_download() -> void:
	if _closing or _mode != "file":
		return
	_cancelled = true
	_mode = ""
	if _client != null:
		_client.cancel_request()
	_wipe(_zip)


func is_closing() -> bool:
	return _closing


func _ensure_client() -> HTTPRequest:
	if _client != null:
		return _client
	var http := HTTPRequest.new()
	http.use_threads = true
	http.request_completed.connect(_on_http)
	add_child(http)
	_client = http
	return http


func _on_http(result: int, code: int, headers: PackedStringArray, body: PackedByteArray) -> void:
	if _cancelled:
		_wipe(_zip)
		return
	if _mode == "check":
		_mode = ""
		_read_release(result, code, body)
	elif _mode == "file":
		_read_file(result, code, headers)


func _read_release(result: int, code: int, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		return
	var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var data: Dictionary = parsed
	var remote := String(data.get("name", "")).strip_edges()
	if not _release_name_ok(remote):
		return
	if not Defs.version_newer(remote, Defs.VERSION):
		return
	var url := _asset_url(data.get("assets", []))
	if url == "":
		return
	offer.emit(remote, url)


func _read_file(result: int, code: int, headers: PackedStringArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200 or not _length_ok(headers, _zip):
		_mode = ""
		_wipe(_zip)
		failed.emit(FAIL_DOWNLOAD)
		return
	# Дальше «Позже» уже не отменяет: помощник запущен и ждёт конца процесса.
	_closing = true
	if not _spawn_helper():
		_closing = false
		_mode = ""
		_wipe(_zip)
		failed.emit(FAIL_APPLY)
		return
	_mode = ""
	# Дать помощнику войти в ожидание pid, и только потом закрыть игру.
	await get_tree().create_timer(0.4).timeout
	download_ready.emit()


func _asset_url(assets: Variant) -> String:
	if typeof(assets) != TYPE_ARRAY:
		return ""
	var want := _asset_name()
	if want == "":
		return ""
	var list: Array = assets
	for raw in list:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var item: Dictionary = raw
		if String(item.get("name", "")) != want:
			continue
		var url := String(item.get("browser_download_url", ""))
		if _url_ok(url):
			return url
	return ""


func _asset_name() -> String:
	if OS.has_feature("windows"):
		return _ASSET_WIN
	if OS.has_feature("macos"):
		return _ASSET_MAC
	return ""


func _release_name_ok(name: String) -> bool:
	if name == "":
		return false
	var parts := name.split(".")
	if parts.is_empty():
		return false
	for raw in parts:
		var part := String(raw)
		if part == "" or not part.is_valid_int():
			return false
		if part.begins_with("+") or part.begins_with("-"):
			return false
	return true


func _url_ok(url: String) -> bool:
	if not url.begins_with("https://"):
		return false
	return url.find(" ") == -1 and url.find("\n") == -1 and url.find("\r") == -1


func _length_ok(headers: PackedStringArray, path: String) -> bool:
	var expect := _content_length(headers)
	if expect <= 0:
		return false
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var got := f.get_length()
	f.close()
	return got == expect


func _content_length(headers: PackedStringArray) -> int:
	var found := -1
	for raw in headers:
		var line := String(raw).strip_edges()
		var low := line.to_lower()
		if not low.begins_with("content-length:"):
			continue
		var num := line.substr(line.find(":") + 1).strip_edges()
		if num.is_valid_int() and not num.begins_with("+") and not num.begins_with("-"):
			found = int(num)
	return found


func _api_headers() -> PackedStringArray:
	var headers := PackedStringArray()
	headers.append("User-Agent: Osada")
	headers.append("Accept: application/vnd.github+json")
	return headers


func _file_headers() -> PackedStringArray:
	var headers := PackedStringArray()
	headers.append("User-Agent: Osada")
	headers.append("Accept: application/octet-stream")
	return headers


# macOS: каталог .app, не Contents/MacOS. Windows: каталог exe.
func _install_dir() -> String:
	var exe := OS.get_executable_path()
	if OS.has_feature("macos"):
		var dir := exe.get_base_dir()
		for _step in 6:
			if dir.get_file().ends_with(".app"):
				return dir
			var parent := dir.get_base_dir()
			if parent == dir:
				break
			dir = parent
	return exe.get_base_dir()


func _can_write(dir: String) -> bool:
	var probe := dir.path_join(".osada-update-probe")
	var f := FileAccess.open(probe, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string("ok")
	f.close()
	DirAccess.remove_absolute(probe)
	return true


func _spawn_helper() -> bool:
	var pid := OS.get_process_id()
	if pid <= 0 or _zip == "":
		return false
	var install := _install_dir()
	var exe := OS.get_executable_path()
	if install == "" or exe == "":
		return false
	var tmp := OS.get_temp_dir()
	if OS.has_feature("windows"):
		var script := tmp.path_join("osada-update-%d.ps1" % pid)
		if not _write(script, _windows_helper(pid, _zip, install, exe, script)):
			return false
		var ps := _powershell()
		if not FileAccess.file_exists(ps):
			return false
		var args := PackedStringArray()
		args.append("-NoProfile")
		args.append("-ExecutionPolicy")
		args.append("Bypass")
		args.append("-WindowStyle")
		args.append("Hidden")
		args.append("-File")
		args.append(script)
		return OS.create_process(ps, args, false) > 0
	if OS.has_feature("macos"):
		var script := tmp.path_join("osada-update-%d.sh" % pid)
		if not _write(script, _mac_helper(pid, _zip, install, exe, script)):
			return false
		var args := PackedStringArray()
		args.append(script)
		return OS.create_process("/bin/bash", args, false) > 0
	return false


func _powershell() -> String:
	var root := OS.get_environment("SystemRoot")
	if root == "":
		root = "C:/Windows"
	return root.path_join("System32").path_join("WindowsPowerShell").path_join("v1.0").path_join("powershell.exe")


func _windows_helper(pid: int, zip: String, dest: String, exe: String, self_path: String) -> String:
	var lines := PackedStringArray()
	lines.append("$GamePid = %d" % pid)
	lines.append("$ZipPath = %s" % _ps_quote(_win(zip)))
	lines.append("$DestPath = %s" % _ps_quote(_win(dest)))
	lines.append("$ExePath = %s" % _ps_quote(_win(exe)))
	lines.append("$SelfPath = %s" % _ps_quote(_win(self_path)))
	lines.append("while (Get-Process -Id $GamePid -ErrorAction SilentlyContinue) {")
	lines.append("    Start-Sleep -Milliseconds 300")
	lines.append("}")
	lines.append("Start-Sleep -Milliseconds 600")
	lines.append("Add-Type -AssemblyName System.IO.Compression.FileSystem")
	lines.append("function Expand-Osada([string]$From, [string]$To) {")
	lines.append("    $slash = [char]92")
	lines.append("    $root = [System.IO.Path]::GetFullPath($To)")
	lines.append("    if (-not $root.EndsWith($slash)) { $root = $root + $slash }")
	lines.append("    $archive = [System.IO.Compression.ZipFile]::OpenRead($From)")
	lines.append("    try {")
	lines.append("        foreach ($entry in $archive.Entries) {")
	lines.append("            $rel = $entry.FullName.Replace([char]47, $slash)")
	lines.append("            if ($rel -eq '') { continue }")
	lines.append("            $target = [System.IO.Path]::GetFullPath((Join-Path $To $rel))")
	lines.append("            if (-not $target.StartsWith($root, [System.StringComparison]::OrdinalIgnoreCase)) { continue }")
	lines.append("            if ($rel.EndsWith($slash) -or $entry.Name -eq '') {")
	lines.append("                [System.IO.Directory]::CreateDirectory($target) | Out-Null")
	lines.append("                continue")
	lines.append("            }")
	lines.append("            $parent = [System.IO.Path]::GetDirectoryName($target)")
	lines.append("            if ($parent) { [System.IO.Directory]::CreateDirectory($parent) | Out-Null }")
	lines.append("            [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $target, $true)")
	lines.append("        }")
	lines.append("    } finally {")
	lines.append("        $archive.Dispose()")
	lines.append("    }")
	lines.append("}")
	lines.append("for ($attempt = 0; $attempt -lt 25; $attempt++) {")
	lines.append("    try {")
	lines.append("        Expand-Osada $ZipPath $DestPath")
	lines.append("        break")
	lines.append("    } catch {")
	lines.append("        Start-Sleep -Milliseconds 400")
	lines.append("    }")
	lines.append("}")
	lines.append("Remove-Item -LiteralPath $ZipPath -Force -ErrorAction SilentlyContinue")
	lines.append("Start-Process -FilePath $ExePath -WorkingDirectory ([System.IO.Path]::GetDirectoryName($ExePath))")
	lines.append("Remove-Item -LiteralPath $SelfPath -Force -ErrorAction SilentlyContinue")
	return "\r\n".join(lines) + "\r\n"


func _mac_helper(pid: int, zip: String, dest: String, exe: String, self_path: String) -> String:
	var lines := PackedStringArray()
	lines.append("#!/bin/bash")
	lines.append("pid=%d" % pid)
	lines.append("zip=%s" % _sh_quote(zip))
	lines.append("dest=%s" % _sh_quote(dest))
	lines.append("exe=%s" % _sh_quote(exe))
	lines.append("self=%s" % _sh_quote(self_path))
	lines.append("while kill -0 \"$pid\" 2>/dev/null; do")
	lines.append("    sleep 0.3")
	lines.append("done")
	lines.append("sleep 0.6")
	lines.append("ditto -x -k \"$zip\" \"$dest\" || true")
	# Без бита исполнения распакованный .app не откроется, если zip его не сохранил.
	lines.append("chmod +x \"$exe\" 2>/dev/null || true")
	lines.append("rm -f \"$zip\"")
	lines.append("open \"$dest\"")
	lines.append("rm -f \"$self\"")
	return "\n".join(lines) + "\n"


func _win(path: String) -> String:
	return path.replace("/", "\\")


func _ps_quote(s: String) -> String:
	return "'" + s.replace("'", "''") + "'"


func _sh_quote(s: String) -> String:
	return "'" + s.replace("'", "'\\''") + "'"


func _write(path: String, text: String) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(text)
	f.close()
	return true


func _wipe(path: String) -> void:
	if path != "" and FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
