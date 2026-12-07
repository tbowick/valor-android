#!/usr/bin/env bash
# M1 step 3b: pnpm run init for Android arm64 (downloads Chromium + deps, hours).
# Syntax per brave-core README: pnpm run init --target_os=android --target_arch=arm
# Run in background:  nohup scripts/03-init.sh > ~/valor-build/logs/03-init.log 2>&1 &
# Re-running is safe: init resumes/forces the same refs.
set -euo pipefail
source "$(dirname "$0")/env.sh"
cd "$BRAVE_CORE_DIR"
[ "$(git describe --tags --exact-match)" = "$BRAVE_TAG" ] || { echo "src/brave is not at $BRAVE_TAG"; exit 1; }
measure 03-init pnpm run init --target_os="$TARGET_OS" --target_arch="$TARGET_ARCH"
