# am-render (Windows): atur agen render Alight Motion di komputer ini (dipasang oleh am.ps1).
#   am-render mulai      nyalakan agen di latar (juga otomatis setelah login)
#   am-render berhenti   matikan agen (dan tidak jalan otomatis lagi)
#   am-render status     tersambung atau tidak, sedang merender apa
#   am-render log [-f]   catatan agen (-f: ikuti terus)
#   am-render hapus      matikan agen lalu hapus semua berkasnya dari komputer ini
#   am-render versi
# Dipanggil lewat am-render.cmd di folder am-render (bawaan %LOCALAPPDATA%\am-render, ada di PATH pengguna).
$AKAR = $PSScriptRoot
$RUMAH = Split-Path -Parent $AKAR
$env:AM_RUMAH = $RUMAH
$JAVA = Join-Path $AKAR 'jre-agen\bin\java.exe'
$JAVAW = Join-Path $AKAR 'jre-agen\bin\javaw.exe'
$JAR = Join-Path $AKAR 'am-agen.jar'
$LNK = Join-Path ([Environment]::GetFolderPath('Startup')) 'am-render.lnk'
$Perintah = "$($args[0])"
$Opsi = "$($args[1])"

function Agen {
    @(Get-CimInstance Win32_Process -Filter "Name='javaw.exe' OR Name='java.exe'" |
        Where-Object { $_.CommandLine -and $_.CommandLine.Contains($JAR) -and $_.CommandLine -match '\bjalan\b' })
}

function Pintasan {
    # Pintasan Startup tidak membawa AM_RUMAH: agen memakai folder bawaan %LOCALAPPDATA%\am-render.
    $ws = New-Object -ComObject WScript.Shell
    $l = $ws.CreateShortcut($LNK)
    $l.TargetPath = $JAVAW
    $l.Arguments = '-jar "' + $JAR + '" jalan'
    $l.WorkingDirectory = $AKAR
    $l.WindowStyle = 7
    $l.Description = 'am-render (render Alight Motion untuk SairiHost)'
    $l.Save()
}

function Mulai {
    if (-not (Test-Path (Join-Path $RUMAH 'agen.json'))) { Write-Host 'Belum tersambung. Jalankan lagi perintah pasang dari panel.'; return 1 }
    Pintasan
    if (@(Agen).Count -gt 0) { Write-Host 'Agen sudah jalan.'; return 0 }
    # ShellExecute: javaw tidak mewarisi handle stdout pemanggil (Start-Process di PS 5.1 mewarisinya, sehingga
    # pemanggil yang membaca stdout, mis. am.ps1, ikut menunggu sampai agen mati).
    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = $JAVAW
    $psi.Arguments = '-jar "' + $JAR + '" jalan'
    $psi.WorkingDirectory = $AKAR
    $psi.UseShellExecute = $true
    $psi.WindowStyle = 'Hidden'
    [Diagnostics.Process]::Start($psi) | Out-Null
    Write-Host 'Agen jalan di latar (otomatis jalan lagi setelah login).'
    return 0
}

function Berhenti([switch]$Diam) {
    foreach ($p in (Agen)) { & taskkill.exe /T /F /PID $p.ProcessId 2>&1 | Out-Null }
    for ($i = 0; $i -lt 20 -and @(Agen).Count -gt 0; $i++) { Start-Sleep -Milliseconds 500 }
    if (Test-Path $LNK) { Remove-Item -Force $LNK }
    if (-not $Diam) { Write-Host 'Agen berhenti.' }
}

function Hapus {
    Berhenti -Diam
    $jalur = [Environment]::GetEnvironmentVariable('Path', 'User')
    if ($jalur) {
        $baru = (($jalur -split ';') | Where-Object { $_ -and $_.TrimEnd('\') -ne $RUMAH.TrimEnd('\') }) -join ';'
        if ($baru -ne $jalur) { [Environment]::SetEnvironmentVariable('Path', $baru, 'User') }
    }
    # jaga-jaga: hanya hapus folder yang memang folder am-render
    if ((Test-Path (Join-Path $RUMAH 'am-render.cmd')) -and ((Split-Path -Leaf $AKAR) -eq 'app')) {
        for ($i = 0; $i -lt 10 -and (Test-Path $RUMAH); $i++) {
            Remove-Item -Recurse -Force -LiteralPath $RUMAH -ErrorAction SilentlyContinue
            if (Test-Path $RUMAH) { Start-Sleep -Milliseconds 500 }
        }
    }
    if (Test-Path $RUMAH) { Write-Host "Sebagian berkas di $RUMAH belum bisa dihapus. Tutup program lain yang memakainya lalu hapus folder itu."; return 1 }
    Write-Host 'am-render sudah dihapus dari komputer ini. Hapus juga perangkat ini dari panel kalau belum.'
    return 0
}

$kode = 0
switch ($Perintah) {
    'mulai' { $kode = Mulai }
    'berhenti' { Berhenti }
    'status' {
        $teks = (& $JAVA -jar $JAR status 2>&1 | ForEach-Object { "$_" })
        if (@(Agen).Count -gt 0) { $teks | ForEach-Object { Write-Host $_ } }
        else {
            $teks | Where-Object { $_ -notlike '*jalan dan tersambung*' } | ForEach-Object { Write-Host $_ }
            Write-Host 'Agen tidak jalan. Nyalakan dengan: am-render mulai'
        }
    }
    'log' {
        $f = Join-Path $RUMAH 'log.txt'
        if (-not (Test-Path $f)) { Write-Host 'Belum ada catatan.' }
        elseif ($Opsi -eq '-f') { Get-Content $f -Tail 40 -Wait }
        else { Get-Content $f -Tail 40 | ForEach-Object { Write-Host $_ } }
    }
    'hapus' { $kode = Hapus }
    'versi' { Write-Host 'am-render 0.2.1'; & $JAVA -jar $JAR versi }
    'cek' { & $JAVA -jar $JAR cek; exit $LASTEXITCODE }
    default { Write-Host 'Pakai: am-render mulai | berhenti | status | log [-f] | hapus | versi'; $kode = 2 }
}
exit $kode
