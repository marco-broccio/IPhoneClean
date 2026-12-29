# Crea IPhoneClean-Installa.exe attorno a un pacchetto gia' pronto, col compilatore di Windows.
param(
    [Parameter(Mandatory)][string]$Zip,
    [Parameter(Mandatory)][ValidatePattern('^\d+\.\d+\.\d+$')][string]$Versione,
    [Parameter(Mandatory)][string]$Uscita
)
$ErrorActionPreference = 'Stop'
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$info = "$Uscita.info.cs"
Set-Content -LiteralPath $info -Encoding Ascii -Value @"
[assembly: System.Reflection.AssemblyTitle("Installazione di IPhoneClean")]
[assembly: System.Reflection.AssemblyProduct("IPhoneClean")]
[assembly: System.Reflection.AssemblyVersion("$Versione.0")]
[assembly: System.Reflection.AssemblyFileVersion("$Versione.0")]
"@
& $csc /nologo /target:winexe "/out:$Uscita" "/resource:$((Resolve-Path -LiteralPath $Zip).Path),IPhoneClean.zip" `
    /reference:System.Windows.Forms.dll /reference:System.IO.Compression.dll /reference:System.IO.Compression.FileSystem.dll `
    (Join-Path $PSScriptRoot 'Installa.cs') $info
if ($LASTEXITCODE) { throw 'Compilazione dell''installatore non riuscita.' }
