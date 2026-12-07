#!/usr/bin/env bash
# Self-test for scripts/06-sign-apk.sh's refusals and signer-digest parsing (C10, K14).
# It CANNOT sign anything or touch real data:
#   - 06, env.sh and keys-common.sh are copied into a throwaway repo under /tmp
#     with a stub 04-apply-patches.sh, a fake docs/release-cert.sha256 and a fake
#     patches/TREE-SHA256SUMS. 06's EXPECTED_PACKAGE is used as committed
#     (com.isolectual.valor); the test checks that value first.
#   - HOME is a throwaway dir: zipalign, apksigner, aapt2, autoninja and gn there
#     are stubs, args.gn (Brave-style: it only imports args_generated.gni) and
#     the APK are fake, and ~/.valor-signing holds a public CA
#     cert from /etc/ssl/certs and a placeholder keystore.
# Needs `script` (util-linux) for a pseudo-TTY.
#
# Usage: scripts/tests/06-sign-selftest.sh
set -euo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
T="$(mktemp -d /tmp/valor-06-selftest.XXXXXX)"
trap 'rm -rf "$T"' EXIT
LOG="$T/stub.log"; : > "$LOG"
PUBCERT="$(find /etc/ssl/certs -maxdepth 1 -name '*.pem' -print -quit)"
[ -n "$PUBCERT" ] || { echo "no public CA cert found in /etc/ssl/certs"; exit 1; }
FPR="$(openssl x509 -in "$PUBCERT" -noout -fingerprint -sha256 | sed 's/^[^=]*=//' | tr 'a-f' 'A-F')"
HEX="$(printf '%s' "$FPR" | tr -d ':' | tr 'A-F' 'a-f')"
OTHER="$(printf '%064d' 0)"

PKG="com.isolectual.valor"   # the maintainer’s applicationId decision, 2026-11-01
grep -q "^EXPECTED_PACKAGE=\"$PKG\"$" "$REPO/scripts/06-sign-apk.sh" || { echo "06 does not pin EXPECTED_PACKAGE=\"$PKG\""; exit 1; }
# make_repo DIR: an unmodified copy of 06 and what it sources.
make_repo() {
  mkdir -p "$1/scripts" "$1/docs" "$1/patches"
  cp "$REPO/scripts/06-sign-apk.sh" "$REPO/scripts/env.sh" "$REPO/scripts/keys-common.sh" "$1/scripts/"
  # shellcheck disable=SC2016  # $* and ${STUB_04_RC} expand in the stub, on purpose
  printf '#!/bin/sh\necho "04-stub $*" >> "%s"\nexit "${STUB_04_RC:-0}"\n' "$LOG" > "$1/scripts/04-apply-patches.sh"
  chmod +x "$1/scripts/04-apply-patches.sh"
  printf '%s\n' "$FPR" > "$1/docs/release-cert.sha256"
  printf '%s  a/One.java\n%s  b/Two.java\n' "$OTHER" "$OTHER" > "$1/patches/TREE-SHA256SUMS"
}
R="$T/repo"; make_repo "$R"

# Stubs, copied into each fake HOME.
mkdir -p "$T/stubs"
cat > "$T/stubs/zipalign" <<STUB
#!/usr/bin/env bash
echo "zipalign-stub \$*" >> "$LOG"
for a in "\$@"; do [ "\$a" = -c ] && exit "\${STUB_ZIPALIGN_C_RC:-0}"; done
cp "\${@: -2:1}" "\${@: -1}"
STUB
cat > "$T/stubs/apksigner" <<STUB
#!/usr/bin/env bash
# STUB: never signs; "sign" copies, "verify" prints canned output.
echo "apksigner-stub \$*" >> "$LOG"
case "\$1" in
  sign) out=""; last=""
        while [ \$# -gt 0 ]; do case "\$1" in --out) out="\$2"; shift ;; esac; last="\$1"; shift; done
        cp "\$last" "\$out" ;;
  verify)
    if [ -n "\${STUB_VERIFY_FILE:-}" ]; then cat "\$STUB_VERIFY_FILE"
    elif [ -n "\${STUB_VERIFY:-}" ]; then printf '%b\n' "\$STUB_VERIFY"
    else printf 'Verifies\nVerified using v2 scheme (APK Signature Scheme v2): true\nVerified using v3 scheme (APK Signature Scheme v3): true\nNumber of signers: 1\nSigner #1 certificate DN: CN=stub\nSigner #1 certificate SHA-256 digest: %s\n' "$HEX"
    fi ;;
esac
STUB
cat > "$T/stubs/aapt2" <<STUB
#!/usr/bin/env bash
echo "aapt2-stub \$*" >> "$LOG"
[ -z "\${STUB_AAPT2_FAIL:-}" ] || exit 1
echo "package: name='\${STUB_PKG-$PKG}' versionCode='\${STUB_VC-100}' versionName='1.98.63' platformBuildVersionName='17' platformBuildVersionCode='37' compileSdkVersion='37' compileSdkVersionCodename='17'"
echo "application-label:'Valor'"
STUB
cat > "$T/stubs/autoninja" <<STUB
#!/usr/bin/env bash
echo "autoninja-stub \$*" >> "$LOG"
printf '%s\n' "\${STUB_NINJA_OUT:-ninja: no work to do.}"
[ -z "\${STUB_NINJA_MODIFY:-}" ] || echo CHANGED >> "\$2/apks/ChromePublic.apk"   # \$2 is OUT (-C OUT)
exit "\${STUB_NINJA_RC:-0}"
STUB
cat > "$T/stubs/gn" <<'STUB'
#!/usr/bin/env bash
# STUB gn args OUT --root=ROOT --list --short [--overrides-only]: prints the
# assignments in OUT/args.gn and the files it imports (one level), as
# "name = value"; without --overrides-only also one default it doesn't set.
echo "gn-stub $* PYTHONPATH=${PYTHONPATH:-}" >> "$STUB_LOG"
[ -z "${STUB_GN_FAIL:-}" ] || { echo "ERROR stub gn failure" >&2; exit 1; }
out="$2"; root=""; only=""
for a in "$@"; do case "$a" in --root=*) root="${a#--root=}" ;; --overrides-only) only=1 ;; esac; done
[ -z "${STUB_GN_FAIL_OVERRIDES:-}" ] || [ -z "$only" ] || { echo "ERROR stub gn failure" >&2; exit 1; }
files=("$out/args.gn")
while read -r f; do [ -f "$root/$f" ] && files+=("$root/$f"); done < <(sed -n 's|^import("//\(.*\)")$|\1|p' "$out/args.gn")
set="$(cat "${files[@]}" | sed -nE 's/^[[:space:]]*([a-z0-9_]+)[[:space:]]*=[[:space:]]*/\1 = /p')"
[ -n "$only" ] || grep -q '^brave_android_keystore_path ' <<<"$set" || echo 'brave_android_keystore_path = "."'
printf '%s\n' "$set"
STUB
sed -i "s|\$STUB_LOG|$LOG|" "$T/stubs/gn"
chmod +x "$T/stubs/"*
FIXTURE="$REPO/scripts/tests/fixtures/apksigner-37-verify-debug.txt"   # real build-tools 37 output, debug-signed APK
DEBUG_HEX=32a2fc74d731105859e5a85df16d95f102d85b22099b8064c5d8915c61dad1e0   # Chromium's public debug cert

H="$T/home"
S="$H/valor-build/brave-browser/src"
OUT="$S/out/android_Release_arm64"
KD="$H/.valor-signing"
SIGNED="$H/valor-build/release/ValorBrowser-arm64-release.apk"
# fresh: a new fake HOME in the state 06 accepts.
fresh() {
  rm -rf "$H"
  local bt="$S/third_party/android_sdk/public/build-tools/37.0.0"
  mkdir -p "$OUT/apks" "$bt" "$S/brave/vendor/depot_tools" "$S/buildtools/linux64" "$S/a" "$S/b" "$KD"
  cp "$T/stubs/zipalign" "$T/stubs/apksigner" "$T/stubs/aapt2" "$bt/"
  cp "$T/stubs/autoninja" "$S/brave/vendor/depot_tools/"
  cp "$T/stubs/gn" "$S/buildtools/linux64/"
  printf '# user-editable\nimport("//out/android_Release_arm64/args_generated.gni")\n' > "$OUT/args.gn"
  printf 'target_os="android"\ntarget_cpu="arm64"\nchrome_public_manifest_package="%s"\ntarget_android_output_format="apk"\n' "$PKG" > "$OUT/args_generated.gni"
  echo one > "$S/a/One.java"; echo two > "$S/b/Two.java"
  touch -d '2026-11-01 10:00' "$OUT/args.gn" "$OUT/args_generated.gni" "$S/a/One.java" "$S/b/Two.java"
  echo FAKE-APK > "$OUT/apks/ChromePublic.apk"; touch -d '2026-11-01 11:00' "$OUT/apks/ChromePublic.apk"
  chmod 700 "$KD"
  cp "$PUBCERT" "$KD/valor-release-cert.pem"
  printf '%s\n' "$FPR" > "$KD/valor-release-cert.sha256"
  echo STUB-PLACEHOLDER-NOT-A-KEY > "$KD/valor-release.p12"; chmod 600 "$KD/valor-release.p12"
  printf '# test\nfingerprint=%s\nbackup_dir=/nowhere/valor-signing\nrestore_test_passed=2026-11-01T14:28:00-08:00 /nowhere/a.tar.gpg\n' "$FPR" > "$KD/backup-locations.txt"
}

# Safety interlock: everything 06 runs must resolve inside the fake HOME.
if [ "$H" = "$HOME" ]; then echo "interlock: H is HOME ($H)" >&2; exit 1; fi
case "$H" in /tmp/valor-06-selftest.*) ;; *) echo "interlock: H=$H is not under /tmp/valor-06-selftest.*" >&2; exit 1 ;; esac

pass=0; fail=0
# run NAME EXPECT TTY [ENV=VAL...] -- [SCRIPT_REPO]
#   EXPECT: ok, or fail:TEXT (non-zero exit AND TEXT in the output).
run() {
  local name="$1" expect="$2" tty="$3"; shift 3
  local envs=(); while [ "$1" != "--" ]; do envs+=("$1"); shift; done; shift
  local repo="${1:-$R}" cmd rc out e want=""
  cmd="env -i HOME='$H' PATH='/usr/bin:/bin' TERM=dumb"
  for e in "${envs[@]}"; do cmd+=" '$e'"; done
  cmd+=" bash '$repo/scripts/06-sign-apk.sh'"
  set +e
  if [ "$tty" = yes ]; then out="$(script -qec "$cmd" /dev/null </dev/null 2>&1)"; rc=$?
  else out="$(bash -c "$cmd" </dev/null 2>&1)"; rc=$?; fi
  set -e
  out="$(printf '%s\n' "$out" | tr -d '\r')"
  case "$expect" in fail:*) want="${expect#fail:}" ;; esac
  if { [ "$expect" = ok ] && [ $rc -eq 0 ]; } \
     || { [ -n "$want" ] && [ $rc -ne 0 ] && grep -qF -- "$want" <<<"$out"; }; then
    pass=$((pass+1)); echo "PASS  $name"
    [ -z "$want" ] || printf '      reason: %s\n' "$(grep -m1 'FAIL:' <<<"$out")"
  else
    fail=$((fail+1)); echo "FAIL  $name (rc=$rc, expected $expect)"; printf '%s\n' "$out" | sed 's/^/      /'
  fi
}
check() {
  local name="$1"; shift
  if "$@"; then pass=$((pass+1)); echo "PASS  $name"; else fail=$((fail+1)); echo "FAIL  $name"; fi
}

# ---- happy path, then the refusals that depend on its output
fresh
run "06 refuses without a TTY"                       "fail:interactive terminal" no --
run "06 signs when every check passes"               ok yes --
check "signed APK and .sha256 installed"             test -f "$SIGNED" -a -f "$SIGNED.sha256"
check "release recorded as versionCode=100"          grep -q "^versionCode=100 package=$PKG " "$H/valor-build/release/released-versions.txt"
check "04 --verify was the first step"               grep -q '^04-stub --verify$' "$LOG"
check "dry run was autoninja -C OUT -n chrome_public_apk" grep -qF "autoninja-stub -C $OUT -n chrome_public_apk" "$LOG"
check "zipalign ran before apksigner sign"           bash -c "grep -n -e 'zipalign-stub -p -f 4' -e 'apksigner-stub sign' '$LOG' | head -n1 | grep -q zipalign"
check "apksigner never got --ks-pass"                bash -c "grep -q 'apksigner-stub sign' '$LOG' && ! grep -q -- '--ks-pass' '$LOG'"
check "K11: gn args --list ran on OUT with --root and Brave's PYTHONPATH" grep -qF "gn-stub args $OUT --root=$S --list --short PYTHONPATH=$S/brave/script:" "$LOG"
run "06 refuses when \$SIGNED exists"                 "fail:already exists; move it aside" yes STUB_VC=101 --
mv "$SIGNED" "$T/aside.apk"; mv "$SIGNED.sha256" "$T/aside.sha256"
run "C4: versionCode must exceed the last release"   "fail:is not greater than the last signed release (100" yes --
run "C4: a higher versionCode signs"                 ok yes STUB_VC=101 --

# ---- args.gn (effective values through gn, K11) and the patch gate
fresh; rm "$OUT/args.gn"
run "args.gn missing"                                "fail:args.gn not found" yes --
fresh; sed -i '/output_format/d' "$OUT/args_generated.gni"; touch -d '2026-11-01 10:00' "$OUT/args_generated.gni"
run "K11: no APK output in the imported file"        'fail:must set target_android_output_format = "apk"' yes --
fresh; sed -i 's/"apk"/"aab"/' "$OUT/args_generated.gni"; touch -d '2026-11-01 10:00' "$OUT/args_generated.gni"
run "K11: AAB output in the imported file"           'fail:must set target_android_output_format = "apk"' yes --
fresh; sed -i '/^import/d' "$OUT/args.gn"; touch -d '2026-11-01 10:00' "$OUT/args.gn"
run "K11: args.gn not importing args_generated.gni"  'fail:must set target_android_output_format = "apk"' yes --
fresh; rm "$S/buildtools/linux64/gn"
run "K11: gn missing"                                "fail:buildtools/linux64/gn not found" yes --
fresh
run "K11: gn failing"                                "fail:--list failed; not signing" yes STUB_GN_FAIL=1 --
run "K11: gn --overrides-only failing"               "fail:--overrides-only failed; not signing" yes STUB_GN_FAIL_OVERRIDES=1 --
for f in args.gn args_generated.gni; do
  for v in 'brave_android_keystore_path = "/x"' 'brave_android_key_password = "x"' 'brave_android_pkcs11_provider = "x"' 'android_keystore_password = "x"'; do
    fresh; echo "$v" >> "$OUT/$f"; touch -d '2026-11-01 10:00' "$OUT/$f"
    run "$f sets ${v%% *}"                            "fail:treat the password as exposed" yes --
  done
done
fresh
run "04 --verify failing stops signing"              "fail:patch series not verified" yes STUB_04_RC=1 --
fresh; rm "$OUT/apks/ChromePublic.apk"
run "missing APK"                                    "fail:ChromePublic.apk not found" yes --

# ---- C3: stale APK
fresh
run "C3: dry run has work to do"                     "fail:chrome_public_apk is out of date" yes "STUB_NINJA_OUT=[1/2] ACTION //chrome/android:chrome_public_apk" --
run "C3: dry run fails"                              "fail:dry run 'autoninja -C" yes STUB_NINJA_RC=1 "STUB_NINJA_OUT=ninja: error: unknown target" --
fresh; touch -d '2026-11-01 12:00' "$OUT/args.gn"
run "C3: APK older than args.gn"                     "fail:args.gn is newer than" yes --
fresh; touch -d '2026-11-01 12:00' "$OUT/args_generated.gni"
run "C3: APK older than args_generated.gni"          "fail:args_generated.gni is newer than" yes --
fresh; rm "$OUT/args_generated.gni"
run "args_generated.gni missing (gn finds no APK output)" 'fail:must set target_android_output_format = "apk"' yes --
fresh; touch -d '2026-11-01 12:00' "$S/b/Two.java"
run "C3: APK older than a patched file"              "fail:b/Two.java is newer than" yes --
fresh; rm "$S/a/One.java"
run "C3: patched file missing"                       "fail:a/One.java not found" yes --
fresh
run "C3: APK changed while being checked"            "fail:changed while it was being checked" yes STUB_NINJA_MODIFY=1 --

# ---- C4: package and versionCode
fresh
for p in com.brave.browser com.brave.browser_default org.chromium.chrome com.isolectual.valor.debug com.isolectual; do
  run "C4: wrong package ($p)"                        "fail:APK package '$p' is not the expected '$PKG'" yes STUB_PKG=$p --
done
run "C4: no package line"                            "fail:APK package '' is not the expected" yes STUB_PKG= --
run "C4: versionCode not a number"                   "fail:is not a positive integer" yes STUB_VC=1x --
run "C4: aapt2 failing"                              "fail:aapt2 dump badging" yes STUB_AAPT2_FAIL=1 --
fresh; mkdir -p "$H/valor-build/release"; printf 'versionCode=900\n' > "$H/valor-build/release/released-versions.txt"
run "C4: malformed release history line"             "fail:is not one of 06's release lines" yes --
fresh; mkdir -p "$H/valor-build/release"; echo OLD > "$H/valor-build/release/Old-release.apk"
run "C4: signed APKs but no release history"         "fail:has signed APKs but no" yes --

# ---- C2: the committed fingerprint and the backup note
fresh; printf '00:11\n' > "$KD/valor-release-cert.sha256"
run "FPR file differs from the pinned fingerprint"   "fail:valor-release-cert.sha256 does not match" yes --
fresh; cp "$(find /etc/ssl/certs -maxdepth 1 -name '*.pem' ! -samefile "$PUBCERT" -print -quit)" "$KD/valor-release-cert.pem"
run "CERT differs from the pinned fingerprint (swapped key dir)" "fail:valor-release-cert.pem does not match" yes --
fresh; cp "$R/docs/release-cert.sha256" "$T/pin.bak"; printf '%s \n' "$FPR" > "$R/docs/release-cert.sha256"
run "pinned file with a trailing space (byte for byte)" "fail:must hold exactly one line" yes --
printf '%s\n%s\n' "$FPR" "$FPR" > "$R/docs/release-cert.sha256"
run "pinned file with two lines"                     "fail:must hold exactly one line" yes --
x="${FPR:0:1}"; if [ "$x" = 0 ]; then y=1; else y=0; fi
printf '%s\n' "$y${FPR:1}" > "$R/docs/release-cert.sha256"
run "pinned fingerprint differs from the key dir"    "fail:does not match $R/docs/release-cert.sha256" yes --
rm "$R/docs/release-cert.sha256"
run "pinned file missing"                            "fail:release-cert.sha256 is missing" yes --
cp "$T/pin.bak" "$R/docs/release-cert.sha256"
fresh; rm "$KD/backup-locations.txt"
run "K9: no backup note"                             "fail:backup-locations.txt is missing" yes --
fresh; sed -i '/^backup_dir=/d' "$KD/backup-locations.txt"
run "K9: no backup_dir= entry"                       "fail:has no backup_dir= entry" yes --
fresh; sed -i '/^restore_test_passed=/d' "$KD/backup-locations.txt"
run "K9: no restore_test_passed= entry"              "fail:has no restore_test_passed= entry" yes --
fresh; sed -i "s/^fingerprint=.*/fingerprint=00:11/" "$KD/backup-locations.txt"
run "K9: backup note for another key"                "fail:records a different fingerprint" yes --

# ---- signer digest parsing
V2="Verified using v2 scheme (APK Signature Scheme v2): true"
fresh
run "digest mismatch"                                "fail:do not match the release key" yes "STUB_VERIFY=$V2\nNumber of signers: 1\nSigner #1 certificate SHA-256 digest: $OTHER" --
run "two signers (one matching)"                     "fail:do not match the release key" yes "STUB_VERIFY=$V2\nNumber of signers: 2\nSigner #1 certificate SHA-256 digest: $HEX\nSigner #2 certificate SHA-256 digest: $OTHER" --
run "no signer digest at all"                        "fail:do not match the release key" yes "STUB_VERIFY=$V2\nNumber of signers: 0" --
run "no v2/v3 signature"                             "fail:no v2/v3 signature" yes "STUB_VERIFY=Verified using v1 scheme (JAR signing): true\nSigner #1 certificate SHA-256 digest: $HEX" --
check "refused runs installed nothing"               test ! -e "$SIGNED"
run "matching digest via canned v3-only output"      ok yes "STUB_VERIFY=Verified using v3 scheme (APK Signature Scheme v3): true\nNumber of signers: 1\nSigner #1 certificate SHA-256 digest: $HEX" --
check "and that run installed the signed APK"       test -f "$SIGNED"
# K16: build-tools 37 prints "V2 Signer: certificate ...", one line per scheme.
V3="Verified using v3 scheme (APK Signature Scheme v3): true"
fresh
run "K16: V2 Signer: form"                           ok yes "STUB_VERIFY=$V2\nNumber of signers: 1\nV2 Signer: certificate SHA-256 digest: $HEX\nV2 Signer: public key SHA-256 digest: $OTHER" --
fresh
run "K16: V2 + V3 + V3.1 lines, same signer"         ok yes "STUB_VERIFY=$V2\n$V3\nNumber of signers: 1\nV2 Signer: certificate SHA-256 digest: $HEX\nV3 Signer: certificate SHA-256 digest: $HEX\nV3.1 Signer: certificate SHA-256 digest: $HEX" --
fresh
run "K16: V2 and V3 lines with different signers"    "fail:do not match the release key" yes "STUB_VERIFY=$V2\n$V3\nV2 Signer: certificate SHA-256 digest: $HEX\nV3 Signer: certificate SHA-256 digest: $OTHER" --
run "K16: two V2 signers, one matching"              "fail:do not match the release key" yes "STUB_VERIFY=$V2\nNumber of signers: 2\nV2 Signer: certificate SHA-256 digest: $HEX\nV2 Signer: certificate SHA-256 digest: $OTHER" --
run "K16: no certificate digest line (public key only)" "fail:signer digest(s) '' do not match" yes "STUB_VERIFY=$V2\nV2 Signer: certificate DN: CN=x\nV2 Signer: public key SHA-256 digest: $HEX" --
run "K16: real build-tools 37 output parses (debug cert refused)" "fail:signer digest(s) '$DEBUG_HEX' do not match" yes "STUB_VERIFY_FILE=$FIXTURE" --
sed "s/$DEBUG_HEX/$HEX/" "$FIXTURE" > "$T/fixture-release.txt"
run "K16: real build-tools 37 output with the release digest signs" ok yes "STUB_VERIFY_FILE=$T/fixture-release.txt" --
check "and that run installed the signed APK"       test -f "$SIGNED"

echo "== 06 self-test: $pass passed, $fail failed (stub zipalign, apksigner, aapt2, autoninja, gn, 04; nothing signed)"
[ "$fail" -eq 0 ]
