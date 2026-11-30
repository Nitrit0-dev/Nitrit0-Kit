# Prueba de la puesta a punto guiada SIN tocar el equipo: se copia el motor a un kit temporal en el que todas las rutas del registro
# se llevan a HKCU:\Software\Nitrit0_Prueba, powercfg es de mentira y el limpiador no borra nada. Aplica todo, deshace y compara.
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$kit = Join-Path $env:TEMP "Nitrit0_Prueba_$PID"
$raizReg = 'HKCU:\Software\Nitrit0_Prueba'
$ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$bom = New-Object Text.UTF8Encoding($true)
$script:fallos = 0
function Assert([bool]$ok, [string]$que) { if ($ok) { Write-Output "ok  $que" } else { $script:fallos++; Write-Output "MAL $que" } }

try {
    if (Test-Path $raizReg) { Remove-Item $raizReg -Recurse -Force }
    New-Item -ItemType Directory -Force "$kit\Scripts\Mantenimiento", "$kit\Datos" | Out-Null
    foreach ($r in 'Comun.ps1', 'Puesta_Guiada_Para_App.ps1', 'Mantenimiento\Deshacer_Cambios.ps1') {
        $t = [IO.File]::ReadAllText("$repo\Scripts\$r", [Text.Encoding]::UTF8)
        $t = $t.Replace('HKCU:\', 'HKCU_AQUI').Replace('HKLM:\', "$raizReg\HKLM\").Replace('HKCU_AQUI', "$raizReg\HKCU\")
        if ($r -eq 'Comun.ps1') {
            $t += @'

function Test-EsAdmin { $true }
function New-PuntoRestauracionSeguro { $true }
function Get-OtraCuenta { @{ otra = $false } }
function Test-CpuX3D { $env:NIT_PRUEBA_X3D -eq '1' }
function powercfg.exe {
    $f = Join-Path $Global:NitKit.Raiz 'plan.json'; $s = Get-Content -LiteralPath $f -Raw | ConvertFrom-Json; $global:LASTEXITCODE = 0
    switch ($args[0]) {
        '/getactivescheme' { "Plan: $($s.activo)" }
        '/list' { "381b4222-f694-41f0-9685-ff5bb260df2e`n8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c" }
        '/query' { "0x$('{0:x8}' -f [int]$s.usbCA)`n0x00000001" }
        '/setactive' { $s.activo = [string]$args[1] }
        '/setacvalueindex' { $s.usbCA = [int]$args[4] }
    }
    $s | ConvertTo-Json -Compress | Set-Content -LiteralPath $f
}
'@
        }
        [IO.File]::WriteAllText("$kit\Scripts\$r", $t, $bom)
    }
    # Limpiador de mentira: un programa de inicio del registro, una app de la Tienda y 123 MB de «temporales»
    $motor = @'
param([string]$Accion, [string[]]$Ids = @())
function Emit($o) { [Console]::Out.WriteLine(($o | ConvertTo-Json -Compress)) }
$ap = 'REGAQUI\HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'
if ($Accion -eq 'InicioListar') {
    Emit @{ evento = 'inicio'; tipo = 'registro'; id = "$ap|Programa de prueba"; nombre = 'Programa de prueba'; orden = 'C:\x\spotify.exe'; activo = $true }
    Emit @{ evento = 'inicio'; tipo = 'tienda'; id = 'App_1|Tarea'; nombre = 'App'; orden = 'tienda:App_1'; activo = $true }
    Emit @{ evento = 'inicio'; tipo = 'tarea'; id = '\x|y'; nombre = 'Tarea'; orden = 'x'; activo = $true }
    Emit @{ evento = 'fin' }
}
if ($Accion -eq 'Analizar') { Emit @{ evento = 'fin'; bytes = 128974848 } }
if ($Accion -eq 'Limpiar') { [IO.File]::WriteAllText((Join-Path $env:NIT_RAIZ 'limpiado.txt'), ($Ids -join ',')); Emit @{ evento = 'fin'; bytes = 128974848; errores = 0 } }
exit 0
'@
    [IO.File]::WriteAllText("$kit\Scripts\Limpieza_Motor.ps1", $motor.Replace('REGAQUI', $raizReg), $bom)
    '{"activo":"381b4222-f694-41f0-9685-ff5bb260df2e","usbCA":1}' | Set-Content "$kit\plan.json"
    # Nombres a mano: %TEMP% puede venir en formato corto (ORDENA~1) y recortar rutas largas daría nombres rotos
    $manif = @(foreach ($r in 'Comun.ps1', 'Puesta_Guiada_Para_App.ps1', 'Limpieza_Motor.ps1', 'Mantenimiento\Deshacer_Cambios.ps1') { @{ R = "Scripts\$r"; H = (Get-FileHash "$kit\Scripts\$r").Hash } })
    ConvertTo-Json -InputObject $manif | Set-Content "$kit\Datos\Integridad.json" -Encoding UTF8

    # Valores de partida: uno que ya existe (se tiene que recuperar) y el resto ausentes (se tienen que quitar)
    $ani = "$raizReg\HKCU\Control Panel\Desktop\WindowMetrics"
    New-Item $ani -Force | Out-Null; Set-ItemProperty $ani MinAnimate '1' -Type String
    function Get-Foto { (@(Get-ChildItem $raizReg -Recurse -ErrorAction SilentlyContinue | ForEach-Object { $k = $_; foreach ($v in $k.GetValueNames()) { "$($k.Name)|$v=$(@($k.GetValue($v)) -join ',')" } }) | Sort-Object) -join "`n" }
    $antes = Get-Foto
    function Invoke-Guiada([string[]]$mas) {
        $env:NIT_RAIZ = $kit
        $s = @(& $ps -NoProfile -ExecutionPolicy Bypass -File "$kit\Scripts\Puesta_Guiada_Para_App.ps1" @mas)
        @{ Codigo = $LASTEXITCODE; Texto = $s -join "`n"; Datos = @($s | Where-Object { $_ -like '##PG##*' } | ForEach-Object { $_.Substring(6) | ConvertFrom-Json }) }
    }
    function Invoke-Pedido($pedido, [string[]]$mas = @()) {
        $env:NIT_GUIADA = $pedido | ConvertTo-Json -Compress; try { Invoke-Guiada $mas } finally { Remove-Item Env:NIT_GUIADA }
    }

    $l = Invoke-Guiada @('-Accion', 'Leer'); $d = $l.Datos[0]
    Assert ($l.Codigo -eq 0 -and $d.ok) "Leer responde ($($l.Codigo)) $($d.mensaje)"
    Assert (@($d.cambios).Count -eq 16) 'Leer trae los 16 cambios'
    Assert (@($d.cambios | Where-Object { $_.estado -eq 'hecho' }).id -join ',' -eq 'modojuego') 'solo el Modo Juego viene hecho de fábrica'
    Assert (@($d.programas).Count -eq 2) 'las tareas programadas no se ofrecen'
    Assert ($d.temporales -eq 128974848) 'tamaño de los temporales'

    $todo = @{ cambios = @($d.cambios.id); programas = @($d.programas.id); temporales = $true; punto = $true }
    $r = Invoke-Pedido @{ cambios = @('animaciones', 'inventado'); programas = @(); temporales = $true; punto = $false }
    Assert ($r.Codigo -eq 1 -and (Get-Foto) -eq $antes -and -not (Test-Path "$kit\limpiado.txt")) 'un id desconocido no cambia nada'
    $r = Invoke-Pedido $todo @('-SoloAnalizar', '-Accion', 'Aplicar')
    Assert ($r.Codigo -eq 0 -and (Get-Foto) -eq $antes -and -not (Test-Path "$kit\limpiado.txt")) '-SoloAnalizar no cambia nada'
    $r = Invoke-Pedido @{ cambios = @(); programas = @(); temporales = $false; punto = $true }
    Assert ($r.Codigo -eq 2) 'pedido vacío: cancelado'

    $env:NIT_PRUEBA_X3D = '1'
    try {
        $x = (Invoke-Guiada @('-Accion', 'Leer')).Datos[0]
        Assert ($x.x3d -and @($x.cambios).Count -eq 14 -and -not @($x.cambios | Where-Object { $_.id -in 'plan', 'grabacion' }).Count) 'X3D: no se ofrecen el plan de energía ni quitar la grabación'
        $r = Invoke-Pedido @{ cambios = @('plan'); programas = @(); temporales = $false; punto = $false }
        Assert ($r.Codigo -eq 1 -and (Get-Foto) -eq $antes) 'X3D: pedir el plan no cambia nada'
    } finally { Remove-Item Env:NIT_PRUEBA_X3D }

    $r = Invoke-Pedido $todo
    $fin =$r.Datos | Where-Object { $_.t -eq 'fin' }
    Assert ($r.Codigo -eq 0 -and @($fin.fallos).Count -eq 0) "aplicar todo sin fallos`n$(if ($r.Codigo) { $r.Texto })"
    Assert (@($fin.hechos).Count -eq 19 -and $fin.punto -eq 'creado') "16 cambios, 2 programas y temporales ($(@($fin.hechos).Count))"
    Assert ((Get-Content "$kit\limpiado.txt") -eq 'temp-usuario,temp-windows,windows-update,informes-error,miniaturas') 'limpia solo las categorías previstas'
    $plan = Get-Content "$kit\plan.json" -Raw | ConvertFrom-Json
    Assert ($plan.activo -like '8c5e7fda*' -and $plan.usbCA -eq 0) 'plan de alto rendimiento y USB sin suspensión'
    $l2 = (Invoke-Guiada @('-Accion', 'Leer')).Datos[0]
    Assert (@($l2.cambios | Where-Object { $_.estado -ne 'hecho' }).Count -eq 0) 'después todo figura como hecho'

    $env:NIT_RAIZ = $kit
    $u = @(& $ps -NoProfile -ExecutionPolicy Bypass -File "$kit\Scripts\Mantenimiento\Deshacer_Cambios.ps1" -Id $fin.sesion)
    Assert ($LASTEXITCODE -eq 0) "deshacer termina bien`n$(if ($LASTEXITCODE) { $u -join "`n" })"
    Assert ((Get-Foto) -eq $antes) 'el registro queda como estaba'
    $plan = Get-Content "$kit\plan.json" -Raw | ConvertFrom-Json
    Assert ($plan.activo -like '381b4222*' -and $plan.usbCA -eq 1) 'el plan de energía queda como estaba'
} finally {
    if (Test-Path $raizReg) { Remove-Item $raizReg -Recurse -Force }
    if (Test-Path $kit) { Remove-Item $kit -Recurse -Force }
}
if ($script:fallos) { Write-Output "$($script:fallos) comprobación(es) mal"; exit 1 }
Write-Output 'Todo bien'
exit 0
