#!/usr/bin/env bash
# M1 step 1a: report host resources and tool versions. Read-only.
set -euo pipefail
source "$(dirname "$0")/env.sh"
echo "== date: $(date -Is)"
echo "== nproc: $(nproc)"
echo "== free -g"; free -g
echo "== df -h / (target fs for $BUILD_ROOT)"; df -h /
echo "== OS"; grep -E '^(NAME|VERSION)=' /etc/os-release; uname -r
for c in git python3 python node npm pnpm java; do
  if command -v "$c" >/dev/null; then printf '%-8s %s (%s)\n' "$c" "$("$c" --version 2>&1 | head -1)" "$(command -v "$c")"
  else printf '%-8s MISSING\n' "$c"; fi
done
echo "== requirements (wiki Android-Development-Environment + brave-core $BRAVE_TAG package.json devEngines)"
echo "   git >= 2.41, python3, node $NODE_RANGE, pnpm >= 11.11.0; Chromium Android: x86-64 Linux, >=16 GB RAM, >=100 GB disk"
fail=0
git_v=$(git --version | awk '{print $3}')
[ "$(printf '%s\n2.41\n' "$git_v" | sort -V | head -1)" = "2.41" ] || { echo "FAIL git $git_v < 2.41"; fail=1; }
node_v=$(node --version 2>/dev/null | tr -d v || echo 0)
case "$node_v" in 24.*) [ "$(printf '%s\n24.16.0\n' "$node_v" | sort -V | head -1)" = "24.16.0" ] || { echo "FAIL node $node_v"; fail=1; };; *) echo "FAIL node $node_v not 24.x"; fail=1;; esac
[ "$(nproc)" -ge 8 ] || { echo "FAIL nproc"; fail=1; }
mem_g=$(free -g | awk '/^Mem:/{print $2}'); [ "$mem_g" -ge 16 ] || { echo "FAIL RAM ${mem_g}G"; fail=1; }
avail_g=$(df -BG --output=avail / | tail -1 | tr -dc 0-9); [ "$avail_g" -ge 300 ] || { echo "FAIL disk ${avail_g}G"; fail=1; }
[ "$fail" = 0 ] && echo "== FIT: OK" || { echo "== FIT: FAIL"; exit 1; }
