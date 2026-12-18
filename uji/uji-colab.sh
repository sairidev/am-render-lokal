#!/usr/bin/env bash
# Uji colab/jalan.sh (isi sel notebook Colab) dengan API palsu, sebagai root seperti di Colab.
#   bash uji/uji-colab.sh <folder aset rilis lokal, hasil bangun/rilis.sh>
# "Google Drive" diganti folder sementara lewat AM_DRIVE; am.sh diambil dari repo lewat AM_SKRIP.
# Baris terakhir: COLAB-OK
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
RIL=$(cd "$1" && pwd)
PY=${PYTHON:-python3}
export HOME=${AM_UJI_HOME:-$(mktemp -d)}
K=$(mktemp -d)
AR="$HOME/.am-render/app/am-render"

"$PY" "$REPO/uji/api-palsu.py" --keluar "$K" > "$K/api.txt" 2>&1 &
api=$!
trap 'kill $api 2>/dev/null || true; [ -x "$AR" ] && "$AR" berhenti >/dev/null 2>&1 || true' EXIT
for _ in $(seq 50); do grep -q '^PORT' "$K/api.txt" 2>/dev/null && break; sleep 0.2; done
port=$(awk '/^PORT/{print $2}' "$K/api.txt")
[ -n "$port" ] || { cat "$K/api.txt"; exit 1; }
export AM_API="http://127.0.0.1:$port" AM_RILIS="file://$RIL"
export AM_DRIVE="$K/drive" AM_SKRIP="$REPO/pasang/am.sh" AM_PANTAU_DETIK=0

echo "== sesi pertama: dengan kode UJI"
set +e
bash "$REPO/colab/jalan.sh" UJI 2>&1 | tee "$K/sesi1.txt"
k=${PIPESTATUS[0]}
set -e
[ "$k" = 0 ] || { echo "jalan.sh sesi pertama keluar $k"; exit 1; }
grep -q '^AM-RENDER-SIAP ' "$K/sesi1.txt" || { echo "sesi pertama tidak siap"; exit 1; }
[ -f "$AM_DRIVE/agen.json" ] || { echo "agen.json tidak tersalin ke Drive"; exit 1; }
cmp -s "$AM_DRIVE/agen.json" "$HOME/.am-render/agen.json" || { echo "agen.json di Drive beda"; exit 1; }
grep -q '^Perangkat: ' "$K/sesi1.txt" || { echo "status tidak dicetak"; exit 1; }

echo "== sesi Colab baru: agen mati, agen.json lokal hilang, tanpa kode"
"$AR" berhenti
rm -f "$HOME/.am-render/agen.json"
set +e
bash "$REPO/colab/jalan.sh" "" 2>&1 | tee "$K/sesi2.txt"
k=${PIPESTATUS[0]}
set -e
[ "$k" = 0 ] || { echo "jalan.sh sesi kedua keluar $k"; exit 1; }
grep -q '^AM-RENDER-SIAP ' "$K/sesi2.txt" || { echo "sesi kedua tidak siap"; exit 1; }
cmp -s "$AM_DRIVE/agen.json" "$HOME/.am-render/agen.json" || { echo "agen.json tidak dipulihkan dari Drive"; exit 1; }
grep -q '"sambung": 1[,}]' "$K/catatan.json" || { echo "sambung dipanggil lagi (perangkat ganda)"; cat "$K/catatan.json"; exit 1; }

echo "== tanpa kode dan Drive kosong: pesan jelas"
"$AR" berhenti
rm -f "$HOME/.am-render/agen.json" "$AM_DRIVE/agen.json"
set +e
bash "$REPO/colab/jalan.sh" "" > "$K/sesi3.txt" 2>&1
k=$?
set -e
cat "$K/sesi3.txt"
[ "$k" != 0 ] || { echo "sesi tanpa kode harusnya gagal"; exit 1; }
grep -q 'AM-RENDER-GAGAL kode perangkat tidak ada' "$K/sesi3.txt" || { echo "pesan kode tidak ada hilang"; exit 1; }
grep -q 'Isi KODE' "$K/sesi3.txt" || { echo "petunjuk isi KODE hilang"; exit 1; }

"$AR" hapus >/dev/null
echo "COLAB-OK"
