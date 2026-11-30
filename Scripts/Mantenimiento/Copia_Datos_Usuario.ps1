# =====================================================================
#  Copia_Datos_Usuario.ps1 - Copia de seguridad de los datos del usuario (Nitrit0)
#  Escritorio, Documentos, Imágenes, Vídeos, Música, Descargas y marcadores de Chrome/Edge/Firefox con robocopy
#  (reintentos, reanuda si el destino se desconecta y deja un registro). Pide la carpeta de destino.
#  Parámetros: -Destino "carpeta"  -Usuario "nombre" (por defecto el actual)  -Simular
# =====================================================================
[CmdletBinding()]
param([string]$Destino, [string]$Usuario = $env:USERNAME, [Alias('SoloAnalizar')][switch]$Simular)
if (-not (Get-Command Write-Log -ErrorAction SilentlyContinue)) { . (Join-Path (Split-Path -Parent $PSScriptRoot) 'Comun.ps1'); Initialize-Kit (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) }
$E = $Global:E
if ($Usuario -match '[\\/:*?"<>|]' -or $Usuario -match '^[ .]*$' -or $Usuario -match '[ .]$') { Exit-Kit 'Error' "El nombre de usuario «$Usuario» no es válido (lleva separadores de ruta o caracteres que Windows no admite en un nombre)." }   # sin «\», «/» ni «..»: no se sale de C:\Users
$perfil = if ($Usuario -eq $env:USERNAME) { $env:USERPROFILE } else { Join-Path (Split-Path $env:USERPROFILE -Parent) $Usuario }   # la carpeta del perfil no siempre se llama como el usuario
if (-not (Test-Path -LiteralPath $perfil)) { Write-Output "  $($E.Error) No existe el perfil $perfil"; exit 1 }
if (-not $Destino) {
    Add-Type -AssemblyName System.Windows.Forms
    $fb = New-Object Windows.Forms.FolderBrowserDialog; $fb.Description = 'Elige dónde guardar la copia (un disco externo o el pendrive)'; $fb.ShowNewFolderButton = $true
    if ($fb.ShowDialog() -ne 'OK') { Exit-Kit 'Cancelado' 'Cancelado: no se ha copiado nada.' }
    $Destino = $fb.SelectedPath
}
$Destino = Join-Path $Destino ("Copia_{0}_{1}_{2}" -f $env:COMPUTERNAME, $Usuario, (Get-Date -Format 'yyyyMMdd'))
# Cada carpeta se copia desde donde está de verdad; si en el perfil quedan además archivos de antes de moverla, van aparte
$reales = Get-CarpetasUsuario $perfil
$errores = 0; $faltan = @()
$origenes = @(foreach ($c in 'Desktop', 'Documents', 'Pictures', 'Videos', 'Music', 'Downloads', 'Favorites') {
    $enPerfil = Join-Path $perfil $c; $real = $reales[$c]
    if (Test-Path -LiteralPath $real) { [pscustomobject]@{ Nombre = $c; Ruta = $real } }
    elseif ($real -ne $enPerfil) { $faltan += "$c está en $real y no se puede leer" }
    if ($real -ne $enPerfil -and (Get-ChildItem -LiteralPath $enPerfil -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne 'desktop.ini' -and -not $_.LinkType } | Select-Object -First 1)) { [pscustomobject]@{ Nombre = "${c}_en_perfil"; Ruta = $enPerfil } }
})
$dentro = [IO.Path]::GetFullPath($Destino) + '\'
foreach ($r in @($perfil) + @($origenes.Ruta)) {
    if ($dentro.StartsWith(([IO.Path]::GetFullPath($r)).TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) { Exit-Kit 'Error' "El destino está dentro de una carpeta que se copia ($r): la copia se copiaría a sí misma hasta llenar el disco. Elige otra unidad o carpeta." }
}
New-Item -ItemType Directory -Force $Destino | Out-Null
$extra = @{ 'Chrome_Marcadores' = "AppData\Local\Google\Chrome\User Data\Default"; 'Edge_Marcadores' = "AppData\Local\Microsoft\Edge\User Data\Default" }
Write-Output "  $($E.Info) Usuario: $perfil"; Write-Output "  $($E.Info) Destino: $Destino"
foreach ($o in $origenes) { if ($o.Ruta -ne (Join-Path $perfil $o.Nombre)) { Write-Output "  $($E.Info) $($o.Nombre) se copia desde $($o.Ruta)" } }
foreach ($f in $faltan) { $errores++; Write-Output "  $($E.Error) ${f}: no se copia." }
$aviso = ''
if (-not $reales.Leido) {
    $aviso = "No se ha podido mirar dónde guarda $Usuario sus carpetas (su sesión no está abierta). Se copian las de su perfil: inicia sesión con ese usuario y repite la copia si usa OneDrive u otro disco."
    if (Get-ChildItem -LiteralPath $perfil -Directory -Filter 'OneDrive*' -ErrorAction SilentlyContinue) { $errores++ }   # con OneDrive a la vista, la copia casi seguro está incompleta
    Write-Output "  $($E.Aviso) $aviso"
}
$tam = 0; foreach ($o in $origenes) { $tam += (Get-TamanoCarpeta $o.Ruta).Bytes }
Write-Output ("  $($E.Info) Tamaño a copiar: {0:N1} GB" -f ($tam / 1GB))
try { $libre = (New-Object IO.DriveInfo((Split-Path $Destino -Qualifier))).AvailableFreeSpace; if ($libre -lt $tam * 1.05) { Write-Output "  $($E.Error) No hay espacio suficiente en el destino ($([math]::Round($libre/1GB,1)) GB libres)."; exit 1 } } catch { }
foreach ($origen in $origenes) {
    $c = $origen.Nombre; $o = $origen.Ruta
    Write-Output "  $($E.Reloj) Copiando $c …"
    $ra = @($o, (Join-Path $Destino $c), '/E', '/COPY:DAT', '/R:3', '/W:5', '/MT:4', '/XJ', '/NP', '/NFL', '/NDL', "/LOG+:$(Join-Path $Destino 'robocopy.log')")
    if ($Simular) { $ra += '/L' }
    $raTxt = ($ra | ForEach-Object { if ($_ -match '\s') { "`"$_`"" } else { $_ } }) -join ' '
    $r = Invoke-Proceso 'robocopy.exe' $raTxt 7200 "Copia de $c" 30
    if ($r.Codigo -ge 8 -or $r.TiempoAgotado) { $errores++; Write-Output "    $($E.Error) $c terminó con código $($r.Codigo)." } else { Write-Output "    $($E.OK) $c copiada." }
}
# Del navegador solo se copian los favoritos (Bookmarks): nunca Login Data, Cookies (ni Network\Cookies, Cookies-journal, Extension Cookies), Web Data ni Local State,
# que permitirían clonar sesiones iniciadas o descifrar datos guardados desde otro equipo.
foreach ($k in $extra.Keys) { $o = Join-Path $perfil $extra[$k]; foreach ($f in 'Bookmarks') { if ((Test-Path -LiteralPath (Join-Path $o $f)) -and -not $Simular) { New-Item -ItemType Directory -Force (Join-Path $Destino $k) | Out-Null; try { Copy-Item -LiteralPath (Join-Path $o $f) (Join-Path $Destino $k) -Force } catch { } } } }
Write-Output "`n  $(if ($errores) { $E.Aviso + " Terminado con errores: la copia puede estar incompleta." } elseif ($aviso) { $E.Aviso + ' Copiado lo que hay en el perfil, sin errores.' } else { $E.OK + ' Copia terminada sin errores.' })  Registro: $(Join-Path $Destino 'robocopy.log')"
if ($aviso) { Write-Output "  $($E.Aviso) $aviso" }
Write-Log "Copia de datos de $Usuario a $Destino ($errores errores)"
if ($errores) { exit 1 }
