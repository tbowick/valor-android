# M3 report: WebAuthn patch series applied (2026-10-31)

Branch `m3-patch`, created from `m2-webauthn-design` (12722de). Tree:
`~/<brave-build-dir>/brave-browser/src`, Chromium 156.0.8078.80
(`fb096c0011f9d50f0a264a9376420cdea9c421e3`), brave-core v1.98.63
(`cc92146ef17860a4511f7de658b078128dbaad53`).

the maintainer’s M2 decisions (see the Brief): D1 accept the password-sheet side effect
and disclose it; D2 self-built Authnkey with Valor added (release key needed
now); D3 the legacy U2F key is likely CTAP2; D4 release build plus setprop logging;
D5 yes.

## 1. D5: capability reporting without Play Services

Decision: a separate patch, `valor-0003`, not folded into `valor-0001`.
`valor-0001` changes request routing in `Fido2CredentialRequest.java`; D5
changes capability reporting in `AuthenticatorImpl.java`. Different file,
different concern, and keeping them apart makes each one easy to review or drop.

Change in `AuthenticatorImpl.getClientCapabilities()`:

```java
final boolean playServicesUsable = arePlayServicesUsable();
// HYBRID_TRANSPORT: was true
AuthenticatorConstants.CAPABILITY_HYBRID_TRANSPORT, playServicesUsable
// CONDITIONAL_CREATE (async branch): was isUvpaa && couldSupportConditionalMediation()
playServicesUsable && isUvpaa && couldSupportConditionalMediation()

private static boolean arePlayServicesUsable() {
    try {
        return Fido2ApiCallHelper.getInstance().arePlayServicesAvailable();
    } catch (Exception e) {
        return false;
    }
}
```

- The helper uses the same source as `Fido2CredentialRequest.mPlayServicesAvailable`
  (`ExternalAuthUtils.canUseGooglePlayServices`), so the capabilities a site
  sees match how requests are routed.
- CONDITIONAL_CREATE is already false in the `!couldSupportUvpaa` branch, so
  that branch is unchanged.
- When Play is usable, the helper returns true and every value is exactly
  what upstream reports, so the patch does nothing there.
- `passkeyPlatformAuthenticator` and the other capabilities are deliberately
  unchanged. CredMan serves those without Play.
- Other reporters: a grep for `CAPABILITY_HYBRID_TRANSPORT` and
  `CAPABILITY_CONDITIONAL_CREATE` finds only `AuthenticatorImpl` and tests.
  No other place reports these capabilities.
- Test note (M6): `AuthenticatorImplTest` (junit, around lines 137, 155 and
  207) expects hybrid=true. Under Robolectric without Play it may now fail.
  The junit tests are not built here.

## 2. Patch series (`patches/`)

Apply order comes from `patches/series`. Checksums are in `patches/SHA256SUMS`.

| # | File | Source | Change | File lines |
|---|------|--------|--------|-----------|
| 1 | 0223-Enable-CredentialManager-APIs-for-all-apps-supportin.patch | Vanadium | +26 (new CredManUiRecommenderImpl + BUILD.gn) | 55 |
| 2 | 0246-Always-allow-platform-CredentialManager-calls-for-An.patch | Vanadium | +28 | 78 |
| 3 | 0253-Allow-registration-of-passkeys-regardless-of-residen.patch | Vanadium | +4/-6 | 38 |
| 4 | valor-0001-webauthn-no-gms-calls-without-play-services.patch | Valor | +15/-1 Fido2CredentialRequest | 62 |
| 5 | valor-0002-webauthn-restore-publickey-check.patch | Valor | +12 AuthenticatorImpl | 45 |
| 6 | valor-0003-webauthn-capabilities-without-play-services.patch | Valor (D5) | +20/-2 AuthenticatorImpl | 73 |

Total: +105/-9.
- The Vanadium patches are byte-identical (`cmp`) to `docs/reference/vanadium/`,
  with their original filenames and attribution headers. Source: GrapheneOS
  Vanadium tag 156.0.8078.79.0, commit 0202b7b. License: GPL-2.0-only, see
  `patches/LICENSE` and `patches/LICENSE.GPL-2.0`. Details are in
  `patches/README.md`.
- The Valor patches are `git format-patch` output (`--zero-commit`). Each
  commit message explains why the change exists, and the code carries
  `// Valor:` comments.

## 3. Apply results (`scripts/04-apply-patches.sh`)

What the script does:
- `set -euo pipefail`.
- Checks the Chromium HEAD and brave-core HEAD.
- Runs `sha256sum -c`.
- Uses `git apply --reverse --check` per patch to find the patches that are
  already applied. These must form a prefix of the series.
- Runs one real `git apply --check` over all pending patches in order.
- Applies all pending patches in **one** `git apply` call (atomic, R10), then
  checks the 5 patched files against `patches/TREE-SHA256SUMS` (R11).
- `--verify` is read-only (R8).

The log goes to `~/<brave-build-dir>/logs/04-apply-patches-<mode>-<YYYYmmdd-HHMMSS-N>-<pid>.log` (R21).

Run 1 (first version of the script; it then printed one `applied:` line per patch):
```
base OK: chromium fb096c0011f9d50f0a264a9376420cdea9c421e3, brave-core cc92146ef17860a4511f7de658b078128dbaad53
series: 6 patches, checksums OK
checking 6 pending patches as one series:
check OK
applied: 0223-... 0246-... 0253-... valor-0001-... valor-0002-... valor-0003-...
== done: applied 6, skipped 0
```
Run 2 (idempotency) and every `--verify` today: `already applied: <patch>` for
all 6, `tree list OK: 5 files` (C12), the 5 tree hashes, `tree hashes OK`, then `== OK: all 6 patches applied (apply)`
or `(verify)`.

`git -C src diff --stat -- chrome/browser/webauthn components/webauthn`:
```
 chrome/browser/webauthn/android/BUILD.gn                         |  1 +
 components/webauthn/.../AuthenticatorImpl.java                   | 56 +++++-
 components/webauthn/.../Fido2CredentialRequest.java              | 26 ++++--
 components/webauthn/.../cred_man/CredManSupportProvider.java     |  6 +
 4 files changed, 80 insertions(+), 9 deletions(-)
?? chrome/browser/webauthn/android/java/src/org/chromium/chrome/browser/webauthn/CredManUiRecommenderImpl.java (+25, new)
```
The rest of the src tree already carries Brave's own patches from `npm run
sync`. This series did not change them.

## 4. Compile check

- `gn gen out/m3check` succeeded with the Brave environment (PATH and
  PYTHONPATH as in `brave/build/commands/lib/config.ts`) and these args:
  `target_os="android" target_cpu="arm64" is_debug=false is_official_build=false
  symbol_level=0 use_remoteexec=false use_siso=false treat_warnings_as_errors=false
  android_static_analysis="off"`. Result: 71955 targets.
- `//components/webauthn/android:java`: BUILT OK (rc=0). It needed about 900
  Java/mojom actions and no C++, which counts as cheap. javap on the built jar
  shows `AuthenticatorImpl.arePlayServicesUsable()` (valor-0003), and
  `Fido2CredentialRequest` contains the valor-0001 log string. This
  compile-checks valor-0001/0002/0003 and Vanadium 0246/0253.
  - Fixes needed on the way. Both are environment issues, not code errors:
    (1) use Brave's bootstrapped `src/brave/vendor/depot_tools` instead of
    `src/third_party/depot_tools`, which is not bootstrapped
    (`python3_bin_reldir.txt` missing); (2) set `android_static_analysis="off"`,
    because the build-server mode requires autoninja's `AUTONINJA_BUILD_ID`.
- `//chrome/browser/webauthn/android:java` (Vanadium 0223's new file): NOT
  checked. Ninja fails at load:
  `chrome/android/java/res/drawable-hdpi/btn_delete_24dp.png` is missing
  (needed by `chrome_app_java_resources`). Brave's prepare/branding step
  provides that file, so this target compiles in M4's full build. 0223 is
  Vanadium code that ships in Vanadium 156.
- `out/m3check` was left in place. It's scratch output and can be deleted.

## 5. Signing key plan (the maintainer runs this himself; revised in review round 3 and the key-script recheck)

the maintainer ran 05a, 05b and 05c on 2026-11-01 (see "Keygen done" and "05b/05c done"
below). No key, keystore, password or passphrase goes into the repo, the vault
or any log. Every password is typed at a keytool, apksigner
or gpg prompt; no script takes one as an argument, env var or file.

- Key directory: `~/<keys-dir>/` (mode 700). 05a has been run (see "Keygen done" below).
  - `valor-release.p12`: PKCS12 keystore, alias `valor`, RSA 4096, 10000 days,
    `CN=Valor Browser, O=isolectual` (secret).
  - `valor-release-cert.pem`: public certificate.
  - `valor-release-cert.sha256`: public fingerprint, `AA:BB:...` form.
  - `valor-release.lineage`: only exists after a v3 key rotation (see below).
- `BACKUP_DIR` (second local copy): the maintainer’s choice, required, no default. 05b
  fails closed unless it is on a mounted, real block-device filesystem (not
  tmpfs, ramfs, overlay, squashfs, FUSE, NFS, CIFS/SMB or 9p; the findmnt source
  must start with `/dev/`) that isn't the root filesystem, on a different
  **physical disk** from `$HOME` and `~/<keys-dir>` (parent disk via `lsblk -s`,
  which walks LUKS/LVM down to the one TYPE=disk and fails closed on several disks,
  loop, zram or network disks), and whose real path (symlinks and `..` resolved) is outside the
  vault, the repo and `~/<keys-dir>` (R12, K1, K4, K5). 05b records the location
  (path, filesystem UUID, disk model and serial; no secrets) in
  `~/<keys-dir>/backup-locations.txt`.
- `OFFSITE_DIR` (required, R2, K2): an encrypted copy on a USB stick that is then
  stored away from this machine. 05c requires a disk with `RM=1`, `HOTPLUG=1` or
  `TRAN=usb`, refuses `$HOME`'s disk and the disk recorded for `BACKUP_DIR`,
  prints the disk's model and serial and waits for the maintainer to type `yes`. The
  backup drive stick used ([device], [size omitted]) is vfat and has no file permissions, so
  gpg's AES-256 encryption carries all the protection.
- Before 05a (the maintainer, recommended by the recheck, not done by any script):
  - Add deny rules for `~/<keys-dir>/**`, the chosen `BACKUP_DIR` and
    `/media/**/valor*` (Read, Bash, Grep, Glob) to `<agent-settings>` and
    any other agent config. Mode 600/700 doesn't stop processes running as the maintainer.
  - Run 05a, 05b, 05c and 06 in a plain terminal: no `script`, no asciinema, no
    tmux `pipe-pane` or other input logging (K20).
  - Swap should be encrypted or off (K7). On PopOS today it is `/dev/dm-0`
    (encrypted) plus zram; the scripts warn about any other swap device.
- Release cert SHA-256 fingerprint: see "Keygen done" below.

### Keygen done (05a, run by the maintainer; reported 2026-11-01 via Passkey Conductor)
Public certificate data only, as reported from `keytool -list -v`. No agent
read the keystore or `~/<keys-dir>`.
- SHA-256: `C0:26:92:64:32:14:55:B4:80:5F:0E:C5:67:8E:27:3E:C6:1A:EE:E3:F0:9A:8D:0B:74:76:E6:F3:26:05:BD:CC`
- SHA-1: `A4:35:B4:4E:8C:0C:01:91:0E:63:E4:0B:52:03:95:36:9F:DF:BB:0E`
- Serial: `b1feb78f6abb0adb`
- Valid until: 2054-03-19
- 05b's first run failed closed (`cannot resolve the physical disk of /dev/mapper/luks-…`):
  `BACKUP_DIR` is on LUKS directly on the whole disk [device], which the old PKNAME walk
  couldn't resolve. Fixed in `keys-common.sh` (`parent_disk` now uses `lsblk -s`,
  commit 32b97d5); 05b then ran (below).

### 05b/05c done (run by the maintainer, 2026-11-01; from Build-Log 018-PC and 019-PC)
Public data only. No agent read `~/<keys-dir>`, the backup or the stick.
- 14:16 PST, `BACKUP_DIR=/media/<user>/<backup-drive>/signing-backup scripts/05b-keygen-backup-export.sh`:
  backup on backup drive ([device], LUKS on the whole disk, ext4). The fingerprint 05b printed
  **matches 05a**: `C0:26:92:64:…:05:BD:CC` (full value above, and in
  `docs/release-cert.sha256`). 05b recorded the location in `backup-locations.txt`.
- 14:23 PST, `OFFSITE_DIR="/media/<user>/<backup-drive>/valor" scripts/05c-offsite-backup.sh`:
  off-site archive `signing-backup-C0269264-20261101.tar.gpg` (plus its `.sha256` and
  `README-restore-signing-backup-C0269264-20261101.txt`) on the backup drive stick
  ([device], vfat, [size omitted]).
- 14:28 PST, after unmount, eject and replug: `scripts/05c-offsite-backup.sh --restore-test
  "/media/<user>/<backup-drive>/valor/signing-backup-C0269264-20261101.tar.gpg"` → **RESTORE TEST OK**
  (archive sha256, manifest, cert vs `.sha256`, keystore byte-identical to the local one,
  `keytool -certreq` key-use check, fingerprint `C0:26:…:BD:CC`); 05c recorded
  `restore_test_passed=` in `backup-locations.txt`.
- **Still open (the maintainer):** store the stick away from this machine.

### Commands the maintainer runs, in a terminal, in order
```
cd ~/Projects/yubikey-for-degoogled-brave
scripts/05a-keygen-generate.sh
#   keytool: new password twice, then once more for the `keytool -list -v` check
BACKUP_DIR=/path/you/choose scripts/05b-keygen-backup-export.sh
#   keytool: password once (cert export); prints the fingerprint
OFFSITE_DIR=/media/<user>/<backup-drive>/valor scripts/05c-offsite-backup.sh
#   shows the stick's model and serial: type yes; gpg: new passphrase
# REQUIRED next (K3): unmount the stick, unplug it, plug it back in, then
scripts/05c-offsite-backup.sh --restore-test /media/<user>/<backup-drive>/valor/signing-backup-<fpr8>-<date>.tar.gpg
#   gpg passphrase, then keytool password
```
Repeat the restore test from time to time, ideally on another machine (the
plaintext `README-restore-*.txt` on the stick explains it without this repo).

- All four scripts require a TTY on stdin, stdout and stderr, refuse root, set
  `ulimit -c 0`, unset `JAVA_TOOL_OPTIONS`, `_JAVA_OPTIONS`, `JDK_JAVA_OPTIONS`,
  `CLASSPATH`, `LD_PRELOAD` and `LD_LIBRARY_PATH`, and run keytool, gpg and
  apksigner from a private directory (so a JVM crash file can't land in the repo;
  `.gitignore` also covers `hs_err_pid*.log` and core files) (K7). They only use
  the bundled JDK and refuse a JDK older than 17 (K15).
- 05a only generates (and runs `keytool -list -v`). It refuses if the keystore,
  cert, fingerprint, lineage or backup-note path is taken, including a dangling
  symlink, and refuses a symlinked `~/<keys-dir>` (R13, K16, K5). If `-list -v`
  fails, it says the new keystore can't be opened with the password typed and
  that it is safe to delete it and rerun (K13).
- 05b is idempotent. It skips the steps that are already done and refuses to
  overwrite anything that differs (or a symlink or a dangling path). Each copy
  goes to `<file>.partial.<pid>`, is synced and compared with `cmp`, then moved
  into place with `mv -n`; an interrupted copy is shredded on exit and never
  blocks a rerun. A differing file gets both sizes and sha256s and the hint
  "probably a truncated copy" (K6). Sidecar files are written with noclobber (K17).
- 05c pipes `tar` straight into `gpg --pinentry-mode loopback --no-symkey-cache
  --symmetric --cipher-algo AES256 --s2k-digest-algo SHA512 --s2k-count 65011712`,
  so no plaintext temp copy is written and gpg reads the passphrase on the
  terminal, never in a desktop dialog that offers to save it (K12). The archive
  includes a SHA-256 manifest; it is written as `.partial` and renamed only after
  gpg succeeds. 05c also writes `<archive>.sha256` and a plaintext
  `README-restore-<archive>.txt` (no secrets) (K6, K17, K18). It does not run the
  restore test itself, because straight after writing gpg would read the page
  cache, not the stick (K3).
- `--restore-test` checks `<archive>.sha256`, decrypts into a mode-700 temp
  directory in `/dev/shm` (RAM), runs `sha256sum -c` on the manifest, compares
  the restored certificate's fingerprint with the restored `.sha256` and with
  `~/<keys-dir>/valor-release-cert.sha256`, `cmp`s the keystore when the local
  one exists, proves the private key works with `keytool -certreq` (the request
  is written into the RAM directory), records the pass in
  `backup-locations.txt`, and shreds everything on exit (K3).
- `scripts/tests/05-keygen-selftest.sh` checks the guard logic with stub
  keytool, java, gpg, findmnt, lsblk and mountpoint and a fake `$HOME`. It
  cannot create a real key (§9).

The same steps by hand (equivalent to 05a + 05b; BACKUP_DIR chosen by the maintainer):
```
K=~/<brave-build-dir>/brave-browser/src/third_party/jdk/current/bin/keytool
$K -genkeypair -keystore ~/<keys-dir>/valor-release.p12 -storetype PKCS12 \
   -alias valor -keyalg RSA -keysize 4096 -validity 10000 \
   -dname "CN=Valor Browser, O=isolectual"
chmod 600 ~/<keys-dir>/valor-release.p12
$K -list -v -keystore ~/<keys-dir>/valor-release.p12 -storetype PKCS12 -alias valor
findmnt -n -o TARGET,FSTYPE,SOURCE --target "$BACKUP_DIR" | tail -n1   # not /, a real fs type, a /dev/ source
lsblk -n -r -s -o NAME,TYPE "$(findmnt -n -o SOURCE --target "$BACKUP_DIR" | tail -n1)"  # the TYPE=disk line: exactly one, not $HOME's disk
mkdir -p "$BACKUP_DIR" && chmod 700 "$BACKUP_DIR"
cp ~/<keys-dir>/valor-release.p12 "$BACKUP_DIR/" && chmod 600 "$BACKUP_DIR/valor-release.p12"
cmp ~/<keys-dir>/valor-release.p12 "$BACKUP_DIR/valor-release.p12"
$K -exportcert -rfc -alias valor -keystore ~/<keys-dir>/valor-release.p12 \
   -file ~/<keys-dir>/valor-release-cert.pem
openssl x509 -in ~/<keys-dir>/valor-release-cert.pem -noout -fingerprint -sha256
```

### Key rotation (R14)
- Android only accepts an update signed by the same key. The one supported way
  to replace the key later is APK Signature Scheme v3 rotation:
  `apksigner rotate --out valor-release.lineage --old-signer --ks old.p12
  --new-signer --ks new.p12`, then sign with
  `apksigner sign --ks new.p12 --lineage valor-release.lineage ...`
  (06 passes `--lineage` automatically when `~/<keys-dir>/valor-release.lineage`
  exists).
- The lineage file must be backed up with the key: 05b and 05c include it when
  it exists. Authnkey's `privileged_apps.json` pins one fingerprint, so a rotation
  also needs a new allowlist entry.
- Don't read the PKCS12 with JDK 8 or older. It can't read JDK 25's PBES2
  defaults; use the bundled JDK.

## 6. What M4 needs

Full checklist: `docs/M4-checklist.md`. In short:
1. Done 2026-11-01: the maintainer ran 05a, 05b, 05c and, after replugging the stick, `05c --restore-test`
   (§5, "05b/05c done"); fingerprint recorded here, in the Brief and in `docs/release-cert.sha256`.
   Still open: the stick goes off-site (the maintainer).
2. First step of every build: `scripts/04-apply-patches.sh --verify` (R8).
   Rerun `scripts/04-apply-patches.sh` after every Brave sync.
3. Build with `target_android_output_format="apk"` and with
   `brave_android_keystore_*` / `brave_android_key_password` /
   `brave_android_pkcs11_*` unset. Brave's `sign_app` step then never runs, and
   the password never reaches args.gn, ninja or the logs (R4).
4. Sign with `scripts/06-sign-apk.sh` (R3). It's written but has not been run.
5. Brave's prepare step (resources/branding) and `src/brave/vendor/depot_tools` on PATH.
6. Open decisions: `enable_android_secondary_abi`. The `applicationId` was decided
   on 2026-11-01: `com.isolectual.valor` (§10, C4).
7. D2: Authnkey self-build with Valor's package name and fingerprint in
   `privileged_apps.json`. D4: release build plus `setprop log.tag.ChromiumWebauthn DEBUG`.

## 7. Problems / notes

- `scripts/` now has two `04-` scripts (`04-record.sh` from M1 and
  `04-apply-patches.sh`). Both are kept. A renumber can happen later if wanted.
- The 0223 target can't be compile-checked before Brave's prepare step (see §4).
- The patches stay applied to `~/<brave-build-dir>/brave-browser/src`. The script
  is idempotent, so rerunning it is safe.
- Round 3: `scripts/05-keygen.sh` was replaced by 05a/05b/05c (R13, R2).

## 8. Review round 3 (Claude, approve with changes): resolutions

Review: `docs/reviews/M3-claude-review.md` (read only). Triage: the Brief, "round 3".
In round 3 no key was generated, nothing was built, and M4 had not started (the key
was made later, §5 "05b/05c done").

| R | Resolution |
|---|---|
| R1 | Done (docs). Vanadium's `LICENSE.WebView-note`, `LICENSE.Apache-2.0-note` and `LICENSE.FTL-note` were copied unmodified from `0202b7b` into `patches/` (now in SHA256SUMS). The per-release GPL source tag step is in `docs/M4-checklist.md` §E. |
| R2 | Done (docs + script). New `scripts/05c-offsite-backup.sh` makes a gpg AES-256 symmetric copy to a USB stick (vfat, so encryption carries the protection), and prints the restore step; it no longer tests straight after writing (K3). `--restore-test FILE`, run after unplug and replug, checks the archive `.sha256`, decrypts to `/dev/shm`, checks the manifest, the fingerprint and `cmp`, proves the key with `keytool -certreq`, and shreds. Done 2026-11-01 (§5 "05b/05c done"). The physical medium is the maintainer’s choice. |
| R3 | Done (script, not run). `scripts/06-sign-apk.sh`: pinned `out/android_Release_arm64/apks/ChromePublic.apk` (from `//chrome/android:chrome_public_apk` via `//brave:brave`; verified in `brave/build/android/BUILD.gn` `copy("brave")` and `config.ts` outputDir), APK output required, `zipalign -p -f 4` + `-c` before signing, apksigner TTY prompt, `verify -v --print-certs`, SHA-256 equal to 05b's fingerprint (since C2, §10: equal to `docs/release-cert.sha256`), pinned output `~/<brave-build-dir>/release/ValorBrowser-arm64-release.apk`. Debug-signed APKs stay on the machine. Rules in `docs/M4-checklist.md` §B and §C. |
| R4 | Done. 06 refuses if args.gn sets `brave_android_keystore_*`, `brave_android_key_password` or `brave_android_pkcs11_*`; never `--ks-pass pass:`/`env:`; no tee (06 requires a TTY on stdin, stdout and stderr). Checklist §B.5. |
| R5 | M6 item (checklist §D). |
| R6 | On hold for the maintainer. No change; PPAA stays true. |
| R7 | Done. `docs/M2-report.md` T23: hybrid=false, conditionalCreate=false, conditionalGet=true, isUVPAA=true, PPAA=true (record whether it matches isUVPAA). |
| R8 | Done. `04-apply-patches.sh --verify` (read-only) fails unless all 6 are applied and the tree hashes match. It's step 0 of 06 and step B.1 of the M4 checklist. It detects the unpatched-tree-plus-leftover-`CredManUiRecommenderImpl.java` state and prints the `rm` fix. "Rerun 04 after every sync" is documented in the script header and checklist §B.2. |
| R9 | Done. SHA256SUMS now covers `series`, the license files and `TREE-SHA256SUMS`. 04 checks it with `--strict`, requires exactly 6 series entries, and requires every series entry to be in SHA256SUMS. |
| R10 | Done. The pending patches are applied with one `git apply` call (atomic), which is the same call that was checked. |
| R11 | Done. Before the first apply, `git diff --quiet HEAD --` on the touched files (and the new file must be absent via the leftover check). After applying, and in `--verify`, sha256 of the 5 files is checked against `patches/TREE-SHA256SUMS` (also listed in `patches/README.md`). The expected values were computed by applying the series to the pristine HEAD files in a temp dir; they match the tree. |
| R12 | Done. `BACKUP_DIR` is required with no default. `<vault>/signing-backup` is listed only as a candidate. Fails closed if the path's mount is `/`, isn't a `mountpoint`, has the same `stat -c %d` as `$HOME`, or has the same findmnt source. It refuses paths in the vault or the repo. |
| R13 | Done. 05 split into `05a-keygen-generate.sh` (generate only) and `05b-keygen-backup-export.sh` (idempotent backup and export). Both use `[ -e "$p" ] \|\| [ -L "$p" ]` and refuse to overwrite. |
| R14 | Done. 05a runs `keytool -list -v` after generating. v3 rotation (`apksigner rotate`, lineage file) is documented in §5. 05b/05c back up the lineage file and 06 passes `--lineage` when it exists. |
| R15 | Done (docs). `patches/README.md`: Vanadium code is GPL-2.0-only; 0223's BSD header is boilerplate; the APK must go out under GPLv2 terms with source (checklist §E). |
| R16 | Done (cheap). Tag → commit re-checked with `git ls-remote`, and the three patches plus LICENSE files re-downloaded at `0202b7b` match by sha256 (recorded in `docs/reference/vanadium/README.md`). |
| R17 | Waiting on the maintainer (author identity; also fixes `[PATCH n/3]` numbering). |
| R18 | Waiting on the maintainer (top-level LICENSE). |
| R19 | Rejected in triage; no change. |
| R20 | Rejected in triage; no change. |
| R21 | Done. The log name now has the mode, nanoseconds and PID: `04-apply-patches-<mode>-<YYYYmmdd-HHMMSS-N>-<pid>.log`. |

New scripts: `scripts/keys-common.sh` (sourced), `scripts/05a-keygen-generate.sh`,
`scripts/05b-keygen-backup-export.sh`, `scripts/05c-offsite-backup.sh`,
`scripts/06-sign-apk.sh`, `scripts/tests/05-keygen-selftest.sh`. `scripts/05-keygen.sh` was removed.
04 also runs `git apply` with `-c apply.whitespace=nowarn`, so a local git setting can't change the result.

### Verification (2026-10-31 22:59 PDT, PopOS)
- `bash -n`: OK for all 7 changed scripts. `shellcheck -x` 0.10.0 (installed user-local
  in `~/.local/bin`, no sudo): 0 findings in the 7 files.
- `scripts/04-apply-patches.sh --verify`: base OK, series 6 and checksums OK, all 6
  "already applied", tree hashes OK, `== OK`, rc 0.
- `scripts/tests/05-keygen-selftest.sh`: 26 passed, 0 failed at the time (now 85 with a gpg
  stub and the disk cases; see "Current verification" at the end). It used a stub keytool, a fake
  `$HOME` in /tmp and a tmpfs "disk" in /dev/shm, and no gpg. It covered the
  no-TTY refusal, generate, modes, `-list -v`, refusing an existing keystore or a dangling
  keystore symlink, BACKUP_DIR missing/relative/root fs/unmounted/same device as `$HOME`,
  refused paths not being created, backup and export, idempotent rerun (no second export),
  refusing a different or dangling backup, the 05c guards, 06's no-TTY refusal, and that no
  `-storepass`/`-keypass` is ever passed.
- Not exercised: 04's leftover-file and dirty-tree branches (they need the real Chromium
  base commit, and I didn't modify the tree to fake that state); the 05c gpg path; any of 06
  after its TTY check (no APK yet). `~/<keys-dir>` is still empty.

## 9. Key-script recheck (Claude, SAFE TO RUN): resolutions

Review: `docs/reviews/M3-keyscripts-recheck.md` (read only). Triage: the Brief,
"round 3b". No key was generated, no gpg ran on real data, nothing was built.

| K | Resolution |
|---|---|
| K1 | Done. `require_separate_disk` refuses fstypes tmpfs, ramfs, devtmpfs, overlay, squashfs, fuse/fuse.*/fuseblk, nfs*, cifs, smb3 and 9p, and requires a findmnt SOURCE under `/dev/`. The self-test's tmpfs case now expects refusal (fake tables, plus a tmpfs stand-in); the positive cases use stub findmnt/lsblk/mountpoint on PATH, so the real check is unchanged. |
| K2 | Done. 05c resolves `OFFSITE_DIR` to its parent disk (`lsblk -s`, walked down through LUKS/LVM to the single TYPE=disk; since 32b97d5), refuses `$HOME`'s, `~/<keys-dir>`' and the recorded `BACKUP_DIR`'s disk, requires `RM=1`, `HOTPLUG=1` or `TRAN=usb`, prints model and serial, and requires `yes`. |
| K3 | Done. 05c no longer runs the restore test right after writing; it prints the unplug, replug, `--restore-test` step, and §5 and the checklist require it. `--restore-test`: archive `.sha256`, manifest `sha256sum -c`, fingerprint against the restored `.sha256` and `FPR_FILE`, `keytool -certreq` into the RAM dir (shredded). |
| K4 | Done. `<vault>` removed from 05b's comment and from §5; `realpath -m` of the target compared with the real paths of the vault, the repo and `~/<keys-dir>`; 05a's and 05c's prompt text require a 20+ character random password; 05b writes `backup-locations.txt`. |
| K5 | Done (it came with K2's disk resolution): `BACKUP_DIR` must be on a different physical disk from `$HOME` and `~/<keys-dir>`; a symlinked `~/<keys-dir>` is refused. |
| K6 | Done. `.partial.<pid>` copy, `sync -f`, `cmp`, `mv -n`, shredded on exit; sizes, sha256s and a "truncated copy" hint on a mismatch; 05c writes `.partial` and renames after gpg. |
| K7 | Done. `ulimit -c 0`, the JVM and linker variables unset, a private working directory, swap warning, `.gitignore` entries. |
| K8-K11, K14, K19 | Deferred to before M4 signing: open in `docs/M4-checklist.md` §F. |
| K12 | Done. `--pinentry-mode loopback` (and SHA-512, 65011712-iteration S2K). |
| K13 | Done. A failed `-list -v` explains that deleting the new keystore and rerunning is safe. |
| K15 | Done. Bundled JDK only; refuses a major version below 17 (prints `java -version`). |
| K16 | Done (05a part). 05a refuses an existing lineage file (and backup note). 06's rotated-signer parsing is still fail-safe; revisit when rotating. |
| K17 | Done. `.sha256` sidecars and README written with noclobber after `path_taken` checks; `FPR_FILE` read only if it is a plain file (05b, 05c, 06); 06 also checks `CERT`. |
| K18 | Done. `README-restore-<archive>.txt` on the stick. |
| K20 | Done. "No script, asciinema or tmux logging" in the headers of 05a, 05b, 05c and 06, in the TTY-refusal message and in §5. |

### Verification (2026-10-31, PopOS)
`bash -n` and `shellcheck -x` 0.10.0 clean on the 6 changed scripts; self-test
72 passed, 0 failed; `04-apply-patches.sh --verify` rc 0.

## Current verification (2026-11-01, PopOS, close-review round)
- `scripts/tests/05-keygen-selftest.sh`: 85 passed, 0 failed (stub keytool, java,
  gpg, findmnt, lsblk, mountpoint; no real key).
- `scripts/tests/06-sign-selftest.sh`: 49 passed, 0 failed (stub
  zipalign, apksigner, aapt2, autoninja and 04; nothing signed).
- `bash -n`: clean on every script. `shellcheck -x` 0.10.0: clean on the 8 M3
  scripts (04-apply-patches, 05a, 05b, 05c, keys-common, 06, both self-tests). The
  untouched M1 scripts (00-03, 04-record, env.sh) still have info/warning notes
  (SC1091, SC2015, SC2148, SC2034).
- `scripts/04-apply-patches.sh --verify`: rc 0.

## 10. M3 close review (round 4, Claude): resolutions

Review: `docs/reviews/M3-close-review.md` (read only). Triage: the Brief, "round 4".
No key was read, nothing was built, no 05a/05b/05c/06 was run by an agent.

| C | Resolution |
|---|---|
| C1 | Closed (accepted, documented). the maintainer chose option (a) on 2026-11-01 15:23 PST (via Passkey Conductor): no `valor-0004`, Vanadium 0246/0253 unchanged. The Play-present routing and the two differences from stock Brave are in `patches/README.md` and `README.md`, checked against the code with file:line; M5 tests T25-T27 (`docs/M2-report.md` §7, checklist §D). |
| C2 | Done. `docs/release-cert.sha256` holds the public SHA-256 (one line). 06 requires it to match byte for byte (format-checked), requires `~/<keys-dir>`' cert and fingerprint file to equal it, and requires `fingerprint=` (same value), `backup_dir=` and `restore_test_passed=` in `backup-locations.txt`. Closes K9, K10. |
| C3 | Done. 06 runs `autoninja -C out/android_Release_arm64 -n chrome_public_apk` (Brave's bootstrapped depot_tools; autoninja picks siso or ninja like the build) and refuses unless it prints `no work to do`; refuses if `args.gn` or any `TREE-SHA256SUMS` file is newer than the APK; prints the APK mtime. Closes K8; R8 closed again. (I): siso's exact `-n` wording was read from the binary's strings (`ninja: no work to do.`), not from a run. |
| C4 | Done, except build-time verification. the maintainer chose the applicationId `com.isolectual.valor` (2026-11-01 15:22 PST, via Passkey Conductor); 06's `EXPECTED_PACKAGE` holds it and the M4 build command passes `--gn chrome_public_manifest_package:com.isolectual.valor` (checklist B.8). Still to check in M4: `args.gn` and `aapt2 dump badging` show it; the hardcoded `com.brave.*` names are rebrand-patch work. 06 reads `aapt2 dump badging`: package must equal `EXPECTED_PACKAGE`, and versionCode must be a positive integer above every entry in `~/<brave-build-dir>/release/released-versions.txt` (06 appends one line per signed release; a malformed line, or signed APKs with no history file, is refused). 06 checks and signs one private copy of the APK, so a build running meanwhile can't swap it. Where it is set: see the M4 checklist B.8. |
| C5 | Done. §5 "05b/05c done", §6.1, checklist §A. Storing the stick off-site is the maintainer’s. |
| C6 | Done. §3, §5 (`lsblk -s`, stick, by-hand command), R2 row, §8 counts, §9 verification, K2 row. |
| C7 | Done. Checklist B.8: exact `pnpm run build Release ...` command and environment. |
| C8 | Done. Checklist §D: M5 log check. |
| C9 | Skipped this round (before going public, K11). |
| C10 | Done. `scripts/tests/06-sign-selftest.sh` (counts above). |
| C11 | Done. valor-0001 subject and comments say "request routing"; filename kept so `series` and older docs still match. `SHA256SUMS` and `TREE-SHA256SUMS` updated (Fido2CredentialRequest.java now `1f0de5db…`); `04 --verify` rc 0. Comment-only change, so M3's compile check still applies (not recompiled). M2-report keeps its old wording as history. |
| C12 | Done. 04 asserts that the sorted `TOUCHED` list equals the `TREE-SHA256SUMS` file list (K19). |
| C13 | Done. The three LICENSE notes in `patches/` match Vanadium `0202b7b` by sha256 (fetched 2026-11-01); listed in `docs/reference/vanadium/README.md`. |
