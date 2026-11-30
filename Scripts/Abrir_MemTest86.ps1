# =====================================================================
#  Abrir_MemTest86.ps1 - Abre imageUSB para crear el pendrive de MemTest86 (Nitrit0)
#  En los packs la imagen (1 GB casi vacío) viaja comprimida: se extrae en la carpeta temporal de este equipo, se abre imageUSB
#  y al cerrarlo se borra. En el kit de trabajo, con la imagen sin comprimir, se abre directamente. Este script no escribe en ningún USB:
#  eso lo hace imageUSB cuando la persona elige la unidad.
#  Salida: 0 bien · 1 error · 2 cancelado
# =====================================================================
[CmdletBinding()]
param()
if (-not (Get-Command Write-Log -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'Comun.ps1'); Initialize-Kit (Split-Path -Parent $PSScriptRoot) }
$E = $Global:E

$rel = 'Apps\Memoria\memtest86-usb\imageUSB.exe'
$exe = Join-Path $Global:NitKit.Raiz $rel
$img = Join-Path (Split-Path -Parent $exe) 'memtest86-usb.img'
$zip = "$img.zip"
if (-not (Test-Path -LiteralPath $exe) -or -not ((Test-Path -LiteralPath $img) -or (Test-Path -LiteralPath $zip))) { Exit-Kit 'Error' 'MemTest86 no está en la carpeta Apps del kit.' }

# La app ya no abre el .exe por sí misma: la huella se comprueba aquí, antes de ejecutarlo
$huella = $null
try { $huella = (Get-Content -LiteralPath (Join-Path $Global:NitKit.Datos 'Integridad.json') -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json | Where-Object { $_.R -eq $rel }).H } catch { }
function Test-Huella([string]$Ruta) { $huella -and (Get-FileHash -LiteralPath $Ruta -Algorithm SHA256).Hash -eq $huella }
if (-not (Test-Huella $exe)) { Exit-Kit 'Error' 'imageUSB.exe no coincide con la huella del kit (Integridad.json): no se abre.' }

$temporal = $null
try {
    if (-not (Test-Path -LiteralPath $img)) {
        $temporal = Join-Path $env:TEMP 'Nitrit0_Cache\MemTest86'
        if (Test-Path -LiteralPath $temporal) { Remove-Item -LiteralPath $temporal -Recurse -Force -ErrorAction SilentlyContinue }
        New-Item -ItemType Directory -Force $temporal | Out-Null
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $z = [IO.Compression.ZipFile]::OpenRead($zip)
        try {
            $entrada = $z.GetEntry('memtest86-usb.img')
            if (-not $entrada) { Exit-Kit 'Error' 'El archivo comprimido no lleva la imagen de MemTest86.' }
            $libre = (New-Object IO.DriveInfo ([IO.Path]::GetPathRoot($temporal))).AvailableFreeSpace
            if ($libre -lt ($entrada.Length + 200MB)) { Exit-Kit 'Error' ("Hace falta {0:N1} GB libres en el disco del sistema para extraer la imagen." -f (($entrada.Length + 200MB) / 1GB)) }
            Write-Output "  $($E.Reloj) Extrayendo la imagen (queda en la carpeta temporal mientras uses imageUSB)…"
            $destino = Join-Path $temporal 'memtest86-usb.img'
            $de = $entrada.Open(); $a = [IO.File]::Create($destino)
            try {
                $b = New-Object byte[] 8388608; $hecho = 0L; $ultimo = -1
                while (($n = $de.Read($b, 0, $b.Length)) -gt 0) { $a.Write($b, 0, $n); $hecho += $n; $pct = [int](100 * $hecho / $entrada.Length); if ($pct -ne $ultimo) { $ultimo = $pct; Write-Progreso $pct 100 'Extrayendo MemTest86' } }
            } finally { $a.Dispose(); $de.Dispose() }
            if ((Get-Item -LiteralPath $destino).Length -ne $entrada.Length) { Exit-Kit 'Error' 'La imagen no se extrajo entera.' }
        } finally { $z.Dispose() }
        $copia = Join-Path $temporal 'imageUSB.exe'
        Copy-Item -LiteralPath $exe -Destination $copia -Force
        if (-not (Test-Huella $copia)) { Exit-Kit 'Error' 'La copia de imageUSB.exe no coincide con la huella del kit.' }
        $exe = $copia; $img = $destino
    }
    Write-Output "  $($E.Info) En imageUSB: marca la unidad USB (se borra entera), «Write image to USB drive» y elige este archivo:"
    Write-Output "      $img"
    try { $p = Start-Process -FilePath $exe -WorkingDirectory (Split-Path -Parent $img) -PassThru -ErrorAction Stop }
    catch { Exit-Kit 'Cancelado' "No se abrió imageUSB (¿se rechazó el permiso de administrador?): $($_.Exception.Message)" }
    if ($temporal) { Write-Output "  $($E.Reloj) Cierra imageUSB cuando termines: entonces se borra la imagen temporal."; $p.WaitForExit() }
    Write-Output "  $($E.OK) Hecho."
    Write-Log 'Abrir_MemTest86: imageUSB abierto'
} finally {
    if ($temporal -and (Test-Path -LiteralPath $temporal)) { Remove-Item -LiteralPath $temporal -Recurse -Force -ErrorAction SilentlyContinue }
}
exit 0
