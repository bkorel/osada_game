#!/bin/bash
# На одноразовом Linux-раннере создаём чистый AVD под каждый размер окна.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${ANDROID_HOME:?}" "${RUNNER_TEMP:?}"
export PATH="$ANDROID_HOME/emulator:$ANDROID_HOME/platform-tools:$ANDROID_HOME/cmdline-tools/latest/bin:$PATH"
case "$1" in
	phone) profile=pixel_7; width=720; height=1560; density=320 ;;
	tablet) profile=pixel_tablet; width=1280; height=800; density=160 ;;
	*) echo 'Ожидается phone или tablet' >&2; exit 1 ;;
esac
# Виртуальные дисплеи 780 × 360 dp и 1280 × 800 dp. В обоих случаях
# запускаем один и тот же подписанный APK с x86_64 и arm64-v8a.
export ANDROID_AVD_HOME="$RUNNER_TEMP/osada-$1"
mkdir -p "$ANDROID_AVD_HOME" build/evidence
# В образе API 37 для x86_64 системная служба падает при установке APK.
image='system-images;android-35;google_apis;x86_64'
sdkmanager --install 'platform-tools' 'emulator' "$image"
echo no | avdmanager create avd --name osada --package "$image" --device "$profile"
ini="$ANDROID_AVD_HOME/osada.avd/config.ini"
test -s "$ini"
sed -i -E '/^(hw.lcd.(width|height|density)|hw.ramSize|skin.name|skin.path|hw.initialOrientation|showDeviceFrame)[[:space:]]*=/d' "$ini"
cat >> "$ini" <<EOF
hw.lcd.width=$width
hw.lcd.height=$height
hw.lcd.density=$density
hw.ramSize=4096
skin.name=${width}x${height}
skin.path=_no_skin
showDeviceFrame=no
EOF
serial=emulator-5554
emulator -accel-check
adb start-server
# На SwiftShader отправка первого кадра Godot в очередь Vulkan падает
# ещё до появления меню. Для того же APK и рендера Mobile используем Mesa.
# На Linux одного выбора GPU недостаточно для доступа гостевой системы к Vulkan.
emulator -avd osada -port 5554 -feature Vulkan -gpu lavapipe -no-window -no-snapshot -no-boot-anim -no-audio -no-metrics \
	-camera-back none -camera-front none >build/evidence/emulator.log 2>&1 &
pid=$!
trap 'kill "$pid" 2>/dev/null || true' EXIT
for _ in $(seq 1 120); do
	if ! kill -0 "$pid"; then tail -40 build/evidence/emulator.log; exit 1; fi
	if [ "$(adb -s "$serial" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r' || true)" = 1 ]; then
		adb -s "$serial" shell wm size | grep -F "${width}x${height}"
		adb -s "$serial" shell wm density | grep -F "$density"
		adb -s "$serial" shell getprop ro.hardware.vulkan
		# Тестовый телефон держим горизонтально. Часть образов игнорирует
		# запрошенный приложением поворот, если датчик остаётся вертикальным.
		if [ "$1" = phone ]; then adb -s "$serial" shell wm user-rotation lock 1; fi
		# Только на одноразовом эмуляторе исключаем сайт обновлений из проверки.
		adb -s "$serial" shell svc wifi disable
		adb -s "$serial" shell svc data disable
		if ! python3 tools/native_smoke.py build/android/Osada.apk --emulator "$serial"; then
			# Даже если приложение закрылось до pidof, оставляем причину сбоя.
			adb -s "$serial" logcat -d -b crash >build/evidence/crash.log || true
			adb -s "$serial" logcat -d -s godot Godot AndroidRuntime >build/evidence/startup.log || true
			adb -s "$serial" exec-out screencap -p >build/evidence/stopped.png || true
			exit 1
		fi
		exit 0
	fi
	sleep 2
done
tail -40 build/evidence/emulator.log
echo 'Android не загрузился за 4 минуты' >&2
exit 1
