# Tes bongkar-ampack.ps1. Pakai: powershell -File tes_bongkar_ampack.ps1 -Paket <AbsentMotion-...-windows-x64.ampack>
param([Parameter(Mandatory = $true)][string]$Paket)
$ErrorActionPreference = 'Stop'
$skrip = Join-Path (Split-Path -Parent $MyInvocation.MyCommand.Path) 'bongkar-ampack.ps1'
$T = Join-Path ([IO.Path]::GetTempPath()) ("tesampack-" + [guid]::NewGuid())
New-Item -ItemType Directory -Force $T | Out-Null
$gagal = 0
function Jalankan([string]$p, [string]$tuju) {
    $ErrorActionPreference = 'Continue'
    $o =& powershell -NoProfile -ExecutionPolicy Bypass -File $skrip -Paket $p -Tujuan $tuju 2>&1 | Out-String
    return @{ Kode = $LASTEXITCODE; Teks = $o }
}
function Cek([string]$nama, [bool]$ok, [string]$rinci) {
    if ($ok) { Write-Host "LULUS $nama" } else { Write-Host "GAGAL $nama :: $rinci"; $script:gagal++ }
}
try {
    # bukan paket
    $bukan = Join-Path $T 'bukan.ampack'; [IO.File]::WriteAllBytes($bukan, (New-Object byte[] 4096))
    $r = Jalankan $bukan (Join-Path $T 'x1')
    Cek 'berkas bukan ampack ditolak' ($r.Kode -ne 0 -and $r.Teks -match 'GAGAL: bukan paket AMPACK01') $r.Teks

    # paket rusak: ubah satu byte di tengah data
    $rusak = Join-Path $T 'rusak.ampack'; Copy-Item $Paket $rusak
    $fs = [IO.File]::Open($rusak, 'Open', 'ReadWrite'); $fs.Position = [long]($fs.Length / 2); $b = $fs.ReadByte(); $fs.Position -= 1; $fs.WriteByte(($b -bxor 0xFF)); $fs.Close()
    $r = Jalankan $rusak (Join-Path $T 'x2')
    Cek 'paket rusak ditolak lewat sha256' ($r.Kode -ne 0 -and $r.Teks -match 'GAGAL: sha256 isi paket tidak cocok') $r.Teks
    Remove-Item $rusak

    # paket asli, ke folder berspasi
    $tuju = Join-Path $T 'folder ber spasi'
    $r = Jalankan $Paket $tuju
    Cek 'paket asli terbongkar' ($r.Kode -eq 0 -and $r.Teks -match '^OK versi 5\.6\.4') $r.Teks
    $n = [int]([regex]::Match($r.Teks, '(\d+) berkas').Groups[1].Value)
    $ada = @(Get-ChildItem $tuju -Recurse -File).Count
    Cek "jumlah berkas cocok ($ada)" ($ada -eq $n -and $n -gt 10) "header $n, disk $ada"
    Cek 'AbsentMotion.exe ada' (Test-Path (Join-Path $tuju 'AbsentMotion.exe')) ''
    $jar = Get-ChildItem $tuju -Recurse -Filter 'skiko-awt-*.jar' | Select-Object -First 1
    Cek 'jar skiko ada' ($null -ne $jar) ''
    if ($jar) {
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $z = [IO.Compression.ZipFile]::OpenRead($jar.FullName); $isi = $z.Entries.Count; $z.Dispose()
        Cek "jar skiko bisa dibaca sebagai zip ($isi entri)" ($isi -gt 0) ''
    }
} finally {
    Remove-Item -Recurse -Force $T -ErrorAction SilentlyContinue
}
if ($gagal) { Write-Host "$gagal GAGAL"; exit 1 } else { Write-Host 'SEMUA LULUS'; exit 0 }
