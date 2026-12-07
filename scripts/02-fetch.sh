#!/usr/bin/env bash
# M1 step 3a: clone brave-core at $BRAVE_TAG into $PROJECT_DIR/src/brave.
# brave/brave-browser no longer holds build scripts (its README: "not needed for
# building"); brave-core's README says clone brave-core into <project>/src/brave.
set -euo pipefail
source "$(dirname "$0")/env.sh"
mkdir -p "$PROJECT_DIR/src" "$LOG_DIR"
if [ ! -d "$BRAVE_CORE_DIR/.git" ]; then
  git clone --branch "$BRAVE_TAG" "$BRAVE_CORE_URL" "$BRAVE_CORE_DIR"
else
  git -C "$BRAVE_CORE_DIR" fetch origin "refs/tags/$BRAVE_TAG:refs/tags/$BRAVE_TAG"
  git -C "$BRAVE_CORE_DIR" checkout --detach "$BRAVE_TAG"
fi
echo "brave-core HEAD: $(git -C "$BRAVE_CORE_DIR" rev-parse HEAD) ($(git -C "$BRAVE_CORE_DIR" describe --tags --exact-match))"
