#!/usr/bin/env bash
# Uji kelayakan render Alight Motion di HP Android (Termux).
#   curl -fsSL https://github.com/sairidev/am-render-lokal/releases/download/v0.0.1-uji/uji-termux.sh | bash
#
# Yang dilakukan: pasang proot-distro + Debian (sekali saja), lalu di dalam Debian pasang ffmpeg,
# unduh bundel AbsentMotion arm64 dari rilis (sha256 diperiksa), render 30 frame adegan uji dengan
# -Xmx768m, lalu bandingkan hasilnya dengan render PC (x64).
# Baris terakhir adalah laporan yang ditempel balik:
#   ARM64-OK detik/frame=<n> rss=<MB> psnr=<n>      atau      ARM64-GAGAL <alasan>
#
# Mode lain (untuk CI): uji-termux.sh --dalam   -> langsung jalankan bagian Debian.
#   $AM_UJI_SUMBER = folder berisi aset rilis (tanpa unduh). $AM_UJI_DIR = folder kerja (bawaan /am-uji).

RILIS="https://github.com/sairidev/am-render-lokal/releases/download/v0.0.1-uji"

gagal() { echo; echo "ARM64-GAGAL $*"; exit 1; }

dalam() {
  set -uo pipefail
  local D=${AM_UJI_DIR:-/am-uji}
  mkdir -p "$D" && cd "$D" || gagal "tidak bisa membuat folder $D"
  [ "$(uname -m)" = aarch64 ] || gagal "bukan arm64 ($(uname -m))"

  echo "== pasang paket Debian (ffmpeg, python3-pil, ...)"
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq >/dev/null || gagal "apt-get update gagal (cek internet)"
  apt-get install -y -qq --no-install-recommends ffmpeg python3-pil curl ca-certificates time unzip \
    libfontconfig1 libfreetype6 >/dev/null || gagal "apt-get install gagal"

  echo "== unduh aset rilis"
  local n
  for n in SHA256SUMS.txt AbsentMotion-5.6.4-linux-arm64.tar.gz AmRender-kelas.zip uji-paket.tar.gz; do
    if [ -n "${AM_UJI_SUMBER:-}" ]; then cp "$AM_UJI_SUMBER/$n" . || gagal "aset $n tidak ada"
    elif [ ! -f "$n" ] || [ "$n" = SHA256SUMS.txt ]; then curl -fsSL -o "$n" "$RILIS/$n" || gagal "unduh $n gagal"
    fi
  done
  grep -E ' (AbsentMotion-5\.6\.4-linux-arm64\.tar\.gz|AmRender-kelas\.zip|uji-paket\.tar\.gz)$' SHA256SUMS.txt | sha256sum -c --quiet - \
    || gagal "sha256 aset tidak cocok"

  rm -rf AbsentMotion kelas uji frame-x64 keluar
  tar -xzf AbsentMotion-5.6.4-linux-arm64.tar.gz || gagal "bongkar bundel gagal"
  mkdir -p kelas && unzip -q -o AmRender-kelas.zip -d kelas || gagal "bongkar AmRender-kelas.zip gagal"
  tar -xzf uji-paket.tar.gz || gagal "bongkar uji-paket gagal"

  echo "== render 30 frame (bisa beberapa menit)"
  local kode
  /usr/bin/time -v -o waktu-v.txt env JAVA_OPSI=-Xmx768m AM_JAVA="$D/AbsentMotion/lib/runtime/bin/java" AMRENDER_KELAS="$D/kelas" \
    bash uji/render-uji.sh AbsentMotion keluar
  kode=$?
  if [ "$kode" != 0 ]; then
    if grep -qE 'signal 9|Killed|java=137' keluar/log.txt waktu-v.txt 2>/dev/null; then
      gagal "proses java dimatikan Android (phantom process killer / RAM habis)"
    fi
    tail -n 15 keluar/log.txt 2>/dev/null
    gagal "render gagal (exit $kode): $(grep -m1 -oE '[A-Za-z]*(Error|Exception)[^ ]*' keluar/log.txt 2>/dev/null || echo lihat log di atas)"
  fi

  local dpf rss psnr
  dpf=$(cat keluar/waktu.txt)
  rss=$(awk -F: '/Maximum resident set size/ { printf "%d", $2 / 1024 }' waktu-v.txt)
  psnr=$(python3 uji/banding.py frame-x64/f15.png keluar/f15.png --min 35) || gagal "gambar beda dari PC ($psnr) detik/frame=$dpf rss=${rss}MB"
  echo
  echo "ARM64-OK detik/frame=$dpf rss=$rss psnr=${psnr#PSNR }"
}

luar() {
  set -uo pipefail
  [ -n "${PREFIX:-}" ] && [ -d "$PREFIX" ] || gagal "jalankan skrip ini di Termux"
  [ "$(uname -m)" = aarch64 ] || gagal "HP ini bukan arm64 ($(uname -m)), belum didukung"
  echo "== pasang proot-distro"
  command -v proot-distro >/dev/null || pkg install -y proot-distro || gagal "pkg install proot-distro gagal"
  if ! proot-distro login debian -- true 2>/dev/null; then
    echo "== pasang Debian (sekali saja, sekitar 100-200 MB)"
    proot-distro install debian || gagal "proot-distro install debian gagal"
  fi
  local K="$HOME/am-uji"
  mkdir -p "$K"
  { declare -f gagal dalam; echo "RILIS='$RILIS'"; echo 'dalam'; } > "$K/dalam.sh"
  proot-distro login debian --bind "$K:/am-uji" -- bash /am-uji/dalam.sh
}

# stdin dialihkan supaya perintah di dalam tidak memakan sisa skrip saat dijalankan lewat "curl | bash"
if [ "${1:-}" = --dalam ]; then dalam </dev/null; else luar </dev/null; fi
