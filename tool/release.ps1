# One-shot release build for Streamix: analyze, test, extension host, Windows
# installer + portable zip, Android APK, versioned copies in ..\dist\v<version>
# and SHA-256 hashes.
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File tool\release.ps1 [-SkipTests] [-SkipAndroid] [-SkipWindows]
#
# Builds run strictly one after another: this machine does not have the RAM for
# a Gradle APK build and the Flutter Windows build at the same time.
param(
    [switch]$SkipTests,
    [switch]$SkipAndroid,
    [switch]$SkipWindows
)
$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$outer = Split-Path -Parent $root
Set-Location $root

if (-not $env:PUB_CACHE) { $env:PUB_CACHE = 'C:\Users\DELL\AppData\Local\Pub\Cache' }
if (-not $env:JAVA_HOME) { $env:JAVA_HOME = 'C:\Program Files\Java\jdk-17' }
if (-not $env:GRADLE_USER_HOME) { $env:GRADLE_USER_HOME = 'D:\gradle-home' }
if (-not $env:TEMP) { $env:TEMP = 'D:\temp'; $env:TMP = 'D:\temp' }
$flutter = 'D:\flutter\bin\flutter.bat'
$dart = 'D:\flutter\bin\dart.bat'
$makensis = 'D:\Tools\NSIS\makensis.exe'

$version = (Select-String -Path (Join-Path $root 'lib\app_version.dart') -Pattern "kAppVersion = '([^']+)'").Matches[0].Groups[1].Value
$build = (Select-String -Path (Join-Path $root 'lib\app_version.dart') -Pattern "kAppBuild = '([^']+)'").Matches[0].Groups[1].Value
Write-Host "Releasing Streamix $version+$build"

& $dart analyze lib test
if ($LASTEXITCODE -ne 0) { throw 'dart analyze reported errors.' }
if (-not $SkipTests) {
    & $flutter test
    if ($LASTEXITCODE -ne 0) { throw 'flutter test failed.' }
}

if (-not $SkipWindows) {
    & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'tool\build_exthost.ps1')
    if ($LASTEXITCODE -ne 0) { throw 'Extension host build failed.' }
    & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'windows\build_windows.ps1')
    if ($LASTEXITCODE -ne 0) { throw 'Windows build failed.' }
    & $makensis (Join-Path $outer 'installer\Streamix.nsi')
    if ($LASTEXITCODE -ne 0) { throw 'NSIS build failed.' }
}

if (-not $SkipAndroid) {
    # Stop Gradle daemons / stray JVMs before the APK build so memory is free.
    Get-Process java -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    & $flutter build apk --release
    if ($LASTEXITCODE -ne 0) { throw 'APK build failed.' }
}

$dist = Join-Path $outer "dist\v$version"
New-Item -ItemType Directory -Force $dist | Out-Null
$outputs = @()
if (-not $SkipAndroid) {
    Copy-Item (Join-Path $root 'build\app\outputs\flutter-apk\app-release.apk') (Join-Path $outer 'Streamix-flutter-latest.apk') -Force
    Copy-Item (Join-Path $outer 'Streamix-flutter-latest.apk') (Join-Path $outer 'Streamix-androidtv-latest.apk') -Force
    $outputs += (Join-Path $outer 'Streamix-flutter-latest.apk')
}
if (-not $SkipWindows) {
    $outputs += (Join-Path $outer 'StreamixSetup.exe')
    $outputs += (Join-Path $outer 'Streamix-windows-latest.zip')
}
foreach ($file in $outputs) {
    Copy-Item $file $dist -Force
    $hash = (Get-FileHash $file -Algorithm SHA256).Hash
    $size = [math]::Round((Get-Item $file).Length / 1MB, 2)
    Write-Host ("{0}  {1} MB  SHA256 {2}" -f (Split-Path -Leaf $file), $size, $hash)
}
Write-Host "Versioned copies: $dist"
