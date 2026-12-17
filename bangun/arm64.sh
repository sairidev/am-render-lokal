#!/usr/bin/env bash
# Rakit bundel AbsentMotion 5.6.4 untuk linux-arm64 (dasar Termux/proot dan PC/SBC arm64).
# Dijalankan DI mesin arm64 (runner ubuntu-24.04-arm).
#
# Pakai: bangun/arm64.sh <folder-bundel-x64> <folder-keluar>
#   <folder-bundel-x64> = folder AbsentMotion dari rilis resmi linux-x86_64 (isi lib/app/*.jar dipakai ulang,
#                         karena jar Java tidak bergantung arsitektur).
# Hasil: <keluar>/AbsentMotion (bundel) dan <keluar>/AbsentMotion-5.6.4-linux-arm64.tar.gz + .sha256
#
# Yang diganti dari bundel x64 (kode AbsentMotion sendiri tidak diubah):
#   lib/app/resources/libamdesktop.so   -> dibangun dari sumber tag v5.6.4 (pc/native, linux/build.sh)
#   skiko-awt-runtime-linux-x64 + .so   -> skiko-awt-runtime-linux-arm64 0.9.37.4 dari Maven Central
#   lib/runtime                         -> JRE Temurin 21 aarch64
set -euo pipefail

AM_VERSI=5.6.4
SKIKO_VERSI=0.9.37.4
X64=$(cd "$1" && pwd)
KELUAR=$(mkdir -p "$2" && cd "$2" && pwd)
KERJA=${KERJA:-$KELUAR/kerja}
mkdir -p "$KERJA"
JOBS=$(nproc)

[ "$(uname -m)" = aarch64 ] || { echo "GAGAL: harus dijalankan di aarch64, ini $(uname -m)" >&2; exit 1; }
[ -n "${JAVA_HOME:-}" ] || { echo "GAGAL: JAVA_HOME (JDK 21) belum diset, perlu untuk header JNI" >&2; exit 1; }

langkah() { echo; echo "=== $(date +%H:%M:%S) $*"; }

# 1. Sumber AbsentMotion v5.6.4 + submodul
SRC="$KERJA/AbsentMotion"
if [ ! -d "$SRC/.git" ]; then
  langkah "clone AbsentMotion v$AM_VERSI"
  git clone -q --depth 1 --branch "v$AM_VERSI" https://github.com/Comett1225/AbsentMotion.git "$SRC"
  git -C "$SRC" submodule update -q --init --recursive --depth 1
fi

# 2. Skia (commit dikunci oleh tools/build_skia.sh milik AbsentMotion)
SKIA="$SRC/third_party/skia"
COMMIT=$(sed -n 's/^COMMIT=//p' "$SRC/tools/build_skia.sh")
[ -n "$COMMIT" ] || { echo "GAGAL: COMMIT Skia tidak ditemukan" >&2; exit 1; }
if [ ! -f "$SKIA/out/linux-arm64/libskia.a" ]; then
  if [ ! -d "$SKIA/.git" ]; then
    langkah "ambil Skia $COMMIT"
    git init -q "$SKIA"
    git -C "$SKIA" remote add origin https://skia.googlesource.com/skia
    git -C "$SKIA" fetch -q --depth 1 origin "$COMMIT"
    git -C "$SKIA" checkout -q FETCH_HEAD
  fi
  langkah "skia_sync"
  python3 "$SRC/tools/skia_sync.py" "$SKIA"
  langkah "build Skia (linux/skia.sh)"
  sh "$SRC/linux/skia.sh"
fi

# 3. Pustaka FFamp (skrip resminya khusus x86_64: hanya target libvpx yang disesuaikan untuk arm64)
DEPS="$KERJA/ffamp-deps"
if [ ! -f "$DEPS/lib/libvo-aacenc.a" ]; then
  langkah "build pustaka FFamp"
  sed -e 's/--target=x86_64-linux-gcc/--target=arm64-linux-gcc/' -e 's/ --as=nasm//' \
    "$SRC/third_party/FFamp/third_party/build_linux.sh" > "$KERJA/ffamp-build-arm64.sh"
  JOBS=$JOBS sh "$KERJA/ffamp-build-arm64.sh" "$DEPS" "$KERJA/ffamp-work"
fi

# 4. libamdesktop.so
langkah "build libamdesktop.so"
# C/C++ tetap gcc (seperti build resmi), tapi berkas assembly .S dirakit clang: assembler GNU menolak
# berkas NEON aarch64 FFamp (".size expression ... not constant"); dengan clang untuk C++ semua,
# FFamp reader.cpp gagal (std::copy_n tanpa <algorithm>).
# Folder build dibuang dulu supaya pilihan kompiler tidak tertahan di CMakeCache lama.
rm -rf "$SRC/pc/build/native-linux"
ASM=clang FFAMP_DEPS="$DEPS" sh "$SRC/linux/build.sh"
# CMakeLists menaruh hasil di pc/build/native (atau native-<AM_ARCH>), bukan di folder build cmake
SO="$SRC/pc/build/native/libamdesktop.so"
[ -f "$SO" ] || { echo "GAGAL: $SO tidak ada" >&2; exit 1; }
file "$SO"

# 5. skiko arm64 dari Maven Central (sha1 diperiksa)
langkah "unduh skiko $SKIKO_VERSI arm64"
JAR="skiko-awt-runtime-linux-arm64-$SKIKO_VERSI.jar"
URL="https://repo1.maven.org/maven2/org/jetbrains/skiko/skiko-awt-runtime-linux-arm64/$SKIKO_VERSI/$JAR"
curl -fsSL -o "$KERJA/$JAR" "$URL"
echo "$(curl -fsSL "$URL.sha1" | cut -c1-40)  $KERJA/$JAR" | sha1sum -c -
rm -rf "$KERJA/skiko" && mkdir -p "$KERJA/skiko"
(cd "$KERJA/skiko" && unzip -q "$KERJA/$JAR" 'libskiko-linux-arm64.so*')

# 6. JRE Temurin 21 aarch64 (checksum dari API Adoptium)
langkah "unduh JRE Temurin 21 aarch64"
INFO=$(curl -fsSL 'https://api.adoptium.net/v3/assets/latest/21/hotspot?architecture=aarch64&image_type=jre&os=linux&vendor=eclipse')
JRE_URL=$(printf '%s' "$INFO" | python3 -c 'import json,sys; print(json.load(sys.stdin)[0]["binary"]["package"]["link"])')
JRE_SUM=$(printf '%s' "$INFO" | python3 -c 'import json,sys; print(json.load(sys.stdin)[0]["binary"]["package"]["checksum"])')
curl -fsSL -o "$KERJA/jre.tar.gz" "$JRE_URL"
echo "$JRE_SUM  $KERJA/jre.tar.gz" | sha256sum -c -

# 7. Rakit bundel
langkah "rakit bundel"
B="$KELUAR/AbsentMotion"
rm -rf "$B"
cp -a "$X64" "$B"
rm -f "$B"/lib/app/skiko-awt-runtime-linux-x64-*.jar "$B"/lib/app/libskiko-linux-x64.so "$B"/lib/app/libskiko-linux-x64.so.sha256
rm -f "$B/lib/libapplauncher.so" "$B"/bin/*  # peluncur desktop x64, tidak dipakai untuk render
cp "$KERJA/$JAR" "$B/lib/app/"
cp "$KERJA"/skiko/libskiko-linux-arm64.so* "$B/lib/app/"
cp "$SO" "$B/lib/app/resources/libamdesktop.so"
rm -rf "$B/lib/runtime" && mkdir -p "$B/lib/runtime"
tar -xzf "$KERJA/jre.tar.gz" -C "$B/lib/runtime" --strip-components 1
cp "$SRC/LICENSE" "$SRC/NOTICE" "$B/"

# 8. Pastikan tidak ada lagi berkas ELF x86-64
SISA=$(find "$B" -type f -exec file {} + | grep -E 'ELF.*x86-64' || true)
[ -z "$SISA" ] || { echo "GAGAL: masih ada ELF x86-64:" >&2; echo "$SISA" >&2; exit 1; }
"$B/lib/runtime/bin/java" -version

TAR="AbsentMotion-$AM_VERSI-linux-arm64.tar.gz"
tar -C "$KELUAR" --owner=0 --group=0 --numeric-owner -czf "$KELUAR/$TAR" AbsentMotion
(cd "$KELUAR" && sha256sum "$TAR" > "$TAR.sha256" && cat "$TAR.sha256")
echo "OK $KELUAR/$TAR"
