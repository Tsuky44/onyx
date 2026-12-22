# =============================================================================
# Construit le paquet .wgt autonome Samsung TV (Tizen) — équivalent PowerShell
# de scripts/build-tizen.sh.
#
# Embarque le bundle Flutter Web (STORE_BUILD=true, sans CDN externe),
# $WEBAPIS/webapis/webapis.js et hls.min.js en local pour soumission sur le
# Samsung Apps TV Seller Office.
#
# Variables optionnelles :
#   - $env:ONYX_VERSION           : version X.Y.Z (sinon app\pubspec.yaml)
#   - $env:TIZEN_PACKAGE_ID       : ID paquet 10 caractères (défaut : comtsukyon)
#   - $env:TIZEN_APP_ID           : ID app complet (défaut : <package>.Onyx)
#   - $env:TIZEN_SECURITY_PROFILE : profil de signature Tizen Studio
# =============================================================================

$ErrorActionPreference = "Stop"

$RootDir = Split-Path -Parent $PSScriptRoot
$AppDir = Join-Path $RootDir "app"
$SourceDir = Join-Path $AppDir "tizen"
$OutDir = Join-Path $AppDir "build\tizen"
$StageDir = Join-Path $OutDir "stage"
$HlsVersion = "1.4.10"
$HlsUrl = "https://cdnjs.cloudflare.com/ajax/libs/hls.js/$HlsVersion/hls.min.js"

if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
    throw "flutter introuvable dans le PATH."
}

$version = $env:ONYX_VERSION
if (-not $version) {
    $pubspec = Get-Content (Join-Path $AppDir "pubspec.yaml") -Raw
    if ($pubspec -notmatch '(?m)^version:\s*(\d+\.\d+\.\d+)') {
        throw "version introuvable dans app\pubspec.yaml"
    }
    $version = $Matches[1]
}
if ($version -notmatch '^\d+\.\d+\.\d+$') {
    throw "version invalide : '$version' (format attendu : X.Y.Z)"
}

Write-Host "1. Build Flutter Web autonome (STORE_BUILD=true) pour Tizen $version..." -ForegroundColor Yellow
Push-Location $AppDir
try {
    flutter build web --release --no-web-resources-cdn --pwa-strategy=none --dart-define=STORE_BUILD=true
    if ($LASTEXITCODE -ne 0) { throw "flutter build web a échoué" }
} finally {
    Pop-Location
}

Write-Host "2. Assemblage du paquet Tizen..." -ForegroundColor Yellow
if (Test-Path $StageDir) { Remove-Item $StageDir -Recurse -Force }
New-Item -ItemType Directory -Force -Path $StageDir | Out-Null
Copy-Item -Path (Join-Path $AppDir "build\web\*") -Destination $StageDir -Recurse -Force
Get-ChildItem -Path $StageDir -Filter "*.symbols" -Recurse | Remove-Item -Force
$expDir = Join-Path $StageDir "canvaskit\experimental_webparagraph"
if (Test-Path $expDir) { Remove-Item $expDir -Recurse -Force }

Copy-Item -Path (Join-Path $SourceDir "config.xml") -Destination (Join-Path $StageDir "config.xml") -Force
Copy-Item -Path (Join-Path $SourceDir "icon.png") -Destination (Join-Path $StageDir "icon.png") -Force

$utf8NoBom = New-Object System.Text.UTF8Encoding $false
$configPath = Join-Path $StageDir "config.xml"
$configXml = [System.IO.File]::ReadAllText($configPath, $utf8NoBom)
# Ne modifie que l'attribut version de <widget>, jamais <?xml version="1.0"?> ni required_version.
$configXml = [regex]::Replace(
    $configXml,
    '(<widget\b[^>]*\s)version="[^"]*"',
    ('$1version="' + $version + '"'),
    [System.Text.RegularExpressions.RegexOptions]::Singleline
)
if ($env:TIZEN_PACKAGE_ID) {
    $pkgId = $env:TIZEN_PACKAGE_ID
    $appId = if ($env:TIZEN_APP_ID) { $env:TIZEN_APP_ID } else { "$pkgId.Onyx" }
    $configXml = [regex]::Replace($configXml, '(<tizen:application\b[^>]*\s)id="[^"]*"', ('$1id="' + $appId + '"'))
    $configXml = [regex]::Replace($configXml, '(<tizen:application\b[^>]*\s)package="[^"]*"', ('$1package="' + $pkgId + '"'))
}
[System.IO.File]::WriteAllText($configPath, $configXml, $utf8NoBom)

$vendorHls = Join-Path $SourceDir "vendor\hls.min.js"
$stageHls = Join-Path $StageDir "hls.min.js"
if (Test-Path $vendorHls) {
    Copy-Item -Path $vendorHls -Destination $stageHls -Force
} else {
    Write-Host "3. Embarquement local de hls.js $HlsVersion (zéro CDN)..." -ForegroundColor Yellow
    try {
        Invoke-WebRequest -Uri $HlsUrl -OutFile $stageHls -UseBasicParsing
    } catch {
        Write-Warning "Téléchargement de hls.min.js impossible ($_) — repli CDN conservé."
        if (Test-Path $stageHls) { Remove-Item $stageHls -Force }
    }
}

$indexPath = Join-Path $StageDir "index.html"
$indexHtml = [System.IO.File]::ReadAllText($indexPath, $utf8NoBom)
# En file:// dans un .wgt, <base href="/"> pointe vers la racine du système TV.
$indexHtml = $indexHtml.Replace('<base href="/">', '<base href="./">')
if ($indexHtml -notmatch '\$WEBAPIS/webapis/webapis\.js') {
    $target = '  <script src="webos_remote.js"></script>'
    $inject = '  <script src="$WEBAPIS/webapis/webapis.js"></script>' + "`r`n" + $target
    $indexHtml = $indexHtml.Replace($target, $inject)
}
[System.IO.File]::WriteAllText($indexPath, $indexHtml, $utf8NoBom)

$wgt = Join-Path $OutDir "Onyx-$version-tizen.wgt"
if (Test-Path $wgt) { Remove-Item $wgt -Force }

Write-Host "4. Empaquetage .wgt..." -ForegroundColor Yellow
if ((Get-Command tizen -ErrorAction SilentlyContinue) -and $env:TIZEN_SECURITY_PROFILE) {
    # Dossier neuf : les paquets d'une version précédente restent dans $OutDir et
    # l'un d'eux serait pris pour celui que l'on vient de signer.
    $pkgDir = Join-Path $OutDir "pkg"
    if (Test-Path $pkgDir) { Remove-Item $pkgDir -Recurse -Force }
    New-Item -ItemType Directory -Force -Path $pkgDir | Out-Null
    tizen package -t wgt -s $env:TIZEN_SECURITY_PROFILE -o $pkgDir -- $StageDir
    if ($LASTEXITCODE -ne 0) { throw "tizen package a échoué" }
    $built = @(Get-ChildItem -Path $pkgDir -Filter "*.wgt")
    if ($built.Count -ne 1) { throw "tizen package n'a produit aucun .wgt" }
    Move-Item -Force $built[0].FullName $wgt
    Remove-Item $pkgDir -Recurse -Force
    Write-Host "Paquet signé prêt : $wgt" -ForegroundColor Green
} else {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [System.IO.Compression.ZipFile]::CreateFromDirectory($StageDir, $wgt)
    Write-Host "Paquet non signé généré : $wgt" -ForegroundColor Green
    Write-Host "Pour le signer avec votre certificat Samsung (Tizen Studio) :"
    Write-Host "  tizen package -t wgt -s <votre-profil> -o $OutDir -- $StageDir"
}
