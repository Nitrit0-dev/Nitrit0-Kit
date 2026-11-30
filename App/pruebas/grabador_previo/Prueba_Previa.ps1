# =====================================================================
#  Prueba_Previa.ps1 - Prototipo desechable del grabador de pendrives (ver LEEME.md de esta carpeta)
#  Directa: escribe una imagen sector a sector. Windows: pendrive de instalación en FAT32. Esd: mide la conversión.
#  BORRA EL DISCO ELEGIDO. Solo USB o SD, nunca el de sistema o arranque, y solo con -Ejecutar y «BORRAR DISCO n».
#  Salida: 0 bien · 1 error o disco rechazado · 2 cancelado
# =====================================================================
[CmdletBinding()]
param([ValidateSet('Listar', 'Directa', 'Windows', 'Esd')][string]$Accion = 'Listar', [int]$Disco = -1, [string]$Imagen = '', [switch]$Ejecutar, [string]$Confirmo = '', [switch]$ComprobarTodo)
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding($false) } catch { }
$maximo = 256GB
$carpetaTemp = Join-Path $env:TEMP 'NitritoUSB'
$sesion = Join-Path $carpetaTemp "sesion_$PID"
$carpetaUso = Join-Path $carpetaTemp 'uso'

# Lo que las pruebas sustituyen: solo se define si no existe ya
if (-not (Test-Path function:\Test-Admin)) { function Test-Admin { ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) } }
if (-not (Test-Path function:\Get-DiscoDeRuta)) {
    function Get-DiscoDeRuta([string]$ruta) {
        $completa = [IO.Path]::GetFullPath($ruta)
        if ($completa -notmatch '^[A-Za-z]:\\') { return $null }
        # Ojo: [int]$null es 0, y devolver «disco 0» sin saberlo anularía la guarda
        try { $p = Get-Partition -DriveLetter $completa.Substring(0, 1) -ErrorAction Stop; if ($null -ne $p.DiskNumber) { [int]$p.DiskNumber } else { $null } } catch { $null }
    }
}
if (-not (Test-Path function:\Invoke-Escritura)) {
    function Invoke-Escritura($destino, $origen, $volumenes, $comprobar) {
        Add-Type -Path (Join-Path $PSScriptRoot 'Nit.Grabador.cs')
        [Nit.Grabador]::Grabar($destino, $origen, [string[]]@($volumenes), $comprobar)
    }
}
if (-not (Test-Path function:\Get-LetraIso)) { function Get-LetraIso($ruta) { [string](Get-DiskImage -ImagePath $ruta | Get-Volume).DriveLetter } }
if (-not (Test-Path function:\Invoke-Bootsect)) { function Invoke-Bootsect($ruta, $letra) { & $ruta /nt60 "${letra}:" /force /mbr | Out-Host; $LASTEXITCODE } }
if (-not (Test-Path function:\Test-Partir)) { function Test-Partir($archivo) { $archivo.Length -ge 4GB } }
if (-not (Test-Path function:\Invoke-Split)) {
    function Invoke-Split($wim, $swm) {
        & dism.exe /Split-Image "/ImageFile:$wim" "/SWMFile:$swm" /FileSize:3800 | Out-Host
        if ($LASTEXITCODE -ne 0) { throw "DISM no pudo partir la imagen (código $LASTEXITCODE)" }
    }
}
if (-not (Test-Path function:\Invoke-Export)) {
    function Invoke-Export($esd, $indice, $wim) {
        & dism.exe /Export-Image "/SourceImageFile:$esd" "/SourceIndex:$indice" "/DestinationImageFile:$wim" /Compress:max /CheckIntegrity | Out-Host
        if ($LASTEXITCODE -ne 0) { throw "DISM no pudo convertir la edición $indice (código $LASTEXITCODE)" }
    }
}

# ---------------------------------------------------------------- Qué disco se puede tocar
function Get-Rechazo($d, $discoPrograma, $discoImagen) {
    if ($d.IsBoot -or $d.IsSystem) { return 'es el disco de sistema o de arranque' }
    if ([string]$d.BusType -notin 'USB', 'SD') { return "no es USB ni SD (bus $($d.BusType))" }
    if ($null -ne $discoPrograma -and $d.Number -eq $discoPrograma) { return 'aquí está este programa' }
    if ($null -ne $discoImagen -and $d.Number -eq $discoImagen) { return 'aquí está la imagen' }
    if ($d.Size -gt $maximo) { return 'mide más de 256 GB' }
    $null
}
function Get-Identidad($d) { "$($d.UniqueId)|$($d.Size)|$($d.SerialNumber)" }
function Confirm-Mismo {
    $ahora = $null; try { $ahora = Get-Disk -Number $Disco -ErrorAction Stop } catch { }
    if (-not $ahora -or (Get-Identidad $ahora) -cne $identidad -or (Get-Rechazo $ahora $discoPrograma $discoImagen)) { throw "El disco $Disco ya no es el mismo que se eligió. No se ha escrito en él." }
}

# ---------------------------------------------------------------- Temporales e ISO compartida entre procesos
function Test-Vivo([string]$id) { [bool](Get-Process -Id ([int]$id) -ErrorAction SilentlyContinue) }
function Remove-Huerfanos {
    if (-not (Test-Path -LiteralPath $carpetaTemp)) { return }
    Get-ChildItem -LiteralPath $carpetaTemp -Directory -Filter 'sesion_*' | Where-Object { $_.Name -match '_(\d+)$' -and -not (Test-Vivo $Matches[1]) } | ForEach-Object { Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction SilentlyContinue }
}
# Cada proceso deja una marca mientras usa la ISO; la desmonta el último, y solo si la montó este programa
function Use-Iso([string]$ruta, [scriptblock]$trabajo) {
    $h = [Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes($ruta.ToLower()))
    $clave = -join ($h[0..7] | ForEach-Object { $_.ToString('x2') })
    New-Item -ItemType Directory -Force $carpetaUso | Out-Null
    $marca = Join-Path $carpetaUso "${clave}_$PID"; $montada = Join-Path $carpetaUso "$clave.montada"
    $candado = New-Object Threading.Mutex($false, "Global\NitritoUSB_$clave")
    $otros = { @(Get-ChildItem -LiteralPath $carpetaUso -Filter "${clave}_*" | Where-Object { $_.Name -match '_(\d+)$' -and $Matches[1] -ne "$PID" -and (Test-Vivo $Matches[1]) }) }
    function Enter-Candado { try { [void]$candado.WaitOne() } catch [Threading.AbandonedMutexException] { } }
    try {
        Enter-Candado
        try {
            Set-Content -LiteralPath $marca -Value 'x'
            if (-not (Get-DiskImage -ImagePath $ruta).Attached) { [void](Mount-DiskImage -ImagePath $ruta); Set-Content -LiteralPath $montada -Value 'x' }
            elseif (-not (& $otros).Count) { Remove-Item -LiteralPath $montada -Force -ErrorAction SilentlyContinue }   # la tenía montada alguien de fuera
        } finally { $candado.ReleaseMutex() }
        $letra = Get-LetraIso $ruta
        if (-not $letra) { throw 'La ISO está montada pero no tiene letra de unidad.' }
        & $trabajo "${letra}:\"
    } finally {
        Enter-Candado
        try {
            Remove-Item -LiteralPath $marca -Force -ErrorAction SilentlyContinue
            if (-not (& $otros).Count -and (Test-Path -LiteralPath $montada)) { [void](Dismount-DiskImage -ImagePath $ruta); Remove-Item -LiteralPath $montada -Force }
        } finally { $candado.ReleaseMutex(); $candado.Dispose() }
    }
}

# ---------------------------------------------------------------- Windows
function New-PendriveWindows([string]$origen) {
    $bootsect = "${origen}boot\bootsect.exe"
    $wim = "${origen}sources\install.wim"; $esd = "${origen}sources\install.esd"
    if (-not (Test-Path -LiteralPath $wim) -and -not (Test-Path -LiteralPath $esd) -and -not (Test-Path -LiteralPath "${origen}sources\install.swm")) { throw 'No parece una ISO de Windows (falta sources\install.wim, .esd o .swm).' }
    if (-not (Test-Path -LiteralPath $bootsect)) { throw 'La ISO no trae boot\bootsect.exe.' }
    $firma = Get-AuthenticodeSignature -LiteralPath $bootsect
    if ([string]$firma.Status -ne 'Valid' -or [string]$firma.SignerCertificate.Subject -notmatch 'O=Microsoft Corporation(,|$)') { throw "bootsect.exe no lleva una firma válida de Microsoft ($($firma.Status)): no se ejecuta ni se toca el pendrive." }
    $partir = (Test-Path -LiteralPath $wim) -and (Test-Partir (Get-Item -LiteralPath $wim))
    $archivos = @(Get-ChildItem -LiteralPath $origen -Recurse -File -Force)
    $gordo = @($archivos | Where-Object { $_.Length -ge 4GB -and -not ($partir -and $_.FullName -ieq $wim) })
    if ($gordo.Count) { throw "No cabe en FAT32 (más de 4 GB): $($gordo[0].Name)$(if ($gordo[0].Name -ieq 'install.esd') { '. Convertir un esd todavía no está incluido: pruébalo con -Accion Esd.' })" }
    $contenido = [long]($archivos | Measure-Object Length -Sum).Sum
    $cabe = [long][math]::Min([long]$d.Size, [long]32GB)
    if ($contenido -gt $cabe - 64MB) { throw "El contenido ($([math]::Round($contenido / 1GB, 1)) GB) no cabe en la partición." }
    $reloj = [Diagnostics.Stopwatch]::StartNew()
    if ($partir) {
        New-Item -ItemType Directory -Force $sesion | Out-Null
        $libre = (New-Object IO.DriveInfo ($sesion.Substring(0, 1))).AvailableFreeSpace
        if ($libre -lt (Get-Item -LiteralPath $wim).Length + 200MB) { throw 'No hay sitio en la carpeta temporal para partir install.wim.' }
        Write-Output 'Partiendo install.wim…'
        Invoke-Split $wim (Join-Path $sesion 'install.swm')
        Write-Output "  partido en $([int]$reloj.Elapsed.TotalSeconds) s"
    }
    Confirm-Mismo
    Write-Output "Borrando el disco $Disco y creando la partición…"
    if ([string](Get-Disk -Number $Disco).PartitionStyle -ne 'RAW') { Clear-Disk -Number $Disco -RemoveData -RemoveOEM -Confirm:$false }
    $estilo = [string](Get-Disk -Number $Disco).PartitionStyle
    if ($estilo -eq 'RAW') { [void](Initialize-Disk -Number $Disco -PartitionStyle MBR) } elseif ($estilo -ne 'MBR') { Set-Disk -Number $Disco -PartitionStyle MBR }
    $p = if ($d.Size -le 32GB) { New-Partition -DiskNumber $Disco -UseMaximumSize -IsActive -AssignDriveLetter } else { New-Partition -DiskNumber $Disco -Size 32GB -IsActive -AssignDriveLetter }
    $letra = [string]$p.DriveLetter
    if (-not $letra) { throw 'La partición nueva no tiene letra de unidad.' }
    [void](Format-Volume -DriveLetter $letra -FileSystem FAT32 -NewFileSystemLabel 'WININSTALL' -Confirm:$false -Force)
    $destino = "${letra}:\"
    Write-Output "Copiando a $destino…"
    $arg = @($origen, $destino, '/E', '/A-:R', '/R:1', '/W:1', '/NFL', '/NDL', '/NJH', '/NJS', '/NP', '/XD', 'System Volume Information')
    if ($partir) { $arg += '/XF'; $arg += $wim }
    & robocopy.exe @arg | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "La copia falló (robocopy código $LASTEXITCODE)" }
    if ($partir) { Copy-Item -Path (Join-Path $sesion 'install*.swm') -Destination "${destino}sources" }
    Write-Output 'Escribiendo el arranque para BIOS…'
    $codigo = Invoke-Bootsect $bootsect $letra
    if ($codigo -ne 0) { throw "bootsect falló (código $codigo)" }
    Write-Output 'Comprobando…'
    $pares = @($archivos | Where-Object { -not ($partir -and $_.FullName -ieq $wim) } | ForEach-Object { @{ De = $_; Rel = $_.FullName.Substring($origen.Length) } })
    if ($partir) { $pares += @(Get-ChildItem -LiteralPath $sesion -Filter 'install*.swm' | ForEach-Object { @{ De = $_; Rel = "sources\$($_.Name)" } }) }
    foreach ($x in $pares) {
        $a = "$destino$($x.Rel)"
        if (-not (Test-Path -LiteralPath $a)) { throw "Falta $($x.Rel) en el pendrive" }
        if ((Get-Item -LiteralPath $a -Force).Length -ne $x.De.Length) { throw "$($x.Rel) no tiene el mismo tamaño" }
        if ($ComprobarTodo -or $x.Rel -imatch '^(bootmgr|efi\\boot\\bootx64\.efi|sources\\boot\.wim|sources\\install\d*\.swm)$') {
            if ((Get-FileHash -LiteralPath $a).Hash -ne (Get-FileHash -LiteralPath $x.De.FullName).Hash) { throw "$($x.Rel) no se ha copiado bien (huella distinta)" }
        }
    }
    Write-Output "Correcto: pendrive de Windows preparado en $([int]$reloj.Elapsed.TotalSeconds) s. Sácalo con «Quitar hardware de forma segura»."
}

function Measure-Esd([string]$origen) {
    $esd = "${origen}sources\install.esd"
    if (-not (Test-Path -LiteralPath $esd)) { throw 'La ISO no trae sources\install.esd.' }
    New-Item -ItemType Directory -Force $sesion | Out-Null
    $wim = Join-Path $sesion 'install.wim'; $reloj = [Diagnostics.Stopwatch]::StartNew()
    $indices = @(Get-WindowsImage -ImagePath $esd | ForEach-Object { $_.ImageIndex })
    Write-Output "install.esd: $([math]::Round((Get-Item -LiteralPath $esd).Length / 1GB, 2)) GB, $($indices.Count) ediciones. Convertir necesita varios GB libres en $sesion."
    foreach ($i in $indices) { Invoke-Export $esd $i $wim; Write-Output "  edición $i lista a los $([int]$reloj.Elapsed.TotalSeconds) s" }
    $hecho = Get-Item -LiteralPath $wim
    Write-Output "install.wim: $([math]::Round($hecho.Length / 1GB, 2)) GB en $([int]$reloj.Elapsed.TotalSeconds) s"
    if (Test-Partir $hecho) { Invoke-Split $wim (Join-Path $sesion 'install.swm'); Write-Output "Partido; total $([int]$reloj.Elapsed.TotalSeconds) s" }
    Write-Output 'Correcto: apunta el tiempo y el tamaño. Los temporales se borran ahora.'
}

# ---------------------------------------------------------------- Principal
if (-not (Test-Admin)) { Write-Output 'Abre PowerShell como administrador.'; exit 1 }
$discoPrograma = Get-DiscoDeRuta $PSScriptRoot
if ($Accion -eq 'Listar') {
    foreach ($x in @(Get-Disk | Sort-Object Number)) {
        $no = Get-Rechazo $x $discoPrograma $null
        Write-Output ('  {0}  {1,-5} {2,7:N1} GB  {3}  → {4}' -f $x.Number, $x.BusType, ($x.Size / 1GB), $x.FriendlyName, $(if ($no) { "NO: $no" } else { 'se puede' }))
    }
    exit 0
}
if (-not $Imagen -or -not (Test-Path -LiteralPath $Imagen -PathType Leaf)) { Write-Output "No encuentro la imagen: $Imagen"; exit 1 }
$Imagen = (Resolve-Path -LiteralPath $Imagen).ProviderPath
$codigoSalida = 0
try {
    if ($Accion -eq 'Esd') {
        Remove-Huerfanos
        Use-Iso $Imagen { param($raiz) Measure-Esd $raiz }
    } else {
        $discoImagen = Get-DiscoDeRuta $Imagen
        if ($null -eq $discoPrograma -or $null -eq $discoImagen) { throw 'No sé en qué disco están este programa o la imagen (¿unidad de red?): cópialos a un disco local.' }
        $d = $null; try { $d = Get-Disk -Number $Disco -ErrorAction Stop } catch { }
        if (-not $d) { throw "No existe el disco $Disco." }
        $no = Get-Rechazo $d $discoPrograma $discoImagen
        if ($no) { throw "No se toca el disco ${Disco}: $no." }
        $identidad = Get-Identidad $d
        $partes = @(Get-Partition -DiskNumber $Disco -ErrorAction SilentlyContinue)
        Write-Output "Disco ${Disco}: $($d.FriendlyName) · $([math]::Round($d.Size / 1GB, 1)) GB · $($d.BusType) · serie $($d.SerialNumber) · unidades $(@($partes | Where-Object DriveLetter | ForEach-Object { "$($_.DriveLetter):" }) -join ' ')"
        Write-Output "Imagen: $Imagen · modo $Accion · EL DISCO SE BORRA ENTERO"
        if (-not $Ejecutar) { Write-Output 'No se ha tocado nada. Para hacerlo, añade -Ejecutar.' }
        else {
            $frase = "BORRAR DISCO $Disco"
            if (-not $Confirmo) { $Confirmo = Read-Host "Escribe $frase para continuar" }
            if ($Confirmo -cne $frase) { Write-Output 'Cancelado: no se ha tocado nada.'; $codigoSalida = 2 }
            elseif ($Accion -eq 'Windows') { Remove-Huerfanos; Use-Iso $Imagen { param($raiz) New-PendriveWindows $raiz } }
            else {
                $volumenes = @($partes | ForEach-Object { $_.AccessPaths } | Where-Object { $_ -like '\\?\Volume*' } | ForEach-Object { $_.TrimEnd('\') })
                Confirm-Mismo
                $reloj = [Diagnostics.Stopwatch]::StartNew()
                Invoke-Escritura "\\.\PhysicalDrive$Disco" $Imagen $volumenes $true
                Write-Output "Correcto: grabado y comprobado en $([int]$reloj.Elapsed.TotalSeconds) s."
            }
        }
    }
} catch {
    Write-Output "Falló: $($_.Exception.GetBaseException().Message)"; $codigoSalida = 1
} finally {
    if (Test-Path -LiteralPath $sesion) { Remove-Item -LiteralPath $sesion -Recurse -Force -ErrorAction SilentlyContinue }
}
exit $codigoSalida
