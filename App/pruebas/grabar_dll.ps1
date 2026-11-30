# La clase que escribe los pendrives (Scripts\Recursos\Nit.Grabador.cs), probada sobre ARCHIVOS: no toca ningún disco.
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { }
$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$tmp = Join-Path $env:TEMP "Nitrit0_PruebaDll_$PID"
New-Item -ItemType Directory -Force $tmp | Out-Null
$script:fallos = 0
function Assert([bool]$ok, [string]$que) { if ($ok) { Write-Output "ok  $que" } else { $script:fallos++; Write-Output "MAL $que" } }

try {
    Add-Type -Path (Join-Path $repo 'Scripts\Recursos\Nit.Grabador.cs')
    [Threading.Thread]::CurrentThread.CurrentCulture = [Globalization.CultureInfo]'es-ES'   # con coma decimal: el avance debe salir con punto
    $M = 1MB
    function New-Basura([string]$ruta, [long]$tam, [int]$semilla) { $b = New-Object byte[] $tam; (New-Object Random $semilla).NextBytes($b); [IO.File]::WriteAllBytes($ruta, $b) }
    function Invoke-Grabar($destino, $imagen, [string[]]$volumenes = @()) {
        $viejo = [Console]::Out; $w = New-Object IO.StringWriter; [Console]::SetOut($w); $err = ''
        try { [Nit.Grabador]::Grabar($destino, $imagen, $volumenes, $true) } catch { $err = $_.Exception.GetBaseException().Message } finally { [Console]::SetOut($viejo) }
        @{ Error = $err; Lineas = @($w.ToString() -split "`r?`n" | Where-Object { $_ }) }
    }
    function Rango([byte[]]$b, [long]$desde, [long]$n) { $r = New-Object byte[] $n; [Array]::Copy($b, $desde, $r, 0, $n); [Convert]::ToBase64String($r) }
    $ceros = [Convert]::ToBase64String((New-Object byte[] $M))

    foreach ($tamImg in (9 * $M + 123), 700001) {
        $img = "$tmp\imagen.img"; $dst = "$tmp\disco.bin"
        New-Basura $img $tamImg 1; New-Basura $dst (16 * $M) 2
        $r = Invoke-Grabar $dst $img
        $a = [IO.File]::ReadAllBytes($img); $d = [IO.File]::ReadAllBytes($dst)
        Assert (-not $r.Error -and $d.Length -eq 16 * $M -and (Rango $d 0 $tamImg) -eq (Rango $a 0 $tamImg)) "imagen de $tamImg bytes grabada idéntica $($r.Error)"
        Assert ((Rango $d (15 * $M) $M) -eq $ceros) 'el último MiB queda a cero (tabla GPT de respaldo)'
        $mal = @($r.Lineas | Where-Object { $_ -cnotmatch '^##USB##(limpiar|cuerpo|inicio|comprobar) \d{1,3}\.\d$' })
        Assert ($r.Lineas.Count -gt 0 -and -not $mal.Count) "todas las líneas de avance tienen el formato, con punto decimal: $($mal -join ' / ')"
        $orden = ($r.Lineas | ForEach-Object { ($_ -replace '^##USB##', '') -replace ' .*$', '' } | Get-Unique) -join ','
        $espera = if ($tamImg -gt $M) { 'limpiar,cuerpo,inicio,comprobar' } else { 'limpiar,inicio,comprobar' }
        Assert ($orden -eq $espera) "orden de escritura: $orden"
        Assert ($r.Lineas[-1] -eq '##USB##comprobar 100.0') "la comprobación acaba en 100.0: $($r.Lineas[-1])"
    }

    New-Basura "$tmp\grande.img" (3 * $M) 3; New-Basura "$tmp\chico.bin" (2 * $M) 4; $antes = (Get-FileHash "$tmp\chico.bin").Hash
    $r = Invoke-Grabar "$tmp\chico.bin" "$tmp\grande.img"
    Assert ($r.Error -match 'no cabe' -and (Get-FileHash "$tmp\chico.bin").Hash -eq $antes) "una imagen que no cabe no cambia nada: $($r.Error)"
    New-Basura "$tmp\disco.bin" (8 * $M) 5; $antes = (Get-FileHash "$tmp\disco.bin").Hash
    $r = Invoke-Grabar "$tmp\disco.bin" "$tmp\grande.img" @('\\?\Volume{00000000-0000-0000-0000-000000000000}\')
    Assert ($r.Error -match 'volumen' -and (Get-FileHash "$tmp\disco.bin").Hash -eq $antes) "si un volumen no se puede bloquear, no se escribe: $($r.Error)"
    $r = Invoke-Grabar "$tmp\no existe\x.bin" "$tmp\grande.img"
    Assert ($r.Error -match 'no se puede abrir') "un destino que no se abre da un motivo legible: $($r.Error)"
} finally { if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force } }
if ($script:fallos) { Write-Output "$($script:fallos) comprobación(es) mal"; exit 1 }
Write-Output 'Todo bien'
exit 0
