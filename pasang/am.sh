#!/usr/bin/env bash
# Pasang am-render: render proyek Alight Motion di perangkat sendiri (gratis), tersambung ke SairiHost.
#   curl -fsSL https://sairihost.com/am | bash -s KODE
# Tanpa KODE: dipakai lagi sambungan yang sudah ada (~/.am-render/agen.json), mis. sesi Google Colab baru.
# Untuk Termux (HP Android), Linux x64/arm64, dan Mac. Windows: am.ps1.
# Kode diambil dari panel bot (menu Alight Motion > Render di perangkat sendiri).
# Baris terakhir selalu salah satu dari:
#   AM-RENDER-SIAP <nama perangkat>
#   AM-RENDER-GAGAL <alasan>
# Env (untuk uji): AM_API, AM_RILIS, AM_RESMI (rilis AbsentMotion), AM_TEMURIN (API Adoptium), AM_NAMA, AM_RUMAH.

VERSI=0.2.1
AM_VERSI=5.6.4
RILIS=${AM_RILIS:-https://github.com/sairidev/am-render-lokal/releases/download/v$VERSI}
RESMI=${AM_RESMI:-https://github.com/Comett1225/AbsentMotion/releases/download/v$AM_VERSI}
ADOPTIUM=${AM_TEMURIN:-https://api.adoptium.net/v3/assets/latest/21/hotspot}
API=${AM_API:-https://api.sairihost.com}

gagal() { echo; echo "AM-RENDER-GAGAL $*"; exit 1; }
info() { echo "== $*"; }

hitung_sha() { if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1"; else shasum -a 256 "$1"; fi | awk '{print $1}'; }
sha_di() { awk -v n="$2" '{ f = $2; sub(/^\*/, "", f) } f == n { print $1; exit }' "$1"; }
sudah() { [ -f "$AKAR/.ok/$1" ] && [ "$(cat "$AKAR/.ok/$1")" = "$2" ]; }
tandai() { echo "$2" > "$AKAR/.ok/$1"; }

# ambil URL TUJUAN SHA256: unduh lalu periksa; berkas yang tidak cocok dihapus
ambil() {
  local opsi=-sS
  [ -t 2 ] && opsi=-#
  curl -fL --retry 3 --retry-delay 3 $opsi -o "$2" "$1" || gagal "unduh $(basename "$1") gagal (cek internet lalu ulangi)"
  if [ "$(hitung_sha "$2")" != "$3" ]; then
    rm -f "$2"
    gagal "berkas $(basename "$1") rusak atau berubah (sha256 tidak cocok), ulangi lagi nanti"
  fi
}

# Paket sistem yang dibutuhkan: curl, tar, unzip, ffmpeg (+ pustaka huruf di Linux)
siapkan_alat() {
  local kurang="" ld="" l
  for l in curl tar unzip ffmpeg; do command -v "$l" >/dev/null 2>&1 || kurang="$kurang $l"; done
  if [ "$1" = linux ]; then
    for l in /sbin/ldconfig /usr/sbin/ldconfig; do [ -x "$l" ] && { ld=$("$l" -p 2>/dev/null); break; }; done
    if [ -n "$ld" ]; then
      case "$ld" in *libfontconfig.so.1*) ;; *) kurang="$kurang fontconfig" ;; esac
      case "$ld" in *libfreetype.so.6*) ;; *) kurang="$kurang freetype" ;; esac
    fi
  fi
  [ -z "$kurang" ] && return 0
  info "pasang paket sistem:$kurang"
  if [ "$1" = mac ]; then
    command -v brew >/dev/null 2>&1 || gagal "ffmpeg belum ada. Pasang Homebrew (https://brew.sh) lalu jalankan: brew install ffmpeg"
    brew install ffmpeg >/dev/null || gagal "brew install ffmpeg gagal"
    return 0
  fi
  local sudo="" p paket=""
  if [ "$(id -u)" != 0 ]; then
    command -v sudo >/dev/null 2>&1 || gagal "perlu paket:$kurang. Pasang dulu sebagai root, lalu ulangi"
    sudo=sudo
  fi
  if command -v apt-get >/dev/null 2>&1; then
    for p in $kurang; do
      case "$p" in curl) paket="$paket curl ca-certificates" ;; fontconfig) paket="$paket libfontconfig1" ;;
        freetype) paket="$paket libfreetype6" ;; *) paket="$paket $p" ;; esac
    done
    $sudo env DEBIAN_FRONTEND=noninteractive apt-get update -qq >/dev/null || gagal "apt-get update gagal (cek internet)"
    # shellcheck disable=SC2086
    $sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends $paket >/dev/null ||
      gagal "apt-get install$paket gagal"
  elif command -v dnf >/dev/null 2>&1; then
    for p in $kurang; do case "$p" in ffmpeg) paket="$paket ffmpeg-free" ;; *) paket="$paket $p" ;; esac; done
    # shellcheck disable=SC2086
    $sudo dnf install -y -q $paket >/dev/null || gagal "dnf install$paket gagal"
  else
    gagal "perlu paket:$kurang. Pasang dulu dengan pengelola paket sistem ini, lalu ulangi"
  fi
  command -v ffmpeg >/dev/null 2>&1 || gagal "ffmpeg belum terpasang. Pasang dulu (mis. sudo apt install ffmpeg), lalu ulangi"
}

# berkas kecil dari rilis kita: am-agen.jar, am-render, AmRender-kelas.zip
pasang_kecil() {
  local n s
  for n in am-agen.jar am-render AmRender-kelas.zip; do
    s=$(sha_di "$T/kita.txt" "$n")
    [ -n "$s" ] || gagal "$n tidak ada di daftar rilis"
    if sudah "$n" "$s"; then continue; fi
    ambil "$RILIS/$n" "$T/$n" "$s"
    case "$n" in
      AmRender-kelas.zip) rm -rf "$AKAR/kelas" && mkdir -p "$AKAR/kelas" && unzip -q -o "$T/$n" -d "$AKAR/kelas" || gagal "bongkar $n gagal" ;;
      am-render) mv "$T/$n" "$AKAR/am-render" && chmod 755 "$AKAR/am-render" ;;
      *) mv "$T/$n" "$AKAR/$n" ;;
    esac
    tandai "$n" "$s"
  done
}

# bongkar tar bundel lalu pindahkan folder bundelnya (yang berisi lib/app) ke $AKAR/AbsentMotion
pasang_tar_bundel() {
  local b="$T/bundel" res
  rm -rf "$b" && mkdir -p "$b"
  tar -xzf "$1" -C "$b" || gagal "bongkar bundel AbsentMotion gagal (ruang penyimpanan penuh?)"
  res=$(find "$b" -type d -path '*/lib/app/resources' | head -n 1)
  [ -n "$res" ] || gagal "isi bundel AbsentMotion tidak dikenali"
  rm -rf "$AKAR/AbsentMotion"
  mv "$(dirname "$(dirname "$(dirname "$res")")")" "$AKAR/AbsentMotion" || gagal "memindah bundel gagal"
}

pasang_bundel() { # os arch
  local n sumber daftar s
  case "$1-$2" in
    linux-x64) n="AbsentMotion-$AM_VERSI-linux-x86_64.tar.gz" sumber=$RESMI ;;
    linux-aarch64) n="AbsentMotion-$AM_VERSI-linux-arm64.tar.gz" sumber=$RILIS ;;
    mac-aarch64) n="AbsentMotion-$AM_VERSI-macos-arm64.dmg" sumber=$RESMI ;;
    mac-x64) n="AbsentMotion-$AM_VERSI-macos-x64.dmg" sumber=$RESMI ;;
  esac
  if [ "$sumber" = "$RILIS" ]; then daftar="$T/kita.txt"; else
    daftar="$T/resmi.txt"
    curl -fsSL "$RESMI/SHA256SUMS.txt" -o "$daftar" || gagal "unduh daftar sha256 AbsentMotion gagal (cek internet)"
  fi
  s=$(sha_di "$daftar" "$n")
  [ -n "$s" ] || gagal "$n tidak ada di daftar sha256"
  if sudah bundel "$s" && [ -d "$AKAR/AbsentMotion" ]; then info "AbsentMotion sudah terpasang"; return 0; fi
  info "unduh AbsentMotion $AM_VERSI ($n, sekali saja)"
  ambil "$sumber/$n" "$T/$n" "$s"
  if [ "$1" = mac ]; then
    local mnt="$T/mnt"
    mkdir -p "$mnt"
    hdiutil attach -nobrowse -readonly -mountpoint "$mnt" "$T/$n" >/dev/null || gagal "membuka $n gagal"
    rm -rf "$AKAR/AbsentMotion" && mkdir -p "$AKAR/AbsentMotion"
    cp -R "$mnt"/*.app "$AKAR/AbsentMotion/" || { hdiutil detach "$mnt" >/dev/null; gagal "menyalin aplikasi dari $n gagal"; }
    hdiutil detach "$mnt" >/dev/null
  else
    pasang_tar_bundel "$T/$n"
  fi
  rm -f "$T/$n"
  tandai bundel "$s"
}

# Java untuk menjalankan agen (Temurin 21 JRE, runtime bundel tidak punya java.net.http). Render memakai
# runtime bundel kalau punya bin/java (bundel arm64 kita), selain itu Java ini juga (lihat AmAgen.java()).
pasang_java() { # os arch
  local j baris link sha java
  j=$(curl -fsSL "$ADOPTIUM?architecture=$2&image_type=jre&os=$1&vendor=eclipse") || gagal "tidak bisa menghubungi api.adoptium.net (unduhan Java)"
  # Tanpa "<(...)": Debian di proot-distro (Termux) tidak punya /dev/fd.
  baris=$(printf '%s\n' "$j" | awk -F'"' '/"checksum":/ { c = $4 } /"link":/ && $4 ~ /\.tar\.gz$/ { print $4, c; exit }')
  link=${baris%% *}; sha=${baris##* }
  [ -n "$link" ] && [ ${#sha} = 64 ] || gagal "data unduhan Java dari Adoptium tidak terbaca"
  if sudah java "$sha" && [ -x "$AKAR/jre-agen/bin/java" ]; then info "Java sudah terpasang"; else
    info "unduh Java 21 (Temurin, sekali saja)"
    ambil "$link" "$T/jre.tar.gz" "$sha"
    rm -rf "$T/jre" && mkdir -p "$T/jre"
    tar -xzf "$T/jre.tar.gz" -C "$T/jre" || gagal "bongkar Java gagal"
    java=$(find "$T/jre" -path '*/bin/java' -type f | head -n 1)
    [ -n "$java" ] || gagal "isi unduhan Java tidak dikenali"
    rm -rf "$AKAR/jre-agen"
    mv "$(dirname "$(dirname "$java")")" "$AKAR/jre-agen" || gagal "memindah Java gagal"
    rm -f "$T/jre.tar.gz"
    tandai java "$sha"
  fi
}

TANPA_KODE="kode perangkat tidak ada. Salin perintah lengkap dari panel, atau ketik .amsetup di WhatsApp"
DIHAPUS="Perangkat ini sudah dihapus dari daftar. Minta kode baru (ketik .amsetup di WhatsApp, atau salin dari panel) lalu jalankan lagi dengan kode itu"
PETUNJUK_KODE="Kode berlaku 10 menit dan sekali pakai: minta kode baru (ketik .amsetup di WhatsApp, atau salin dari panel) lalu jalankan lagi. Yang sudah diunduh tidak diunduh ulang"

# agen.json berisi token: perangkat ini sudah pernah tersambung (mis. sesi Colab baru dari Google Drive)
punya_token() { grep -q '"token"' "$1" 2>/dev/null; }

sambung() {
  local out k pesan
  # Sudah pernah tersambung (agen.json dari Drive, atau perintah yang sama dijalankan lagi): kalau sambungannya
  # masih berlaku, pakai lagi walaupun kode diisi (kode sekali pakai sudah terpakai; kode owner akan menambah
  # perangkat ganda). Kalau perangkatnya sudah dihapus, buang agen.json lalu pakai kode baru.
  if punya_token "$RUMAH/agen.json"; then
    "$AKAR/jre-agen/bin/java" -jar "$AKAR/am-agen.jar" cek >/dev/null 2>&1
    k=$?
    if [ "$k" = 3 ]; then
      [ -n "$KODE" ] || gagal "$DIHAPUS"
      rm -f "$RUMAH/agen.json"
    else
      # 0 = sah; 4 = server tidak terjangkau: agen mencoba lagi sendiri saat jalan
      NAMA_AKHIR=$("$AKAR/jre-agen/bin/java" -jar "$AKAR/am-agen.jar" status 2>/dev/null | sed -n 's/^Perangkat: \(.*\) (.*)$/\1/p' | head -n 1)
      [ -n "$NAMA_AKHIR" ] || NAMA_AKHIR="perangkat ini"
      echo "Sudah tersambung sebelumnya, sambungan lama dipakai lagi."
      [ -z "$KODE" ] || echo "Catatan: kode tidak dipakai karena perangkat ini sudah tersambung. Untuk pindah ke kode lain, jalankan dulu: am-render hapus"
      return 0
    fi
  fi
  [ -n "$KODE" ] || gagal "$TANPA_KODE"
  if [ -n "$NAMA" ]; then
    out=$("$AKAR/jre-agen/bin/java" -jar "$AKAR/am-agen.jar" sambung "$KODE" --api "$API" --nama "$NAMA" 2>&1)
  else
    out=$("$AKAR/jre-agen/bin/java" -jar "$AKAR/am-agen.jar" sambung "$KODE" --api "$API" 2>&1)
  fi
  k=$?
  if [ "$k" != 0 ]; then
    pesan=$(printf '%s\n' "$out" | sed -n 's/^GAGAL: //p' | tail -n 1)
    case "$pesan" in Kode*) pesan="$pesan. $PETUNJUK_KODE" ;; esac
    [ -n "$pesan" ] || pesan="tidak bisa menghubungi $API ($(printf '%s\n' "$out" | grep -v '^[[:space:]]*at ' | tail -n 1))"
    gagal "$pesan"
  fi
  NAMA_AKHIR=$(printf '%s\n' "$out" | sed -n 's/^Tersambung sebagai //p' | tail -n 1)
}
# Bagian utama: Linux, Mac, atau Debian di dalam proot milik Termux (AM_TERMUX=1)
dalam() {
  set -o pipefail
  local os arch
  case "$(uname -s)" in
    Linux) os=linux ;;
    Darwin) os=mac ;;
    *) gagal "sistem $(uname -s) belum didukung (Windows: pakai perintah PowerShell dari panel)" ;;
  esac
  case "$(uname -m)" in
    x86_64 | amd64) arch=x64 ;;
    aarch64 | arm64) arch=aarch64 ;;
    *) gagal "prosesor $(uname -m) belum didukung (perlu 64-bit: x86_64 atau arm64)" ;;
  esac
  RUMAH=${AM_RUMAH:-$HOME/.am-render}
  [ -n "$KODE" ] || punya_token "$RUMAH/agen.json" || gagal "$TANPA_KODE"
  AKAR="$RUMAH/app"
  T="$RUMAH/.unduh"
  export AM_RUMAH="$RUMAH" AM_AKAR="$AKAR"
  mkdir -p "$AKAR/.ok" "$T" || gagal "tidak bisa membuat folder $RUMAH"
  trap 'rm -rf "$T"' EXIT

  siapkan_alat "$os"
  info "unduh daftar rilis am-render $VERSI"
  curl -fsSL "$RILIS/SHA256SUMS.txt" -o "$T/kita.txt" || gagal "unduh daftar rilis gagal (cek internet)"
  pasang_kecil
  pasang_java "$os" "$arch"
  # sambung sebelum unduhan terbesar (AbsentMotion): kode pengguna hanya berlaku 10 menit
  info "sambungkan ke SairiHost"
  sambung
  pasang_bundel "$os" "$arch"
  if [ -n "${AM_TERMUX:-}" ]; then
    [ -n "${AM_PASANG_DIR:-}" ] && printf '%s\n' "$NAMA_AKHIR" > "$AM_PASANG_DIR/hasil"
    echo
    echo "AM-RENDER-DALAM-OK $NAMA_AKHIR"
    return 0
  fi
  mkdir -p "$HOME/.local/bin"
  printf '#!/usr/bin/env bash\nexec "%s/am-render" "$@"\n' "$AKAR" > "$HOME/.local/bin/am-render"
  chmod 755 "$HOME/.local/bin/am-render"
  "$AKAR/am-render" mulai || gagal "agen tidak bisa dinyalakan (lihat: $AKAR/am-render log)"
  case ":$PATH:" in
    *":$HOME/.local/bin:"*) ;;
    *) echo "Perintah am-render ada di ~/.local/bin. Tambahkan ke PATH: export PATH=\"\$HOME/.local/bin:\$PATH\"" ;;
  esac
  echo "Atur agen dengan: am-render status | log | berhenti | mulai | hapus"
  echo
  echo "AM-RENDER-SIAP $NAMA_AKHIR"
}

# Termux: pasang Debian (proot-distro) lalu jalankan bagian utama di dalamnya
luar_termux() {
  set -o pipefail
  [ "$(uname -m)" = aarch64 ] || gagal "HP ini bukan arm64 ($(uname -m)), belum didukung"
  if [ -z "$KODE" ]; then
    command -v proot-distro >/dev/null 2>&1 && proot-distro login debian -- grep -q '"token"' /root/.am-render/agen.json >/dev/null 2>&1 ||
      gagal "$TANPA_KODE"
  fi
  info "pasang proot-distro"
  command -v proot-distro >/dev/null 2>&1 || pkg install -y proot-distro >/dev/null || gagal "pkg install proot-distro gagal (coba: pkg update, lalu ulangi)"
  if ! proot-distro login debian -- true >/dev/null 2>&1; then
    info "pasang Debian (sekali saja, sekitar 150 MB)"
    proot-distro install debian || gagal "proot-distro install debian gagal"
  fi
  if [ -z "$NAMA" ]; then
    NAMA=$(printf '%s %s' "$(getprop ro.product.manufacturer 2>/dev/null)" "$(getprop ro.product.model 2>/dev/null)" | sed 's/^ *//; s/ *$//')
    [ -n "$NAMA" ] || NAMA="HP Android"
  fi
  local K="$HOME/.am-render-pasang"
  rm -rf "$K" && mkdir -p "$K" || gagal "tidak bisa membuat folder $K"
  trap 'rm -rf "$K"' EXIT
  {
    declare -p VERSI AM_VERSI RILIS RESMI ADOPTIUM API KODE NAMA TANPA_KODE DIHAPUS PETUNJUK_KODE
    declare -f
    echo 'export AM_TERMUX=1 AM_PASANG_DIR=/am-pasang'
    echo 'dalam'
  } > "$K/am.sh"
  proot-distro login debian --bind "$K:/am-pasang" -- bash /am-pasang/am.sh || exit 1
  [ -f "$K/hasil" ] || gagal "pemasangan di Debian tidak selesai"
  local nama
  nama=$(cat "$K/hasil")
  cat > "$PREFIX/bin/am-render" <<EOF
#!$PREFIX/bin/bash
# Pembungkus Termux: agen ada di dalam Debian (proot-distro).
D=/root/.am-render/app/am-render
masuk() { proot-distro login debian -- env AM_TERMUX=1 "\$D" "\$@"; }
case "\${1:-}" in
  mulai)
    termux-wake-lock >/dev/null 2>&1
    if masuk hidup; then echo "Agen sudah jalan."; exit 0; fi
    nohup proot-distro login debian -- env AM_TERMUX=1 "\$D" jalan-ulang >/dev/null 2>&1 &
    echo "Agen jalan di latar. Termux boleh ditutup ke belakang, jangan dihentikan (Exit)."
    ;;
  berhenti) masuk berhenti; termux-wake-unlock >/dev/null 2>&1 ;;
  hapus)
    masuk hapus
    termux-wake-unlock >/dev/null 2>&1
    rm -f "$PREFIX/bin/am-render" "\$HOME/.termux/boot/am-render"
    echo "Debian tetap terpasang. Kalau tidak dipakai lagi: proot-distro remove debian"
    ;;
  *) masuk "\$@" ;;
esac
EOF
  chmod 755 "$PREFIX/bin/am-render"
  if [ -d "$HOME/.termux/boot" ]; then
    printf '#!%s/bin/sh\ntermux-wake-lock\nam-render mulai\n' "$PREFIX" > "$HOME/.termux/boot/am-render"
    chmod 755 "$HOME/.termux/boot/am-render"
    info "agen akan jalan sendiri setelah HP restart (Termux:Boot)"
  fi
  "$PREFIX/bin/am-render" mulai || gagal "agen tidak bisa dinyalakan"
  [ -d "$HOME/.termux/boot" ] || echo "Setelah HP restart, buka Termux lalu jalankan: am-render mulai"
  echo "Atur agen dengan: am-render status | log | berhenti | mulai | hapus"
  echo
  echo "AM-RENDER-SIAP $nama"
}

KODE=$(printf '%s' "${1:-${AM_KODE:-}}" | tr -d '[:space:]' | tr 'a-z' 'A-Z')
NAMA=${AM_NAMA:-}
NAMA_AKHIR=""
# Kode boleh kosong kalau perangkat ini sudah pernah tersambung (dicek di dalam(), sebelum mengunduh apa pun)
case "$KODE" in
  *[!A-Z0-9]*) gagal "kode perangkat tidak valid. Salin perintah lengkap dari panel" ;;
esac
# stdin dialihkan supaya perintah di dalam tidak memakan sisa skrip saat dijalankan lewat "curl | bash"
if [ -n "${TERMUX_VERSION:-}" ] || case "${PREFIX:-}" in */com.termux/*) true ;; *) false ;; esac; then
  luar_termux </dev/null
else
  dalam </dev/null
fi
