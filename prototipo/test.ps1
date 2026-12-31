# Prove delle funzioni che non richiedono il telefono.
. (Join-Path $PSScriptRoot 'iphone.ps1')

$script:errori = 0
function Test-Equal($Nome, $Atteso, $Ottenuto) {
    if ($Atteso -ne $Ottenuto) { Write-Host "FALLITO $Nome : atteso '$Atteso', ottenuto '$Ottenuto'"; $script:errori++ }
    else { Write-Host "ok  $Nome" }
}

$vicini = 'IMG_1.HEIC', 'IMG_1.MOV', 'IMG_2.MOV'
Test-Equal 'live photo' 'Live Photo (video)' (Get-Category 'IMG_1.MOV' $vicini)
Test-Equal 'video' 'Video' (Get-Category 'IMG_2.MOV' $vicini)
Test-Equal 'foto' 'Foto' (Get-Category 'IMG_1.HEIC' $vicini)
Test-Equal 'screenshot' 'Screenshot/PNG' (Get-Category 'IMG_3.PNG' $vicini)
Test-Equal 'modifiche' 'Modifiche (AAE)' (Get-Category 'IMG_1.AAE' $vicini)

$temp = Join-Path $env:TEMP ('proto-test-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory $temp | Out-Null
$file = Join-Path $temp 'IMG_1.MOV'
Test-Equal 'nome libero' $file (Get-FreePath $file)
Set-Content $file 'x'
Test-Equal 'nome occupato' (Join-Path $temp 'IMG_1 (2).MOV') (Get-FreePath $file)

# Cartelle finte: ogni lettura dell'elenco restituisce il risultato successivo, l'ultimo si ripete.
function New-FakeItem([string]$Nome, [long]$Byte = 5) {
    $v = [pscustomobject]@{ Name = $Nome; IsFolder = $false; Byte = $Byte }
    $v | Add-Member ScriptMethod ExtendedProperty { param($p) if ($p -eq 'System.FileName') { $this.Name } elseif ($p -eq 'System.Size') { $this.Byte } } -PassThru
}
function New-FakeFolder([string]$Nome, [object[]]$Letture) {
    $dentro = [pscustomobject]@{ Letture = $Letture; N = 0 }
    $dentro | Add-Member ScriptMethod Items { $i = [Math]::Min($this.N, $this.Letture.Count - 1); $this.N++; $this.Letture[$i] }
    [pscustomobject]@{ Name = $Nome; IsFolder = $true; GetFolder = $dentro }
}
$uno = New-FakeItem 'A.JPG'; $due = New-FakeItem 'B.JPG'; $vuoto = New-FakeItem 'C.JPG' 0; $senzaNome = New-FakeItem ''
Test-Equal 'cartella intera' 2 @(Get-CompleteMedia (New-FakeFolder 'x' @(, @($uno, $due))) 0).Count
Test-Equal 'elenco parziale: riprova' 2 @(Get-CompleteMedia (New-FakeFolder 'x' @(@($uno), @($uno, $due))) 0).Count
Test-Equal 'file da 0 byte tenuto' 2 @(Get-CompleteMedia (New-FakeFolder 'x' @(, @($uno, $vuoto))) 0).Count
Test-Equal 'cartella vuota' 0 @(Get-CompleteMedia (New-FakeFolder 'x' @(, @())) 0).Count
$messaggio = ''
try { Get-CompleteMedia (New-FakeFolder 'x' @(, @($uno, $senzaNome))) 0 | Out-Null } catch { $messaggio = $_.Exception.Message }
Test-Equal 'nome illeggibile: errore, non salta' $true ($messaggio -like '*solo in parte*')
$dcim = New-FakeFolder 'DCIM' @(, @((New-FakeFolder '100APPLE' @(, @($uno))), (New-FakeFolder '101APPLE' @(, @($due)))))
$radice = New-FakeFolder 'memoria' @(, @($dcim, (New-FakeFolder '202612_a' @(, @($uno)))))
Test-Equal 'cartelle dentro DCIM' '100APPLE 101APPLE 202612_a' (@(Get-MediaFolders $radice | ForEach-Object { $_.Name }) -join ' ')

if ($script:errori) { exit 1 }
