# =====================================================================
#  Restaurar_Datos_Usuario.ps1 - Vuelca una copia hecha con «Copia de datos del usuario» (Nitrit0)
#  Devuelve Escritorio, Documentos, Imágenes, Vídeos, Música, Descargas y Favoritos al perfil del usuario,
#  en este equipo o en uno nuevo. Nunca sobrescribe: los archivos que ya existen se dejan como están.
#  Los marcadores de Chrome y Edge solo se restauran si el navegador no tiene ya los suyos.
#  Parámetros: -Origen "carpeta Copia_..."  -Usuario "nombre" (por defecto el actual)  -SoloAnalizar (alias -Simular: no copia nada)
#  Salida: 0 bien · 1 error · 2 cancelado
# =====================================================================
[CmdletBinding()]
param([string]$Origen, [string]$Usuario = $env:USERNAME, [Alias('Simular')][switch]$SoloAnalizar)
if (-not (Get-Command Write-Log -ErrorAction SilentlyContinue)) { . (Join-Path (Split-Path -Parent $PSScriptRoot) 'Comun.ps1'); Initialize-Kit (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) }
$E = $Global:E
if ($Usuario -notmatch '^[^\\/:*?"<>|]+$' -or $Usuario -match '^\.+$') { Exit-Kit 'Error' "El nombre de usuario «$Usuario» no es válido: no puede llevar rutas ni caracteres especiales." }
if ($Usuario -ne $env:USERNAME) { Assert-Admin 'restaurar en el perfil de otro usuario' }
$perfil = if ($Usuario -eq $env:USERNAME) { $env:USERPROFILE } else { Join-Path (Split-Path $env:USERPROFILE -Parent) $Usuario }   # la carpeta del perfil no siempre se llama como el usuario
if (-not (Test-Path -LiteralPath $perfil)) { Exit-Kit 'Error' "No existe el perfil $perfil" }
if (-not $Origen) {
    Add-Type -AssemblyName System.Windows.Forms
    try { $fb = New-Object Windows.Forms.FolderBrowserDialog; $fb.Description = 'Elige la carpeta de la copia (se llama Copia_EQUIPO_USUARIO_FECHA)'; $fb.ShowNewFolderButton = $false
        if ($fb.ShowDialog() -ne 'OK') { Exit-Kit 'Cancelado' 'Cancelado: no se ha copiado nada.' }
        $Origen = $fb.SelectedPath } catch { Exit-Kit 'Error' "No se pudo abrir el selector de carpetas: $($_.Exception.Message)" }
}
$carpetas = @('Desktop', 'Documents', 'Pictures', 'Videos', 'Music', 'Downloads', 'Favorites') | Where-Object { Test-Path -LiteralPath (Join-Path $Origen $_) }
if (-not $carpetas) { Exit-Kit 'Error' "En $Origen no hay una copia del kit (faltan Desktop, Documents…). Elige la carpeta Copia_… completa." }
Write-Output "  $($E.Info) Copia: $Origen"; Write-Output "  $($E.Info) Destino: $perfil"
$errores = 0
# Con administrador no se escribe donde diga sin más el registro del usuario (lo puede cambiar él): ni en el sistema, ni en otro perfil, ni a través de enlaces
function Get-PegaDestino([string]$Ruta) {
    if ($Ruta -notmatch '^[A-Za-z]:\\') { return 'no es una carpeta de un disco de este equipo' }
    $d = [IO.Path]::GetFullPath($Ruta).TrimEnd('\') + '\'
    $mio = [IO.Path]::GetFullPath($perfil).TrimEnd('\') + '\'
    if (-not $d.StartsWith($mio, [StringComparison]::OrdinalIgnoreCase)) {
        if ($d -match '~\d') { return 'lleva un nombre corto, que puede esconder otra carpeta' }   # PROGRA~1 se colaría en la comparación
        foreach ($z in $env:SystemRoot, $env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramData, (Split-Path $mio -Parent) | Where-Object { $_ }) {
            $z = $z.TrimEnd('\') + '\'
            if ($d.StartsWith($z, [StringComparison]::OrdinalIgnoreCase) -or $z.StartsWith($d, [StringComparison]::OrdinalIgnoreCase)) { return 'toca carpetas del sistema o de otro usuario' }
        }
    }
    for ($c = $d.TrimEnd('\'); $c.Length -gt 3; $c = Split-Path $c -Parent) {
        if ((Get-Item -LiteralPath $c -Force -ErrorAction SilentlyContinue).LinkType -in 'Junction', 'SymbolicLink') { return 'pasa por un enlace a otra carpeta' }
    }
}
$reales = Get-CarpetasUsuario $perfil   # a la carpeta que el usuario ve, aunque esté en OneDrive o en otro disco
if (-not $reales.Leido) { Write-Output "  $($E.Aviso) No se ha podido mirar dónde guarda $Usuario sus carpetas (su sesión no está abierta): se restaura dentro de su perfil." }
foreach ($c in $carpetas) { if ($reales[$c] -ne (Join-Path $perfil $c)) { Write-Output "  $($E.Info) $c va a $($reales[$c])" } }
if (Get-ChildItem -LiteralPath $Origen -Directory -Filter '*_en_perfil' -ErrorAction SilentlyContinue) { Write-Output "  $($E.Info) Las carpetas «_en_perfil» de la copia no se restauran solas: míralas y copia a mano lo que haga falta." }
foreach ($c in $carpetas) {
    $pega = if (Test-EsAdmin) { Get-PegaDestino $reales[$c] }
    if (-not $pega -and (Test-EsAdmin)) {
        # robocopy sigue los enlaces que encuentre en el destino: se mira cada subcarpeta en la que va a escribir
        try {
            $base = (Get-Item -LiteralPath (Join-Path $Origen $c) -Force -ErrorAction Stop).FullName.TrimEnd('\')
            foreach ($sub in Get-ChildItem -LiteralPath $base -Directory -Recurse -Force -ErrorAction Stop) {
                $ya = Get-Item -LiteralPath (Join-Path $reales[$c] $sub.FullName.Substring($base.Length + 1)) -Force -ErrorAction SilentlyContinue
                if ($ya.LinkType -in 'Junction', 'SymbolicLink') { $pega = "dentro hay un enlace a otra carpeta ($($ya.FullName))"; break }
            }
        } catch { $pega = "no se ha podido revisar antes de escribir ($($_.Exception.Message))" }
    }
    if ($pega) { $errores++; Write-Output "    $($E.Error) $c no se restaura en $($reales[$c]): $pega. Cópiala a mano desde la copia."; continue }
    Write-Output "  $($E.Reloj) $(if ($SoloAnalizar) { 'Analizando' } else { 'Restaurando' }) $c …"
    # /XC /XN /XO: solo copia lo que no existe en el destino, así nunca pisa un archivo del usuario
    $ra = @((Join-Path $Origen $c), $reales[$c], '/E', '/COPY:DAT', '/XC', '/XN', '/XO', '/R:3', '/W:5', '/MT:4', '/XJ', '/NP', '/NFL', '/NDL')
    if ($SoloAnalizar) { $ra += '/L' }
    $raTxt = ($ra | ForEach-Object { if ($_ -match '\s') { "`"$_`"" } else { $_ } }) -join ' '
    try { $r = Invoke-Proceso 'robocopy.exe' $raTxt 7200 "Restaurar $c" 30 } catch { $errores++; Write-Output "    $($E.Error) ${c}: $($_.Exception.Message)"; continue }
    if ($r.Codigo -ge 8 -or $r.TiempoAgotado) { $errores++; Write-Output "    $($E.Error) $c terminó con código $($r.Codigo)." } else { Write-Output "    $($E.OK) $c $(if ($SoloAnalizar) { 'analizada (no se ha copiado nada)' } else { 'restaurada' })." }
}
$nav = @{ 'Chrome_Marcadores' = 'AppData\Local\Google\Chrome\User Data\Default'; 'Edge_Marcadores' = 'AppData\Local\Microsoft\Edge\User Data\Default' }
foreach ($k in $nav.Keys) {
    $o = Join-Path $Origen "$k\Bookmarks"; $d = Join-Path $perfil $nav[$k]
    if (-not (Test-Path -LiteralPath $o)) { continue }
    $nombre = $k -replace '_Marcadores', ''
    if (-not (Test-Path -LiteralPath $d)) { Write-Output "    $($E.Info) Marcadores de ${nombre}: abre el navegador una vez y vuelve a ejecutar esta herramienta." }
    elseif (Test-Path -LiteralPath (Join-Path $d 'Bookmarks')) { Write-Output "    $($E.Info) Marcadores de ${nombre}: el navegador ya tiene los suyos, no se tocan. Están en $o" }
    elseif (-not $SoloAnalizar) { try { Copy-Item -LiteralPath $o -Destination $d -ErrorAction Stop; Write-Output "    $($E.OK) Marcadores de $nombre restaurados (cierra y abre el navegador)." } catch { Write-Output "    $($E.Aviso) No se pudieron copiar los marcadores de $nombre." } }
}
Write-Output "  $($E.Info) Las contraseñas guardadas del navegador no se pueden pasar a otro equipo con esta copia: usa la sincronización de la cuenta."
Write-Output "`n  $(if ($errores) { $E.Aviso + " Terminado con $errores carpeta(s) con errores." } else { $E.OK + $(if ($SoloAnalizar) { ' Análisis terminado: no se ha copiado nada.' } else { ' Datos restaurados sin errores.' }) })"
Write-Log "Restauración de datos de $Origen a $perfil ($errores errores)"
if ($errores) { exit 1 }
