# Render adegan uji dengan AmRender di Windows, simpan frame 0, 15, 29 sebagai PNG.
# Pakai: powershell -File render-uji.ps1 -AM <folder-app-AbsentMotion> -Keluar <folder-keluar>
#   <folder-app-AbsentMotion> = folder berisi *.jar dan resources\ (di bundel Windows: ...\app).
#   Java 21+ dari $env:JAVA_HOME (atau $env:AM_JAVA untuk java render), ffmpeg dari PATH.
# Frame mentah java ditulis ke berkas sementara lalu diubah ffmpeg (pipa PowerShell/.NET tidak aman untuk data biner).
param(
    [Parameter(Mandatory = $true)][string]$AM,
    [Parameter(Mandatory = $true)][string]$Keluar
)
$ErrorActionPreference = 'Stop'
$APP = (Resolve-Path $AM).Path
New-Item -ItemType Directory -Force $Keluar | Out-Null
$KELUAR = (Resolve-Path $Keluar).Path
$DI_SINI = Split-Path -Parent $MyInvocation.MyCommand.Path
$AKAR = Split-Path -Parent $DI_SINI
if (-not (Test-Path (Join-Path $APP 'resources'))) { throw "GAGAL: $APP\resources tidak ada" }

$JAVAC = if ($env:JAVA_HOME) { Join-Path $env:JAVA_HOME 'bin\javac.exe' } else { 'javac' }
$JAVA = if ($env:AM_JAVA) { $env:AM_JAVA } elseif ($env:JAVA_HOME) { Join-Path $env:JAVA_HOME 'bin\java.exe' } else { 'java' }

function Kutip([string]$s) { '"' + $s.Replace('"', '\"') + '"' }

$KELAS = Join-Path ([IO.Path]::GetTempPath()) ("amkelas-" + [guid]::NewGuid())
$FRAME = Join-Path ([IO.Path]::GetTempPath()) ("amframe-" + [guid]::NewGuid())
New-Item -ItemType Directory -Force $KELAS, $FRAME | Out-Null
try {
    & $JAVAC -nowarn --release 21 -d $KELAS -cp "$APP\*" (Join-Path $AKAR 'AmRender.java')
    if ($LASTEXITCODE -ne 0) { throw "GAGAL: javac exit $LASTEXITCODE" }

    $LEBAR = 720; $TINGGI = 1280; $FPS = 30; $JUMLAH = 30
    $argJava = @('-XX:+UseSerialGC', '-Djava.awt.headless=true',
        ('-Dcompose.application.resources.dir=' + (Join-Path $APP 'resources')),
        ('-Dskiko.library.path=' + $APP),
        '--enable-native-access=ALL-UNNAMED',
        '-cp', ($KELAS + ';' + $APP + '\*'),
        'AmRender', (Join-Path $DI_SINI 'adegan.xml'), "$FPS", "$LEBAR", "$TINGGI", '0', "$JUMLAH")
    if ($env:JAVA_OPSI) { $argJava = ($env:JAVA_OPSI -split ' ') + $argJava }
    $argFf = @('-hide_banner', '-loglevel', 'error', '-f', 'rawvideo', '-pix_fmt', 'bgra', '-s', "${LEBAR}x${TINGGI}",
        '-r', "$FPS", '-i', '-', '-start_number', '0', (Join-Path $FRAME 'f%02d.png'))

    $pj = New-Object Diagnostics.ProcessStartInfo
    $pj.FileName = $JAVA; $pj.Arguments = ($argJava | ForEach-Object { Kutip $_ }) -join ' '
    $pj.UseShellExecute = $false; $pj.RedirectStandardOutput = $true; $pj.RedirectStandardError = $true
    # Frame mentah ditulis ke berkas dulu: StandardInput .NET Framework menambah BOM UTF-8 (3 byte) di depan aliran.
    $MENTAH = Join-Path $FRAME 'frame.raw'
    $argFf[$argFf.IndexOf('-')] = $MENTAH

    $mulai = Get-Date
    $jv = [Diagnostics.Process]::Start($pj)
    $galat = $jv.StandardError.ReadToEndAsync()
    $fs = [IO.File]::Create($MENTAH)
    try { $jv.StandardOutput.BaseStream.CopyTo($fs) } finally { $fs.Close() }
    $jv.WaitForExit()
    [IO.File]::WriteAllText((Join-Path $KELUAR 'log.txt'), $galat.Result)
    if ($jv.ExitCode -ne 0) {
        Write-Host ($galat.Result.Split("`n") | Select-Object -Last 30 | Out-String)
        throw "GAGAL: java=$($jv.ExitCode)"
    }
    $selesai = Get-Date
    & (Get-Command ffmpeg).Source @argFf
    if ($LASTEXITCODE -ne 0) { throw "GAGAL: ffmpeg=$LASTEXITCODE" }
    foreach ($n in '00', '15', '29') {
        $f = Join-Path $FRAME "f$n.png"
        if (-not (Test-Path $f)) { throw "GAGAL: frame $n tidak ada" }
        Copy-Item $f (Join-Path $KELUAR "f$n.png")
    }
    $dpf = '{0:0.000}' -f (($selesai - $mulai).TotalSeconds / $JUMLAH)
    [IO.File]::WriteAllText((Join-Path $KELUAR 'waktu.txt'), "$dpf`n")
    $galat.Result.Split("`n") | Where-Object { $_ -match '^(INFO|MIGRASI|SELESAI)' } | ForEach-Object { Write-Host $_ }
    Write-Host "OK detik/frame=$dpf -> $KELUAR"
} finally {
    Remove-Item -Recurse -Force $KELAS, $FRAME -ErrorAction SilentlyContinue
}
