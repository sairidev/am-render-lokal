# Uji ujung pasang\am.ps1 dengan API palsu (Windows PowerShell 5.1), tanpa server sungguhan.
#   powershell -NoProfile -ExecutionPolicy Bypass -File uji\uji-pasang.ps1 -Rilis <folder aset rilis> [-Rumah <folder>]
# -Rumah bawaan: folder baru berspasi di %TEMP%. Uji ini menambah pintasan Startup dan PATH pengguna lalu
# menghapusnya lagi lewat "am-render hapus".
# Baris terakhir: PASANG-OK
param(
    [Parameter(Mandatory = $true)][string]$Rilis,
    [string]$Rumah = (Join-Path $env:TEMP ('am render uji ' + [guid]::NewGuid().ToString('N').Substring(0, 6))),
    [string]$Python = 'python'
)
$ErrorActionPreference = 'Stop'
$REPO = Split-Path -Parent $PSScriptRoot
$Rilis = (Resolve-Path $Rilis).Path
$K = Join-Path $env:TEMP ('amuji-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force $K | Out-Null
$CMD = Join-Path $Rumah 'am-render.cmd'

function Gagal([string]$m) { Write-Host "GAGAL: $m"; exit 1 }
function Agen-Jalan { @(Get-CimInstance Win32_Process -Filter "Name='javaw.exe' OR Name='java.exe'" | Where-Object { $_.CommandLine -like '*am-agen.jar*jalan*' }).Count -gt 0 }
function Pasang([string]$kode, [string]$berkas) {
    $env:AM_KODE = $kode
    $perintah = "Get-Content -Raw -LiteralPath '$REPO\pasang\am.ps1' | Invoke-Expression"
    # bukan -Wait: di PowerShell 5.1 -Wait ikut menunggu proses turunan (agen javaw yang dinyalakan am.ps1)
    $p = Start-Process powershell -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', $perintah) `
        -NoNewWindow -PassThru -RedirectStandardOutput $berkas -RedirectStandardError "$berkas.err"
    $p.WaitForExit()
    Get-Content $berkas, "$berkas.err" | ForEach-Object { Write-Host $_ }
    (Get-Content $berkas | Where-Object { $_.Trim() -ne '' } | Select-Object -Last 1)
}
function Jalankan-Cmd([string[]]$arg) {
    $o = Join-Path $K ('cmd-' + [guid]::NewGuid().ToString('N') + '.txt')
    $q = @('/c', ('"' + $CMD + '"')) + $arg
    $p = Start-Process cmd.exe -ArgumentList $q -NoNewWindow -PassThru -RedirectStandardOutput $o -RedirectStandardError "$o.err"
    $p.WaitForExit()
    ((Get-Content $o, "$o.err" -ErrorAction SilentlyContinue) -join "`n")
}

$api = Start-Process -FilePath $Python -ArgumentList @(('"' + "$REPO\uji\api-palsu.py" + '"'), '--keluar', ('"' + $K + '"')) `
    -NoNewWindow -PassThru -RedirectStandardOutput "$K\api.txt" -RedirectStandardError "$K\api-err.txt"
try {
    $port = $null
    for ($i = 0; $i -lt 100 -and -not $port; $i++) {
        Start-Sleep -Milliseconds 200
        $baris = Get-Content "$K\api.txt" -ErrorAction SilentlyContinue | Where-Object { $_ -match '^PORT (\d+)' }
        if ($baris) { $port = ([regex]::Match($baris, '\d+')).Value }
    }
    if (-not $port) { Get-Content "$K\api-err.txt" -ErrorAction SilentlyContinue; Gagal 'API palsu tidak jalan' }
    $env:AM_API = "http://127.0.0.1:$port"
    $env:AM_RILIS = 'file:///' + ($Rilis -replace '\\', '/')
    $env:AM_RUMAH = $Rumah

    Write-Host "== pasang dengan kode UJI ke $Rumah"
    $akhir = Pasang 'UJI' "$K\pasang1.txt"
    if (-not $akhir.StartsWith('AM-RENDER-SIAP ')) { Gagal "baris akhir salah: $akhir" }
    if (-not (Test-Path $CMD)) { Gagal 'am-render.cmd tidak ada' }
    $startup = Join-Path ([Environment]::GetFolderPath('Startup')) 'am-render.lnk'
    if (-not (Test-Path $startup)) { Gagal 'pintasan Startup tidak dibuat' }
    if (([Environment]::GetEnvironmentVariable('Path', 'User') -split ';') -notcontains $Rumah) { Gagal 'folder am-render tidak ada di PATH pengguna' }

    Write-Host '== status'
    $s = ''
    for ($i = 0; $i -lt 60; $i++) {
        $s = Jalankan-Cmd @('status')
        if ($s -like '*jalan dan tersambung*') { break }
        Start-Sleep -Seconds 1
    }
    Write-Host $s
    if ($s -notlike '*jalan dan tersambung*') { Get-Content "$Rumah\log.txt" -Tail 30 -ErrorAction SilentlyContinue; Gagal 'status tidak tersambung' }

    Write-Host '== tunggu video (maks 5 menit)'
    $ada = $false
    for ($i = 0; $i -lt 300 -and -not $ada; $i++) {
        Start-Sleep -Seconds 1
        $ada = (Get-Content "$K\catatan.json" -Raw -ErrorAction SilentlyContinue) -like '*"video": `["a*'
    }
    if (-not $ada) { Get-Content "$Rumah\log.txt" -Tail 30 -ErrorAction SilentlyContinue; Gagal 'video tidak sampai' }
    $probe = Join-Path $Rumah 'app\ffmpeg\bin\ffprobe.exe'
    $ukuran = (& $probe -v error -select_streams v:0 -show_entries stream=width,height -of csv=p=0 "$K\video-aaaaaaaaaaaaaaaaaaaa.mp4" | Out-String).Trim()
    if ($ukuran -ne '720,1280') { Gagal "ukuran video $ukuran" }
    Write-Host (Jalankan-Cmd @('log'))

    Write-Host '== agen berhenti sendiri setelah perangkat dihapus (API menjawab 401)'
    for ($i = 0; $i -lt 30 -and (Agen-Jalan); $i++) { Start-Sleep -Seconds 1 }
    if (Agen-Jalan) { Gagal 'agen masih jalan setelah 401' }

    Write-Host '== jalankan lagi dengan kode lama (perintah yang sama): sambungan lama dipakai, tanpa perangkat ganda'
    $akhir = Pasang 'SUDAHDIPAKAI' "$K\pasang-kode-lama.txt"
    if (-not $akhir.StartsWith('AM-RENDER-SIAP ')) { Gagal "kode lama + agen.json sah harus tetap siap: $akhir" }
    if (-not (Select-String -Path "$K\pasang-kode-lama.txt" -SimpleMatch 'kode tidak dipakai' -Quiet)) { Gagal 'tidak ada kabar kode tidak dipakai' }
    if ((Get-Content "$K\catatan.json" -Raw) -notmatch '"sambung": 1[,}]') { Gagal 'sambung dipanggil lagi (perangkat ganda)' }
    for ($i = 0; $i -lt 30 -and (Agen-Jalan); $i++) { Start-Sleep -Seconds 1 }

    Write-Host '== perangkat dihapus + kode salah: gagal sebelum unduhan besar, dengan petunjuk minta kode baru'
    Set-Content -Path "$K\dihapus" -Value ''
    $akhir = Pasang 'SALAH' "$K\pasang2.txt"
    if ($akhir -ne 'AM-RENDER-GAGAL Kode salah atau sudah diganti. Kode berlaku 10 menit dan sekali pakai: minta kode baru (ketik .amsetup di WhatsApp, atau salin dari panel) lalu jalankan lagi. Yang sudah diunduh tidak diunduh ulang') { Gagal "pesan kode salah tidak sesuai: $akhir" }
    if (Select-String -Path "$K\pasang2.txt" -Pattern 'AbsentMotion|ffmpeg' -Quiet) { Gagal 'sambung harus dicoba sebelum unduhan ffmpeg/AbsentMotion' }

    Write-Host '== perangkat dihapus + kode baru: tersambung lagi'
    $akhir = Pasang 'UJI' "$K\pasang-baru.txt"
    if (-not $akhir.StartsWith('AM-RENDER-SIAP ')) { Gagal "kode baru setelah dihapus harus siap: $akhir" }
    if ((Get-Content "$K\catatan.json" -Raw) -notmatch '"sambung": 2[,}]') { Gagal 'sambung harus dipanggil sekali lagi' }
    for ($i = 0; $i -lt 30 -and (Agen-Jalan); $i++) { Start-Sleep -Seconds 1 }
    Write-Host '== hapus'
    Write-Host (Jalankan-Cmd @('hapus'))
    if (Test-Path $Rumah) { Gagal "$Rumah masih ada" }
    if (Test-Path $startup) { Gagal 'pintasan Startup masih ada' }
    if (([Environment]::GetEnvironmentVariable('Path', 'User') -split ';') -contains $Rumah) { Gagal 'PATH pengguna masih memuat folder am-render' }
    Write-Host 'PASANG-OK'
} finally {
    if ($api -and -not $api.HasExited) { Stop-Process -Id $api.Id -Force -ErrorAction SilentlyContinue }
    Get-CimInstance Win32_Process -Filter "Name='javaw.exe' OR Name='java.exe'" | Where-Object { $_.CommandLine -like "*$Rumah*" } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
}
