# =====================================================================
#  Grabar_Motor.ps1 - Graba una imagen de copia directa en UN pendrive, para la pestaña «Grabar USB» de Nitrit0 Disk
#  Listar: los discos y por qué no se puede usar cada uno. Examinar: si la imagen se puede copiar tal cual.
#  Grabar: borra el disco entero y escribe la imagen con Recursos\Nit.Grabador.dll.
#  Seguridad: solo USB o SD; nunca el disco de Windows, el del kit ni el de la imagen. Sin -Ejecutar no toca nada;
#  Grabar exige además -Confirmo 'BORRAR DISCO n' y que identificador, tamaño y serie sigan siendo los elegidos.
#  Uso:  -Accion Listar [-Imagen <ruta>]
#        -Accion Examinar -Imagen <ruta>
#        -Accion Grabar -Imagen <ruta> -Disco n -DiscoId <id> -Bytes <tamaño> -Serie <serie> [-Comprobar] [-Ejecutar -Confirmo 'BORRAR DISCO n']
#  Salida: líneas ##USB…## · 0 bien · 1 error o disco rechazado · 2 cancelado
# =====================================================================
[CmdletBinding()]
param([ValidateSet('Listar', 'Examinar', 'Grabar')][string]$Accion = 'Listar', [string]$Imagen = '', [int]$Disco = -1, [string]$DiscoId = '', [long]$Bytes = 0, [string]$Serie = '', [switch]$Comprobar, [switch]$Ejecutar, [string]$Confirmo = '')
if (-not (Get-Command Write-Log -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'Comun.ps1'); Initialize-Kit (Split-Path -Parent $PSScriptRoot) }
try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding($false) } catch { }
$ErrorActionPreference = 'Stop'
function Send-Usb([string]$Marca, [string]$Texto) { [Console]::Out.WriteLine("##$Marca##$Texto") }

# ---------------------------------------------------------------- Qué disco se puede tocar
function Get-DiscoDeRuta([string]$Ruta) {
    if ($Ruta -notmatch '^[A-Za-z]:\\') { return $null }
    # Ojo: [int]$null es 0, y devolver «disco 0» sin saberlo anularía la guarda
    try { $p = Get-Partition -DriveLetter $Ruta.Substring(0, 1) -ErrorAction Stop; if ($null -ne $p.DiskNumber) { [int]$p.DiskNumber } else { $null } } catch { $null }
}
function Get-Rechazo($d, $discoKit, $discoImagen) {
    if ($d.IsBoot -or $d.IsSystem) { return 'Windows en marcha' }
    if ([string]$d.BusType -notin 'USB', 'SD') { return 'no es USB ni SD' }
    if ($null -ne $discoKit -and $d.Number -eq $discoKit) { return 'aquí está el kit' }
    if ($null -ne $discoImagen -and $d.Number -eq $discoImagen) { return 'aquí está la imagen' }
    if ($d.IsReadOnly) { return 'protegido contra escritura' }
    ''
}

# ---------------------------------------------------------------- Qué imagen es
function Test-TablaParticiones([string]$Ruta) {
    $s = New-Object byte[] 512
    $f = [IO.File]::Open($Ruta, 'Open', 'Read', 'Read')
    try { [void]$f.Read($s, 0, 512) } finally { $f.Dispose() }
    if ($s[510] -ne 0x55 -or $s[511] -ne 0xAA) { return $false }
    $estados = 0..3 | ForEach-Object { $s[446 + 16 * $_] }
    $tipos = 0..3 | ForEach-Object { $s[450 + 16 * $_] }
    -not @($estados | Where-Object { $_ -ne 0 -and $_ -ne 0x80 }).Count -and [bool]@($tipos | Where-Object { $_ -ne 0 }).Count
}
function Test-IsoWindows([string]$Ruta) {
    $montada = $false
    try {
        if (-not (Get-DiskImage -ImagePath $Ruta -ErrorAction Stop).Attached) { [void](Mount-DiskImage -ImagePath $Ruta -ErrorAction Stop); $montada = $true }
        $letra = [string](Get-DiskImage -ImagePath $Ruta -ErrorAction Stop | Get-Volume).DriveLetter
        if (-not $letra) { throw 'no tiene letra de unidad' }
        [bool]@('wim', 'esd', 'swm' | Where-Object { Test-Path -LiteralPath "${letra}:\sources\install.$_" }).Count
    } catch { throw "No se pudo abrir la ISO para comprobar qué es: $($_.Exception.Message)" }
    finally { if ($montada) { try { [void](Dismount-DiskImage -ImagePath $Ruta) } catch { } } }
}
function Get-Imagen([string]$Ruta, [switch]$SinMontar) {
    if ($Ruta -notmatch '^[A-Za-z]:\\') { throw 'La imagen tiene que estar en un disco de este equipo, no en la red.' }
    if (-not (Test-Path -LiteralPath $Ruta -PathType Leaf)) { throw "No encuentro la imagen: $Ruta" }
    $a = Get-Item -LiteralPath $Ruta -Force
    $ext = $a.Extension.ToLower()
    $motivo = if ($ext -notin '.iso', '.img', '.bin') { 'Solo se admiten archivos .iso, .img o .bin.' }
    elseif ($a.Length -le 1MB) { 'El archivo es demasiado pequeño para ser una imagen de arranque.' }
    elseif (-not (Test-TablaParticiones $a.FullName)) {
        if ($ext -eq '.iso') { 'No tiene tabla de particiones, así que no se puede copiar tal cual. Si es un instalador de Windows, todavía no está incluido.' }
        else { 'No tiene tabla de particiones en el primer sector, así que no parece una imagen de arranque.' }
    }
    elseif (-not $SinMontar -and $ext -eq '.iso' -and (Test-IsoWindows $a.FullName)) { 'Es un instalador de Windows: todavía no está incluido.' }
    else { '' }
    [pscustomobject]@{ Ruta = $a.FullName; Nombre = $a.Name; Bytes = [long]$a.Length; Tipo = $(if ($motivo) { 'otra' } else { 'directa' }); Motivo = $motivo }
}

# ---------------------------------------------------------------- Grabar
# El disco elegido en la pantalla, o un error si ya no es ese o no se puede tocar. Se llama al empezar y justo antes de escribir
function Get-Elegido($discoKit, $discoImagen) {
    $d = $null; try { $d = Get-Disk -Number $Disco -ErrorAction Stop } catch { }
    if (-not $d) { throw "No existe el disco $Disco." }
    if ([string]$d.UniqueId -cne $DiscoId -or [long]$d.Size -ne $Bytes -or ([string]$d.SerialNumber).Trim() -cne $Serie.Trim()) { throw "El disco $Disco ya no es el mismo que se eligió. No se ha escrito en él." }
    $no = Get-Rechazo $d $discoKit $discoImagen
    if ($no) { throw "No se toca el disco ${Disco}: $no." }
    $d
}
function Invoke-Grabado {
    if (-not (Test-EsAdmin)) { throw 'Hace falta administrador para grabar. Abre Nitrit0 Disk como administrador.' }
    $img = Get-Imagen $Imagen -SinMontar   # si es de Windows ya se miró al examinarla; varios motores montando la misma ISO se la quitarían
    if ($img.Tipo -ne 'directa') { throw $img.Motivo }
    $discoKit = Get-DiscoDeRuta $Global:NitKit.Raiz; $discoImagen = Get-DiscoDeRuta $img.Ruta
    if ($null -eq $discoKit -or $null -eq $discoImagen) { throw 'No sé en qué disco están el kit o la imagen (¿unidad de red?): cópialos a un disco local.' }
    $d = Get-Elegido $discoKit $discoImagen
    if ([long][math]::Ceiling($img.Bytes / 4096) * 4096 -gt [long]$d.Size -or [long]$d.Size -lt 2MB) { throw 'La imagen no cabe en el disco.' }
    Write-Output "Disco ${Disco}: $($d.FriendlyName) · $([math]::Round($d.Size / 1GB, 1)) GB · $($d.BusType) · serie $(([string]$d.SerialNumber).Trim())"
    Write-Output "Imagen: $($img.Ruta) · EL DISCO SE BORRA ENTERO"
    if (-not $Ejecutar) { Write-Output 'No se ha tocado nada. Para hacerlo, añade -Ejecutar.'; return }
    if ($Confirmo -cne "BORRAR DISCO $Disco") { Write-Output 'Cancelado: no se ha tocado nada.'; $script:salida = 2; return }
    if (-not ('Nit.Grabador' -as [type])) {
        # Sin compilar al vuelo: lo que escribe discos solo se carga si es el archivo que figura en Integridad.json
        $dll = Join-Path $PSScriptRoot 'Recursos\Nit.Grabador.dll'
        $m = Test-ScriptAutorizado $dll
        if ($m) { throw "No se carga Nit.Grabador.dll: $m." }
        Add-Type -LiteralPath $dll
    }
    # Dos pendrives con la misma imagen comparten firma de disco y Windows deja uno sin conexión
    if ($d.IsOffline) { Set-Disk -Number $Disco -IsOffline $false -ErrorAction Stop }
    $volumenes = @(Get-Partition -DiskNumber $Disco -ErrorAction SilentlyContinue | ForEach-Object { $_.AccessPaths } | Where-Object { $_ -like '\\?\Volume*' } | ForEach-Object { $_.TrimEnd('\') })
    try { [void](Get-Elegido $discoKit $discoImagen) } catch { throw "El disco $Disco ya no es el mismo que se eligió. No se ha escrito en él." }
    Write-Log "Grabar USB: «$($img.Nombre)» en el disco $Disco ($($d.FriendlyName), serie $(([string]$d.SerialNumber).Trim()))"
    [Nit.Grabador]::Grabar("\\.\PhysicalDrive$Disco", $img.Ruta, [string[]]$volumenes, [bool]$Comprobar)
    Write-Log "Grabar USB: disco $Disco correcto"
    Send-Usb 'USBOK' ''
}

# ---------------------------------------------------------------- Principal
$script:salida = 0
try {
    if ($Accion -eq 'Listar') {
        $discoKit = Get-DiscoDeRuta $Global:NitKit.Raiz
        $discoImagen = if ($Imagen) { Get-DiscoDeRuta $Imagen } else { $null }
        $lista = @(foreach ($d in @(Get-Disk | Sort-Object Number)) {
                $letras = @(Get-Partition -DiskNumber $d.Number -ErrorAction SilentlyContinue | Where-Object DriveLetter | ForEach-Object { [string]$_.DriveLetter })
                $etiquetas = @($letras | ForEach-Object { [string](Get-Volume -DriveLetter $_ -ErrorAction SilentlyContinue).FileSystemLabel } | Where-Object { $_ })
                [pscustomobject]@{ Numero = [int]$d.Number; Id = [string]$d.UniqueId; Nombre = [string]$d.FriendlyName; Bytes = [long]$d.Size; Bus = [string]$d.BusType
                    Serie = ([string]$d.SerialNumber).Trim(); Letras = ($letras -join ' '); Etiquetas = ($etiquetas -join ', '); Motivo = (Get-Rechazo $d $discoKit $discoImagen); Grande = [bool]($d.Size -gt 256GB) }
            })
        Send-Usb 'USBDISCOS' (ConvertTo-Json -InputObject $lista -Compress)
    }
    elseif ($Accion -eq 'Examinar') { Send-Usb 'USBIMAGEN' (Get-Imagen $Imagen | ConvertTo-Json -Compress) }
    else { Invoke-Grabado }   # sin recoger su salida: las líneas van directas a la app
    exit $script:salida
} catch {
    Send-Usb 'USBERROR' (($_.Exception.GetBaseException().Message -replace '\s+', ' ').Trim())
    exit 1
}
