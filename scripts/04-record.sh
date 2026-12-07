#!/usr/bin/env bash
# M1 step 4: record what the sync produced. Read-only.
set -euo pipefail
source "$(dirname "$0")/env.sh"
echo "brave-core: $(git -C "$BRAVE_CORE_DIR" rev-parse HEAD) $(git -C "$BRAVE_CORE_DIR" describe --tags --exact-match 2>/dev/null || true)"
echo "chromium src HEAD: $(git -C "$PROJECT_DIR/src" rev-parse HEAD) $(git -C "$PROJECT_DIR/src" describe --tags --exact-match 2>/dev/null || true)"
echo "chrome/VERSION: $(paste -sd. <(cut -d= -f2 "$PROJECT_DIR/src/chrome/VERSION"))"
df -h /
du -sh "$PROJECT_DIR/src" "$BRAVE_CORE_DIR" "$BUILD_ROOT" 2>/dev/null
