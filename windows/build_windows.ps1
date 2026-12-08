# Builds the native Windows desktop app and zips the runnable folder.
# Requires Visual Studio 2022 with the "Desktop development with C++" workload.
$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

flutter build windows --release

$exe = Get-ChildItem (Join-Path $root 'build\windows') -Recurse -Filter 'Streamix.exe' -ErrorAction SilentlyContinue |
    Where-Object { $_.FullName -match 'Release' } |
    Select-Object -First 1
if (-not $exe) { throw 'Windows release executable not found. Did the build succeed?' }

$release = $exe.Directory.FullName
$zip = Join-Path (Split-Path -Parent $root) 'Streamix-windows-latest.zip'
if (Test-Path $zip) { Remove-Item $zip -Force }
Compress-Archive -Path (Join-Path $release '*') -DestinationPath $zip

Write-Host "Windows build: $release"
Write-Host "Zip:          $zip"
