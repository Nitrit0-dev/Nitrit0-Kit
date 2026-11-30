# Prueba del motor de particiones SIN tocar ningún disco: se copia a un kit temporal donde los cmdlets de almacenamiento,
# diskpart, reagentc, powercfg y vssadmin son de mentira. Los discos viven en un JSON y cada orden queda anotada.
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { }   # el motor escribe en UTF-8
$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$kit = Join-Path $env:TEMP "Nitrit0_PruebaPart_$PID"
$ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$bom = New-Object Text.UTF8Encoding($true)
$script:fallos = 0
function Assert([bool]$ok, [string]$que) { if ($ok) { Write-Output "ok  $que" } else { $script:fallos++; Write-Output "MAL $que" } }

$falsos = @'

function Test-EsAdmin { $true }
function Get-Estado-Falso { Get-Content -LiteralPath (Join-Path $env:NIT_RAIZ 'discos.json') -Raw -Encoding UTF8 | ConvertFrom-Json }
function Add-Orden([string]$t) { Add-Content -LiteralPath (Join-Path $env:NIT_RAIZ 'ordenes.txt') -Value $t -Encoding UTF8 }
function Get-Disk { param($Number, $ErrorAction) $d = @((Get-Estado-Falso).discos | ForEach-Object { $_ }); if ($null -ne $Number) { $d | Where-Object { $_.Number -eq $Number } } else { $d } }
function Get-Partition { param($DiskNumber, $PartitionNumber, $DriveLetter, $ErrorAction) $p = @((Get-Estado-Falso).particiones | ForEach-Object { $_ } | Where-Object { $_.DiskNumber -eq $DiskNumber }); if ($null -ne $PartitionNumber) { $p = @($p | Where-Object { $_.PartitionNumber -eq $PartitionNumber }) }; $p }
function Get-Volume { param([Parameter(ValueFromPipeline)]$Partition, $DriveLetter) process { $todos = @((Get-Estado-Falso).particiones | ForEach-Object { $_ }); if ($Partition) { $Partition.volumen } else { $todos | Where-Object { $_.DriveLetter } | ForEach-Object { [pscustomobject]@{ DriveLetter = $_.DriveLetter } } } } }
function Get-PartitionSupportedSize { param($DiskNumber, $PartitionNumber, $ErrorAction) $p = Get-Partition -DiskNumber $DiskNumber -PartitionNumber $PartitionNumber; [pscustomobject]@{ SizeMin = [int64]$p.volumen.min; SizeMax = [int64]$p.volumen.max } }
function Get-PhysicalDisk { param($ErrorAction) if ((Get-Estado-Falso).sinFisicos) { throw 'sin acceso' }; @((Get-Estado-Falso).fisicos | ForEach-Object { $_ }) }
function Get-StorageReliabilityCounter { param([Parameter(ValueFromPipeline)]$Fisico) process { $Fisico.contador } }
function Get-BitLockerVolume { param($MountPoint, $ErrorAction) if (-not (Get-Estado-Falso).bitlocker -or $MountPoint -ne 'C:') { throw 'sin BitLocker' }; [pscustomobject]@{ LockStatus = 'Unlocked'; VolumeStatus = 'FullyEncrypted'; ProtectionStatus = 'On' } }
function Suspend-BitLocker { param($MountPoint, $RebootCount, $ErrorAction) Add-Orden "Suspender $MountPoint $RebootCount" }
function Get-CimInstance { param([Parameter(Position = 0)]$ClassName, $Filter, $Property) if ($ClassName -eq 'Win32_Battery' -and (Get-Estado-Falso).bateria) { [pscustomobject]@{ BatteryStatus = (Get-Estado-Falso).bateria } } }
function Repair-Volume { param($DriveLetter, [switch]$Scan, $ErrorAction) Add-Orden "Repair $DriveLetter scan=$Scan"; (Get-Estado-Falso).comprobacion }
function Test-ReinicioPendiente { $false }
function Resize-Partition { param($DiskNumber, $PartitionNumber, $Size, $ErrorAction) Add-Orden "Resize $DiskNumber/$PartitionNumber $Size" }
function Remove-Partition { param($DiskNumber, $PartitionNumber, $Confirm, $ErrorAction) if ((Get-Estado-Falso).borrarFalla) { throw 'protegida' }; Add-Orden "Remove $DiskNumber/$PartitionNumber"; $s = Get-Estado-Falso; $s.particiones = @($s.particiones | ForEach-Object { $_ } | Where-Object { -not ($_.DiskNumber -eq $DiskNumber -and $_.PartitionNumber -eq $PartitionNumber) }); ConvertTo-Json -InputObject $s -Depth 6 | Set-Content -LiteralPath (Join-Path $env:NIT_RAIZ 'discos.json') -Encoding UTF8 }
function Add-Falsa($disco, [int64]$posicion, [int64]$tam, $letra) { $s = Get-Estado-Falso; $s.particiones = @($s.particiones | ForEach-Object { $_ }) + [pscustomobject]@{ DiskNumber = $disco; PartitionNumber = 9; Offset = $posicion; Size = $tam; DriveLetter = $letra; GptType = ''; MbrType = 7; IsActive = $false; IsBoot = $false; IsSystem = $false; AccessPaths = @(); Guid = ''; volumen = $null }; ConvertTo-Json -InputObject $s -Depth 6 | Set-Content -LiteralPath (Join-Path $env:NIT_RAIZ 'discos.json') -Encoding UTF8 }
function New-Partition { param($DiskNumber, $Offset, $Size, [switch]$UseMaximumSize, $GptType, $MbrType, [switch]$AssignDriveLetter, $DriveLetter, $ErrorAction) Add-Orden "New $DiskNumber offset=$Offset size=$Size max=$UseMaximumSize tipo=$GptType$MbrType letra=$DriveLetter"; Add-Falsa $DiskNumber $Offset $Size $(if ($DriveLetter) { [string]$DriveLetter } elseif ($AssignDriveLetter) { 'Q' }); [pscustomobject]@{ PartitionNumber = 9 } }
function Add-PartitionAccessPath { param($DiskNumber, $PartitionNumber, [switch]$AssignDriveLetter, $ErrorAction) Add-Orden "DarLetra $DiskNumber/$PartitionNumber" }
function Format-Volume { [CmdletBinding()] param([Parameter(ValueFromPipeline)]$Partition, $FileSystem, $NewFileSystemLabel, $Confirm, [switch]$Force) process { Add-Orden "Format $FileSystem $NewFileSystemLabel" } }
function Set-Partition { param($DiskNumber, $PartitionNumber, $NewDriveLetter, $IsActive, $ErrorAction) Add-Orden "Set $DiskNumber/$PartitionNumber letra=$NewDriveLetter activa=$IsActive" }
function Remove-PartitionAccessPath { param($DiskNumber, $PartitionNumber, $AccessPath, $ErrorAction) Add-Orden "QuitarLetra $DiskNumber/$PartitionNumber $AccessPath" }
function Set-Disk { param($Number, $IsOffline, $IsReadOnly, $ErrorAction) Add-Orden "Disk $Number offline=$IsOffline lectura=$IsReadOnly" }
function Initialize-Disk { param($Number, $PartitionStyle, $ErrorAction) Add-Orden "Init $Number $PartitionStyle" }
function Invoke-Proceso($exe, $arg) { if ($exe -eq 'diskpart.exe') { $f = ($arg -replace '^/s "', '').TrimEnd('"'); $t = (Get-Content -LiteralPath $f) -join ' | '; Add-Orden ('diskpart ' + $t); if ($t -match 'select disk (\d+) \| create partition logical size=(\d+) offset=(\d+)' -and -not (Get-Estado-Falso).logicaNoSale) { Add-Falsa ([int]$Matches[1]) ([int64]$Matches[3] * 1KB) ([int64]$Matches[2] * 1MB) $null } }; [pscustomobject]@{ Codigo = 0 } }
function powercfg.exe { Add-Orden "powercfg $args"; $global:LASTEXITCODE = 0 }
function vssadmin.exe { Add-Orden "vssadmin $args"; $global:LASTEXITCODE = 0 }
'@

try {
    New-Item -ItemType Directory -Force "$kit\Scripts", "$kit\Datos" | Out-Null
    '{"OcultarPeligro":false}' | Set-Content "$kit\Datos\Ajustes.json"; Set-Content "$kit\Datos\kit.id" 'prueba'
    $comun = [IO.File]::ReadAllText("$repo\Scripts\Comun.ps1", [Text.Encoding]::UTF8) + $falsos
    [IO.File]::WriteAllText("$kit\Scripts\Comun.ps1", $comun, $bom)
    $motor = [IO.File]::ReadAllText("$repo\Scripts\Particiones_Motor.ps1", [Text.Encoding]::UTF8)
    # reagentc se llama por ruta completa: se redirige a una función; la letra del kit se fija en K para que no coincida con las de prueba
    $motor = $motor.Replace("`$re = Join-Path `$env:SystemRoot 'System32\reagentc.exe'", "`$re = { Add-Orden ""reagentc `$args""; `$global:LASTEXITCODE = [int](`$args -contains '/enable' -and (Get-Estado-Falso).reFalla) }").Replace('"$($p.letra):\Windows\System32\Recovery\Winre.wim"', '"$env:NIT_RAIZ\Winre.wim"').Replace('$letraKit = (Get-KitRaiz).Substring(0, 1)', "`$letraKit = 'K'").Replace('$letraSistema = $env:SystemDrive.Substring(0, 1)', "`$letraSistema = 'C'")
    [IO.File]::WriteAllText("$kit\Scripts\Particiones_Motor.ps1", $motor, $bom)

    $G = [int64]1GB; $MiB = [int64]1MB
    function Part($disco, $num, $offset, $tam, $letra, $tipo, [hashtable]$mas = @{}) {
        $o = @{ DiskNumber = $disco; PartitionNumber = $num; Offset = $offset; Size = $tam; DriveLetter = $letra; GptType = $tipo; MbrType = 0; IsActive = $false; IsBoot = $false; IsSystem = $false; AccessPaths = @(); Guid = ''; volumen = $null }
        if ($letra) { $o.volumen = @{ FileSystem = 'NTFS'; FileSystemLabel = "Vol$letra"; SizeRemaining = [int64]($tam / 2); min = [int64]($tam / 4); max = $tam } ; $o.AccessPaths = @("${letra}:\") }
        foreach ($k in $mas.Keys) { $o[$k] = $mas[$k] }
        $o
    }
    $basico = '{ebd0a0a2-b9e5-4433-87c0-68b6b72699c7}'; $esp = '{c12a7328-f81f-11d2-ba4b-00a0c93ec93b}'; $rec = '{de94bba4-06d1-4d40-a16a-bfd50179d6ac}'
    $cOff = 101 * $MiB; $cTam = 100 * $G; $recOff = $cOff + $cTam
    $estado = @{
        discos = @(
            @{ Number = 0; UniqueId = 'SIS'; FriendlyName = 'Disco del sistema'; Size = 200 * $G; PartitionStyle = 'GPT'; BusType = 'NVMe'; HealthStatus = 'Healthy'; IsOffline = $false; IsReadOnly = $false; IsBoot = $true; IsSystem = $true }
            @{ Number = 1; UniqueId = 'DAT'; FriendlyName = 'Disco de datos'; Size = 100 * $G; PartitionStyle = 'MBR'; BusType = 'SATA'; HealthStatus = 'Healthy'; IsOffline = $false; IsReadOnly = $false; IsBoot = $false; IsSystem = $false }
            @{ Number = 2; UniqueId = 'NUEVO'; FriendlyName = 'Disco nuevo'; Size = 50 * $G; PartitionStyle = 'RAW'; BusType = 'USB'; HealthStatus = 'Healthy'; IsOffline = $true; IsReadOnly = $false; IsBoot = $false; IsSystem = $false })
        particiones = @(
            (Part 0 1 $MiB (100 * $MiB) $null $esp @{ IsSystem = $true }), (Part 0 2 $cOff $cTam 'C' $basico @{ IsBoot = $true; volumen = @{ FileSystem = 'NTFS'; FileSystemLabel = ''; SizeRemaining = 40 * $G; min = 70 * $G; max = $cTam } }),
            (Part 0 3 $recOff (1 * $G) $null $rec),
            (Part 1 1 $MiB (30 * $G) 'E' $null @{ MbrType = 7; volumen = @{ FileSystem = 'NTFS'; FileSystemLabel = 'Datos'; SizeRemaining = 10 * $G; min = 12 * $G; max = 60 * $G } }), (Part 1 2 (61 * $G) (5 * $G) 'K' $null @{ MbrType = 7 }))
        borrarFalla = $false; reFalla = $false; bateria = 0; comprobacion = 'NoErrorsFound'; bitlocker = $false; logicaNoSale = $false
        # El disco 2 (USB) no da datos físicos
        fisicos = @(@{ DeviceId = '0'; HealthStatus = 'Healthy'; contador = @{ Temperature = 38; Wear = 3; ReadErrorsUncorrected = 0 } },
            @{ DeviceId = '1'; HealthStatus = 'Warning'; contador = @{ Temperature = 0; Wear = $null; ReadErrorsUncorrected = 7 } })
        sinFisicos = $false
    }
    function Save-Estado { ConvertTo-Json -InputObject $estado -Depth 6 | Set-Content "$kit\discos.json" -Encoding UTF8 }
    Save-Estado
    function Invoke-Motor([string[]]$mas, $pedido, [string]$frase) {
        $env:NIT_RAIZ = $kit; Remove-Item "$kit\ordenes.txt" -ErrorAction SilentlyContinue
        Save-Estado   # cada llamada parte de los mismos discos
        if ($pedido) { $env:NIT_PARTICION = $pedido | ConvertTo-Json -Compress }
        if ($frase) { $env:NIT_PARTICION_FRASE = $frase }
        try { $s = @(& $ps -NoProfile -ExecutionPolicy Bypass -File "$kit\Scripts\Particiones_Motor.ps1" @mas); $c = $LASTEXITCODE }
        finally { Remove-Item Env:NIT_PARTICION, Env:NIT_PARTICION_FRASE -ErrorAction SilentlyContinue }
        $o = @(if (Test-Path "$kit\ordenes.txt") { Get-Content "$kit\ordenes.txt" -Encoding UTF8 })
        @{ Codigo = $c; Texto = $s -join "`n"; Datos = @($s | Where-Object { $_ -like '##PART##*' } | ForEach-Object { $_.Substring(8) | ConvertFrom-Json }); Ordenes = $o }
    }
    function Operar($p, $frase) { if ($frase) { Invoke-Motor @('-Accion', 'Operar', '-Ejecutar') $p $frase } else { Invoke-Motor @('-Accion', 'Operar') $p } }
    function Plan($r) { $r.Datos | Where-Object t -eq 'plan' }
    function Bloquea($p, $patron, $que) { $r = Operar $p 'APLICAR'; $b = @((Plan $r).bloqueos) -join ' '; Assert ($r.Codigo -eq 1 -and -not $r.Ordenes.Count -and $b -match $patron) "$que → $b [código $($r.Codigo), órdenes $($r.Ordenes -join ';')]" }

    # --- Mapa ---
    $r = Invoke-Motor @('-Accion', 'Mapa'); $mapa = $r.Datos[0]
    Assert ($r.Codigo -eq 0 -and @($mapa.discos).Count -eq 3) "mapa con tres discos $($r.Texto)"
    $sm = @($mapa.discos | ForEach-Object { if ($_.smart) { "$($_.smart.salud),$($_.smart.temperatura),$($_.smart.desgaste),$($_.smart.errores)" } else { '-' } }) -join ';'
    Assert ($sm -eq 'Healthy,38,3,0;Warning,,,7;-') "salud y temperatura solo cuando el disco las da (0 °C no es un dato): $sm"
    $estado.sinFisicos = $true; $r2 = Invoke-Motor @('-Accion', 'Mapa'); $estado.sinFisicos = $false
    Assert ($r2.Codigo -eq 0 -and @($r2.Datos[0].discos).Count -eq 3 -and -not @($r2.Datos[0].discos | Where-Object smart).Count) "si Windows no deja leer la salud, el mapa sale igual: $($r2.Texto)"
    $s = $mapa.discos[0]
    Assert ($s.esWindows -and @($s.particiones.clase) -join ',' -eq 'arranque,datos,recuperacion') 'clases de las particiones del sistema'
    Assert (@($s.huecos).Count -eq 1 -and $s.huecos[0].offset -eq ($recOff + 1 * $G)) 'hueco libre detrás de la recuperación'
    Assert ($mapa.discos[1].esKit -and @($mapa.discos[1].huecos).Count -eq 2) 'disco MBR con dos huecos y el kit'
    Assert (@($mapa.letras) -notcontains 'E' -and @($mapa.letras) -contains 'Q') 'letras libres'

    # --- Protecciones: nada se ejecuta ---
    $c = @{ op = 'borrar'; disco = 0; discoId = 'SIS'; offset = $cOff }
    Bloquea $c 'Windows en marcha' 'no borra Windows'
    Bloquea @{ op = 'formatear'; disco = 0; discoId = 'SIS'; offset = $MiB; forzar = $true } 'arranque' 'no formatea la EFI ni forzando'
    Bloquea @{ op = 'borrar'; disco = 1; discoId = 'DAT'; offset = 61 * $G } 'kit' 'no borra la partición del kit'
    Bloquea @{ op = 'borrar'; disco = 0; discoId = 'SIS'; offset = $recOff } 'protegida' 'la recuperación pide confirmar que se sabe'
    Bloquea @{ op = 'borrar'; disco = 1; discoId = 'OTRO'; offset = $MiB } 'ya no es el que elegiste' 'identificador de disco distinto'
    Bloquea @{ op = 'borrar'; disco = 1; discoId = 'DAT'; offset = 2 * $MiB } 'ya no está donde estaba' 'partición movida'
    Bloquea @{ op = 'activa'; disco = 0; discoId = 'SIS'; offset = $recOff } 'MBR|arranca' 'activa solo en MBR y nunca en el disco de arranque'
    Bloquea @{ op = 'letra'; disco = 0; discoId = 'SIS'; offset = $cOff; letra = 'Z' } 'Windows' 'no cambia la letra de C:'
    Bloquea @{ op = 'crear'; disco = 1; discoId = 'DAT'; offset = 30 * $G + $MiB; bytes = 500 * $G } 'caben como mucho' 'no crea más de lo que cabe'
    Bloquea @{ op = 'crear'; disco = 1; discoId = 'DAT'; offset = 30 * $G + $MiB; bytes = 40 * $G; sistema = 'FAT32' } '32 GB|caben' 'FAT32 grande'
    Bloquea @{ op = 'letra'; disco = 1; discoId = 'DAT'; offset = $MiB; letra = 'K' } 'ya está en uso' 'letra ocupada'
    Bloquea @{ op = 'encoger'; disco = 1; discoId = 'DAT'; offset = $MiB; bytes = 5 * $G } 'no deja bajar' 'encoger por debajo del mínimo'
    Bloquea @{ op = 'ampliar'; disco = 1; discoId = 'DAT'; offset = $MiB; bytes = 90 * $G } 'entre' 'ampliar por encima del máximo'
    Bloquea @{ op = 'inicializar'; disco = 0; discoId = 'SIS' } 'sin tabla|no se puede' 'no inicializa un disco con datos'
    Bloquea @{ op = 'formatear'; disco = 2; discoId = 'NUEVO'; offset = $MiB } 'ya no está|sin conexión' 'disco sin conexión'

    # --- Plan y confirmación ---
    $b = @{ op = 'borrar'; disco = 1; discoId = 'DAT'; offset = $MiB }
    $r = Operar $b
    Assert ($r.Codigo -eq 0 -and -not $r.Ordenes.Count -and (Plan $r).frase -eq 'BORRAR DISCO 1 PARTICION 1' -and (Plan $r).escribir) 'sin -Ejecutar solo enseña el plan'
    $r = Operar $b 'BORRAR DISCO 1 PARTICION 2'
    Assert ($r.Codigo -eq 2 -and -not $r.Ordenes.Count) 'con otra frase no hace nada'
    $r = Invoke-Motor @('-Accion', 'Operar', '-Ejecutar', '-SoloAnalizar') $b 'BORRAR DISCO 1 PARTICION 1'
    Assert (-not $r.Ordenes.Count) '-SoloAnalizar no ejecuta ni con la frase'
    $r = Operar $b 'BORRAR DISCO 1 PARTICION 1'
    Assert ($r.Codigo -eq 0 -and $r.Ordenes -join ';' -eq 'Remove 1/1') "borra lo pedido: $($r.Ordenes -join ';') $($r.Texto)"
    Assert (@(Get-ChildItem "$kit\Datos\Respaldo\Particiones" -Filter '*disco1.json').Count -ge 1) 'anota la tabla antes de cambiar'

    # --- Operaciones ---
    $r = Operar @{ op = 'crear'; disco = 1; discoId = 'DAT'; offset = 30 * $G + $MiB; bytes = 10 * $G; sistema = 'exFAT'; etiqueta = 'Fotos*?'; letra = 'Q' } 'APLICAR'
    Assert ($r.Codigo -eq 0 -and $r.Ordenes[0] -match "^New 1 offset=$(30 * $G + $MiB) size=$(10 * $G) .*letra=Q$" -and $r.Ordenes[1] -eq 'Format exFAT Fotos') "crear: $($r.Ordenes -join ';')"
    $r = Operar @{ op = 'formatear'; disco = 1; discoId = 'DAT'; offset = $MiB; sistema = 'NTFS'; etiqueta = 'Nuevo' } 'BORRAR DISCO 1 PARTICION 1'
    Assert ($r.Ordenes -join ';' -eq 'Format NTFS Nuevo') 'formatear'
    $r = Operar @{ op = 'ampliar'; disco = 1; discoId = 'DAT'; offset = $MiB; bytes = 0 } 'APLICAR'
    Assert ($r.Ordenes -join ';' -eq "Resize 1/1 $(60 * $G)") 'ampliar al máximo'
    $r = Operar @{ op = 'encoger'; disco = 1; discoId = 'DAT'; offset = $MiB; bytes = 20 * $G } 'APLICAR'
    Assert ($r.Ordenes -join ';' -eq "Resize 1/1 $(20 * $G)") 'encoger'
    $r = Operar @{ op = 'encoger'; disco = 1; discoId = 'DAT'; offset = $MiB; bytes = 20 * $G; sinPuntos = $true } 'BORRAR PUNTOS E'
    Assert ($r.Ordenes -join ';' -eq "Resize 1/1 $(20 * $G)") "si ya cabe, no borra los puntos: $($r.Ordenes -join ';')"
    $r = Operar @{ op = 'encoger'; disco = 1; discoId = 'DAT'; offset = $MiB; bytes = 5 * $G; sinPuntos = $true } 'BORRAR PUNTOS E'
    Assert ($r.Codigo -eq 1 -and $r.Ordenes -join ';' -match '^vssadmin delete shadows /for=E: /all /quiet$') "por debajo del mínimo borra los puntos y no redimensiona si sigue sin caber: $($r.Ordenes -join ';')"
    $r = Operar @{ op = 'letra'; disco = 1; discoId = 'DAT'; offset = $MiB; letra = '' } 'APLICAR'
    Assert ($r.Ordenes -join ';' -eq 'QuitarLetra 1/1 E:\') 'quitar letra'
    $r = Operar @{ op = 'activa'; disco = 1; discoId = 'DAT'; offset = $MiB } 'ACTIVAR DISCO 1 PARTICION 1'
    Assert ($r.Ordenes -join ';' -match '^Set 1/1 letra= activa=True$') 'marcar activa'
    $r = Operar @{ op = 'enlinea'; disco = 2; discoId = 'NUEVO' } 'APLICAR'
    Assert ($r.Ordenes[0] -match '^Disk 2 offline=False') "poner en línea: $($r.Ordenes -join ';')"
    $estado.discos[2].IsOffline = $false; Save-Estado
    $r = Operar @{ op = 'inicializar'; disco = 2; discoId = 'NUEVO'; estilo = 'GPT' } 'INICIALIZAR DISCO 2'
    Assert ($r.Ordenes -join ';' -eq 'Init 2 GPT') 'inicializar'

    $comprobar = @{ op = 'comprobar'; disco = 1; discoId = 'DAT'; offset = $MiB }
    $r = Operar $comprobar 'APLICAR'
    Assert ($r.Codigo -eq 0 -and $r.Ordenes -join ';' -eq 'Repair E scan=True' -and ($r.Datos | Where-Object t -eq 'fin').mensaje -eq 'Hecho.') "comprobar solo lee: $($r.Ordenes -join ';') $($r.Texto)"
    $estado.comprobacion = 'ScanNeeded'; Save-Estado
    $r = Operar $comprobar 'APLICAR'
    Assert (($r.Datos | Where-Object t -eq 'fin').mensaje -match 'chkdsk E') 'comprobar con errores lo dice'
    foreach ($estadoBat in 1, 4, 5) { $estado.bateria = $estadoBat; Save-Estado; Bloquea $b 'cargador' "con batería (estado $estadoBat) no se borra" }
    $estado.bateria = 2; Save-Estado
    $r = Operar $b
    Assert ($r.Codigo -eq 0) 'enchufado (estado 2) sí deja'
    $estado.bateria = 0

    $mover = @{ op = 'recuperacion'; disco = 0; discoId = 'SIS'; offset = $cOff }
    $estado.particiones[1].volumen.max = $cTam + 100 * $G - 1 * $G - $cOff; Save-Estado
    $r = Operar $mover 'MOVER RECUPERACION'
    Assert ($r.Codigo -eq 1 -and $r.Ordenes -join ';' -eq 'reagentc /disable;reagentc /enable' -and $r.Texto -match 'Winre\.wim') "sin Winre.wim dentro de Windows no borra nada: $($r.Ordenes -join ';')"
    Set-Content "$kit\Winre.wim" 'x'
    $estado.bitlocker = $true; Save-Estado
    $r = Operar $mover 'MOVER RECUPERACION'
    Assert ($r.Codigo -eq 0 -and $r.Ordenes[0] -eq 'Suspender C: 1' -and $r.Ordenes[1] -eq 'reagentc /disable') "con BitLocker lo suspende antes de tocar nada: $($r.Ordenes -join ';')"
    $estado.bitlocker = $false; Save-Estado
    $r = Operar $mover 'MOVER RECUPERACION'
    $o = $r.Ordenes -join ';'
    Assert ($r.Codigo -eq 0 -and $o -match '^reagentc /disable;Remove 0/3;Resize 0/2 \d+;New 0 .*tipo=\{de94bba4-06d1-4d40-a16a-bfd50179d6ac\}.*;Format NTFS Recovery;diskpart .*gpt attributes=0x8000000000000001;reagentc /enable$') "apartar la recuperación: $o`n$($r.Texto)"
    $tamRec = 1 * $G; $donde = [int64]([math]::Floor((200 * $G - $MiB - $tamRec) / $MiB) * $MiB)
    Assert ($o -match "New 0 offset=$donde size=$tamRec ") "la recuperación va al final y con su tamaño, no con todo el hueco: $o"
    $estado.reFalla = $true; Save-Estado
    $r = Operar $mover 'MOVER RECUPERACION'
    Assert ($r.Codigo -eq 1 -and ($r.Datos | Where-Object t -eq 'fin').ok -eq $false) "si la recuperación no se activa no dice «Hecho» (código $($r.Codigo))"
    $estado.reFalla = $false
    $estado.particiones += (Part 0 4 (150 * $G) (16 * $MiB) $null '{e3c9e316-0b5c-4db8-817d-f92df00215ae}'); Save-Estado
    Bloquea @{ op = 'borrar'; disco = 0; discoId = 'SIS'; offset = 150 * $G; forzar = $true } 'reservada' 'la reservada del disco de Windows no se borra ni forzando'
    $estado.particiones += (Part 1 3 (70 * $G) (20 * $G) $null $null @{ MbrType = 5 }); Save-Estado
    $h = @((Invoke-Motor @('-Accion', 'Mapa')).Datos[0].discos[1].huecos)
    $dentro = @($h | Where-Object { $_.offset -ge 70 * $G -and $_.offset -lt 90 * $G })
    Assert ($dentro.Count -eq 1 -and $dentro[0].logico -and $dentro[0].offset -eq (70 * $G + $MiB) -and $dentro[0].bytes -eq (20 * $G - $MiB) -and -not @($h | Where-Object { $_.logico -and $_.offset -lt 70 * $G }).Count) "el hueco de la extendida sale marcado como de lógicas: $(($h | ForEach-Object { "$($_.offset):$($_.logico)" }) -join ',')"

    # --- Tipo de partición al crear ---
    $enExt = @{ op = 'crear'; disco = 1; discoId = 'DAT'; offset = 70 * $G + $MiB; bytes = 4 * $G; sistema = 'NTFS' }
    $fuera = @{ op = 'crear'; disco = 1; discoId = 'DAT'; offset = 30 * $G + $MiB; bytes = 4 * $G; sistema = 'NTFS' }
    $gpt = @{ op = 'crear'; disco = 0; discoId = 'SIS'; offset = $recOff + 1 * $G; bytes = 1 * $G }
    function Con($base, [hashtable]$mas) { $p = $base.Clone(); foreach ($k in $mas.Keys) { $p[$k] = $mas[$k] }; $p }
    Bloquea (Con $enExt @{ tipo = 'primaria' }) 'solo caben unidades lógicas' 'dentro de la extendida no hay primarias'
    Bloquea (Con $fuera @{ tipo = 'logica' }) 'no vale' 'fuera de la extendida no hay lógicas'
    Bloquea (Con $fuera @{ tipo = 'extendida' }) 'Ya hay una' 'solo una extendida'
    Bloquea (Con $fuera @{ tipo = 'efi' }) 'no vale' 'EFI no es un tipo de MBR'
    Bloquea (Con $gpt @{ tipo = 'primaria' }) 'no vale' 'en GPT no hay primarias'
    Bloquea (Con $gpt @{ tipo = 'efi'; bytes = 50 * $MiB }) '100 MB' 'EFI demasiado pequeña'
    Bloquea (Con $gpt @{ tipo = 'recuperacion'; bytes = 100 * $MiB }) '300 MB' 'recuperación demasiado pequeña'
    Bloquea (Con $gpt @{ tipo = 'efi'; letra = 'Q' }) 'no lleva letra' 'la EFI no lleva letra'

    $r = Operar (Con $gpt @{ tipo = 'efi' }) 'APLICAR'; $o = $r.Ordenes -join ';'
    Assert ($r.Codigo -eq 0 -and $o -match "^New 0 .*tipo=\{c12a7328-f81f-11d2-ba4b-00a0c93ec93b\} letra=;Format FAT32 SYSTEM;QuitarLetra 0/9 Q:\\$") "EFI: FAT32 y sin letra: $o $($r.Texto)"
    Assert ((@((Plan $r).avisos) -join ' ') -match 'ya tiene una partición EFI' -and (@((Plan $r).avisos) -join ' ') -match 'archivos de arranque') 'avisa de que no basta para arrancar'
    $r = Operar (Con $gpt @{ tipo = 'recuperacion' }) 'APLICAR'; $o = $r.Ordenes -join ';'
    Assert ($r.Codigo -eq 0 -and $o -match "tipo=\{de94bba4-06d1-4d40-a16a-bfd50179d6ac\} letra=;Format NTFS Recovery;diskpart select disk 0 \| select partition 9 \| gpt attributes=0x8000000000000001;QuitarLetra 0/9 Q:\\$") "recuperación: marcada y sin letra: $o $($r.Texto)"

    $r = Operar (Con $enExt @{ tipo = 'logica'; etiqueta = 'Logica'; letra = 'Q' }) 'APLICAR'; $o = $r.Ordenes -join ';'
    Assert ($r.Codigo -eq 0 -and $o -eq "diskpart select disk 1 | create partition logical size=4096 offset=$((70 * $G + $MiB) / 1KB);Set 1/9 letra=Q activa=;Format NTFS Logica") "unidad lógica en su hueco: $o $($r.Texto)"
    $estado.logicaNoSale = $true; Save-Estado
    $r = Operar (Con $enExt @{ tipo = 'logica' }) 'APLICAR'
    Assert ($r.Codigo -eq 1 -and -not @($r.Ordenes -like 'Format*').Count) "si la lógica no aparece donde debe, no formatea nada: $($r.Ordenes -join ';')"
    $estado.logicaNoSale = $false

    $estado.particiones = @($estado.particiones | Where-Object { -not ($_.DiskNumber -eq 1 -and $_.PartitionNumber -in 3, 4) }); Save-Estado
    $r = Operar (Con $fuera @{ tipo = 'extendida' }) 'APLICAR'; $o = $r.Ordenes -join ';'
    Assert ($r.Codigo -eq 0 -and $o -match '^New 1 offset=\d+ size=\d+ max=False tipo=Extended letra=$') "extendida: sin formato ni letra: $o $($r.Texto)"
    $estado.particiones += (Part 1 5 (62 * $G) (1 * $G) $null $null @{ MbrType = 7 }), (Part 1 6 (64 * $G) (1 * $G) $null $null @{ MbrType = 7 }); Save-Estado
    Bloquea (Con $fuera @{ tipo = 'primaria' }) 'cuatro' 'un MBR no admite una quinta principal'
    $estado.particiones += (Part 1 3 (70 * $G) (20 * $G) $null $null @{ MbrType = 5 }); Save-Estado
    $estado.particiones += (Part 1 4 (95 * $G) (2 * $G) $null $null @{ MbrType = 7; volumen = @{ FileSystem = 'NTFS'; FileSystemLabel = ''; SizeRemaining = $G; min = $G; max = 2 * $G }; AccessPaths = @('x') }); Save-Estado
    Bloquea @{ op = 'encoger'; disco = 1; discoId = 'DAT'; offset = 95 * $G; bytes = [int64](1.5 * $G); sinPuntos = $true } 'Sin letra' 'borrar puntos exige letra'
    $estado.borrarFalla = $true; Save-Estado   # el estado de partida vuelve a tener la recuperación
    $r = Operar @{ op = 'borrar'; disco = 0; discoId = 'SIS'; offset = $recOff; forzar = $true } 'BORRAR DISCO 0 PARTICION 3'
    Assert ($r.Codigo -eq 0 -and $r.Ordenes -join ';' -eq 'diskpart select disk 0 | select partition 3 | delete partition override') "protegida con diskpart: $($r.Ordenes -join ';')"
} finally {
    Remove-Item Env:NIT_RAIZ -ErrorAction SilentlyContinue
    if (Test-Path $kit) { Remove-Item $kit -Recurse -Force }
}
if ($script:fallos) { Write-Output "$($script:fallos) comprobación(es) mal"; exit 1 }
Write-Output 'Todo bien'
exit 0
