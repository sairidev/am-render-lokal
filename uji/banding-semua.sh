#!/usr/bin/env bash
# Bandingkan f00/f15/f29 dari dua folder. Exit 1 kalau ada yang PSNR < MIN (bawaan 35) atau berkas hilang.
# Pakai: banding-semua.sh <folder-a> <folder-b> [ringkasan.md]
set -uo pipefail
DI_SINI=$(cd "$(dirname "$0")" && pwd)
PY=${PYTHON:-python3}
MIN=${MIN:-35}
gagal=0
for n in 00 15 29; do
  if hasil=$("$PY" "$DI_SINI/banding.py" "$1/f$n.png" "$2/f$n.png" --min "$MIN" 2>&1); then
    baris="f$n: $hasil"
  else
    baris="f$n: $hasil GAGAL (min $MIN)"
    gagal=1
  fi
  echo "$baris"
  [ -n "${3:-}" ] && echo "- $baris" >> "$3"
done
exit $gagal
