# Pruebas del prototipo del grabador SIN tocar ningún disco: la escritura se prueba sobre archivos y los cmdlets de
# almacenamiento son de mentira. Las «unidades» de la ISO y del pendrive son carpetas montadas con subst.
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { }
$aqui = $PSScriptRoot
$tmp = Join-Path $env:TEMP "Nitrit0_PruebaUSB_$PID"
New-Item -ItemType Directory -Force $tmp | Out-Null
$script:fallos = 0
function Assert([bool]$ok, [string]$que) { if ($ok) { Write-Output "ok  $que" } else { $script:fallos++; Write-Output "MAL $que" } }

try {
    # ================================================================ La clase C#, sobre archivos
    Add-Type -Path (Join-Path $aqui 'Nit.Grabador.cs')
    $M = 1MB
    function New-Basura([string]$ruta, [long]$tam, [int]$semilla) { $b = New-Object byte[] $tam; (New-Object Random $semilla).NextBytes($b); [IO.File]::WriteAllBytes($ruta, $b) }
    function Invoke-Grabar($destino, $imagen) {
        $viejo = [Console]::Out; $w = New-Object IO.StringWriter; [Console]::SetOut($w); $err = ''
        try { [Nit.Grabador]::Grabar($destino, $imagen, [string[]]@(), $true) } catch { $err = $_.Exception.GetBaseException().Message } finally { [Console]::SetOut($viejo) }
        @{ Error = $err; Salida = $w.ToString() }
    }
    function Rango([byte[]]$b, [long]$desde, [long]$n) { $r = New-Object byte[] $n; [Array]::Copy($b, $desde, $r, 0, $n); [Convert]::ToBase64String($r) }
    foreach ($tamImg in (5 * $M + 123), 700001) {
        $img = "$tmp\imagen.img"; $dst = "$tmp\disco.bin"
        New-Basura $img $tamImg 1; New-Basura $dst (12 * $M) 2
        $r = Invoke-Grabar $dst $img
        $a = [IO.File]::ReadAllBytes($img); $d = [IO.File]::ReadAllBytes($dst)
        Assert (-not $r.Error -and $d.Length -eq 12 * $M -and (Rango $d 0 $tamImg) -eq (Rango $a 0 $tamImg)) "imagen de $tamImg bytes grabada idéntica $($r.Error)"
        $fin = New-Object byte[] $M
        Assert ((Rango $d (11 * $M) $M) -eq [Convert]::ToBase64String($fin)) 'el último MiB queda a cero (tabla GPT de respaldo)'
        $orden = ([regex]::Matches($r.Salida, '(?m)^(limpiar|cuerpo|inicio|comprobar) ') | ForEach-Object { $_.Groups[1].Value } | Get-Unique) -join ','
        $espera = if ($tamImg -gt $M) { 'limpiar,cuerpo,inicio,comprobar' } else { 'limpiar,inicio,comprobar' }
        Assert ($orden -eq $espera) "orden de escritura: $orden"
    }
    New-Basura "$tmp\grande.img" (3 * $M) 3; New-Basura "$tmp\chico.bin" (2 * $M) 4; $antes = (Get-FileHash "$tmp\chico.bin").Hash
    $r = Invoke-Grabar "$tmp\chico.bin" "$tmp\grande.img"
    Assert ($r.Error -match 'no cabe' -and (Get-FileHash "$tmp\chico.bin").Hash -eq $antes) "una imagen que no cabe no cambia nada: $($r.Error)"
    $r = Invoke-Grabar "$tmp\no existe\x.bin" "$tmp\grande.img"
    Assert ($r.Error -match 'no se puede abrir') "un destino que no se abre da un motivo legible: $($r.Error)"
    Assert ([Nit.Grabador]::PrimeraDiferencia("$tmp\imagen.img", "$tmp\grande.img") -ge 0 -and [Nit.Grabador]::PrimeraDiferencia("$tmp\imagen.img", "$tmp\imagen.img") -eq -1) 'la comprobación detecta contenidos distintos'

    # ================================================================ El script, con discos de mentira
    $global:ordenes = New-Object Collections.Generic.List[string]
    function Add-Orden([string]$t) { $global:ordenes.Add($t) }
    function New-Disco($n, $bus, $tam, [hashtable]$mas = @{}) { $o = [ordered]@{ Number = $n; BusType = $bus; Size = [long]$tam; IsBoot = $false; IsSystem = $false; FriendlyName = "Disco $n"; UniqueId = "ID$n"; SerialNumber = "S$n"; PartitionStyle = 'MBR' }; foreach ($k in $mas.Keys) { $o[$k] = $mas[$k] }; [pscustomobject]$o }
    function Reset-Discos { $global:discos = @((New-Disco 0 'NVMe' 500GB @{ IsBoot = $true; IsSystem = $true }), (New-Disco 1 'SATA' 2000GB), (New-Disco 2 'USB' 16GB), (New-Disco 3 'USB' 64GB @{ PartitionStyle = 'GPT' }), (New-Disco 4 'USB' 1000GB), (New-Disco 5 'USB' 32GB @{ IsBoot = $true }), (New-Disco 6 'USB' 16GB), (New-Disco 7 'SD' 8GB @{ PartitionStyle = 'RAW' })) }
    $global:cambia = $null; $global:lecturas = 0
    function Test-Admin { $true }
    function Get-Disk { param($Number, $ErrorAction)
        if ($null -eq $Number) { return $global:discos }
        $global:lecturas++
        if ($global:cambia -and $global:lecturas -gt 1) { return $global:cambia }
        $global:discos | Where-Object Number -eq $Number }
    # Disco de cada letra: la del script y la de la imagen caen en el disco 6
    function Get-DiscoDeRuta([string]$ruta) { if ($ruta -like "$aqui*") { $global:discoScript } else { $global:discoImagen } }
    function Get-Partition { param($DiskNumber, $ErrorAction) [pscustomobject]@{ DriveLetter = 'Z'; AccessPaths = @('Z:\', "\\?\Volume{0000000$DiskNumber}\") } }
    function Invoke-Escritura($destino, $imagen, $volumenes, $comprobar) { Add-Orden "Escribir $destino [$($volumenes -join ';')] comprobar=$comprobar" }
    $img = "$tmp\imagen.img"
    function Invoke-Previa([hashtable]$p) {
        $global:ordenes.Clear(); $global:lecturas = 0
        $s = @(& "$aqui\Prueba_Previa.ps1" @p 6>&1) | ForEach-Object { "$_" }
        @{ Codigo = $LASTEXITCODE; Texto = $s -join "`n"; Ordenes = @($global:ordenes) }
    }
    Reset-Discos; $global:discoScript = 1; $global:discoImagen = 1
    $r = Invoke-Previa @{ Accion = 'Listar' }
    Assert ($r.Codigo -eq 0 -and $r.Texto -match '(?m)^\s*2 .*se puede' -and $r.Texto -match '(?m)^\s*0 .*NO' -and -not $r.Ordenes.Count) "lista y dice cuáles se pueden: $($r.Texto)"
    foreach ($caso in @(@(0, 'sistema|arranque'), @(1, 'no es USB'), @(4, '256 GB'), @(5, 'arranque'), @(99, 'No existe'))) {
        $r = Invoke-Previa @{ Accion = 'Directa'; Disco = $caso[0]; Imagen = $img; Ejecutar = $true; Confirmo = "BORRAR DISCO $($caso[0])" }
        Assert ($r.Codigo -eq 1 -and $r.Texto -match $caso[1] -and -not $r.Ordenes.Count) "disco $($caso[0]) rechazado: $($r.Texto)"
    }
    $global:discoScript = 6; $r = Invoke-Previa @{ Accion = 'Directa'; Disco = 6; Imagen = $img; Ejecutar = $true; Confirmo = 'BORRAR DISCO 6' }
    Assert ($r.Codigo -eq 1 -and $r.Texto -match 'este programa' -and -not $r.Ordenes.Count) "no borra el disco donde está: $($r.Texto)"
    $global:discoScript = 1; $global:discoImagen = 6; $r = Invoke-Previa @{ Accion = 'Directa'; Disco = 6; Imagen = $img; Ejecutar = $true; Confirmo = 'BORRAR DISCO 6' }
    Assert ($r.Codigo -eq 1 -and $r.Texto -match 'la imagen' -and -not $r.Ordenes.Count) "no borra el disco de la imagen: $($r.Texto)"
    $global:discoImagen = $null; $r = Invoke-Previa @{ Accion = 'Directa'; Disco = 2; Imagen = $img; Ejecutar = $true; Confirmo = 'BORRAR DISCO 2' }
    Assert ($r.Codigo -eq 1 -and $r.Texto -match 'en qué disco' -and -not $r.Ordenes.Count) "si no sabe dónde está la imagen, no sigue: $($r.Texto)"
    $global:discoImagen = 1
    # La función real: si Windows no devuelve partición para esa letra, no puede salir «disco 0»
    $falsoRuta = ${function:Get-DiscoDeRuta}; $falsoPart = ${function:Get-Partition}
    Remove-Item function:\Get-DiscoDeRuta
    function Get-Partition { param($DiskNumber, $DriveLetter, $ErrorAction) }
    $r = Invoke-Previa @{ Accion = 'Directa'; Disco = 2; Imagen = $img; Ejecutar = $true; Confirmo = 'BORRAR DISCO 2' }
    Assert ($r.Codigo -eq 1 -and $r.Texto -match 'en qué disco' -and -not $r.Ordenes.Count) "sin partición para la letra no inventa el disco 0: $($r.Texto)"
    ${function:Get-DiscoDeRuta} = $falsoRuta; ${function:Get-Partition} = $falsoPart
    $r = Invoke-Previa @{ Accion = 'Directa'; Disco = 2; Imagen = $img }
    Assert ($r.Codigo -eq 0 -and $r.Texto -match 'No se ha tocado nada' -and -not $r.Ordenes.Count) "sin -Ejecutar solo enseña el plan: $($r.Texto)"
    $r = Invoke-Previa @{ Accion = 'Directa'; Disco = 2; Imagen = $img; Ejecutar = $true; Confirmo = 'BORRAR DISCO 3' }
    Assert ($r.Codigo -eq 2 -and -not $r.Ordenes.Count) "con otra frase no hace nada: $($r.Texto)"
    foreach ($c in @{ UniqueId = 'OTRO' }, @{ Size = 8GB }, @{ SerialNumber = 'X' }) {
        $global:cambia = New-Disco 2 'USB' 16GB $c
        $r = Invoke-Previa @{ Accion = 'Directa'; Disco = 2; Imagen = $img; Ejecutar = $true; Confirmo = 'BORRAR DISCO 2' }
        Assert ($r.Codigo -eq 1 -and $r.Texto -match 'ya no es el mismo' -and -not $r.Ordenes.Count) "si cambia $($c.Keys) antes de escribir, no escribe: $($r.Texto)"
        $global:cambia = $null
    }
    $r = Invoke-Previa @{ Accion = 'Directa'; Disco = 2; Imagen = $img; Ejecutar = $true; Confirmo = 'BORRAR DISCO 2' }
    Assert ($r.Codigo -eq 0 -and $r.Ordenes[0] -eq 'Escribir \\.\PhysicalDrive2 [\\?\Volume{00000002}] comprobar=True') "escribe en el disco elegido y bloquea sus volúmenes: $($r.Ordenes -join ';') $($r.Texto)"

    # ================================================================ Modo Windows
    $iso = "$tmp\iso"; $usb = "$tmp\usb"
    New-Item -ItemType Directory -Force "$iso\boot", "$iso\efi\boot", "$iso\sources", $usb | Out-Null
    'bm' | Set-Content "$iso\bootmgr"; 'efi' | Set-Content "$iso\efi\boot\bootx64.efi"; 'boot' | Set-Content "$iso\sources\boot.wim"
    'wim' | Set-Content "$iso\sources\install.wim"; 'bs' | Set-Content "$iso\boot\bootsect.exe"; 'otro' | Set-Content "$iso\sources\otro.dll"
    Set-ItemProperty "$iso\sources\otro.dll" IsReadOnly $true
    $libres = @([char[]](90..68) | ForEach-Object { [string]$_ } | Where-Object { -not (Test-Path "${_}:\") })
    $li = $libres[0]; $lu = $libres[1]; $global:li = $li; $global:lu = $lu
    & subst.exe "${li}:" $iso; & subst.exe "${lu}:" $usb
    try {
        $global:firma = [pscustomobject]@{ Status = 'Valid'; SignerCertificate = [pscustomobject]@{ Subject = 'CN=Microsoft Windows, O=Microsoft Corporation, C=US' } }
        $global:montada = $false; $global:umbral = $null
        function Get-AuthenticodeSignature { param($LiteralPath) $global:firma }
        function Get-DiskImage { param($ImagePath) [pscustomobject]@{ Attached = $global:montada } }
        function Mount-DiskImage { param($ImagePath, [switch]$PassThru) $global:montada = $true; Add-Orden 'Montar' }
        function Dismount-DiskImage { param($ImagePath) $global:montada = $false; Add-Orden 'Desmontar' }
        function Get-LetraIso($imagen) { $global:li }
        function Clear-Disk { param($Number, [switch]$RemoveData, [switch]$RemoveOEM, $Confirm, $ErrorAction) Add-Orden "Clear $Number"; ($global:discos | Where-Object Number -eq $Number).PartitionStyle = $(if ($Number -eq 3) { 'GPT' } else { 'RAW' }) }
        function Initialize-Disk { param($Number, $PartitionStyle, $ErrorAction) Add-Orden "Init $Number $PartitionStyle" }
        function Set-Disk { param($Number, $PartitionStyle, $ErrorAction) Add-Orden "SetDisk $Number $PartitionStyle" }
        function New-Partition { param($DiskNumber, $Size, [switch]$UseMaximumSize, [switch]$IsActive, [switch]$AssignDriveLetter, $ErrorAction) Add-Orden "New $DiskNumber size=$Size max=$UseMaximumSize activa=$IsActive"; [pscustomobject]@{ DriveLetter = $global:lu } }
        function Format-Volume { param([Parameter(ValueFromPipeline)]$Partition, $DriveLetter, $FileSystem, $NewFileSystemLabel, $Confirm, [switch]$Force) Add-Orden "Format $DriveLetter $FileSystem" }
        function bootsect.exe { }
        function Invoke-Bootsect($ruta, $letra) { Add-Orden "bootsect $ruta $letra"; 0 }
        function Test-Partir($archivo) { $archivo.Name -eq 'install.wim' }
        function Invoke-Split($wim, $swm) { Add-Orden 'Split'; 'swm1' | Set-Content $swm; 'swm2' | Set-Content ($swm -replace '\.swm$', '2.swm') }
        $base = @{ Accion = 'Windows'; Disco = 2; Imagen = $img; Ejecutar = $true; Confirmo = 'BORRAR DISCO 2' }
        $muerta = Join-Path $env:TEMP 'NitritoUSB\sesion_999999'; New-Item -ItemType Directory -Force $muerta | Out-Null; 'x' | Set-Content "$muerta\resto.swm"
        $r = Invoke-Previa $base
        Assert ($r.Codigo -eq 0) "preparación de Windows completa: $($r.Texto)"
        Assert ($r.Ordenes -contains 'Clear 2' -and $r.Ordenes -contains 'Init 2 MBR' -and $r.Ordenes -contains 'New 2 size= max=True activa=True' -and $r.Ordenes -contains "Format $lu FAT32") "16 GB: todo el disco, activa y FAT32: $($r.Ordenes -join ';')"
        Assert ((Test-Path "$usb\bootmgr") -and (Test-Path "$usb\sources\install.swm") -and (Test-Path "$usb\sources\install2.swm") -and -not (Test-Path "$usb\sources\install.wim")) 'copia todo menos el wim entero y pone los trozos'
        Assert (-not (Get-Item "$usb\sources\otro.dll").IsReadOnly) 'quita el solo lectura heredado de la ISO'
        Assert ($r.Ordenes -contains "bootsect ${li}:\boot\bootsect.exe $lu") "usa el bootsect de la ISO: $($r.Ordenes -join ';')"
        Assert ($r.Ordenes -contains 'Desmontar' -and -not (Test-Path $muerta) -and -not (Test-Path (Join-Path $env:TEMP "NitritoUSB\sesion_$PID"))) 'desmonta la ISO y borra temporales propios y huérfanos'
        Remove-Item "$usb\*" -Recurse -Force
        # Otro proceso vivo usando la misma ISO: no se desmonta
        $otro = Start-Process powershell.exe -ArgumentList '-NoProfile -Command Start-Sleep 60' -PassThru -WindowStyle Hidden
        try {
            $uso = Join-Path $env:TEMP 'NitritoUSB\uso'; New-Item -ItemType Directory -Force $uso | Out-Null
            $marca = Join-Path $uso ("{0}_{1}" -f (& { $h = [Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes($img.ToLower())); -join ($h[0..7] | ForEach-Object { $_.ToString('x2') }) }), $otro.Id)
            'x' | Set-Content $marca
            $r = Invoke-Previa ($base + @{})
            Assert ($r.Codigo -eq 0 -and $r.Ordenes -notcontains 'Desmontar') "con otro usando la ISO no la desmonta: $($r.Ordenes -join ';')"
        } finally { Stop-Process -Id $otro.Id -Force -ErrorAction SilentlyContinue; Remove-Item $marca -Force -ErrorAction SilentlyContinue; Remove-Item "$usb\*" -Recurse -Force }
        $global:montada = $false
        $r = Invoke-Previa @{ Accion = 'Windows'; Disco = 3; Imagen = $img; Ejecutar = $true; Confirmo = 'BORRAR DISCO 3' }
        Assert ($r.Codigo -eq 0 -and $r.Ordenes -contains 'SetDisk 3 MBR' -and $r.Ordenes -contains "New 3 size=$(32GB) max=False activa=True") "64 GB en GPT: pasa a MBR y usa 32 GB: $($r.Ordenes -join ';')"
        Remove-Item "$usb\*" -Recurse -Force
        foreach ($mala in @([pscustomobject]@{ Status = 'NotSigned'; SignerCertificate = $null }), @([pscustomobject]@{ Status = 'Valid'; SignerCertificate = [pscustomobject]@{ Subject = 'CN=Microsoft, O=Otra, C=US' } })) {
            $buena = $global:firma; $global:firma = $mala; $r = Invoke-Previa $base; $global:firma = $buena
            Assert ($r.Codigo -eq 1 -and $r.Texto -match 'firma' -and $r.Ordenes -notcontains 'Clear 2' -and -not @($r.Ordenes -like 'bootsect*').Count) "sin firma de Microsoft no borra ni ejecuta: $($r.Texto)"
        }
        # Conversión de esd: todas las ediciones, y nada de discos
        'esd' | Set-Content "$iso\sources\install.esd"
        function Get-WindowsImage { param($ImagePath) 1, 2, 3 | ForEach-Object { [pscustomobject]@{ ImageIndex = $_ } } }
        function Invoke-Export($esd, $indice, $wim) { Add-Orden "Export $indice"; Add-Content $wim 'x' }
        $r = Invoke-Previa @{ Accion = 'Esd'; Imagen = $img }
        Assert ($r.Codigo -eq 0 -and (@($r.Ordenes -like 'Export*') -join ',') -eq 'Export 1,Export 2,Export 3' -and -not @($r.Ordenes -like 'Clear*').Count -and -not (Test-Path (Join-Path $env:TEMP "NitritoUSB\sesion_$PID"))) "esd: convierte las tres ediciones y limpia: $($r.Texto)"
        Remove-Item "$iso\sources\install.esd"
        function Invoke-Bootsect($ruta, $letra) { 1 }
        $r = Invoke-Previa $base
        Assert ($r.Codigo -eq 1 -and $r.Texto -match 'bootsect' -and $r.Ordenes -contains 'Desmontar' -and -not (Test-Path (Join-Path $env:TEMP "NitritoUSB\sesion_$PID"))) "si falla a medias, desmonta y limpia igualmente: $($r.Texto)"
    } finally { & subst.exe "${li}:" /d; & subst.exe "${lu}:" /d }
} finally { if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force } }
if ($script:fallos) { Write-Output "$($script:fallos) comprobación(es) mal"; exit 1 }
Write-Output 'Todo bien'
exit 0
