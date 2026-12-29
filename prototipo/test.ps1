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
Remove-Item $temp -Recurse -Force

if ($script:errori) { exit 1 }
