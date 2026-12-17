# Compile and run pure-parser smoke tests for ArcaneIOS on Windows.
# Requires the Swift for Windows toolchain: winget install Swift.Toolchain
$ErrorActionPreference = 'Stop'
$swiftBin = Get-ChildItem "$env:LOCALAPPDATA\Programs\Swift\Toolchains" -Recurse -Filter swiftc.exe -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty DirectoryName
if (-not $swiftBin) { throw 'swiftc.exe not found. Install Swift.Toolchain first.' }
$env:Path = "$swiftBin;" + $env:Path

$root = Split-Path -Parent $PSScriptRoot
$outDir = Join-Path $env:TEMP 'arcaneios-parser-smoke'
New-Item -ItemType Directory -Force -Path $outDir | Out-Null

$sources = @(
  (Join-Path $root 'Sources\Models\CmsModels.swift'),
  (Join-Path $root 'Sources\Models\TVBoxModels.swift'),
  (Join-Path $root 'Sources\Services\CmsParser.swift'),
  (Join-Path $root 'Sources\Services\CmsClient.swift'),
  (Join-Path $root 'Tests\parser_smoke\main.swift')
)
$exe = Join-Path $outDir 'parser_smoke.exe'
& swiftc -swift-version 5 -O -o $exe @sources
if ($LASTEXITCODE -ne 0) { throw "swiftc failed (exit $LASTEXITCODE)" }
& $exe
exit $LASTEXITCODE
