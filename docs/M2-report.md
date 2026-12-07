# M2 report: WebAuthn routing on a Google-free phone, Vanadium comparison, minimal patch design

**Revision 2, 2026-10-31 (PDT).** This revision works in the findings from Claude CLI's adversarial review, round 2 (`docs/reviews/M2-claude-review.md`; verdict: approve with changes). Revision 1 was commit 47746f5.

Read and design only:
- Nothing was applied to or changed in `~/<brave-build-dir>/brave-browser/src`.
- Nothing was built or tested on a device.
- The proposed Valor patches were applied only to a scratch copy of the affected files on the bot's box, as a `git apply --check` / `git apply` dry run.

`W` = `components/webauthn/android/java/src/org/chromium/components/webauthn`. V = Verified: I read the code at the cited file:line. I = Inferred. Unlabelled Chromium claims are V.

## Review resolution (round 2)
| id | resolution | where |
|---|---|---|
| F1 | Accepted. The claim "Nothing in Brave UI" was wrong. The patches change password and autofill surfaces; the effect is described exactly. No fix is designed: this is an open decision for the maintainer. | §3, §8 |
| F2 | Accepted, and resolved against Authnkey's source. Authnkey always offers a "Security Key" entry without enumerating credentials, then sends the allowList to the key, so (a) and (b) are servable (V). The real blockers are F3 and F7. | §5 |
| F3 | Accepted, and confirmed as a **blocker** (V). Authnkey only trusts the web origin from browsers in its bundled privileged-apps allowlist (package plus certificate). Valor isn't in it, so Authnkey signs over its own clientData with an `android:apk-key-hash:` origin. Chromium then substitutes its own clientDataJSON, so the signature won't verify at the site (I). | §5, §8 |
| F4 | Fixed. Logging is `adb shell setprop log.tag.ChromiumWebauthn DEBUG` before launch; the logcat tag is `cr_ChromiumWebauthn`. | §7 |
| F5 | Designed now as **valor-0002** (the `publicKey == null` check restored after 0246). | §6 |
| F6 | Designed now in **valor-0001** (conditional create fails with NotAllowedError without Play Services, with no GMS call). | §6 |
| F7 | Accepted, and confirmed (V): Authnkey 1.2.6 has no `appid` support and no U2F/CTAP1 path. A key registered with U2F (appid) can't be used through Authnkey (I). | §5, §8 |
| F8 | Fixed: every M5 test has a pass/fail value, and the review's missing cases are added. | §7 |
| F9 | Fixed: offset table and exact line counts (Vanadium +58/−6; total with Valor +85/−7). | §0, §6 |
| F10 | Fixed: 3PP mode is reached either through the stored-package match or through the toggle. | §1 |
| F11 | Fixed: the Valor guards are no-ops when Play Services are *usable* (`mPlayServicesAvailable`), not merely installed. | §6 |
| F12–F14 | Noted. A real `git apply --check` of the whole series ran on PopOS in revision 1 (rc=0). Re-run at M3 start. | §0 |
| Process | Not mine to change (Passkey Conductor's handoff rule). Nothing under `docs/reviews/` or `docs/handoffs/` was touched. | — |

## 0. Base and reference
- Tree: brave-core v1.98.63 `cc92146ef17860a4511f7de658b078128dbaad53`; Chromium src `fb096c0011f9d50f0a264a9376420cdea9c421e3` (156.0.8078.80).
- Vanadium: tag `156.0.8078.79.0` (tag object `787bf25dcec312443980c0d1e04c3717009c42a9`), commit `0202b7badff99434822ba5e32e0d738792868455`. Source: https://github.com/GrapheneOS/Vanadium. Stored unmodified in `docs/reference/vanadium/`, with the sha256 sums in the README there.
- `git -C ~/<brave-build-dir>/brave-browser/src apply --check` (check only, revision 1): 0223 rc=0, 0246 rc=0, 0253 rc=0, and the three together rc=0.
- Valor patches (§6): applied to a box copy on top of 0223+0246+0253 with `git apply --check` and then `git apply`. Both applied with no fuzz.
- **Line numbers are stock-tree** unless marked "(final)". Offsets in the final tree (all five patches):

| File | stock lines | offset in final tree |
|---|---|---|
| `W/Fido2CredentialRequest.java` | 326–360 / 361–432 / 435–795 / ≥797 | −4 / +7 / +9 / +12 (stock 322–325 deleted, 433–434 and 796 replaced) |
| `W/AuthenticatorImpl.java` | 208–309 / 310–321 / 322–355 / 356–359 / ≥360 | +5 / +10 / +22 / +28 / +34 |
| `W/cred_man/CredManSupportProvider.java` | ≥69 | +6 |

With the Vanadium series alone, Fido2CredentialRequest shifts −4 for 326–432 and −2 from 435 on. This corrects revision 1's "−2 after 325".

## 1. Decision points
1. **Mode:**
   - `chrome/browser/webauthn/android/java/src/org/chromium/chrome/browser/webauthn/ChromeAuthenticatorFactory.java:23-34` gives CHROME_3PP_ENABLED only if `getAndroidAutofillFrameworkAvailability` returns AVAILABLE. Otherwise the mode is CHROME. Brave doesn't override the factory.
   - Brave's override `brave/browser/autofill/android/java/src/org/chromium/chrome/browser/autofill/BraveAutofillClientProviderUtils.java:26-36` only remaps the Google-autofill status. That can't happen without GMS.
   - `BraveClassVisitor.java:70-84` rewrites `visitMethodInsn` only.
2. **Upstream AVAILABLE** (`chrome/browser/autofill/android/java/src/org/chromium/chrome/browser/autofill/AutofillClientProviderUtils.java:85-126`) needs all of these:
   - the third-party-password-manager policy pref;
   - a supported AutofillManager;
   - an Android autofill service set (null gives UNKNOWN);
   - then **either** the stored package matching the current service (`:119-120`) **or** the AUTOFILL_USING_PLATFORM_AUTOFILL pref on (`:123-125`).
   
   The default is CHROME. (F10: the toggle isn't strictly required.)
3. **GMS gate:** `W/AuthenticatorImpl.java:208-217` (create) and `:310-321` (get) return NOT_IMPLEMENTED when `GmsCoreUtils.isWebauthnSupported()` is false (`W/GmsCoreUtils.java:38-40`; the version is −1 when GMS is absent, `:30-35`). Blink maps that to **NotSupportedError "Not implemented"** (`third_party/blink/renderer/modules/credentialmanagement/authentication_credentials_container.cc:1326-1328`).
4. **CredMan support:** `W/cred_man/CredManSupportProvider.java:57-102`. Cached per process at `:58`. Absent GMS gives DISABLED at `:69`. The recommender is at `:84-86`; FULL_UNLESS_INAPPLICABLE if the recommender says so or the mode is 3PP, else PARALLEL (`:96-99`).
5. **Barrier mode:** `W/Fido2CredentialRequest.java:233-254`. DISABLED gives ONLY_FIDO_2_API (0), FULL gives ONLY_CRED_MAN (1), PARALLEL gives BOTH (2) (`W/Barrier.java:38-46`). `mPlayServicesAvailable` is set at `:171-181` (`ExternalAuthUtils.canUseGooglePlayServices`).
6. **With the patches:**
   - 0246 skips the gates in step 3, and `hasOldGmsVersion` in step 4, on SDK ≥ 35.
   - 0223's `CredManUiRecommenderImpl.recommendsCustomUi()` returns `!arePlayServicesAvailable()`.
   - Result: FULL_UNLESS_INAPPLICABLE, so ONLY_CRED_MAN in both modes.
   - The same cached value drives native `WebAuthnCredManDelegate::CredManMode()`. That is where the F1 side effects come from (§3).
7. Without GMS, the dev flag `WebAuthnAndroidCredManForDev` is not a zero-code test: the gates in step 3 reject the request first. The flag has no chrome://flags entry (review F13).

## 2. Route table (GrapheneOS, no GMS; mode CHROME unless noted; final = Vanadium + valor-0001/0002)
| Case | Stock → end | Final → end |
|---|---|---|
| (a) create, rk discouraged/absent | `AuthenticatorImpl:208-216` → **NotSupportedError** | `Fido2CredentialRequest:360` not conditional → `:433` (0253 removed rkDiscouraged; ONLY_CRED_MAN) → `CredManHelper.startMakeRequest` (`cred_man/CredManHelper.java:112-245`) → **CredMan → Authnkey** |
| (a) get, allowCredentials, modal | `AuthenticatorImpl:310-320` → **NotSupportedError** | `:766` → `:781` false (no Play Services) → `:795` else → valor-0001 skips the GMS fallback (final `:805-808`) → `:809` `startGetRequest`, allowCredentials kept in the request (`CredManHelper:807-835`), `preferImmediatelyAvailable=false` (`CredManHelper:773-786`) → **CredMan → Authnkey**. CredMan TYPE_NO_CREDENTIAL → `CredManHelper:524-536` → **NotAllowedError** (both modes) |
| (b) create, discoverable on YubiKey | NotSupportedError | as (a) create → **CredMan** |
| (b) get, empty allowCredentials | NotSupportedError | as (a) get → **CredMan** |
| (c) Authnkey-mediated passkey | NotSupportedError | the same Chromium route as (b). The provider is picked in CredMan |
| Conditional get | `AuthenticatorImpl:501-503` false; get blocked at `:310` | `isConditionalMediationAvailable` true (`Fido2CredentialRequest:943-948`). get: `:767-780` prefetch → `CredManHelper:395-409` bridge → on selection `startGetRequest` → **CredMan** |
| Immediate get | NotSupportedError | allowCredentials gives NotAllowedError (`:589-598`); otherwise `:767-780` → `CredManHelper:338-393` → CredMan; nothing found gives **NotAllowedError** (`CredManHelper:351-365`) |
| Conditional create | NotSupportedError | valor-0001 (final `:357-367`) → **NotAllowedError, no GMS call** (was GMS identitycredentials) |
| Malformed get (publicKey==null, not password-only immediate) | NotSupportedError (`:310-321` third term) | valor-0002 (final `:332-343`) → **NotSupportedError** (0246 alone would let it reach the password-only handler) |
| SPC payment create/get | NotSupportedError | `:451` / `:826` → **NotReadableError** (out of scope) |

Whether a CredMan → Authnkey route actually *succeeds* depends on §5 (F3, F7). The routing itself is proven from source.

## 3. Password-manager and autofill side effects of the Vanadium patches (F1)
**Revision 1 wrongly said the patches leave Brave's UI alone.** They don't touch Brave UI code, but they change which UI appears.

**Mechanism (V):**
- `components/webauthn/android/webauthn_cred_man_delegate.cc:110-126` reads the same cached `CredManSupportProvider.getCredManSupport()`.
- Stock on GrapheneOS: DISABLED → `kNotEnabled` (`:118-119`).
- Patched: FULL_UNLESS_INAPPLICABLE → **`kAllCredMan`** (`:120-121`). This is in **both** CHROME and CHROME_3PP_ENABLED, because the support value doesn't depend on the mode.

**Second ingredient (V):** the "has passkeys" state is set from the CredMan prefetch:
- `CredManHelper:395-409` calls `onCredManConditionalRequestPending(hasPublicKeyCredentials || hasAuthenticationResults)`, which sets `has_passkeys_` (`webauthn_cred_man_delegate.cc:35-45`).
- Authnkey returns a "Security Key" `PublicKeyCredentialEntry` for **every** get request, whether or not the user has a credential for the site (Authnkey `AuthnkeyCredentialService.kt:136-175`, V).
- So whenever Authnkey is enabled and a page starts a conditional get, the state becomes `kHasPasskeys`. That CredMan's prepareGetCredential counts the entry as a result is I.

Effects, triggered only on pages that run a conditional get (`mediation:"conditional"`) and have a login field with `autocomplete="… webauthn"`:

| # | Surface | CHROME mode (Brave's password manager fills) | 3PP mode (an Android autofill service fills) |
|---|---|---|---|
| 1 | Login bottom sheet on focus | `chrome/browser/password_manager/chrome_password_manager_client.cc:698-704` → `chrome/browser/password_manager/android/cred_man_controller.cc:43-74`. With `kAllCredMan` (`:44-45`), a webauthn field and `kHasPasskeys` (`:49-50`), the **Android CredMan sheet replaces Brave's Touch-to-Fill sheet** (`:66-74`, returns true, so Touch-to-Fill is skipped; kNotReady may delay and then show, `:51-61`). The request asks for passwords (`RequestPasswords(true)`, `:72-73`), but the password option is restricted to the GMS password-manager component (`W/cred_man/GpmCredManRequestDecorator.java:148`), which isn't installed. **The sheet shows no passwords at all, so Brave-saved passwords for the site aren't offered in it.** The user sees the system sheet with "Security Key" (Authnkey). After dismissing it, the keyboard appears; Brave passwords should still be reachable from the keyboard accessory (I). | `components/android_autofill/browser/android_autofill_provider.cc:770-803` decides and `:805-819` shows the CredMan sheet (passkeys only, `RequestPasswords(false)`, `ShowCredManSheet` `:805-819`) on webauthn fields once per page, when the prefetch result isn't `kNoPasskeys`. This code doesn't check `CredManMode()`. It starts firing because conditional gets now reach CredMan (stock never got past `AuthenticatorImpl:310`). The autofill service's own suggestions come after the sheet is dismissed (I). If the Brave password-manager path also runs in 3PP mode (I), row 1 applies with the Browser decorator: no allowed-provider restriction, so **third-party CredMan providers' passwords** can appear, but not Brave's. |
| 2 | Keyboard accessory | A **"Select passkey"** footer (`IDS_PASSWORD_MANAGER_ACCESSORY_SELECT_PASSKEY`, `chrome/browser/keyboard_accessory/android/password_accessory_controller_impl.cc:557-570`) and the CredMan re-entry action (`:496-510`; handler `:388-391` reopens CredMan with passwords requested). Note: `:565-566` tests the enum as a bool, and `kNoPasskeys`=1 (`webauthn_cred_man_delegate.h:29-34`), so the footer also shows when a conditional request found nothing (an upstream quirk). | Same code, if the Brave accessory is active (I). |
| 3 | Fill data sent to the renderer | `components/password_manager/core/browser/password_form_manager.cc:1025-1034`: "WebAuthn credentials available" now comes from the CredMan delegate (`kAllCredMan`, `:1028-1029`) instead of the WebAuthn-credentials delegate. Sent to the renderer at `:1273`, it affects whether passkey/Touch-to-Fill triggers are offered on webauthn fields (I). | n/a (I) |
| 4 | Immediate password-only get (`{password:true, mediation:"immediate"}`) | Stock: NotSupportedError (gate). Patched: `Fido2CredentialRequest:524-539` → CredMan with a GMS-only password option → no candidates → **NotAllowedError**. Brave's Touch-to-Fill path (`:541-546`) isn't used. | Patched: CredMan with unrestricted passwords → passwords from third-party CredMan providers; never Brave's. |
| 5 | Touch-to-Fill "no passkeys" sheet | Unchanged: `touch_to_fill_password_manager_webauthn_delegate.cc:156-160` only applies to `kNonGpmPasskeys`. | Unchanged |

Pages without `autocomplete="webauthn"`, or without a conditional get, are unaffected: `cred_man_controller.cc:43-46` returns false and Touch-to-Fill shows as before. **No fix is designed** (scope decision, §8). Deferred item (iii), the Browser decorator when there's no GMS, would only change row 1's password restriction, not the sheet replacement.

## 4. GMS paths that remain (final tree, no GMS)
| Path | Reachable? | User sees |
|---|---|---|
| CHROME no-credentials fallback `Fido2CredentialRequest:796-805` | **No**, closed by valor-0001 | NotAllowedError from CredMan's NO_CREDENTIAL |
| Conditional create → GMS identitycredentials `:360-367` | **No**, closed by valor-0001 | NotAllowedError, no GMS call |
| `report()` signals → `IdentityCredentialsHelper.handleReportRequest` (`:155-172`) | Yes | Silent no-op; SUCCESS (`Fido2CredentialRequest:1025-1027`). It catches exceptions, so no crash |
| SPC payment create/get (`:433-434`, `:766`, `:451`, `:826`) | Yes | NotReadableError. Out of scope |
| `getMatchingCredentialIds` (`W/GetMatchingCredentialIdsDelegate.java:57-61`, `:82-99`) | Returns null, no GMS call | SPC finds no matching credentials |
| `checkForMatchingCredentials*` (`:1195-1291`; asserts `:1202`, `:1241`) | No: callers `:794` (behind `:781`) and `:900` (behind `:826`) | — Release builds strip Java asserts anyway (`build/config/android/config.gni:366`) |
| Hybrid `dispatchHybridGetAssertionRequest` `:1371-1403`, GMS enumeration `:850-895`, isUVPAA GMS `:951-984` | No | — |
| caBLE linking `CableAuthenticatorModuleProvider.java:76-88` | Returns null link info | Not a WebAuthn client path |
| CHROME-mode GMS hints in CredMan requests (`GpmCredManRequestDecorator.java:63-67`, `:86-91`, `:148`) | Yes (bundle keys, not calls) | Probably ignored; `:148` causes §3 row 1. Checked in M5 (T13) |
| `getClientCapabilities` reports hybridTransport and conditionalCreate true (`AuthenticatorImpl:396`, `:442`) | Yes | Misleading values. conditionalCreate now fails cleanly. Not changed (laziness; §8 lists it) |

## 5. Can CredMan plus a provider serve a USB/NFC key without GMS? (F2, F3, F7)
Sources:
- Authnkey (`pl.lebihan.authnkey`): **https://github.com/mimi89999/Authnkey**, commit `e8bc2193017313eb7322e8d58943926d9490e278` ("Release 1.2.6", 2026-08-24). Cited as `AK:` = `app/src/main/java/pl/lebihan/authnkey/`.
- AOSP: `frameworks/base` main (`core/res/AndroidManifest.xml`; `services/credentials/java/com/android/server/credentials/CredentialManagerService.java`).
- androidx: `credentials/credentials/src/main/java/androidx/credentials/provider/CallingAppInfo.kt` (androidx-main).

| # | Question | Answer | Label |
|---|---|---|---|
| 1 | Can a sideloaded browser pass an origin to CredMan? | Yes. `CREDENTIAL_MANAGER_SET_ORIGIN` and `CREDENTIAL_MANAGER_SET_ALLOWED_PROVIDERS` are `protectionLevel="normal"` (AOSP `core/res/AndroidManifest.xml:5100-5112`), so any app that declares them gets them. Chromium declares them (`chrome/android/java/AndroidManifest.xml:131-133`). The service only checks the permission when an origin or allowed-providers is set (`CredentialManagerService.java:604-606`, `:727-729`, `:1080-1097`). There is no platform allowlist. | V |
| 2 | Who decides whether the browser's origin is trusted? | The **provider**. androidx `CallingAppInfo.getOrigin(privilegedAllowlist)` returns the origin only if the caller's package and signing certificate match the allowlist. Otherwise it **throws IllegalStateException** (`CallingAppInfo.kt:252-277`). | V |
| 3 | Does Authnkey use an allowlist? | Yes: the bundled `app/src/main/res/raw/privileged_apps.json` (76 apps, including `com.brave.browser`, `app.vanadium.browser`, `org.calyxos.chromium`; last updated 2026-07-10). `computeOrigin()` (`AK:CredentialProviderActivity.kt:1598-1629`, log `CredProviderActivity: Failed to get privileged origin` at `:1615`) catches the exception and falls back to `android:apk-key-hash:<sha256(cert)>`. | V |
| 4 | Would it reject Valor (new package, self-signed)? | It doesn't refuse. It **silently substitutes**: the clientData hash Chromium provides is used only if the origin starts with `https://` (`AK:CredentialProviderActivity.kt:950-962` create, `:1191-1203` get). Otherwise Authnkey builds its own clientDataJSON with origin `android:apk-key-hash:…` and the key signs that hash. | V |
| 5 | What does the site get from Valor then? | Chromium overwrites the response's clientDataJSON with its own (`CredManHelper:215-217` create, `:665-667` get). The assertion signature therefore covers a different clientDataHash than the clientDataJSON the site receives. **Sign-in fails at the site** (server-side signature check: a site error, not a DOM exception). Registration with `attestation:"none"` may look successful because no signature is checked; packed or other attestation fails at the site. | Chromium and Authnkey V; site outcome I |
| 6 | Non-discoverable allowCredentials (case a) | Servable. `onBeginGetCredentialRequest` always returns one "Security Key" entry without touching the key (`AK:AuthnkeyCredentialService.kt:136-175`). The activity parses `allowCredentials` (`AK:CredentialProviderActivity.kt:1098-1117`) and sends it as the CTAP2 allowList (`:1228-1235`). With UV discouraged and an allow list, it waits for the key without asking for a PIN (`:317-326`). | V |
| 7 | Key not yet connected when the sheet opens (F2) | Fine for Authnkey: the entry doesn't depend on the key (row 6). The key is tapped (NFC) or plugged in (USB) inside Authnkey's activity. Without GMS, Chromium sets preferImmediatelyAvailable=false (`CredManHelper:773-786`). Installing sandboxed Play makes it true and changes routing. | V (I for CredMan display) |
| 8 | appid (U2F-registered keys, F7) | **Not supported.** No `appid` handling anywhere in Authnkey (grep `appid`: no hits). Get-assertion uses the request's `rpId` (`AK:CredentialProviderActivity.kt:1228-1235`). Chromium does forward `appid` in the request JSON (`components/webauthn/json/value_conversions.cc:508-509`); Authnkey ignores it. The transport is CTAP2-only (NFCCTAP_MSG APDU `AK:NfcTransport.kt:164-170`; no U2F/CTAP1 commands). `clientExtensionResults` only carries `prf` (`:1327-1333`), so Chromium reports `appid:false` (`CredManHelper:668-671`, `components/webauthn/json/value_conversions.cc:878-882`). A credential registered through U2F/appid is bound to SHA-256(appid), so the key returns no credential. | Authnkey V; key behaviour I |
| 9 | Errors | Authnkey shows CTAP errors (for example "credential excluded" or "no credentials") inside its own sheet. **Cancel** returns `CreateCredentialUnknownException` / `GetCredentialUnknownException("User cancelled")` (`AK:CredentialProviderActivity.kt:1578-1595`). Chromium maps unknown errors to UNKNOWN_ERROR → **NotReadableError** (`CredManHelper:171-186` create, `:538-552` get; Blink `:1465-1467`. A *framework* TYPE_USER_CANCELED would give NotAllowedError instead (`CredManHelper:144-147`, `:495-506`)). Authnkey never sends INVALID_STATE, so excludeCredentials never produces InvalidStateError through Authnkey. How the framework treats RESULT_CANCELED is I. | V (framework I) |

**Conclusions:**
- Routing (§2) reaches CredMan.
- Authnkey can serve (a) and (b) without enumeration.
- Two things block M5 from passing as planned:
  - **F3 (blocker):** Valor must be in Authnkey's privileged allowlist (package plus Valor's release certificate fingerprint), or Authnkey-mediated sign-ins can't verify at any site.
  - **F7:** a desktop key registered through legacy U2F/appid won't work through Authnkey 1.2.6. One registered through WebAuthn with rpId (webauthn.io, "Discoverable: Discouraged") should.
- hw-fido2-provider wasn't researched in this round.

## 6. Final minimal patch set (design only; not written to the tree)
Apply in this order:

| # | Patch | Files | Lines |
|---|---|---|---|
| 1 | Vanadium `0223`, unmodified | `chrome/browser/webauthn/android/BUILD.gn` (+1); new `chrome/browser/webauthn/android/java/src/org/chromium/chrome/browser/webauthn/CredManUiRecommenderImpl.java` (+25) | +26 |
| 2 | Vanadium `0246`, unmodified | `W/AuthenticatorImpl.java` (+22); `W/cred_man/CredManSupportProvider.java` (+6) | +28 |
| 3 | Vanadium `0253`, unmodified | `W/Fido2CredentialRequest.java` | +4 −6 |
| 4 | **valor-0001** `webauthn-no-gms-calls-without-play-services` | `W/Fido2CredentialRequest.java` (2 hunks) | +15 −1 |
| 5 | **valor-0002** `webauthn-restore-publickey-check` | `W/AuthenticatorImpl.java` (1 hunk) | +12 |

Totals: Vanadium +58/−6; Valor +27/−1; together **+85/−7** in 5 files. There's one split:
- valor-0001 holds the two "don't call GMS when it's unusable" guards (one file, one rationale).
- valor-0002 repairs a side effect of 0246 in a different file, so it can be dropped if Vanadium fixes 0246 upstream.

Both Valor patches were checked on a box copy: `git apply --check` and then `git apply` on top of 0223+0246+0253, no fuzz. They weren't compiled (no build in M2).

Packaging: keep them as a numbered series under `patches/webauthn/` in the Valor repo. Re-run `apply --check` at M3 and on each rebase (M6).

### valor-0001 (intended diff, against the tree with 0223+0246+0253)
```diff
--- a/components/webauthn/android/java/src/org/chromium/components/webauthn/Fido2CredentialRequest.java
+++ b/components/webauthn/android/java/src/org/chromium/components/webauthn/Fido2CredentialRequest.java
@@ -354,6 +354,17 @@ public class Fido2CredentialRequest implements WebauthnBrowserBridge.Provider {
         }
 
         if (options.isConditional) {
+            // Valor: conditional create is only implemented by Play Services'
+            // identity credentials API. Without Play Services, fail cleanly
+            // instead of calling into GMS.
+            if (!mPlayServicesAvailable) {
+                logError(TAG, "Conditional create needs Play Services, which are unavailable.");
+                returnErrorAndResetCallback(
+                        AuthenticatorStatus.NOT_ALLOWED_ERROR,
+                        /* response= */ null,
+                        /* credentialRequestResult= */ null);
+                return;
+            }
             assert !GpmBrowserOptionsHelper.isIncognito(
                             mAuthenticationContextProvider.getRenderFrameHost())
                     || !WebauthnFeatureMap.getInstance()
@@ -791,7 +802,10 @@ public class Fido2CredentialRequest implements WebauthnBrowserBridge.Provider {
                 }
                 checkForMatchingCredentials(options, origin, clientDataHash);
             } else {
-                if (is(mAuthenticationContextProvider.getWebContents(), WebauthnMode.CHROME)) {
+                // Valor: without usable Play Services there is no GMS fallback to
+                // dispatch to; use CredMan's NO_CREDENTIAL result (NotAllowedError).
+                if (mPlayServicesAvailable
+                        && is(mAuthenticationContextProvider.getWebContents(), WebauthnMode.CHROME)) {
                     // WebauthnMode.CHROME_3PP_ENABLED will keep using CredMan's no credentials UI.
                     mCredManHelper.setNoCredentialsFallback(
                             () ->
```
- **Hunk 1 (F6):**
  - Without Play Services, conditional create returns NOT_ALLOWED_ERROR → NotAllowedError (Blink `:1312-1314`). That's the same status the GMS failure path produced (`IdentityCredentialsHelper.java:76`, `:100`, `:134`), so sites see no new error type, and no Task is left pending. The `logError` line is always logged, even in release (`WebauthnLogger.java:49-51`).
  - **No-op when Play Services are usable:** `mPlayServicesAvailable` is true, so the guard is skipped and upstream flow continues unchanged.
- **Hunk 2 (revision 1's guard, kept):**
  - Without Play Services, no GMS fallback is installed (as in 3PP mode, `:807`), so TYPE_NO_CREDENTIAL ends in NOT_ALLOWED_ERROR (`CredManHelper:524-536`).
  - **No-op when Play Services are usable:** the condition reduces to the original `is(…CHROME)`.
  - F11: "usable" means `ExternalAuthUtils.canUseGooglePlayServices`. With GMS installed but disabled or too old, the guard *does* act, which is an improvement over a dead fallback.

### valor-0002 (intended diff, against the tree with 0223+0246+0253)
```diff
--- a/components/webauthn/android/java/src/org/chromium/components/webauthn/AuthenticatorImpl.java
+++ b/components/webauthn/android/java/src/org/chromium/components/webauthn/AuthenticatorImpl.java
@@ -329,6 +329,18 @@ public final class AuthenticatorImpl implements Authenticator, AuthenticationCon
                             AuthenticatorStatus.NOT_IMPLEMENTED, metrics));
             return;
         }
+        // Valor: the downstream change above also skips this GMS-independent
+        // check on Android 15+. Keep it: only password-only immediate requests
+        // may omit publicKey.
+        if (options.publicKey == null && !isPasswordOnlyFlux) {
+            mRequestCallback.onComplete(
+                    WebauthnRequestResponse.forFailedGetCredential(
+                            AuthenticatorStatus.NOT_IMPLEMENTED,
+                            new RequestMetrics.Builder()
+                                    .setGetAssertionOutcome(GetAssertionOutcome.OTHER_FAILURE)
+                                    .build()));
+            return;
+        }
 
         if (mWebContents != null
                 && options.mediation != Mediation.CONDITIONAL
```
- **F5:**
  - 0246's `if (SDK ≥ 35) {skip} else if (…)` drops all three terms of the stock condition, including `options.publicKey == null && !isPasswordOnlyFlux` (`AuthenticatorImpl:310-312`), which has nothing to do with GMS.
  - A normal renderer only sends publicKey==null for immediate password-only requests (review F5, Blink `:1674-1678`). Without this guard, a compromised renderer could reach `handlePasswordOnlyImmediateRequest`, which asserts `options.password && IMMEDIATE` (`Fido2CredentialRequest:484`).
  - With the guard, the request gets the same status and metrics as stock: NOT_IMPLEMENTED with OTHER_FAILURE (stock `:313-320`).
- **No-op when GMS is present, and with stock semantics:**
  - On SDK < 35 the original block runs first and returns on the same condition, so the guard is unreachable.
  - On SDK ≥ 35 it restores exactly the upstream behaviour for this term, whether or not GMS is installed.

**Not included (laziness):**
- Reporting conditionalCreate and hybridTransport as false in `getClientCapabilities` (`AuthenticatorImpl:396`, `:442`).
- Deferred item (iii), the Browser decorator without GMS.
- Any F1 change (the maintainer’s decision).

## 7. M5 on-device test plan (F4, F8)
**Setup:**
- Pixel 10 Pro XL, GrapheneOS, Android 17, **no GMS of any kind**.
- Authnkey 1.2.6 from F-Droid, enabled under Settings → Passwords, passkeys and data services. YubiKey 5 NFC (5N), with a PIN set.
- Record:
  - whether the build is debug or release;
  - Valor's applicationId and signing-certificate SHA-256;
  - the mode: CHROME by default; 3PP = an autofill service set plus Brave's "Autofill using another service".

**Logging (F4):**
- Run `adb shell setprop log.tag.ChromiumWebauthn DEBUG`, then force-stop and relaunch Valor. The log state is read when an `AuthenticatorImpl` is created (`AuthenticatorImpl.java:108`, `WebauthnLogger.java:20-24`).
- Then `adb logcat -s cr_ChromiumWebauthn`, or `adb logcat | grep ChromiumWebauthn`. The tag is `cr_` + `ChromiumWebauthn` (`base/android/java/src/org/chromium/base/Log.java` `normalizeTag`). Messages read `[ClassName] message`.
- Debug-level lines are emitted with `Log.i` only when the property is set. `logError` lines always appear.

**Expected baseline lines (pass for every patched test):**
- `[CredManSupportProvider] Skipped GMS checks because of Android version is 15 or newer`
- `[CredManSupportProvider] Support is 1`
- `[Fido2CredentialRequest] Barrier mode is 1`

| # | Test | Pass | Fail |
|---|---|---|---|
| T0 | **Baseline: stock Brave 1.98.63 (or Valor without patches)**, webauthn.io register | NotSupportedError "Not implemented"; logcat `[AuthenticatorImpl] makeCredential`, no CredMan lines | anything else (would mean the analysis is wrong) |
| T1 | **Signing identity (F3):** Valor not in Authnkey's allowlist, webauthn.io register (attestation none) and then authenticate | Documents the blocker: register may resolve; authenticate resolves in the browser, but webauthn.io reports a verification failure. Authnkey log (`adb logcat -s AuthnkeyCredService`, plus the activity's `Failed to get privileged origin`) shows the apk-key-hash fallback | authenticate verifies (would mean F3 is wrong) |
| T2 | Same as T1 with Valor's package and certificate in Authnkey's allowlist (§8 D2) | register and authenticate both verify at webauthn.io | any verification error |
| T3 | (a) webauthn.io register, Discoverable: **Discouraged**, over USB-C, then authenticate with allowCredentials over USB-C | create: `[CredManHelper] startMakeRequest` → CredMan sheet → "Security Key" → touch → resolves. get: `[CredManHelper] startGetRequest` → sheet → Authnkey "touch key" with no PIN prompt when UV is discouraged → verified sign-in | NotSupportedError, NotReadableError, no sheet, or a PIN demanded with UV discouraged |
| T4 | T3 over **NFC** (tap when Authnkey prompts) | as T3 | as T3 |
| T5 | **Unplugged key (F2):** start T3's get with the key disconnected; connect or tap only after the sheet opens | the "Security Key" entry is listed with no key present; sign-in succeeds after connecting | no entry, or NotAllowedError before the key is presented |
| T6 | **appid (F7):** a desktop key registered on a legacy U2F site (or a U2F/appid test page), sign in with the `appid` extension, over USB-C and NFC | if the site registered through WebAuthn (rpId): verified sign-in. If registered through U2F/appid: **expected failure** (Authnkey error "no credentials"; Cancel → NotReadableError), which confirms F7 | — (record which) |
| T7 | (b) GitHub passkey on the YubiKey: sign in with empty allowCredentials, over USB-C and NFC; then a GitHub 2FA security-key prompt (allowCredentials) | Authnkey asks for the PIN, lists the account, sign-in succeeds; 2FA succeeds | any DOM error, or no PIN prompt for the discoverable flow |
| T8 | (c) Create and use a passkey through Authnkey on webauthn.io with Discoverable: Required | resolves; later sign-in with an empty allow list succeeds | — |
| T9 | **No credential:** sign-in on a site where the key has no credential, Authnkey entry selected, then Cancel | NotReadableError (Authnkey's cancel is an UnknownException, `AK:…:1578-1595`). CHROME mode: logcat shows **no** `maybeDispatchGetAssertionRequest` line (valor-0001) | a hang, a Play-services notification, or a `maybeDispatchGetAssertionRequest` line |
| T10 | **No provider** (Authnkey disabled): register | NotReadableError (`CredManHelper:171-186`). get: NotAllowedError (`:511-537`) | a hang or a GMS call |
| T11 | **excludeCredentials:** register again on webauthn.io with the same key | Authnkey shows "credential excluded"; Cancel → **NotReadableError** (Authnkey never sends INVALID_STATE, §5 row 9). InvalidStateError only if a future Authnkey maps it. Record which | registration succeeds a second time |
| T12 | **Conditional get:** webauthn.io autofill demo (`autocomplete="username webauthn"`) | `isConditionalMediationAvailable()` → true; focusing the field shows the CredMan sheet with "Security Key"; selecting it signs in | false, or no sheet |
| T13 | **CHROME vs 3PP:** run T3 and T12 in both modes; restart the app after each switch (support is cached per process, `CredManSupportProvider:58`) | the same results in both modes; the CredMan sheet still lists Authnkey despite the GMS hints in CHROME mode (`GpmCredManRequestDecorator:63-67`, `:86-91`) | Authnkey missing in CHROME mode |
| T14 | **F1, Brave passwords on a webauthn form, CHROME mode:** save a password in Brave for a site whose login field has `autocomplete="username webauthn"` and that starts a conditional get; focus the field | Record. Expected per §3: the CredMan sheet replaces Touch-to-Fill and shows no Brave password; the keyboard accessory still lists the Brave password and shows "Select passkey" | Touch-to-Fill shows as before (would mean §3 is wrong) |
| T15 | F1 on a normal login form (no webauthn autocomplete) | Brave's Touch-to-Fill with the saved password, unchanged | the CredMan sheet appears |
| T16 | F1 in 3PP mode: T14 with an autofill service (for example Bitwarden) | Record. Expected: the CredMan sheet first (passkeys only), then the service's suggestions | — |
| T17 | **Immediate password-only get** (`navigator.credentials.get({password:true, mediation:"immediate"})` on a page where Brave has a saved password) | CHROME: NotAllowedError, with no Brave password offered (§3 row 4). 3PP: third-party CredMan passwords or NotAllowedError | a crash |
| T18 | **Immediate get with publicKey** on a test page | with allowCredentials: NotAllowedError (`:589-598`). Without: CredMan, or NotAllowedError if nothing is found | NotSupportedError (means the immediate feature isn't exposed; record) |
| T19 | **Conditional create, then get:** after a password sign-in, the page calls `create({mediation:"conditional"})`, then immediately a modal get | create → NotAllowedError, logcat `[Fido2CredentialRequest] Conditional create needs Play Services, which are unavailable.`; the following get shows the CredMan sheet, with **no** OperationError "A request is already pending." (Blink `:1309-1310`) | OperationError, a hang, or a GMS call |
| T20 | **Cancel, abort, timeout:** (i) dismiss the CredMan sheet; (ii) `AbortController.abort()` while the sheet is up; (iii) RP `timeout: 10000` and do nothing | (i) NotAllowedError (`CredManHelper:495-506`); (ii) AbortError "Request has been aborted." (Blink `:1369-1370`); (iii) record. Java has no timer, so the expected result is NotAllowedError from the browser-side timeout or a sheet that stays open (I) | a crash, or the next request failing with OperationError |
| T21 | **Private tab:** T3 get in a Brave private tab; immediate get in a private tab | modal get works (no incognito check on the CredMan get path). Immediate: the source routes it to `mBarrier.setImmediateIncognito()` (`:600-602`); record the result (expected NotAllowedError, I) | — |
| T22 | **Cross-origin iframe:** a test page embedding an RP iframe with `allow="publickey-credentials-get *"`, then without it | with: sign-in verifies (clientDataJSON `crossOrigin:true`, built by Chromium `:331-350`). Without: NotAllowedError | the result is reversed |
| T23 | **Capabilities:** `isUserVerifyingPlatformAuthenticatorAvailable()` and `PublicKeyCredential.getClientCapabilities()` | Owner profile (no Play), with valor-0003 (D5): isUVPAA=true; conditionalGet=true; conditionalCreate=**false**; hybridTransport=**false**; passkeyPlatformAuthenticator=true (unchanged; R6 on hold for the maintainer, so record whether it matches isUVPAA). Updated in M3 review round 3 (R7) | conditionalCreate or hybridTransport true; isUVPAA false |
| T24 | **Malformed request guard (valor-0002):** no page-level test (needs a compromised renderer). Covered by code review | — | — |
| T25 | **Play profile: Google Password Manager passkey.** GrapheneOS profile with sandboxed Play and a Google account, a GPM passkey for webauthn.io. (i) "Autofill using another service" on (3PP): authenticate. (ii) Setting off (CHROME): authenticate | (i) logcat `Support is 1`, `Barrier mode is 1`, `[CredManHelper] startGetRequest`; the Credential Manager sheet lists the Google passkey; sign-in succeeds. (ii) `Support is 2`, `Barrier mode is 2` (CredMan and Play FIDO2 in parallel, as stock Brave); sign-in succeeds | no Google passkey offered, an error, or a mode other than the one listed |
| T26 | **Play profile: Authnkey / YubiKey selectable.** Same profile, Authnkey (Valor-allowlisted build, D2) enabled as a provider, 3PP mode: register on webauthn.io with Authnkey, then authenticate | The Credential Manager sheet offers Authnkey next to Google; choosing Authnkey and tapping the YubiKey (NFC or USB-C, PIN) registers and authenticates; logcat shows `startMakeRequest`/`startGetRequest`, no `invokeFido2*` | Authnkey not offered, only Google offered, or any `[Fido2ApiCallHelper] invokeFido2*` line |
| T27 | **Play profile: security-key create** (webauthn.io advanced: discoverable credential *discouraged*, cross-platform attachment). (i) 3PP mode. (ii) CHROME mode | (i) disclosed difference (0253): `[CredManHelper] startMakeRequest`, the Credential Manager sheet, the key registers via the chosen provider; no `invokeFido2MakeCredential`. (ii) stock routing: `[Fido2ApiCallHelper] invokeFido2MakeCredential`, Play's security-key sheet, the YubiKey registers | (i) any `invokeFido2MakeCredential`; (ii) `startMakeRequest`; or the create fails |

T25-T27 were added on 2026-11-01 for C1 (M3 close review): the profile with Play is not the
no-GMS setup above, so its baseline lines differ (`Support is 1` or `2`, see each row).

## 8. Open decisions for the maintainer
- **D1 (F1), scope:** the patches change password and autofill UI on webauthn-annotated forms (§3). Options:
  - (1) Accept, disclose, and confirm with T14–T17.
  - (2) A separately designed change so native `CredManMode()` doesn't return `kAllCredMan` without GMS (more surface; to be designed only if you choose it).
  - The triage recommends deciding after M5.
- **D2 (F3), Authnkey trust (blocks M5 success):**
  - Valor's package name and release-certificate SHA-256 must be in Authnkey's `privileged_apps.json`. The certificate is generated at M4, per the Brief (decision 2).
  - Options:
    - (a) After M4, open an upstream PR or issue at mimi89999/Authnkey adding Valor. This is public and reveals the app name; only once going public is OK.
    - (b) Self-build Authnkey with Valor added, for testing only. It's a different signer from F-Droid's, so the F-Droid build has to be uninstalled first.
    - (c) Test first with another provider. hw-fido2-provider's trust model isn't researched yet.
  - Reusing Brave's package name doesn't help: the certificate must match too (`CallingAppInfo.kt:252-277`).
- **D3 (F7), legacy U2F key:** if T6 shows a U2F/appid registration, choose between re-registering the key on the site through WebAuthn on desktop, and asking Authnkey for appid support (an upstream feature request or PR).
- **D4, M5 build type:** a debug APK gives `ENABLE_DEBUG_LOGS` and keeps asserts; release needs the setprop. The recommendation is to test release (what ships) with the setprop.
- **D5, cosmetic (optional):** report conditionalCreate and hybridTransport as false without Play Services. Not in the minimal set.

## Assumptions
- No GMS of any kind is installed, including sandboxed Google Play. If it were, routing returns to the GMS paths and preferImmediatelyAvailable becomes true.
- Android 17 (SDK ≥ 35); 0246 does nothing below 35.
- Authnkey findings are from v1.2.6 source. A newer release may differ; re-check the allowlist and appid at M5.
- What sites do with a clientDataHash mismatch (§5 row 5) is standard WebAuthn verification, but not tested.
- 0223's `@ServiceImpl` will be packaged, since Brave ships `chrome/browser/webauthn/android:java`. Confirm in the M4 APK.
- The Valor diffs weren't compiled. Symbols used (`returnErrorAndResetCallback`, `logError`, `GetAssertionOutcome`, `RequestMetrics`, `isPasswordOnlyFlux`) already exist in those methods' scope in the same files.
