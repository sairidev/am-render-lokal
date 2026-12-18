#!/usr/bin/env bash
# Isi sel notebook Google Colab (colab/AmRender.ipynb): pasang am-render lalu pantau statusnya.
#   curl -fsSL https://raw.githubusercontent.com/sairidev/am-render-lokal/main/colab/jalan.sh | bash -s "$KODE"
# Sambungan perangkat (agen.json) disimpan di Google Drive, jadi kode cukup diisi sekali:
# sesi Colab berikutnya tersambung lagi ke perangkat yang sama tanpa kode.
# Env:
#   AM_DRIVE         folder di Drive (bawaan /content/drive/MyDrive/am-render)
#   AM_SKRIP         am.sh lokal (untuk uji); bawaan diunduh dari https://sairihost.com/am
#   AM_PANTAU_DETIK  jeda cetak status (bawaan 30); 0 = cetak sekali lalu keluar (untuk uji)
#   AM_RUMAH         folder data agen (bawaan ~/.am-render), diteruskan ke am.sh
set -o pipefail
KODE=$(printf '%s' "${1:-}" | tr -d '[:space:]')
DRIVE=${AM_DRIVE:-/content/drive/MyDrive/am-render}
RUMAH=${AM_RUMAH:-$HOME/.am-render}
JEDA=${AM_PANTAU_DETIK:-30}

drive_ada() { [ -n "${AM_DRIVE:-}" ] || [ -d /content/drive/MyDrive ]; }

if drive_ada; then
  if [ -f "$DRIVE/agen.json" ]; then
    mkdir -p "$RUMAH" && cp "$DRIVE/agen.json" "$RUMAH/agen.json" && chmod 600 "$RUMAH/agen.json"
    echo "== sambungan lama ditemukan di Google Drive"
  fi
else
  echo "Catatan: Google Drive belum tersambung, jadi kode perlu diisi lagi di setiap sesi Colab."
fi

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
if [ -n "${AM_SKRIP:-}" ]; then
  cp "$AM_SKRIP" "$T/am.sh"
else
  curl -fsSL https://sairihost.com/am -o "$T/am.sh" || { echo "AM-RENDER-GAGAL unduh skrip pasang gagal (cek internet lalu jalankan sel lagi)"; exit 1; }
fi

AM_RUMAH="$RUMAH" bash "$T/am.sh" "$KODE" 2>&1 | tee "$T/hasil.txt"
k=${PIPESTATUS[0]}
if [ "$k" != 0 ]; then
  if grep -q 'kode perangkat tidak ada\|sudah dihapus dari daftar\|Kode salah' "$T/hasil.txt"; then
    # sambungan di Drive sudah mati (perangkat dihapus) atau kodenya salah: jangan dipakai lagi di sesi berikutnya
    grep -q 'sudah dihapus dari daftar' "$T/hasil.txt" && drive_ada && rm -f "$DRIVE/agen.json"
    echo "Isi KODE di atas dengan kode dari pesan bot (ketik .amsetup di WhatsApp), lalu jalankan sel ini lagi."
  fi
  exit "$k"
fi

if drive_ada && [ -f "$RUMAH/agen.json" ]; then
  mkdir -p "$DRIVE" && cp "$RUMAH/agen.json" "$DRIVE/agen.json" && echo "== sambungan disimpan di Google Drive ($DRIVE)"
fi

AR="$RUMAH/app/am-render"
echo "Biarkan sel ini tetap berjalan. Kalau sel dihentikan atau sesi Colab mati, render menunggu sampai sel ini dijalankan lagi."
while :; do
  echo "== status $(date +%H:%M:%S)"
  "$AR" status
  # agen berhenti sendiri kalau perangkat dihapus dari daftar (atau kode owner diganti): jelaskan, lalu selesai
  if ! "$AR" hidup; then
    "$AR" cek >/dev/null 2>&1
    if [ $? = 3 ]; then
      drive_ada && rm -f "$DRIVE/agen.json"
      echo "AM-RENDER-GAGAL Perangkat ini sudah dihapus dari daftar. Isi KODE di atas dengan kode baru dari pesan bot (ketik .amsetup di WhatsApp), lalu jalankan sel ini lagi."
      exit 3
    fi
  fi
  [ "$JEDA" -gt 0 ] 2>/dev/null || break
  sleep "$JEDA"
done
