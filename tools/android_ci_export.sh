#!/bin/bash
# Ветка и PR используют одноразовую подпись. Для build всегда нужен постоянный ключ.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${ANDROID_HOME:?}" "${JAVA_HOME:?}" "${GODOT_BIN:?}" "${RUNNER_TEMP:?}" "${GITHUB_REF:?}"
if [ "$GITHUB_REF" = refs/tags/build ]; then
	# У Bash 3.2 обработчик EXIT может обнулить код ошибки подстановки.
	# Проверяем обязательные секреты до установки обработчика.
	: "${ANDROID_KEYSTORE_BASE64:?нет секрета ANDROID_KEYSTORE_BASE64}"
	: "${ANDROID_KEY_ALIAS:?нет секрета ANDROID_KEY_ALIAS}"
	: "${ANDROID_KEYSTORE_PASSWORD:?нет секрета ANDROID_KEYSTORE_PASSWORD}"
fi
umask 077
key=$(mktemp -d "$RUNNER_TEMP/osada-key.XXXXXX")
trap 'rm -rf "$key"' EXIT
export GODOT_ANDROID_KEYSTORE_RELEASE_PATH="$key/osada.keystore"
if [ "$GITHUB_REF" = refs/tags/build ]; then
	printf '%s' "$ANDROID_KEYSTORE_BASE64" | base64 --decode > "$GODOT_ANDROID_KEYSTORE_RELEASE_PATH"
	export GODOT_ANDROID_KEYSTORE_RELEASE_USER="$ANDROID_KEY_ALIAS"
	export GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD="$ANDROID_KEYSTORE_PASSWORD"
	unset ANDROID_KEYSTORE_BASE64 ANDROID_KEY_ALIAS ANDROID_KEYSTORE_PASSWORD
else
	export GODOT_ANDROID_KEYSTORE_RELEASE_USER=osada-ci
	GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD=$(openssl rand -hex 24)
	export GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD
	keytool -genkeypair -keystore "$GODOT_ANDROID_KEYSTORE_RELEASE_PATH" -storepass:env GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD \
		-alias "$GODOT_ANDROID_KEYSTORE_RELEASE_USER" -keyalg RSA -keysize 2048 -validity 7 -dname "CN=Osada CI" -noprompt
fi

# Сверяем и сам сертификат. Отладочный APK не пройдёт под видом релизного.
keytool -exportcert -keystore "$GODOT_ANDROID_KEYSTORE_RELEASE_PATH" -storepass:env GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD \
	-alias "$GODOT_ANDROID_KEYSTORE_RELEASE_USER" -file "$key/cert.der"
mkdir -p build/android
rm -f build/android/Osada.apk
"$GODOT_BIN" --headless --path . --export-release Android build/android/Osada.apk 2>&1 | tee "$key/export.log"
if grep -E 'SCRIPT ERROR|Parse Error:|ERROR:|Failed to load script' "$key/export.log"; then exit 1; fi
test -s build/android/Osada.apk
unset GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD GODOT_ANDROID_KEYSTORE_RELEASE_USER
version=$(python3 tools/release_plan.py version scripts/core/defs.gd)
python3 tools/check_android_apk.py "$version" build/android/Osada.apk --certificate "$key/cert.der"
