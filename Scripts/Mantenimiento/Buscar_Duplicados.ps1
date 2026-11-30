# =====================================================================
#  Buscar_Duplicados.ps1 - Qué archivos están repetidos y cuánto ocupan de más (Nitrit0)
#  Cuándo usarlo: falta espacio y se sospecha de fotos, vídeos o descargas copiadas varias veces.
#  Solo lee: no borra, no mueve y no cambia nada. Deja un informe para decidir a mano.
#  No entra en enlaces a otras carpetas ni abre archivos que solo están en la nube (OneDrive los descargaría).
#  Parámetros: -Carpeta <rutas>  -MinimoMB <n>  -SinPreguntas (busca en las carpetas personales sin preguntar)
#  Salida: 0 bien · 1 no se pudo leer ninguna carpeta · 2 cancelado
# =====================================================================
[CmdletBinding()]
param([string[]]$Carpeta, [ValidateRange(0, 100000)][double]$MinimoMB = 1, [switch]$SinPreguntas)
if (-not (Get-Command Write-Log -ErrorAction SilentlyContinue)) { . (Join-Path (Split-Path -Parent $PSScriptRoot) 'Comun.ps1'); Initialize-Kit (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) }
$E = $Global:E

if (-not $Carpeta) {
    $elegida = $null
    if (-not $SinPreguntas -and -not $env:NIT_SIN_PREGUNTAS) {
        Add-Type -AssemblyName System.Windows.Forms
        $r = [Windows.Forms.MessageBox]::Show("¿Buscar en tus carpetas personales (Escritorio, Documentos, Imágenes, Vídeos, Música y Descargas)?`n`nSí: carpetas personales.`nNo: elegir otra carpeta o unidad.", 'Archivos duplicados', 'YesNoCancel', 'Question')
        if ($r -eq 'Cancel') { Exit-Kit 'Cancelado' 'Búsqueda cancelada.' }
        if ($r -eq 'No') {
            $d = New-Object Windows.Forms.FolderBrowserDialog; $d.Description = 'Carpeta o unidad donde buscar duplicados'; $d.ShowNewFolderButton = $false
            if ($d.ShowDialog() -ne 'OK') { Exit-Kit 'Cancelado' 'Búsqueda cancelada.' }
            $elegida = $d.SelectedPath
        }
    }
    $Carpeta = if ($elegida) { @($elegida) } else {
        $cu = Get-CarpetasUsuario; @('Desktop', 'Documents', 'Pictures', 'Videos', 'Music', 'Downloads' | ForEach-Object { $cu[$_] })
    }
}
$raices = @($Carpeta | Where-Object { $_ -and (Test-Path -LiteralPath $_ -PathType Container) } | ForEach-Object { (Get-Item -LiteralPath $_ -Force).FullName.TrimEnd('\') + '\' } | Sort-Object -Unique)
# Una carpeta dentro de otra de la lista se contaría dos veces (cada archivo saldría duplicado consigo mismo)
$raices = @($raices | Where-Object { $h = $_; -not ($raices | Where-Object { $_ -ne $h -and $h.StartsWith($_, [StringComparison]::OrdinalIgnoreCase) }) })
if (-not $raices.Count) { Exit-Kit 'Error' 'No se encontró ninguna carpeta donde buscar.' }

Write-Output "========================================================"
Write-Output "  $($E.Lupa) ARCHIVOS DUPLICADOS (solo lectura)"
Write-Output "========================================================"
foreach ($x in $raices) { Write-Output "  $($E.Info) $x" }

# Windows, programas y papelera: sus repeticiones son normales y no se deben tocar
$fuera = @($env:SystemRoot, $env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramData, (Join-Path $env:SystemDrive '$Recycle.Bin')) | Where-Object { $_ } | ForEach-Object { $_.TrimEnd('\') + '\' }
$minimo = [long][math]::Max(1, $MinimoMB * 1MB)
$soloNube = 0x00001000 -bor 0x00040000 -bor 0x00400000   # Offline, RecallOnOpen, RecallOnDataAccess
$porTamano = @{}; $vistos = 0; $nube = 0; $sinLeer = 0; $enlazados = 0
$pila = New-Object Collections.Generic.Stack[string]
foreach ($x in $raices) { $pila.Push($x) }
while ($pila.Count) {
    $dir = $pila.Pop()
    $err = $null
    $hijos = @(Get-ChildItem -LiteralPath $dir -Force -ErrorAction SilentlyContinue -ErrorVariable err)
    if ($err) { $sinLeer++ }
    foreach ($h in $hijos) {
        if ($h.PSIsContainer) {
            if ($h.LinkType -in 'Junction', 'SymbolicLink') { continue }
            if ($h.Name -eq 'AppData' -or $h.Name -eq '.git' -or $h.Name -eq 'node_modules') { continue }
            $con = $h.FullName.TrimEnd('\') + '\'
            if ($fuera | Where-Object { $con.StartsWith($_, [StringComparison]::OrdinalIgnoreCase) }) { continue }
            $pila.Push($h.FullName); continue
        }
        if ($h.LinkType -eq 'SymbolicLink' -or ($h.Attributes -band [IO.FileAttributes]::System)) { continue }
        if (([int]$h.Attributes -band $soloNube)) { $nube++; continue }
        if ($h.Length -lt $minimo) { continue }
        if ($h.LinkType -eq 'HardLink') { $enlazados++; continue }   # varios nombres para un mismo archivo: borrar uno no libera nada
        $vistos++
        if (-not $porTamano.ContainsKey($h.Length)) { $porTamano[$h.Length] = New-Object Collections.Generic.List[string] }
        $porTamano[$h.Length].Add($h.FullName)
        if ($vistos % 2000 -eq 0) { Write-Output "  $($E.Reloj) $vistos archivos mirados…" }
    }
}

# Huella de los primeros 64 KB para descartar rápido; huella completa solo de lo que sigue coincidiendo
function Get-Huella([string]$Ruta, [long]$Bytes) {
    $sha = [Security.Cryptography.SHA256]::Create(); $s = $null
    try {
        $s = New-Object IO.FileStream($Ruta, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite, $(if ($Bytes) { 4096 } else { 1048576 }))   # búfer pequeño en la pasada rápida: con uno de 1 MB se leía 1 MB para usar 64 KB
        if ($Bytes -gt 0) { $b = New-Object byte[] $Bytes; $n = 0; while ($n -lt $b.Length) { $l = $s.Read($b, $n, $b.Length - $n); if ($l -le 0) { break }; $n += $l }; $h = $sha.ComputeHash($b, 0, $n) } else { $h = $sha.ComputeHash($s) }
        [BitConverter]::ToString($h)
    } catch { $null } finally { if ($s) { $s.Dispose() }; $sha.Dispose() }
}
$candidatos = @($porTamano.GetEnumerator() | Where-Object { $_.Value.Count -gt 1 } | Sort-Object { $_.Key } -Descending)
Write-Output "  $($E.Info) $vistos archivos de $MinimoMB MB o más; tamaños que se repiten: $($candidatos.Count)."
$grupos = New-Object Collections.Generic.List[object]
$i = 0
foreach ($c in $candidatos) {
    $i++; Write-Progreso $i $candidatos.Count 'Comparando archivos'
    $rapidas = @{}
    foreach ($r in $c.Value) { $h = Get-Huella $r 65536; if ($h) { if (-not $rapidas.ContainsKey($h)) { $rapidas[$h] = @() }; $rapidas[$h] += $r } else { $sinLeer++ } }
    foreach ($igual in @($rapidas.Values | Where-Object { $_.Count -gt 1 })) {
        $completas = @{}
        foreach ($r in $igual) { $h = Get-Huella $r 0; if ($h) { if (-not $completas.ContainsKey($h)) { $completas[$h] = @() }; $completas[$h] += $r } else { $sinLeer++ } }
        foreach ($g in @($completas.Values | Where-Object { $_.Count -gt 1 })) { $grupos.Add([pscustomobject]@{ Tamano = [long]$c.Key; Rutas = @($g | Sort-Object); Sobra = [long]$c.Key * (@($g).Count - 1) }) }
    }
}
$grupos = @($grupos | Sort-Object Sobra -Descending)
$total = [long](($grupos | Measure-Object Sobra -Sum).Sum)
function Format-Tam([long]$b) { if ($b -ge 1GB) { '{0:N2} GB' -f ($b / 1GB) } elseif ($b -ge 1MB) { '{0:N1} MB' -f ($b / 1MB) } else { '{0:N0} KB' -f ($b / 1KB) } }

Write-Output ""
if (-not $grupos.Count) {
    Write-Output "  $($E.OK) No hay archivos repetidos de $MinimoMB MB o más en esas carpetas."
} else {
    Write-Output "  $($E.Disco) $($grupos.Count) grupo(s) de archivos iguales. Dejando una copia de cada uno sobrarían $(Format-Tam $total)."
    foreach ($g in @($grupos | Select-Object -First 15)) {
        Write-Output ""
        Write-Output "  $(Format-Tam $g.Tamano) × $($g.Rutas.Count)"
        foreach ($r in $g.Rutas) { Write-Output "      $r" }
    }
    if ($grupos.Count -gt 15) { Write-Output "`n  $($E.Info) El informe trae hasta 500 grupos." }
    $esc = { param($t) ([string]$t).Replace('&', '&amp;').Replace('<', '&lt;').Replace('>', '&gt;') }
    $filas = foreach ($g in @($grupos | Select-Object -First 500)) { "<tr><td>$(Format-Tam $g.Tamano)</td><td>$($g.Rutas.Count)</td><td>$(($g.Rutas | ForEach-Object { & $esc $_ }) -join '<br>')</td></tr>" }
    $html = "<!doctype html><html lang='es'><head><meta charset='utf-8'><title>Archivos duplicados</title><style>body{font-family:Segoe UI,sans-serif;margin:32px;color:#171717}table{border-collapse:collapse;width:100%;font-size:13px}td,th{border-bottom:1px solid #ddd;padding:8px;text-align:left;vertical-align:top;word-break:break-all}td:nth-child(-n+2){white-space:nowrap;word-break:normal}</style></head><body><h1>Archivos duplicados</h1><p>$(& $esc $env:COMPUTERNAME) · $(Get-Date -Format 'dd/MM/yyyy HH:mm') · $($grupos.Count) grupos · sobrarían $(Format-Tam $total).</p><p>No se ha borrado nada. Antes de borrar una copia, comprueba que no la usa un programa o un proyecto.</p><table><tr><th>Tamaño</th><th>Copias</th><th>Dónde están</th></tr>$($filas -join '')</table></body></html>"
    $ruta = Join-Path (Get-CarpetaSalida 'Informes') ("Duplicados_{0}_{1}.html" -f ($env:COMPUTERNAME -replace '[^\w\-]', '_'), (Get-Date -Format 'yyyyMMdd_HHmmss'))
    try { [IO.File]::WriteAllText($ruta, $html, (New-Object Text.UTF8Encoding($true))); Write-Output "`n  $($E.OK) Informe: $ruta"; Open-Informe $ruta }
    catch { Write-Output "  $($E.Aviso) No se pudo guardar el informe: $($_.Exception.Message)" }
}
if ($nube) { Write-Output "  $($E.Info) $nube archivo(s) solo están en la nube y no se han comparado (abrirlos los descargaría)." }
if ($enlazados) { Write-Output "  $($E.Info) $enlazados archivo(s) con enlaces duros (un mismo archivo con varios nombres) no se han comparado." }
if ($sinLeer) { Write-Output "  $($E.Info) $sinLeer carpeta(s) o archivo(s) no se pudieron leer (en uso o sin permiso)." }
Write-Log "Buscar_Duplicados: $vistos archivos, $($grupos.Count) grupos, sobran $total bytes, nube $nube, enlaces duros $enlazados, sin leer $sinLeer"
exit 0
