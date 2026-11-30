# Prueba del plan de clonado y de la limpieza tras cancelar SIN tocar ningún disco ni el registro del sistema: el script se
# copia a un kit temporal donde los cmdlets de almacenamiento son de mentira y la clave de restos vive en HKCU.
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { }
$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$kit = Join-Path $env:TEMP "Nitrit0_PruebaClon_$PID"
$clave = "HKCU:\Software\Nitrit0_PruebaClon_$PID"
$ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$bom = New-Object Text.UTF8Encoding($true)
$script:fallos = 0
function Assert([bool]$ok, [string]$que) { if ($ok) { Write-Output "ok  $que" } else { $script:fallos++; Write-Output "MAL $que" } }

$falsos = @'

function Test-EsAdmin { $true }
function Get-Estado-Falso { Get-Content -LiteralPath (Join-Path $env:NIT_RAIZ 'discos.json') -Raw -Encoding UTF8 | ConvertFrom-Json }
function Get-Disk { param($Number, $ErrorAction) $d = @((Get-Estado-Falso).discos | ForEach-Object { $_ }); if ($null -ne $Number) { $d | Where-Object { $_.Number -eq $Number } } else { $d } }
function Get-Partition { param($DiskNumber, $PartitionNumber, $DriveLetter, $ErrorAction) $p = @((Get-Estado-Falso).particiones | ForEach-Object { $_ }); if ($DriveLetter) { $p | Where-Object { $_.DriveLetter -eq $DriveLetter } } elseif ($null -ne $DiskNumber) { $p | Where-Object { $_.DiskNumber -eq $DiskNumber } } else { $p } }
function Remove-PartitionAccessPath { param($DiskNumber, $PartitionNumber, $AccessPath, $ErrorAction) Add-Content -LiteralPath (Join-Path $env:NIT_RAIZ 'ordenes.txt') -Value "QuitarLetra $DiskNumber/$PartitionNumber $AccessPath" }
function Get-Volume { param($DriveLetter, $ErrorAction) $v = @((Get-Estado-Falso).volumenes | ForEach-Object { $_ }); if ($DriveLetter) { $v | Where-Object { $_.DriveLetter -eq $DriveLetter } } else { $v } }
function Get-PhysicalDisk { param($ErrorAction) }
function Get-BitLockerVolume { param($MountPoint, $ErrorAction) $b = (Get-Estado-Falso).bitlocker; if (-not $b -or $MountPoint -ne 'E:') { throw 'sin BitLocker' }; [pscustomobject]@{ LockStatus = $(if ($b -eq 'bloqueado') { 'Locked' } else { 'Unlocked' }); VolumeStatus = 'FullyEncrypted' } }
function Get-CimInstance { param([Parameter(Position = 0)]$ClassName, $Filter) $s = Get-Estado-Falso; if ($ClassName -eq 'Win32_Battery' -and $s.bateria) { [pscustomobject]@{ BatteryStatus = $s.bateria } } elseif ($ClassName -eq 'Win32_Volume') { [pscustomobject]@{ DirtyBitSet = ($s.sucio -and $Filter -like "*'$($s.sucio):'*") } } elseif ($ClassName -eq 'Win32_PageFileUsage' -and $s.paginacion) { [pscustomobject]@{ Name = $s.paginacion } } }
function Get-Service { param($Name, $ErrorAction) }
function reg.exe { $global:LASTEXITCODE = 1 }
function powercfg.exe { Add-Content -LiteralPath (Join-Path $env:NIT_RAIZ 'ordenes.txt') -Value "powercfg $args"; $global:LASTEXITCODE = 0 }
'@

try {
    New-Item -ItemType Directory -Force "$kit\Scripts\Mantenimiento", "$kit\Datos", "$kit\imagen propia" | Out-Null
    Set-Content "$kit\Datos\kit.id" 'prueba'
    [IO.File]::WriteAllText("$kit\Scripts\Comun.ps1", [IO.File]::ReadAllText("$repo\Scripts\Comun.ps1", [Text.Encoding]::UTF8) + $falsos, $bom)
    $texto = [IO.File]::ReadAllText("$repo\Scripts\Mantenimiento\Clonar_Disco.ps1", [Text.Encoding]::UTF8)
    # La letra del kit y la del sistema se fijan, Windows se reconoce por la letra W y los restos se anotan en HKCU
    $cambios = @(
        @('(Get-KitRaiz).Substring(0, 1)', "'K'"), @('$env:SystemDrive.TrimEnd('':'')', "'C'"),
        @('(Test-Path -LiteralPath (''{0}:\Windows\System32\config\SYSTEM'' -f $p.DriveLetter))', "`$p.DriveLetter -eq 'W'"),
        @('HKLM:\SOFTWARE\Nitrit0\ClonadoSnap', $clave),
        @('HKLM:\SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes', "$clave\Planes"),
        @('(''{0}:\hiberfil.sys'' -f $win.DriveLetter)', '(Join-Path $env:NIT_RAIZ ''hiberfil.sys'')'))
    foreach ($c in $cambios) { Assert ($texto.Contains($c[0])) "el script aún tiene «$($c[0])»"; $texto = $texto.Replace($c[0], $c[1]) }
    [IO.File]::WriteAllText("$kit\Scripts\Mantenimiento\Clonar_Disco.ps1", $texto, $bom)

    $G = [int64]1GB
    $basico = '{ebd0a0a2-b9e5-4433-87c0-68b6b72699c7}'; $esp = '{c12a7328-f81f-11d2-ba4b-00a0c93ec93b}'
    function Disco($n, $tam, [hashtable]$mas = @{}) { $o = @{ Number = $n; UniqueId = "D$n"; FriendlyName = "Disco $n"; Size = $tam; PartitionStyle = 'GPT'; BusType = 'SATA'; IsOffline = $false; IsReadOnly = $false; IsBoot = $false; IsSystem = $false; LogicalSectorSize = 512 }; foreach ($k in $mas.Keys) { $o[$k] = $mas[$k] }; $o }
    function Part($disco, $num, $tam, $letra, $tipo) { @{ DiskNumber = $disco; PartitionNumber = $num; Offset = $num * $G; Size = $tam; DriveLetter = $letra; GptType = $tipo } }
    $estado = @{
        discos = @((Disco 0 (500 * $G) @{ IsBoot = $true }), (Disco 1 (1000 * $G)), (Disco 2 (240 * $G)), (Disco 3 (2000 * $G)))
        particiones = @((Part 0 1 (100 * $G) 'C' $basico), (Part 3 1 (2000 * $G) 'K' $basico),
            (Part 1 1 (100MB) $null $esp), (Part 1 2 (200 * $G) 'W' $basico), (Part 1 3 (700 * $G) 'E' $basico), (Part 0 2 (300 * $G) 'F' $basico))
        volumenes = @(@{ DriveLetter = 'W'; Size = 200 * $G; SizeRemaining = 120 * $G; FileSystem = 'NTFS'; FileSystemLabel = ''; DriveType = 'Fixed' },
            @{ DriveLetter = 'E'; Size = 700 * $G; SizeRemaining = 100 * $G; FileSystem = 'NTFS'; FileSystemLabel = 'Datos'; DriveType = 'Fixed' },
            @{ DriveLetter = 'F'; Size = 300 * $G; SizeRemaining = 290 * $G; FileSystem = 'NTFS'; FileSystemLabel = ''; DriveType = 'Fixed' })
        bateria = 0; sucio = ''; paginacion = ''; bitlocker = ''
    }
    function Invoke-Clon([string[]]$mas) {
        ConvertTo-Json -InputObject $estado -Depth 5 | Set-Content "$kit\discos.json" -Encoding UTF8
        $env:NIT_RAIZ = $kit
        $s = @(& $ps -NoProfile -ExecutionPolicy Bypass -File "$kit\Scripts\Mantenimiento\Clonar_Disco.ps1" @mas)
        @{ Codigo = $LASTEXITCODE; Texto = $s -join "`n" }
    }
    $par = '-Origen', '1', '-Destino', '2'

    $r = Invoke-Clon $par
    Assert ($r.Codigo -eq 1 -and $r.Texto -match 'se necesitan al menos') "con los datos no cabe en un disco menor: $($r.Texto)"
    $r = Invoke-Clon ($par + '-SoloSistema')
    Assert ($r.Codigo -eq 0 -and $r.Texto -match 'la partición E: se queda' -and $r.Texto -notmatch '(?m)^\s+Datos ') "solo el sistema sí cabe y no lleva datos: $($r.Texto)"
    Assert ($r.Texto -notmatch 'marcado para revisar|sectores distintos') 'sin avisos de más'

    $estado.sucio = 'W'; $estado.discos[2].LogicalSectorSize = 4096
    $r = Invoke-Clon ($par + '-SoloSistema')
    Assert ($r.Codigo -eq 0 -and $r.Texto -match 'volumen W: está marcado' -and $r.Texto -match '512 y 4096') "avisa del volumen sucio y de los sectores: $($r.Texto)"
    foreach ($b in 1, 4, 5) { $estado.bateria = $b; $r = Invoke-Clon ($par + '-SoloSistema'); Assert ($r.Codigo -eq 1 -and $r.Texto -match 'conecta el cargador') "con batería (estado $b) no clona" }
    $estado.bateria = 2; $r = Invoke-Clon ($par + '-SoloSistema'); Assert ($r.Codigo -eq 0) 'enchufado sí'

    $estado.paginacion = 'F:\pagefile.sys'; $estado.particiones[5].DiskNumber = 2
    $r = Invoke-Clon ($par + '-SoloSistema'); Assert ($r.Codigo -eq 1 -and $r.Texto -match 'está usando') "no borra un destino con la paginación: $($r.Texto)"
    $estado.paginacion = ''; $estado.particiones[5].DiskNumber = 0

    $estado.bitlocker = 'bloqueado'
    $r = Invoke-Clon @('-Origen', '1', '-Destino', '3'); Assert ($r.Codigo -eq 1 -and $r.Texto -match 'E: está bloqueada con BitLocker') "una partición de datos bloqueada para el clonado: $($r.Texto)"
    $r = Invoke-Clon ($par + '-SoloSistema'); Assert ($r.Codigo -eq 0) 'solo el sistema no necesita desbloquearla'
    $estado.bitlocker = 'abierto'
    $r = Invoke-Clon @('-Origen', '1', '-Destino', '3'); Assert ($r.Texto -match 'E: está cifrada con BitLocker') "avisa de que los datos quedarán sin cifrar: $($r.Texto)"
    $estado.bitlocker = ''

    Set-Content "$kit\hiberfil.sys" 'x'
    $r = Invoke-Clon ($par + '-SoloSistema'); Assert ($r.Texto -match 'hibernación') 'con el origen apagado avisa de la hibernación'
    Remove-Item "$kit\hiberfil.sys"

    $estado.particiones += (Part 1 4 (5 * $G) $null $basico)
    $r = Invoke-Clon ($par + '-SoloSistema'); Assert ($r.Texto -match '\(sin letra\) se queda' -and $r.Texto -notmatch 'asígnale una letra') "sin letra y solo el sistema no pide ponérsela: $($r.Texto)"
    $estado.particiones = @($estado.particiones | Select-Object -First 6)

    # Datos para la ventana de Disk: motivo del bloqueo y plan en JSON
    $estado.discos[2].IsSystem = $true
    $r = Invoke-Clon @('-ListarDiscos')
    $lista = @((($r.Texto -replace '(?s)^.*##DISCOS##', '') | ConvertFrom-Json) | ForEach-Object { $_ })
    $m = ($lista | Sort-Object Numero | ForEach-Object { "$($_.Numero)=$($_.Sistema)/$($_.Kit)/$($_.Motivo)" }) -join ';'
    Assert ($m -eq '0=True/False/Windows en marcha;1=False/False/;2=True/False/arranque del equipo;3=False/True/aquí está el kit') "cada disco bloqueado dice su motivo sin dejar de estar bloqueado: $m"
    $estado.discos[2].IsSystem = $false

    $r = Invoke-Clon ($par + '-SoloSistema')
    Assert ($r.Texto -notmatch '##PLAN##') 'fuera de Disk no se escribe el plan en JSON'
    $env:NIT_TWIN = '1'
    $r = Invoke-Clon ($par + '-SoloSistema')
    $pl = ($r.Texto -split "`n" | Where-Object { $_ -like '##PLAN##*' } | Select-Object -First 1) -replace '^##PLAN##', '' | ConvertFrom-Json
    Assert ($r.Codigo -eq 0 -and $pl.origen -eq 1 -and $pl.destino -eq 2 -and (@($pl.items | ForEach-Object { $_.tipo }) -join ',') -eq 'ESP,Windows' -and $pl.items[1].letra -eq 'W' -and $pl.items[1].bytes -gt 0 -and @($pl.bloqueos).Count -eq 0) "el plan llega con sus particiones: $($r.Texto)"
    $r = Invoke-Clon $par
    $linea = $r.Texto -split "`n" | Where-Object { $_ -like '##PLAN##*' } | Select-Object -First 1
    Assert ($r.Codigo -eq 1 -and $linea -match '"bloqueos":\["[^"]*se necesitan') "si no se puede clonar, el plan lleva los bloqueos como lista: $linea"
    Remove-Item Env:NIT_TWIN

    # Letras del Windows clonado: se quitan las de lo copiado; las demás se conservan
    $ast = [Management.Automation.Language.Parser]::ParseInput($texto, [ref]$null, [ref]$null)
    Invoke-Expression $ast.Find({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Get-LetrasSobrantes' }, $true).Extent.Text
    $Global:E = @{ Aviso = '!' }
    $gw = [guid]::NewGuid(); $gd = [guid]::NewGuid(); $ge = [guid]::NewGuid()
    $valores = @{ '\DosDevices\C:' = [byte[]]([Text.Encoding]::ASCII.GetBytes('DMIO:ID:') + $gw.ToByteArray()); '\DosDevices\D:' = [byte[]]([Text.Encoding]::ASCII.GetBytes('DMIO:ID:') + $gd.ToByteArray())
        '\DosDevices\E:' = [byte[]]([Text.Encoding]::ASCII.GetBytes('DMIO:ID:') + $ge.ToByteArray()); '\DosDevices\F:' = [byte[]](1..12); '\??\Volume{x}' = [byte[]](1..24) }
    $falsa = [pscustomobject]@{ V = $valores } | Add-Member -PassThru ScriptMethod GetValueNames { @($this.V.Keys) } | Add-Member -PassThru ScriptMethod GetValue { param($n) , $this.V[$n] }
    $q = @(Get-LetrasSobrantes $falsa @($gw.ToString(), $gd.ToString()) $gw.ToString() | Sort-Object)
    Assert (($q -join ' ') -eq '\DosDevices\C: \DosDevices\D:') "solo quita las letras de lo copiado: $($q -join ' ')"
    $q = @(Get-LetrasSobrantes $falsa @($gd.ToString()) ([guid]::NewGuid().ToString()))
    Assert ($q.Count -eq 4) "si no reconoce la de Windows, quita todas las letras: $($q -join ' ')"

    # Discos que cambian a mitad: no se escribe si el número o la letra ya son de otro
    foreach ($f in 'Confirm-Destino', 'Get-DiscosPerdidos', 'Get-ErroresDisco') { Invoke-Expression $ast.Find({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $f }, $true).Extent.Text }
    $d0 = [pscustomobject]@{ Number = 1; UniqueId = 'ORI'; Size = 100; FriendlyName = 'Viejo' }; $d1 = [pscustomobject]@{ Number = 2; UniqueId = 'DES'; Size = 200; FriendlyName = 'Nuevo' }
    $script:discosAhora = @($d0, $d1); $script:parteQ = [pscustomobject]@{ DiskNumber = 2; Guid = '{aa}' }
    function Get-Disk { param($Number, $ErrorAction) if ($null -ne $Number) { $script:discosAhora | Where-Object Number -eq $Number } else { $script:discosAhora } }
    function Get-Partition { param($DriveLetter, $ErrorAction) $script:parteQ }
    $plan = [pscustomobject]@{ DiscoO = $d0; DiscoD = $d1; Carpeta = "$kit\imagen propia" }; $Destino = 2; $propias = @{ 'Q' = '{aa}' }
    function Salta { try { Confirm-Destino 'Q'; '' } catch { $_.Exception.Message } }
    Assert ((Salta) -eq '' -and -not @(Get-DiscosPerdidos).Count) 'con todo en su sitio sigue'
    $script:parteQ = [pscustomobject]@{ DiskNumber = 5; Guid = '{zz}' }
    Assert ((Salta) -match 'La unidad Q: ya no es') "si la letra pasa a otro disco no se escribe: $(Salta)"
    Confirm-Destino   # sin letras que escribir, una que Windows haya quitado (recuperación) no corta el clonado
    $script:parteQ = $null
    Assert ((Salta) -match 'La unidad Q: ya no es') 'si la letra ha desaparecido tampoco se escribe en ella'
    $script:parteQ = [pscustomobject]@{ DiskNumber = 5; Guid = '{zz}' }
    $script:discosAhora = @($d0, [pscustomobject]@{ Number = 2; UniqueId = 'OTRO'; Size = 200; FriendlyName = 'Pendrive' })
    Assert ((Salta) -match 'destino ya no está') 'si el número pasa a otro disco no se escribe'
    Assert ((@(Get-DiscosPerdidos) -join " ") -match 'destino \(Nuevo\) ya no está') "dice qué disco se ha soltado: $(@(Get-DiscosPerdidos) -join ' ')"
    $script:discosAhora = @([pscustomobject]@{ Number = 4; UniqueId = 'ORI'; Size = 100; FriendlyName = 'Viejo' }, $d1)
    Assert ((@(Get-DiscosPerdidos) -join " ") -match 'era el 1 y ahora es el 4') 'y si ha vuelto con otro número'
    function Get-WinEvent { param($FilterHashtable, $ErrorAction) [pscustomobject]@{ Id = 157 }, [pscustomobject]@{ Id = 7 }, [pscustomobject]@{ Id = 7 } }
    $ev = @(Get-ErroresDisco (Get-Date)) -join ' | '
    Assert ($ev -match 'sector defectuoso \(2 veces' -and $ev -match 'extraído sin avisar \(1 veces') "cuenta lo que anota Windows: $ev"
    Assert (-not $texto.Contains('/MIR')) 'ninguna copia borra archivos en el destino'

    # Un programa que escribe en un disco soltado se corta; si no hay motivo, termina solo
    $comun = [Management.Automation.Language.Parser]::ParseFile("$repo\Scripts\Comun.ps1", [ref]$null, [ref]$null)
    foreach ($f in 'Stop-Arbol', 'Invoke-Proceso') { Invoke-Expression $comun.Find({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $f }, $true).Extent.Text }
    function Write-Log { }
    $Global:E = @{ Aviso = '!'; Reloj = '.'; Error = 'x' }
    $t0 = Get-Date
    $r = Invoke-Proceso 'ping.exe' '-n 60 127.0.0.1' 120 'prueba' 300 -Cortar { $true }
    Assert ($r.Codigo -eq -9997 -and ((Get-Date) - $t0).TotalSeconds -lt 30) "corta lo que ya no tiene sentido: código $($r.Codigo)"
    $r = Invoke-Proceso 'ping.exe' '-n 8 127.0.0.1' 60 'prueba' 300 -Cortar { $false }
    Assert ($r.Codigo -eq 0) "sin motivo no corta: código $($r.Codigo)"

    # El porcentaje de DISM sale como marca aparte, solo en Disk y solo si se pide
    $barra = '/c echo [====  42.5%  ====] & ping -n 6 127.0.0.1 >nul'
    $env:NIT_TWIN = '1'
    $s = @(Invoke-Proceso 'cmd.exe' $barra 60 'prueba' 300 -Avance 6>&1) | ForEach-Object { "$_" }
    Assert (@($s | Where-Object { $_ -eq '##AVANCE##42.5' }).Count -eq 1) "avisa del porcentaje una vez mientras no cambie: $($s -join ' | ')"
    $s = @(Invoke-Proceso 'cmd.exe' $barra 60 'prueba' 300 6>&1) | ForEach-Object { "$_" }
    Assert (-not @($s | Where-Object { $_ -like '##AVANCE##*' }).Count) 'sin -Avance no escribe la marca'
    Remove-Item Env:NIT_TWIN
    $s = @(Invoke-Proceso 'cmd.exe' $barra 60 'prueba' 300 -Avance 6>&1) | ForEach-Object { "$_" }
    Assert (-not @($s | Where-Object { $_ -like '##AVANCE##*' }).Count) 'fuera de Disk tampoco'
    Assert (@($texto | Select-String -AllMatches "'(Captura de Windows|Aplicar Windows)' 30 -Avance").Matches.Count -eq 2) 'las dos fases de DISM piden el avance'

    # Energía: se clona con una copia del plan sin suspensiones y luego se vuelve al de antes (powercfg de mentira)
    foreach ($f in 'Add-RegistroSnap', 'Remove-RegistroSnap', 'Restore-Energia', 'Set-EnergiaClonado') { Invoke-Expression $ast.Find({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $f }, $true).Extent.Text }
    $script:regSnap = $clave; $script:planes = "$clave\Planes"; $planA = [guid]::NewGuid().ToString(); $planB = [guid]::NewGuid().ToString()
    New-Item -Path $script:planes -Force | Out-Null
    function Set-Activo([string]$g) { if (-not (Test-Path -LiteralPath $script:planes)) { New-Item -Path $script:planes -Force | Out-Null }; New-ItemProperty -LiteralPath $script:planes -Name ActivePowerScheme -Value $g -Force | Out-Null }
    $script:ordenes = @(); $script:falla = ''
    function powercfg.exe { $script:ordenes += "$args"; $global:LASTEXITCODE = [int]($script:falla -and "$args" -like $script:falla); if ($args[0] -eq '/setactive') { Set-Activo $args[1] } }
    Set-Activo $planA
    $faltan = @(Set-EnergiaClonado)
    $copia = (Get-ItemProperty -LiteralPath $script:planes).ActivePowerScheme
    Assert (-not $faltan.Count -and $copia -ne $planA -and $script:ordenes[0] -eq "/duplicatescheme $planA $copia" -and @($script:ordenes -like '/set*valueindex*').Count -eq 8 -and -not @($script:ordenes -like "*valueindex $planA *").Count) "activa una copia sin suspensiones y no toca el plan del equipo: $($script:ordenes -join ';')"
    $script:ordenes = @()
    Assert ((Restore-Energia) -and (Get-ItemProperty -LiteralPath $script:planes).ActivePowerScheme -eq $planA -and $script:ordenes -contains "/delete $copia" -and -not (Get-ItemProperty -LiteralPath $clave).Energia) "vuelve al plan de antes y borra la copia: $($script:ordenes -join ';')"
    $script:falla = '*48e6b7a6*'
    $faltan = @(Set-EnergiaClonado); $script:falla = ''
    Assert (($faltan -join ';') -eq 'la suspensión selectiva de USB') "dice lo que no ha podido apagar: $($faltan -join ';')"
    Set-Activo $planB; $script:ordenes = @()
    Assert ((Restore-Energia) -and -not @($script:ordenes -like '/setactive*').Count) 'si se eligió otro plan mientras tanto, se respeta'

    # Limpieza tras cancelar: la imagen en una carpeta elegida a mano también se borra; un archivo con otro nombre, nunca
    $estado.volumenes = @()   # sin volúmenes: la limpieza no debe recorrer letras que aquí no existen
    $wim = "$kit\imagen propia\windows_clon_0a1b2c3d.wim"; Set-Content $wim 'x'
    New-Item -Path $clave -Force | Out-Null; New-ItemProperty -LiteralPath $clave -Name 'Imagen' -Value $wim -Force | Out-Null
    $estado.particiones[0].Guid = '{11111111-2222-3333-4444-555555555555}'
    New-ItemProperty -LiteralPath $clave -Name "Letra_$($estado.particiones[0].Guid)" -Value '1' -Force | Out-Null
    $planC = [guid]::NewGuid().ToString(); Set-Activo $planC
    New-ItemProperty -LiteralPath $clave -Name 'Energia' -Value "$planA|$planC" -Force | Out-Null
    $r = Invoke-Clon @('-LimpiarRestos')
    Assert (@(@(Get-Content "$kit\ordenes.txt" -ErrorAction SilentlyContinue) -match "^powercfg /setactive $planA").Count -eq 1) "la limpieza tras cancelar devuelve el plan de energía: $($r.Texto)"
    Assert ((Get-Content "$kit\ordenes.txt" -ErrorAction SilentlyContinue) -match '^QuitarLetra 0/1 C:' -and -not @((Get-Item -LiteralPath $clave).GetValueNames() | Where-Object { $_ -like 'Letra_*' }).Count) "quita la letra temporal anotada: $($r.Texto)"
    Assert ($r.Codigo -eq 0 -and -not (Test-Path $wim) -and -not (Get-ItemProperty -LiteralPath $clave).Imagen) "borra la imagen anotada: $($r.Texto)"
    $ajeno = "$kit\imagen propia\copia.wim"; Set-Content $ajeno 'x'
    New-ItemProperty -LiteralPath $clave -Name 'Imagen' -Value $ajeno -Force | Out-Null
    $r = Invoke-Clon @('-LimpiarRestos')
    Assert (Test-Path $ajeno) 'no borra un archivo que no es la imagen del clonador'
} finally {
    Remove-Item Env:NIT_RAIZ -ErrorAction SilentlyContinue
    if (Test-Path $clave) { Remove-Item $clave -Recurse -Force }
    if (Test-Path $kit) { Remove-Item $kit -Recurse -Force }
}
if ($script:fallos) { Write-Output "$($script:fallos) comprobación(es) mal"; exit 1 }
Write-Output 'Todo bien'
exit 0
