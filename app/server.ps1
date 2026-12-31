# Server locale dell'interfaccia. Ascolta solo su questo computer.
# Sul telefono elimina solo su richiesta confermata. Con la copia, solo file appena verificati;
# senza copia solo se l'utente l'ha scelto.
# Sul computer non cancella nessun file.
param(
    [int]$Porta = 8734,
    [switch]$Demo,          # file finti in %TEMP%, senza telefono
    [switch]$SenzaFinestra, # non apre il browser
    [string]$Chiave = [guid]::NewGuid().ToString('N')
)
$ErrorActionPreference = 'Stop'
$opzioni = @{ Porta = $Porta; Demo = $Demo; SenzaFinestra = $SenzaFinestra; Chiave = $Chiave }
. (Join-Path $PSScriptRoot '..\prototipo\iphone.ps1')
Add-Type -AssemblyName System.Drawing
Add-Type -Path (Join-Path $PSScriptRoot 'miniature.cs') -ReferencedAssemblies System.Drawing
Add-Type -Path (Join-Path $PSScriptRoot 'trasferimento.cs')
Add-Type -Path (Join-Path $PSScriptRoot 'eliminazione.cs')

$shell = New-Object -ComObject Shell.Application
$voci = @{}      # percorso -> @{ voce; byte; data }
$cartelle = @{}  # nome -> cartella
$lavoro = $null  # copia o confronto in corso
$riavvia = $false
$verificati = @{} # percorso -> copia verificata in questa sessione

$dati = Join-Path $env:USERPROFILE 'iPhoneClean-dati'
if ($opzioni.Demo) { $dati = Join-Path $env:TEMP 'iPhoneClean-demo' }
$predefinita = Join-Path $dati 'copie'
$storico = Join-Path $dati 'storico.csv'
New-Item -ItemType Directory -Force $dati | Out-Null

# Demo: crea (una volta sola) piccoli file veri, cosi' copia e confronto si provano davvero.
function New-DemoPhone {
    $radice = Join-Path $dati 'telefono'
    foreach ($nome in '202610_a', '202611_a', '202612_a') {
        $cartella = Join-Path $radice $nome
        if (Test-Path $cartella) { continue }
        New-Item -ItemType Directory -Force $cartella | Out-Null
        $caso = New-Object Random ([int]($nome -replace '\D'))
        $mese = [datetime]::ParseExact($nome.Substring(0, 6), 'yyyyMM', $null)
        foreach ($n in 1..30) {
            $ext = ('HEIC', 'HEIC', 'JPG', 'MOV', 'PNG')[$caso.Next(5)]
            $byte = if ($ext -eq 'MOV') { $caso.Next(2000, 6000) * 1000 } else { $caso.Next(80, 500) * 1000 }
            $contenuto = New-Object byte[] $byte
            $caso.NextBytes($contenuto)
            if ($n -le 2) { $ext = 'JPG'; $contenuto = [Text.Encoding]::ASCII.GetBytes("doppione $nome" * 9000) }
            $file = Join-Path $cartella ('IMG_{0:D4}.{1}' -f ($n + [int]$nome.Substring(4, 2) * 100), $ext)
            [IO.File]::WriteAllBytes($file, $contenuto)
            (Get-Item $file).LastWriteTime = $mese.AddDays($caso.Next(27)).AddHours($caso.Next(24))
        }
    }
    return $radice
}

function Get-DemoThumb([string]$Percorso) {
    $tinta = [Math]::Abs($Percorso.GetHashCode()) % 180
    $immagine = New-Object Drawing.Bitmap 240, 240
    $g = [Drawing.Graphics]::FromImage($immagine)
    $g.Clear([Drawing.Color]::FromArgb(60 + $tinta, 110, 240 - $tinta))
    $g.Dispose()
    $flusso = New-Object IO.MemoryStream
    $immagine.Save($flusso, [Drawing.Imaging.ImageFormat]::Jpeg)
    $immagine.Dispose()
    return $flusso.ToArray()
}

function Get-Status {
    $cartelle.Clear()
    $voci.Clear()
    $verificati.Clear()
    if ($opzioni.Demo) {
        foreach ($c in @($shell.NameSpace((New-DemoPhone)).Items())) { $cartelle[$c.Name] = $c }
        return @{ capacita = 128e9; libero = 21e9; demo = $true }
    }
    $memoria = Get-Storage $shell
    foreach ($c in @(Get-MediaFolders $memoria)) { $cartelle[$c.Name] = $c }
    return @{
        capacita = [double]$memoria.ExtendedProperty('System.Capacity')
        libero   = [double]$memoria.ExtendedProperty('System.FreeSpace')
    }
}

# Ricontrolla l'elenco delle cartelle: il telefono puo' mostrarne altre a lettura gia' iniziata.
function Update-Folders {
    if ($opzioni.Demo) { return }
    foreach ($c in @(Get-MediaFolders (Get-Storage $shell))) {
        if (-not $cartelle.ContainsKey($c.Name)) { $cartelle[$c.Name] = $c }
    }
}

function Get-Items([string]$Nome) {
    if (-not $cartelle.ContainsKey($Nome)) { throw "Cartella non trovata: $Nome" }
    $letti = @(Get-CompleteMedia $cartelle[$Nome])
    # Un telefono che si blocca mostra cartelle vuote: Get-Storage in quel caso da' errore.
    if (-not $letti.Count -and -not $opzioni.Demo) { Get-Storage $shell | Out-Null }
    foreach ($f in $letti) {
        $voci[$f.Percorso] = @{ voce = $f.Voce; byte = $f.Byte; data = $(if ($f.Data) { $f.Data } else { [datetime]'1980-01-01' }) }
        $data = if ($f.Data) { $f.Data.ToString('yyyy-MM-ddTHH:mm:ss') } else { '' }
        @{ p = $f.Percorso; b = $f.Byte; d = $data; c = $f.Categoria }
    }
}

function Get-Drives {
    $elenco = @(@{ nome = 'Questo computer (cartella utente)'; percorso = $predefinita })
    if ($opzioni.Demo) { return $elenco }
    foreach ($d in [IO.DriveInfo]::GetDrives()) {
        if ($d.IsReady -and $d.DriveType -in 'Removable', 'Fixed') {
            $elenco += @{ nome = "$($d.Name) $($d.VolumeLabel) - $(Format-Size $d.AvailableFreeSpace) liberi"; percorso = (Join-Path $d.Name 'iPhoneClean') }
        }
    }
    return $elenco
}

# L'ultima cartella scelta, per non riscriverla a ogni avvio (la porta puo' cambiare, quindi non nel browser).
$sceltaDest = Join-Path $dati 'destinazione.txt'
function Get-Destination {
    if (Test-Path -LiteralPath $sceltaDest) { return ([string](Get-Content -LiteralPath $sceltaDest -Encoding UTF8 -TotalCount 1)).Trim() }
    return $predefinita
}
function Save-Destination($Corpo) {
    Assert-Destination $Corpo.dest
    Set-Content -LiteralPath $sceltaDest -Value $Corpo.dest -Encoding UTF8
    return @{ ok = $true }
}

function Assert-Destination([string]$Destinazione) {
    if ($Destinazione -notmatch '^[A-Za-z]:\\') { throw 'La destinazione deve essere un percorso completo, per esempio D:\Foto.' }
}

# File gia' presenti nella destinazione: stesso anno, mese, nome e dimensione.
function Get-Present([string]$Destinazione) {
    Assert-Destination $Destinazione
    foreach ($p in $voci.Keys) {
        $v = $voci[$p]
        $file = [IO.Path]::Combine($Destinazione, $v.data.ToString('yyyy'), $v.data.ToString('MM'), ($p -split '/', 2)[1])
        foreach ($candidato in [Copia]::Varianti($file)) {
            if ((New-Object IO.FileInfo $candidato).Length -eq $v.byte) { $p; break }
        }
    }
}

function Stop-Job2 {
    if ($script:lavoro) { $script:lavoro.oggetto.Dispose(); $script:lavoro = $null }
}

function Get-Voce([string]$Percorso) {
    if (-not $voci.ContainsKey($Percorso)) { throw 'File sconosciuto: premi Rileggi.' }
    return $voci[$Percorso]
}

# tipo: copia (verificata), impronta oppure video (questi due leggono solo in memoria).
function Start-Transfer($Corpo) {
    Stop-Job2
    $v = Get-Voce $Corpo.p
    if ($Corpo.tipo -eq 'copia') {
        Assert-Destination $Corpo.dest
        $oggetto = New-Object Copia $v.voce, (($Corpo.p -split '/', 2)[1]), ([long]$v.byte), ([datetime]$v.data), ([string]$Corpo.dest)
    }
    else { $oggetto = New-Object Lettore $v.voce }
    $script:lavoro = @{ tipo = $Corpo.tipo; oggetto = $oggetto; p = $Corpo.p; byte = $v.byte }
    return @{ finito = $false; fase = $Corpo.tipo; fatti = 0; totale = $v.byte }
}

# Manda al browser il pezzo successivo del video: niente viene scritto sul computer.
function Send-Chunk($Risposta, $Corpo) {
    $l = $script:lavoro
    if (-not $l -or $l.tipo -ne 'video' -or $l.p -ne $Corpo.p) { throw 'Riproduzione annullata.' }
    $pezzo = New-Object IO.MemoryStream
    try {
        $finito = $l.oggetto.Avanza(8MB, $pezzo)
        if ($finito -and $l.oggetto.Fatti -ne $l.byte) { throw 'Lettura interrotta: controlla il cavo.' }
    }
    catch { Stop-Job2; throw }
    if ($finito) { Stop-Job2 }
    Send-Bytes $Risposta $pezzo.ToArray() 'application/octet-stream'
}

function Step-Transfer {
    if (-not $script:lavoro) { throw 'Nessuna operazione in corso.' }
    $l = $script:lavoro
    $o = $l.oggetto
    try {
        if ($l.tipo -eq 'copia') {
            $o.Avanza(16MB)
            if ($o.Fase -ne 'fatto') { return @{ finito = $false; fase = $o.Fase; fatti = $o.Fatti; totale = $l.byte } }
            $verificati[$l.p] = $o.Finale
            $risposta = @{ finito = $true; file = $o.Finale; presente = $o.GiaPresente }
            if (-not $o.GiaPresente) {
                [pscustomobject]@{ Quando = (Get-Date).ToString('yyyy-MM-ddTHH:mm:ss'); Origine = $l.p; Destinazione = $o.Finale; Byte = $l.byte; SHA256 = $o.Impronta } |
                    Export-Csv -LiteralPath $storico -Append -NoTypeInformation -Encoding UTF8
            }
        }
        else {
            if (-not $o.Avanza(16MB, $null)) { return @{ finito = $false; fase = 'confronto'; fatti = $o.Fatti; totale = $l.byte } }
            if ($o.Fatti -ne $l.byte) { throw 'Lettura interrotta: controlla il cavo.' }
            $risposta = @{ finito = $true; impronta = $o.Impronta() }
        }
    }
    catch { Stop-Job2; throw }
    Stop-Job2
    return $risposta
}

function Get-History {
    if (Test-Path -LiteralPath $storico) {
        Import-Csv -LiteralPath $storico | Select-Object -Last 500
    }
}

# Quanto e' stato eliminato negli ultimi 30 giorni (il periodo di "Eliminati di recente")
# e, da sempre, per mese della cartella: serve a spiegare i mesi che sul telefono non ci sono piu'.
function Get-Deleted {
    $registro = Join-Path $dati 'eliminati.csv'
    $da = (Get-Date).AddDays(-30).ToString('yyyy-MM-ddTHH:mm:ss')
    $righe = New-Object Collections.ArrayList
    $mesi = @{}
    if (Test-Path -LiteralPath $registro) {
        foreach ($r in (Import-Csv -LiteralPath $registro -Encoding UTF8)) {
            if ($r.Quando -ge $da) { [void]$righe.Add($r) }
            if ($r.Origine -notmatch '^\d{6}') { continue }
            $m = $Matches[0]
            if (-not $mesi.ContainsKey($m)) { $mesi[$m] = @{ mese = $m; file = 0; copie = 0 } }
            $mesi[$m].file++
            if ($r.Copia -ne 'nessuna') { $mesi[$m].copie++ }
        }
    }
    return @{ file = $righe.Count; byte = [double]($righe | Measure-Object Byte -Sum).Sum; mesi = @($mesi.Values) }
}

function Get-Space {
    if ($opzioni.Demo) { return @{ capacita = 128e9; libero = 21e9 } }
    $memoria = Get-Storage $shell
    return @{ capacita = [double]$memoria.ExtendedProperty('System.Capacity'); libero = [double]$memoria.ExtendedProperty('System.FreeSpace') }
}

function Test-OnPhone([string]$Percorso) {
    $nomeCartella, $nome = $Percorso -split '/', 2
    foreach ($voce in @($cartelle[$nomeCartella].GetFolder.Items())) {
        if ($voce.ExtendedProperty('System.FileName') -eq $nome) { return $true }
    }
    return $false
}

# 'senzaCopia' e' la scelta esplicita "Elimina"; altrimenti serve la copia verificata di TUTTI i file.
function Remove-FromPhone($Corpo) {
    if ($Corpo.confermato -ne $true) { throw 'Eliminazione non confermata.' }
    $percorsi = @($Corpo.percorsi)
    foreach ($p in $percorsi) {
        $v = Get-Voce $p
        if ($Corpo.senzaCopia -eq $true) { continue }
        $copia = $verificati[$p]
        if (-not $copia -or -not (Test-Path -LiteralPath $copia) -or (Get-Item -LiteralPath $copia).Length -ne $v.byte) {
            throw "Nessuna copia verificata di $p : non elimino niente."
        }
    }
    $eliminati = @()
    # i file di servizio .AAE per ultimi: se il telefono rifiuta la foto, restano tutti.
    foreach ($p in ($percorsi | Sort-Object { $_ -like '*.AAE' })) {
        $v = $voci[$p]
        if (-not [Eliminazione]::Elimina($v.voce) -or (Test-OnPhone $p)) {
            return @{ eliminati = $eliminati; rifiutato = $p }
        }
        $eliminati += $p
        [pscustomobject]@{ Quando = (Get-Date).ToString('yyyy-MM-ddTHH:mm:ss'); Origine = $p; Copia = $(if ($Corpo.senzaCopia -eq $true) { 'nessuna' } else { $verificati[$p] }); Byte = $v.byte } |
            Export-Csv -LiteralPath (Join-Path $dati 'eliminati.csv') -Append -NoTypeInformation -Encoding UTF8
        $voci.Remove($p)
        $verificati.Remove($p)
    }
    return @{ eliminati = $eliminati; rifiutato = $null }
}

function Send-Bytes($Risposta, [byte[]]$Byte, [string]$Tipo, [int]$Stato = 200) {
    $Risposta.StatusCode = $Stato
    $Risposta.ContentType = $Tipo
    $Risposta.ContentLength64 = $Byte.Length
    $Risposta.OutputStream.Write($Byte, 0, $Byte.Length)
}

function Send-Json($Risposta, $Dati, [int]$Stato = 200) {
    $json = ConvertTo-Json -InputObject $Dati -Depth 4 -Compress
    Send-Bytes $Risposta ([Text.Encoding]::UTF8.GetBytes($json)) 'application/json; charset=utf-8' $Stato
}

function Invoke-Request($Contesto) {
    $richiesta = $Contesto.Request
    $risposta = $Contesto.Response
    $percorso = $richiesta.Url.AbsolutePath
    $query = @{}
    foreach ($coppia in $richiesta.Url.Query.TrimStart('?') -split '&') {
        $k, $v = $coppia -split '=', 2
        if ($k) { $query[$k] = [Uri]::UnescapeDataString([string]$v) }
    }

    if ($percorso -eq '/') {
        Send-Bytes $risposta ([IO.File]::ReadAllBytes((Join-Path $PSScriptRoot 'index.html'))) 'text/html; charset=utf-8'
        return
    }
    if ($query['k'] -cne $opzioni.Chiave -and $richiesta.Headers['X-Chiave'] -cne $opzioni.Chiave) {
        Send-Json $risposta @{ errore = 'Accesso negato' } 403
        return
    }
    $corpo = $null
    if ($richiesta.HttpMethod -eq 'POST') {
        $lettore = New-Object IO.StreamReader $richiesta.InputStream, ([Text.Encoding]::UTF8)
        $corpo = $lettore.ReadToEnd() | ConvertFrom-Json
    }
    switch ("$($richiesta.HttpMethod) $percorso") {
        'GET /api/ping' { Send-Json $risposta @{ ok = $true } }
        'GET /api/dest' { Send-Json $risposta @{ dest = (Get-Destination) } }
        'POST /api/dest' { Send-Json $risposta (Save-Destination $corpo) }
        'GET /api/status' { $s = Get-Status; $s.eliminati = Get-Deleted; $s.versione = ([string](Get-Content -LiteralPath (Join-Path $PSScriptRoot 'versione.txt') -TotalCount 1)).Trim(); Send-Json $risposta $s }
        'GET /api/folders' { if ($query['ricontrolla']) { Update-Folders }; Send-Json $risposta @($cartelle.Keys | Sort-Object) }
        'GET /api/folder' { Send-Json $risposta @(Get-Items $query['name']) }
        'GET /api/space' { $s = Get-Space; $s.eliminati = Get-Deleted; Send-Json $risposta $s }
        'POST /api/delete' { Send-Json $risposta (Remove-FromPhone $corpo) }
        'GET /api/drives' { Send-Json $risposta @(Get-Drives) }
        'GET /api/present' { Send-Json $risposta @(Get-Present $query['dest']) }
        'GET /api/history' { Send-Json $risposta @(Get-History) }
        'GET /api/thumb' {
            $p = $query['p']
            if (-not $voci.ContainsKey($p)) { Send-Json $risposta @{ errore = 'Sconosciuto' } 404; return }
            $lato = if ($query['s'] -eq 'grande') { 1024 } else { 240 }
            $jpeg = if ($opzioni.Demo) { Get-DemoThumb $p } else { [Miniature]::Jpeg($voci[$p].voce, $lato) }
            if ($jpeg) { Send-Bytes $risposta $jpeg 'image/jpeg' }
            else { Send-Json $risposta @{ errore = 'Nessuna anteprima' } 404 }
        }
        'POST /api/start' { Send-Json $risposta (Start-Transfer $corpo) }
        'POST /api/chunk' { Send-Chunk $risposta $corpo }
        'POST /api/step' { Send-Json $risposta (Step-Transfer) }
        # Dopo una lettura fallita Windows restituisce dati sbagliati fino a quando il programma non riparte.
        'POST /api/restart' { $script:riavvia = $true; Send-Json $risposta @{ ok = $true } }
        'POST /api/esci' { $script:esci = $true; Send-Json $risposta @{ ok = $true } }
        'POST /api/stop' { Stop-Job2; Send-Json $risposta @{ ok = $true } }
        default { Send-Json $risposta @{ errore = 'Non trovato' } 404 }
    }
}

# Se la porta e' occupata (un'altra finestra ancora attiva) prova le successive.
$ascolto = $null
foreach ($porta in $opzioni.Porta..($opzioni.Porta + 20)) {
    $indirizzo = "http://localhost:$porta/"
    $prova = New-Object Net.HttpListener
    $prova.Prefixes.Add($indirizzo)
    try { $prova.Start(); $ascolto = $prova; break } catch { }
}
if (-not $ascolto) { throw 'Nessuna porta libera: chiudi le altre finestre di IPhoneClean.' }
$url = "$indirizzo#$($opzioni.Chiave)"
Write-Host "IPhoneClean aperto su $url  (Ctrl+C per chiudere)"
if (-not $opzioni.SenzaFinestra) {
    # La finestra propria, se c'e' (client\crea.ps1); altrimenti Edge senza barra degli indirizzi.
    $finestra = Join-Path $PSScriptRoot 'client\IPhoneClean.exe'
    if (Test-Path -LiteralPath $finestra) { Start-Process $finestra "`"$url`"" }
    else { try { Start-Process msedge "--app=$url" } catch { Start-Process $url } }
}

$ultima = Get-Date
try {
    while ($true) {
        $attesa = $ascolto.GetContextAsync()
        while (-not $attesa.Wait(500)) {
            if (((Get-Date) - $ultima).TotalMinutes -gt 10) { return }
        }
        $contesto = $attesa.Result
        try { Invoke-Request $contesto }
        catch {
            $messaggio = $_.Exception.GetBaseException().Message
            Write-Host "ERRORE: $messaggio"
            try { Send-Json $contesto.Response @{ errore = $messaggio } 500 } catch { }
        }
        finally { try { $contesto.Response.Close() } catch { } }
        $ultima = Get-Date
        if ($riavvia -or $esci) { break }
    }
}
finally { Stop-Job2; $ascolto.Close() }

if ($riavvia) {
    # Stessa porta e stessa chiave: la finestra aperta continua a funzionare.
    $argomenti = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Porta $(([uri]$indirizzo).Port) -Chiave $($opzioni.Chiave) -SenzaFinestra"
    if ($opzioni.Demo) { $argomenti += ' -Demo' }
    Start-Process powershell -ArgumentList $argomenti -WindowStyle Hidden
}
