# Prueba de Grabar_Motor.ps1 SIN tocar ningún disco: el script se copia a un kit temporal donde los cmdlets de
# almacenamiento son de mentira y, para grabar, la DLL se sustituye por una clase que solo anota la llamada.
# El kit y las imágenes van en «unidades» creadas con subst, para poder decir en qué disco de mentira está cada cosa.
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { }
$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$tmp = Join-Path $env:TEMP "Nitrit0_PruebaGrabar_$PID"
$ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$bom = New-Object Text.UTF8Encoding($true)
$script:fallos = 0
function Assert([bool]$ok, [string]$que) { if ($ok) { Write-Output "ok  $que" } else { $script:fallos++; Write-Output "MAL $que" } }

$falsos = @'

$global:lecturas = 0
function Get-Estado-Falso { Get-Content -LiteralPath (Join-Path $env:NIT_PRUEBA 'estado.json') -Raw -Encoding UTF8 | ConvertFrom-Json }
function Add-Orden([string]$t) { Add-Content -LiteralPath (Join-Path $env:NIT_PRUEBA 'ordenes.txt') -Value $t -Encoding UTF8 }
function Test-EsAdmin { [bool](Get-Estado-Falso).admin }
function Get-Disk { param($Number, $ErrorAction)
    $s = Get-Estado-Falso; $d = @($s.discos | ForEach-Object { $_ })
    if ($null -eq $Number) { return $d }
    $global:lecturas++
    if ($s.cambia -and $global:lecturas -gt 1) { return $s.cambia }
    $d | Where-Object { $_.Number -eq $Number } }
function Get-Partition { param($DiskNumber, $DriveLetter, $ErrorAction)
    $p = @((Get-Estado-Falso).particiones | ForEach-Object { $_ })
    if ($DriveLetter) { $p | Where-Object { $_.DriveLetter -eq $DriveLetter } } elseif ($null -ne $DiskNumber) { Add-Orden "Particiones $DiskNumber"; $p | Where-Object { $_.DiskNumber -eq $DiskNumber } } else { $p } }
function Get-Volume { param([Parameter(ValueFromPipeline = $true)]$InputObject, $DriveLetter)   # con [Parameter] ya trae -ErrorAction
    process {
        if ($InputObject) { [pscustomobject]@{ DriveLetter = $InputObject.Letra } }
        else { @((Get-Estado-Falso).volumenes | ForEach-Object { $_ }) | Where-Object { $_.DriveLetter -eq $DriveLetter } } } }
function Get-DiskImage { param($ImagePath, $ErrorAction) $s = Get-Estado-Falso; [pscustomobject]@{ Attached = [bool]($s.montada -or $global:montada); Letra = [string]$s.letraIso } }
function Mount-DiskImage { param($ImagePath, $ErrorAction) if ((Get-Estado-Falso).falloMontar) { throw 'el archivo de imagen está dañado' }; $global:montada = $true; Add-Orden 'Montar' }
function Dismount-DiskImage { param($ImagePath, $ErrorAction) $global:montada = $false; Add-Orden 'Desmontar' }
function Set-Disk { param($Number, $IsOffline, $IsReadOnly, $ErrorAction) Add-Orden "SetDisk $Number sinconexion=$IsOffline" }
if ((Get-Estado-Falso).dllFalsa) {
    Add-Type -TypeDefinition 'namespace Nit { public static class Grabador { public static void Grabar(string d, string i, string[] v, bool c) {
        System.IO.File.AppendAllText(System.Environment.GetEnvironmentVariable("NIT_PRUEBA") + "\\ordenes.txt", "Grabar " + d + " | " + i + " | " + string.Join(";", v) + " | " + c + "\r\n", System.Text.Encoding.UTF8);
        if (System.IO.File.Exists(System.Environment.GetEnvironmentVariable("NIT_PRUEBA") + "\\falla.txt")) throw new System.IO.IOException("error al escribir en el byte 1048576"); } } }'
}
'@

$li = $null; $lk = $null; $lw = $null
try {
    New-Item -ItemType Directory -Force "$tmp\raiz\kit\Scripts\Recursos", "$tmp\raiz\kit\Datos", "$tmp\img", "$tmp\iso\sources" | Out-Null
    $libres = @([char[]](90..68) | ForEach-Object { [string]$_ } | Where-Object { -not (Test-Path "${_}:\") })
    $lk, $li, $lw = $libres[0], $libres[1], $libres[2]
    & subst.exe "${lk}:" "$tmp\raiz"; & subst.exe "${li}:" "$tmp\img"; & subst.exe "${lw}:" "$tmp\iso"
    $kit = "${lk}:\kit"
    Set-Content "$kit\Datos\kit.id" 'prueba'
    [IO.File]::WriteAllText("$kit\Scripts\Comun.ps1", [IO.File]::ReadAllText("$repo\Scripts\Comun.ps1", [Text.Encoding]::UTF8) + $falsos, $bom)
    Copy-Item "$repo\Scripts\Grabar_Motor.ps1" "$kit\Scripts\"

    $G = [int64]1GB
    function Disco($n, $bus, $tam, [hashtable]$mas = @{}) { $o = @{ Number = $n; BusType = $bus; Size = [long]$tam; IsBoot = $false; IsSystem = $false; IsOffline = $false; IsReadOnly = $false; FriendlyName = "Disco $n"; UniqueId = "ID$n"; SerialNumber = " S$n " }; foreach ($k in $mas.Keys) { $o[$k] = $mas[$k] }; $o }
    function Reset-Estado {
        $script:estado = @{
            admin = $true; dllFalsa = $true; cambia = $null; montada = $false; falloMontar = $false; letraIso = $lw
            discos = @((Disco 0 'NVMe' (500 * $G) @{ IsBoot = $true; IsSystem = $true }), (Disco 1 'SATA' (2000 * $G)), (Disco 2 'USB' (64 * $G)), (Disco 3 'USB' (64 * $G)),
                (Disco 4 'USB' (16 * $G) @{ IsReadOnly = $true }), (Disco 5 'USB' (16 * $G)), (Disco 6 'USB' (300 * $G)), (Disco 7 'SD' (8 * $G)))
            particiones = @(@{ DiskNumber = 2; DriveLetter = $lk; AccessPaths = @("${lk}:\") }, @{ DiskNumber = 3; DriveLetter = $li; AccessPaths = @("${li}:\") },
                @{ DiskNumber = 5; DriveLetter = 'Q'; AccessPaths = @('Q:\', '\\?\Volume{00000005-aaaa}\') }, @{ DiskNumber = 5; DriveLetter = $null; AccessPaths = @('\\?\Volume{00000005-bbbb}\') })
            volumenes = @(@{ DriveLetter = 'Q'; FileSystemLabel = 'VENTOY' })
        }
        Remove-Item "$tmp\falla.txt" -ErrorAction SilentlyContinue
    }
    function Invoke-Motor([string[]]$arg) {
        ConvertTo-Json -InputObject $estado -Depth 6 | Set-Content "$tmp\estado.json" -Encoding UTF8
        Remove-Item "$tmp\ordenes.txt" -ErrorAction SilentlyContinue
        $env:NIT_PRUEBA = $tmp; $env:NIT_RAIZ = $kit
        $s = @(& $ps -NoProfile -ExecutionPolicy Bypass -File "$kit\Scripts\Grabar_Motor.ps1" @arg) | ForEach-Object { "$_" }
        @{ Codigo = $LASTEXITCODE; Texto = $s -join "`n"; Ordenes = @(if (Test-Path "$tmp\ordenes.txt") { Get-Content "$tmp\ordenes.txt" -Encoding UTF8 }) }
    }
    function Json($r, $marca) { $l = @($r.Texto -split "`n" | Where-Object { $_.StartsWith("##$marca##") }); if ($l.Count) { $l[0].Substring($marca.Length + 4) | ConvertFrom-Json } }
    function New-Imagen([string]$ruta, [long]$tam, [switch]$Tabla, [switch]$SinFirma, [byte]$Estado = 0x80) {
        $f = [IO.File]::Create($ruta)
        try {
            $s = New-Object byte[] 512
            if (-not $SinFirma) { $s[510] = 0x55; $s[511] = 0xAA }
            if ($Tabla) { $s[446] = $Estado; $s[450] = 0x17 }
            $f.Write($s, 0, 512); $f.SetLength($tam)
        } finally { $f.Dispose() }
    }

    # ================================================================ Listar
    Reset-Estado; New-Imagen "${li}:\linux.iso" (3MB) -Tabla
    $r = Invoke-Motor @('-Accion', 'Listar', '-Imagen', "${li}:\linux.iso")
    $l = @(Json $r 'USBDISCOS' | ForEach-Object { $_ })
    function De($n) { $l | Where-Object { $_.Numero -eq $n } }
    Assert ($r.Codigo -eq 0 -and $l.Count -eq 8) "lista los ocho discos: $($r.Texto)"
    $esperado = @{ 0 = 'Windows en marcha'; 1 = 'no es USB ni SD'; 2 = 'aquí está el kit'; 3 = 'aquí está la imagen'; 4 = 'protegido contra escritura'; 5 = ''; 6 = ''; 7 = '' }
    foreach ($n in $esperado.Keys | Sort-Object) { Assert ((De $n).Motivo -ceq $esperado[$n]) "disco ${n}: motivo «$((De $n).Motivo)», esperado «$($esperado[$n])»" }
    Assert ((De 6).Grande -eq $true -and (De 5).Grande -eq $false) 'más de 256 GB sale como grande y elegible'
    Assert ((De 5).Id -eq 'ID5' -and (De 5).Serie -eq 'S5' -and (De 5).Bytes -eq 16 * $G -and (De 5).Letras -eq 'Q' -and (De 5).Etiquetas -eq 'VENTOY' -and (De 5).Bus -eq 'USB' -and (De 5).Nombre -eq 'Disco 5') "datos del disco completos: $(De 5 | ConvertTo-Json -Compress)"
    $r = Invoke-Motor @('-Accion', 'Listar')
    $l = @(Json $r 'USBDISCOS' | ForEach-Object { $_ })
    Assert ((De 3).Motivo -ceq '') 'sin imagen elegida, el disco 3 es elegible'

    # ================================================================ Examinar
    function Examinar($ruta) { $r = Invoke-Motor @('-Accion', 'Examinar', '-Imagen', $ruta); $r.Imagen = Json $r 'USBIMAGEN'; $r }
    $r = Examinar "${li}:\linux.iso"
    Assert ($r.Codigo -eq 0 -and $r.Imagen.Tipo -ceq 'directa' -and $r.Imagen.Bytes -eq 3MB -and $r.Imagen.Nombre -eq 'linux.iso') "ISO con tabla: directa $($r.Texto)"
    Assert ($r.Ordenes -contains 'Montar' -and $r.Ordenes -contains 'Desmontar') "la mira por dentro y la desmonta: $($r.Ordenes -join ';')"
    New-Imagen "${li}:\disco.img" (3MB) -Tabla -Estado 0
    $r = Examinar "${li}:\disco.img"
    Assert ($r.Imagen.Tipo -ceq 'directa' -and -not $r.Ordenes.Count) "un .img con tabla es directa y no se monta: $($r.Texto)"
    New-Item -ItemType File "$tmp\iso\sources\install.wim" | Out-Null
    foreach ($n in 'install.wim', 'install.esd', 'install.swm') {
        Remove-Item "$tmp\iso\sources\*"; New-Item -ItemType File "$tmp\iso\sources\$n" | Out-Null
        $r = Examinar "${li}:\linux.iso"
        Assert ($r.Codigo -eq 0 -and $r.Imagen.Tipo -ceq 'otra' -and $r.Imagen.Motivo -ceq 'Es un instalador de Windows: todavía no está incluido.' -and $r.Ordenes -contains 'Desmontar') "con $n es Windows aunque tenga tabla: $($r.Texto)"
    }
    Remove-Item "$tmp\iso\sources\*"
    $estado.montada = $true
    $r = Examinar "${li}:\linux.iso"
    Assert ($r.Imagen.Tipo -ceq 'directa' -and $r.Ordenes -notcontains 'Desmontar' -and $r.Ordenes -notcontains 'Montar') "una ISO que ya estaba montada no se desmonta: $($r.Ordenes -join ';')"
    $estado.montada = $false; $estado.falloMontar = $true
    $r = Examinar "${li}:\linux.iso"
    Assert ($r.Codigo -eq 1 -and -not $r.Imagen -and $r.Texto -match '##USBERROR##.*No se pudo abrir la ISO') "si no se puede montar, error y no «directa»: $($r.Texto)"
    Reset-Estado
    New-Imagen "${li}:\win.iso" (3MB)
    $r = Examinar "${li}:\win.iso"
    Assert ($r.Imagen.Tipo -ceq 'otra' -and $r.Imagen.Motivo -ceq 'No tiene tabla de particiones, así que no se puede copiar tal cual. Si es un instalador de Windows, todavía no está incluido.') "ISO sin tabla: $($r.Texto)"
    New-Imagen "${li}:\ceros.img" (3MB) -SinFirma; $r = Examinar "${li}:\ceros.img"
    Assert ($r.Imagen.Tipo -ceq 'otra' -and $r.Imagen.Motivo -match 'no parece una imagen de arranque') "sector sin firma: $($r.Texto)"
    New-Imagen "${li}:\fat.img" (3MB) -Tabla -Estado 0x6B; $r = Examinar "${li}:\fat.img"
    Assert ($r.Imagen.Tipo -ceq 'otra') "sector FAT sin tabla (estado que no es 00 ni 80): $($r.Texto)"
    New-Imagen "${li}:\chica.img" (1MB) -Tabla; $r = Examinar "${li}:\chica.img"
    Assert ($r.Imagen.Tipo -ceq 'otra' -and $r.Imagen.Motivo -match 'pequeño') "1 MiB o menos no vale: $($r.Texto)"
    New-Imagen "${li}:\cosa.zip" (3MB) -Tabla; $r = Examinar "${li}:\cosa.zip"
    Assert ($r.Imagen.Tipo -ceq 'otra' -and $r.Imagen.Motivo -match '\.iso, \.img o \.bin') "otra extensión: $($r.Texto)"
    $r = Examinar "${li}:\no esta.iso"
    Assert ($r.Codigo -eq 1 -and $r.Texto -match '##USBERROR##.*No encuentro la imagen') "archivo que no existe: $($r.Texto)"
    $r = Examinar '\\servidor\isos\x.iso'
    Assert ($r.Codigo -eq 1 -and $r.Texto -match '##USBERROR##.*no en la red') "ruta de red: $($r.Texto)"

    # ================================================================ Grabar
    Reset-Estado
    $img = "${li}:\linux.iso"
    function Grabar($n, [hashtable]$mas = @{}) {
        $p = @{ Imagen = $img; Disco = $n; DiscoId = "ID$n"; Bytes = [long]($estado.discos | Where-Object { $_.Number -eq $n }).Size; Serie = "S$n"; Comprobar = $true; Ejecutar = $true; Confirmo = "BORRAR DISCO $n" }
        foreach ($k in $mas.Keys) { $p[$k] = $mas[$k] }
        $a = @('-Accion', 'Grabar')
        foreach ($k in 'Imagen', 'Disco', 'DiscoId', 'Bytes', 'Serie') { $a += "-$k", [string]$p[$k] }
        if ($p.Comprobar) { $a += '-Comprobar' }; if ($p.Ejecutar) { $a += '-Ejecutar' }; if ($p.Confirmo) { $a += '-Confirmo', $p.Confirmo }
        Invoke-Motor $a
    }
    function No-Grabo($r) { -not @($r.Ordenes -like 'Grabar *').Count -and $r.Texto -notmatch '##USBOK##' }
    function Rechaza($r, $motivo, $que) { Assert ($r.Codigo -eq 1 -and $r.Texto -match "##USBERROR##.*$motivo" -and (No-Grabo $r)) "${que}: $($r.Texto) [$($r.Ordenes -join ';')]" }

    $estado.admin = $false; Rechaza (Grabar 5) 'administrador' 'sin administrador no graba'; $estado.admin = $true
    foreach ($c in @(@(0, 'Windows en marcha'), @(1, 'no es USB ni SD'), @(2, 'aquí está el kit'), @(3, 'aquí está la imagen'), @(4, 'protegido contra escritura'))) { Rechaza (Grabar $c[0]) $c[1] "disco $($c[0])" }
    Rechaza (Invoke-Motor @('-Accion', 'Grabar', '-Imagen', $img, '-Disco', '99', '-DiscoId', 'ID99', '-Bytes', '1', '-Ejecutar', '-Confirmo', 'BORRAR DISCO 99')) 'No existe el disco 99' 'disco que no existe'
    foreach ($quitar in $li, $lk) {
        Reset-Estado; $estado.particiones = @($estado.particiones | Where-Object { $_.DriveLetter -ne $quitar })
        Rechaza (Grabar 5) 'en qué disco' "sin saber en qué disco está ${quitar}: no graba"
    }
    Reset-Estado
    foreach ($c in @{ DiscoId = 'OTRO' }, @{ Bytes = 8GB }, @{ Serie = 'X' }) { Rechaza (Grabar 5 $c) 'ya no es el mismo' "si $($c.Keys) no coincide" }
    $estado.cambia = Disco 5 'USB' (16 * $G) @{ UniqueId = 'OTRO' }; Rechaza (Grabar 5) 'ya no es el mismo' 'si cambia justo antes de escribir'; $estado.cambia = $null
    $estado.cambia = Disco 5 'USB' (16 * $G) @{ IsBoot = $true }; Rechaza (Grabar 5) 'ya no es el mismo' 'si justo antes de escribir pasa a ser de arranque'; $estado.cambia = $null
    New-Imagen "${li}:\justa.img" (3MB + 1) -Tabla
    ($estado.discos | Where-Object { $_.Number -eq 5 }).Size = [long](3MB + 2048)
    Rechaza (Grabar 5 @{ Imagen = "${li}:\justa.img" }) 'no cabe' 'imagen que redondeada a 4096 no cabe'
    Reset-Estado; Rechaza (Grabar 5 @{ Imagen = "${li}:\win.iso" }) 'No tiene tabla' 'una imagen que no es de copia directa'

    $estado.discos[5].IsOffline = $true
    $r = Grabar 5 @{ Ejecutar = $false; Confirmo = '' }
    Assert ($r.Codigo -eq 0 -and $r.Texto -match 'No se ha tocado nada' -and (No-Grabo $r) -and -not @($r.Ordenes -like 'SetDisk*').Count) "sin -Ejecutar solo enseña el plan: $($r.Texto)"
    foreach ($frase in 'BORRAR DISCO 6', 'borrar disco 5', '') {
        $r = Grabar 5 @{ Confirmo = $frase }
        Assert ($r.Codigo -eq 2 -and (No-Grabo $r) -and -not @($r.Ordenes -like 'SetDisk*').Count) "con la frase «$frase» no hace nada: $($r.Texto)"
    }
    # La DLL: solo se carga si coincide con Integridad.json. En el kit de prueba NUNCA se pone la de verdad.
    Reset-Estado; $estado.dllFalsa = $false
    Set-Content "$kit\Scripts\Recursos\Nit.Grabador.dll" 'esto no es una biblioteca'
    Remove-Item "$kit\Datos\Integridad.json" -ErrorAction SilentlyContinue
    Rechaza (Grabar 5) 'No se carga Nit\.Grabador\.dll' 'DLL sin manifiesto'
    ConvertTo-Json -InputObject @(@{ R = 'Scripts\Recursos\Nit.Grabador.dll'; H = ('0' * 64) }) | Set-Content "$kit\Datos\Integridad.json" -Encoding UTF8
    Rechaza (Grabar 5) 'No se carga Nit\.Grabador\.dll.*ha cambiado' 'DLL con la huella cambiada'

    Reset-Estado
    $r = Grabar 5
    $esperada = "Grabar \\.\PhysicalDrive5 | $img | \\?\Volume{00000005-aaaa};\\?\Volume{00000005-bbbb} | True"
    $llamadas = @($r.Ordenes -like 'Grabar *')
    Assert ($r.Codigo -eq 0 -and $llamadas.Count -eq 1 -and $llamadas[0] -ceq $esperada -and $r.Texto -match '##USBOK##') "graba una vez en el disco elegido con sus volúmenes: $($r.Ordenes -join ' ; ') $($r.Texto)"
    # Cuatro motores a la vez usan la misma ISO: si cada uno la montara y desmontara, se la quitarían unos a otros
    Assert ($r.Ordenes -notcontains 'Montar' -and $r.Ordenes -notcontains 'Desmontar') "al grabar no se monta la ISO (ya se miró al examinarla): $($r.Ordenes -join ' ; ')"
    $r = Grabar 5 @{ Comprobar = $false }
    Assert (@($r.Ordenes -like 'Grabar *')[0] -match '\| False$') 'sin la casilla no pide comprobar'
    $estado.discos[5].IsOffline = $true
    $r = Grabar 5
    $o = @($r.Ordenes); $enLinea = $o.IndexOf('SetDisk 5 sinconexion=False'); $ultimaLectura = [array]::LastIndexOf([object[]]$o, [object]'Particiones 5')
    Assert ($r.Codigo -eq 0 -and $enLinea -ge 0 -and $enLinea -lt $ultimaLectura -and $r.Texto -match '##USBOK##') "un pendrive sin conexión se pone en línea antes de leer sus volúmenes: $($o -join ' ; ')"
    Reset-Estado; Set-Content "$tmp\falla.txt" 'x'
    $r = Grabar 5
    Assert ($r.Codigo -eq 1 -and $r.Texto -match '##USBERROR##error al escribir en el byte 1048576' -and $r.Texto -notmatch '##USBOK##') "si la escritura falla, motivo y sin «correcto»: $($r.Texto)"
} finally {
    foreach ($x in $lk, $li, $lw) { if ($x) { & subst.exe "${x}:" /d 2>$null | Out-Null } }
    Remove-Item env:\NIT_PRUEBA -ErrorAction SilentlyContinue
    if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }
}
if ($script:fallos) { Write-Output "$($script:fallos) comprobación(es) mal"; exit 1 }
Write-Output 'Todo bien'
exit 0
