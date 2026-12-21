# Compile and run pure-parser smoke tests for ArcaneIOS on Windows.
# Requires: winget install Swift.Toolchain  (plus MSVC Build Tools + Windows SDK, installed with the toolchain dependencies)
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
$outDir = Join-Path $env:TEMP 'arcaneios-parser-smoke'
New-Item -ItemType Directory -Force -Path $outDir | Out-Null

$sources = @(
  (Join-Path $root 'Sources\Models\CmsModels.swift'),
  (Join-Path $root 'Sources\Models\TVBoxModels.swift'),
  (Join-Path $root 'Sources\Models\LiveModels.swift'),
  (Join-Path $root 'Sources\Models\SearchModels.swift'),
  (Join-Path $root 'Sources\Models\EpisodeModels.swift'),
  (Join-Path $root 'Sources\Models\LineFollowModels.swift'),
  (Join-Path $root 'Sources\Models\WatchStats.swift'),
  (Join-Path $root 'Sources\Models\BackupModels.swift'),
  (Join-Path $root 'Sources\Models\ThemeModels.swift'),
  (Join-Path $root 'Sources\Models\BadgeModels.swift'),
  (Join-Path $root 'Sources\Models\DownloadModels.swift'),
  (Join-Path $root 'Sources\Models\EpgModels.swift'),
  (Join-Path $root 'Sources\Models\PlaybackTrackModels.swift'),
  (Join-Path $root 'Sources\Models\TrackingModels.swift'),
  (Join-Path $root 'Sources\Models\PlaybackTools.swift'),
  (Join-Path $root 'Sources\Models\DanmakuModels.swift'),
  (Join-Path $root 'Sources\Models\HistoryTools.swift'),
  (Join-Path $root 'Sources\Models\WatchDurationModels.swift'),
  (Join-Path $root 'Sources\Models\CacheTools.swift'),
  (Join-Path $root 'Sources\Models\HomeRecommendModels.swift'),
  (Join-Path $root 'Sources\Models\LogModels.swift'),
  (Join-Path $root 'Sources\Models\WebHomeModels.swift'),
  (Join-Path $root 'Sources\Models\ModMiscModels.swift'),
  (Join-Path $root 'Sources\Models\MediaLibraryModels.swift'),
  (Join-Path $root 'Sources\Models\PureSwipeModels.swift'),
  (Join-Path $root 'Sources\Models\SubtitleModels.swift'),
  (Join-Path $root 'Sources\Models\CastingModels.swift'),
  (Join-Path $root 'Sources\Models\DoubanModels.swift'),
  (Join-Path $root 'Sources\Models\TmdbModels.swift'),
  (Join-Path $root 'Sources\Models\WebDavModels.swift'),
  (Join-Path $root 'Sources\Models\PythonSourceModels.swift'),
  (Join-Path $root 'Sources\Models\AnimationModels.swift'),
  (Join-Path $root 'Sources\Models\KeyControlModels.swift'),
  (Join-Path $root 'Sources\Models\PreloadModels.swift'),
  (Join-Path $root 'Sources\Models\MiniPlayerModels.swift'),
  (Join-Path $root 'Sources\Models\LiveBatchModels.swift'),
  (Join-Path $root 'Sources\Models\HotSearchModels.swift'),
  (Join-Path $root 'Sources\Models\OtherSourcesModels.swift'),
  (Join-Path $root 'Sources\Models\LiveSearchModels.swift'),
  (Join-Path $root 'Sources\Models\ScheduleModels.swift'),
  (Join-Path $root 'Sources\Models\GestureModels.swift'),
  (Join-Path $root 'Sources\Models\SubtitleStyleModels.swift'),
  (Join-Path $root 'Sources\Models\BadgePackModels.swift'),
  (Join-Path $root 'Sources\Models\PosterPoolModels.swift'),
  (Join-Path $root 'Sources\Services\CmsParser.swift'),
  (Join-Path $root 'Sources\Services\BadgePackService.swift'),
  (Join-Path $root 'Sources\Services\CmsClient.swift'),
  (Join-Path $root 'Sources\Services\SubscriptionLoader.swift'),
  (Join-Path $root 'Tests\parser_smoke\main.swift')
)
$exe = Join-Path $outDir 'parser_smoke.exe'
& swiftc -sdk $sdk -swift-version 5 -O -o $exe @sources
if ($LASTEXITCODE -ne 0) { throw "swiftc failed (exit $LASTEXITCODE)" }
& $exe
exit $LASTEXITCODE
