# Pasang am-render di Windows: render proyek Alight Motion di komputer sendiri (gratis), tersambung ke SairiHost.
#   $env:AM_KODE='KODE'; irm https://sairihost.com/am.ps1 | iex
# Kode diambil dari panel bot (menu Alight Motion > Render di perangkat sendiri). Jalan di PowerShell 5.1 (Windows 10).
# Baris terakhir selalu salah satu dari:
#   AM-RENDER-SIAP <nama perangkat>
#   AM-RENDER-GAGAL <alasan>
# Env (untuk uji): AM_API, AM_RILIS, AM_RESMI (rilis AbsentMotion), AM_TEMURIN (API Adoptium), AM_FFMPEG (zip ffmpeg),
#   AM_NAMA, AM_RUMAH (bawaan %LOCALAPPDATA%\am-render).
& {
    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue'
    $VERSI = '0.2.1'
    $AM_VERSI = '5.6.4'
    function Pilih($a, $b) { if ([string]::IsNullOrWhiteSpace($a)) { $b } else { $a.TrimEnd('/') } }
    $RILIS = Pilih $env:AM_RILIS "https://github.com/sairidev/am-render-lokal/releases/download/v$VERSI"
    $RESMI = Pilih $env:AM_RESMI "https://github.com/Comett1225/AbsentMotion/releases/download/v$AM_VERSI"
    $ADOPTIUM = Pilih $env:AM_TEMURIN 'https://api.adoptium.net/v3/assets/latest/21/hotspot'
    $FFMPEG = Pilih $env:AM_FFMPEG 'https://www.gyan.dev/ffmpeg/builds/ffmpeg-release-essentials.zip'
    $API = Pilih $env:AM_API 'https://api.sairihost.com'

    function Gagal([string]$m) { throw ('AMGAGAL:' + $m) }
    function Info([string]$m) { Write-Host "== $m" }

    function Ambil([string]$url, [string]$ke, [string]$sha) {
        $nama = [IO.Path]::GetFileName(([Uri]$url).LocalPath)
        for ($i = 1; $i -le 3; $i++) {
            try { (New-Object Net.WebClient).DownloadFile($url, $ke); break }
            catch { if ($i -eq 3) { Gagal "unduh $nama gagal (cek internet lalu ulangi)" }; Start-Sleep -Seconds 3 }
        }
        if ((Get-FileHash -LiteralPath $ke -Algorithm SHA256).Hash.ToLower() -ne $sha.Trim().ToLower()) {
            Remove-Item -Force -LiteralPath $ke
            Gagal "berkas $nama rusak atau berubah (sha256 tidak cocok), ulangi lagi nanti"
        }
    }
    function Teks([string]$url, [string]$apa) {
        try { (New-Object Net.WebClient).DownloadString($url) } catch { Gagal "unduh $apa gagal (cek internet lalu ulangi)" }
    }
    function ShaDi([string]$isi, [string]$nama) {
        foreach ($b in ($isi -split "`n")) {
            $p = $b.Trim() -split '\s+', 2
            if ($p.Count -eq 2 -and $p[1].TrimStart('*') -eq $nama) { return $p[0] }
        }
        Gagal "$nama tidak ada di daftar sha256"
    }
    function Sudah([string]$n, [string]$s) { $f = Join-Path $AKAR ".ok\$n"; (Test-Path $f) -and ((Get-Content $f -Raw).Trim() -eq $s) }
    function Tandai([string]$n, [string]$s) { Set-Content -Path (Join-Path $AKAR ".ok\$n") -Value $s -Encoding Ascii }
    function Bongkar-Zip([string]$zip, [string]$ke) {
        if (Test-Path $ke) { Remove-Item -Recurse -Force -LiteralPath $ke }
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        try { [IO.Compression.ZipFile]::ExtractToDirectory($zip, $ke) } catch { Gagal "bongkar $([IO.Path]::GetFileName($zip)) gagal (ruang penyimpanan penuh?)" }
    }
    # pindahkan folder "rumah" dari sebuah program (folder yang berisi bin\<exe>) hasil bongkar ke $tujuan
    function Pindah-Rumah([string]$dari, [string]$exe, [string]$tujuan, [string]$apa) {
        $f = Get-ChildItem -LiteralPath $dari -Recurse -Filter $exe | Where-Object { $_.Directory.Name -eq 'bin' } | Select-Object -First 1
        if (-not $f) { Gagal "isi unduhan $apa tidak dikenali" }
        if (Test-Path $tujuan) { Remove-Item -Recurse -Force -LiteralPath $tujuan }
        Move-Item -LiteralPath $f.Directory.Parent.FullName -Destination $tujuan
    }
    function Kutip([string]$s) { '"' + $s.Replace('"', '\"') + '"' }
    function Jalan([string]$exe, [string[]]$arg) {
        $psi = New-Object Diagnostics.ProcessStartInfo
        $psi.FileName = $exe
        $psi.Arguments = ($arg | ForEach-Object { Kutip $_ }) -join ' '
        $psi.UseShellExecute = $false
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.CreateNoWindow = $true
        $psi.EnvironmentVariables['AM_RUMAH'] = $RUMAH
        $p = [Diagnostics.Process]::Start($psi)
        $o = $p.StandardOutput.ReadToEndAsync()
        $e = $p.StandardError.ReadToEnd()
        $p.WaitForExit()
        @{ kode = $p.ExitCode; teks = ($o.Result + $e) }
    }
    function Agen-Jalan {
        $jar = Join-Path $AKAR 'am-agen.jar'
        @(Get-CimInstance Win32_Process -Filter "Name='javaw.exe' OR Name='java.exe'" |
            Where-Object { $_.CommandLine -and $_.CommandLine.Contains($jar) -and $_.CommandLine -match '\bjalan\b' })
    }
    function Hentikan-Agen { foreach ($p in (Agen-Jalan)) { & taskkill.exe /T /F /PID $p.ProcessId 2>&1 | Out-Null }; Start-Sleep -Milliseconds 500 }

    try {
        $KODE = ("$env:AM_KODE" -replace '\s', '').ToUpper()
        if (-not $KODE) { Gagal 'kode perangkat tidak ada. Salin perintah lengkap dari panel, atau ketik .amsetup di WhatsApp' }
        if ($KODE -notmatch '^[A-Z0-9]+$') { Gagal 'kode perangkat tidak valid. Salin perintah lengkap dari panel' }
        if (-not [Environment]::Is64BitOperatingSystem -or $env:PROCESSOR_ARCHITECTURE -eq 'ARM64' -or $env:PROCESSOR_ARCHITEW6432 -eq 'ARM64') {
            Gagal 'Windows ini belum didukung (perlu Windows 64-bit x86)'
        }
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $RUMAH = Pilih $env:AM_RUMAH (Join-Path $env:LOCALAPPDATA 'am-render')
        $AKAR = Join-Path $RUMAH 'app'
        $T = Join-Path $RUMAH '.unduh'
        try { New-Item -ItemType Directory -Force (Join-Path $AKAR '.ok'), $T | Out-Null } catch { Gagal "tidak bisa membuat folder $RUMAH" }

        try {
            Info "unduh daftar rilis am-render $VERSI"
            $kita = Teks "$RILIS/SHA256SUMS.txt" 'daftar rilis'
            foreach ($n in 'am-agen.jar', 'am-render.ps1', 'bongkar-ampack.ps1', 'AmRender-kelas.zip') {
                $s = ShaDi $kita $n
                if (Sudah $n $s) { continue }
                if ($n -eq 'am-agen.jar') { Hentikan-Agen }
                Ambil "$RILIS/$n" (Join-Path $T $n) $s
                if ($n -eq 'AmRender-kelas.zip') { Bongkar-Zip (Join-Path $T $n) (Join-Path $AKAR 'kelas') }
                else { Move-Item -Force -LiteralPath (Join-Path $T $n) -Destination (Join-Path $AKAR $n) }
                Tandai $n $s
            }

            $j = $null
            try { $j = (Teks "$ADOPTIUM`?architecture=x64&image_type=jre&os=windows&vendor=eclipse" 'data Java') | ConvertFrom-Json } catch { Gagal 'tidak bisa menghubungi api.adoptium.net (unduhan Java)' }
            $pk = @($j)[0].binary.package
            if (-not $pk -or $pk.link -notlike '*.zip' -or "$($pk.checksum)".Length -ne 64) { Gagal 'data unduhan Java dari Adoptium tidak terbaca' }
            if ((Sudah 'java' $pk.checksum) -and (Test-Path (Join-Path $AKAR 'jre-agen\bin\javaw.exe'))) { Info 'Java sudah terpasang' } else {
                Info 'unduh Java 21 (Temurin, sekali saja)'
                Hentikan-Agen
                Ambil $pk.link (Join-Path $T 'jre.zip') $pk.checksum
                Bongkar-Zip (Join-Path $T 'jre.zip') (Join-Path $T 'jre')
                Pindah-Rumah (Join-Path $T 'jre') 'java.exe' (Join-Path $AKAR 'jre-agen') 'Java'
                Tandai 'java' $pk.checksum
            }

            # Sambung sebelum unduhan besar (ffmpeg, AbsentMotion): kode pengguna hanya berlaku 10 menit.
            # Sudah pernah tersambung dan sambungannya masih berlaku: pakai lagi (perintah yang sama dijalankan
            # lagi; kode sekali pakai sudah terpakai). Perangkat sudah dihapus: buang agen.json, pakai kode ini.
            Info 'sambungkan ke SairiHost'
            $javaAgen = Join-Path $AKAR 'jre-agen\bin\java.exe'
            $agenJson = Join-Path $RUMAH 'agen.json'
            $nama = $null
            if ((Test-Path $agenJson) -and ((Get-Content -Raw $agenJson) -match '"token"')) {
                $c = Jalan $javaAgen @('-jar', (Join-Path $AKAR 'am-agen.jar'), 'cek')
                if ($c.kode -eq 3) { Remove-Item -Force -LiteralPath $agenJson }
                else {
                    $nama = (($c.teks -split "`r?`n") | Where-Object { $_ -like 'Tersambung sebagai *' } | Select-Object -Last 1)
                    $nama = if ($nama) { $nama.Substring(19).Trim() } else { $env:COMPUTERNAME }
                    Write-Host 'Sudah tersambung sebelumnya, sambungan lama dipakai lagi.'
                    Write-Host 'Catatan: kode tidak dipakai karena perangkat ini sudah tersambung. Untuk pindah ke kode lain, jalankan dulu: am-render hapus'
                }
            }
            if (-not $nama) {
                $arg = @('-jar', (Join-Path $AKAR 'am-agen.jar'), 'sambung', $KODE, '--api', $API)
                if ($env:AM_NAMA) { $arg += @('--nama', $env:AM_NAMA) }
                $r = Jalan $javaAgen $arg
                if ($r.kode -ne 0) {
                    $m = ($r.teks -split "`r?`n") | Where-Object { $_ -like 'GAGAL: *' } | Select-Object -Last 1
                    if ($m) {
                        $m = $m.Substring(7).Trim()
                        if ($m.StartsWith('Kode')) { $m = "$m. Kode berlaku 10 menit dan sekali pakai: minta kode baru (ketik .amsetup di WhatsApp, atau salin dari panel) lalu jalankan lagi. Yang sudah diunduh tidak diunduh ulang" }
                        Gagal $m
                    }
                    $akhir = ($r.teks -split "`r?`n") | Where-Object { $_.Trim() -and $_ -notmatch '^\s+at ' } | Select-Object -Last 1
                    Gagal "tidak bisa menghubungi $API ($akhir)"
                }
                $nama = (($r.teks -split "`r?`n") | Where-Object { $_ -like 'Tersambung sebagai *' } | Select-Object -Last 1)
                $nama = if ($nama) { $nama.Substring(19).Trim() } else { $env:COMPUTERNAME }
            }
            $sf = ((Teks "$FFMPEG.sha256" 'sha256 ffmpeg').Trim() -split '\s+')[0]
            if ($sf.Length -ne 64) { Gagal 'sha256 ffmpeg tidak terbaca' }
            if ((Sudah 'ffmpeg' $sf) -and (Test-Path (Join-Path $AKAR 'ffmpeg\bin\ffmpeg.exe'))) { Info 'ffmpeg sudah terpasang' } else {
                Info 'unduh ffmpeg (sekali saja, sekitar 110 MB)'
                Hentikan-Agen
                Ambil $FFMPEG (Join-Path $T 'ffmpeg.zip') $sf
                Bongkar-Zip (Join-Path $T 'ffmpeg.zip') (Join-Path $T 'ffmpeg')
                Pindah-Rumah (Join-Path $T 'ffmpeg') 'ffmpeg.exe' (Join-Path $AKAR 'ffmpeg') 'ffmpeg'
                Tandai 'ffmpeg' $sf
            }

            $nb = "AbsentMotion-$AM_VERSI-windows-x64.ampack"
            $sb = ShaDi (Teks "$RESMI/SHA256SUMS.txt" 'daftar sha256 AbsentMotion') $nb
            if ((Sudah 'bundel' $sb) -and (Test-Path (Join-Path $AKAR 'AbsentMotion'))) { Info 'AbsentMotion sudah terpasang' } else {
                Info "unduh AbsentMotion $AM_VERSI ($nb, sekali saja)"
                Hentikan-Agen
                Ambil "$RESMI/$nb" (Join-Path $T $nb) $sb
                $tujuan = Join-Path $AKAR 'AbsentMotion'
                if (Test-Path $tujuan) { Remove-Item -Recurse -Force -LiteralPath $tujuan }
                $r = Jalan 'powershell.exe' @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $AKAR 'bongkar-ampack.ps1'), '-Paket', (Join-Path $T $nb), '-Tujuan', $tujuan)
                if ($r.kode -ne 0) { Write-Host $r.teks; Gagal 'bongkar paket AbsentMotion gagal' }
                Tandai 'bundel' $sb
            }
        } finally {
            if (Test-Path $T) { Remove-Item -Recurse -Force -LiteralPath $T -ErrorAction SilentlyContinue }
        }

        # "hapus" ikut menghapus berkas .cmd ini: (goto) 2>nul mengakhiri batch tanpa membaca berkasnya lagi
        Set-Content -Path (Join-Path $RUMAH 'am-render.cmd') -Encoding Ascii -Value @(
            '@if /i "%~1"=="hapus" powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0app\am-render.ps1" hapus & (goto) 2>nul',
            '@powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0app\am-render.ps1" %* & exit /b')
        $jalur = [Environment]::GetEnvironmentVariable('Path', 'User')
        if (-not (($jalur -split ';') | Where-Object { $_.TrimEnd('\') -eq $RUMAH.TrimEnd('\') })) {
            [Environment]::SetEnvironmentVariable('Path', (@($jalur, $RUMAH) | Where-Object { $_ }) -join ';', 'User')
        }
        if (-not (($env:Path -split ';') -contains $RUMAH)) { $env:Path = "$env:Path;$RUMAH" }

        # agen lama (kalau ada) memakai token lama: hentikan lalu nyalakan lagi dengan sambungan baru
        Hentikan-Agen
        $r = Jalan 'powershell.exe' @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $AKAR 'am-render.ps1'), 'mulai')
        Write-Host $r.teks.Trim()
        if ($r.kode -ne 0) { Gagal 'agen tidak bisa dinyalakan (lihat: am-render log)' }
        Write-Host 'Atur agen dengan: am-render status | log | berhenti | mulai | hapus (buka jendela PowerShell/CMD baru dulu)'
        Write-Host ''
        Write-Host "AM-RENDER-SIAP $nama"
    } catch {
        $m = "$($_.Exception.Message)"
        if ($m.StartsWith('AMGAGAL:')) { $m = $m.Substring(8) } else { $m = "kesalahan tak terduga: $m" }
        Write-Host ''
        Write-Host "AM-RENDER-GAGAL $m"
    }
}
