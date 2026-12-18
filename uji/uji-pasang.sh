#!/usr/bin/env bash
# Uji ujung skrip pasang (pasang/am.sh + pasang/am-render) dengan API palsu, tanpa server sungguhan.
#   bash uji/uji-pasang.sh <folder aset rilis lokal, hasil bangun/rilis.sh>
# Env:
#   AM_TERMUX=1   uji bagian Debian milik Termux (dijalankan sebagai root di Debian). Pembungkus Termux tidak ada
#                 di sini, jadi agen dinyalakan seperti yang dilakukan pembungkus itu: am-render jalan-ulang di latar.
#   AM_UJI_HOME   HOME untuk uji (bawaan: folder sementara baru).
#   PYTHON        bawaan python3.
# Baris terakhir: PASANG-OK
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
# Debian di proot-distro (HP sungguhan, 2026-12-18) tidak punya /dev/fd: "<(...)" gagal di sana. Tiru itu.
if [ -n "${AM_TERMUX:-}" ] && [ -L /dev/fd ]; then rm -f /dev/fd; fi

echo "== pasang dengan kode UJI (seperti: curl ... | bash -s KODE)"
set +e
bash -s UJI < "$REPO/pasang/am.sh" 2>&1 | tee "$K/pasang1.txt"
set -e
akhir=$(tail -n 1 "$K/pasang1.txt")
if [ -n "${AM_TERMUX:-}" ]; then
  case "$akhir" in "AM-RENDER-DALAM-OK "*) ;; *) echo "baris akhir salah: $akhir"; exit 1 ;; esac
  AM_TERMUX=1 nohup "$AR" jalan-ulang > /dev/null 2>&1 &
else
  case "$akhir" in "AM-RENDER-SIAP "*) ;; *) echo "baris akhir salah: $akhir"; exit 1 ;; esac
  [ -x "$HOME/.local/bin/am-render" ] || { echo "perintah am-render tidak ada di ~/.local/bin"; exit 1; }
fi

echo "== status"
s=""
for _ in $(seq 60); do
  s=$("$AR" status 2>&1 || true)
  case "$s" in *"jalan dan tersambung"*) break ;; esac
  sleep 1
done
echo "$s"
case "$s" in *"jalan dan tersambung"*) ;; *) echo "status tidak tersambung"; tail -n 30 "$HOME/.am-render/log.txt" || true; exit 1 ;; esac

echo "== tunggu video (maks 5 menit)"
for _ in $(seq 300); do grep -q '"video": \["a' "$K/catatan.json" && break; sleep 1; done
grep -q '"video": \["a' "$K/catatan.json" || { echo "video tidak sampai"; tail -n 30 "$HOME/.am-render/log.txt" || true; exit 1; }
ukuran=$(ffprobe -v error -select_streams v:0 -show_entries stream=width,height -of csv=p=0 "$K/video-aaaaaaaaaaaaaaaaaaaa.mp4")
[ "$ukuran" = "720,1280" ] || { echo "ukuran video $ukuran"; exit 1; }
"$AR" log | tail -n 5

echo "== agen berhenti sendiri setelah perangkat dihapus (API menjawab 401)"
for _ in $(seq 30); do "$AR" hidup || break; sleep 1; done
if "$AR" hidup; then echo "agen masih jalan setelah 401"; exit 1; fi

echo "== jalankan lagi tanpa kode: agen.json sah dipakai lagi (sesi Colab baru), tanpa perangkat ganda"
sha_agen=$(sha256sum "$HOME/.am-render/agen.json" | awk '{print $1}')
set +e
bash -s < "$REPO/pasang/am.sh" > "$K/pasang-ulang.txt" 2>&1
set -e
cat "$K/pasang-ulang.txt"
akhir=$(tail -n 1 "$K/pasang-ulang.txt")
if [ -n "${AM_TERMUX:-}" ]; then
  case "$akhir" in "AM-RENDER-DALAM-OK "?*) ;; *) echo "baris akhir tanpa kode salah: $akhir"; exit 1 ;; esac
else
  case "$akhir" in "AM-RENDER-SIAP "?*) ;; *) echo "baris akhir tanpa kode salah: $akhir"; exit 1 ;; esac
fi
[ "$(sha256sum "$HOME/.am-render/agen.json" | awk '{print $1}')" = "$sha_agen" ] || { echo "agen.json berubah"; exit 1; }
grep -q '"sambung": 1[,}]' "$K/catatan.json" || { echo "sambung dipanggil lagi (perangkat ganda)"; cat "$K/catatan.json"; exit 1; }
st=$("$AR" status 2>&1 || true)
case "$st" in "Perangkat: "*) ;; *) echo "status tidak menampilkan perangkat: $st"; exit 1 ;; esac
for _ in $(seq 30); do "$AR" hidup || break; sleep 1; done

echo "== jalankan lagi dengan kode lama masih terisi (sel Colab / perintah yang sama): sambungan lama dipakai, tanpa perangkat ganda"
set +e
bash -s SUDAHDIPAKAI < "$REPO/pasang/am.sh" > "$K/pasang-kode-lama.txt" 2>&1
set -e
cat "$K/pasang-kode-lama.txt"
case "$(tail -n 1 "$K/pasang-kode-lama.txt")" in "AM-RENDER-SIAP "?* | "AM-RENDER-DALAM-OK "?*) ;; *) echo "kode lama + agen.json sah harus tetap siap"; exit 1 ;; esac
grep -q 'kode tidak dipakai' "$K/pasang-kode-lama.txt" || { echo "tidak ada kabar kode tidak dipakai"; exit 1; }
grep -q '"sambung": 1[,}]' "$K/catatan.json" || { echo "sambung dipanggil lagi (perangkat ganda)"; cat "$K/catatan.json"; exit 1; }
for _ in $(seq 30); do "$AR" hidup || break; sleep 1; done

echo "== perangkat dihapus dari panel, jalankan lagi tanpa kode: pesan jelas, bukan SIAP"
touch "$K/dihapus"
set +e
bash -s < "$REPO/pasang/am.sh" > "$K/pasang-dihapus.txt" 2>&1
set -e
cat "$K/pasang-dihapus.txt"
[ "$(tail -n 1 "$K/pasang-dihapus.txt")" = "AM-RENDER-GAGAL Perangkat ini sudah dihapus dari daftar. Minta kode baru (ketik .amsetup di WhatsApp, atau salin dari panel) lalu jalankan lagi dengan kode itu" ] || { echo "pesan perangkat dihapus tidak sesuai"; exit 1; }

echo "== perangkat dihapus + kode salah: gagal sebelum unduhan besar, dengan petunjuk minta kode baru"
set +e
bash -s SALAH < "$REPO/pasang/am.sh" > "$K/pasang2.txt" 2>&1
set -e
cat "$K/pasang2.txt"
[ "$(tail -n 1 "$K/pasang2.txt")" = "AM-RENDER-GAGAL Kode salah atau sudah diganti. Kode berlaku 10 menit dan sekali pakai: minta kode baru (ketik .amsetup di WhatsApp, atau salin dari panel) lalu jalankan lagi. Yang sudah diunduh tidak diunduh ulang" ] || { echo "pesan kode salah tidak sesuai"; exit 1; }
if grep -q 'unduh AbsentMotion\|AbsentMotion sudah terpasang' "$K/pasang2.txt"; then echo "sambung harus dicoba sebelum bundel AbsentMotion"; exit 1; fi

echo "== perangkat dihapus + kode baru: tersambung lagi"
set +e
bash -s UJI < "$REPO/pasang/am.sh" > "$K/pasang-baru.txt" 2>&1
set -e
cat "$K/pasang-baru.txt"
case "$(tail -n 1 "$K/pasang-baru.txt")" in "AM-RENDER-SIAP "?* | "AM-RENDER-DALAM-OK "?*) ;; *) echo "kode baru setelah dihapus harus siap"; exit 1 ;; esac
grep -q '"sambung": 2[,}]' "$K/catatan.json" || { echo "sambung harus dipanggil sekali lagi"; cat "$K/catatan.json"; exit 1; }
for _ in $(seq 30); do "$AR" hidup || break; sleep 1; done
echo "== hapus"
"$AR" hapus
[ ! -e "$HOME/.am-render" ] || { echo "~/.am-render masih ada"; exit 1; }
[ ! -e "$HOME/.local/bin/am-render" ] || { echo "~/.local/bin/am-render masih ada"; exit 1; }

echo "== tanpa kode dan belum pernah tersambung: gagal cepat, tanpa unduh"
set +e
bash -s < "$REPO/pasang/am.sh" > "$K/pasang3.txt" 2>&1
set -e
cat "$K/pasang3.txt"
[ "$(tail -n 1 "$K/pasang3.txt")" = "AM-RENDER-GAGAL kode perangkat tidak ada. Salin perintah lengkap dari panel, atau ketik .amsetup di WhatsApp" ] || { echo "pesan tanpa kode tidak sesuai"; exit 1; }
[ ! -e "$HOME/.am-render" ] || { echo "~/.am-render dibuat padahal tanpa kode"; exit 1; }
echo "PASANG-OK"
