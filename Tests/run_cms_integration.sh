#!/usr/bin/env bash
# 在 macOS 上运行 CmsClient 对本地模拟采集服务的端到端冒烟测试。
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PORT=18765
python3 "$ROOT/Tests/mock_cms_server.py" "$PORT" &
MOCK_PID=$!
trap 'kill "$MOCK_PID" 2>/dev/null || true' EXIT
sleep 0.8
OUT="${TMPDIR:-/tmp}/cms_smoke"
swiftc -swift-version 5 -O -o "$OUT" \
  "$ROOT/Sources/Models/CmsModels.swift" \
  "$ROOT/Sources/Models/TVBoxModels.swift" \
  "$ROOT/Sources/Models/LiveModels.swift" \
  "$ROOT/Sources/Models/SearchModels.swift" \
  "$ROOT/Sources/Models/EpisodeModels.swift" \
  "$ROOT/Sources/Models/LineFollowModels.swift" \
  "$ROOT/Sources/Services/CmsParser.swift" \
  "$ROOT/Sources/Services/CmsClient.swift" \
  "$ROOT/Sources/Services/SubscriptionLoader.swift" \
  "$ROOT/Tests/cms_client_smoke/main.swift"
"$OUT" "http://127.0.0.1:$PORT"
