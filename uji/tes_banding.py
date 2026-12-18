"""Tes untuk banding.py. Jalankan: python3 uji/tes_banding.py"""
import os, subprocess, sys, tempfile
from PIL import Image

DI_SINI = os.path.dirname(os.path.abspath(__file__))
BANDING = os.path.join(DI_SINI, 'banding.py')


def jalankan(a, b, *opsi):
    r = subprocess.run([sys.executable, BANDING, a, b, *opsi], capture_output=True, text=True)
    return r.returncode, r.stdout.strip()


def main():
    gagal = 0
    with tempfile.TemporaryDirectory() as t:
        biru = os.path.join(t, 'biru.png'); Image.new('RGB', (64, 64), (31, 91, 255)).save(biru)
        biru2 = os.path.join(t, 'biru2.png'); Image.new('RGBA', (64, 64), (31, 91, 255, 255)).save(biru2)
        hampir = os.path.join(t, 'hampir.png'); Image.new('RGB', (64, 64), (32, 91, 255)).save(hampir)
        merah = os.path.join(t, 'merah.png'); Image.new('RGB', (64, 64), (255, 0, 0)).save(merah)
        kecil = os.path.join(t, 'kecil.png'); Image.new('RGB', (32, 32), (31, 91, 255)).save(kecil)

        kasus = [
            ('sama persis lulus, PSNR inf', (biru, biru2, '--min', '35'), 0, 'PSNR inf'),
            ('beda 1 nilai di satu kanal lulus', (biru, hampir, '--min', '35'), 0, None),
            ('beda jauh gagal', (biru, merah, '--min', '35'), 1, None),
            ('ukuran beda gagal', (biru, kecil, '--min', '35'), 1, 'UKURAN-BEDA'),
        ]
        for nama, arg, kode, teks in kasus:
            k, out = jalankan(*arg)
            ok = k == kode and (teks is None or teks in out) and (out.startswith('PSNR') or out.startswith('UKURAN-BEDA'))
            print(('LULUS ' if ok else 'GAGAL ') + nama + f' (exit {k}: {out})')
            gagal += 0 if ok else 1
        # PSNR beda 1 nilai pada 1 kanal dari 3: MSE = 1/3 -> 10*log10(255^2*3) = 52.9
        k, out = jalankan(biru, hampir)
        nilai = float(out.split()[1])
        ok = abs(nilai - 52.92) < 0.05
        print(('LULUS ' if ok else 'GAGAL ') + f'nilai PSNR benar ({nilai})')
        gagal += 0 if ok else 1
    print('SEMUA LULUS' if not gagal else f'{gagal} GAGAL')
    sys.exit(1 if gagal else 0)


if __name__ == '__main__':
    main()
