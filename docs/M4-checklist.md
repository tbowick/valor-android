# M4 checklist: build and sign Valor Browser (written in M3, review round 3, key-script recheck)

§A was done by the maintainer on 2026-11-01 (except storing the stick off-site); nothing
else on this list has been run. M4 starts only on the maintainer’s go. R-numbers refer
to the M3 review (`docs/reviews/M3-claude-review.md`), K-numbers to the key-script
recheck (`docs/reviews/M3-keyscripts-recheck.md`).

## A. Before M4 signing (key, the maintainer)
- [x] `scripts/05a-keygen-generate.sh`, then `BACKUP_DIR=... scripts/05b-keygen-backup-export.sh`,
      then `OFFSITE_DIR=... scripts/05c-offsite-backup.sh` (see `docs/M3-report.md` §5).
      the maintainer chooses BACKUP_DIR and the USB stick (R2, R12, R13). Done 2026-11-01:
      BACKUP_DIR on backup drive ([device]), OFFSITE_DIR on the backup stick ([device]); see
      `docs/M3-report.md` §5 "05b/05c done".
- [ ] Before 05a: use a plain terminal with no input logging (K20).
- [x] After 05c: unmount, unplug and replug the stick, then
      `scripts/05c-offsite-backup.sh --restore-test <archive>` passed
      using the required secrets (05c does not run it itself) (R2, K3).
      RESTORE TEST OK at 14:28 PST 2026-11-01.
- [ ] The stick is stored away from this machine (R2).
- [x] Fingerprint (`~/<keys-dir>/valor-release-cert.sha256`, public) recorded in
      `docs/M3-report.md`, the Brief and `docs/release-cert.sha256` (C2).

## B. Build rules
1. **First step of every build and of signing:** `scripts/04-apply-patches.sh --verify` (R8).
   It is read-only and exits non-zero unless all 7 patches are applied and the 11
   patched files (5 Chromium, 6 brave-core) match `patches/TREE-SHA256SUMS`. If it
   reports a leftover new file (`CredManUiRecommenderImpl.java` or
   `valor_default_subscriptions.h`), follow the printed fix
   (`rm` the file, then `scripts/04-apply-patches.sh`).
2. **Rerun `scripts/04-apply-patches.sh` after every Brave sync** (`npm run sync`,
   `--init`, `--force`, or any `gclient sync --reset`), then `--verify` again.
3. Output format: `target_android_output_format = "apk"` (Brave's default for
   Release is `aab`, which apksigner can't sign; `buildArgs.ts:245-247`) (R3).
4. Target: `//brave:brave` (Brave's default `buildTargets`), which builds
   `//chrome/android:chrome_public_apk` and copies `apks/ChromePublic.apk` to
   `apks/BraveMonoarm64.apk` (`brave/build/android/BUILD.gn` `copy("brave")`).
   That is ChromePublic, not Trichrome, so no static-library cert digest is
   baked in (R3). Out dir: `out/android_Release_arm64` (`config.ts` outputDir).
   Don't build `create_dist`: it pulls in `sign_app`.
5. **Never set** `brave_android_keystore_path`, `brave_android_keystore_name`,
   `brave_android_keystore_password`, `brave_android_key_password` or
   `brave_android_pkcs11_*`, in args.gn, `.env`, npm config or the command line
   (R4). With the keystore path unset, `config.shouldSign()` is false and
   `skip_signing` is true. If any of them was ever set, treat the password as
   exposed (it lands in args.gn, build.ninja, ninja's failure echo, the env config
   and `/proc/<pid>/cmdline`).
6. The build's APKs (`apks/ChromePublic.apk`, `apks/BraveMonoarm64.apk`) are
   **debug-signed by Chromium's build. They never leave this machine** (R3).
7. Long steps in their own tmux session with logs in `~/<brave-build-dir>/logs/`. The
   signing step is not one of them (see C).
8. **Exact release build (C7; ran 2026-11-01 as attempt 3, Build-Log 028-CL/029-CL).** In a tmux session, from a plain shell:
   ```
   cd ~/<brave-build-dir>/brave-browser/src/brave
   node --version      # must be in env.sh NODE_RANGE (>=24.16.0 <25.0.0)
   pnpm --version      # env.sh PNPM_VERSION (11.28.9)
   ~/Projects/yubikey-for-degoogled-brave/scripts/04-apply-patches.sh --verify   # rc 0 (B.1)
   set -o pipefail   # so a failed build is not hidden by tee
   pnpm run build Release --target_os=android --target_arch=arm64 \
     --target_android_output_format=apk \
     --gn chrome_public_manifest_package:com.isolectual.valor \
     2>&1 | tee ~/<brave-build-dir>/logs/m4-build-$(date +%Y%m%d-%H%M%S).log
   ```
   - What it does (`build/commands/lib/build.ts`, `config.ts`): `branding.update()`
     (the prepare/branding step that provides the resources 0223's target needed
     in M3 §4), `gn gen out/android_Release_arm64` with args from `buildArgs.ts`,
     then `autoninja -C out/android_Release_arm64 brave` (default target `brave`).
     It puts Brave's bootstrapped `src/brave/vendor/depot_tools` on PATH itself;
     don't use `src/third_party/depot_tools` (not bootstrapped).
   - siso or ninja: `use_siso` is not in Brave's args, and `build/toolchain/siso.gni`
     defaults it to true because `build/config/siso/.sisoenv` exists, so this
     builds with siso (v1.6.3) locally (`use_remoteexec` defaults to false). Don't
     switch an out dir between siso and ninja without `gn clean`.
   - Release with no `--channel` means channel stable and
     `chrome_public_manifest_package = "com.brave.browser"` (`buildArgs.ts:231-233`).
     **That clashes with real Brave (C4).** the maintainer chose the applicationId
     `com.isolectual.valor` (2026-11-01 15:22 PST), so the command above passes
     `--gn chrome_public_manifest_package:com.isolectual.valor`. Extra `--gn` args
     are merged last (`buildArgs.ts:319`); the value is not JSON, so it stays a
     string (`config.ts:641-649`). 06's `EXPECTED_PACKAGE` holds the same value.
   - [x] (2026-11-01, Build-Log 029-CL) After `gn gen`: the effective args have
     `chrome_public_manifest_package = "com.isolectual.valor"`. Brave's `args.gn` only
     imports `args_generated.gni`, where the values are; read them with
     `gn args out/android_Release_arm64 --list --short` (06 does, K11).
   - [x] (2026-11-01, Build-Log 029-CL: com.isolectual.valor, versionCode 429800004, arm64-v8a only) After the build: `$BUILD_TOOLS/aapt2 dump badging
     out/android_Release_arm64/apks/ChromePublic.apk | grep -m1 '^package:'` shows
     `name='com.isolectual.valor'` (06 checks this too, and refuses otherwise).
   - Not done now (rebrand-patch work, M4/M6): Brave Java and resources still
     hardcode `com.brave.*` names that may need to follow the new package:
     `BraveConstants.java:21-24` (`BRAVE_PRODUCTION_PACKAGE_NAME` and the channel
     names), `BraveActivity.java:312` (`CHANNEL_ID "com.brave.browser"`) and
     `brave-res/xml/autofill_service_configuration.xml:21-23`. The first build only
     checks that the package override works.
   - Never add `--gn brave_android_keystore_*`/`key_password`/`pkcs11_*` and keep
     them out of `src/brave/.env` (B.5). `Release` already gives
     `is_official_build=true` (`config.ts` `isOfficialBuild()`). `enable_android_secondary_abi`:
     the maintainer decided **false** (2026-11-01, Build-Log 024-CL), so add
     `--gn enable_android_secondary_abi:false` (Release defaults it to true,
     `build/config/android/abi.gni:33`).
   - **Blocker found on the first run (2026-11-01 16:05, Build-Log 024-CL):** `gn gen` fails
     with `assert(brave_services_key != "")` (`brave/components/constants/BUILD.gn:16`),
     because official builds need Brave's services key. Waiting on the maintainer (ties into
     open question 5). The generated values are in `args_generated.gni`, not `args.gn`.
     Research (Build-Log 025-CL): only `brave_services_key`, `service_key_search`,
     `service_key_aichat` and `service_key_stt` are empty by default; Brave's wiki allows dummy
     values. Open runtime risk: ad-block list downloads (go-updater) and Sync without a valid key.
     **Checked 2026-11-01 (Build-Log 026-CL): go-updater.brave.com answers a keyless update check
     with HTTP 403 "Missing auth header", so Shields' ad-block lists will most likely not download.**
     Project-level decision for the maintainer and Grok before or after the first build.
   - **Attempt 2 (placeholder keys, Build-Log 027-CL):** key asserts passed; gn gen then failed because
     `//chrome/android:validate_expectations` (official arm64 stable, expectations.gni:9-22) needs the
     32-bit targets. `enable_android_secondary_abi=false` doesn't work with an official build (the maintainer turned it back on).
   - **Attempt 3 (Build-Log 028-CL, 029-CL): 32-bit on, four placeholder keys
     (`--gn brave_services_key:valor-placeholder-not-a-brave-key`, same for `service_key_search`,
     `service_key_aichat`, `service_key_stt`). Built OK 2026-11-01 18:20 in about 1 h 50 min.** Use this
     command (B.8 plus the four placeholders) until the Shields/services-key question is settled.
     Next: the maintainer runs 06 (section C); Grok reviews Build-Log 024-029-CL.
   - Expected result: `out/android_Release_arm64/apks/ChromePublic.apk`, then sign
     with 06 (C).

## C. Signing: `scripts/06-sign-apk.sh` (R3, R4)
the maintainer runs it himself in a terminal after the build. What it does:
1. `04-apply-patches.sh --verify`; refuses unless all 7 patches are verified.
2. Checks the effective gn args (`gn args --list --short`, so `args_generated.gni`
   counts): APK output, and no `brave_android_keystore_*`, `key_password` or
   `pkcs11_*` set in args.gn or the files it imports. Refuses if gn fails.
3. Pinned input `out/android_Release_arm64/apks/ChromePublic.apk`; pinned output
   `~/<brave-build-dir>/release/ValorBrowser-arm64-release.apk`, which must not exist yet.
4. Refuses a stale APK (C3, K8): `autoninja -C out/android_Release_arm64 -n
   chrome_public_apk` must print `no work to do`, and the APK must be newer than
   `args.gn` and every file in `patches/TREE-SHA256SUMS`. Then `aapt2 dump badging`
   (C4): package must equal `EXPECTED_PACKAGE` in 06 (`com.isolectual.valor`) and
   versionCode must be above
   every line of `~/<brave-build-dir>/release/released-versions.txt`.
   The expected fingerprint (C2, K9, K10) is `docs/release-cert.sha256` in this repo,
   byte for byte; `~/<keys-dir>/valor-release-cert.pem`, `valor-release-cert.sha256`
   and `backup-locations.txt` (`fingerprint=`) must equal it, and the note must have
   `backup_dir=` and `restore_test_passed=`.
5. `zipalign -p -f 4`, then `zipalign -c -p 4`, **before** signing (the same order
   as Brave's `sign_apk.py`). It never realigns after signing, because that breaks v2/v3.
6. `apksigner sign --ks ~/<keys-dir>/valor-release.p12 --ks-type PKCS12
   --ks-key-alias valor [--lineage ...]`. apksigner prompts on the TTY.
   **No `--ks-pass pass:` or `env:`.** If automation is ever needed, use only
   `--ks-pass file:` on a mode-0600 tmpfs file deleted straight after.
7. `zipalign -c -p 4` (check only), then `apksigner verify -v --print-certs`. It
   requires a v2 or v3 signature and a signer SHA-256 equal to the recorded fingerprint
   (every `certificate SHA-256 digest:` line, `Signer #1` or build-tools 37's
   `V2 Signer:`/`V3 Signer:` form, must be that one digest).
8. Installs only the signed APK (plus its `.sha256`) into `~/<brave-build-dir>/release/`
   and appends its versionCode to `released-versions.txt`.
   Work files live in a mode-700 temp dir that is deleted on exit.
- The script refuses to run without a TTY on stdin, stdout and stderr. **Don't run it
  through `tee`, `script` or a logged tmux pipe**, and don't log the signing prompt.
- Build-tools path: `third_party/android_sdk/public/build-tools/37.0.0`
  (zipalign, apksigner); java comes from `third_party/jdk/current/bin`.
- After signing: compare the fingerprint with Authnkey's `privileged_apps.json`
  entry (D2).

## D. Before M5/M6
- [x] R7: M2 T23 expected values updated (hybrid=false, conditionalCreate=false).
- [ ] R6 (on hold for the maintainer): passkeyPlatformAuthenticator stays true. The triage
      recommends keeping it with a `// Valor:` comment plus an M5 check.
- [ ] R5 (M6): `Fido2ApiCallHelper.overrideInstanceForTesting` stub in
      `AuthenticatorImplTest`; keep upstream cases with Play=true (proves the no-op);
      add Play=false cases (hybrid=false, conditionalCreate=false). Run the whole
      `components/webauthn` junit suite once and record which failures come from
      0246 and which from Valor.

- [ ] C8 (M5, on the device, owner profile, first WebAuthn request in CHROME mode):
      `adb shell setprop log.tag.ChromiumWebauthn DEBUG`, restart Valor, then
      `adb logcat -s cr_ChromiumWebauthn` (the tag gets the `cr_` prefix, M2 §7) while a site calls `navigator.credentials.create`
      or `.get`. Expect `[CredManSupportProvider] Skipped GMS checks because of Android
      version is 15 or newer` and `[Fido2CredentialRequest] Barrier mode is 1`.
      `Mode` is an `@IntDef` int (`Barrier.java:38-46`), so the log prints the number:
      1 = ONLY_CRED_MAN (the review's `<ONLY_CRED_MAN>`), 0 = ONLY_FIDO_2_API, 2 = BOTH.
      Both lines come from `WebauthnLogger.log`, which uses `Log.i` behind the
      `log.tag` check, so they are not stripped from a release build
      (`WebauthnLogger.java:34-40`). Neither line at all: stop (check the
      setprop and restart). Anything other than 1, or UNKNOWN_ERROR, means
      0223's `CredManUiRecommenderImpl` is missing from the APK: stop, don't
      release, check `chrome/android/BUILD.gn:628` and the ServiceImpl processing.

- [ ] C1 (M5, the GrapheneOS profile that has Play): run M2 §7 T25-T27 (GPM passkey via
      Credential Manager, Authnkey/YubiKey selectable, security-key create in 3PP and
      CHROME mode) and record pass/fail. The routing is accepted and documented in
      `patches/README.md` ("Behaviour when Google Play Services are present").

- [ ] Shields S1-S8 (M5, valor-shields-0001; design log
      `~/<brave-build-dir>/logs/shields-preseed-design-20261103.md` §8). Fresh install,
      Wi-Fi on (except S8), wait at least 2 minutes after first start (first
      update check is at 1 minute: `kListCheckInitialDelay`,
      `ad_block_subscription_service_manager.cc:46`).
  - S1. Settings > Brave Shields & privacy > Content filtering (or
        `chrome://adblock`): the 30 lists from `valor_default_subscriptions.h` are
        listed under custom filter lists, enabled, each with an "updated" time.
        Note the real menu labels here (README "Shields" option 0 uses them).
  - S2. https://d3ward.github.io/toolz/adblock.html: most ad/analytics/tracker
        hosts blocked (record the score; well above stock Valor without 0001).
  - S3. https://canyoublockit.com and a page with known cosmetic rules: ad frames
        and placeholders hidden.
  - S4. Add the custom filter `example.com##+js(set-constant, foo, 1)`, open
        https://example.com, check `window.foo` (remote devtools): expected **not**
        set. Scriptlets need resources.json, which only arrives as a component
        (gap, needs valor-shields-0002).
  - S5. YouTube: expected **ads still shown** with 0001 (`+js`/trusted rules don't
        run). Record it; this is not a failure of 0001.
  - S6. Airplane mode, restart Valor, reopen S3: blocking still works from the
        cached lists (`<profile>/FilterListSubscriptionCache/`); the next fetch
        retries hourly once online.
  - S7. Delete one seeded list, restart Valor twice: it stays deleted (the
        `valor.ad_block.default_subscriptions_seeded` local-state flag is set).
        Disable another list, restart: it stays disabled.
  - S8. Cellular only (Wi-Fi off), fresh install: the lists arrive within about
        5 minutes (non-UI downloads use `NetworkRequirements::OPTIMISTIC`,
        `ad_block_subscription_download_manager.cc:86-91`; first check
        `kListCheckInitialDelay` = 1 min, `ad_block_subscription_service_manager.cc:46`).
        Record whether the first-start downloads ran immediately or only from the timer.

## E. Before going public (docs-level gates)
- [x] R1: Vanadium's `LICENSE.WebView-note`, `LICENSE.Apache-2.0-note` and
      `LICENSE.FTL-note` copied unmodified into `patches/` (from Vanadium
      `0202b7b`, sha256 in `patches/SHA256SUMS`).
- [ ] R1: **corresponding-source step per release.** The APK contains GPL-2.0-only
      code (Vanadium patches), so GPLv2 §3 applies: with each published APK,
      provide the complete corresponding source, or a written offer.
      For each release:
      1. Tag this repo `valor-vX.Y.Z` at the commit used for the build.
      2. Record in the tag message and on the release page: the brave-core tag
         and commit, the Chromium version and commit, the `patches/SHA256SUMS`
         and `patches/TREE-SHA256SUMS` hashes, and the args.gn (no secrets in
         it, per B.5).
      3. Link the tag, the brave-core tag and the Chromium tag from the release page.
      4. Keep those sources available for as long as the APK is distributed.
- [ ] R15: 0223 (and 0246, 0253) are distributed by Vanadium under GPL-2.0-only
      (with the three exception notes). The Chromium BSD header in 0223's new
      file is upstream boilerplate and doesn't make it BSD. Consequence: the
      combined APK must be distributed under GPLv2 terms, with source as above.
      The Valor patches, scripts and docs can carry their own license, but the
      APK as a whole goes out under GPLv2 terms.
- [ ] R17 (waiting on the maintainer): author identity for the Valor patches (currently
      `valor-browser@users.noreply.github.com`; recommendation: the maintainer’s own GitHub
      noreply address). Regenerating them also fixes the `[PATCH n/3]` numbering,
      updates `patches/SHA256SUMS` and keeps `TREE-SHA256SUMS` unchanged.
- [ ] R18 (waiting on the maintainer): top-level repo `LICENSE` for the scripts, docs and Valor
      patches (the review suggests BSD-3-Clause).
- Not doing: R19 and R20 were rejected in triage.

## F. Open from the key-script recheck (fix before M4 signing)
Each is in `docs/reviews/M3-keyscripts-recheck.md`. None blocks 05a/05b/05c.
- [x] K8 (C3, done 2026-11-01): 06 can sign an APK built from a different tree. Require
      `ninja -C "$OUT_DIR" -n chrome_public_apk` to report no work (or the APK to be
      newer than every file in `TREE-SHA256SUMS` and `args.gn`), print the APK's
      mtime, and optionally check the package name with `aapt2 dump badging`.
- [x] K9 (C2, done 2026-11-01): 06 doesn't check the key was backed up. Refuse unless
      `backup-locations.txt` records a 05b backup and a passed `--restore-test`
      (05b/05c now write both), and compare against a committed public fingerprint
      (`docs/release-cert.sha256`, A.4).
- [x] K10 (covered by C2: 06 checks the cert against the committed fingerprint): 05b accepts an existing `CERT` without proving it belongs to the
      keystore. Export again to a temp file and `cmp`, or compare with the SHA-256
      from `keytool -list -v`.
- [x] K11 (gn part, done 2026-11-03): 06 reads the effective values with
      `gn args "$OUT_DIR" --list --short` (and `--overrides-only` for the keystore args).
- [ ] K11 (rest): also grep `$PROJECT_DIR/.env`, `~/.npmrc` and `$OUT_DIR/build.ninja` for
      `brave_android_key` / `keystore_password` (refuse with "treat as exposed").
- [x] K14 (C10, done 2026-11-01: `scripts/tests/06-sign-selftest.sh`): self-test gaps left: 06 cases with a fake `args.gn` and canned
      `apksigner verify` output (one matching signer, one not, two signers), the
      refusal to overwrite `$SIGNED`, and K10's mismatched cert. (Done in the
      recheck round: reason text asserted for every refusal, stub gpg covering
      05c's write and restore paths and a damaged archive, the vault/repo
      refusals, the partial-copy state, and tmpfs now refused.)
- [x] K19 (C12, done 2026-11-01): `04 --verify` prints `TOUCHED` but doesn't assert it equals the file list
      in `TREE-SHA256SUMS`. Assert the two sorted lists are equal.
- [x] K16 (rest, done 2026-11-03): 06 parses every `certificate SHA-256 digest:` line
      (`Signer #N`, `V2 Signer:`, `V3 Signer:`, `V3.1 Signer:`); self-test uses real
      build-tools 37 output (`scripts/tests/fixtures/`). A key rotation (two signers)
      is still refused; revisit when one is planned.

