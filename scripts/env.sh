# Shared settings for the M1 scripts. Sourced, not executed.
# The one place the frozen base is set:
BRAVE_TAG="v1.98.63"          # Brave Release channel, Chromium 156.0.8078.80
PNPM_VERSION="11.28.9"        # brave-core devEngines: pnpm >=11.11.0
NODE_RANGE=">=24.16.0 <25.0.0" # brave-core devEngines (informational)
TARGET_OS="android"
TARGET_ARCH="arm64"
BUILD_ROOT="${BUILD_ROOT:-$HOME/valor-build}"
PROJECT_DIR="$BUILD_ROOT/brave-browser"   # project folder; brave-core goes in src/brave
BRAVE_CORE_DIR="$PROJECT_DIR/src/brave"
LOG_DIR="$BUILD_ROOT/logs"
BRAVE_CORE_URL="https://github.com/brave/brave-core.git"

# measure NAME CMD...: runs CMD under /usr/bin/time -v and writes
# $LOG_DIR/NAME.time (time -v) and $LOG_DIR/NAME.summary (rc, df/du deltas).
measure() {
  local name="$1"; shift
  mkdir -p "$LOG_DIR"
  local df0 du0 df1 du1 rc t0 t1
  df0=$(df -B1 --output=used / | tail -1 | tr -d ' ')
  du0=$(du -sb "$BUILD_ROOT" 2>/dev/null | cut -f1 || echo 0)
  t0=$(date -Is)
  set +e
  /usr/bin/time -v -o "$LOG_DIR/$name.time" "$@"
  rc=$?
  set -e
  t1=$(date -Is)
  df1=$(df -B1 --output=used / | tail -1 | tr -d ' ')
  du1=$(du -sb "$BUILD_ROOT" 2>/dev/null | cut -f1 || echo 0)
  {
    echo "step=$name rc=$rc start=$t0 end=$t1"
    echo "df_used_delta_bytes=$((df1-df0)) df_used_delta_GiB=$(awk "BEGIN{printf \"%.2f\", ($df1-$df0)/1073741824}")"
    echo "du_build_root_before_GiB=$(awk "BEGIN{printf \"%.2f\", $du0/1073741824}") du_build_root_after_GiB=$(awk "BEGIN{printf \"%.2f\", $du1/1073741824}")"
    grep -E 'Elapsed \(wall clock\)|Maximum resident set size|Exit status' "$LOG_DIR/$name.time" || true
  } | tee "$LOG_DIR/$name.summary"
  return $rc
}
