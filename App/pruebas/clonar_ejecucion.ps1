# Prueba el clonado DE PRINCIPIO A FIN sin tocar ningún disco: discos, DISM, robocopy, bcdboot y powercfg son de mentira y
# guardan su estado en memoria. Sirve sobre todo para el caso de un USB que se suelta a mitad y vuelve.
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { }
$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$kit = Join-Path $env:TEMP "Nitrit0_PruebaEjec_$PID"
$clave = "HKCU:\Software\Nitrit0_PruebaEjec_$PID"
$ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$bom = New-Object Text.UTF8Encoding($true)
$script:fallos = 0
function Assert([bool]$ok, [string]$que) { if ($ok) { Write-Output "ok  $que" } else { $script:fallos++; Write-Output "MAL $que" } }

$falsos = @'

# ---- discos de mentira: se leen una vez de discos.json y viven en memoria
$Global:S = Get-Content -LiteralPath (Join-Path $env:NIT_RAIZ 'discos.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$Global:S.particiones = @($Global:S.particiones | ForEach-Object { $_ })
$Global:S.discos = @($Global:S.discos | ForEach-Object { $_ })
$Global:fuera = $null; $Global:esperas = 0; $Global:veces = @{}; $Global:expulsado = $null
function Add-Orden([string]$t) { Add-Content -LiteralPath (Join-Path $env:NIT_RAIZ 'ordenes.txt') -Value $t -Encoding UTF8 }
function Test-EsAdmin { $true }
function Get-Disk { param($Number, $ErrorAction) $d = @($Global:S.discos | Where-Object { -not $Global:fuera -or $_.UniqueId -ne $Global:fuera }); if ($null -ne $Number) { $d | Where-Object { $_.Number -eq $Number } } else { $d } }
function Get-Partition {
    param($DiskNumber, $PartitionNumber, $DriveLetter, $ErrorAction)
    $vivos = @(Get-Disk | ForEach-Object { $_.Number })
    $p = @($Global:S.particiones | Where-Object { $vivos -contains $_.DiskNumber })
    if ($DriveLetter) { $p = @($p | Where-Object { $_.DriveLetter -eq [string]$DriveLetter }) }
    if ($null -ne $DiskNumber) { $p = @($p | Where-Object { $_.DiskNumber -eq $DiskNumber }) }
    if ($null -ne $PartitionNumber) { $p = @($p | Where-Object { $_.PartitionNumber -eq $PartitionNumber }) }
    $p
}
function Get-Volume { param($DriveLetter, $ErrorAction) $v = @($Global:S.volumenes | ForEach-Object { $_ }); if ($DriveLetter) { $v | Where-Object { $_.DriveLetter -eq [string]$DriveLetter } } else { $v } }
function Get-PhysicalDisk { param($ErrorAction) }
function Get-BitLockerVolume { param($MountPoint, $ErrorAction) throw 'sin BitLocker' }
function Get-CimInstance { param([Parameter(Position = 0)]$ClassName, $Filter) }
function Get-Service { param($Name, $ErrorAction) }
function Get-WinEvent { param($FilterHashtable, $ErrorAction) if ($Global:expulsado -and $Global:expulsado -ge $FilterHashtable.StartTime -and $FilterHashtable.Id -contains 157) { [pscustomobject]@{ Id = 157 } } }
function Clear-Disk { param($Number, [switch]$RemoveData, [switch]$RemoveOEM, $Confirm, $ErrorAction) Add-Orden "Clear $Number"; $Global:S.particiones = @($Global:S.particiones | Where-Object { $_.DiskNumber -ne $Number }); (Get-Disk -Number $Number).PartitionStyle = 'RAW'; (Get-Disk -Number $Number).LargestFreeExtent = (Get-Disk -Number $Number).Size }
function Initialize-Disk { param($Number, $PartitionStyle, $ErrorAction) (Get-Disk -Number $Number).PartitionStyle = $PartitionStyle }
function Remove-Partition { param($Confirm, $ErrorAction) }
function New-Letra { foreach ($c in 'Q', 'R', 'S', 'T', 'U', 'V', 'X', 'Y', 'Z') { if (-not @($Global:S.particiones | Where-Object { $_.DriveLetter -eq $c }).Count -and $Global:usadas -notcontains $c) { $Global:usadas += @($c); return $c } } }
$Global:usadas = @()
function New-Partition {
    param($DiskNumber, $Size, $GptType, [switch]$AssignDriveLetter, $ErrorAction)
    $n = 1 + @($Global:S.particiones | Where-Object { $_.DiskNumber -eq $DiskNumber }).Count
    $p = [pscustomobject]@{ DiskNumber = $DiskNumber; PartitionNumber = $n; Offset = $n * 1GB; Size = $Size; DriveLetter = $(if ($AssignDriveLetter) { New-Letra }); GptType = $GptType; Guid = "{$([guid]::NewGuid())}" }
    $Global:S.particiones = @($Global:S.particiones) + $p; Add-Orden "New $DiskNumber/$n $($p.DriveLetter)"; $p
}
function Add-PartitionAccessPath { param($DiskNumber, $PartitionNumber, [switch]$AssignDriveLetter, $ErrorAction) (Get-Partition -DiskNumber $DiskNumber -PartitionNumber $PartitionNumber).DriveLetter = New-Letra }
function Remove-PartitionAccessPath { param($DiskNumber, $PartitionNumber, $AccessPath, $ErrorAction) (Get-Partition -DiskNumber $DiskNumber -PartitionNumber $PartitionNumber).DriveLetter = $null }
function Format-Volume { param($Partition, $FileSystem, $NewFileSystemLabel, $Confirm, [switch]$Force, $ErrorAction) Add-Orden "Format $($Partition.DiskNumber)/$($Partition.PartitionNumber) $FileSystem" }
function Repair-Volume { param($DriveLetter, [switch]$Scan, $ErrorAction) Add-Orden "Repair $DriveLetter"; $Global:S.comprobacion }
function Test-Falso($ruta) { [bool](Get-Partition -DriveLetter ([string]$ruta).Substring(0, 1)) }
# ---- el corte: la primera vez que toca la herramienta indicada, el disco desaparece; vuelve tras dos esperas con otro número y sin letras
function Start-Sleep { param($Seconds, $Milliseconds) if ($Global:fuera) { $Global:esperas++; if ($Global:esperas -ge 2 -and -not $Global:S.corte.novuelve) {
            $d = @($Global:S.discos | Where-Object { $_.UniqueId -eq $Global:fuera })[0]; $viejo = $d.Number; $d.Number = [int]$Global:S.corte.vuelveComo
            foreach ($p in @($Global:S.particiones | Where-Object { $_.DiskNumber -eq $viejo })) { $p.DiskNumber = $d.Number; $p.DriveLetter = $null }
            Add-Orden "Vuelve $($d.UniqueId) como $($d.Number)"; $Global:fuera = $null } } }
function Invoke-Proceso {
    param($Ruta, $Argumentos, $TimeoutSeg, $Etiqueta, $LatidoSeg, [switch]$MostrarSalida, [scriptblock]$Cortar, [switch]$Avance)
    $que = if ($Argumentos -match '/Capture-Image') { 'captura' } elseif ($Argumentos -match '/Apply-Image') { 'aplicar' } else { $Ruta -replace '\.exe$', '' }
    $Global:veces[$que] = 1 + $Global:veces[$que]
    Add-Orden "$que $Argumentos"
    if ($Global:S.corte -and $Global:S.corte.en -eq $que -and $Global:veces[$que] -eq 1) {
        $Global:fuera = $Global:S.corte.disco; $Global:esperas = 0; Add-Orden "Se suelta $($Global:fuera) durante $que"
        if (-not $Global:S.corte.sigue) { return [pscustomobject]@{ Codigo = 16; TiempoAgotado = $false; Salida = 'dispositivo no listo'; Error = '' } }   # «sigue»: el disco soltado no es de los que usa esa herramienta
    }
    # «parpadeo»: nada más aplicar Windows el USB se suelta y vuelve solo, con las letras perdidas, antes del paso siguiente
    if ($Global:S.corte -and $Global:S.corte.en -eq 'parpadeo' -and $que -eq 'aplicar') { foreach ($p in @($Global:S.particiones | Where-Object { $_.DiskNumber -eq 2 })) { $p.DriveLetter = $null }; $Global:expulsado = Get-Date; Start-Sleep -Milliseconds 50; Add-Orden 'Parpadeo D2' }
    if ($que -eq 'captura' -and $Argumentos -match '/ImageFile:"([^"]+)"') { Set-Content -LiteralPath $Matches[1] -Value 'wim' }
    [pscustomobject]@{ Codigo = $(if ($que -eq 'robocopy') { 1 } else { 0 }); TiempoAgotado = $false; Salida = ''; Error = '' }
}
function reg.exe { $global:LASTEXITCODE = 0 }
function bcdedit.exe { $global:LASTEXITCODE = 0; 'path \Windows\system32\winload.efi' }
function powercfg.exe { $global:LASTEXITCODE = 0 }
'@

try {
    New-Item -ItemType Directory -Force "$kit\Scripts\Mantenimiento", "$kit\Datos", "$kit\imagen" | Out-Null
    Set-Content "$kit\Datos\kit.id" 'prueba'
    [IO.File]::WriteAllText("$kit\Scripts\Comun.ps1", [IO.File]::ReadAllText("$repo\Scripts\Comun.ps1", [Text.Encoding]::UTF8) + $falsos, $bom)
    $texto = [IO.File]::ReadAllText("$repo\Scripts\Mantenimiento\Clonar_Disco.ps1", [Text.Encoding]::UTF8)
    $cambios = @(
        @('(Get-KitRaiz).Substring(0, 1)', "'K'"), @('$env:SystemDrive.TrimEnd('':'')', "'C'"),
        @('(Test-Path -LiteralPath (''{0}:\Windows\System32\config\SYSTEM'' -f $p.DriveLetter))', "`$p.DriveLetter -eq 'W'"),
        @('HKLM:\SOFTWARE\Nitrit0\ClonadoSnap', $clave), @('HKLM:\SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes', "$clave\Planes"),
        @('Test-Path -LiteralPath (''{0}:\Windows', 'Test-Falso (''{0}:\Windows'), @('Test-Path -LiteralPath (''{0}:\EFI', 'Test-Falso (''{0}:\EFI'))
    foreach ($c in $cambios) { Assert ($texto.Contains($c[0])) "el script aún tiene «$($c[0])»"; $texto = $texto.Replace($c[0], $c[1]) }
    # En la prueba no se esperan 15 minutos a un disco que no vuelve
    $texto = $texto.Replace('$script:esperaSegundos = 900', '$script:esperaSegundos = 2')
    [IO.File]::WriteAllText("$kit\Scripts\Mantenimiento\Clonar_Disco.ps1", $texto, $bom)

    $G = [int64]1GB
    $basico = '{ebd0a0a2-b9e5-4433-87c0-68b6b72699c7}'; $esp = '{c12a7328-f81f-11d2-ba4b-00a0c93ec93b}'
    function Disco($n, $tam) { @{ Number = $n; UniqueId = "D$n"; SerialNumber = "S$n"; FriendlyName = "Disco $n"; Size = $tam; LargestFreeExtent = $tam; PartitionStyle = 'GPT'; BusType = 'USB'; IsOffline = $false; IsReadOnly = $false; IsBoot = ($n -eq 0); IsSystem = ($n -eq 0); LogicalSectorSize = 512 } }
    function Part($disco, $num, $tam, $letra, $tipo) { @{ DiskNumber = $disco; PartitionNumber = $num; Offset = $num * $G; Size = $tam; DriveLetter = $letra; GptType = $tipo; Guid = "{$([guid]::NewGuid())}" } }
    function New-Estado($corte) {
        @{ discos = @((Disco 0 (500 * $G)), (Disco 1 (500 * $G)), (Disco 2 (1000 * $G)), (Disco 3 (2000 * $G)))
            particiones = @((Part 0 1 (100 * $G) 'C' $basico), (Part 1 1 (100MB) $null $esp), (Part 1 2 (200 * $G) 'W' $basico), (Part 1 3 (100 * $G) 'E' $basico), (Part 3 1 (100 * $G) 'K' $basico), (Part 1 4 (1 * $G) $null '{de94bba4-06d1-4d40-a16a-bfd50179d6ac}'))
            volumenes = @(@{ DriveLetter = 'C'; Size = 100 * $G; SizeRemaining = 90 * $G; FileSystem = 'NTFS'; FileSystemLabel = ''; DriveType = 'Fixed'; UniqueId = 'VOL-C' },
                @{ DriveLetter = 'W'; Size = 200 * $G; SizeRemaining = 150 * $G; FileSystem = 'NTFS'; FileSystemLabel = ''; DriveType = 'Fixed'; UniqueId = 'VOL-W' },
                @{ DriveLetter = 'E'; Size = 100 * $G; SizeRemaining = 90 * $G; FileSystem = 'NTFS'; FileSystemLabel = 'Datos'; DriveType = 'Fixed'; UniqueId = 'VOL-E' })
            corte = $corte; comprobacion = 'NoErrorsFound' }
    }
    function Invoke-Ejecucion($corte) {
        Remove-Item "$kit\ordenes.txt" -ErrorAction SilentlyContinue
        ConvertTo-Json -InputObject (New-Estado $corte) -Depth 5 | Set-Content "$kit\discos.json" -Encoding UTF8
        $env:NIT_RAIZ = $kit; $env:NIT_TWIN = '1'
        $s = @(& $ps -NoProfile -ExecutionPolicy Bypass -File "$kit\Scripts\Mantenimiento\Clonar_Disco.ps1" -Origen 1 -Destino 2 -CarpetaImagen "$kit\imagen" -Ejecutar -Confirmo 'BORRAR DISCO 2')
        $o = @(if (Test-Path "$kit\ordenes.txt") { Get-Content "$kit\ordenes.txt" -Encoding UTF8 })
        @{ Codigo = $LASTEXITCODE; Texto = $s -join "`n"; Ordenes = $o }
    }
    function Veces($r, $patron) { @($r.Ordenes | Where-Object { $_ -match $patron }).Count }

    $r = Invoke-Ejecucion $null
    Assert ($r.Codigo -eq 0 -and $r.Texto -match 'CLONADO TERMINADO' -and (Veces $r '^Clear 2') -eq 1 -and (Veces $r '^robocopy ') -eq 2) "clonado completo sin cortes: $($r.Texto)`n$($r.Ordenes -join "`n")"

    $r = Invoke-Ejecucion @{ en = 'robocopy'; disco = 'D2'; vuelveComo = 7 }
    Assert ($r.Codigo -eq 0 -and $r.Texto -match 'CLONADO TERMINADO') "destino soltado copiando datos: vuelve y termina`n$($r.Texto)`n$($r.Ordenes -join "`n")"
    Assert ($r.Texto -match '##ESPERA##.*Vuelve a conectarlo' -and (Veces $r '^Clear ') -eq 1 -and (Veces $r '^robocopy ') -eq 3 -and (Veces $r '^aplicar ') -eq 1) "continúa por la copia: no borra otra vez ni repite Windows`n$($r.Ordenes -join "`n")"
    Assert ((Veces $r '^Repair ') -eq 1) 'antes de continuar comprueba la partición que estaba copiando'

    $r = Invoke-Ejecucion @{ en = 'aplicar'; disco = 'D2'; vuelveComo = 5 }
    $formatos = @($r.Ordenes | Where-Object { $_ -match '^Format 5/' })
    Assert ($r.Codigo -eq 0 -and (Veces $r '^aplicar ') -eq 2 -and $formatos.Count -eq 1 -and (Veces $r '^captura ') -eq 1) "destino soltado aplicando Windows: formatea solo esa partición y la repite sin capturar otra vez`n$($r.Texto)`n$($r.Ordenes -join "`n")"

    $r = Invoke-Ejecucion @{ en = 'captura'; disco = 'D1'; vuelveComo = 6 }
    Assert ($r.Codigo -eq 0 -and (Veces $r '^captura ') -eq 2 -and (Veces $r '^Clear ') -eq 1) "origen soltado capturando: repite la captura`n$($r.Texto)`n$($r.Ordenes -join "`n")"

    $r = Invoke-Ejecucion @{ en = 'captura'; disco = 'D2'; vuelveComo = 4; sigue = $true }
    Assert ($r.Codigo -eq 0 -and (Veces $r '^Clear 4') -eq 1 -and (Veces $r '^Clear 2') -eq 0) "destino que cambia de número antes de borrarse: se borra el mismo disco con su número nuevo`n$($r.Texto)`n$($r.Ordenes -join "`n")"

    $r = Invoke-Ejecucion @{ en = 'parpadeo' }
    Assert ($r.Codigo -eq 0 -and (Veces $r '^Clear ') -eq 1 -and (Veces $r '^aplicar ') -eq 1) "destino que parpadea entre dos pasos: recupera las letras y sigue`n$($r.Texto)`n$($r.Ordenes -join "`n")"

    $r = Invoke-Ejecucion @{ en = 'robocopy'; disco = 'D2'; novuelve = $true }
    Assert ($r.Codigo -eq 1 -and (Veces $r '^robocopy ') -eq 1 -and $r.Texto -match 'ya no está' -and (Veces $r '^bcdboot ') -eq 0) "si no vuelve, falla y no sigue escribiendo`n$($r.Texto)"
} finally {
    Remove-Item Env:NIT_RAIZ, Env:NIT_TWIN -ErrorAction SilentlyContinue
    if (Test-Path $clave) { Remove-Item $clave -Recurse -Force }
    if (Test-Path $kit) { Remove-Item $kit -Recurse -Force }
}
if ($script:fallos) { Write-Output "$($script:fallos) comprobación(es) mal"; exit 1 }
Write-Output 'Todo bien'
exit 0
