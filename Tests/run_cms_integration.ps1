# End-to-end smoke test of CmsClient against a local mock TVBox/FongMi CMS server.
# Requires Swift for Windows toolchain (winget install Swift.Toolchain) and Python 3 on PATH.
$ErrorActionPreference = 'Stop'
$base = "$env:LOCALAPPDATA\Programs\Swift"
$swiftBin = Get-ChildItem "$base\Toolchains" -Recurse -Filter swiftc.exe -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty DirectoryName
if (-not $swiftBin) { throw 'swiftc.exe not found. Install Swift.Toolchain first.' }
$platform = Get-ChildItem "$base\Platforms" -Directory | Select-Object -First 1
$sdk = Get-ChildItem $platform.FullName -Recurse -Filter 'Windows.sdk' -Directory | Select-Object -First 1 -ExpandProperty FullName
$runtime = Get-ChildItem "$base\Runtimes" -Directory | Select-Object -First 1
$env:Path = "$swiftBin;$($runtime.FullName)\usr\bin;" + $env:Path
$env:SDKROOT = $sdk

$root = Split-Path -Parent $PSScriptRoot
$outDir = Join-Path $env:TEMP 'arcaneios-cms-smoke'
New-Item -ItemType Directory -Force -Path $outDir | Out-Null

$sources = @(
  (Join-Path $root 'Sources\Models\CmsModels.swift'),
  (Join-Path $root 'Sources\Models\TVBoxModels.swift'),
  (Join-Path $root 'Sources\Models\LiveModels.swift'),
  (Join-Path $root 'Sources\Models\SearchModels.swift'),
  (Join-Path $root 'Sources\Models\EpisodeModels.swift'),
  (Join-Path $root 'Sources\Models\LineFollowModels.swift'),
  (Join-Path $root 'Sources\Services\CmsParser.swift'),
  (Join-Path $root 'Sources\Services\CmsClient.swift'),
  (Join-Path $root 'Sources\Services\SubscriptionLoader.swift'),
  (Join-Path $root 'Tests\cms_client_smoke\main.swift')
)
$exe = Join-Path $outDir 'cms_smoke.exe'
& swiftc -sdk $sdk -swift-version 5 -O -o $exe @sources
if ($LASTEXITCODE -ne 0) { throw "swiftc failed (exit $LASTEXITCODE)" }

$port = 18765
$mockScript = Join-Path $root 'Tests\mock_cms_server.py'
$server = Start-Process -FilePath 'python' -ArgumentList @("`"$mockScript`"", "$port") -PassThru -WindowStyle Hidden
try {
  Start-Sleep -Milliseconds 800
  if ($server.HasExited) { throw "mock server exited with code $($server.ExitCode)" }
  & $exe "http://127.0.0.1:$port"
  $code = $LASTEXITCODE
} finally {
  if (-not $server.HasExited) { Stop-Process -Id $server.Id -Force -ErrorAction SilentlyContinue }
}
exit $code
