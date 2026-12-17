# am-render-lokal

Render proyek Alight Motion di perangkat sendiri (HP lewat Termux, atau PC) memakai mesin
[AbsentMotion](https://github.com/Comett1225/AbsentMotion) 5.6.4.

Status: **tahap uji kelayakan.** Repo ini baru berisi uji apakah mesin render menghasilkan
gambar yang sama di Linux x64, Linux arm64 (dasar Termux), Windows, dan Mac.

## Isi

- `AmRender.java`: membaca adegan XML lalu mengirim frame BGRA ke stdout (untuk ffmpeg).
- `uji/adegan.xml`: adegan uji buatan sendiri (720x1280, 30 fps, 1 detik).
- `uji/render-uji.sh <folder-AbsentMotion> <folder-keluar>`: render frame 0, 15, 29.
- `uji/banding.py a.png b.png --min 35`: bandingkan dua gambar (PSNR).

## Lisensi

Apache License 2.0. Lihat `LICENSE` dan `NOTICE`.
