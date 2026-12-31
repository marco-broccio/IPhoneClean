# Prototipo iPhone per Windows, senza installare nulla.
# Usa il supporto "fotocamera" di Windows. Non scrive e non cancella sul telefono.
param(
    [ValidateSet('info', 'media', 'copy')][string]$Comando = 'info',
    [string]$File,                                   # es. 202309_a/GOPR2697.MOV
    [string]$Uscita = (Join-Path $env:USERPROFILE 'iPhoneProto')
)
$ErrorActionPreference = 'Stop'

function Format-Size([double]$Bytes) {
    if ($Bytes -ge 1e9) { return '{0:N1} GB' -f ($Bytes / 1e9) }
    if ($Bytes -ge 1e6) { return '{0:N1} MB' -f ($Bytes / 1e6) }
    return '{0:N0} KB' -f ($Bytes / 1e3)
}

# $Vicini: nomi dei file presenti nella stessa cartella.
function Get-Category([string]$Nome, [string[]]$Vicini) {
    $ext = [IO.Path]::GetExtension($Nome).ToLower()
    $base = [IO.Path]::GetFileNameWithoutExtension($Nome)
    if ($ext -eq '.aae') { return 'Modifiche (AAE)' }
    if ($ext -eq '.png') { return 'Screenshot/PNG' }
    if ($ext -in '.mov', '.mp4', '.m4v') {
        if ($ext -eq '.mov' -and ($Vicini | Where-Object { $_ -in "$base.heic", "$base.jpg", "$base.jpeg" })) {
            return 'Live Photo (video)'
        }
        return 'Video'
    }
    if ($ext -in '.heic', '.heif', '.jpg', '.jpeg', '.dng', '.gif', '.webp') { return 'Foto' }
    return 'Altro'
}

function Get-FreePath([string]$Percorso) {
    $cartella = Split-Path $Percorso
    $base = [IO.Path]::GetFileNameWithoutExtension($Percorso)
    $ext = [IO.Path]::GetExtension($Percorso)
    $n = 1
    $prova = $Percorso
    while (Test-Path -LiteralPath $prova) {
        $n++
        $prova = Join-Path $cartella "$base ($n)$ext"
    }
    return $prova
}

function Get-Storage($Shell) {
    $telefono = $Shell.NameSpace(17).Items() | Where-Object { $_.Name -match 'iPhone' } | Select-Object -First 1
    if (-not $telefono) { throw 'Nessun iPhone trovato. Collega il cavo e sblocca il telefono.' }
    $memoria = @($telefono.GetFolder.Items()) | Select-Object -First 1
    if (-not $memoria -or @($memoria.GetFolder.Items()).Count -eq 0) {
        throw "La memoria risulta vuota: sblocca l'iPhone, tocca 'Consenti' e riprova."
    }
    return $memoria
}

# La shell restituisce le date in UTC: le riporta all'ora locale.
function Get-ItemDate($Voce) {
    $data = $Voce.ExtendedProperty('System.DateModified')
    if ($data) { return [datetime]::SpecifyKind($data, 'Utc').ToLocalTime() }
}

function Get-FolderMedia($Cartella) {
    $voci = @($Cartella.GetFolder.Items() | Where-Object { -not $_.IsFolder })
    $nomi = @($voci | ForEach-Object { $_.ExtendedProperty('System.FileName') })
    for ($j = 0; $j -lt $voci.Count; $j++) {
        [pscustomobject]@{
            Percorso  = "$($Cartella.Name)/$($nomi[$j])"
            Byte      = [long]$voci[$j].ExtendedProperty('System.Size')
            Data      = Get-ItemDate $voci[$j]
            Categoria = Get-Category $nomi[$j] $nomi
            Voce      = $voci[$j]
        }
    }
}

# Come Get-FolderMedia, ma controlla di aver letto tutto: riconta i file e riprova se manca qualcosa.
function Get-CompleteMedia($Cartella, [int]$PausaMs = 500) {
    for ($tentativo = 1; $tentativo -le 4; $tentativo++) {
        if ($tentativo -gt 1) { Start-Sleep -Milliseconds $PausaMs }
        $letti = @(Get-FolderMedia $Cartella)
        $attesi = @($Cartella.GetFolder.Items() | Where-Object { -not $_.IsFolder }).Count
        $completa = $letti.Count -eq $attesi -and -not @($letti | Where-Object { $_.Percorso.EndsWith('/') }).Count
        # Un peso a zero puo' essere una lettura mancata: si riprova, ma alla fine il file si tiene.
        if ($completa -and ($tentativo -ge 3 -or -not @($letti | Where-Object { $_.Byte -le 0 }).Count)) { return $letti }
    }
    throw "Cartella $($Cartella.Name) letta solo in parte ($($letti.Count) file su $attesi)."
}

# Le cartelle con foto e video. Alcune versioni di iOS le mettono dentro DCIM.
function Get-MediaFolders($Memoria) {
    foreach ($c in @($Memoria.GetFolder.Items() | Where-Object { $_.IsFolder })) {
        if ($c.Name -eq 'DCIM') { $c.GetFolder.Items() | Where-Object { $_.IsFolder } }
        else { $c }
    }
}

function Get-Media($Memoria) {
    $cartelle = @(Get-MediaFolders $Memoria)
    $i = 0
    foreach ($cartella in $cartelle) {
        $i++
        Write-Progress -Activity 'Lettura del telefono' -Status $cartella.Name -PercentComplete (100 * $i / $cartelle.Count)
        Get-CompleteMedia $cartella
    }
    Write-Progress -Activity 'Lettura del telefono' -Completed
}

function Show-Report($Elenco) {
    "`n{0} file, {1} in totale`n" -f $Elenco.Count, (Format-Size ($Elenco | Measure-Object Byte -Sum).Sum)
    $Elenco | Group-Object Categoria | ForEach-Object {
        [pscustomobject]@{ Nome = $_.Name; File = $_.Count; Byte = ($_.Group | Measure-Object Byte -Sum).Sum }
    } | Sort-Object Byte -Descending | ForEach-Object { '  {0,-20} {1,6} file  {2,10}' -f $_.Nome, $_.File, (Format-Size $_.Byte) }
    "`nMesi piu' pesanti:"
    $Elenco | Where-Object Data | Group-Object { $_.Data.ToString('yyyy-MM') } | ForEach-Object {
        [pscustomobject]@{ Mese = $_.Name; Byte = ($_.Group | Measure-Object Byte -Sum).Sum }
    } | Sort-Object Byte -Descending | Select-Object -First 6 | ForEach-Object { '  {0}  {1,10}' -f $_.Mese, (Format-Size $_.Byte) }
    "`nFile piu' grandi:"
    $Elenco | Sort-Object Byte -Descending | Select-Object -First 10 | ForEach-Object {
        '  {0,10}  {1:dd/MM/yyyy}  {2}' -f (Format-Size $_.Byte), $_.Data, $_.Percorso
    }
    $doppi = @($Elenco | Where-Object Categoria -ne 'Modifiche (AAE)' | Group-Object Byte | Where-Object Count -gt 1)
    "`nFile con dimensione identica a un altro (possibili duplicati, da verificare): {0}" -f ($doppi | Measure-Object Count -Sum).Sum
}

function Copy-Verified($Shell, $Memoria, [string]$Percorso, [string]$Destinazione) {
    $nomeCartella, $nome = $Percorso -split '/', 2
    $cartella = @($Memoria.GetFolder.Items()) | Where-Object { $_.Name -eq $nomeCartella } | Select-Object -First 1
    if (-not $cartella) { throw "Cartella non trovata: $nomeCartella" }
    $voce = @($cartella.GetFolder.Items()) | Where-Object { $_.ExtendedProperty('System.FileName') -eq $nome } | Select-Object -First 1
    if (-not $voce) { throw "File non trovato: $Percorso" }
    Save-Verified $Shell $voce $Percorso $Destinazione
}

# La copia verificata e' la stessa dell'app: non cancella nulla.
function Save-Verified($Shell, $Voce, [string]$Percorso, [string]$Destinazione) {
    Add-Type -Path (Join-Path $PSScriptRoot '..\app\trasferimento.cs')
    $nome = ($Percorso -split '/', 2)[1]
    $byte = [long]$Voce.ExtendedProperty('System.Size')
    $data = Get-ItemDate $Voce
    Write-Host "Copia di $Percorso ($(Format-Size $byte))..."
    $copia = New-Object Copia $Voce, $nome, $byte, $data, $Destinazione
    try { while ($copia.Fase -ne 'fatto') { $copia.Avanza(16MB) } }
    finally { $copia.Dispose() }
    if ($copia.GiaPresente) { return "Gia' presente e identico: $($copia.Finale)" }
    return "Copiato e verificato: $($copia.Finale)`nSHA-256: $($copia.Impronta)"
}

# Se caricato con il punto (dai test) definisce solo le funzioni.
if ($MyInvocation.InvocationName -eq '.') { return }

try {
    $shell = New-Object -ComObject Shell.Application
    $memoria = Get-Storage $shell
    $totale = [double]$memoria.ExtendedProperty('System.Capacity')
    $libero = [double]$memoria.ExtendedProperty('System.FreeSpace')
    "iPhone collegato: $(Format-Size ($totale - $libero)) occupati su $(Format-Size $totale), $(Format-Size $libero) liberi"

    if ($Comando -eq 'info') { return }

    if ($Comando -eq 'media' -or -not $File) {
        $elenco = @(Get-Media $memoria)
    }
    if ($Comando -eq 'media') {
        Show-Report $elenco
        New-Item -ItemType Directory -Force $Uscita | Out-Null
        $csv = Join-Path $Uscita 'media.csv'
        $elenco | Select-Object Percorso, Byte, Data, Categoria | Export-Csv -LiteralPath $csv -NoTypeInformation -Encoding UTF8
        "Elenco completo: $csv"
    }
    else {
        if (-not $File) { $File = ($elenco | Sort-Object Byte -Descending | Select-Object -First 1).Percorso }
        Copy-Verified $shell $memoria $File (Join-Path $Uscita 'copie')
    }
}
catch {
    Write-Host "ERRORE: $($_.Exception.Message)"
    exit 1
}
