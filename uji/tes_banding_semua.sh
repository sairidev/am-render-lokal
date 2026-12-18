#!/usr/bin/env bash
# Tes banding-semua.sh. Butuh python3 + Pillow. Pakai: bash uji/tes_banding_semua.sh
set -u
DI_SINI=$(cd "$(dirname "$0")" && pwd)
PY=${PYTHON:-python3}
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p "$T/a" "$T/b" "$T/c" "$T/d"
"$PY" - "$T" <<'PY'
import sys
from PIL import Image
t = sys.argv[1]
for n in ('00', '15', '29'):
    Image.new('RGB', (16, 16), (31, 91, 255)).save(f'{t}/a/f{n}.png')
    Image.new('RGB', (16, 16), (31, 91, 255)).save(f'{t}/b/f{n}.png')
    Image.new('RGB', (16, 16), (255, 0, 0) if n == '15' else (31, 91, 255)).save(f'{t}/c/f{n}.png')
    if n != '29': Image.new('RGB', (16, 16), (31, 91, 255)).save(f'{t}/d/f{n}.png')
PY
gagal=0
cek() { # nama, exit-diharapkan, perintah...
  local nama=$1 harap=$2; shift 2
  "$@" > "$T/out" 2>&1; local k=$?
  if [ "$k" = "$harap" ]; then echo "LULUS $nama"; else echo "GAGAL $nama (exit $k, harap $harap)"; cat "$T/out"; gagal=1; fi
}
cek "sama semua -> exit 0" 0 bash "$DI_SINI/banding-semua.sh" "$T/a" "$T/b"
cek "satu frame beda jauh -> exit 1" 1 bash "$DI_SINI/banding-semua.sh" "$T/a" "$T/c"
cek "frame hilang -> exit 1" 1 bash "$DI_SINI/banding-semua.sh" "$T/a" "$T/d"
bash "$DI_SINI/banding-semua.sh" "$T/a" "$T/c" "$T/ring.md" > /dev/null
if [ "$(grep -c GAGAL "$T/ring.md")" = 1 ] && [ "$(wc -l < "$T/ring.md")" = 3 ]; then echo "LULUS ringkasan ditulis 3 baris, 1 GAGAL"; else echo "GAGAL ringkasan"; cat "$T/ring.md"; gagal=1; fi
[ $gagal = 0 ] && echo "SEMUA LULUS"
exit $gagal
