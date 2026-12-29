param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Comando = @('info'))

# Ambiente Python in un percorso corto (quelli lunghi fanno fallire l'installazione).
$venv = Join-Path $env:USERPROFILE '.iphone-proto-venv'
$python = Join-Path $venv 'Scripts\python.exe'
$pronto = Join-Path $venv 'pronto.txt'

if (-not (Test-Path $pronto)) {
    Write-Host 'Preparazione iniziale...'
    python -m venv $venv
    & $python -m pip install --quiet -r (Join-Path $PSScriptRoot 'requirements.txt')
    if ($LASTEXITCODE -ne 0) { Write-Error 'Installazione fallita'; exit 1 }
    New-Item -ItemType File $pronto | Out-Null
}

& $python (Join-Path $PSScriptRoot 'iphone_proto.py') @Comando
exit $LASTEXITCODE
