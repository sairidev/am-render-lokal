# am-render-lokal

Render proyek Alight Motion di perangkat sendiri (HP lewat Termux, atau PC) memakai mesin
[AbsentMotion](https://github.com/Comett1225/AbsentMotion) 5.6.4, tersambung ke bot WhatsApp
SairiHost. Render di perangkat sendiri gratis (kuota API dan kredit render tidak dipotong).

## Pasang

Ambil perintah lengkap (berisi kode perangkat) dari bot: ketik `.amsetup` di WhatsApp (kode
sekali pakai, 10 menit), atau dari panel bot menu Alight Motion. Bentuknya:

- Termux (HP Android arm64), Linux x64/arm64, Mac:

      curl -fsSL https://sairihost.com/am | bash -s KODE

- Windows 10/11 (PowerShell):

      $env:AM_KODE='KODE'; irm https://sairihost.com/am.ps1 | iex

- Google Colab (tanpa memasang apa pun di perangkat): buka
  [colab/AmRender.ipynb](https://colab.research.google.com/github/sairidev/am-render-lokal/blob/main/colab/AmRender.ipynb),
  isi KODE, lalu jalankan sel. Sambungan disimpan di Google Drive, jadi sesi berikutnya tanpa kode.
  Sesi Colab gratis bisa mati sendiri; render menunggu sampai sel dijalankan lagi.

Baris terakhir `AM-RENDER-SIAP <nama>` berarti perangkat sudah tersambung dan agen jalan di
latar. Di Termux, semuanya dipasang di Debian (proot-distro); biarkan Termux tetap terbuka
(boleh di belakang).

## Perintah

    am-render status     tersambung atau tidak, sedang merender apa
    am-render log [-f]   catatan agen
    am-render berhenti   matikan agen
    am-render mulai      nyalakan agen lagi
    am-render hapus      hapus semua berkas am-render dari perangkat ini
    am-render cek        sambungan masih berlaku? (keluar 3 = perangkat sudah dihapus dari daftar)

Setelah `hapus`, hapus juga perangkatnya dari panel.

Menjalankan lagi perintah pasang yang sama aman: kalau perangkat ini masih tersambung, sambungan
lama dipakai dan kodenya tidak dipakai (tidak ada perangkat ganda). Kalau perangkatnya sudah
dihapus dari daftar, minta kode baru (`.amsetup` di WhatsApp atau dari panel) lalu jalankan lagi.

## Isi repo

- `agen/AmAgen.java`: agen perangkat (`am-agen.jar`): sambung, ambil kerja, render paralel, unggah.
- `AmRender.java`: membaca adegan XML lalu mengirim frame BGRA ke stdout (untuk ffmpeg).
- `pasang/`: `am.sh` + `am-render` (Termux/Linux/Mac), `am.ps1` + `am-render.ps1` (Windows).
- `bangun/`: `rilis.sh` (aset rilis + SHA256SUMS), `arm64.sh` (bundel AbsentMotion linux-arm64 dari sumber).
- `colab/`: notebook Google Colab dan isi selnya (`jalan.sh`).
- `uji/`: uji kelayakan render lintas sistem, uji agen dan uji pasang dengan API palsu (`api-palsu.py`).

Semua unduhan (bundel, Java Temurin, ffmpeg Windows) diperiksa sha256 sebelum dibongkar.

## Lisensi

Apache License 2.0. Lihat `LICENSE` dan `NOTICE`.
