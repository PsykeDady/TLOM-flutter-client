# Builds the Windows release on a Windows host and zips it in dist\.
# Needs: FVM with the pinned SDK (.fvmrc) or Flutter SDK on PATH, Visual Studio 2022
# "Desktop development with C++" INCLUDING the "C++ ATL for latest build tools" component
# (required by flutter_secure_storage_windows).
#   powershell -ExecutionPolicy Bypass -File tool\build_windows.ps1
$ErrorActionPreference = 'Stop'
Set-Location (Join-Path $PSScriptRoot '..')

$defines = @()
foreach ($name in 'TLOM_API_URL', 'TLOM_OIDC_AUTHORITY', 'TLOM_OIDC_CLIENT_ID', 'TLOM_DEV_TOOLS') {
  $value = [Environment]::GetEnvironmentVariable($name)
  if ($value) { $defines += "--dart-define=$name=$value" }
}
$useFvm = (-not $env:FLUTTER_HOME) -and (Test-Path .fvmrc) -and (Get-Command fvm -ErrorAction SilentlyContinue)
if ($useFvm) {
  fvm flutter build windows --release @defines
} else {
  flutter build windows --release @defines
}
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

$version = (Select-String -Path pubspec.yaml -Pattern '^version:\s*([^+\s]+)').Matches[0].Groups[1].Value
New-Item -ItemType Directory -Force dist | Out-Null
$zip = "dist\tlom-client-$version-windows-x64.zip"
Compress-Archive -Force -Path build\windows\x64\runner\Release\* -DestinationPath $zip
Write-Host "Built $zip"
