extends Node
## Проверка выкладки и подмена папки установки.
## Ходит в сеть только собранная игра: редактор (check.sh, run.sh) сюда не попадает.
## Список трёх выкладок — текст «что нового» и пункт «Версии». Разбор тела — без сети.
## Патч берётся, только если он меньше половины zip и собран от установленной версии.
## Пока игра жива папку установки не трогаем: exe занят. Патч собирается во временный каталог.
## Помощник в репозиторий не входит — пишется во временный каталог в момент обновления.
## Недокачанный архив удаляется и старую игру не трогает.

## Из этого же текста tools/release_plan.py готовит заметки для GitHub.
const NOTES_VERSION := "0.8.0"
const NOTES_BODY := """За стенами замка

Выстояли двадцать ночей? Победа ваша. Нажмите «Продолжить», чтобы встретить 21-ю ночь. Враги станут многочисленнее и сильнее. За каждые пять дополнительных ночей герой получит ещё одно усиление. Вдвоём решение о продолжении принимает ведущий.

Шесть новых угроз

С восьмой ночи берегитесь батареи. Пока отряд бежит к пушкам, подорвите телегу с ядрами, чтобы сорвать залп. Можно рискнуть и угнать её клавишей E. Каждый доставленный груз ускоряет перезарядку ваших пушек, всего три ступени.

У бронированного слона держитесь сбоку. Он стреляет прямо на ходу. Паучиха опутывает бойцов. Подожгите паутину, чтобы спасти своих. Сколопендра ведёт лютоволков под стеной. Нажмите E у входа в подкоп или у выхода, пока волки не выбрались.

От удара Великого Лича укроет стена. Павшие с красной меткой уже служат ему. Феникс охотится на стрелков и орудия. Разбейте яйцо до возрождения птицы и ищите в пепле перо.

Своя артиллерия

Улучшите мастерскую любым путём. Отбейте станок у охраны разбитой батареи и довезите его во двор. Удерживайте Tab, чтобы выбрать помост во дворе или низкую пушку у ворот. У орудия нажмите E, чтобы стрелять самому, или C, чтобы назначить лучника.

После победы над слоном перенесите медный затвор клавишей B. На помосте он даёт пробивное ядро, у ворот — картечь. В мастерской можно заказать ложную батарею. Зажгите фонарь у южных ворот клавишей E перед первым налётом Феникса. Пять секунд его можно бить мечом.

Вылазки и находки

Откройте дневник клавишей J. В лесу выследите зверя, защитите рощу и верните реликвию к алтарю. За рекой найдите каменщика и решите, что укрепить глиной. В лагере Осаждающих украдите знамя и уведите отряд по ложному следу.

У каждого героя свои находки. Для четвёртой ступени дара кузницы пройдите личное испытание. Перо Феникса даёт другую цель. Спасите троих из паутины, чтобы первый огненный залп лучников каждой ночью помогал пленным.

Днём подберите жетоны павших ветеранов клавишей B и отнесите к колоколу у лазарета до заката. Лич уже не сможет призвать этих бойцов.

Лес, река и ров

С высокого берега лучники и герои с арбалетами бьют дальше. Уступы придётся обходить. В реке видны рыбьи стайки, а после рубки деревьев на полянах остаётся гибкий подлесок. Если разрушите мост Некрополиса, следите за берегом. Скелеты выйдут его чинить.

Первая стена стоит на сухой земле. Следом появится мелководье, затем глубокий ров. Пехота может засыпать узкий переход. Расчистите его днём.

Между штурмами

Место для новой постройки выбираете вы. В одиночной игре можно вернуться к последнему рассвету даже после поражения. Вдвоём для досрочного заката оба героя должны протрубить в рог клавишей Q."""


## Показываем установленную версию даже при первом запуске без сети.
static func installed_history(items: Array) -> String:
	var history := []
	for raw in items:
		if raw is Dictionary and not Defs.versions_match(String(raw.get("name", "")), Defs.VERSION):
			history.append(raw)
	history.append({"name": Defs.VERSION, "body": NOTES_BODY if NOTES_VERSION == Defs.VERSION else ""})
	return versions_text(history, Defs.VERSION).replace("Игроку: ", "• ")


const _Android := preload("res://scripts/android_update.gd")
const _API := "https://api.github.com/repos/bkorel/osada_game/releases/tags/build"
const _LIST_API := "https://api.github.com/repos/bkorel/osada_game/releases?per_page=3"
const _ASSET_WIN := "Osada-windows.zip"
const _ASSET_MAC := "Osada-macos.zip"
const _PATCH_WIN := "Osada-windows.patch"
const _PATCH_MAC := "Osada-macos.patch"
const _PATCH_FORMAT := "osada-bindiff-1"
const _MAGIC := "OSDF"
# Права как в патче: 0644 и маска 0777. Восьмеричный литерал GDScript не принимает.
const _MODE_FILE := 420
const _MODE_MASK := 511
const FAIL_DOWNLOAD := "Обновление не скачалось"
const FAIL_APPLY := "Не удалось обновить"

# Один запуск — один вопрос. Позже и сцена после партии не спрашивают снова.
static var _done := false
# Список живёт вместе с _done: после партии сцена меню собирается заново, узел уже другой.
static var _list_pending := false
static var _list_ok := false
static var _items: Array = []

signal offer(version: String, url: String)
signal failed(reason: String)
signal download_ready
signal releases_ready

var _client: HTTPRequest
var _mode := ""
var _zip := ""
var _cancelled := false
var _closing := false
# Размер выбранного вложения и патч ли это. Content-Length сверяется с этим полем.
var _file_size := 0
var _is_patch := false
var _stage := ""
var _ops := ""
var _apk: Dictionary = {}
var _delta: Dictionary = {}
var _version := ""
var _worker: Thread


func _ready() -> void:
	set_process(false)


func start_check() -> void:
	if OS.has_feature("editor") or not OS.has_feature("template"):
		return
	if _done:
		return
	_done = true
	if OS.has_feature("android"):
		# Остаток прерванного скачивания или файл уже установленной версии.
		_wipe(_Android.BASE)
		_wipe(_Android.DELTA)
		_wipe(_Android.OUTPUT)
	if _asset_name() == "":
		return
	_request_list()


func list_pending() -> bool:
	return _list_pending


func list_ok() -> bool:
	return _list_ok


func release_items() -> Array:
	return _items


func notes_text() -> String:
	return notes_newer(_items, Defs.VERSION)


func _exit_tree() -> void:
	if _worker != null:
		_worker.wait_to_finish()
		_worker = null
		_wipe(_Android.DELTA)
		_wipe(_Android.OUTPUT)
	# Запрос оборвался вместе с узлом — не оставлять «смотрю» следующему меню.
	if _list_pending:
		_list_pending = false


func _request_list() -> void:
	_list_pending = true
	_list_ok = false
	_items = []
	_mode = "list"
	var http := _ensure_client()
	_arm_api(http)
	var err := http.request(_LIST_API, _api_headers())
	if err != OK:
		_list_pending = false
		_mode = ""
		releases_ready.emit()
		_request_tag()


func _request_tag() -> void:
	_mode = "check"
	var http := _ensure_client()
	_arm_api(http)
	var err := http.request(_API, _api_headers())
	if err != OK:
		_mode = ""


func _arm_api(http: HTTPRequest) -> void:
	if OS.has_feature("android"):
		# SHA-256 берём только у API репозитория. Редирект на CDN разрешаем файлу.
		http.max_redirects = 0
	http.timeout = 15.0
	http.accept_gzip = true
	http.body_size_limit = 1024 * 1024
	http.download_file = ""


func start_download(url: String) -> void:
	if _mode in ["file", "verify"] or _closing:
		return
	if not _url_ok(url):
		failed.emit(FAIL_DOWNLOAD)
		return
	if OS.has_feature("android"):
		var picked := _delta if _is_patch else _apk
		if picked.get("url") != url or _apk.is_empty():
			failed.emit(FAIL_DOWNLOAD)
			return
		_zip = _Android.DELTA if _is_patch else _Android.OUTPUT
		_request_file(url)
		return
	var dir := _install_dir()
	# Игру не закрываем, если в папку установки нечем писать: архив ещё не трогаем.
	if dir == "" or not _can_write(dir):
		failed.emit(FAIL_APPLY)
		return
	_zip = OS.get_temp_dir().path_join("osada-update-%d.zip" % OS.get_process_id())
	_request_file(url)


func _request_file(url: String) -> void:
	_wipe(_zip)
	_cancelled = false
	_mode = "file"
	var http := _ensure_client()
	# Сжатие выключили: иначе размер файла не совпадёт с Content-Length.
	http.timeout = 0.0
	http.accept_gzip = false
	if OS.has_feature("android"):
		http.max_redirects = 3
		http.timeout = 600.0
		http.body_size_limit = _file_size
	else:
		http.body_size_limit = -1
	http.download_file = _zip
	var err := http.request(url, _file_headers())
	if err != OK:
		if OS.has_feature("android"):
			_android_failed(FAIL_DOWNLOAD)
			return
		_mode = ""
		_wipe(_zip)
		failed.emit(FAIL_DOWNLOAD)


func cancel_download() -> void:
	if _mode == "verify":
		# Рабочий поток ещё пишет APK. Удаляем его только после окончания записи.
		_cancelled = true
		return
	if _closing or _mode != "file":
		return
	_cancelled = true
	_mode = ""
	if _client != null:
		_client.cancel_request()
	_wipe(_zip)
	_wipe_dir(_stage)
	_wipe(_ops)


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
		_wipe_dir(_stage)
		_wipe(_ops)
		return
	if _mode == "list":
		_mode = ""
		_apply_list(result, code, body)
		_request_tag()
	elif _mode == "check":
		_mode = ""
		_read_release(result, code, body)
	elif _mode == "file":
		_read_file(result, code, headers)


func _apply_list(result: int, code: int, body: PackedByteArray) -> void:
	var ok := result == HTTPRequest.RESULT_SUCCESS and code == 200
	var items: Array = []
	if ok:
		var parsed: Dictionary = parse_release_list(body.get_string_from_utf8())
		ok = bool(parsed.get("ok", false))
		if ok:
			var got: Variant = parsed.get("items", [])
			if typeof(got) == TYPE_ARRAY:
				items = got
			else:
				ok = false
	_list_pending = false
	_list_ok = ok
	if ok:
		_items = items
	else:
		_items = []
	releases_ready.emit()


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
	# Список уже разобран: второй элемент — предыдущая выкладка, как отдал GitHub.
	var picked: Dictionary = choose_download(data.get("assets", []), _items, Defs.VERSION, _asset_name())
	var url := String(picked.get("url", ""))
	if url == "":
		return
	_file_size = int(picked.get("size", 0))
	_is_patch = bool(picked.get("patch", false))
	if _file_size <= 0:
		return
	if OS.has_feature("android"):
		if data.get("tag_name") != "build" or data.get("draft") != false or data.get("prerelease") != false or _Android.version_code(remote) <= 0:
			return
		_apk = _asset_file(data.assets, _Android.APK)
		_delta = _asset_file(data.assets, _Android.PATCH) if _is_patch else {}
		_version = remote
	offer.emit(remote, url)


## Тело ответа GET /releases. Имя выкладки — поле name, текст для игрока — body.
## Один объект (релиз тега) и мусор — не список. В сеть не ходит.
static func parse_release_list(text: String) -> Dictionary:
	# parse, не parse_string: битый ответ не должен печатать ошибку в журнал.
	var json := JSON.new()
	if json.parse(text) != OK:
		return {"ok": false, "items": []}
	var parsed: Variant = json.data
	if typeof(parsed) != TYPE_ARRAY:
		return {"ok": false, "items": []}
	var items: Array = []
	var rows: Array = parsed
	for raw in rows:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var data: Dictionary = raw
		items.append({
			"name": _text_field(data, "name"),
			"body": _text_field(data, "body"),
		})
	return {"ok": true, "items": items}


## Описания выкладок новее local, сначала более новая. Тег релиза сюда не входит.
static func notes_newer(items: Array, local: String) -> String:
	var picked: Array = []
	for raw in items:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var item: Dictionary = raw
		var name := String(item.get("name", "")).strip_edges()
		if Defs.version_newer(name, local):
			picked.append(item)
	return _format_items(_newest_first(picked), local, false)


## Три последние выкладки. Установленная — та, чей name совпал с local.
static func versions_text(items: Array, local: String) -> String:
	var ordered := _newest_first(items)
	var top: Array = []
	var n := ordered.size()
	if n > 3:
		n = 3
	for i in n:
		top.append(ordered[i])
	return _format_items(top, local, true)


## Тело релиза без маркера сборки и старого перечня файлов. Игроку остаются строки «Игроку:».
static func _player_body(body: String) -> String:
	var kept := PackedStringArray()
	for raw in body.split("\n"):
		var line := raw.strip_edges()
		if line.begins_with("Собрано из "):
			continue
		if line.begins_with("Windows:") or line.begins_with("macOS:"):
			continue
		kept.append(raw)
	return "\n".join(kept).strip_edges()


static func _text_field(data: Dictionary, key: String) -> String:
	var v: Variant = data.get(key, "")
	if typeof(v) != TYPE_STRING:
		return ""
	return String(v).strip_edges()


static func _newest_first(items: Array) -> Array:
	var out: Array = []
	for raw in items:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var item: Dictionary = raw
		var at := out.size()
		var name := String(item.get("name", "")).strip_edges()
		for i in out.size():
			var have: Dictionary = out[i]
			if Defs.version_newer(name, String(have.get("name", "")).strip_edges()):
				at = i
				break
		out.insert(at, item)
	return out


static func _format_items(items: Array, local: String, mark: bool) -> String:
	var chunks := PackedStringArray()
	for raw in items:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var item: Dictionary = raw
		var name := String(item.get("name", "")).strip_edges()
		var body := _player_body(String(item.get("body", "")))
		if name == "" and body == "":
			continue
		var head := name
		if mark and Defs.versions_match(name, local):
			head = "✓ " + name
		if body == "":
			chunks.append(head)
		elif head == "":
			chunks.append(body)
		else:
			chunks.append(head + "\n" + body)
	return "\n\n".join(chunks)


func _read_file(result: int, code: int, headers: PackedStringArray) -> void:
	if OS.has_feature("android"):
		if result != HTTPRequest.RESULT_SUCCESS or code != 200 or not _length_ok(headers, _zip):
			_android_failed(FAIL_DOWNLOAD)
			return
		var base := _Android.installed_path() if _is_patch else ""
		_mode = "verify"
		_worker = Thread.new()
		if _worker.start(_Android.stage.bind(base, _Android.OUTPUT, _Android.DELTA, _apk, _delta)) != OK:
			_worker = null
			_android_failed(FAIL_APPLY)
			return
		set_process(true)
		return
	if result != HTTPRequest.RESULT_SUCCESS or code != 200 or not _length_ok(headers, _zip):
		_mode = ""
		_wipe(_zip)
		_wipe_dir(_stage)
		_wipe(_ops)
		failed.emit(FAIL_DOWNLOAD)
		return
	if _is_patch and not _stage_patch():
		return
	# Дальше «Позже» уже не отменяет: помощник запущен и ждёт конца процесса.
	_closing = true
	if not _spawn_helper():
		_closing = false
		_mode = ""
		_wipe(_zip)
		_wipe_dir(_stage)
		_wipe(_ops)
		failed.emit(FAIL_APPLY)
		return
	_mode = ""
	# Дать помощнику войти в ожидание pid, и только потом закрыть игру.
	await get_tree().create_timer(0.4).timeout
	download_ready.emit()


func _process(_dt: float) -> void:
	if _worker == null or _worker.is_alive():
		return
	set_process(false)
	var ok: bool = _worker.wait_to_finish()
	_worker = null
	_mode = ""
	_wipe(_Android.DELTA)
	if _cancelled:
		_wipe(_Android.OUTPUT)
	elif not ok:
		_android_failed(FAIL_APPLY)
	elif not _Android.install(_version):
		# Если сам APK с верным хешем не прошёл проверку подписи или версии,
		# повторная загрузка тех же байтов не поможет.
		_wipe(_Android.OUTPUT)
		failed.emit(FAIL_APPLY)
	else:
		download_ready.emit()


func _android_failed(reason: String) -> void:
	_mode = ""
	_wipe(_Android.DELTA)
	_wipe(_Android.OUTPUT)
	if _is_patch and not _cancelled:
		_is_patch = false
		_delta = {}
		_file_size = _apk["size"]
		start_download(_apk.url)
	else:
		failed.emit(reason)


## Патч или полный zip. url пустой — вопроса нет.
## Патч только когда оба вложения целые, он строго меньше половины и прошлая выкладка равна local.
## Прошлая — второй элемент списка в порядке GitHub, без перестановки через version_newer.
static func choose_download(assets: Variant, releases: Variant, local: String, zip_name: String) -> Dictionary:
	var none := {"url": "", "size": 0, "patch": false}
	var zip := _asset_file(assets, zip_name)
	if not bool(zip.get("ok", false)):
		return none
	var zip_url := String(zip.get("url", ""))
	var zip_size := int(zip.get("size", 0))
	var zip_pick := {"url": zip_url, "size": zip_size, "patch": false}
	var patch := _asset_file(assets, _patch_name_for(zip_name))
	if not bool(patch.get("ok", false)):
		return zip_pick
	var patch_size := int(patch.get("size", 0))
	# Ровно половина уже не патч: 50 при zip 100 остаётся полным архивом.
	if patch_size * 2 >= zip_size:
		return zip_pick
	var prev := _previous_name(releases)
	if not Defs.versions_match(prev, local.strip_edges()):
		return zip_pick
	return {"url": String(patch.get("url", "")), "size": patch_size, "patch": true}


static func _patch_name_for(zip_name: String) -> String:
	if zip_name == _Android.APK:
		return _Android.PATCH
	if zip_name == _ASSET_WIN:
		return _PATCH_WIN
	if zip_name == _ASSET_MAC:
		return _PATCH_MAC
	return ""


static func _asset_file(assets: Variant, want: String) -> Dictionary:
	var none := {"ok": false, "url": "", "size": 0}
	if want == "" or typeof(assets) != TYPE_ARRAY:
		return none
	var list: Array = assets
	for raw in list:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var item: Dictionary = raw
		if String(item.get("name", "")) != want:
			continue
		var url := String(item.get("browser_download_url", ""))
		var size := _whole_size(item.get("size", null))
		if want == _Android.APK or want == _Android.PATCH:
			var sha := _Android.digest(item, want, size)
			if sha == "":
				return none
			return {"ok": true, "url": url, "size": size, "sha256": sha}
		if _url_ok(url) and size > 0:
			return {"ok": true, "url": url, "size": size}
	return none


## Второй элемент, как пришёл список. Нет второго — пусто, и тогда качаем zip.
static func _previous_name(releases: Variant) -> String:
	if typeof(releases) != TYPE_ARRAY:
		return ""
	var list: Array = releases
	if list.size() < 2:
		return ""
	var raw: Variant = list[1]
	if typeof(raw) != TYPE_DICTIONARY:
		return ""
	var data: Dictionary = raw
	return _text_field(data, "name")


## Целое число байт. Дробь, строка, ноль и пусто — не размер вложения.
static func _whole_size(v: Variant) -> int:
	if typeof(v) == TYPE_INT:
		var n: int = v
		if n <= 0:
			return 0
		return n
	if typeof(v) == TYPE_FLOAT:
		var f: float = v
		if not is_finite(f) or f <= 0.0:
			return 0
		var whole := int(f)
		if float(whole) != f or whole <= 0:
			return 0
		return whole
	return 0


func _asset_name() -> String:
	if OS.has_feature("android"):
		return _Android.APK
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


static func _url_ok(url: String) -> bool:
	if not url.begins_with("https://"):
		return false
	return url.find(" ") == -1 and url.find("\n") == -1 and url.find("\r") == -1


func _length_ok(headers: PackedStringArray, path: String) -> bool:
	var expect := _content_length(headers)
	if expect <= 0 or _file_size <= 0 or expect != _file_size:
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
	if _is_patch and (_stage == "" or _ops == ""):
		return false
	var tmp := OS.get_temp_dir()
	if OS.has_feature("windows"):
		var script := tmp.path_join("osada-update-%d.ps1" % pid)
		var win_body := _windows_helper(pid, _zip, install, exe, script)
		if _is_patch:
			win_body = _windows_patch_helper(pid, _zip, install, exe, script, _stage, _ops)
		if not _write(script, win_body):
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
		var mac_body := _mac_helper(pid, _zip, install, exe, script)
		if _is_patch:
			mac_body = _mac_patch_helper(pid, _zip, install, exe, script, _stage, _ops)
		if not _write(script, mac_body):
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


## После выхода копирует собранные файлы и выполняет удаления. Zip патча не распаковывает.
func _windows_patch_helper(pid: int, zip: String, dest: String, exe: String, self_path: String, stage: String, ops: String) -> String:
	var lines := PackedStringArray()
	lines.append("$GamePid = %d" % pid)
	lines.append("$ZipPath = %s" % _ps_quote(_win(zip)))
	lines.append("$DestPath = %s" % _ps_quote(_win(dest)))
	lines.append("$ExePath = %s" % _ps_quote(_win(exe)))
	lines.append("$SelfPath = %s" % _ps_quote(_win(self_path)))
	lines.append("$StagePath = %s" % _ps_quote(_win(stage)))
	lines.append("$OpsPath = %s" % _ps_quote(_win(ops)))
	lines.append("while (Get-Process -Id $GamePid -ErrorAction SilentlyContinue) {")
	lines.append("    Start-Sleep -Milliseconds 300")
	lines.append("}")
	lines.append("Start-Sleep -Milliseconds 600")
	lines.append("function Test-OsadaInside([string]$RootDir, [string]$Target) {")
	lines.append("    $slash = [char]92")
	lines.append("    $root = [System.IO.Path]::GetFullPath($RootDir)")
	lines.append("    if (-not $root.EndsWith($slash)) { $root = $root + $slash }")
	lines.append("    $full = [System.IO.Path]::GetFullPath($Target)")
	lines.append("    return $full.StartsWith($root, [System.StringComparison]::OrdinalIgnoreCase)")
	lines.append("}")
	lines.append("function Apply-OsadaPatch {")
	lines.append("    $slash = [char]92")
	lines.append("    $utf8 = New-Object System.Text.UTF8Encoding $false")
	lines.append("    if (Test-Path -LiteralPath $OpsPath) {")
	lines.append("        foreach ($line in [System.IO.File]::ReadAllLines($OpsPath, $utf8)) {")
	lines.append("            if ($line.StartsWith(\"L`t\")) { throw 'symlink' }")
	lines.append("        }")
	lines.append("    }")
	lines.append("    if ([System.IO.Directory]::Exists($StagePath)) {")
	lines.append("        $from = [System.IO.Path]::GetFullPath($StagePath)")
	lines.append("        if (-not $from.EndsWith($slash)) { $from = $from + $slash }")
	lines.append("        $files = [System.IO.Directory]::GetFiles($from, '*', [System.IO.SearchOption]::AllDirectories)")
	lines.append("        foreach ($file in $files) {")
	lines.append("            $rel = $file.Substring($from.Length)")
	lines.append("            if ($rel -eq '' -or $rel.StartsWith('..') -or $rel.Contains('\\..')) { continue }")
	lines.append("            $target = [System.IO.Path]::GetFullPath((Join-Path $DestPath $rel))")
	lines.append("            if (-not (Test-OsadaInside $DestPath $target)) { continue }")
	lines.append("            $parent = [System.IO.Path]::GetDirectoryName($target)")
	lines.append("            if ($parent) { [System.IO.Directory]::CreateDirectory($parent) | Out-Null }")
	lines.append("            if ([System.IO.File]::Exists($target)) { [System.IO.File]::Delete($target) }")
	lines.append("            [System.IO.File]::Copy($file, $target, $true)")
	lines.append("        }")
	lines.append("    }")
	lines.append("    if (-not (Test-Path -LiteralPath $OpsPath)) { return }")
	lines.append("    foreach ($line in [System.IO.File]::ReadAllLines($OpsPath, $utf8)) {")
	lines.append("        $tab = \"`t\"")
	lines.append("        $bits = $line.Split($tab)")
	lines.append("        if ($bits.Length -lt 2) { continue }")
	lines.append("        $kind = $bits[0]")
	lines.append("        $rel = $bits[1].Replace([char]47, $slash)")
	lines.append("        if ($rel -eq '' -or $rel.StartsWith($slash) -or $rel.StartsWith('..') -or $rel.Contains('\\..') -or $rel.EndsWith('..')) { continue }")
	lines.append("        $target = [System.IO.Path]::GetFullPath((Join-Path $DestPath $rel))")
	lines.append("        if (-not (Test-OsadaInside $DestPath $target)) { continue }")
	lines.append("        if ($kind -eq 'D') {")
	lines.append("            $base = [System.IO.Path]::GetFileName($rel)")
	lines.append("            if ($base.StartsWith('unins000', [System.StringComparison]::OrdinalIgnoreCase)) { continue }")
	lines.append("            if ([System.IO.Directory]::Exists($target)) { continue }")
	lines.append("            if ([System.IO.File]::Exists($target)) { [System.IO.File]::Delete($target) }")
	lines.append("        }")
	lines.append("    }")
	lines.append("}")
	lines.append("for ($attempt = 0; $attempt -lt 25; $attempt++) {")
	lines.append("    try {")
	lines.append("        Apply-OsadaPatch")
	lines.append("        break")
	lines.append("    } catch {")
	lines.append("        Start-Sleep -Milliseconds 400")
	lines.append("    }")
	lines.append("}")
	lines.append("Remove-Item -LiteralPath $StagePath -Recurse -Force -ErrorAction SilentlyContinue")
	lines.append("Remove-Item -LiteralPath $ZipPath -Force -ErrorAction SilentlyContinue")
	lines.append("Remove-Item -LiteralPath $OpsPath -Force -ErrorAction SilentlyContinue")
	lines.append("Start-Process -FilePath $ExePath -WorkingDirectory ([System.IO.Path]::GetDirectoryName($ExePath))")
	lines.append("Remove-Item -LiteralPath $SelfPath -Force -ErrorAction SilentlyContinue")
	return "\r\n".join(lines) + "\r\n"


func _mac_patch_helper(pid: int, zip: String, dest: String, exe: String, self_path: String, stage: String, ops: String) -> String:
	var lines := PackedStringArray()
	lines.append("#!/bin/bash")
	lines.append("pid=%d" % pid)
	lines.append("zip=%s" % _sh_quote(zip))
	lines.append("dest=%s" % _sh_quote(dest))
	lines.append("exe=%s" % _sh_quote(exe))
	lines.append("self=%s" % _sh_quote(self_path))
	lines.append("stage=%s" % _sh_quote(stage))
	lines.append("ops=%s" % _sh_quote(ops))
	lines.append("while kill -0 \"$pid\" 2>/dev/null; do")
	lines.append("    sleep 0.3")
	lines.append("done")
	lines.append("sleep 0.6")
	lines.append("dest=\"${dest%/}\"")
	lines.append("safe_rel() {")
	lines.append("    case \"$1\" in")
	lines.append("        \"\"|/*|../*|*/../*|*/..|..|*\\\\*) return 1 ;;")
	lines.append("        *) return 0 ;;")
	lines.append("    esac")
	lines.append("}")
	# Каталог создаём только после проверки: «..» не должен появиться снаружи.
	lines.append("under_dest() {")
	lines.append("    safe_rel \"$1\" || return 1")
	lines.append("    case \"$dest/$1\" in")
	lines.append("        \"$dest\"/*) return 0 ;;")
	lines.append("        *) return 1 ;;")
	lines.append("    esac")
	lines.append("}")
	lines.append("copy_tree() {")
	lines.append("    [ -d \"$stage\" ] || return 0")
	lines.append("    from=$(cd \"$stage\" && pwd -P) || return 1")
	lines.append("    while IFS= read -r -d '' f; do")
	lines.append("        rel=\"${f#\"$from\"/}\"")
	lines.append("        under_dest \"$rel\" || continue")
	lines.append("        target=\"$dest/$rel\"")
	lines.append("        mkdir -p \"$(dirname \"$target\")\" || return 1")
	lines.append("        rm -f \"$target\"")
	lines.append("        cp -f \"$f\" \"$target\" || return 1")
	lines.append("    done < <(find \"$from\" -type f -print0)")
	lines.append("}")
	lines.append("apply_ops() {")
	lines.append("    [ -f \"$ops\" ] || return 0")
	lines.append("    while IFS= read -r line || [ -n \"$line\" ]; do")
	lines.append("        kind=${line%%$'\\t'*}")
	lines.append("        rest=${line#*$'\\t'}")
	lines.append("        case \"$kind\" in")
	lines.append("            D)")
	lines.append("                rel=$rest")
	lines.append("                under_dest \"$rel\" || continue")
	lines.append("                base=$(basename \"$rel\")")
	lines.append("                low=$(printf '%s' \"$base\" | tr '[:upper:]' '[:lower:]')")
	lines.append("                case \"$low\" in unins000*) continue ;; esac")
	lines.append("                target=\"$dest/$rel\"")
	lines.append("                [ -d \"$target\" ] && continue")
	lines.append("                rm -f \"$target\"")
	lines.append("                ;;")
	lines.append("            L)")
	lines.append("                rel=${rest%%$'\\t'*}")
	lines.append("                link=${rest#*$'\\t'}")
	lines.append("                under_dest \"$rel\" || return 1")
	lines.append("                target=\"$dest/$rel\"")
	lines.append("                mkdir -p \"$(dirname \"$target\")\" || return 1")
	lines.append("                ln -sfn -- \"$link\" \"$target\" || return 1")
	lines.append("                ;;")
	lines.append("            M)")
	lines.append("                rel=${rest%%$'\\t'*}")
	lines.append("                mode=${rest#*$'\\t'}")
	lines.append("                under_dest \"$rel\" || continue")
	lines.append("                case \"$mode\" in ''|*[!0-7]*) continue ;; esac")
	lines.append("                target=\"$dest/$rel\"")
	lines.append("                chmod \"$mode\" \"$target\" 2>/dev/null || true")
	lines.append("                ;;")
	lines.append("        esac")
	lines.append("    done < \"$ops\"")
	lines.append("}")
	lines.append("for attempt in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25; do")
	lines.append("    if copy_tree && apply_ops; then")
	lines.append("        break")
	lines.append("    fi")
	lines.append("    sleep 0.4")
	lines.append("done")
	# Бит исполнения, как у полного архива: zip его мог не сохранить, патч тоже.
	lines.append("chmod +x \"$exe\" 2>/dev/null || true")
	lines.append("rm -rf \"$stage\"")
	lines.append("rm -f \"$zip\" \"$ops\"")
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


## Патч уже на диске. Складываем только новые и изменённые файлы и список удалений.
## Папку установки не трогаем: её перепишет помощник после выхода.
func _stage_patch() -> bool:
	var pid := OS.get_process_id()
	var install := _install_dir()
	if pid <= 0 or install == "":
		_fail_apply()
		return false
	var tmp := OS.get_temp_dir()
	_stage = tmp.path_join("osada-update-%d.d" % pid)
	_ops = tmp.path_join("osada-update-%d.ops" % pid)
	_wipe_dir(_stage)
	_wipe(_ops)
	var applied: Dictionary = apply_patch(install, _zip, _stage, not OS.has_feature("windows"))
	if not bool(applied.get("ok", false)):
		_fail_apply()
		return false
	if not _write(_ops, _ops_text(applied)):
		_fail_apply()
		return false
	return true


func _fail_apply() -> void:
	_mode = ""
	_wipe(_zip)
	_wipe_dir(_stage)
	_wipe(_ops)
	_stage = ""
	_ops = ""
	failed.emit(FAIL_APPLY)


static func _ops_text(applied: Dictionary) -> String:
	var lines := PackedStringArray()
	var deletes: Variant = applied.get("deletes", PackedStringArray())
	if deletes is PackedStringArray:
		var drop: PackedStringArray = deletes
		for rel in drop:
			if _is_unins(rel):
				continue
			lines.append("D\t" + rel)
	var links: Variant = applied.get("links", [])
	if links is Array:
		var link_rows: Array = links
		for raw in link_rows:
			if typeof(raw) != TYPE_DICTIONARY:
				continue
			var link: Dictionary = raw
			lines.append("L\t%s\t%s" % [String(link.get("path", "")), String(link.get("target", ""))])
	var modes: Variant = applied.get("modes", [])
	if modes is Array:
		var mode_rows: Array = modes
		for raw in mode_rows:
			if typeof(raw) != TYPE_DICTIONARY:
				continue
			var mode_item: Dictionary = raw
			lines.append("M\t%s\t%s" % [String(mode_item.get("path", "")), _mode_text(int(mode_item.get("mode", _MODE_FILE)))])
	if lines.is_empty():
		return ""
	return "\n".join(lines) + "\n"


static func _mode_text(mode: int) -> String:
	return "%o" % (mode & _MODE_MASK)


static func _is_unins(rel: String) -> bool:
	return rel.get_file().to_lower().begins_with("unins000")


static func _wipe_dir(path: String) -> void:
	if path == "":
		return
	if not DirAccess.dir_exists_absolute(path):
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
		return
	_wipe_children(path)
	DirAccess.remove_absolute(path)


static func _wipe_children(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	var names := PackedStringArray()
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if name != "." and name != "..":
			names.append(name)
		name = dir.get_next()
	dir.list_dir_end()
	for n in names:
		var sub := path.path_join(n)
		# Ссылку снимаем саму, не заходя по ней наружу.
		if _is_symlink(sub):
			DirAccess.remove_absolute(sub)
		elif DirAccess.dir_exists_absolute(sub):
			_wipe_children(sub)
			DirAccess.remove_absolute(sub)
		else:
			DirAccess.remove_absolute(sub)


## Путь внутри архива. Пустая строка — отказ: «..», абсолютный или после чистки ничего не осталось.
static func check_rel(name: String) -> String:
	var s := name.replace("\\", "/")
	if s.find("\t") != -1 or s.find("\n") != -1 or s.find("\r") != -1:
		return ""
	if s.begins_with("/") or s.begins_with("../") or s.find("/../") != -1 or s.ends_with("/..") or s == "..":
		return ""
	if s.find(":") != -1:
		return ""
	var parts := s.split("/", false)
	var clean := PackedStringArray()
	for part in parts:
		if part == ".":
			continue
		if part == "..":
			return ""
		clean.append(String(part))
	if clean.is_empty():
		return ""
	return "/".join(clean)


## Новый файл из старых байт и блоба. Чужой magic, обрыв и копия за границей — отказ.
static func apply_ops(old: PackedByteArray, blob: PackedByteArray) -> Dictionary:
	var bad := {"ok": false, "data": PackedByteArray()}
	var magic := _MAGIC.to_utf8_buffer()
	magic.append(1)
	if blob.size() < magic.size():
		return bad
	for i in magic.size():
		if int(blob[i]) != int(magic[i]):
			return bad
	var out := PackedByteArray()
	var p := magic.size()
	while p < blob.size():
		var tag := int(blob[p])
		p += 1
		if tag == 2:
			break
		if tag == 0:
			if p + 16 > blob.size():
				return bad
			var off := blob.decode_u64(p)
			var ln := blob.decode_u64(p + 8)
			p += 16
			if off < 0 or ln < 0 or off > old.size() or ln > old.size() - off:
				return bad
			if ln > 0:
				out.append_array(old.slice(off, off + int(ln)))
		elif tag == 1:
			if p + 4 > blob.size():
				return bad
			var n := blob.decode_u32(p)
			p += 4
			if n < 0 or p + n > blob.size():
				return bad
			if n > 0:
				out.append_array(blob.slice(p, p + int(n)))
			p += int(n)
		else:
			return bad
	return {"ok": true, "data": out}


## В dest только новые и изменённые файлы. Удаления — списком, установку не трогаем.
## allow_links выключен на Windows: симлинк в патче тогда провал целиком.
static func apply_patch(old_root: String, patch_path: String, dest: String, allow_links: bool) -> Dictionary:
	var fail := {"ok": false, "deletes": PackedStringArray(), "links": [], "modes": []}
	if old_root == "" or patch_path == "" or dest == "":
		return fail
	var reader := ZIPReader.new()
	if reader.open(patch_path) != OK:
		return fail
	var plan := _plan_patch(reader, old_root, allow_links)
	reader.close()
	if not bool(plan.get("ok", false)):
		return fail
	if not _write_plan(dest, plan):
		_wipe_dir(dest)
		return fail
	return {
		"ok": true,
		"deletes": plan.get("deletes", PackedStringArray()),
		"links": plan.get("links", []),
		"modes": plan.get("modes", []),
	}


static func _plan_patch(reader: ZIPReader, old_root: String, allow_links: bool) -> Dictionary:
	var fail := {"ok": false}
	var names := reader.get_files()
	if not names.has("manifest.json"):
		return fail
	var raw := reader.read_file("manifest.json")
	var json := JSON.new()
	if json.parse(raw.get_string_from_utf8()) != OK:
		return fail
	if typeof(json.data) != TYPE_DICTIONARY:
		return fail
	var manifest: Dictionary = json.data
	if String(manifest.get("format", "")) != _PATCH_FORMAT:
		return fail
	var got: Variant = manifest.get("files", null)
	if typeof(got) != TYPE_ARRAY:
		return fail
	var list: Array = got
	var seen := {}
	var writes: Array = []
	var deletes := PackedStringArray()
	var links: Array = []
	var modes: Array = []
	for raw_item in list:
		if typeof(raw_item) != TYPE_DICTIONARY:
			return fail
		var item: Dictionary = raw_item
		var rel := check_rel(String(item.get("path", "")))
		if rel == "" or seen.has(rel):
			return fail
		seen[rel] = true
		var op := String(item.get("op", ""))
		if op == "delete":
			if not _is_unins(rel):
				deletes.append(rel)
			continue
		if op == "link":
			if not allow_links:
				return fail
			var target := String(item.get("target", ""))
			if target.find("\n") != -1 or target.find("\r") != -1 or target.find("\t") != -1:
				return fail
			links.append({"path": rel, "target": target})
			continue
		if op == "mode":
			var mode_only := _file_mode(item.get("mode", null), -1)
			if mode_only < 0:
				return fail
			if mode_only == 0:
				mode_only = _MODE_FILE
			modes.append({"path": rel, "mode": mode_only})
			continue
		if op != "diff":
			return fail
		var blob_rel := check_rel(String(item.get("blob", "")))
		if blob_rel == "" or not names.has(blob_rel):
			return fail
		var applied: Dictionary = apply_ops(_read_old(old_root, rel), reader.read_file(blob_rel))
		if not bool(applied.get("ok", false)):
			return fail
		var diff_mode := _file_mode(item.get("mode", null), _MODE_FILE)
		if diff_mode < 0:
			return fail
		if diff_mode == 0:
			diff_mode = _MODE_FILE
		var data: Variant = applied.get("data", PackedByteArray())
		if typeof(data) != TYPE_PACKED_BYTE_ARRAY:
			return fail
		var bytes: PackedByteArray = data
		writes.append({"path": rel, "data": bytes, "mode": diff_mode})
		modes.append({"path": rel, "mode": diff_mode})
	return {"ok": true, "writes": writes, "deletes": deletes, "links": links, "modes": modes}


static func _file_mode(v: Variant, fallback: int) -> int:
	if v == null:
		return fallback
	if typeof(v) == TYPE_INT:
		var n: int = v
		if n < 0:
			return -1
		return n & _MODE_MASK
	if typeof(v) == TYPE_FLOAT:
		var f: float = v
		if not is_finite(f) or f < 0.0:
			return -1
		var whole := int(f)
		if float(whole) != f:
			return -1
		return whole & _MODE_MASK
	return -1


static func _read_old(old_root: String, rel: String) -> PackedByteArray:
	var path := _safe_join(old_root, rel)
	if path == "" or _is_symlink(path) or not FileAccess.file_exists(path):
		return PackedByteArray()
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return PackedByteArray()
	var data := f.get_buffer(f.get_length())
	f.close()
	return data


## Симлинк читается как пустой старый файл: блоб для него считался не от байт цели.
static func _is_symlink(path: String) -> bool:
	if path == "" or OS.has_feature("windows"):
		return false
	return OS.execute("/bin/test", ["-L", path]) == 0


static func _safe_join(root: String, rel: String) -> String:
	var clean := check_rel(rel)
	if clean == "" or root == "":
		return ""
	var base := root.replace("\\", "/").simplify_path()
	if base.ends_with("/"):
		base = base.substr(0, base.length() - 1)
	var full := (base + "/" + clean).simplify_path()
	var prefix := base + "/"
	if OS.has_feature("windows"):
		if not full.to_lower().begins_with(prefix.to_lower()):
			return ""
	elif not full.begins_with(prefix):
		return ""
	return full


static func _write_plan(dest: String, plan: Dictionary) -> bool:
	var got: Variant = plan.get("writes", [])
	if typeof(got) != TYPE_ARRAY:
		return false
	var list: Array = got
	if list.is_empty():
		return _ensure_dir(dest)
	if not _ensure_dir(dest):
		return false
	for raw in list:
		if typeof(raw) != TYPE_DICTIONARY:
			return false
		var item: Dictionary = raw
		var target := _safe_join(dest, String(item.get("path", "")))
		if target == "":
			return false
		var data: Variant = item.get("data", PackedByteArray())
		if typeof(data) != TYPE_PACKED_BYTE_ARRAY:
			return false
		var bytes: PackedByteArray = data
		if not _write_bytes(target, bytes):
			return false
	return true


static func _ensure_dir(path: String) -> bool:
	if path == "" :
		return false
	if DirAccess.dir_exists_absolute(path):
		return true
	DirAccess.make_dir_recursive_absolute(path)
	return DirAccess.dir_exists_absolute(path)


static func _write_bytes(path: String, data: PackedByteArray) -> bool:
	var parent := path.get_base_dir()
	if parent != "" and not _ensure_dir(parent):
		return false
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_buffer(data)
	f.close()
	return true
