# Vanadium reference patches (reference only)

These are unmodified copies of three GrapheneOS Vanadium patches, kept for the M2 design review (see `docs/M2-report.md`). They are not applied by this repo and they are not part of the Valor build. Any patch series Valor uses goes through its own review and lives elsewhere.

- Source: https://github.com/GrapheneOS/Vanadium
- Tag: `156.0.8078.79.0` (tag object `787bf25dcec312443980c0d1e04c3717009c42a9`)
- Commit: `0202b7badff99434822ba5e32e0d738792868455` (2026-10-30 04:42:36 -0400)
- Path in source: `patches/`
- Fetched 2026-10-31 with `git clone --depth 1 --branch 156.0.8078.79.0 https://github.com/GrapheneOS/Vanadium.git`

| File | sha256 |
|---|---|
| 0223-Enable-CredentialManager-APIs-for-all-apps-supportin.patch | 1768cfa97e92eaaa37c61e29ed503b17a29dccd9bf5e35f27e9fe30cffdbc69c |
| 0246-Always-allow-platform-CredentialManager-calls-for-An.patch | f1a6ab406c7a3ccc6232bb5981380b1929b7df08083e56a4e5a099f11060cb2b |
| 0253-Allow-registration-of-passkeys-regardless-of-residen.patch | df92b3844c5bad5e661b1d5f4aba280bfc37a5928cffe15cbf1cac7da277719d |

`git apply --check` passes cleanly for all three against Chromium 156.0.8078.80 (`fb096c0011f9d50f0a264a9376420cdea9c421e3`) with brave-core v1.98.63, one at a time and as a series.

## License
- Vanadium's repository says its patches are available under the GNU General Public License version 2. `LICENSE` and `LICENSE.GPL-2.0` are copied here unmodified from the same commit.
- Code that a patch adds to Chromium files keeps the Chromium BSD-style header shown inside the patch.
- Patch authorship and headers are left as they are.

## Re-check (2026-10-31, M3 review R16)
- `git ls-remote https://github.com/GrapheneOS/Vanadium 'refs/tags/156.0.8078.79.0*'` gives
  `787bf25dcec312443980c0d1e04c3717009c42a9 refs/tags/156.0.8078.79.0` and
  `0202b7badff99434822ba5e32e0d738792868455 refs/tags/156.0.8078.79.0^{}`, so the tag still points at the recorded commit.
- The three patches were re-downloaded from `raw.githubusercontent.com/GrapheneOS/Vanadium/0202b7badff99434822ba5e32e0d738792868455/patches/`
  and `sha256sum` matches the table above. `LICENSE` and `LICENSE.GPL-2.0` from the same commit match too.
- Not copied here: `LICENSE.WebView-note`, `LICENSE.Apache-2.0-note` and `LICENSE.FTL-note` (same commit). They live in `patches/` with the applied series.
- 2026-11-01 (C13): those three were downloaded from the same commit `0202b7b` on
  `raw.githubusercontent.com` and match the copies in `patches/` by sha256:

| File | sha256 |
|---|---|
| LICENSE.WebView-note | d565eadf5fcf09a4ef8db34480461c74d0874cad93e7fb943ad697f8bdc11749 |
| LICENSE.Apache-2.0-note | 1be0055a8e0e133a18ebd8891a77ae01c4d96e5ed16e57d279263f2082bf452b |
| LICENSE.FTL-note | 8eb8103b82fe9db5a4440a5f69a1dbce20abb2921ea7d76c76b2b062f2aec944 |
