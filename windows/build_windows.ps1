# Builds the native Windows desktop app, bundles the CloudStream extension
# runtime (fat jar + trimmed JRE) and zips the runnable folder.
# Requires Visual Studio 2022 with the "Desktop development with C++" workload.
#
# The extension runtime is built separately from desktop_ext_host:
#   cd desktop_ext_host; .\gradlew.bat fatJar
#   jlink --add-modules java.base,java.logging,java.xml,java.naming,java.sql,java.desktop,java.net.http,jdk.unsupported,jdk.crypto.ec,jdk.zipfs `
#     --strip-debug --no-header-files --no-man-pages --compress=2 --output runtime
$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

if (-not (Test-Path (Join-Path $root 'desktop_ext_host\build\dist\streamix-exthost.jar'))) {
    throw 'Missing desktop_ext_host\build\dist\streamix-exthost.jar. Build it with: cd desktop_ext_host; .\gradlew.bat fatJar'
}
if (-not (Test-Path (Join-Path $root 'desktop_ext_host\runtime\bin\java.exe'))) {
    throw 'Missing desktop_ext_host\runtime. Create it with jlink (see header comment).'
}

flutter build windows --release

$exe = Get-ChildItem (Join-Path $root 'build\windows') -Recurse -Filter 'Streamix.exe' -ErrorAction SilentlyContinue |
    Where-Object { $_.FullName -match 'Release' } |
    Select-Object -First 1
if (-not $exe) { throw 'Windows release executable not found. Did the build succeed?' }

$release = $exe.Directory.FullName

# Stage the extension runtime next to Streamix.exe: lib/services/extension_bridge.dart
# looks for <exe>\exthost\streamix-exthost.jar and <exe>\exthost\runtime\bin\java.exe.
$exthost = Join-Path $release 'exthost'
if (Test-Path $exthost) { Remove-Item $exthost -Recurse -Force }
New-Item -ItemType Directory -Force (Join-Path $exthost 'runtime') | Out-Null
Copy-Item (Join-Path $root 'desktop_ext_host\build\dist\streamix-exthost.jar') (Join-Path $exthost 'streamix-exthost.jar')
Copy-Item (Join-Path $root 'desktop_ext_host\runtime\*') (Join-Path $exthost 'runtime') -Recurse

$zip = Join-Path (Split-Path -Parent $root) 'Streamix-windows-latest.zip'
if (Test-Path $zip) { Remove-Item $zip -Force }
Compress-Archive -Path (Join-Path $release '*') -DestinationPath $zip

Write-Host "Windows build: $release"
Write-Host "Zip:          $zip"
