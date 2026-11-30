# =====================================================================
#  Particiones_Motor.ps1 - Mapa de discos y operaciones con Windows en marcha para Nitrit0 Disk (Nitrit0)
#  Operaciones: enlinea, inicializar, crear, formatear, borrar, letra, activa, ampliar, encoger, recuperacion.
#  Usa los cmdlets de almacenamiento de Windows (y diskpart/reagentc solo por código de salida). No mueve el inicio de
#  ninguna partición: eso con Windows encendido no se puede (para eso, GParted Live).
#  Seguridad: por defecto SOLO enseña el plan. Ejecutar exige -Ejecutar y -Confirmo con la frase del plan. El disco se
#  identifica por su identificador único y la partición por su posición, no por números que cambian. Antes de cambiar
#  nada se anota la tabla de particiones. Nunca borra ni formatea Windows, el arranque ni la partición del kit.
#  Uso:  -Accion Mapa
#        -Accion Operar -Pedido '<json>' [-Ejecutar -Confirmo '<frase>']   (la app lo manda en NIT_PARTICION y NIT_PARTICION_FRASE)
#        pedido: { op, disco, discoId, offset, bytes, sistema, etiqueta, letra, estilo, tipo, forzar, sinHibernacion, sinPuntos }
#        tipo (al crear): GPT datos|efi|recuperacion · MBR primaria|extendida fuera de la extendida, logica dentro
#  Salida: líneas ##PART##{...} · 0 bien · 1 error o bloqueado · 2 cancelado
# =====================================================================
[CmdletBinding()]
param([ValidateSet('Mapa', 'Operar')][string]$Accion = 'Mapa', [string]$Pedido = $env:NIT_PARTICION, [switch]$Ejecutar, [string]$Confirmo = $env:NIT_PARTICION_FRASE, [Alias('Simular')][switch]$SoloAnalizar)
if (-not (Get-Command Write-Log -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'Comun.ps1'); Initialize-Kit (Split-Path -Parent $PSScriptRoot) }
$E = $Global:E
try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding($false) } catch { }
function Send-Part($o) { [Console]::Out.WriteLine('##PART##' + ($o | ConvertTo-Json -Depth 6 -Compress)) }
Assert-Admin 'leer y cambiar particiones'

$ESP = '{c12a7328-f81f-11d2-ba4b-00a0c93ec93b}'; $MSR = '{e3c9e316-0b5c-4db8-817d-f92df00215ae}'
$REC = '{de94bba4-06d1-4d40-a16a-bfd50179d6ac}'; $BAS = '{ebd0a0a2-b9e5-4433-87c0-68b6b72699c7}'
$LDM = '{5808c8aa-7e8f-42e0-85d2-e1e90434cfb3}', '{af9b60a0-1431-4f62-bc68-3311714a69ad}'
$letraSistema = $env:SystemDrive.Substring(0, 1)
$letraKit = (Get-KitRaiz).Substring(0, 1)
function Format-GB([int64]$b) { if ($b -ge 1GB) { '{0:N1} GB' -f ($b / 1GB) } else { '{0:N0} MB' -f ($b / 1MB) } }

# ---------------------------------------------------------------- Lectura
function Get-ClaseParticion($p, [string]$estilo) {
    $g = ([string]$p.GptType).ToLower()
    if ($estilo -eq 'GPT') {
        if ($g -eq $ESP) { return 'arranque' } elseif ($g -eq $MSR) { return 'reservada' } elseif ($g -eq $REC) { return 'recuperacion' }
        elseif ($LDM -contains $g) { return 'dinamica' } elseif ($g -eq $BAS) { return 'datos' } else { return 'otra' }
    }
    $t = [int]$p.MbrType
    if ($t -in 5, 15) { 'extendida' } elseif ($t -eq 39) { 'recuperacion' } elseif ($t -eq 66) { 'dinamica' } elseif ($t -in 1, 4, 6, 7, 11, 12, 14) { 'datos' } elseif ($t -eq 18) { 'fabricante' } else { 'otra' }
}
function Get-Disco($d) {
    $estilo = [string]$d.PartitionStyle
    $partes = @(foreach ($p in @(Get-Partition -DiskNumber $d.Number -ErrorAction SilentlyContinue | Sort-Object Offset)) {
            $letra = if ($p.DriveLetter) { [string]$p.DriveLetter } else { '' }
            $v = $null; if ($letra -or $p.AccessPaths) { $v = Get-Volume -Partition $p -ErrorAction SilentlyContinue }
            $min = $null; $max = $null
            if ($v -and $v.FileSystem -eq 'NTFS') { try { $s = Get-PartitionSupportedSize -DiskNumber $d.Number -PartitionNumber $p.PartitionNumber -ErrorAction Stop; $min = [int64]$s.SizeMin; $max = [int64]$s.SizeMax } catch { } }
            [pscustomobject]@{ numero = [int]$p.PartitionNumber; offset = [int64]$p.Offset; bytes = [int64]$p.Size; letra = $letra; etiqueta = [string]$v.FileSystemLabel; sistema = [string]$v.FileSystem
                libre = $(if ($v) { [int64]$v.SizeRemaining } else { $null }); clase = (Get-ClaseParticion $p $estilo); logica = $false; activa = [bool]$p.IsActive
                esWindows = [bool]($letra -eq $letraSistema -or $p.IsBoot); esArranque = [bool]$p.IsSystem; esKit = [bool]($letra -and $letra -eq $letraKit); minimo = $min; maximo = $max }
        })
    # Huecos sin asignar de al menos 8 MB (por debajo son restos de alineación)
    $huecos = @(); $fin = [int64]1MB; $tope = [int64]$d.Size - 1MB
    # La extendida cuenta como ocupada entera: crear dentro de ella saldría como lógica o fallaría
    foreach ($p in $partes) { if ($p.offset - $fin -ge 8MB) { $huecos += [pscustomobject]@{ offset = $fin; bytes = [int64]($p.offset - $fin) } }; $fin = [math]::Max($fin, $p.offset + $p.bytes) }
    if ($tope - $fin -ge 8MB) { $huecos += [pscustomobject]@{ offset = $fin; bytes = [int64]($tope - $fin) } }
    $huecos = @($huecos | ForEach-Object { $_ | Add-Member -PassThru -NotePropertyName logico -NotePropertyValue $false })
    # Dentro de la extendida solo caben unidades lógicas, y cada una deja 1 MB delante para su tabla
    foreach ($x in @($partes | Where-Object { $_.clase -eq 'extendida' })) {
        $tope = $x.offset + $x.bytes; $fin = [int64]($x.offset + 1MB)
        foreach ($p in @($partes | Where-Object { $_.clase -ne 'extendida' -and $_.offset -ge $x.offset -and $_.offset -lt $tope })) {
            $p.logica = $true
            if ($p.offset - 1MB - $fin -ge 8MB) { $huecos += [pscustomobject]@{ offset = $fin; bytes = [int64]($p.offset - 1MB - $fin); logico = $true } }
            $fin = [int64]($p.offset + $p.bytes + 1MB)
        }
        if ($tope - $fin -ge 8MB) { $huecos += [pscustomobject]@{ offset = $fin; bytes = [int64]($tope - $fin); logico = $true } }
    }
    if ($estilo -eq 'RAW') { $huecos = @() }
    [pscustomobject]@{ numero = [int]$d.Number; id = [string]$d.UniqueId; nombre = [string]$d.FriendlyName; bytes = [int64]$d.Size; estilo = $estilo; bus = [string]$d.BusType; salud = [string]$d.HealthStatus
        sinConexion = [bool]$d.IsOffline; soloLectura = [bool]$d.IsReadOnly; esWindows = [bool]($d.IsBoot -or $d.IsSystem -or @($partes | Where-Object { $_.esWindows -or $_.esArranque }).Count)
        esKit = [bool]@($partes | Where-Object esKit).Count; dinamico = [bool]@($partes | Where-Object { $_.clase -eq 'dinamica' }).Count; particiones = $partes; huecos = $huecos }
}

# Datos físicos para enseñar en el mapa. Muchos puentes USB no los dan: entonces nada (nunca un «0» inventado)
function Get-SaludFisica([int]$numero, $fisicos) {
    try {
        $f = @($fisicos | Where-Object { $_.DeviceId -eq [string]$numero })[0]
        if (-not $f) { return $null }
        $c = $null; try { $c = $f | Get-StorageReliabilityCounter -ErrorAction Stop } catch { }
        [pscustomobject]@{ salud = [string]$f.HealthStatus
            temperatura = $(if ($c.Temperature -gt 0) { [int]$c.Temperature } else { $null })
            desgaste = $(if ($null -ne $c.Wear) { [int]$c.Wear } else { $null })
            errores = $(if ($null -ne $c.ReadErrorsUncorrected) { [int64]$c.ReadErrorsUncorrected } else { $null }) }
    } catch { $null }
}

if ($Accion -eq 'Mapa') {
    try {
        $discos = @(Get-Disk -ErrorAction Stop | Sort-Object Number | ForEach-Object { Get-Disco $_ })
        $fisicos = @(); try { $fisicos = @(Get-PhysicalDisk -ErrorAction Stop) } catch { }
        foreach ($x in $discos) { $x | Add-Member -NotePropertyName smart -NotePropertyValue (Get-SaludFisica $x.numero $fisicos) }
        $usadas = @(Get-Volume -ErrorAction SilentlyContinue | ForEach-Object { [string]$_.DriveLetter }) + @(Get-PSDrive -PSProvider FileSystem | ForEach-Object { $_.Name })
        $letras = @([char[]](68..90) | ForEach-Object { [string]$_ } | Where-Object { $usadas -notcontains $_ })
        Send-Part @{ t = 'mapa'; discos = $discos; letras = $letras }
        exit 0
    } catch { Send-Part @{ t = 'error'; mensaje = $_.Exception.Message }; Exit-Kit 'Error' "No se pudieron leer los discos: $($_.Exception.Message)" }
}

# ---------------------------------------------------------------- Plan
try { $q = $Pedido | ConvertFrom-Json -ErrorAction Stop } catch { $q = $null }
$operaciones = 'enlinea', 'inicializar', 'crear', 'formatear', 'borrar', 'letra', 'activa', 'ampliar', 'encoger', 'recuperacion', 'comprobar'
if (-not $q -or $operaciones -cnotcontains $q.op -or "$($q.disco)" -notmatch '^\d{1,3}$') { Send-Part @{ t = 'error'; mensaje = 'Petición no válida.' }; Exit-Kit 'Error' 'Petición no válida.' }
$op = [string]$q.op
$bloqueos = New-Object Collections.Generic.List[string]; $avisos = New-Object Collections.Generic.List[string]; $pasos = New-Object Collections.Generic.List[string]
function Stop-Plan { Send-Part @{ t = 'plan'; op = $op; pasos = @(); avisos = @(); bloqueos = @($bloqueos.ToArray()); frase = ''; escribir = $false }; foreach ($b in $bloqueos) { Write-Output "  $($E.Error) $b" }; Exit-Kit 'Error' 'No se puede hacer así. No se ha cambiado nada.' }

$dw = Get-Disk -Number ([int]$q.disco) -ErrorAction SilentlyContinue
if (-not $dw -or [string]$dw.UniqueId -ne [string]$q.discoId) { $bloqueos.Add('Ese disco ya no es el que elegiste (los números cambian al conectar o quitar discos). Vuelve a leer los discos.'); Stop-Plan }
$d = Get-Disco $dw
$p = $null; $hueco = $null
if ($op -in 'formatear', 'borrar', 'letra', 'activa', 'ampliar', 'encoger', 'recuperacion', 'comprobar') {
    $p = @($d.particiones | Where-Object { $_.offset -eq [int64]$q.offset })[0]
    if (-not $p) { $bloqueos.Add('Esa partición ya no está donde estaba. Vuelve a leer los discos.'); Stop-Plan }
}
if ($op -eq 'crear') {
    $hueco = @($d.huecos | Where-Object { $_.offset -eq [int64]$q.offset })[0]
    if (-not $hueco) { $bloqueos.Add('Ese hueco libre ya no está donde estaba. Vuelve a leer los discos.'); Stop-Plan }
}
# Con letra, etiqueta y modelo: los números solos no dicen a nadie de qué disco se habla
$quien = if ($p) { @($(if ($p.letra) { "$($p.letra):" }), $(if ($p.etiqueta) { "«$($p.etiqueta)»" }), "$(Format-GB $p.bytes)" | Where-Object { $_ }) -join ', ' }
$donde = if ($p) { "partición $($p.numero) ($quien) del disco $($d.numero) · $($d.nombre)" } else { "disco $($d.numero) · $($d.nombre) · $(Format-GB $d.bytes)" }

if ($d.dinamico -and $op -ne 'letra') { $bloqueos.Add('Es un disco dinámico: esta herramienta no lo toca. Usa Administración de discos.') }
if ($op -ne 'enlinea' -and ($d.sinConexion -or $d.soloLectura)) { $bloqueos.Add('El disco está sin conexión o es de solo lectura: ponlo primero en línea.') }

# BitLocker, volumen sucio y alimentación: solo cuentan cuando hay un volumen que se toca
$bl = $null
if ($p -and $p.letra) { try { $bl = Get-BitLockerVolume -MountPoint "$($p.letra):" -ErrorAction Stop } catch { } }
if ($bl -and [string]$bl.LockStatus -eq 'Locked') { $bloqueos.Add('El volumen está bloqueado con BitLocker: desbloquéalo antes.') }
if ($bl -and [string]$bl.VolumeStatus -ne 'FullyDecrypted' -and $op -in 'ampliar', 'encoger', 'recuperacion') { $avisos.Add('El volumen está cifrado con BitLocker: ten a mano la clave de recuperación y suspende la protección antes.') }
if ($p -and $p.letra -and $op -in 'ampliar', 'encoger', 'recuperacion') {
    try { if ((Get-CimInstance Win32_Volume -Filter "DriveLetter='$($p.letra):'" -ErrorAction Stop).DirtyBitSet) { $bloqueos.Add("El volumen $($p.letra): está marcado para revisar. Pasa antes «chkdsk $($p.letra): /f».") } } catch { }
}
if ($op -in 'ampliar', 'encoger', 'recuperacion', 'formatear', 'borrar') {
    if (Test-EnBateria) { $bloqueos.Add('El portátil va con batería: conecta el cargador.') }
    if (Test-ReinicioPendiente) { $avisos.Add('Windows tiene un reinicio pendiente: mejor reinicia antes de tocar particiones.') }
}
if ($d.salud -and $d.salud -ne 'Healthy') { $avisos.Add("El disco indica salud «$($d.salud)»: copia antes lo que importe.") }

$sistema = if ($q.sistema -in 'NTFS', 'exFAT', 'FAT32') { [string]$q.sistema } else { 'NTFS' }
$etiqueta = ([string]$q.etiqueta) -replace '[\x00-\x1f"*/:<>?\\|]', ''
if ($etiqueta.Length -gt $(if ($sistema -eq 'NTFS') { 32 } else { 11 })) { $bloqueos.Add('La etiqueta es demasiado larga para ese sistema de archivos.') }
$letraNueva = ([string]$q.letra).ToUpper()
if ($letraNueva -and $letraNueva -notmatch '^[D-Z]$') { $bloqueos.Add('La letra tiene que ser de la D a la Z.') }
elseif ($letraNueva -and (@(Get-Volume -ErrorAction SilentlyContinue | Where-Object { [string]$_.DriveLetter -eq $letraNueva }).Count -or (Get-PSDrive -Name $letraNueva -ErrorAction SilentlyContinue))) { $bloqueos.Add("La letra ${letraNueva}: ya está en uso.") }
$bytes = [int64]$q.bytes
$frase = 'APLICAR'; $escribir = $false

# Lo que no se borra ni se formatea nunca
function Test-Intocable {
    if ($p.esWindows) { $bloqueos.Add('Ahí está el Windows en marcha: no se borra ni se formatea.') }
    if ($p.esArranque -or ($p.clase -eq 'arranque' -and $d.esWindows) -or ($p.activa -and $d.esWindows)) { $bloqueos.Add('Es la partición de arranque de este equipo: sin ella no enciende.') }
    if ($p.esKit) { $bloqueos.Add('Ahí está el kit.') }
    if ($p.clase -eq 'reservada' -and $d.esWindows) { $bloqueos.Add('Es la partición reservada del disco de Windows: no se toca.') }
    if ($p.clase -eq 'extendida') { $bloqueos.Add('Es una partición extendida (contiene otras): usa Administración de discos.') }
}
$protegida = $p -and $p.clase -in 'arranque', 'reservada', 'recuperacion', 'fabricante', 'otra'

switch ($op) {
    'enlinea' {
        if (-not ($d.sinConexion -or $d.soloLectura)) { $bloqueos.Add('El disco ya está en línea y se puede escribir en él.') }
        $pasos.Add("Poner en línea y con permiso de escritura el $donde.")
        $avisos.Add('Si estaba sin conexión por tener la misma firma que otro disco (un clon), Windows le pondrá una nueva.')
    }
    'inicializar' {
        $estilo = if ($q.estilo -eq 'MBR') { 'MBR' } else { 'GPT' }
        if ($d.estilo -ne 'RAW') { $bloqueos.Add('Solo se inicializa un disco sin tabla de particiones (sin inicializar).') }
        if ($d.esWindows -or $d.esKit) { $bloqueos.Add('Ese disco no se puede inicializar.') }
        if ($estilo -eq 'MBR' -and $d.bytes -gt 2TB) { $bloqueos.Add('Con MBR no se aprovechan más de 2 TB: usa GPT.') }
        $pasos.Add("Crear una tabla de particiones $estilo en el $donde.")
        $avisos.Add('Si el disco tenía datos y Windows lo ve sin inicializar, no sigas: intenta antes recuperarlos (TestDisk).')
        $frase = "INICIALIZAR DISCO $($d.numero)"; $escribir = $true
    }
    'crear' {
        $dentro = [bool]$hueco.logico
        $tipo = [string]$q.tipo
        if (-not $tipo) { $tipo = if ($d.estilo -eq 'GPT') { 'datos' } elseif ($dentro) { 'logica' } else { 'primaria' } }
        $validos = if ($d.estilo -eq 'GPT') { 'datos', 'efi', 'recuperacion' } elseif ($dentro) { 'logica' } else { 'primaria', 'extendida' }
        if (@($validos) -cnotcontains $tipo) { if ($dentro) { $bloqueos.Add('En ese hueco solo caben unidades lógicas.') } else { $bloqueos.Add('Ese tipo no vale para este hueco.') }; Stop-Plan }
        $conLetra = $tipo -in 'datos', 'primaria', 'logica'
        if (-not $conLetra -and $letraNueva) { $bloqueos.Add('Ese tipo de partición no lleva letra.') }
        if ($tipo -eq 'efi') { $sistema = 'FAT32'; if (-not $etiqueta) { $etiqueta = 'SYSTEM' } } elseif ($tipo -eq 'recuperacion') { $sistema = 'NTFS'; if (-not $etiqueta) { $etiqueta = 'Recovery' } }
        if ($tipo -eq 'efi' -and $etiqueta.Length -gt 11) { $bloqueos.Add('La etiqueta es demasiado larga para ese sistema de archivos.') }
        $max = [int64]([math]::Floor(($hueco.offset + $hueco.bytes - [math]::Ceiling($hueco.offset / 1MB) * 1MB) / 1MB) * 1MB)
        if ($bytes -le 0 -or $bytes -gt $max) { if ($bytes -gt $hueco.bytes) { $bloqueos.Add("En ese hueco caben como mucho $(Format-GB $max).") }; $bytes = $max }
        $bytes = [int64]([math]::Floor($bytes / 1MB) * 1MB)
        $minimo = if ($tipo -eq 'efi') { 100MB } elseif ($tipo -eq 'recuperacion') { 300MB } else { 8MB }
        if ($bytes -lt $minimo) { $bloqueos.Add("La partición tiene que medir al menos $(Format-GB $minimo).") }
        if ($tipo -ne 'extendida' -and $sistema -eq 'FAT32' -and $bytes -gt 32GB) { $bloqueos.Add('Windows no formatea en FAT32 más de 32 GB: usa exFAT o NTFS.') }
        if ($d.estilo -eq 'MBR') {
            if ($tipo -eq 'extendida' -and @($d.particiones | Where-Object { $_.clase -eq 'extendida' }).Count) { $bloqueos.Add('Ya hay una partición extendida en este disco: solo puede haber una.') }
            if ($tipo -ne 'logica' -and @($d.particiones | Where-Object { -not $_.logica }).Count -ge 4) { $bloqueos.Add('Un disco MBR no admite más de cuatro particiones principales (la extendida cuenta como una).') }
        }
        if ($tipo -eq 'efi') {
            if ($bytes -lt 260MB) { $avisos.Add('En discos con sectores de 4 KB la partición EFI necesita al menos 260 MB.') }
            if (@($d.particiones | Where-Object { $_.clase -eq 'arranque' }).Count) { $avisos.Add('Este disco ya tiene una partición EFI.') }
            $avisos.Add('Se crea vacía: sin los archivos de arranque (bcdboot) no arranca nada.')
        }
        if ($tipo -eq 'recuperacion') { $avisos.Add('Se crea vacía: no instala el entorno de recuperación de Windows (para eso, «reagentc»).') }
        if ($tipo -eq 'extendida') { $avisos.Add('Esta app no borra particiones extendidas: para quitarla, usa Administración de discos.') }
        $clase = @{ datos = 'de datos'; efi = 'EFI'; recuperacion = 'de recuperación'; primaria = 'principal'; extendida = 'extendida'; logica = 'lógica' }[$tipo]
        $pasos.Add("Crear una partición $clase de $(Format-GB $bytes) en el $donde.")
        if ($tipo -eq 'extendida') { $pasos.Add('No se formatea: dentro de ella se crean después las unidades lógicas.') }
        elseif ($conLetra) { $pasos.Add("Formatearla en $sistema$(if ($etiqueta) { " con la etiqueta «$etiqueta»" })$(if ($letraNueva) { " y darle la letra ${letraNueva}:" } else { ' y darle la primera letra libre' }).") }
        else { $pasos.Add("Formatearla en $sistema$(if ($tipo -eq 'recuperacion') { ', marcarla como recuperación' }) y dejarla sin letra.") }
    }
    'formatear' {
        Test-Intocable
        if ($protegida -and -not $q.forzar) { $bloqueos.Add('Es una partición protegida (arranque, recuperación o del fabricante). Marca «Sé lo que es» si de verdad quieres formatearla.') }
        if ($sistema -eq 'FAT32' -and $p.bytes -gt 32GB) { $bloqueos.Add('Windows no formatea en FAT32 más de 32 GB: usa exFAT o NTFS.') }
        $pasos.Add("Formatear en $sistema la $donde. Se pierde todo su contenido.")
        $frase = "BORRAR DISCO $($d.numero) PARTICION $($p.numero)"; $escribir = $true
    }
    'borrar' {
        Test-Intocable
        if ($protegida -and -not $q.forzar) { $bloqueos.Add('Es una partición protegida (arranque, recuperación o del fabricante). Marca «Sé lo que es» si de verdad quieres borrarla.') }
        if ($p.clase -eq 'recuperacion') { $avisos.Add('Si es la partición de recuperación de este Windows, te quedarás sin las herramientas de reparación hasta volver a crearla.') }
        $pasos.Add("Borrar la $donde. Se pierde todo su contenido.")
        $frase = "BORRAR DISCO $($d.numero) PARTICION $($p.numero)"; $escribir = $true
    }
    'letra' {
        if ($p.esWindows -or $p.esArranque -or $p.esKit) { $bloqueos.Add('No se cambia la letra de Windows, del arranque ni del kit.') }
        if ($p.clase -in 'reservada', 'extendida') { $bloqueos.Add('Esa partición no puede tener letra.') }
        if (-not $letraNueva -and -not $p.letra) { $bloqueos.Add('Elige una letra.') }
        if ($letraNueva) { $pasos.Add("Dar la letra ${letraNueva}: a la $donde.") } else { $pasos.Add("Quitar la letra a la $donde (los datos no se tocan).") }
        if ($p.letra) { $avisos.Add("Los accesos directos y programas que apunten a $($p.letra):\ dejarán de encontrarla.") }
    }
    'comprobar' {
        if (-not $p.letra -or $p.sistema -notin 'NTFS', 'FAT32', 'exFAT') { $bloqueos.Add('Solo se comprueban unidades con letra en NTFS, FAT32 o exFAT.') }
        $pasos.Add("Buscar errores en el sistema de archivos de la $donde. Solo lee: no repara ni borra nada.")
    }
    'activa' {
        if ($d.estilo -ne 'MBR') { $bloqueos.Add('Solo los discos MBR tienen partición activa. En GPT el arranque lo decide la partición EFI.') }
        if ($d.esWindows) { $bloqueos.Add('Es el disco con el que arranca este equipo: cambiar la partición activa puede dejarlo sin encender. Hazlo desde otro Windows o desde un arranque externo.') }
        if ($p.clase -in 'extendida', 'reservada') { $bloqueos.Add('Esa partición no puede ser la activa.') }
        if ($p.activa) { $bloqueos.Add('Ya es la partición activa.') }
        $pasos.Add("Marcar como activa la $donde (las demás dejan de estarlo).")
        $frase = "ACTIVAR DISCO $($d.numero) PARTICION $($p.numero)"; $escribir = $true
    }
    { $_ -in 'ampliar', 'encoger' } {
        if ($p.sistema -ne 'NTFS' -or $null -eq $p.maximo) { $bloqueos.Add('Con Windows en marcha solo se cambia el tamaño de particiones NTFS.') }
        else {
            $bytes = [int64]([math]::Floor($bytes / 1MB) * 1MB)
            if ($op -eq 'ampliar') {
                if ($bytes -le 0) { $bytes = $p.maximo }
                if ($p.maximo - $p.bytes -lt 1MB) { $bloqueos.Add('No hay espacio sin asignar justo detrás de la partición. Si lo que hay en medio es la de recuperación, usa «Apartar la recuperación».') }
                elseif ($bytes -le $p.bytes -or $bytes -gt $p.maximo) { $bloqueos.Add("El tamaño nuevo tiene que estar entre $(Format-GB $p.bytes) y $(Format-GB $p.maximo).") }
            } else {
                if ($bytes -le 0 -or $bytes -ge $p.bytes) { $bloqueos.Add('Di a qué tamaño quieres dejarla (menor que el actual).') }
                elseif ($bytes -lt $p.minimo -and -not ($q.sinHibernacion -or $q.sinPuntos)) { $bloqueos.Add("Ahora Windows no deja bajar de $(Format-GB $p.minimo). Puedes probar quitando la hibernación y los puntos de restauración.") }
                if ($q.sinHibernacion -and $p.esWindows) { $pasos.Add('Quitar la hibernación un momento (se vuelve a activar al terminar).') }
                if ($q.sinPuntos -and -not $p.letra) { $bloqueos.Add('Sin letra no se pueden borrar sus puntos de restauración: desmarca esa casilla.') }
                if ($q.sinPuntos) { $pasos.Add("Borrar los puntos de restauración e instantáneas de $($p.letra):. No se pueden recuperar."); $frase = "BORRAR PUNTOS $($p.letra)"; $escribir = $true }
            }
            $pasos.Add("Dejar la $donde en $(Format-GB $bytes).")
        }
    }
    'recuperacion' {
        $vieja = @($d.particiones | Where-Object { $_.offset -ge $p.offset + $p.bytes } | Sort-Object offset)[0]
        if ($d.estilo -ne 'GPT') { $bloqueos.Add('Solo en discos GPT.') }
        if (-not $p.esWindows -or $p.sistema -ne 'NTFS') { $bloqueos.Add('Se usa sobre la partición del Windows en marcha.') }
        if (-not $vieja -or $vieja.clase -ne 'recuperacion') { $bloqueos.Add('Justo detrás no hay una partición de recuperación: no es este el caso.') }
        elseif (-not @($d.huecos | Where-Object { $_.offset -ge $vieja.offset + $vieja.bytes -and $_.offset - ($vieja.offset + $vieja.bytes) -lt 8MB }).Count) { $bloqueos.Add('Detrás de la recuperación no hay espacio sin asignar: no hay nada que ganar.') }
        if ($bl -and [string]$bl.ProtectionStatus -eq 'On') { $pasos.Add('Suspender BitLocker hasta el próximo reinicio (se reactiva solo).') }
        $pasos.Add('Desactivar el entorno de recuperación de Windows (reagentc /disable).')
        $pasos.Add("Borrar la partición de recuperación$(if ($vieja) { " ($(Format-GB $vieja.bytes))" }).")
        $pasos.Add("Ampliar la $donde con el espacio libre, dejando sitio al final.")
        $pasos.Add('Crear otra vez la partición de recuperación al final y activar la recuperación (reagentc /enable).')
        $avisos.Add('Si esa partición es la restauración de fábrica del fabricante, desaparece: la que se crea nueva es la de Windows.')
        $avisos.Add('Haz copia de lo importante antes. No apagues el equipo mientras dura.')
        $frase = 'MOVER RECUPERACION'; $escribir = $true
    }
}
if ($bloqueos.Count) { Stop-Plan }
Send-Part @{ t = 'plan'; op = $op; pasos = @($pasos.ToArray()); avisos = @($avisos.ToArray()); bloqueos = @(); frase = $frase; escribir = $escribir }
foreach ($x in $pasos) { Write-Output "  $($E.Info) $x" }
foreach ($x in $avisos) { Write-Output "  $($E.Aviso) $x" }
if (-not $Ejecutar -or $SoloAnalizar) { Exit-Kit 'Ok' 'Solo es el plan: no se ha cambiado nada.' }
if ($Confirmo -cne $frase) { Exit-Kit 'Cancelado' 'La confirmación no coincide: no se ha cambiado nada.' }

# ---------------------------------------------------------------- Ejecución
$dir = Join-Path (Get-BaseTrabajo) 'Respaldo\Particiones'
try {
    New-Item -ItemType Directory -Force $dir -ErrorAction Stop | Out-Null
    $copia = Join-Path $dir ('{0}_{1}_disco{2}.json' -f (Get-Date -Format 'yyyyMMdd_HHmmss'), ($env:COMPUTERNAME -replace '[^\w\-]', '_'), $d.numero)
    Write-JsonAtomico $copia ([pscustomobject]@{ equipo = $env:COMPUTERNAME; fecha = (Get-Date).ToString('s'); pedido = $q; disco = $d; particiones = @(Get-Partition -DiskNumber $d.numero -ErrorAction SilentlyContinue | Select-Object PartitionNumber, DriveLetter, Offset, Size, GptType, MbrType, Guid, IsActive) })
    if (-not (Test-Path -LiteralPath $copia)) { throw 'no se ha escrito' }
} catch { Exit-Kit 'Error' "No se puede anotar cómo está el disco antes de cambiarlo ($($_.Exception.Message)): no se hace nada." }
Write-Output "  $($E.Info) Tabla de particiones anotada en $copia"
Write-Log "Particiones: EJECUTAR $op en disco $($d.numero) (offset $($q.offset))"

function Invoke-DiskPart([string[]]$ordenes, [string]$que) {
    $f = Join-Path $env:TEMP ('nit_dp_{0}.txt' -f [guid]::NewGuid().ToString('N'))
    Set-Content -LiteralPath $f -Value $ordenes -Encoding ASCII
    try { $r = Invoke-Proceso 'diskpart.exe' "/s `"$f`"" 300 $que } finally { Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue }
    if ($r.Codigo -ne 0) { throw "$que falló (diskpart código $($r.Codigo))" }
}
# Se relee justo antes de tocarla: el número tiene que seguir siendo el de la partición elegida
function Confirm-Particion($num, [int64]$posicion) {
    $ahora = Get-Partition -DiskNumber $d.numero -PartitionNumber $num -ErrorAction Stop
    if ([int64]$ahora.Offset -ne $posicion) { throw 'La partición ha cambiado de número mientras tanto: no se cambia nada.' }
}
function Remove-Particion($num, [bool]$protegida, [int64]$posicion) {
    Confirm-Particion $num $posicion
    try { Remove-Partition -DiskNumber $d.numero -PartitionNumber $num -Confirm:$false -ErrorAction Stop }
    catch { if (-not $protegida) { throw }; Invoke-DiskPart "select disk $($d.numero)", "select partition $num", 'delete partition override' 'Borrar la partición protegida' }   # lo que los cmdlets no dejan, diskpart sí
}
function Format-Nueva($num) {
    $o = @{ FileSystem = $sistema; Confirm = $false; Force = $true; ErrorAction = 'Stop' }; if ($etiqueta) { $o.NewFileSystemLabel = $etiqueta }
    [void](Get-Partition -DiskNumber $d.numero -PartitionNumber $num | Format-Volume @o)
}
$notas = New-Object Collections.Generic.List[string]   # lo que ha salido bien a medias y hay que contar
try {
    if ($p) { Confirm-Particion $p.numero $p.offset }
    switch ($op) {
        'enlinea' { if ($d.sinConexion) { Set-Disk -Number $d.numero -IsOffline $false -ErrorAction Stop }; if ((Get-Disk -Number $d.numero).IsReadOnly) { Set-Disk -Number $d.numero -IsReadOnly $false -ErrorAction Stop } }
        'inicializar' { Initialize-Disk -Number $d.numero -PartitionStyle $estilo -ErrorAction Stop }
        'crear' {
            $inicio = [int64]([math]::Ceiling($hueco.offset / 1MB) * 1MB)
            if ($tipo -eq 'extendida') { [void](New-Partition -DiskNumber $d.numero -Offset $inicio -Size $bytes -MbrType Extended -ErrorAction Stop) }
            else {
                if ($tipo -eq 'logica') {
                    # Los cmdlets no dejan pedir una unidad lógica; diskpart sí (el inicio en KB y el tamaño en MB)
                    Invoke-DiskPart "select disk $($d.numero)", "create partition logical size=$([int64]($bytes / 1MB)) offset=$([int64]($inicio / 1KB))" 'Crear la unidad lógica'
                    Start-Sleep -Seconds 1
                    # Solo se formatea una partición que antes no estaba y que cae dentro del hueco elegido: nunca la extendida ni otra de las de antes
                    $antes = @($d.particiones | ForEach-Object { [int64]$_.offset })
                    $n = @(Get-Partition -DiskNumber $d.numero -ErrorAction Stop | Where-Object { $antes -notcontains [int64]$_.Offset -and [int64]$_.Offset -ge $hueco.offset - 1MB -and [int64]$_.Offset -lt $hueco.offset + $hueco.bytes })[0]
                    if (-not $n) { throw 'diskpart ha terminado, pero la unidad lógica no aparece en el hueco elegido: no se formatea nada. Vuelve a leer los discos y compruébalo.' }
                    if ($letraNueva) { Set-Partition -DiskNumber $d.numero -PartitionNumber $n.PartitionNumber -NewDriveLetter ([char]$letraNueva) -ErrorAction Stop }
                    elseif (-not $n.DriveLetter) { Add-PartitionAccessPath -DiskNumber $d.numero -PartitionNumber $n.PartitionNumber -AssignDriveLetter -ErrorAction Stop }
                } else {
                    $o = @{ DiskNumber = $d.numero; Offset = $inicio; Size = $bytes; ErrorAction = 'Stop' }
                    if ($tipo -eq 'efi') { $o.GptType = $ESP } elseif ($tipo -eq 'recuperacion') { $o.GptType = $REC }
                    # La EFI y la recuperación llevan letra solo mientras se formatean
                    if ($letraNueva) { $o.DriveLetter = [char]$letraNueva } else { $o.AssignDriveLetter = $true }
                    $n = New-Partition @o
                    Start-Sleep -Seconds 1
                }
                try { Format-Nueva $n.PartitionNumber } catch { throw "La partición se ha creado pero no se ha podido formatear: $($_.Exception.Message)" }
                if (-not $conLetra) {
                    $puesta = [string](Get-Partition -DiskNumber $d.numero -PartitionNumber $n.PartitionNumber -ErrorAction Stop).DriveLetter
                    if ($tipo -eq 'recuperacion') { Invoke-DiskPart "select disk $($d.numero)", "select partition $($n.PartitionNumber)", 'gpt attributes=0x8000000000000001' 'Marcar la partición de recuperación' }
                    if ($puesta.Trim([char]0, ' ')) { try { Remove-PartitionAccessPath -DiskNumber $d.numero -PartitionNumber $n.PartitionNumber -AccessPath "${puesta}:\" -ErrorAction Stop } catch { $notas.Add("La partición está creada, pero se ha quedado con la letra ${puesta}:.") } }
                }
            }
        }
        'formatear' { Format-Nueva $p.numero }
        'comprobar' {
            # El resultado es un valor fijo (NoErrorsFound…), no un texto traducido
            $r = "$(Repair-Volume -DriveLetter ([char]$p.letra) -Scan -ErrorAction Stop)"
            if ($r -ne 'NoErrorsFound') { $notas.Add("La comprobación de $($p.letra): ha devuelto «$r». Copia lo importante y pasa «chkdsk $($p.letra): /f» antes de cambiar nada.") }
        }
        'borrar' { Remove-Particion $p.numero $protegida $p.offset }
        'letra' {
            if ($letraNueva) { Set-Partition -DiskNumber $d.numero -PartitionNumber $p.numero -NewDriveLetter ([char]$letraNueva) -ErrorAction Stop }
            else { Remove-PartitionAccessPath -DiskNumber $d.numero -PartitionNumber $p.numero -AccessPath "$($p.letra):\" -ErrorAction Stop }
        }
        'activa' { Set-Partition -DiskNumber $d.numero -PartitionNumber $p.numero -IsActive $true -ErrorAction Stop }
        'ampliar' { Resize-Partition -DiskNumber $d.numero -PartitionNumber $p.numero -Size $bytes -ErrorAction Stop }
        'encoger' {
            $hib = $false
            try {
                if ($q.sinHibernacion -and $p.esWindows -and (Test-Path -LiteralPath "$($p.letra):\hiberfil.sys")) {
                    & powercfg.exe /hibernate off | Out-Null; if ($LASTEXITCODE -ne 0) { throw "No se pudo quitar la hibernación (código $LASTEXITCODE)" }; $hib = $true; Write-Output "  $($E.Info) Hibernación quitada."
                }
                # Los puntos de restauración no vuelven: solo se borran si sin ellos Windows todavía no deja llegar al tamaño pedido
                if ($q.sinPuntos -and $bytes -lt (Get-PartitionSupportedSize -DiskNumber $d.numero -PartitionNumber $p.numero -ErrorAction Stop).SizeMin) {
                    & vssadmin.exe delete shadows "/for=$($p.letra):" /all /quiet | Out-Null
                    if ($LASTEXITCODE -eq 0) { Write-Output "  $($E.Info) Instantáneas de $($p.letra): borradas." }
                    else { Write-Output "  $($E.Aviso) vssadmin no ha borrado nada en $($p.letra): (código $LASTEXITCODE); puede que no hubiera instantáneas." }
                }
                $s = Get-PartitionSupportedSize -DiskNumber $d.numero -PartitionNumber $p.numero -ErrorAction Stop
                if ($bytes -lt $s.SizeMin) { throw "Windows sigue sin dejar bajar de $(Format-GB $s.SizeMin) (suele ser el archivo de paginación u otros archivos fijos). Para ir más abajo: GParted Live." }
                Resize-Partition -DiskNumber $d.numero -PartitionNumber $p.numero -Size $bytes -ErrorAction Stop
            } finally { if ($hib) { & powercfg.exe /hibernate on | Out-Null; if ($LASTEXITCODE -eq 0) { Write-Output "  $($E.Info) Hibernación activada otra vez." } else { $notas.Add('No se pudo volver a activar la hibernación: «powercfg /hibernate on».'); Write-Output "  $($E.Aviso) $($notas[-1])" } } }
        }
        'recuperacion' {
            $re = Join-Path $env:SystemRoot 'System32\reagentc.exe'
            # Cambiar la tabla y el entorno de recuperación puede hacer que el siguiente arranque pida la clave de 48 dígitos
            if ($bl -and [string]$bl.ProtectionStatus -eq 'On') { Suspend-BitLocker -MountPoint "$($p.letra):" -RebootCount 1 -ErrorAction Stop | Out-Null; Write-Output "  $($E.Info) BitLocker suspendido hasta el próximo reinicio." }
            & $re /disable | Out-Null; if ($LASTEXITCODE -ne 0) { throw "No se pudo desactivar la recuperación (reagentc código $LASTEXITCODE). No se ha tocado ninguna partición." }
            $hecho = $false; $activada = $false
            $reserva = [int64]([math]::Ceiling([math]::Max($vieja.bytes, 1GB) / 1MB) * 1MB)   # mínimo 1 GB: las actualizaciones de la recuperación piden sitio
            try {
                # Al desactivar, Windows trae Winre.wim a su carpeta. Si no está ahí, la partición puede tener la única copia
                if (-not (Test-Path -LiteralPath "$($p.letra):\Windows\System32\Recovery\Winre.wim")) { throw 'No encuentro Winre.wim dentro de Windows: la única copia puede estar en la partición de recuperación. No se borra nada.' }
                Remove-Particion $vieja.numero $true $vieja.offset
                $s = Get-PartitionSupportedSize -DiskNumber $d.numero -PartitionNumber $p.numero -ErrorAction Stop
                $nuevo = [int64]([math]::Floor(($s.SizeMax - $reserva) / 1MB) * 1MB)
                if ($nuevo -gt $p.bytes) { Resize-Partition -DiskNumber $d.numero -PartitionNumber $p.numero -Size $nuevo -ErrorAction Stop; Write-Output "  $($E.OK) Windows ampliado a $(Format-GB $nuevo)." }
                else { Write-Output "  $($E.Aviso) No hay espacio que ganar: solo se vuelve a crear la recuperación." }
            } finally {
                # Pase lo que pase, se intenta dejar otra vez una partición de recuperación y la recuperación activada
                try {
                    $ahora = @(Get-Partition -DiskNumber $d.numero -ErrorAction Stop)
                    # Solo se crea otra si la vieja ya no está (otra recuperación que hubiera más atrás no cuenta)
                    if (-not @($ahora | Where-Object { [int64]$_.Offset -eq $vieja.offset -and ([string]$_.GptType).ToLower() -eq $REC }).Count) {
                        # Al final del hueco que queda detrás de Windows y nunca mayor que la reserva, aunque la ampliación haya fallado
                        $w = $ahora | Where-Object { [int64]$_.Offset -eq $p.offset }
                        $inicio = [int64]$w.Offset + [int64]$w.Size
                        $limite = @(@($ahora | Where-Object { [int64]$_.Offset -ge $inicio } | ForEach-Object { [int64]$_.Offset }) + ([int64]$d.bytes - 1MB) | Sort-Object)[0]
                        $tam = [int64]([math]::Floor([math]::Min([int64]$reserva, [int64]($limite - $inicio)) / 1MB) * 1MB)
                        $n = New-Partition -DiskNumber $d.numero -Offset ([int64]([math]::Floor(($limite - $tam) / 1MB) * 1MB)) -Size $tam -GptType $REC -ErrorAction Stop
                        [void](Get-Partition -DiskNumber $d.numero -PartitionNumber $n.PartitionNumber | Format-Volume -FileSystem NTFS -NewFileSystemLabel 'Recovery' -Confirm:$false -Force -ErrorAction Stop)
                        Invoke-DiskPart "select disk $($d.numero)", "select partition $($n.PartitionNumber)", 'gpt attributes=0x8000000000000001' 'Marcar la partición de recuperación'
                    }
                    $hecho = $true
                } catch { Write-Output "  $($E.Aviso) No se pudo volver a crear la partición de recuperación: $($_.Exception.Message)" }
                & $re /enable | Out-Null
                $activada = $LASTEXITCODE -eq 0
                if (-not $activada) { Write-Output "  $($E.Aviso) La recuperación ha quedado desactivada (reagentc código $LASTEXITCODE). Ejecuta «reagentc /enable» y comprueba con «reagentc /info»." } elseif ($hecho) { Write-Output "  $($E.OK) Recuperación activada." }
            }
            # Nunca «Hecho» si el equipo se queda sin recuperación
            if (-not $hecho) { throw 'No se pudo volver a crear la partición de recuperación. Mira el registro.' }
            if (-not $activada) { throw 'La recuperación ha quedado desactivada: ejecuta «reagentc /enable» y comprueba con «reagentc /info».' }
        }
    }
} catch {
    Send-Part @{ t = 'fin'; ok = $false; mensaje = $_.Exception.Message }
    Write-Log "Particiones: fallo en ${op}: $($_.Exception.Message)" 'ERROR'
    Exit-Kit 'Error' $_.Exception.Message
}
$mensaje = if ($notas.Count) { $notas -join ' ' } else { 'Hecho.' }
Send-Part @{ t = 'fin'; ok = $true; mensaje = $mensaje }
Write-Log "Particiones: $op terminado en disco $($d.numero)"
Exit-Kit 'Ok' 'Hecho.'
