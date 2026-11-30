# =====================================================================
#  particiones_vhd.ps1 - Prueba REAL del motor de particiones sobre un disco virtual (Nitrit0)
#  Crea un disco virtual de 2 GB en %TEMP%, hace en él las operaciones del motor y lo borra al terminar.
#  Solo toca ese disco virtual: se comprueba antes de cada paso. Hay que ejecutarlo como administrador.
#  No cubre «apartar la recuperación» (necesita el Windows en marcha).
#  Uso: powershell.exe -NoProfile -ExecutionPolicy Bypass -File App\pruebas\particiones_vhd.ps1
#  Salida: 0 todo bien · 1 algo ha fallado
# =====================================================================
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
. (Join-Path $repo 'Scripts\Comun.ps1'); Initialize-Kit $repo
if (-not (Test-EsAdmin)) { Write-Output 'Abre PowerShell como administrador y vuelve a ejecutarlo.'; exit 1 }
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { }
$ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$motor = Join-Path $repo 'Scripts\Particiones_Motor.ps1'
$vhd = Join-Path $env:TEMP "Nitrit0_Prueba_$PID.vhdx"
$script:fallos = 0
function Assert([bool]$ok, [string]$que) { if ($ok) { Write-Output "ok  $que" } else { $script:fallos++; Write-Output "MAL $que" } }

function Invoke-DiskPartPrueba([string[]]$ordenes) {
    $f = "$vhd.txt"; Set-Content -LiteralPath $f -Value $ordenes -Encoding Default
    try { & diskpart.exe /s $f | Out-Null; if ($LASTEXITCODE -ne 0) { throw "diskpart código $LASTEXITCODE" } } finally { Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue }
}
# El único disco que se toca: el que sale de ESTE archivo y además es virtual
function Get-DiscoPrueba {
    $d = Get-DiskImage -ImagePath $vhd | Get-Disk
    if (-not $d -or [string]$d.BusType -ne 'File Backed Virtual' -or $d.Size -gt 3GB -or $d.IsBoot -or $d.IsSystem) { throw 'No encuentro con seguridad el disco virtual de la prueba: no sigo.' }
    $d
}
function Invoke-Motor([string[]]$mas, $pedido, [string]$frase) {
    if ($pedido) { $env:NIT_PARTICION = $pedido | ConvertTo-Json -Compress }
    if ($frase) { $env:NIT_PARTICION_FRASE = $frase }
    try { $s = @(& $ps -NoProfile -ExecutionPolicy Bypass -File $motor @mas); $c = $LASTEXITCODE }
    finally { Remove-Item Env:NIT_PARTICION, Env:NIT_PARTICION_FRASE -ErrorAction SilentlyContinue }
    @{ Codigo = $c; Texto = $s -join "`n"; Datos = @($s | Where-Object { $_ -like '##PART##*' } | ForEach-Object { $_.Substring(8) | ConvertFrom-Json }) }
}
function Get-Mapa { $m = (Invoke-Motor @('-Accion', 'Mapa')).Datos[0]; $n = (Get-DiscoPrueba).Number; @{ Letras = @($m.letras); Disco = @($m.discos | Where-Object { $_.numero -eq $n })[0] } }
function Get-Datos([string]$etiqueta) { @((Get-Mapa).Disco.particiones | Where-Object { $_.etiqueta -eq $etiqueta })[0] }
# Pide el plan y lo aplica con la frase que da el propio motor
function Operar([hashtable]$pedido, [string]$que) {
    $d = Get-DiscoPrueba; $pedido.disco = [int]$d.Number; $pedido.discoId = [string]$d.UniqueId
    $r = Invoke-Motor @('-Accion', 'Operar') $pedido
    $plan = @($r.Datos | Where-Object { $_.t -eq 'plan' })[0]
    if ($r.Codigo -ne 0 -or -not $plan) { Assert $false "${que}: sin plan`n$($r.Texto)"; return }
    $r = Invoke-Motor @('-Accion', 'Operar', '-Ejecutar') $pedido $plan.frase
    Assert ($r.Codigo -eq 0) "$que$(if ($r.Codigo -ne 0) { "`n$($r.Texto)" })"
    Start-Sleep -Seconds 2
}

try {
    Write-Output "Disco virtual: $vhd"
    Invoke-DiskPartPrueba "create vdisk file=`"$vhd`" maximum=2048 type=expandable", "select vdisk file=`"$vhd`"", 'attach vdisk'
    Start-Sleep -Seconds 2
    $d = Get-DiscoPrueba
    Assert ($null -ne (Get-Mapa).Disco) "el mapa ve el disco virtual (disco $($d.Number))"
    if ($d.IsOffline -or $d.IsReadOnly) { Operar @{ op = 'enlinea' } 'poner en línea' }

    # --- GPT ---
    Operar @{ op = 'inicializar'; estilo = 'GPT' } 'inicializar en GPT'
    $h = @((Get-Mapa).Disco.huecos | Sort-Object bytes -Descending)[0]
    Operar @{ op = 'crear'; offset = $h.offset; bytes = 500MB; sistema = 'NTFS'; etiqueta = 'PruebaNit' } 'crear 500 MB en NTFS'
    $p = Get-Datos 'PruebaNit'
    Assert ($p -and $p.letra -and $p.bytes -eq 500MB) "la partición existe con letra y tamaño ($($p.letra): $($p.bytes))"
    $archivo = "$($p.letra):\prueba.bin"
    $datos = New-Object byte[] (20MB); (New-Object Random 7).NextBytes($datos); [IO.File]::WriteAllBytes($archivo, $datos)
    $huella = (Get-FileHash -LiteralPath $archivo).Hash
    Operar @{ op = 'ampliar'; offset = $p.offset; bytes = 900MB } 'ampliar a 900 MB'
    Assert ((Get-Datos 'PruebaNit').bytes -eq 900MB -and (Get-FileHash -LiteralPath $archivo).Hash -eq $huella) 'ampliada y el archivo sigue igual'
    Operar @{ op = 'encoger'; offset = $p.offset; bytes = 700MB } 'encoger a 700 MB'
    Assert ((Get-Datos 'PruebaNit').bytes -eq 700MB -and (Get-FileHash -LiteralPath $archivo).Hash -eq $huella) 'encogida y el archivo sigue igual'
    $otra = @((Get-Mapa).Letras)[-1]
    Operar @{ op = 'letra'; offset = $p.offset; letra = $otra } "cambiar la letra a ${otra}:"
    Assert ((Get-Datos 'PruebaNit').letra -eq $otra -and (Get-FileHash -LiteralPath "${otra}:\prueba.bin").Hash -eq $huella) 'letra nueva y el archivo sigue igual'
    Operar @{ op = 'letra'; offset = $p.offset; letra = '' } 'quitar la letra'
    Assert (-not (Get-Datos 'PruebaNit').letra) 'sin letra'
    Operar @{ op = 'formatear'; offset = $p.offset; sistema = 'exFAT'; etiqueta = 'PruebaEx' } 'formatear en exFAT'
    Assert ((Get-Datos 'PruebaEx').sistema -eq 'exFAT') 'queda en exFAT'
    Operar @{ op = 'borrar'; offset = $p.offset } 'borrar la partición'
    Assert (-not (Get-Datos 'PruebaEx')) 'ya no está'

    # Partición protegida (tipo recuperación): sin «forzar» no se deja; con él se borra
    $n = New-Partition -DiskNumber (Get-DiscoPrueba).Number -Size 200MB -GptType '{de94bba4-06d1-4d40-a16a-bfd50179d6ac}'
    $rec = Get-Partition -DiskNumber (Get-DiscoPrueba).Number -PartitionNumber $n.PartitionNumber
    $d = Get-DiscoPrueba
    $r = Invoke-Motor @('-Accion', 'Operar') @{ op = 'borrar'; disco = [int]$d.Number; discoId = [string]$d.UniqueId; offset = [int64]$rec.Offset }
    Assert ($r.Codigo -eq 1) 'la protegida no se borra sin confirmar que se sabe lo que es'
    Operar @{ op = 'borrar'; offset = [int64]$rec.Offset; forzar = $true } 'borrar la protegida'
    Assert (-not @(Get-Partition -DiskNumber (Get-DiscoPrueba).Number -ErrorAction SilentlyContinue | Where-Object Offset -eq $rec.Offset).Count) 'la protegida ya no está'

    # --- MBR ---
    Clear-Disk -Number (Get-DiscoPrueba).Number -RemoveData -RemoveOEM -Confirm:$false
    Start-Sleep -Seconds 2
    Operar @{ op = 'inicializar'; estilo = 'MBR' } 'inicializar en MBR'
    $h = @((Get-Mapa).Disco.huecos | Sort-Object bytes -Descending)[0]
    Operar @{ op = 'crear'; offset = $h.offset; bytes = 0; sistema = 'NTFS'; etiqueta = 'PruebaMbr' } 'crear ocupando todo el hueco'
    $p = Get-Datos 'PruebaMbr'
    Operar @{ op = 'activa'; offset = $p.offset } 'marcar como activa'
    Assert ([bool](Get-Datos 'PruebaMbr').activa) 'queda activa'

    # --- Extendida y unidades lógicas ---
    Operar @{ op = 'borrar'; offset = $p.offset } 'borrar para dejar sitio'
    $h = @((Get-Mapa).Disco.huecos | Where-Object { -not $_.logico } | Sort-Object bytes -Descending)[0]
    Operar @{ op = 'crear'; offset = $h.offset; bytes = 1200MB; tipo = 'extendida' } 'crear una extendida'
    foreach ($nombre in 'Logica1', 'Logica2') {
        $h = @((Get-Mapa).Disco.huecos | Where-Object { $_.logico } | Sort-Object bytes -Descending)[0]
        if (-not $h) { Assert $false "no hay hueco dentro de la extendida para $nombre"; break }
        Operar @{ op = 'crear'; offset = $h.offset; bytes = 300MB; tipo = 'logica'; sistema = 'NTFS'; etiqueta = $nombre } "crear la unidad lógica $nombre"
        $l = Get-Datos $nombre
        Assert ($l -and $l.logica -and $l.letra -and [math]::Abs($l.bytes - 300MB) -le 8MB) "$nombre existe dentro de la extendida ($($l.letra): $($l.bytes))"
    }

    # --- EFI y recuperación en GPT ---
    Clear-Disk -Number (Get-DiscoPrueba).Number -RemoveData -RemoveOEM -Confirm:$false
    Start-Sleep -Seconds 2
    Operar @{ op = 'inicializar'; estilo = 'GPT' } 'volver a GPT'
    foreach ($caso in @(@('efi', 300MB, 'arranque', 'SYSTEM'), @('recuperacion', 500MB, 'recuperacion', 'Recovery'))) {
        $h = @((Get-Mapa).Disco.huecos | Sort-Object bytes -Descending)[0]
        Operar @{ op = 'crear'; offset = $h.offset; bytes = $caso[1]; tipo = $caso[0] } "crear $($caso[0])"
        $x = @((Get-Mapa).Disco.particiones | Where-Object { $_.clase -eq $caso[2] })[0]
        Assert ($x -and -not $x.letra) "$($caso[0]) queda con su tipo y sin letra ($($x.clase) $($x.sistema) «$($x.letra)»)"
    }
} catch {
    $script:fallos++; Write-Output "MAL $($_.Exception.Message)"
} finally {
    if (Test-Path -LiteralPath $vhd) {
        try { Invoke-DiskPartPrueba "select vdisk file=`"$vhd`"", 'detach vdisk' } catch { Write-Output "Aviso: no se pudo desconectar el disco virtual: $($_.Exception.Message)" }
        Remove-Item -LiteralPath $vhd -Force -ErrorAction SilentlyContinue
        if (Test-Path -LiteralPath $vhd) { Write-Output "Aviso: queda $vhd; desconéctalo en Administración de discos y bórralo." }
    }
}
if ($script:fallos) { Write-Output "$($script:fallos) comprobación(es) mal"; exit 1 }
Write-Output 'Todo bien'
exit 0
