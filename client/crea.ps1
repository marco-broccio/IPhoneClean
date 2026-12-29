# Crea la finestra propria (IPhoneClean.exe e le sue librerie) col compilatore di Windows.
# Le librerie WebView2 di Microsoft si scaricano da nuget.org, a versione e impronta fisse.
param(
    [string]$Cartella = (Join-Path $PSScriptRoot '..\app\client'),
    [string]$Pacchetto   # .nupkg gia' scaricato; se manca si scarica
)
$ErrorActionPreference = 'Stop'
$versione = '1.0.4443.33'
$impronta = 'A570CB0767DB31C525040C4F889AA32CEDBD71FF92D5FC2E0E98B85F9530D44B'

New-Item -ItemType Directory -Force $Cartella | Out-Null
$Cartella = (Resolve-Path -LiteralPath $Cartella).Path
$librerie = @{
    'lib/net462/Microsoft.Web.WebView2.Core.dll'     = 'Microsoft.Web.WebView2.Core.dll'
    'lib/net462/Microsoft.Web.WebView2.WinForms.dll' = 'Microsoft.Web.WebView2.WinForms.dll'
    'runtimes/win-x64/native/WebView2Loader.dll'     = 'WebView2Loader.dll'
    'LICENSE.txt'                                    = 'WebView2-LICENSE.txt'
}

if (@($librerie.Values | Where-Object { -not (Test-Path -LiteralPath (Join-Path $Cartella $_)) }).Count) {
    if (-not $Pacchetto) {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $Pacchetto = Join-Path $env:TEMP "iPhoneClean-webview2-$([guid]::NewGuid().ToString('N')).nupkg"
        Invoke-WebRequest "https://api.nuget.org/v3-flatcontainer/microsoft.web.webview2/$versione/microsoft.web.webview2.$versione.nupkg" -OutFile $Pacchetto -UseBasicParsing
    }
    if ((Get-FileHash -LiteralPath $Pacchetto -Algorithm SHA256).Hash -ne $impronta) { throw 'Pacchetto WebView2 diverso da quello atteso.' }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = [IO.Compression.ZipFile]::OpenRead((Resolve-Path -LiteralPath $Pacchetto).Path)
    try {
        foreach ($voce in $librerie.Keys) {
            $uscita = Join-Path $Cartella $librerie[$voce]
            if (-not (Test-Path -LiteralPath $uscita)) { [IO.Compression.ZipFileExtensions]::ExtractToFile($zip.GetEntry($voce), $uscita) }
        }
    }
    finally { $zip.Dispose() }
}

# Icona disegnata qui: un telefono bianco su fondo sfumato, in quattro misure.
Add-Type -AssemblyName System.Drawing
function Get-RoundedPath([single]$x, [single]$y, [single]$w, [single]$h, [single]$r) {
    $p = New-Object Drawing.Drawing2D.GraphicsPath
    $d = 2 * $r
    $p.AddArc($x, $y, $d, $d, 180, 90); $p.AddArc($x + $w - $d, $y, $d, $d, 270, 90)
    $p.AddArc($x + $w - $d, $y + $h - $d, $d, $d, 0, 90); $p.AddArc($x, $y + $h - $d, $d, $d, 90, 90)
    $p.CloseFigure()
    return $p
}
$immagini = foreach ($lato in 256, 48, 32, 16) {
    $bmp = New-Object Drawing.Bitmap $lato, $lato
    $g = [Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'
    $g.ScaleTransform($lato / 256, $lato / 256)
    $sfondo = New-Object Drawing.Drawing2D.LinearGradientBrush (New-Object Drawing.Point 0, 0), (New-Object Drawing.Point 256, 256), ([Drawing.Color]::FromArgb(91, 91, 240)), ([Drawing.Color]::FromArgb(212, 75, 208))
    $g.FillPath($sfondo, (Get-RoundedPath 8 8 240 240 56))
    $penna = New-Object Drawing.Pen ([Drawing.Color]::White), 16
    $g.DrawPath($penna, (Get-RoundedPath 78 48 100 160 22))
    $g.FillRectangle([Drawing.Brushes]::White, 108, 176, 40, 10)
    $g.Dispose()
    $m = New-Object IO.MemoryStream
    $bmp.Save($m, [Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
    @{ lato = $lato; png = $m.ToArray() }
}
$ico = Join-Path $Cartella 'IPhoneClean.ico'
$w = New-Object IO.BinaryWriter ([IO.File]::Create($ico))
try {
    $w.Write([uint16]0); $w.Write([uint16]1); $w.Write([uint16]$immagini.Count)
    $posizione = 6 + 16 * $immagini.Count
    foreach ($i in $immagini) {
        $w.Write([byte]($i.lato % 256)); $w.Write([byte]($i.lato % 256)); $w.Write([byte]0); $w.Write([byte]0)
        $w.Write([uint16]1); $w.Write([uint16]32); $w.Write([uint32]$i.png.Length); $w.Write([uint32]$posizione)
        $posizione += $i.png.Length
    }
    foreach ($i in $immagini) { $w.Write([byte[]]$i.png) }
}
finally { $w.Dispose() }

$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
& $csc /nologo /target:winexe /platform:x64 "/out:$Cartella\IPhoneClean.exe" "/win32icon:$ico" `
    "/reference:$Cartella\Microsoft.Web.WebView2.Core.dll" "/reference:$Cartella\Microsoft.Web.WebView2.WinForms.dll" `
    /reference:System.Windows.Forms.dll /reference:System.Drawing.dll (Join-Path $PSScriptRoot 'Finestra.cs')
if ($LASTEXITCODE) { throw 'Compilazione della finestra non riuscita.' }
