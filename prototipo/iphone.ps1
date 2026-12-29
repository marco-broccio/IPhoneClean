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

function Get-Media($Memoria) {
    $cartelle = @($Memoria.GetFolder.Items() | Where-Object { $_.IsFolder })
    $i = 0
    foreach ($cartella in $cartelle) {
        $i++
        Write-Progress -Activity 'Lettura del telefono' -Status $cartella.Name -PercentComplete (100 * $i / $cartelle.Count)
        $voci = @($cartella.GetFolder.Items() | Where-Object { -not $_.IsFolder })
        $nomi = @($voci | ForEach-Object { $_.ExtendedProperty('System.FileName') })
        for ($j = 0; $j -lt $voci.Count; $j++) {
            [pscustomobject]@{
                Percorso  = "$($cartella.Name)/$($nomi[$j])"
                Byte      = [long]$voci[$j].ExtendedProperty('System.Size')
                Data      = $voci[$j].ExtendedProperty('System.DateModified')
                Categoria = Get-Category $nomi[$j] $nomi
            }
        }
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

# La copia di Windows e' asincrona: aspetta che il file sia completo e libero.
function Copy-FromPhone($Shell, $Voce, [string]$Nome, [long]$Byte, [string]$Cartella) {
    New-Item -ItemType Directory -Force $Cartella | Out-Null
    $Shell.NameSpace($Cartella).CopyHere($Voce, 16)
    $arrivo = Join-Path $Cartella $Nome
    $limite = (Get-Date).AddSeconds(120 + $Byte / 5e6)
    while ((Get-Date) -lt $limite) {
        if ((Test-Path -LiteralPath $arrivo) -and (Get-Item -LiteralPath $arrivo).Length -eq $Byte) {
            try { [IO.File]::Open($arrivo, 'Open', 'Read', 'None').Dispose(); return $arrivo } catch { }
        }
        Start-Sleep -Milliseconds 500
    }
    throw 'Copia non completata (interrotta, annullata o troppo lenta).'
}

function Copy-Verified($Shell, $Memoria, [string]$Percorso, [string]$Destinazione) {
    $nomeCartella, $nome = $Percorso -split '/', 2
    $cartella = @($Memoria.GetFolder.Items()) | Where-Object { $_.Name -eq $nomeCartella } | Select-Object -First 1
    if (-not $cartella) { throw "Cartella non trovata: $nomeCartella" }
    $voce = @($cartella.GetFolder.Items()) | Where-Object { $_.ExtendedProperty('System.FileName') -eq $nome } | Select-Object -First 1
    if (-not $voce) { throw "File non trovato: $Percorso" }
    $byte = [long]$voce.ExtendedProperty('System.Size')
    $data = $voce.ExtendedProperty('System.DateModified')

    New-Item -ItemType Directory -Force $Destinazione | Out-Null
    $radice = [IO.Path]::GetPathRoot((Resolve-Path $Destinazione).Path)
    if ((New-Object IO.DriveInfo $radice).AvailableFreeSpace -lt 2 * $byte) {
        throw "Spazio insufficiente sul computer: servono $(Format-Size (2 * $byte))."
    }

    $temp = Join-Path $Destinazione ('.temp-' + [guid]::NewGuid().ToString('N'))
    try {
        Write-Host "Copia di $Percorso ($(Format-Size $byte))..."
        $prima = Copy-FromPhone $Shell $voce $nome $byte (Join-Path $temp 'a')
        Write-Host 'Verifica con una seconda lettura...'
        $seconda = Copy-FromPhone $Shell $voce $nome $byte (Join-Path $temp 'b')
        $impronta = (Get-FileHash -LiteralPath $prima).Hash
        if ($impronta -ne (Get-FileHash -LiteralPath $seconda).Hash) { throw 'Verifica fallita: le due letture sono diverse.' }

        $mese = Join-Path $Destinazione ('{0:yyyy}\{0:MM}' -f $data)
        New-Item -ItemType Directory -Force $mese | Out-Null
        $finale = Join-Path $mese $nome
        if ((Test-Path -LiteralPath $finale) -and (Get-FileHash -LiteralPath $finale).Hash -eq $impronta) {
            return "Gia' presente e identico: $finale"
        }
        $finale = Get-FreePath $finale
        Move-Item -LiteralPath $prima -Destination $finale
        (Get-Item -LiteralPath $finale).LastWriteTime = $data
        return "Copiato e verificato: $finale`nSHA-256: $impronta"
    }
    finally {
        if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Recurse -Force }
    }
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
        $elenco | Export-Csv -LiteralPath $csv -NoTypeInformation -Encoding UTF8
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
