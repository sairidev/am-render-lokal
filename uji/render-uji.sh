#!/usr/bin/env bash
# Render adegan uji dengan AmRender lalu simpan frame 0, 15, 29 sebagai PNG.
# Pakai: render-uji.sh <folder-AbsentMotion> <folder-keluar>
#   <folder-AbsentMotion> berisi lib/app/*.jar dan lib/app/resources.
#   Java 21+ diambil dari $JAVA_HOME, atau dari PATH. Opsi tambahan JVM lewat $JAVA_OPSI (mis. -Xmx768m).
# Hasil: <keluar>/f00.png f15.png f29.png, waktu.txt (detik per frame), log.txt.
set -euo pipefail

AM=$(cd "$1" && pwd)
KELUAR=$(mkdir -p "$2" && cd "$2" && pwd)
DI_SINI=$(cd "$(dirname "$0")" && pwd)
AKAR=$(cd "$DI_SINI/.." && pwd)
APP="$AM/lib/app"

if [ -n "${JAVA_HOME:-}" ]; then JAVA="$JAVA_HOME/bin/java"; JAVAC="$JAVA_HOME/bin/javac"; else JAVA=java; JAVAC=javac; fi
# $AM_JAVA: java yang dipakai untuk render (mis. runtime di dalam bundel); javac tetap dari JDK.
JAVA=${AM_JAVA:-$JAVA}
[ -d "$APP/resources" ] || { echo "GAGAL: $APP/resources tidak ada" >&2; exit 1; }

FRAME=$(mktemp -d)
if [ -n "${AMRENDER_KELAS:-}" ]; then
  # folder berisi AmRender.class yang sudah dikompilasi (untuk mesin tanpa JDK)
  KELAS=$(cd "$AMRENDER_KELAS" && pwd)
  trap 'rm -rf "$FRAME"' EXIT
else
  KELAS=$(mktemp -d)
  trap 'rm -rf "$KELAS" "$FRAME"' EXIT
  "$JAVAC" -nowarn --release 21 -d "$KELAS" -cp "$APP/*" "$AKAR/AmRender.java"
fi

LEBAR=720; TINGGI=1280; FPS=30; JUMLAH=30
# date +%N tidak ada di macOS: pakai python3 kalau perlu
detik() { case "$(date +%N)" in *N*|"") python3 -c "import time; print(time.time())" ;; *) date +%s.%N ;; esac; }
mulai=$(detik)
set +e
# shellcheck disable=SC2086
"$JAVA" ${JAVA_OPSI:-} -XX:+UseSerialGC -Djava.awt.headless=true \
  -Dcompose.application.resources.dir="$APP/resources" \
  -Dskiko.library.path="$APP" \
  --enable-native-access=ALL-UNNAMED \
  -cp "$KELAS:$APP/*" AmRender "$DI_SINI/adegan.xml" "$FPS" "$LEBAR" "$TINGGI" 0 "$JUMLAH" 2>"$KELUAR/log.txt" \
  | ffmpeg -hide_banner -loglevel error -f rawvideo -pix_fmt bgra -s "${LEBAR}x${TINGGI}" -r "$FPS" -i - \
      -start_number 0 "$FRAME/f%02d.png"
kode=("${PIPESTATUS[@]}")
set -e
selesai=$(detik)

if [ "${kode[0]}" != 0 ] || [ "${kode[1]}" != 0 ]; then
  echo "GAGAL: java=${kode[0]} ffmpeg=${kode[1]}" >&2
  tail -n 30 "$KELUAR/log.txt" >&2
  exit 1
fi
for n in 00 15 29; do
  [ -f "$FRAME/f$n.png" ] || { echo "GAGAL: frame $n tidak ada" >&2; exit 1; }
  cp "$FRAME/f$n.png" "$KELUAR/f$n.png"
done
awk -v a="$mulai" -v b="$selesai" -v n="$JUMLAH" 'BEGIN { printf "%.3f\n", (b - a) / n }' > "$KELUAR/waktu.txt"
grep -E '^(INFO|MIGRASI|SELESAI)' "$KELUAR/log.txt" || true
echo "OK detik/frame=$(cat "$KELUAR/waktu.txt") -> $KELUAR"
