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

# Eliminazione: solo su un file di prova creato qui.
Add-Type -Path (Join-Path $PSScriptRoot 'eliminazione.cs')
[IO.File]::WriteAllText("$telefono\DA_ELIMINARE.txt", 'prova')
$cavia = (New-Object -ComObject Shell.Application).NameSpace($telefono.FullName).ParseName('DA_ELIMINARE.txt')
Test-Equal 'eliminazione riuscita' $true ([Eliminazione]::Elimina($cavia))
Test-Equal 'il file non esiste piu' $false (Test-Path "$telefono\DA_ELIMINARE.txt")
Test-Equal 'gli altri restano' $true (Test-Path "$telefono\IMG_1.MOV")

# Aggiornamento: un "rilascio" finto, fatto di file locali.
$prova = Join-Path $env:TEMP ('iPhoneClean-agg-' + [guid]::NewGuid().ToString('N'))
$installata = "$prova\installata"; $nuovo = "$prova\pacchetto"
foreach ($c in $installata, $nuovo) { New-Item -ItemType Directory -Force "$c\app" | Out-Null; Set-Content "$c\app\server.ps1" '# prova' }
Set-Content "$installata\app\versione.txt" '1.0.0'
Set-Content "$nuovo\app\versione.txt" '1.2.0'
Set-Content "$nuovo\app\aggiorna.ps1" '# prova'
Compress-Archive -Path "$nuovo\app" -DestinationPath "$prova\IPhoneClean.zip"
function Publish-Fake([string]$Impronta) {
    $asset = @{ name = 'IPhoneClean.zip'; digest = "sha256:$Impronta"; browser_download_url = ([uri]"$prova\IPhoneClean.zip").AbsoluteUri }
    Set-Content "$prova\ultima.json" (ConvertTo-Json @{ tag_name = 'v1.2.0'; assets = @($asset) } -Depth 4)
}
function Get-Launched { & (Join-Path $PSScriptRoot 'aggiorna.ps1') -Radice $installata -Api ([uri]"$prova\ultima.json").AbsoluteUri -SoloControllo }
# Windows puo' restituire il percorso breve o lungo di %TEMP%: si confronta la parte dopo la cartella di prova.
function Get-Tail([string]$Percorso) { $Percorso -replace '^.*\\iPhoneClean-agg-[0-9a-f]+\\', '' }
Publish-Fake ('0' * 64)
Test-Equal 'impronta sbagliata: resta la vecchia' 'installata\app\server.ps1' (Get-Tail (Get-Launched))
Start-Sleep 1
Publish-Fake (Get-FileHash "$prova\IPhoneClean.zip").Hash
Test-Equal 'apre la versione nuova' 'installata\versioni\1.2.0\app\server.ps1' (Get-Tail (Get-Launched))
Test-Equal 'la vecchia non viene toccata' '1.0.0' (Get-Content "$installata\app\versione.txt")
$senzaRete = & (Join-Path $PSScriptRoot 'aggiorna.ps1') -Radice $installata -Api ([uri]"$prova\manca.json").AbsoluteUri -SoloControllo
Test-Equal 'senza rete apre quella che ha' 'installata\versioni\1.2.0\app\server.ps1' (Get-Tail $senzaRete)

# Installatore: si compila col compilatore di Windows e si prova in una cartella di prova.
function Invoke-Setup([string]$Versione) {
    $exe = "$prova\Installa-$Versione.exe"
    & (Join-Path $PSScriptRoot '..\installa\crea.ps1') -Zip "$prova\IPhoneClean.zip" -Versione $Versione -Uscita $exe
    return (Start-Process $exe -ArgumentList "`"/prova:$prova\programmi`"" -Wait -PassThru).ExitCode
}
Test-Equal 'installa' 0 (Invoke-Setup '1.2.0')
Test-Equal 'file installati' '1.2.0' (Get-Content "$prova\programmi\app\versione.txt")
Set-Content "$prova\programmi\app\versione.txt" '1.0.0'
Test-Equal 'reinstalla sopra' 0 (Invoke-Setup '1.2.0')
Test-Equal 'non sovrascrive l''installata' '1.0.0' (Get-Content "$prova\programmi\app\versione.txt")
Test-Equal 'aggiunge la versione accanto' '1.2.0' (Get-Content "$prova\programmi\versioni\1.2.0\app\versione.txt")

if ($script:errori) { exit 1 }
