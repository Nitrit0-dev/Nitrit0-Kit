# =====================================================================
#  Puesta_Guiada_Para_App.ps1 - Motor de la «Puesta a punto guiada» del modo sencillo (Nitrit0)
#  Lee cómo está cada cambio y aplica SOLO los que se hayan elegido. La lista blanca es $Cambios: la app manda ids, nunca rutas ni valores.
#  Todo lo que cambia queda en «Deshacer cambios». Los temporales borrados no vuelven (los borra Limpieza_Motor.ps1).
#  Uso:  -Accion Leer                       -> una línea ##PG##{...}
#        -Accion Aplicar -Pedido '<json>'   (la app lo lanza con el pedido en NIT_GUIADA)
#        pedido: { cambios: [id], programas: [id], temporales: bool, punto: bool }
#  Parámetro: -SoloAnalizar (dice qué haría y no cambia nada)
#  Salida: 0 bien · 1 error · 2 cancelado
# =====================================================================
[CmdletBinding()]
param([ValidateSet('Leer', 'Aplicar')][string]$Accion = 'Leer', [string]$Pedido = $env:NIT_GUIADA, [Alias('Simular')][switch]$SoloAnalizar)
if (-not (Get-Command Write-Log -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'Comun.ps1'); Initialize-Kit (Split-Path -Parent $PSScriptRoot) }
$E = $Global:E
if (-not $PSBoundParameters.ContainsKey('Accion') -and $Pedido) { $Accion = 'Aplicar' }   # desde la app llega sin parámetros
try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding($false) } catch { }
function Send-Guiada($o) { [Console]::Out.WriteLine('##PG##' + ($o | ConvertTo-Json -Depth 5 -Compress)) }

$motivo = Test-ScriptAutorizado $PSCommandPath
if (-not $motivo) { $motivo = Test-ScriptAutorizado (Join-Path $PSScriptRoot 'Limpieza_Motor.ps1') }
if ($motivo) { Send-Guiada @{ ok = $false; mensaje = "El motor de la puesta a punto $motivo." }; Exit-Kit 'Error' "Un script de la puesta a punto $motivo." }

# Limpieza_Motor escribe JSON directamente en la consola: se recoge para leerlo aquí
function Invoke-Motor([hashtable]$p) {
    $texto = New-Object IO.StringWriter; $antes = [Console]::Out; [Console]::SetOut($texto)
    try { & (Join-Path $PSScriptRoot 'Limpieza_Motor.ps1') @p | Out-Null } finally { [Console]::SetOut($antes) }
    foreach ($l in ($texto.ToString() -split "`r?`n")) { if ($l.StartsWith('{')) { $l | ConvertFrom-Json } }
}

$portatil = [bool](Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue)
$cv = 'HKCU:\Software\Microsoft\Windows\CurrentVersion'
$pol = 'HKLM:\SOFTWARE\Policies\Microsoft'
$tiendaInicio = 'HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\SystemAppData'
$catsTemporales = 'temp-usuario', 'temp-windows', 'windows-update', 'informes-error', 'miniaturas'   # ninguna cierra navegadores ni toca la Papelera
$planAlto = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'; $planMaximo = 'e9a42b02-d5df-448d-aa00-03f14749eb61'; $planEquilibrado = '381b4222-f694-41f0-9685-ff5bb260df2e'
$usbSub = '2a737441-1930-4402-8d77-b2bebba308a3'; $usbAj = '48e6b7a6-50f5-4782-a5d4-53bb8f07e226'

# Ruta, nombre, valor que queremos, tipo y lo que vale si el valor no existe (solo cuando Windows ya viene así)
function New-Valor([string]$Ruta, [string]$Nombre, $Valor, [string]$Tipo = 'DWord', $PorDefecto = $null) { @{ Ruta = $Ruta; Nombre = $Nombre; Valor = $Valor; Tipo = $Tipo; Def = $PorDefecto } }

$Cambios = @(
    @{ Id = 'sugerencias'; Pregunta = 'anuncios'; Ambito = 'usuario'; Titulo = 'Sin sugerencias ni aplicaciones promocionadas'
       Valores = @(foreach ($n in 'SubscribedContent-338388Enabled', 'SubscribedContent-338389Enabled', 'SubscribedContent-353694Enabled', 'SubscribedContent-353696Enabled', 'SubscribedContent-338393Enabled', 'SubscribedContent-310093Enabled',
               'SilentInstalledAppsEnabled', 'SystemPaneSuggestionsEnabled', 'SoftLandingEnabled', 'RotatingLockScreenEnabled', 'OemPreInstalledAppsEnabled', 'PreInstalledAppsEnabled') { New-Valor "$cv\ContentDeliveryManager" $n 0 }) }
    @{ Id = 'busqueda'; Pregunta = 'anuncios'; Ambito = 'usuario'; Titulo = 'Buscar en Inicio solo mira en tu equipo'
       Valores = @((New-Valor "$cv\Search" 'BingSearchEnabled' 0), (New-Valor 'HKCU:\Software\Policies\Microsoft\Windows\Explorer' 'DisableSearchBoxSuggestions' 1)) }
    @{ Id = 'animaciones'; Pregunta = 'efectos'; Ambito = 'usuario'; Titulo = 'Sin transparencias ni animaciones'
       Valores = @((New-Valor "$cv\Themes\Personalize" 'EnableTransparency' 0), (New-Valor 'HKCU:\Control Panel\Desktop\WindowMetrics' 'MinAnimate' '0' 'String'), (New-Valor "$cv\Explorer\Advanced" 'TaskbarAnimations' 0)) }
    @{ Id = 'menus'; Pregunta = 'efectos'; Ambito = 'usuario'; Titulo = 'Menús más rápidos'; Valores = @((New-Valor 'HKCU:\Control Panel\Desktop' 'MenuShowDelay' '50' 'String')) }
    @{ Id = 'tienda'; Pregunta = 'fondo'; Ambito = 'usuario'; Titulo = 'Aplicaciones de la Tienda sin segundo plano'; Valores = @((New-Valor "$cv\BackgroundAccessApplications" 'GlobalUserDisabled' 1)) }
    @{ Id = 'edge'; Pregunta = 'fondo'; Ambito = 'pc'; Titulo = 'Edge sin precarga ni procesos por detrás'; Valores = @((New-Valor "$pol\Edge" 'StartupBoostEnabled' 0), (New-Valor "$pol\Edge" 'BackgroundModeEnabled' 0)) }
    @{ Id = 'diagnostico'; Pregunta = 'datos'; Ambito = 'pc'; Titulo = 'Datos de diagnóstico al mínimo'; Valores = @((New-Valor "$pol\Windows\DataCollection" 'AllowTelemetry' 0), (New-Valor "$pol\Windows\DataCollection" 'DoNotShowFeedbackNotifications' 1)) }
    @{ Id = 'historial'; Pregunta = 'datos'; Ambito = 'pc'; Titulo = 'Sin historial de actividad'; Valores = @(foreach ($n in 'EnableActivityFeed', 'PublishUserActivities', 'UploadUserActivities') { New-Valor "$pol\Windows\System" $n 0 }) }
    @{ Id = 'publicidad'; Pregunta = 'datos'; Ambito = 'usuario'; Titulo = 'Sin publicidad personalizada'; Valores = @((New-Valor "$cv\AdvertisingInfo" 'Enabled' 0), (New-Valor "$cv\Privacy" 'TailoredExperiencesWithDiagnosticDataEnabled' 0)) }
    @{ Id = 'ia'; Pregunta = 'datos'; Ambito = 'pc'; Titulo = 'Copilot y análisis con IA apagados'; Valores = @((New-Valor 'HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot' 'TurnOffWindowsCopilot' 1), (New-Valor "$pol\Windows\WindowsAI" 'DisableAIDataAnalysis' 1)) }
    @{ Id = 'ubicacion'; Pregunta = 'ubicacion'; Ambito = 'pc'; Titulo = 'Ubicación desactivada'; Valores = @((New-Valor "$pol\Windows\LocationAndSensors" 'DisableLocation' 1)) }
    @{ Id = 'usb'; Pregunta = 'usb'; Ambito = 'pc'; Titulo = $(if ($portatil) { 'USB sin suspensión con el cargador puesto' } else { 'USB sin suspensión' }); Especial = 'usb' }
    @{ Id = 'plan'; Pregunta = 'juego'; Ambito = 'pc'; Titulo = 'Plan de alto rendimiento'; Especial = 'plan' }
    @{ Id = 'modojuego'; Pregunta = 'juego'; Ambito = 'usuario'; Titulo = 'Modo Juego activado'
       Valores = @((New-Valor 'HKCU:\Software\Microsoft\GameBar' 'AllowAutoGameMode' 1 'DWord' 1), (New-Valor 'HKCU:\Software\Microsoft\GameBar' 'AutoGameModeEnabled' 1 'DWord' 1)) }
    @{ Id = 'gpu'; Pregunta = 'juego'; Ambito = 'pc'; Titulo = 'Programación de GPU por hardware activada'; Valores = @((New-Valor 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' 'HwSchMode' 2)) }
    @{ Id = 'grabacion'; Pregunta = 'juego'; Ambito = 'pc'; Titulo = 'Sin grabación en segundo plano'
       Valores = @((New-Valor 'HKCU:\System\GameConfigStore' 'GameDVR_Enabled' 0), (New-Valor "$cv\GameDVR" 'AppCaptureEnabled' 0), (New-Valor "$pol\Windows\GameDVR" 'AllowGameDVR' 0)) }
)
$x3d = Test-CpuX3D
if ($x3d) { $Cambios = @($Cambios | Where-Object { $_.Id -notin 'plan', 'grabacion' }) }

# hecho · pendiente · nodisponible
function Get-Estado($c) {
    if ($c.Especial -eq 'plan') {
        $activo = Get-PlanActivo
        if ($activo -in $planAlto, $planMaximo) { return 'hecho' }
        if (((& powercfg.exe /list) | Out-String) -notmatch $planAlto) { return 'nodisponible' }   # portátiles con «espera moderna» no traen ese plan
        return 'pendiente'
    }
    if ($c.Especial -eq 'usb') {
        $v = Get-ValorPlan (Get-PlanActivo) $usbSub $usbAj
        if ($null -eq $v) { return 'nodisponible' } elseif ($v -eq 0) { return 'hecho' } else { return 'pendiente' }
    }
    foreach ($v in $c.Valores) {
        $item = Get-ItemProperty -LiteralPath $v.Ruta -Name $v.Nombre -ErrorAction SilentlyContinue
        $actual = if ($null -ne $item) { $item.($v.Nombre) } else { $v.Def }
        if ($null -eq $actual -or "$actual" -ne "$($v.Valor)") { return 'pendiente' }
    }
    'hecho'
}
function Get-Programas {
    Invoke-Motor @{ Accion = 'InicioListar' } | Where-Object { $_.evento -eq 'inicio' -and $_.activo -and $_.tipo -in 'registro', 'tienda' } |
        ForEach-Object { $_.nombre = $_.nombre -replace '\.(lnk|url)$', ''; $_ }   # los de la carpeta Inicio son accesos directos: sin la extensión
}

if ($Accion -eq 'Leer') {
    try {
        $planes = @{ $planEquilibrado = 'Equilibrado'; $planAlto = 'de alto rendimiento'; $planMaximo = 'de máximo rendimiento'; 'a1841308-3541-4fab-bc81-f71556f20b4a' = 'de economizador' }
        $activo = Get-PlanActivo
        $temp = [int64](@(Invoke-Motor @{ Accion = 'Analizar'; Ids = $catsTemporales } | Where-Object { $_.evento -eq 'fin' })[0].bytes)
        Send-Guiada @{ ok = $true; admin = [bool](Test-EsAdmin); portatil = $portatil; x3d = $x3d; otraCuenta = (Get-OtraCuenta)
            plan = $(if ($activo -and $planes[$activo]) { $planes[$activo] } else { 'propio de este equipo' })
            cambios = @($Cambios | ForEach-Object { @{ id = $_.Id; pregunta = $_.Pregunta; titulo = $_.Titulo; ambito = $_.Ambito; estado = (Get-Estado $_) } })
            programas = @(Get-Programas | ForEach-Object { @{ id = "$($_.tipo)|$($_.id)"; nombre = $_.nombre; orden = $_.orden } })
            temporales = $temp }
        Exit-Kit 'Ok'
    } catch { Send-Guiada @{ ok = $false; mensaje = $_.Exception.Message }; Exit-Kit 'Error' $_.Exception.Message }
}

# ---------- Aplicar ----------
try { $p = $Pedido | ConvertFrom-Json -ErrorAction Stop } catch { $p = $null }
if (-not $p) { Exit-Kit 'Error' 'No se ha recibido la lista de cambios.' }
$ids = @($p.cambios | Where-Object { $_ }); $progIds = @($p.programas | Where-Object { $_ }); $borrar = $p.temporales -eq $true
$desconocidos = @($ids | Where-Object { @($Cambios.Id) -cnotcontains $_ })
if ($desconocidos.Count) { Exit-Kit 'Error' "Hay cambios que no existen ($($desconocidos -join ', ')). No se ha tocado nada." }
if (-not ($ids.Count -or $progIds.Count -or $borrar)) { Exit-Kit 'Cancelado' 'No hay nada que cambiar.' }
$orden = @($Cambios | Where-Object { $ids -ccontains $_.Id -and $_.Especial -eq 'plan' }) + @($Cambios | Where-Object { $ids -ccontains $_.Id -and $_.Especial -ne 'plan' })   # el plan primero: el ajuste de USB va sobre el plan que quede activo
$programas = @(); if ($progIds.Count) { $programas = @(Get-Programas | Where-Object { $progIds -ccontains "$($_.tipo)|$($_.id)" }) }

if ($SoloAnalizar) {
    foreach ($c in $orden) { Write-Output "  $($E.Info) $($c.Titulo): $(Get-Estado $c)" }
    foreach ($x in $programas) { Write-Output "  $($E.Info) $($x.nombre) dejaría de arrancar con Windows" }
    if ($borrar) { Write-Output "  $($E.Info) Se borrarían los archivos temporales" }
    Exit-Kit 'Ok' 'Solo análisis: no se ha cambiado nada.'
}
Assert-Admin 'aplicar la puesta a punto'
$otra = Get-OtraCuenta
if ($otra.otra) { Exit-Kit 'Error' "La app está abierta con otra cuenta ($($otra.proceso)) y el escritorio es de $($otra.sesion): se cambiaría el perfil equivocado. Ábrela con tu propia cuenta de administrador." }

$dir = Start-OperacionSegura 'Puesta a punto guiada' -SinPuntoRestauracion
if (-not (Test-Path -LiteralPath $dir)) { Exit-Kit 'Error' 'No se puede guardar el registro para deshacer: no se ha cambiado nada.' }
Send-Guiada @{ t = 'inicio'; sesion = $Global:NitOp.Id }
$hechos = New-Object Collections.Generic.List[string]; $fallos = New-Object Collections.Generic.List[object]
$total = $orden.Count + $programas.Count + [int]$borrar + [int]($p.punto -eq $true); $n = 0
$punto = 'no'
if ($p.punto -eq $true) {
    Write-Progreso (++$n) $total 'Creando el punto de restauración (puede tardar un par de minutos)'
    $punto = if (New-PuntoRestauracionSeguro 'Nitrit0 - antes de Puesta a punto guiada') { 'creado' } else { 'fallo' }
}
# Un fallo no corta el resto: se apunta y se cuenta al final
function Invoke-Paso([string]$Titulo, [scriptblock]$Hacer) {
    Write-Progreso (++$script:n) $total $Titulo
    try { & $Hacer; $hechos.Add($Titulo); Write-Host "  $($E.OK) $Titulo" }
    catch { $fallos.Add(@{ titulo = $Titulo; motivo = $_.Exception.Message }); Write-Host "  $($E.Error) ${Titulo}: $($_.Exception.Message)"; Write-Log "Puesta guiada, ${Titulo}: $($_.Exception.Message)" 'ERROR' }
}
foreach ($c in $orden) {
    Invoke-Paso $c.Titulo {
        if ($c.Especial -eq 'plan') { Set-PlanSeguro $planAlto }
        elseif ($c.Especial -eq 'usb') { Set-ValorPlanSeguro $usbSub $usbAj 0 }
        else { foreach ($v in $c.Valores) { Set-ValorSeguro $v.Ruta $v.Nombre $v.Valor $v.Tipo } }
    }
}
if ($progIds.Count -gt $programas.Count) { $fallos.Add(@{ titulo = 'Programas de inicio'; motivo = "$($progIds.Count - $programas.Count) ya no figuraban en el arranque" }) }
foreach ($x in $programas) {
    Invoke-Paso "$($x.nombre) deja de arrancar con Windows" {
        $partes = ([string]$x.id) -split '\|', 2
        if ($x.tipo -eq 'tienda') { Set-ValorSeguro "$tiendaInicio\$($partes[0])\$($partes[1])" 'State' 1 'DWord' }
        else { Set-ValorSeguro $partes[0] $partes[1] ([byte[]](3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)) 'Binary' }   # el mismo interruptor que el Administrador de tareas
    }
}
$reversibles = $Global:NitOp.Cambios.Count
if ($borrar) {
    Invoke-Paso 'Archivos temporales borrados' {
        Save-Informativo 'Se borraron archivos temporales de Windows' 'No se puede deshacer: Windows y los programas los vuelven a crear.'
        $r = @(Invoke-Motor @{ Accion = 'Limpiar'; Ids = $catsTemporales })
        $fin = @($r | Where-Object { $_.evento -eq 'fin' })[0]
        if (-not $fin -or $fin.errores) { throw "no se pudo limpiar todo: $(@($r | Where-Object { $_.evento -eq 'error' } | ForEach-Object { $_.mensaje }) -join '; ')" }
        Write-Host "  $($E.Info) Espacio liberado: $([math]::Round($fin.bytes / 1MB)) MB"
    }
}
Send-Guiada @{ t = 'fin'; sesion = $Global:NitOp.Id; reversibles = $reversibles; punto = $punto; hechos = @($hechos.ToArray()); fallos = @($fallos.ToArray()) }
Write-Log "Puesta a punto guiada: $($hechos.Count) hechos, $($fallos.Count) con error"
if ($fallos.Count) { Exit-Kit 'Error' "$($hechos.Count) cambio(s) aplicados y $($fallos.Count) con error." }
Exit-Kit 'Ok' "$($hechos.Count) cambio(s) aplicados."
