# Builds the desktop CloudStream extension host and the trimmed Java 17 runtime
# used by the Windows release.
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File tool\build_exthost.ps1 [-Force]
#
# Outputs:
#   desktop_ext_host\build\dist\streamix-exthost.jar
#   desktop_ext_host\runtime\bin\java.exe   (jlink runtime, ~41 MB)
param(
    [switch]$Force
)
$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$host_dir = Join-Path $root 'desktop_ext_host'
$jar = Join-Path $host_dir 'build\dist\streamix-exthost.jar'
$runtime = Join-Path $host_dir 'runtime'

if (-not $env:JAVA_HOME) { $env:JAVA_HOME = 'C:\Program Files\Java\jdk-17' }
$jdk = $env:JAVA_HOME
if (-not (Test-Path (Join-Path $jdk 'bin\java.exe'))) {
    throw "JDK 17 not found at $jdk. Set JAVA_HOME first."
}

Push-Location $host_dir
try {
    & .\gradlew.bat fatJar --console=plain
    if ($LASTEXITCODE -ne 0) { throw 'desktop_ext_host fatJar failed.' }
} finally {
    Pop-Location
}
if (-not (Test-Path $jar)) { throw "Missing $jar after fatJar." }
Write-Host "Host jar: $jar ($([math]::Round((Get-Item $jar).Length / 1MB, 1)) MB)"

if ($Force -and (Test-Path $runtime)) { Remove-Item $runtime -Recurse -Force }
if (-not (Test-Path (Join-Path $runtime 'bin\java.exe'))) {
    & (Join-Path $jdk 'bin\jlink.exe') `
        --add-modules java.base,java.logging,java.xml,java.naming,java.sql,java.desktop,java.net.http,jdk.unsupported,jdk.crypto.ec,jdk.zipfs `
        --strip-debug --no-header-files --no-man-pages --compress=2 `
        --output $runtime
    if ($LASTEXITCODE -ne 0) { throw 'jlink failed.' }
}
Write-Host "Runtime:  $runtime"
