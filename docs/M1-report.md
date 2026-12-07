# M1 report: environment, sync, file map

Date: 2026-10-31. Host: PopOS (Pop!_OS 24.04, 24 cores, [size omitted] RAM). No patch, no APK in M1.

## Base
- brave-core: tag v1.98.63, commit cc92146ef17860a4511f7de658b078128dbaad53.
- Chromium: src HEAD fb096c0011f9d50f0a264a9376420cdea9c421e3 = tag 156.0.8078.80. (`src/chrome/VERSION` reads 156.1.98.0 because Brave rewrites it to its own version.)
- Sync: `scripts/03-init.sh` (`pnpm run init -- --target_os=android --target_arch=arm64`), rc=0, 15:53:12 to 18:12:14 PDT, wall 2:19:01, max RSS [size omitted], disk +[size omitted] (build root 6.11 to [size omitted]; `du` of src [size omitted]). [size omitted] still free.
- Not done yet (needed before the M2 build): `build/install-build-deps.sh --android` (sudo).

All paths below are relative to `~/<brave-build-dir>/brave-browser/src`. W = `components/webauthn/android/java/src/org/chromium/components/webauthn`.

## Where Android WebAuthn goes to Play Services vs Credential Manager
Brave has no Java override of this path (no hits in brave/android, brave/chromium_src, brave/patches, brave/build/android/bytecode). It ships upstream Chromium's logic as is.

1. Mode: `chrome/browser/webauthn/android/java/src/org/chromium/chrome/browser/webauthn/ChromeAuthenticatorFactory.java:30-35` sets the global WebauthnMode to CHROME_3PP_ENABLED if Android autofill is AVAILABLE for the profile, else CHROME.
2. The decision: `W/cred_man/CredManSupportProvider.java:57` `getCredManSupport()`:
   - :61 dev flag `WEBAUTHN_ANDROID_CRED_MAN_FOR_DEV` with param mode=full|parallel|disabled (`maybeApplyCredManSupportFromDevFlag()` :125) wins over everything.
   - :64 Android < 14 (U) gives DISABLED.
   - :69 `hasOldGmsVersion()` (:152-156, `GmsCoreUtils.getGmsCoreVersion() < 242300000` on stable; -1 when GMS is absent) gives DISABLED. **This is the line that kills CredMan on a Google-free GrapheneOS phone.**
   - :74 no CREDENTIAL_SERVICE gives DISABLED.
   - :96-99 FULL_UNLESS_INAPPLICABLE if GPM-in-CredMan is recommended or mode is CHROME_3PP_ENABLED, else PARALLEL_WITH_FIDO_2.
   - `getCredManSupportForWebView()` :104 is the WebView path, not ours.
3. Mapping: `W/Fido2CredentialRequest.java:233` `getBarrierMode()`: DISABLED to ONLY_FIDO_2_API (Play Services), FULL_UNLESS_INAPPLICABLE to ONLY_CRED_MAN, PARALLEL_WITH_FIDO_2 to BOTH.
4. Play Services availability: `W/Fido2CredentialRequest.java:175` caches `Fido2ApiCallHelper.arePlayServicesAvailable()` (`W/Fido2ApiCallHelper.java:59`) into mPlayServicesAvailable, also passed to CredManHelper (:181).
5. Call sites:
   - create: `handleMakeCredentialRequest` :265; CredMan at :435-437 when ONLY_CRED_MAN; otherwise :451 bails if no Play Services, :461 Fido2ApiCallHelper (GMS).
   - get: :524-526 ONLY_CRED_MAN to `mCredManHelper.startGetRequest`; conditional/prefetch :766-810; BOTH :852-899; :826 bails without Play Services.
   - isUVPAA: `handleIsUserVerifyingPlatformAuthenticatorAvailableRequest` :939; returns true at :946 for ONLY_CRED_MAN, else :951 false without Play Services.
   - asserts assuming GMS: :1202, :1241 (discoverable-credential lookups, only in ONLY_CRED_MAN/BOTH with GMS).
   - `W/cred_man/CredManHelper.java:781-783` only CHROME mode with Play Services asks CredMan to skip its UI.
6. CredMan implementation already present: `W/cred_man/` (CredManHelper, CredManCreateCredentialRequestHelper, CredManGetCredentialRequestHelper, BrowserCredManRequestDecorator, CredManSupportProvider, CredManUiRecommender).

### Proposed minimal fix (for M2/M3, not applied)
- On a device without GMS, make `getCredManSupport()` return FULL_UNLESS_INAPPLICABLE instead of DISABLED at :69, so the barrier is ONLY_CRED_MAN and every create/get/isUVPAA goes to Credential Manager. Compare with Vanadium 0223/0246/0253 before writing it.
- Zero-code test first: enable the existing dev feature `WebAuthnAndroidCredManForDev (components/webauthn/features.cc:15)` with mode=full (it is checked before the GMS test at :61). If that works on the phone with Authnkey, the patch can be as small as defaulting that decision.
- Check the GMS-dependent asserts at Fido2CredentialRequest :1202/:1241 and the `mPlayServicesAvailable` branches stay unreachable in ONLY_CRED_MAN.

## Rebrand points (M4b, not applied)
- applicationId: `brave/build/commands/lib/buildArgs.ts:233` (`chrome_public_manifest_package = 'com.brave.browser'` for stable; :230 debug, :235/:237/:240 other channels). Upstream default `chrome/android/chrome_public_apk_tmpl.gni:29`. Plan: set `com.isolectual.valor` here or via args.gn.
- App name: `brave/app/theme/brave/android/res_brave_base/values/channel_constants.xml:8` (`app_name` = Brave; debug variant `res_brave_default_base/...:8`). Product strings: `brave/app/brave_strings.grd:295,298` (IDS_PRODUCT_NAME, IDS_SHORT_PRODUCT_NAME).
- Launcher icon: `brave/app/theme/brave/android/mipmap-{m,h,xh,xxh,xxxh}dpi/app_icon.png`, `res_brave_base/mipmap-*/app_icon.png`, `layered_app_icon*.png`, `res_brave_base/drawable{,-night}/themed_app_icon.xml`.
- About screen: `chrome/android/java/res/xml/about_chrome_preferences.xml` (3 prefs, :9-19) loaded by `chrome/android/java/src/org/chromium/chrome/browser/about_settings/AboutChromeSettings.java:69`; add the "Unofficial fork" notice as one preference there. Brave links About from `brave/android/java/org/chromium/chrome/browser/settings/BraveMainPreferencesBase.java:109`.

## Files proposed to modify
WebAuthn patch: `W/cred_man/CredManSupportProvider.java` (required); possibly `W/Fido2CredentialRequest.java` (only if testing shows a GMS-only branch is still hit).
Rebrand patch: `brave/build/commands/lib/buildArgs.ts`, `brave/app/theme/brave/android/res_brave_base/values/channel_constants.xml` (+ default_base for debug), `brave/app/brave_strings.grd`, the icon files above, `chrome/android/java/res/xml/about_chrome_preferences.xml` plus one string.
Nothing in Brave UI, Shields, sync or rewards.

## Assumptions
- Line numbers are from the synced tree at the tags above, read with grep/sed; nothing has been built or run on the phone yet.
- Phone runs Android 14+ (CredMan requires it, :64). Not yet confirmed.
