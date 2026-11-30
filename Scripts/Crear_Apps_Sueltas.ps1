# =====================================================================
#  Crear_Apps_Sueltas.ps1 - Sweep, Verdict y Disk como carpetas independientes para repartir (Nitrit0)
#    Nitrit0_Sweep    = limpieza, programas, registro e inicio de Windows
#    Nitrit0_Verdict  = revisar archivos (Defender, VirusTotal, firma y ClamAV)
#    Nitrit0_Disk     = clonar un disco con Windows a otro, grabar pendrives y organizar particiones
#  Cada una lleva solo su app compilada (cd App; npm run limpieza / antivirus / clonador), los scripts que usa y Datos limpio, con el botón de apoyo.
#  ClamAV se toma de <Destino>\_Extras_Personales\Apps\Antivirus\ClamAV (o -ClamAV <carpeta>); sin él, Verdict sale solo con Defender y se avisa.
#  Uso:  powershell.exe -NoProfile -ExecutionPolicy Bypass -File Scripts\Crear_Apps_Sueltas.ps1 [-Destino <carpeta>]
#  Salida: 0 bien · 1 error
# =====================================================================
[CmdletBinding()]
param([string]$Destino, [string]$ClamAV)
$ErrorActionPreference = 'Stop'
$raiz = Split-Path -Parent $PSScriptRoot
if (-not $Destino) { $Destino = Join-Path (Split-Path -Parent $raiz) 'Nitrit0_Packs' }
if (-not $ClamAV) { $ClamAV = Join-Path $Destino '_Extras_Personales\Apps\Antivirus\ClamAV' }
New-Item -ItemType Directory -Force $Destino | Out-Null
$conBom = New-Object Text.UTF8Encoding($true)
function Save-Texto([string]$Ruta, [string]$Texto) { [IO.File]::WriteAllText($Ruta, ($Texto -replace "`r?`n", "`r`n"), $conBom) }

$comun = @'

Qué no hace
  - No se instala: copia esta carpeta donde quieras y bórrala cuando no la quieras.
  - No envía telemetría ni datos de tu equipo.

Windows puede avisar de «editor desconocido» porque el programa no está firmado. Antes de abrirlo, comprueba de quién lo has recibido.
Se entrega tal cual, sin garantía y bajo licencia MIT (LICENSE.txt). Úsalo en equipos tuyos o con permiso de su dueño.
'@

$apps = @(
    @{ Carpeta = 'Nitrit0_Sweep'; Interno = 'limpieza'; Motor = 'Nitrit0 Limpieza.exe'; Titulo = 'Nitrit0 Sweep'; SinAdmin = $false; Clam = $false
        Scripts = 'Comun.ps1', 'Limpieza_Motor.ps1', 'Mantenimiento\Desinstalar_Total.ps1', 'Mantenimiento\Limpiar_Registro_Huerfano.ps1'
        Leeme = @'
NITRIT0 SWEEP
=============
Libera espacio y ordena Windows: archivos temporales, desinstalador de programas con sus restos, registro y programas que arrancan con Windows.

Cómo se usa
  Abre "Nitrit0_Sweep.exe" (pide permisos de administrador). Primero analiza y enseña cuánto ocupa cada cosa; solo borra lo que marques y confirmes.
  Haz copia de lo importante antes de limpiar el registro o desinstalar programas.
'@ }
    @{ Carpeta = 'Nitrit0_Verdict'; Interno = 'antivirus'; Motor = 'Nitrit0 Antivirus.exe'; Titulo = 'Nitrit0 Verdict'; SinAdmin = $true; Clam = $true
        Scripts = @()
        Leeme = @'
NITRIT0 VERDICT
===============
Revisa un archivo o una carpeta antes de abrirlo: con Microsoft Defender, con la firma digital, con ClamAV y con VirusTotal.
No es un antivirus residente y no borra nada: solo da su veredicto.

Cómo se usa
  Abre "Nitrit0_Verdict.exe" y suelta los archivos en la ventana.
  VirusTotal necesita tu propia clave gratuita. Solo se le envía la huella (SHA-256) del archivo, nunca el archivo.
  La clave se guarda sin cifrar en Datos\Antivirus.json de esta carpeta: bórrala si vas a prestar la carpeta.
  La base de firmas de ClamAV se actualiza desde la propia app (necesita Internet).

ClamAV
  Se incluye sin modificar y con su propia licencia: mira Apps\Antivirus\ClamAV\ORIGEN.txt.
'@ }
    @{ Carpeta = 'Nitrit0_Disk'; Interno = 'clonador'; Motor = 'Nitrit0 Clonador.exe'; Titulo = 'Nitrit0 Disk'; SinAdmin = $false; Clam = $false
        Scripts = 'Comun.ps1', 'Mantenimiento\Clonar_Disco.ps1', 'Particiones_Motor.ps1', 'Grabar_Motor.ps1', 'Recursos\Nit.Grabador.dll'
        Leeme = @'
NITRIT0 DISK
============
Tres cosas en una: pasar Windows a otro disco (aunque sea más pequeño), preparar pendrives de arranque y organizar
particiones. Al abrirla te pregunta qué quieres hacer.

ATENCIÓN: al clonar, el disco de DESTINO SE BORRA ENTERO. Al grabar, los pendrives que marques SE BORRAN ENTEROS.
En Particiones, casi nada se puede deshacer.

Cómo se usa
  1. Abre "Nitrit0_Disk.exe" (pide permisos de administrador).
  2. Cambiar de disco: elige origen y destino y pulsa primero «Simular (no cambia nada)». Si el plan es el que quieres,
     pulsa «Clonar de verdad» y escribe la confirmación que pide.
  3. Preparar pendrives: elige la imagen (.iso, .img o .bin de Linux o de rescate; los instaladores de Windows todavía
     no), marca los pendrives, pulsa «Grabar» y escribe la confirmación. Al acabar, sácalos con «Quitar hardware de
     forma segura».
  4. Organizar discos: elige un trozo del mapa y una operación, mira el plan y solo entonces aplícalo.
  Comprueba dos veces los discos y ten copia de lo importante.
'@ }
)

try {
    foreach ($a in $apps) {
        $motor = Join-Path $raiz "App\bin-$($a.Interno)\win-unpacked"
        $asar = Join-Path $motor 'resources\app.asar'
        if (-not (Test-Path -LiteralPath (Join-Path $motor $a.Motor))) { throw "Falta $motor. Compila antes la app: cd App; npm run $($a.Interno)" }
        if (-not [Text.Encoding]::UTF8.GetString([IO.File]::ReadAllBytes($asar)).Contains('MostrarApoyo')) { throw "La app de $($a.Titulo) es de antes del botón de apoyo. Compila: cd App; npm run $($a.Interno)" }

        $dest = Join-Path $Destino $a.Carpeta
        if (Test-Path -LiteralPath $dest) {
            $r = (Resolve-Path -LiteralPath $dest).Path
            if ((Split-Path $r -Leaf) -ne $a.Carpeta -or -not $r.StartsWith($Destino.TrimEnd('\') + '\')) { throw "No borro $r" }
            Remove-Item -LiteralPath $r -Recurse -Force
        }
        Write-Host "== $($a.Carpeta)" -ForegroundColor Cyan
        New-Item -ItemType Directory -Force (Join-Path $dest 'App'), (Join-Path $dest 'Datos') | Out-Null
        Copy-Item -LiteralPath $motor -Destination (Join-Path $dest 'App\Motor') -Recurse
        foreach ($s in $a.Scripts) {
            $d = Join-Path $dest "Scripts\$s"; New-Item -ItemType Directory -Force (Split-Path -Parent $d) | Out-Null
            Copy-Item -LiteralPath (Join-Path $raiz "Scripts\$s") -Destination $d
        }
        if ($a.Clam) {
            if (Test-Path -LiteralPath (Join-Path $ClamAV 'clamscan.exe')) {
                $c = Join-Path $dest 'Apps\Antivirus\ClamAV'
                & robocopy.exe $ClamAV $c /E /R:1 /W:1 /NFL /NDL /NJH /NJS /NP /XF *.log *.bak *.tmp freshclam.dat | Out-Null   # freshclam.dat lleva un identificador de este equipo
                if ($LASTEXITCODE -ge 8) { throw "robocopy falló copiando ClamAV (código $LASTEXITCODE)" }
                if (-not (Test-Path -LiteralPath (Join-Path $c 'COPYING.txt'))) { throw 'ClamAV sin su COPYING.txt: no se puede repartir sin la licencia.' }
                $ver = ((Get-Item -LiteralPath (Join-Path $c 'clamscan.exe')).VersionInfo.ProductVersion -replace '^.*\((\d+\.\d+\.\d+)\).*$', '$1').Trim()
                Save-Texto (Join-Path $c 'ORIGEN.txt') @"
ClamAV $ver, de Cisco Talos. Licencia GNU GPL versión 2 (texto en COPYING.txt). Se incluye sin modificar.
Código fuente de esta versión: https://github.com/Cisco-Talos/clamav/tree/clamav-$ver
Descargas oficiales: https://www.clamav.net/downloads
Las bibliotecas que lo acompañan tienen sus propias licencias, indicadas por sus autores.
"@
            } else { Write-Host "  AVISO: no encuentro ClamAV en $ClamAV; Verdict sale solo con Defender." -ForegroundColor Yellow }
        }
        $exe = "$($a.Carpeta).exe"
        & (Join-Path $PSScriptRoot 'Crear_Lanzador.ps1') -Salida (Join-Path $dest $exe) -Destino "App\Motor\$($a.Motor)" -Titulo $a.Titulo -SinAdmin:$a.SinAdmin -Icono "icono-$($a.Interno).ico" | Out-Null
        if (-not (Test-Path -LiteralPath (Join-Path $dest $exe))) { throw "No se pudo crear el lanzador $exe" }
        Save-Texto (Join-Path $dest 'LEEME.txt') ($a.Leeme + "`n" + $comun)
        Copy-Item -LiteralPath (Join-Path $raiz 'docs\publicacion\LICENSE') -Destination (Join-Path $dest 'LICENSE.txt')

        # Datos limpio: identificador nuevo, apoyo a la vista y sin nada del equipo donde se construye
        $datos = Join-Path $dest 'Datos'
        [IO.File]::WriteAllText((Join-Path $datos 'kit.id'), [guid]::NewGuid().ToString(), (New-Object Text.UTF8Encoding($false)))
        Save-Texto (Join-Path $datos 'Ajustes.json') ([ordered]@{ Tema = 'oscuro'; MostrarApoyo = $true; OcultarPeligro = $true } | ConvertTo-Json)
        $conHuella = @(Join-Path $dest $exe; Join-Path $dest "App\Motor\$($a.Motor)"; Join-Path $dest 'App\Motor\resources\app.asar')
        foreach ($sub in 'Scripts', 'Apps') {
            $p = Join-Path $dest $sub
            if (Test-Path -LiteralPath $p) { $conHuella += @(Get-ChildItem -LiteralPath $p -Recurse -File | Where-Object { $sub -eq 'Scripts' -or $_.Extension -in '.exe', '.dll', '.bat', '.conf' } | ForEach-Object FullName) }
        }
        $lista = @(foreach ($f in $conHuella) { [ordered]@{ R = $f.Substring($dest.Length + 1); L = (Get-Item -LiteralPath $f).Length; H = (Get-FileHash -LiteralPath $f -Algorithm SHA256).Hash } })
        [IO.File]::WriteAllText((Join-Path $datos 'Integridad.json'), (ConvertTo-Json -InputObject $lista -Compress), $conBom)

        # Lista blanca: si aparece algo que no toca, el empaquetado falla
        $sobra = @(Get-ChildItem -LiteralPath $datos -Force | Where-Object { $_.Name -notin 'Ajustes.json', 'Integridad.json', 'kit.id' })
        if ($sobra) { throw "$($a.Carpeta): sobra en Datos $($sobra.Name -join ', ')" }
        if ($a.Interno -ne 'clonador' -and (Get-ChildItem -LiteralPath $dest -Recurse -Force -Filter 'Clonar_Disco.ps1')) { throw "$($a.Carpeta) lleva Clonar_Disco.ps1" }
        if ($a.Interno -eq 'clonador' -and -not (Test-Path -LiteralPath (Join-Path $dest 'Scripts\Particiones_Motor.ps1'))) { throw "$($a.Carpeta) ha salido sin Particiones_Motor.ps1: no tendría la pestaña de particiones." }
        foreach ($f in 'Scripts\Grabar_Motor.ps1', 'Scripts\Recursos\Nit.Grabador.dll') {
            $esta = Test-Path -LiteralPath (Join-Path $dest $f)
            if ($a.Interno -eq 'clonador' -and -not $esta) { throw "$($a.Carpeta) ha salido sin $f`: no podría grabar pendrives." }
            if ($a.Interno -ne 'clonador' -and $esta) { throw "$($a.Carpeta) lleva $f" }
        }
        if (-not $a.Clam -and (Test-Path -LiteralPath (Join-Path $dest 'Apps'))) { throw "$($a.Carpeta) lleva herramientas de Apps" }
        $prohibido = @(Get-ChildItem -LiteralPath $dest -Recurse -Force -File | Where-Object { $_.Extension -in '.key', '.lic', '.log', '.kdbx', '.pst' -or $_.Name -in 'Antivirus.json', 'freshclam.dat' })
        if ($prohibido) { throw "$($a.Carpeta) lleva lo que no debe: $($prohibido.Name -join ', ')" }
        $mb = [math]::Round((Get-ChildItem -LiteralPath $dest -Recurse -File -Force | Measure-Object Length -Sum).Sum / 1MB)
        Write-Host "  Listo: $dest ($mb MB)" -ForegroundColor Green
    }
} catch { Write-Host "ERROR: $($_.Exception.Message)" -ForegroundColor Red; exit 1 }
Write-Host "`nApps sueltas en: $Destino" -ForegroundColor Cyan
exit 0
