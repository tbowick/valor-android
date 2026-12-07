#!/usr/bin/env bash
# M4: sign the Valor release APK with the release key (R3, R4). WRITTEN IN M3,
# NOT RUN YET. the maintainer runs it himself in a terminal after the M4 build.
#
# Rules this script enforces (see docs/M4-checklist.md):
#   - the build never sees the key: brave_android_keystore_*, brave_android_key_password
#     and brave_android_pkcs11_* (and Chromium's android_keystore_*) must not be set in args.gn or the files it imports
#     (Brave's args_generated.gni), so Brave's sign_app step is skipped
#     (config.ts shouldSign() is false). Read through `gn args --list` (K11)
#   - APK output only (apksigner cannot sign an AAB): target_android_output_format="apk"
#   - pinned input: out/android_Release_arm64/apks/ChromePublic.apk, the output of
#     //chrome/android:chrome_public_apk (ChromePublic, not Trichrome). Brave's
#     //brave:brave target copies it to apks/BraveMonoarm64.apk unchanged
#   - zipalign -p 4 BEFORE apksigner, never after (realigning breaks v2/v3)
#   - apksigner prompts for the keystore password on the TTY: no --ks-pass
#     pass:/env:, no tee, no log of this step
#   - the result must carry exactly the fingerprint committed in
#     docs/release-cert.sha256 (C2), which ~/.valor-signing' cert and fingerprint
#     file must also match, and backup-locations.txt must record a backup and a
#     passed restore test (K9, K10)
#   - run it in a plain terminal: no `script`, asciinema or tmux logging (K20)
#   - the build's own APK is debug-signed: it never leaves this machine; only
#     the pinned signed output may be copied off
#
# Usage: scripts/06-sign-apk.sh
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=scripts/env.sh
source "$SCRIPT_DIR/env.sh"
# shellcheck source=scripts/keys-common.sh
source "$SCRIPT_DIR/keys-common.sh"

require_interactive

SRC="$PROJECT_DIR/src"
OUT_DIR="$SRC/out/android_Release_arm64"
IN_APK="$OUT_DIR/apks/ChromePublic.apk"
RELEASE_DIR="$BUILD_ROOT/release"
SIGNED="$RELEASE_DIR/ValorBrowser-arm64-release.apk"
RELEASED="$RELEASE_DIR/released-versions.txt"   # one line per signed release (C4)
# C4: signing pins the package name and the key together for good.
# applicationId decided by the maintainer 2026-11-01 15:22 PST. Brave's default for a
# Release build is com.brave.browser (buildArgs.ts), so the build must pass
# --gn chrome_public_manifest_package:com.isolectual.valor (M4 checklist B.8).
EXPECTED_PACKAGE="com.isolectual.valor"
BUILD_TOOLS="$SRC/third_party/android_sdk/public/build-tools/37.0.0"
ZIPALIGN="$BUILD_TOOLS/zipalign"
APKSIGNER="$BUILD_TOOLS/apksigner"
AAPT2="$BUILD_TOOLS/aapt2"
DEPOT_TOOLS="$BRAVE_CORE_DIR/vendor/depot_tools"   # Brave's bootstrapped copy (M3 report §4)
GN="$SRC/buildtools/linux64/gn"
export PATH="$SRC/third_party/jdk/current/bin:$PATH"   # apksigner needs java

# 0. R8: refuse to sign a tree the patches are missing from.
"$SCRIPT_DIR/04-apply-patches.sh" --verify || die "patch series not verified; not signing"

# 1. Inputs.
{ [ -x "$ZIPALIGN" ] && [ -x "$APKSIGNER" ] && [ -x "$AAPT2" ]; } || die "zipalign/apksigner/aapt2 not found in $BUILD_TOOLS"
[ -f "$OUT_DIR/args.gn" ] || die "$OUT_DIR/args.gn not found"
#    K11: the effective values. Brave's args.gn only imports args_generated.gni,
#    so ask gn, with the PYTHONPATH Brave's config.ts gives it. It changes nothing
#    the build depends on (it may rewrite gn_logs.txt).
[ -x "$GN" ] || die "$GN not found"
gn_args() {
  PYTHONPATH="$SRC/brave/script:$SRC/tools/grit/grit/extern:$SRC/brave/vendor/requests:$SRC/build:$SRC/third_party/depot_tools" \
    "$GN" args "$OUT_DIR" --root="$SRC" --list --short "$@"
}
gn_all="$(gn_args)" || die "gn args $OUT_DIR --list failed; not signing"
gn_set="$(gn_args --overrides-only)" || die "gn args $OUT_DIR --list --overrides-only failed; not signing"
[ "$(sed -n 's/^target_android_output_format = //p' <<<"$gn_all")" = '"apk"' ] \
  || die "the build must set target_android_output_format = \"apk\" (gn args --list)"
if grep -Eq '^(brave_)?android_(keystore|key_password|pkcs11)' <<<"$gn_set"; then
  die "args.gn (or a file it imports) sets [brave_]android_keystore_* / key_password / pkcs11_*: the password may be in args.gn and build logs. Remove them, regenerate, and treat the password as exposed."
fi
is_plain_file "$IN_APK" || die "$IN_APK not found (build //brave:brave with APK output first)"

umask 077
WORK="$(mktemp -d "$OUT_DIR/valor-sign.XXXXXX")"
_CLEAN_DIRS+=("$WORK")
#    Check and sign one private copy, so a build running meanwhile can't swap the
#    APK between the checks and zipalign (cp -p keeps the mtime for 1b).
APK="$WORK/input.apk"
cp -p "$IN_APK" "$APK"

# 1b. C3, K8: the APK must be the current build of this tree. autoninja picks
#     siso or ninja the way the build did; either prints "no work to do".
[ -x "$DEPOT_TOOLS/autoninja" ] || die "$DEPOT_TOOLS/autoninja not found"
echo "APK built: $(stat -c %y "$APK")"
dry="$(PATH="$DEPOT_TOOLS:$PATH" "$DEPOT_TOOLS/autoninja" -C "$OUT_DIR" -n chrome_public_apk 2>&1)" \
  || die "dry run 'autoninja -C $OUT_DIR -n chrome_public_apk' failed: $dry"
grep -q 'no work to do' <<<"$dry" \
  || die "chrome_public_apk is out of date (the dry run has work to do); rebuild before signing. Dry run said: $(tail -n3 <<<"$dry")"
mapfile -t tree_files < <(sed -n 's/^[0-9a-f]\{64\}  //p' "$REPO_DIR/patches/TREE-SHA256SUMS")
[ "${#tree_files[@]}" -gt 0 ] || die "no files listed in patches/TREE-SHA256SUMS"
for f in "$OUT_DIR/args.gn" "$OUT_DIR/args_generated.gni" "${tree_files[@]/#/$SRC/}"; do
  [ -f "$f" ] || die "$f not found"
  if [ "$f" -nt "$APK" ]; then die "$f is newer than $IN_APK; rebuild before signing"; fi
done
cmp -s "$IN_APK" "$APK" || die "$IN_APK changed while it was being checked; is a build running?"
echo "APK is up to date (dry run: no work; newer than args.gn, args_generated.gni and the ${#tree_files[@]} patched files)"

# 1c. C4: package name and versionCode, from the APK's manifest.
badging="$("$AAPT2" dump badging "$APK")" || die "aapt2 dump badging $IN_APK failed"
badging="$(grep -m1 '^package: ' <<<"$badging" || true)"
pkg="$(sed -n "s/^package: name='\([^']*\)'.*/\1/p" <<<"$badging")"   # first field only
vcode="$(sed -n "s/^package: name='[^']*' versionCode='\([^']*\)'.*/\1/p" <<<"$badging")"
echo "APK package: ${pkg:-?}, versionCode ${vcode:-?}"
[ "$pkg" = "$EXPECTED_PACKAGE" ] || die "APK package '$pkg' is not the expected '$EXPECTED_PACKAGE'"
[[ "$vcode" =~ ^[1-9][0-9]*$ ]] || die "APK versionCode '$vcode' is not a positive integer"
last_vcode=0
if path_taken "$RELEASED"; then
  is_plain_file "$RELEASED" || die "$RELEASED is not a regular file"
  rc=0; grep -Evq '^versionCode=[1-9][0-9]* package=[^ ]+ signed=[^ ]+ sha256=[0-9a-f]{64}$' "$RELEASED" || rc=$?
  [ "$rc" -eq 1 ] || die "$RELEASED has a line that is not one of 06's release lines (or can't be read); fix it by hand"
  last_vcode="$(sed -n 's/^versionCode=\([0-9]*\) .*/\1/p' "$RELEASED" | sort -n | tail -n1)"
elif compgen -G "$RELEASE_DIR/*.apk" >/dev/null; then
  die "$RELEASE_DIR has signed APKs but no $RELEASED; restore it before signing"
fi
[ "$vcode" -gt "${last_vcode:-0}" ] || die "APK versionCode $vcode is not greater than the last signed release ($last_vcode, $RELEASED)"
is_plain_file "$KEYSTORE" || die "$KEYSTORE not found"
path_taken "$SIGNED" && die "$SIGNED already exists; move it aside first"
path_taken "$SIGNED.sha256" && die "$SIGNED.sha256 already exists; move it aside first"

# 2. The expected certificate (C2, K9, K10): the fingerprint committed in the
#    repo is the anchor, byte for byte; the cert and fingerprint file in
#    ~/.valor-signing must match it, so a swapped or re-created key dir is refused.
PINNED="$REPO_DIR/docs/release-cert.sha256"
is_plain_file "$PINNED" || die "$PINNED is missing or not a regular file"
expected="$(head -n1 "$PINNED")"
{ [[ "$expected" =~ ^([0-9A-F]{2}:){31}[0-9A-F]{2}$ ]] && printf '%s\n' "$expected" | cmp -s - "$PINNED"; } \
  || die "$PINNED must hold exactly one line, the AA:BB:.. fingerprint"
is_plain_file "$CERT" || die "$CERT is missing or not a regular file"
[ "$(cert_fingerprint "$CERT")" = "$expected" ] || die "$CERT does not match $PINNED; wrong key directory?"
[ "$(read_fpr "$FPR_FILE")" = "$expected" ] || die "$FPR_FILE does not match $PINNED"
#    The key must be backed up and the off-site copy restore-tested first.
is_plain_file "$BACKUP_NOTE" || die "$BACKUP_NOTE is missing; run 05b and 05c first"
[ "$(note_get fingerprint)" = "$expected" ] || die "$BACKUP_NOTE records a different fingerprint"
[ -n "$(note_get backup_dir)" ] || die "$BACKUP_NOTE has no backup_dir= entry; run 05b first"
[ -n "$(note_get restore_test_passed)" ] || die "$BACKUP_NOTE has no restore_test_passed= entry; run 05c --restore-test first"
expected_hex="$(printf '%s' "$expected" | tr -d ':' | tr 'A-F' 'a-f')"
echo "expected signer SHA-256: $expected"

cd "$WORK"   # K7: a JVM crash file (hs_err_pid*.log) lands here and is removed

# 3. Align first, as Brave's sign_apk.py does (zipalign -p -f 4, then sign).
"$ZIPALIGN" -p -f 4 "$APK" "$WORK/aligned.apk"
"$ZIPALIGN" -c -p 4 "$WORK/aligned.apk"

# 4. Sign. apksigner prompts "Keystore password for signer #1" on the TTY.
lineage_args=()
if path_taken "$LINEAGE"; then lineage_args=(--lineage "$LINEAGE"); fi
echo "Signing (apksigner asks for the keystore password):"
"$APKSIGNER" sign --ks "$KEYSTORE" --ks-type PKCS12 --ks-key-alias "$ALIAS" \
  "${lineage_args[@]}" --out "$WORK/signed.apk" "$WORK/aligned.apk"

# 5. Check only; never realign a signed APK.
"$ZIPALIGN" -c -p 4 "$WORK/signed.apk"
"$APKSIGNER" verify -v --print-certs "$WORK/signed.apk" > "$WORK/verify.txt"
cat "$WORK/verify.txt"
grep -Eq 'Verified using v(2|3) scheme.*: true' "$WORK/verify.txt" || die "no v2/v3 signature"
#    K16: every signer line ("Signer #1 certificate SHA-256 digest: ..." or, from
#    build-tools 37, "V2 Signer: certificate ...", "V3 Signer: ..."). One signer
#    on several scheme lines dedupes; anything else must match too.
digests="$(sed -n 's/^.*certificate SHA-256 digest: //p' "$WORK/verify.txt" | sort -u)"
[ "$digests" = "$expected_hex" ] || die "signer digest(s) '$digests' do not match the release key $expected_hex"
echo "signer matches the release key"

# 6. The only file that may leave this machine.
mkdir -p "$RELEASE_DIR"
install -m 644 "$WORK/signed.apk" "$SIGNED"
(set -o noclobber; cd "$RELEASE_DIR" && sha256sum "$(basename "$SIGNED")" > "$(basename "$SIGNED").sha256")
echo "versionCode=$vcode package=$pkg signed=$(date -Is) sha256=$(cut -d' ' -f1 "$SIGNED.sha256")" >> "$RELEASED"
echo "signed: $SIGNED"
echo "Do not copy apks/ChromePublic.apk or apks/BraveMonoarm64.apk anywhere: they are debug-signed."
