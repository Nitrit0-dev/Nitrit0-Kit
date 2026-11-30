# La descarga directa del instalador básico (la que se usa sin winget, por ejemplo en LTSC), sin red y sin instalar
# nada: las funciones y el catálogo se sacan del script y la red, la descarga y el instalador son de mentira.
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$ruta = "$repo\Scripts\Mantenimiento\Instalador_Basico.ps1"
$script:fallos = 0
function Assert([bool]$ok, [string]$que) { if ($ok) { Write-Output "ok  $que" } else { $script:fallos++; Write-Output "MAL $que" } }
$ast = [Management.Automation.Language.Parser]::ParseFile($ruta, [ref]$null, [ref]$null)
foreach ($n in 'Install-Directo', 'Get-InstaladorWinget') {
    $f = $ast.Find({ param($x) $x -is [Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -eq $n }, $true)
    if (-not $f) { Write-Output "MAL no existe la función $n"; exit 1 }
    . ([scriptblock]::Create($f.Extent.Text))
}
$catalogo = $ast.Find({ param($x) $x -is [Management.Automation.Language.AssignmentStatementAst] -and $x.Left.Extent.Text -eq '$CatalogoApps' }, $true)
function Test-ModoPublico { $true }
$PF = 'C:\PF'; $PF86 = 'C:\PF86'
. ([scriptblock]::Create($catalogo.Extent.Text))
$sin = @($CatalogoApps | Where-Object { -not ($_.Url -or $_.UrlIndice -or $_.Manifiesto) } | ForEach-Object { $_.Id })
Assert ($sin.Count -eq 0) "todos los programas se pueden instalar sin winget ($($sin -join ', '))"

$cache = Join-Path $env:TEMP "Nitrit0_Instalador_$PID"
New-Item -ItemType Directory -Force "$cache\Descargas" | Out-Null
$E = @{}; $Global:NitKit = @{ Cache = $cache }; $CodigosOk = @(0, 3010, 1641); $TiempoDirecto = 10; $Simular = $false
function Write-Log { }
function Write-Host { }
function Test-AppInstalada { $false }
function Get-Descarga($u, $d) { $script:bajado = $u; [IO.File]::WriteAllText($d, 'instalador'); $true }
function Invoke-Proceso($Exe, $Argumentos) { $script:ejecutado = "$Exe $Argumentos"; [pscustomobject]@{ Codigo = $script:codigo } }
function Get-AuthenticodeSignature { [pscustomobject]@{ Status = 'Valid'; SignerCertificate = [pscustomobject]@{ Subject = $script:firmante } } }
$md = [Security.Cryptography.SHA256]::Create()
$huella = -join ($md.ComputeHash([Text.Encoding]::UTF8.GetBytes('instalador')) | ForEach-Object { $_.ToString('X2') })
function Invoke-RestMethod {
    if ($script:sinRed) { throw 'sin red' }
    , @('8.9.9.1', '8.10', '8.9', '9.0-vieja', 'Preview' | Where-Object { $_ -ne '9.0-vieja' } | ForEach-Object { [pscustomobject]@{ name = $_; type = 'dir' } })
}
function Invoke-WebRequest($Uri) {
    $script:pedido = $Uri
    [pscustomobject]@{ Content = @"
PackageIdentifier: Prueba.App
Installers:
- Architecture: arm64
  InstallerUrl: https://ejemplo.test/app.arm64.exe
  InstallerSha256: AAAA
- Platform:
  - Windows.Universal
  Architecture: x64
  InstallerUrl: https://ejemplo.test/app.x64.msixbundle
  InstallerSha256: BBBB
- Architecture: x86
  InstallerUrl: https://ejemplo.test/app.x86.exe
  InstallerSha256: CCCC
- Architecture: x64
  InstallerType: wix
  InstallerUrl: https://ejemplo.test/app.x64.msi
  InstallerSha256: $('D' * 64)
- Architecture: x64
  InstallerUrl: https://ejemplo.test/app.x64.exe
  InstallerSha256: $($script:huellaManifiesto)
ManifestType: installer
"@ }
}
function Reset { $script:bajado = $null; $script:ejecutado = $null; $script:codigo = 0; $script:sinRed = $false; $script:huellaManifiesto = $huella; $script:firmante = 'CN=Editor Bueno'; $script:Resumen = @{ Reinicio = 0 } }
$directa = @{ Id = 'Directa.App'; Nombre = 'Directa'; Url = 'https://ejemplo.test/d.exe'; Dominio = 'ejemplo.test'; Firmante = 'Editor Bueno'; Tipo = 'EXE'; Args = '/S' }
$manif = @{ Id = 'Prueba.App'; Nombre = 'Prueba'; Manifiesto = 'p/Prueba/App'; Dominio = 'ejemplo.test'; Tipo = 'EXE'; Args = '/S' }
try {
    Reset; Assert ((Install-Directo $directa) -eq $true) 'una instalación directa que termina bien se da por buena'
    Reset; $script:codigo = 3010; Assert ((Install-Directo $directa) -eq $true -and $Resumen.Reinicio -eq 1) 'con 3010 cuenta que falta reiniciar'
    Reset; $script:codigo = 1; Assert ((Install-Directo $directa) -eq $false) 'si el instalador falla, falla'
    Reset; $script:firmante = 'CN=Otro'; Assert ((Install-Directo $directa) -eq $false -and -not $ejecutado) 'firmado por otro: no se ejecuta'

    Reset; $m = Get-InstaladorWinget $manif
    Assert ($m.Url -eq 'https://ejemplo.test/app.x64.exe' -and $m.Sha256 -eq $huella) "manifiesto: el .exe de 64 bits ($($m.Url))"
    Assert ($pedido -like '*/manifests/p/Prueba/App/8.10/Prueba.App.installer.yaml') "manifiesto: la versión más alta por números ($pedido)"
    Reset; $null = Get-InstaladorWinget ($manif + @{ Version = '^8\.9' }); Assert ($pedido -like '*/8.9.9.1/*') "manifiesto: se puede fijar la rama ($pedido)"
    Reset; $msi = $manif.Clone(); $msi.Tipo = 'MSI'; Assert ((Get-InstaladorWinget $msi).Url -like '*.x64.msi') 'manifiesto: el .msi si se pide MSI'
    Reset; Assert ((Install-Directo $manif) -eq $true -and $bajado -like '*app.x64.exe' -and $ejecutado) 'sin winget se instala con la huella del manifiesto'
    Reset; $script:huellaManifiesto = '0' * 64; Assert ((Install-Directo $manif) -eq $false -and -not $ejecutado) 'huella distinta: no se ejecuta'
    Reset; $otro = $manif.Clone(); $otro.Dominio = 'oficial.test'; Assert ((Install-Directo $otro) -eq $false -and -not $bajado) 'otro dominio: no se descarga'
    Reset; $script:sinRed = $true; Assert ((Install-Directo $manif) -eq $false -and -not $bajado) 'si no se puede leer el manifiesto no se descarga nada'
} finally { Remove-Item -LiteralPath $cache -Recurse -Force -ErrorAction SilentlyContinue }
if ($script:fallos) { Write-Output "$($script:fallos) comprobación(es) mal"; exit 1 }
Write-Output 'Todo bien'
exit 0
