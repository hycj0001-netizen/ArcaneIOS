#!/usr/bin/env bash
# 在 macOS 上编译并运行纯解析逻辑冒烟测试（CI 中也走同一套源码）。
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${TMPDIR:-/tmp}/parser_smoke"
swiftc -swift-version 5 -O -o "$OUT" \
  "$ROOT/Sources/Models/CmsModels.swift" \
  "$ROOT/Sources/Models/TVBoxModels.swift" \
  "$ROOT/Sources/Models/LiveModels.swift" \
  "$ROOT/Sources/Models/SearchModels.swift" \
  "$ROOT/Sources/Models/EpisodeModels.swift" \
  "$ROOT/Sources/Models/LineFollowModels.swift" \
  "$ROOT/Sources/Models/WatchStats.swift" \
  "$ROOT/Sources/Models/BackupModels.swift" \
  "$ROOT/Sources/Models/ThemeModels.swift" \
  "$ROOT/Sources/Models/BadgeModels.swift" \
  "$ROOT/Sources/Models/DownloadModels.swift" \
  "$ROOT/Sources/Models/EpgModels.swift" \
  "$ROOT/Sources/Models/PlaybackTrackModels.swift" \
  "$ROOT/Sources/Models/TrackingModels.swift" \
  "$ROOT/Sources/Models/PlaybackTools.swift" \
  "$ROOT/Sources/Models/DanmakuModels.swift" \
  "$ROOT/Sources/Models/HistoryTools.swift" \
  "$ROOT/Sources/Models/WatchDurationModels.swift" \
  "$ROOT/Sources/Models/CacheTools.swift" \
  "$ROOT/Sources/Models/HomeRecommendModels.swift" \
  "$ROOT/Sources/Models/LogModels.swift" \
  "$ROOT/Sources/Models/WebHomeModels.swift" \
  "$ROOT/Sources/Models/ModMiscModels.swift" \
  "$ROOT/Sources/Models/MediaLibraryModels.swift" \
  "$ROOT/Sources/Models/PureSwipeModels.swift" \
  "$ROOT/Sources/Models/SubtitleModels.swift" \
  "$ROOT/Sources/Models/CastingModels.swift" \
  "$ROOT/Sources/Models/DoubanModels.swift" \
  "$ROOT/Sources/Models/TmdbModels.swift" \
  "$ROOT/Sources/Models/WebDavModels.swift" \
  "$ROOT/Sources/Models/PythonSourceModels.swift" \
  "$ROOT/Sources/Models/AnimationModels.swift" \
  "$ROOT/Sources/Models/KeyControlModels.swift" \
  "$ROOT/Sources/Models/PreloadModels.swift" \
  "$ROOT/Sources/Models/MiniPlayerModels.swift" \
  "$ROOT/Sources/Models/LiveBatchModels.swift" \
  "$ROOT/Sources/Models/HotSearchModels.swift" \
  "$ROOT/Sources/Models/OtherSourcesModels.swift" \
  "$ROOT/Sources/Models/LiveSearchModels.swift" \
  "$ROOT/Sources/Models/ScheduleModels.swift" \
  "$ROOT/Sources/Models/GestureModels.swift" \
  "$ROOT/Sources/Models/SubtitleStyleModels.swift" \
  "$ROOT/Sources/Models/BadgePackModels.swift" \
  "$ROOT/Sources/Models/PosterPoolModels.swift" \
  "$ROOT/Sources/Services/CmsParser.swift" \
  "$ROOT/Sources/Services/BadgePackService.swift" \
  "$ROOT/Sources/Services/CmsClient.swift" \
  "$ROOT/Sources/Services/SubscriptionLoader.swift" \
  "$ROOT/Tests/parser_smoke/main.swift"
"$OUT"
