#!/usr/bin/env bash
# Apply (default) or verify (--verify) the Valor patch series (patches/series)
# on the tree in ~/valor-build/brave-browser/src. valor-shields-* patches are
# written against brave-core (src/brave); the others against Chromium (src).
#
#   scripts/04-apply-patches.sh            apply what is missing; idempotent
#   scripts/04-apply-patches.sh --verify   read-only; exit 0 only if all patches
#                                          are applied and the patched files
#                                          match patches/TREE-SHA256SUMS
#
# Run --verify as the first step of every M4 build and signing run, and rerun
# this script (without --verify) after every Brave sync: `gclient sync --reset`
# can revert the tracked files and leave the new untracked files (0223's,
# valor-shields-0001's) behind.
# Never uses sudo. Output also goes to $LOG_DIR/04-apply-patches-<mode>-<time>-<pid>.log.
set -euo pipefail
# shellcheck source=scripts/env.sh
source "$(dirname "$0")/env.sh"

MODE="apply"
case "${1:-}" in
  "") ;;
  --verify) MODE="verify" ;;
  *) echo "usage: $0 [--verify]" >&2; exit 2 ;;
esac

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
PATCH_DIR="$REPO_DIR/patches"
SRC="$PROJECT_DIR/src"
EXPECTED_CHROMIUM_COMMIT="fb096c0011f9d50f0a264a9376420cdea9c421e3"   # 156.0.8078.80
EXPECTED_BRAVE_CORE_COMMIT="cc92146ef17860a4511f7de658b078128dbaad53" # v1.98.63
EXPECTED_PATCH_COUNT=7

mkdir -p "$LOG_DIR"
# R21: nanoseconds plus PID, so two runs in the same second get separate logs.
LOG="$LOG_DIR/04-apply-patches-$MODE-$(date +%Y%m%d-%H%M%S-%N)-$$.log"
exec > >(tee -a "$LOG") 2>&1
echo "== $(date -Is) $MODE Valor patch series; log: $LOG"

die() { echo "FAIL: $*"; exit 1; }
# patch_root P: the tree P is written against, relative to $SRC.
patch_root() { case "$(basename "$1")" in valor-shields-*) echo brave ;; *) echo . ;; esac; }
# gapply ROOT ARGS...: git apply in $SRC/ROOT, with the same settings for
# everyone, whatever their git config says.
gapply() { local root="$1"; shift; git -C "$SRC/$root" -c apply.whitespace=nowarn apply "$@"; }
# touched P / created P: the files P changes / creates, relative to $SRC.
prefix() { [ "$1" = . ] || printf '%s/' "$1"; }
touched() { local r; r="$(patch_root "$1")"; gapply "$r" --numstat "$1" | cut -f3 | sed "s|^|$(prefix "$r")|"; }
created() { local r; r="$(patch_root "$1")"; gapply "$r" --summary "$1" | awk '$1 == "create" {print $4}' | sed "s|^|$(prefix "$r")|"; }
# patch_files FN P...: FN (touched or created) for each P; fails if any call
# fails. Callers run it in $(...) and die on failure, then mapfile the result:
# mapfile < <(...) on its own would hide a failed git apply.
patch_files() { local fn="$1" f; shift; for f in "$@"; do "$fn" "$f" || return 1; done; }

# 1. The tree must be the frozen base.
[ -d "$SRC/.git" ] || die "$SRC is not a git checkout"
# Everything below reaches brave-core as $SRC/brave; env.sh must agree.
[ "${BRAVE_CORE_DIR:-}" -ef "$SRC/brave" ] || die "BRAVE_CORE_DIR is not $SRC/brave"
chromium_head="$(git -C "$SRC" rev-parse HEAD)"
brave_head="$(git -C "$BRAVE_CORE_DIR" rev-parse HEAD)"
[ "$chromium_head" = "$EXPECTED_CHROMIUM_COMMIT" ] || die "Chromium src is at $chromium_head, expected $EXPECTED_CHROMIUM_COMMIT"
[ "$brave_head" = "$EXPECTED_BRAVE_CORE_COMMIT" ] || die "brave-core is at $brave_head, expected $EXPECTED_BRAVE_CORE_COMMIT"
echo "base OK: chromium $chromium_head, brave-core $brave_head"

# 2. The patch files and the series list must be the reviewed ones (R9).
#    SHA256SUMS covers `series` itself and every patch named in it.
(cd "$PATCH_DIR" && sha256sum --quiet --strict -c SHA256SUMS) || die "patches/SHA256SUMS mismatch"
grep -q '  series$' "$PATCH_DIR/SHA256SUMS" || die "patches/SHA256SUMS does not cover series"
mapfile -t SERIES < <(sed -e 's/#.*//' -e 's/[[:space:]]*$//' -e '/^$/d' "$PATCH_DIR/series")
[ "${#SERIES[@]}" -eq "$EXPECTED_PATCH_COUNT" ] || die "patches/series lists ${#SERIES[@]} patches, expected $EXPECTED_PATCH_COUNT"
for p in "${SERIES[@]}"; do
  grep -qF "  $p" "$PATCH_DIR/SHA256SUMS" || die "$p is in series but not in SHA256SUMS"
done
ALL=()
for p in "${SERIES[@]}"; do ALL+=("$PATCH_DIR/$p"); done
# Chromium-rooted patches first, then brave-core-rooted ones (step 5 relies on it).
seen_brave=""
for f in "${ALL[@]}"; do
  if [ "$(patch_root "$f")" = brave ]; then seen_brave=1
  elif [ -n "$seen_brave" ]; then die "$(basename "$f") (Chromium) comes after a brave-core patch in series"; fi
done
echo "series: ${#SERIES[@]} patches, checksums OK"

# Paths the series touches, read from the patches.
list="$(patch_files touched "${ALL[@]}")" || die "git apply --numstat failed"
mapfile -t TOUCHED < <(printf '%s\n' "$list" | sed '/^$/d' | sort -u)

# TREE-SHA256SUMS must list exactly the files the series touches, once each (C12, K19).
mapfile -t TREE_LISTED < <(sed -n 's/^[0-9a-f]\{64\}  //p' "$PATCH_DIR/TREE-SHA256SUMS" | sort)
[ "${#TOUCHED[@]}" -gt 0 ] || die "could not read the file list from the patches"
[ "${#TREE_LISTED[@]}" -eq "$(wc -l < "$PATCH_DIR/TREE-SHA256SUMS")" ] \
  || die "patches/TREE-SHA256SUMS has lines that are not '<sha256>  <path>'"
[ "$(printf '%s\n' "${TREE_LISTED[@]}")" = "$(printf '%s\n' "${TOUCHED[@]}")" ] \
  || die "patches/TREE-SHA256SUMS lists different files than the series touches:
$(diff <(printf '%s\n' "${TOUCHED[@]}") <(printf '%s\n' "${TREE_LISTED[@]}") || true)"
echo "tree list OK: ${#TOUCHED[@]} files"

# Hashes of the patched files must equal patches/TREE-SHA256SUMS (R11).
check_tree_hashes() {
  echo "patched-file sha256 (expected values in patches/TREE-SHA256SUMS):"
  (cd "$SRC" && sha256sum "${TOUCHED[@]}") || die "patched file missing (see the sha256sum error above)"
  (cd "$SRC" && sha256sum --quiet --strict -c "$PATCH_DIR/TREE-SHA256SUMS") \
    || die "patched files differ from patches/TREE-SHA256SUMS (hand edits outside the hunks?)"
  echo "tree hashes OK"
}

# 3. Work out which patches are already applied. Per tree (Chromium, brave-core),
#    applied patches must form a prefix of that tree's patches in the series;
#    anything else means the tree was changed by hand.
pending=(); applied=(); pending_roots=" "
for f in "${ALL[@]}"; do
  root="$(patch_root "$f")"
  if gapply "$root" --reverse --check "$f" 2>/dev/null; then
    case "$pending_roots" in *" $root "*)
      die "$(basename "$f") is applied but an earlier patch on the same tree is not; fix the tree by hand" ;;
    esac
    echo "already applied: $(basename "$f")"
    applied+=("$f")
  else
    pending+=("$f"); pending_roots+="$root "
  fi
done

if [ "${#pending[@]}" -eq 0 ]; then
  check_tree_hashes
  echo "== OK: all ${#SERIES[@]} patches applied ($MODE)"
  exit 0
fi

# R8: the state a Brave re-sync leaves behind. Tracked files are reverted but
# a pending patch's new file (0223's, valor-shields-0001's) is still there, so
# neither the forward nor the reverse check passes. Say exactly what to do.
list="$(patch_files created "${pending[@]}")" || die "git apply --summary failed"
mapfile -t NEW_FILES < <(printf '%s\n' "$list" | sed '/^$/d' | sort -u)
for n in "${NEW_FILES[@]}"; do
  if [ -e "$SRC/$n" ] || [ -L "$SRC/$n" ]; then
    die "the tree is not patched (probably reverted by a sync) but $n is left over from an earlier apply.
      Fix: rm '$SRC/$n' and rerun scripts/04-apply-patches.sh"
  fi
done

if [ "$MODE" = verify ]; then
  echo "not applied:"
  for f in "${pending[@]}"; do echo "  $(basename "$f")"; done
  die "${#pending[@]} of ${#SERIES[@]} patches are not applied; run scripts/04-apply-patches.sh (do not build this tree)"
fi

# R11: files only pending patches touch must be exactly HEAD of their repo.
list="$(patch_files touched "${applied[@]}")" || die "git apply --numstat failed"
mapfile -t done_files < <(printf '%s\n' "$list" | sed '/^$/d' | sort -u)
list="$(patch_files touched "${pending[@]}")" || die "git apply --numstat failed"
mapfile -t pending_files < <(printf '%s\n' "$list" | sed '/^$/d' | sort -u)
for t in "${pending_files[@]}"; do
  case " ${NEW_FILES[*]} ${done_files[*]} " in *" $t "*) continue ;; esac
  case "$t" in brave/*) repo="$SRC/brave"; rel="${t#brave/}" ;; *) repo="$SRC"; rel="$t" ;; esac
  git -C "$repo" diff --quiet HEAD -- "$rel" || die "touched file has local changes against HEAD: $t"
done
echo "touched files clean against HEAD"

# 4. A real check of the whole remaining series, in order, before changing
#    anything: one call per tree (Chromium, then brave-core).
pend_src=(); pend_brave=()
for f in "${pending[@]}"; do
  if [ "$(patch_root "$f")" = brave ]; then pend_brave+=("$f"); else pend_src+=("$f"); fi
done
echo "checking ${#pending[@]} pending patches:"
[ "${#pend_src[@]}" -eq 0 ] || gapply . --check "${pend_src[@]}" || die "git apply --check failed; nothing was applied"
[ "${#pend_brave[@]}" -eq 0 ] || gapply brave --check "${pend_brave[@]}" || die "git apply --check (brave-core) failed; nothing was applied"
echo "check OK"

# 5. R10: one git apply call per tree, each all-or-nothing and the same call
#    that was checked. If the brave-core call fails after the Chromium one,
#    the applied patches are still a prefix of the series; rerun after fixing.
if [ "${#pend_src[@]}" -gt 0 ]; then
  gapply . "${pend_src[@]}" || die "git apply failed; git apply is atomic, so nothing was applied"
  for f in "${pend_src[@]}"; do echo "applied: $(basename "$f")"; done
fi
if [ "${#pend_brave[@]}" -gt 0 ]; then
  gapply brave "${pend_brave[@]}" || die "git apply (brave-core) failed; the Chromium patches before it are applied, rerun after fixing"
  for f in "${pend_brave[@]}"; do echo "applied: $(basename "$f")"; done
fi
check_tree_hashes
echo "== done: applied ${#pending[@]}, skipped $(( ${#SERIES[@]} - ${#pending[@]} ))"
