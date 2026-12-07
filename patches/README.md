# Valor Browser patch series

This directory holds the patches that Valor Browser applies on top of brave-core. Patches 1–6 are Chromium patches that make WebAuthn work through Android Credential Manager (CredMan) on a phone without Google Play Services. With them, Authnkey and a YubiKey work over USB-C and NFC on GrapheneOS. Patch 7 (`valor-shields-0001`) is a separate, droppable brave-core patch that subscribes Shields to Brave's default filter lists (see "Valor Shields patch (7)").

- Applied by `scripts/04-apply-patches.sh` in the order given in `series`.
- Integrity: `SHA256SUMS` covers every patch, `series` itself, the license files and
  `TREE-SHA256SUMS`. The script checks it, requires exactly 7 entries in `series`,
  and requires every `series` entry to be listed in `SHA256SUMS` (R9).
- Roots: `valor-shields-*` patches are written against brave-core and applied with
  `git -C src/brave apply`; the others against Chromium (`git -C src apply`). The
  brave-core patches must come last in `series` (04 refuses otherwise).
- Result: `TREE-SHA256SUMS` holds the sha256 of the 11 files the series touches
  (9 modified plus 2 new in total; paths relative to `src`, brave-core ones start
  with `brave/`), after applying it to the base below. `04-apply-patches.sh`
  checks them after applying, and `--verify` checks them before every build (R8, R11):
  ```
  60a0136d…  brave/components/brave_shields/content/browser/ad_block_service.cc
  244959f1…  brave/components/brave_shields/content/browser/ad_block_subscription_service_manager.cc
  bd77d694…  brave/components/brave_shields/content/browser/ad_block_subscription_service_manager.h
  853130d9…  brave/components/brave_shields/core/common/BUILD.gn
  9c36270e…  brave/components/brave_shields/core/common/pref_names.h
  6c9b2512…  brave/components/brave_shields/core/common/valor_default_subscriptions.h
  da48fd48…  chrome/browser/webauthn/android/BUILD.gn
  bb99a764…  chrome/browser/webauthn/android/java/src/org/chromium/chrome/browser/webauthn/CredManUiRecommenderImpl.java
  2ffb938d…  components/webauthn/android/java/src/org/chromium/components/webauthn/AuthenticatorImpl.java
  1f0de5db…  components/webauthn/android/java/src/org/chromium/components/webauthn/Fido2CredentialRequest.java
  b247cf15…  components/webauthn/android/java/src/org/chromium/components/webauthn/cred_man/CredManSupportProvider.java
  ```
  (full values in `TREE-SHA256SUMS`; computed by applying the series to the
  pristine HEAD versions of these files)
- Base: Chromium 156.0.8078.80 (`fb096c0011f9d50f0a264a9376420cdea9c421e3`) with brave-core v1.98.63 (`cc92146ef17860a4511f7de658b078128dbaad53`).
- Design and review: `docs/M2-report.md`, `docs/M3-report.md`.

## Behaviour when Google Play Services are present (C1, accepted by the maintainer 2026-11-01)
Valor targets Google-free profiles, but it must keep working for people who have Play
Services. There is no Valor patch for this case (no `valor-0004`); Vanadium 0246 and
0253 are kept unchanged, so with Play present Valor routes WebAuthn the way Vanadium does.
Android Credential Manager is the system path, and Google Password Manager is one
provider in it next to others such as Authnkey with a YubiKey. You choose the provider;
Valor encourages non-Google ones. The Valor patches are no-ops when Play is usable.

What the code does with Play present (line numbers are in the patched tree; `W/` =
`components/webauthn/android/java/src/org/chromium/components/webauthn/`, `CB/` = `chrome/browser/webauthn/android/java/src/org/chromium/chrome/browser/webauthn/`):
- Mode. 0223's `CredManUiRecommenderImpl.recommendsCustomUi()` returns false when Play is
  available (`CB/CredManUiRecommenderImpl.java:13-23`). So the mode depends on the
  browser setting "Autofill using another service" (Android autofill available ->
  `WebauthnMode.CHROME_3PP_ENABLED`, `CB/ChromeAuthenticatorFactory.java:30-34`):
  - setting off (mode CHROME): CredMan support `PARALLEL_WITH_FIDO_2`, barrier BOTH
    (`W/cred_man/CredManSupportProvider.java:97-105`, `W/Fido2CredentialRequest.java:233-251`).
    Same routing as stock Brave on Android 14+: get requests go to CredMan and Play
    FIDO2 together, create requests go to Play FIDO2 (Google Password Manager).
  - setting on (3PP mode): `FULL_UNLESS_INAPPLICABLE`, barrier ONLY_CRED_MAN. Requests go
    to Credential Manager, where you pick the provider.

Differences from stock Brave when Play is present (disclosed):
1. Android 14+ with an autofill service (3PP mode): security-key-style create requests
   (`residentKey` discouraged or absent) go to Credential Manager instead of Play FIDO2.
   0253 removes upstream's `rkDiscouraged` exception, so every non-payment create goes to
   CredMan when the barrier is ONLY_CRED_MAN (`W/Fido2CredentialRequest.java:441-444`).
   Payment (SPC) creates still go to Play.
2. Android 15+: the Play version checks are skipped. 0246 skips `hasOldGmsVersion()` in
   `W/cred_man/CredManSupportProvider.java:69-75` (logs "Skipped GMS checks because of
   Android version is 15 or newer"), and the `GmsCoreUtils.isWebauthnSupported()` /
   `isResultReceiverSupported()` gates in `W/AuthenticatorImpl.java:208-212` (create) and
   `:315-319` (get); `couldSupportConditionalMediation()` and `couldSupportUvpaa()` return
   true (`:377-394`). With a current Play version these checks pass anyway, so this changes
   routing only when Play is old, disabled or missing.
Tested in M5 in the GrapheneOS profile that has Play (`docs/M2-report.md` §7, T25-T27).

## Apply order
| # | File | Origin | Files touched | Lines |
|---|---|---|---|---|
| 1 | `0223-Enable-CredentialManager-APIs-for-all-apps-supportin.patch` | Vanadium | `chrome/browser/webauthn/android/BUILD.gn`, new `…/chrome/browser/webauthn/CredManUiRecommenderImpl.java` | +26 |
| 2 | `0246-Always-allow-platform-CredentialManager-calls-for-An.patch` | Vanadium | `components/webauthn/…/AuthenticatorImpl.java`, `…/cred_man/CredManSupportProvider.java` | +28 |
| 3 | `0253-Allow-registration-of-passkeys-regardless-of-residen.patch` | Vanadium | `components/webauthn/…/Fido2CredentialRequest.java` | +4 −6 |
| 4 | `valor-0001-webauthn-no-gms-calls-without-play-services.patch` | Valor | `…/Fido2CredentialRequest.java` | +15 −1 |
| 5 | `valor-0002-webauthn-restore-publickey-check.patch` | Valor | `…/AuthenticatorImpl.java` | +12 |
| 6 | `valor-0003-webauthn-capabilities-without-play-services.patch` | Valor | `…/AuthenticatorImpl.java` | +20 −2 |
| 7 | `valor-shields-0001-seed-default-filter-list-subscriptions.patch` | Valor (brave-core) | `brave_shields/content/browser/ad_block_service.cc`, `…/ad_block_subscription_service_manager.{cc,h}`, `brave_shields/core/common/{BUILD.gn,pref_names.h}`, new `…/valor_default_subscriptions.h` | +82 |

The Valor WebAuthn patches (4–6) depend on the Vanadium patches before them, so apply 1–6 as a whole, in order. Patch 7 is independent of 1–6.

## Vanadium patches (1–3)
- Source: https://github.com/GrapheneOS/Vanadium, directory `patches/`.
- Tag `156.0.8078.79.0` (tag object `787bf25dcec312443980c0d1e04c3717009c42a9`), commit `0202b7badff99434822ba5e32e0d738792868455`.
- Byte-identical to the files in that commit and to `docs/reference/vanadium/`. The original filenames and `From:`/`Subject:` attribution headers are kept.
- License: Vanadium distributes these patches under GPL-2.0-only (see `LICENSE`), with the
  exceptions in `LICENSE.WebView-note`, `LICENSE.Apache-2.0-note` and `LICENSE.FTL-note`.
  All five license files are copied unmodified from the same Vanadium commit (R1).
  The "Chromium Authors / BSD-style" header in the file that 0223 adds
  (`CredManUiRecommenderImpl.java`) is upstream boilerplate. It does not make that
  Vanadium-written code BSD, and Valor makes no BSD claim for any Vanadium code (R15).
- Consequence: an APK built with these patches contains GPL-2.0-only code, so it has to be
  distributed under GPLv2 terms, with the complete corresponding source for each release
  (GPLv2 §3). See `docs/M4-checklist.md` §E for the per-release source tag step.

## Valor patches (4–6)
- Written for Valor Browser. Each patch's header explains why it exists, and every changed line is commented with `Valor:`.
- Each one is a no-op when Google Play Services are usable, or (valor-0002) restores the upstream check.
- License: they modify Chromium files and are offered under the same BSD-style license as the files they change (see Chromium's `LICENSE`). The repo's own top-level license and the patch author identity are still open (R17, R18; waiting on the maintainer).

## Valor Shields patch (7)
- Why: without Brave's services key the adblock components (default filter lists,
  `resources.json`) never download from `go-updater.brave.com`, so Shields blocks
  almost nothing. Decision: the maintainer, 2026-11-03 18:21 PST (via Passkey Conductor).
- What: on first start, right after the saved subscriptions load
  (`AdBlockSubscriptionServiceManager::OnGetDownloadManager`), it adds the 30
  source URLs of Brave's default-enabled, non-regional, non-iOS catalog lists
  (Default Adblock, Default Privacy, First Party, cookie notices, mobile app
  promos) as custom subscriptions through the normal `CreateSubscription` path,
  then sets the local-state flag `valor.ad_block.default_subscriptions_seeded`.
  - A URL the user already has is left alone, settings included.
  - The flag means a list the user removes is never re-added. Adding URLs in a
    later release needs a versioned flag (an int instead of the bool).
  - The yearly uBO files stop at `filters-2026.txt`; add the new year when rebasing.
- What it doesn't touch: Shields UI, per-site settings and every other Shields
  behaviour. No list content is shipped; each device fetches the lists from their
  publishers (raw.githubusercontent.com, easylist.to, secure.fanboy.co.nz,
  malware-filter.gitlab.io) over HTTPS. Each list's `! Expires:` header sets the
  refresh interval (hours to days); 7 days if it sets none, at most 14 days;
  failed fetches retry hourly.
- Trust: the lists come from the publishers' live URLs (GitHub master branches,
  easylist.to, fanboy, malware-filter) with no integrity check, unlike Brave's
  signed components, so the publishers are the trust boundary.
- Root: written against brave-core `cc92146` (v1.98.63); paths in the patch are
  relative to `src/brave`.
- Dropping it: remove its line from `series` and `SHA256SUMS`, remove its 6
  `brave/` lines from `TREE-SHA256SUMS`, set `EXPECTED_PATCH_COUNT=6` in
  `scripts/04-apply-patches.sh`, refresh the sums for `series` and
  `TREE-SHA256SUMS`, and `git -C src/brave apply -R` it. Installs that already
  ran the patch keep the 30 subscriptions and the seeded flag (harmless); users
  remove lists in Content filtering.
- What still won't work vs official Brave, and the manual alternative: `README.md`
  ("Shields").
- License: brave-core is MPL-2.0; this patch and its new file are offered under
  MPL-2.0. The filter lists keep their own licenses (README).
