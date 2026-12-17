"""Bandingkan dua PNG dengan PSNR (kanal RGB).

Pakai: python3 banding.py <a.png> <b.png> [--min 35]
Cetak "PSNR <angka>" (atau "PSNR inf" kalau sama persis). Exit 0 kalau PSNR >= min, 1 kalau di bawah
atau ukuran gambar berbeda ("UKURAN-BEDA ...").
"""
import argparse, math, sys
from PIL import Image, ImageChops


def psnr(a, b):
    beda = ImageChops.difference(a, b)
    hist = beda.histogram()  # 256 nilai per kanal, kanal berurutan
    jumlah = sum(n * (i % 256) ** 2 for i, n in enumerate(hist))
    mse = jumlah / (a.width * a.height * 3)
    return math.inf if mse == 0 else 10 * math.log10(255 ** 2 / mse)


def main():
    p = argparse.ArgumentParser()
    p.add_argument('a'); p.add_argument('b')
    p.add_argument('--min', type=float, default=35.0)
    o = p.parse_args()
    a = Image.open(o.a).convert('RGB')
    b = Image.open(o.b).convert('RGB')
    if a.size != b.size:
        print(f'UKURAN-BEDA {a.size[0]}x{a.size[1]} {b.size[0]}x{b.size[1]}')
        sys.exit(1)
    n = psnr(a, b)
    print('PSNR inf' if math.isinf(n) else f'PSNR {n:.2f}')
    sys.exit(0 if n >= o.min else 1)


if __name__ == '__main__':
    main()
