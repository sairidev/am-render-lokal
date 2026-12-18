#!/usr/bin/env bash
# Siapkan aset rilis am-render ke satu folder, lengkap dengan SHA256SUMS.txt.
#   bash bangun/rilis.sh <folder bundel AbsentMotion (berisi lib/app)> <folder keluar> [bundel-arm64.tar.gz]
# Isi: am-agen.jar, AmRender-kelas.zip, am.sh, am-render, am.ps1, am-render.ps1, bongkar-ampack.ps1, [bundel arm64].
# Perlu JDK 21+ (javac, jar).
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
AM=$(cd "$1" && pwd)
OUT=$(mkdir -p "$2" && cd "$2" && pwd)
jarskiko=$(find -L "$AM" -name 'skiko-awt-*.jar' | head -n 1)
[ -n "$jarskiko" ] || { echo "skiko-awt-*.jar tidak ada di $AM" >&2; exit 1; }
app=$(dirname "$jarskiko")
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT

javac -nowarn --release 21 -d "$T/agen" "$REPO/agen/AmAgen.java"
printf 'Main-Class: AmAgen\n' > "$T/m.txt"
rm -f "$OUT/am-agen.jar" "$OUT/AmRender-kelas.zip"
jar cfm "$OUT/am-agen.jar" "$T/m.txt" -C "$T/agen" .

javac -nowarn --release 21 -d "$T/kelas" -cp "$app/*" "$REPO/AmRender.java"
jar cfM "$OUT/AmRender-kelas.zip" -C "$T/kelas" .

cp "$REPO/pasang/am.sh" "$REPO/pasang/am-render" "$REPO/uji/bongkar-ampack.ps1" "$OUT/"
for f in am.ps1 am-render.ps1; do if [ -f "$REPO/pasang/$f" ]; then cp "$REPO/pasang/$f" "$OUT/"; fi; done
if [ -n "${3:-}" ]; then cp "$3" "$OUT/"; fi

(cd "$OUT" && rm -f SHA256SUMS.txt && for f in *; do sha256sum "$f"; done > "$T/sums" && mv "$T/sums" SHA256SUMS.txt)
cat "$OUT/SHA256SUMS.txt"
