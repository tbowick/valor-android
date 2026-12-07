# Valor Android

On de-Googled phones such as those running GrapheneOS, Brave still depends on Google Play Services for passkeys and YubiKeys. Valor routes WebAuthn/FIDO2 through Android's system Credential Manager, so YubiKeys and third-party passkey providers such as Authnkey can work without Google interference.

Valor is for people who want Brave's browser on GrapheneOS or another de-Googled phone. It supports data sovereignty by giving people more choice in how they protect their information. It is working, still in testing, and being refined.

The maintainer, tbowick, is a non-coder who built Valor by directing Grok Bot. Grok Bot manages a team of other AI agents, including CLI coding agents for code and review.

Unofficial fork. Not affiliated with, endorsed by, or supported by Brave Software.

Maintainer: [tbowick](https://github.com/tbowick).

## Constraints
- Keep Brave's UI, Shields, profiles and overall experience. No other features.
- One frozen stable Brave Android base tag (recorded in docs/). No upstream tracking; rebases are deliberate.
- Minimal patch only, in `patches/`.
- Output: sideloadable arm64 APK. Builds must be reproducible from `scripts/`.

## Layout
- `patches/` — the Credential Manager routing patch(es) and the Shields filter-list patch against the frozen tag.
- `scripts/` — bootstrap and build scripts.
- `docs/` — build notes and reference material.

## With Google Play Services present
Valor targets Google-free profiles but keeps working for Play users. With Play present it
routes WebAuthn like Vanadium: through Android Credential Manager, where Google Password
Manager is one provider among others (Authnkey with a YubiKey, for example). You choose the
provider, and Valor encourages non-Google ones. Two differences from stock Brave, both from
Vanadium patches: on Android 14+ with "Autofill using another service" on, security-key-style
create requests go to Credential Manager instead of Play FIDO2 (0253); on Android 15+ the old
Play version checks are skipped (0246), which matters only when Play is old or disabled. With that
setting off and a current Play, routing matches stock Brave.
Details and code references: `patches/README.md`.

## Shields
Without Brave's services key, Brave's adblock components (the default filter lists and the
scriptlet library) never download, so stock Valor's Shields block almost nothing. Patch
`valor-shields-0001` subscribes Shields once to the 30 sources of Brave's default lists
(details: `patches/README.md`). The lists download directly from their publishers; Valor
ships none of their content.

What works: network blocking and cosmetic (element-hiding) filtering, per-site Shields
toggles, and lists you add yourself. Scriptlet-based fixes do not work; a large share of
uBlock Origin's rules and all of `brave-sugarcoat.txt` need them.

What still won't work compared with official Brave:
- scriptlet (`+js`) and `$redirect` rules, so YouTube and other anti-adblock sites still show ads
- trusted uBO scriptlets (`trusted-*`), even with scriptlets back
- regional lists (add them yourself if you want them)
- the default engine's first-party protections (subscribed lists use the additional engine)
- debounce (bounce-tracker skipping)
- URL tracking-parameter cleaning
- the HTTPS-upgrade exception list
- webcompat exceptions and request-OTR
- all component updates (Brave's updater refuses Valor)
- Brave News, Rewards and Leo services

Without the patch (option 0, no code), add the lists by hand:
1. Valor menu (⋮) → Settings → Brave Shields & privacy → Content filtering, or type
   `chrome://adblock` in the address bar.
2. Tap "Add custom filter lists", paste one URL from the URL list in
   `patches/valor-shields-0001-seed-default-filter-list-subscriptions.patch` (the new file
   `valor_default_subscriptions.h` inside it), then tap Add. Repeat for each URL.
3. Back in Content filtering, check each list shows an "updated" time. Each list's
   `! Expires:` header sets how often it refreshes (hours to days); 7 days if it sets none,
   at most 14 days. A failed fetch is retried hourly.
4. Test at https://d3ward.github.io/toolz/adblock.html.
The menu labels follow upstream Brave strings; they are confirmed on the device in M5.

Filter-list licenses (lists are referenced by URL, not shipped):
- uBlock Origin uAssets: GPL-3.0, https://github.com/uBlockOrigin/uAssets/blob/master/LICENSE
- EasyList / EasyPrivacy: GPLv3+ or CC BY-SA 3.0, https://easylist.to/pages/licence.html
- Fanboy cookie-monster and mobile-notifications lists: CC BY 3.0 (list headers), https://secure.fanboy.co.nz/
- malware-filter URLhaus: CC0 / MIT, https://gitlab.com/malware-filter/urlhaus-filter
- Brave adblock-lists: MPL-2.0, https://github.com/brave/adblock-lists

The project documentation holds the public build notes.
