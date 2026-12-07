# License notices and provenance

This snapshot contains material under different licenses; no single license is asserted for the entire repository.

- Brave-derived Shields patch content modifies Brave core files: the applicable upstream license is Mozilla Public License 2.0, reproduced in `MPL-2.0.txt`. Source checked: https://github.com/brave/brave-core/blob/cc92146/LICENSE. Preserve upstream file notices when applying the patch.
- Chromium-derived WebAuthn patch content modifies Chromium files: see Chromium's BSD-3-Clause license and copyright notice in `Chromium-BSD-3-Clause.txt`. Source checked: https://github.com/chromium/chromium/blob/156.0.8078.80/LICENSE. Preserve upstream file notices when applying the patch.
- Vanadium patches 0223, 0246 and 0253 and their reference copies are subject to the terms in `patches/LICENSE` and `patches/LICENSE.GPL-2.0` (GPL-2.0-only, with the upstream exception notes also retained). Upstream checked: https://github.com/GrapheneOS/Vanadium/blob/156.0.8078.79.0/LICENSE. The upstream 0246 and 0253 patch headers identify their author and contain no separate license grant; both files match the upstream tag byte for byte. See https://github.com/GrapheneOS/Vanadium/tree/156.0.8078.79.0/patches.
- The license for the project's own scripts and documentation remains to be chosen by their rights holder. No new license is granted here for them.
