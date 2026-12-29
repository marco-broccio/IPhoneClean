# Avvio di IPhoneClean: controlla se su GitHub c'e' una versione nuova, poi apre la piu' recente.
# Ogni versione va in una sua cartella, versioni\X.Y.Z: non sovrascrive e non cancella nulla.
# Senza rete, o se qualcosa va storto, si apre la versione che c'e' gia'.
param(
    [string]$Radice = (Split-Path $PSScriptRoot),
    [string]$Api = 'https://api.github.com/repos/marco-broccio/IPhoneClean/releases/latest',
    [switch]$SoloControllo  # non avvia l'app: scrive il percorso del server da avviare
)
$ErrorActionPreference = 'Stop'
$versioni = Join-Path $Radice 'versioni'

function Get-Installed {
    $cartelle = @($Radice)
    if (Test-Path -LiteralPath $versioni) { $cartelle += @(Get-ChildItem -LiteralPath $versioni -Directory | ForEach-Object { $_.FullName }) }
    $migliore = $null
    foreach ($c in $cartelle) {
        $file = Join-Path $c 'app\versione.txt'
        if (-not (Test-Path -LiteralPath $file) -or -not (Test-Path -LiteralPath (Join-Path $c 'app\server.ps1'))) { continue }
        $v = $null
        if (-not [version]::TryParse((Get-Content -LiteralPath $file -TotalCount 1).Trim(), [ref]$v)) { continue }
        if (-not $migliore -or $v -gt $migliore.versione) { $migliore = @{ versione = $v; cartella = $c } }
    }
    return $migliore
}

function Save-Url([string]$Url, [string]$File) {
    $richiesta = [Net.WebRequest]::Create($Url)
    $richiesta.Timeout = 5000
    if ($richiesta -is [Net.HttpWebRequest]) { $richiesta.UserAgent = 'IPhoneClean' }
    $risposta = $richiesta.GetResponse()
    try {
        $uscita = [IO.File]::Create($File)
        try { $risposta.GetResponseStream().CopyTo($uscita) } finally { $uscita.Dispose() }
    }
    finally { $risposta.Close() }
}

function Install-Latest($Attuale) {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $scaricati = Join-Path $versioni 'scaricati'
    New-Item -ItemType Directory -Force $scaricati | Out-Null
    $marca = Get-Date -Format 'yyyyMMdd-HHmmss'

    $elenco = Join-Path $scaricati "ultima-$marca.json"
    Save-Url $Api $elenco
    $rilascio = Get-Content -LiteralPath $elenco -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($rilascio.tag_name -notmatch '^v(\d+\.\d+\.\d+)$') { return }
    $nuova = $Matches[1]
    if ([version]$nuova -le $Attuale) { return }

    $pacchetto = $rilascio.assets | Where-Object { $_.name -eq 'IPhoneClean.zip' } | Select-Object -First 1
    if (-not $pacchetto -or $pacchetto.digest -notmatch '^sha256:[0-9a-fA-F]{64}$') { return }
    # stesso protocollo dell'elenco: da https non si passa a http o a un file.
    if (([uri]$pacchetto.browser_download_url).Scheme -ne ([uri]$Api).Scheme) { return }

    Write-Host "Scarico la versione $nuova..."
    $zip = Join-Path $scaricati "IPhoneClean-$nuova-$marca.zip"
    Save-Url $pacchetto.browser_download_url $zip
    if ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne $pacchetto.digest.Substring(7)) { return }

    $provvisoria = Join-Path $versioni "$nuova.parziale-$marca"
    Expand-Archive -LiteralPath $zip -DestinationPath $provvisoria
    $finale = Join-Path $versioni $nuova
    if (-not (Test-Path -LiteralPath $finale)) { Rename-Item -LiteralPath $provvisoria -NewName $nuova }
}

$installata = Get-Installed
# Nella cartella di sviluppo (c'e' .git) non si scarica nulla: si usa il codice che c'e'.
if (-not (Test-Path -LiteralPath (Join-Path $Radice '.git'))) {
    try { Install-Latest $installata.versione; $installata = Get-Installed }
    catch { Write-Host "Aggiornamento non riuscito: $($_.Exception.Message)" }
}

$server = Join-Path $installata.cartella 'app\server.ps1'
if ($SoloControllo) { $server } else { & $server }
