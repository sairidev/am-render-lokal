#!/usr/bin/env bash
# Uji ujung agen dengan API palsu (CI Linux x64/arm64, juga bisa di PC):
#   bash uji/uji-agen.sh <folder bundel AbsentMotion> <folder keluar>
# Env: AM_JAVA (java untuk agen + render), PYTHON (bawaan python3).
set -euo pipefail
AM=$(cd "$1" && pwd); KELUAR=$(mkdir -p "$2" && cd "$2" && pwd)
REPO=$(cd "$(dirname "$0")/.." && pwd)
PY=${PYTHON:-python3}
JAVA=${AM_JAVA:-java}
JAVAC=${AM_JAVAC:-javac}

# AKAR seperti hasil pasang: AbsentMotion/, kelas/, am-agen.jar
AKAR="$KELUAR/akar"; rm -rf "$AKAR"; mkdir -p "$AKAR/kelas" "$KELUAR/k"
ln -s "$AM" "$AKAR/AbsentMotion"
app=$(dirname "$(find -L "$AKAR/AbsentMotion" -name 'skiko-awt-*.jar' | head -n 1)")
"$JAVAC" -nowarn --release 21 -d "$AKAR/kelas" -cp "$app/*" "$REPO/AmRender.java"
"$JAVAC" -nowarn --release 21 -d "$KELUAR/k" "$REPO/agen/AmAgen.java"
(cd "$KELUAR/k" && printf 'Main-Class: AmAgen\n' > m.txt && jar cfm "$AKAR/am-agen.jar" m.txt AmAgen*.class)

satu() { # $1 = nama skenario, $2.. = opsi api-palsu
  local nama=$1; shift
  local D="$KELUAR/$nama"; rm -rf "$D"; mkdir -p "$D"
  "$PY" "$REPO/uji/api-palsu.py" --keluar "$D" "$@" > "$D/api.txt" 2>&1 &
  local api=$!
  for _ in $(seq 50); do grep -q '^PORT' "$D/api.txt" 2>/dev/null && break; sleep 0.2; done
  local port; port=$(awk '/^PORT/{print $2}' "$D/api.txt")
  export AM_RUMAH="$D/rumah" AM_AKAR="$AKAR"
  "$JAVA" -jar "$AKAR/am-agen.jar" sambung UJI --api "http://127.0.0.1:$port" --nama uji
  set +e
  timeout 900 "$JAVA" -jar "$AKAR/am-agen.jar" jalan > "$D/agen.txt" 2>&1
  local kode=$?
  set -e
  kill "$api" 2>/dev/null || true
  echo "$nama: agen keluar $kode"
  if [ "$kode" != 3 ]; then tail -n 30 "$D/agen.txt"; exit 1; fi
}

satu biasa
D="$KELUAR/biasa"
ffmpeg -hide_banner -loglevel error -y -i "$D/video-aaaaaaaaaaaaaaaaaaaa.mp4" -vf 'select=eq(n\,15)' -frames:v 1 "$D/f15.png"
ukuran=$(ffprobe -v error -select_streams v:0 -show_entries stream=width,height -of csv=p=0 "$D/video-aaaaaaaaaaaaaaaaaaaa.mp4")
[ "$ukuran" = "720,1280" ] || { echo "ukuran video $ukuran"; exit 1; }
# Acuan = PNG mentah; video agen lewat x264 crf 20 + yuv420p. Acuan sendiri lewat x264 yang sama cuma 31 dB,
# frame yang bergeser 1 cuma ~20 dB. Jadi batas 28: lolos untuk frame yang benar, gagal untuk frame yang salah.
"$PY" "$REPO/uji/banding.py" "$REPO/uji/acuan/f15.png" "$D/f15.png" --min 28
"$PY" - "$D/catatan.json" <<'PY'
import json, sys
c = json.load(open(sys.argv[1]))
assert c['video'] == ['aaaaaaaaaaaaaaaaaaaa'], c['video']
assert any((k.get('detik_per_frame') or 0) > 0 for k in c['kabar']), c['kabar']
print('biasa: video diterima, detik_per_frame', max(k.get('detik_per_frame') or 0 for k in c['kabar']))
PY

satu batal --batal
D="$KELUAR/batal"
"$PY" - "$D/catatan.json" <<'PY'
import json, sys
c = json.load(open(sys.argv[1]))
assert c['video'] == ['bbbbbbbbbbbbbbbbbbbb'], c['video']
assert c['kabar'][0]['job'] == 'aaaaaaaaaaaaaaaaaaaa' and c['kabar'][0]['persen'] == 0, c['kabar'][0]
print('batal: hanya video job B yang diterima')
PY
[ ! -e "$D/video-aaaaaaaaaaaaaaaaaaaa.mp4" ] || { echo "video job A ikut terkirim"; exit 1; }
[ ! -e "$D/rumah/kerja/aaaaaaaaaaaaaaaaaaaa" ] || { echo "folder kerja job A masih ada"; exit 1; }
if pgrep -f 'AmRender adegan.xml' >/dev/null; then echo "proses render masih tersisa"; exit 1; fi
echo "AGEN-OK"
