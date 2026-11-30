# Procesadores Ryzen X3D: la detección y el modo Juego del optimizador, sin tocar el equipo (las funciones se sacan del
# script y todo lo que cambiaría algo es de mentira). La puesta a punto guiada se prueba en guiada.ps1.
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$script:fallos = 0
function Assert([bool]$ok, [string]$que) { if ($ok) { Write-Output "ok  $que" } else { $script:fallos++; Write-Output "MAL $que" } }
function Get-Funcion([string]$ruta, [string]$nombre) {
    $ast = [Management.Automation.Language.Parser]::ParseFile($ruta, [ref]$null, [ref]$null)
    $f = $ast.Find({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $nombre }, $true)
    if (-not $f) { throw "No existe la función $nombre en $ruta" }
    [scriptblock]::Create($f.Extent.Text)
}

. (Get-Funcion "$repo\Scripts\Comun.ps1" 'Test-CpuX3D')
foreach ($n in 'AMD Ryzen 7 7800X3D 8-Core Processor', 'AMD Ryzen 9 9950X3D 16-Core Processor', 'AMD Ryzen 9 7945HX3D with Radeon Graphics') { Assert (Test-CpuX3D $n) "es X3D: $n" }
foreach ($n in 'AMD Ryzen 7 7700X 8-Core Processor', 'Intel(R) Core(TM) i7-14700K', '') { Assert (-not (Test-CpuX3D $n)) "no es X3D: '$n'" }

. (Get-Funcion "$repo\Scripts\Mantenimiento\Optimizador_Personal.ps1" 'Invoke-ModoJuego')
$E = @{ OK = 'ok'; Aviso = '!'; Cohete = '>' }
function Test-EsPortatil { $false }
function powercfg.exe { 'e9a42b02-d5df-448d-aa00-03f14749eb61' }
function Set-PlanEnergia([string]$Guid, [string]$Nombre) { $script:planes += $Guid; $script:PlanOk = $true }
function Set-ValorRegistro($Ruta, $Nombre, $Valor, $Tipo, [switch]$Opcional) { $script:valores += $Nombre; $true }
foreach ($x3d in $false, $true) {
    $script:planes = @(); $script:valores = @(); $script:Aplicados = 0; $script:Rechazados = 0
    function Test-CpuX3D { $x3d }
    $null = Invoke-ModoJuego
    $grabacion = @($script:valores | Where-Object { $_ -in 'GameDVR_Enabled', 'AppCaptureEnabled', 'AllowGameDVR' })
    Assert ($script:valores -contains 'AutoGameModeEnabled') "X3D=${x3d}: activa el Modo Juego"
    if ($x3d) {
        Assert (($script:planes -join ',') -eq '381b4222-f694-41f0-9685-ff5bb260df2e') "X3D: solo el plan Equilibrado ($($script:planes -join ','))"
        Assert ($grabacion.Count -eq 0) 'X3D: no toca la grabación de juegos'
    }
    else {
        Assert (($script:planes -join ',') -eq 'e9a42b02-d5df-448d-aa00-03f14749eb61') "sin X3D: máximo rendimiento ($($script:planes -join ','))"
        Assert ($grabacion.Count -eq 3) 'sin X3D: quita la grabación de juegos'
    }
}
if ($script:fallos) { Write-Output "$($script:fallos) comprobación(es) mal"; exit 1 }
Write-Output 'Todo bien'
exit 0
