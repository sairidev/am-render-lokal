# Bongkar paket .ampack AbsentMotion (Windows) tanpa menjalankan installer.
# Format dibaca dari windows/setup/pack.h + ampack.cpp AbsentMotion v5.6.4:
#   Header (magic "AMPACK01", algoritma, jumlah file, jumlah potongan, panjang versi, total mentah, awal data)
#   versi, lalu per file: FileEntry + jalur UTF-16, lalu tabel ChunkEntry, lalu data potongan,
#   dan Trailer 56 byte (offset, ukuran, sha256 isi, magic). Potongan dikompres dengan Compression API Windows.
# Pakai: powershell -File bongkar-ampack.ps1 -Paket <x.ampack> -Tujuan <folder>
param(
    [Parameter(Mandatory = $true)][string]$Paket,
    [Parameter(Mandatory = $true)][string]$Tujuan
)
$ErrorActionPreference = 'Stop'
Add-Type -TypeDefinition @'
using System;
using System.IO;
using System.Text;
using System.Runtime.InteropServices;
using System.Security.Cryptography;

public static class AmPack {
    [DllImport("cabinet.dll", SetLastError = true)]
    static extern bool CreateDecompressor(uint algorithm, IntPtr alloc, out IntPtr handle);
    [DllImport("cabinet.dll", SetLastError = true)]
    static extern bool Decompress(IntPtr h, byte[] src, UIntPtr srcSize, byte[] dst, UIntPtr dstSize, out UIntPtr got);
    [DllImport("cabinet.dll")]
    static extern bool CloseDecompressor(IntPtr h);

    static byte[] Baca(FileStream f, long at, int n) {
        byte[] b = new byte[n];
        f.Position = at;
        int k = 0;
        while (k < n) { int r = f.Read(b, k, n - k); if (r <= 0) throw new Exception("paket terpotong"); k += r; }
        return b;
    }

    public static string Bongkar(string paket, string tujuan) {
        using (FileStream f = new FileStream(paket, FileMode.Open, FileAccess.Read)) {
            // Trailer
            byte[] tr = Baca(f, f.Length - 56, 56);
            if (Encoding.ASCII.GetString(tr, 48, 8) != "AMPACK01") throw new Exception("bukan paket AMPACK01 (trailer)");
            long tOff = BitConverter.ToInt64(tr, 0), tSize = BitConverter.ToInt64(tr, 8);
            // Periksa sha256 isi
            using (SHA256 sha = SHA256.Create()) {
                f.Position = tOff;
                byte[] buf = new byte[1 << 20];
                long sisa = tSize;
                while (sisa > 0) {
                    int r = f.Read(buf, 0, (int)Math.Min(buf.Length, sisa));
                    if (r <= 0) throw new Exception("paket terpotong");
                    sha.TransformBlock(buf, 0, r, null, 0);
                    sisa -= r;
                }
                sha.TransformFinalBlock(buf, 0, 0);
                for (int i = 0; i < 32; i++) if (sha.Hash[i] != tr[16 + i]) throw new Exception("sha256 isi paket tidak cocok");
            }
            // Header (40 byte)
            byte[] h = Baca(f, tOff, 40);
            if (Encoding.ASCII.GetString(h, 0, 8) != "AMPACK01") throw new Exception("bukan paket AMPACK01 (header)");
            uint alg = BitConverter.ToUInt32(h, 8), nFile = BitConverter.ToUInt32(h, 12), nChunk = BitConverter.ToUInt32(h, 16), nVer = BitConverter.ToUInt32(h, 20);
            long rawTotal = BitConverter.ToInt64(h, 24);
            long at = tOff + 40;
            string versi = Encoding.UTF8.GetString(Baca(f, at, (int)nVer)); at += nVer;
            string[] jalur = new string[nFile]; long[] ukuran = new long[nFile];
            for (int i = 0; i < nFile; i++) {
                byte[] e = Baca(f, at, 20); at += 20;
                ukuran[i] = BitConverter.ToInt64(e, 0);
                int chars = (int)BitConverter.ToUInt32(e, 16);
                jalur[i] = Encoding.Unicode.GetString(Baca(f, at, chars * 2)); at += chars * 2;
                if (jalur[i].Contains("..") || Path.IsPathRooted(jalur[i])) throw new Exception("jalur tidak aman: " + jalur[i]);
            }
            byte[] tabel = Baca(f, at, (int)nChunk * 32);
            IntPtr d;
            if (!CreateDecompressor(alg, IntPtr.Zero, out d)) throw new Exception("CreateDecompressor gagal " + Marshal.GetLastWin32Error());
            FileStream[] keluar = new FileStream[nFile];
            long total = 0;
            try {
                for (int i = 0; i < nFile; i++) {
                    string p = Path.Combine(tujuan, jalur[i]);
                    Directory.CreateDirectory(Path.GetDirectoryName(p));
                    keluar[i] = new FileStream(p, FileMode.Create, FileAccess.Write);
                    keluar[i].SetLength(ukuran[i]);
                }
                for (int k = 0; k < nChunk; k++) {
                    int o = k * 32;
                    long cOff = BitConverter.ToInt64(tabel, o), fileOff = BitConverter.ToInt64(tabel, o + 8);
                    int file = (int)BitConverter.ToUInt32(tabel, o + 16), packed = (int)BitConverter.ToUInt32(tabel, o + 20);
                    int raw = (int)BitConverter.ToUInt32(tabel, o + 24), stored = (int)BitConverter.ToUInt32(tabel, o + 28);
                    byte[] src = Baca(f, tOff + cOff, packed);
                    byte[] dst;
                    if (stored != 0) dst = src;
                    else {
                        dst = new byte[raw];
                        UIntPtr got;
                        if (!Decompress(d, src, (UIntPtr)(uint)packed, dst, (UIntPtr)(uint)raw, out got) || (long)(ulong)got != raw)
                            throw new Exception("Decompress gagal di potongan " + k + " (" + Marshal.GetLastWin32Error() + ")");
                    }
                    keluar[file].Position = fileOff;
                    keluar[file].Write(dst, 0, raw);
                    total += raw;
                }
            } finally {
                CloseDecompressor(d);
                foreach (FileStream s in keluar) if (s != null) s.Dispose();
            }
            if (total != rawTotal) throw new Exception("total " + total + " != " + rawTotal);
            return "versi " + versi + ", " + nFile + " berkas, " + total + " byte, algoritma " + alg;
        }
    }
}
'@
New-Item -ItemType Directory -Force $Tujuan | Out-Null
try {
    $hasil = [AmPack]::Bongkar((Resolve-Path $Paket).Path, (Resolve-Path $Tujuan).Path)
} catch {
    $e = $_.Exception; while ($e.InnerException) { $e = $e.InnerException }
    Write-Host "GAGAL: $($e.Message)"
    exit 1
}
Write-Host "OK $hasil"
