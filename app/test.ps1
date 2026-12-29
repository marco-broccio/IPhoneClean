# Prove di copia e verifica su file locali (stesso percorso di codice del telefono).
# I file di prova restano in %TEMP%: questo progetto non cancella nulla.
$ErrorActionPreference = 'Stop'
Add-Type -Path (Join-Path $PSScriptRoot 'trasferimento.cs')

$script:errori = 0
function Test-Equal($Nome, $Atteso, $Ottenuto) {
    if ($Atteso -ne $Ottenuto) { Write-Host "FALLITO $Nome : atteso '$Atteso', ottenuto '$Ottenuto'"; $script:errori++ }
    else { Write-Host "ok  $Nome" }
}

$base = Join-Path $env:TEMP ('iPhoneClean-test-' + [guid]::NewGuid().ToString('N'))
$telefono = New-Item -ItemType Directory (Join-Path $base 'telefono')
$dest = Join-Path $base 'copie'
$contenuto = New-Object byte[] (5MB)
(New-Object Random 1).NextBytes($contenuto)
[IO.File]::WriteAllBytes("$telefono\IMG_1.MOV", $contenuto)
$data = [datetime]'2026-03-14T12:00:00'
$voce = (New-Object -ComObject Shell.Application).NameSpace($telefono.FullName).ParseName('IMG_1.MOV')

function Invoke-Copy([long]$Byte = 5MB) {
    $c = New-Object Copia $voce, 'IMG_1.MOV', $Byte, $data, $dest
    try { while ($c.Fase -ne 'fatto') { $c.Avanza(1MB) } } finally { $c.Dispose() }
    return $c
}

$prima = Invoke-Copy
$atteso = Join-Path $dest '2026\03\IMG_1.MOV'
Test-Equal 'percorso anno/mese' $atteso $prima.Finale
Test-Equal 'contenuto identico' (Get-FileHash "$telefono\IMG_1.MOV").Hash (Get-FileHash $atteso).Hash
Test-Equal 'data conservata' $data (Get-Item $atteso).LastWriteTime

$seconda = Invoke-Copy
Test-Equal 'gia presente' $true $seconda.GiaPresente
Test-Equal 'nessun file in piu' 1 @(Get-ChildItem (Split-Path $atteso)).Count

[IO.File]::WriteAllBytes($atteso, (New-Object byte[] (5MB)))
$terza = Invoke-Copy
Test-Equal 'non sovrascrive' (Join-Path $dest '2026\03\IMG_1 (2).MOV') $terza.Finale
Test-Equal 'vecchio intatto' 0 ([IO.File]::ReadAllBytes($atteso) | Measure-Object -Maximum).Maximum

$quarta = Invoke-Copy
Test-Equal 'riconosce la copia numerata' $true $quarta.GiaPresente
Test-Equal 'niente (3)' 2 @(Get-ChildItem (Split-Path $atteso)).Count

$dest = Join-Path $base 'interrotta'
$fallita = $false
try { Invoke-Copy (6MB) | Out-Null } catch { $fallita = $true }
Test-Equal 'lettura incompleta segnalata' $true $fallita
Test-Equal 'resta solo il parziale' 'IMG_1.MOV.parziale' (@(Get-ChildItem (Join-Path $dest '2026\03')).Name -join ',')

if ($script:errori) { exit 1 }
