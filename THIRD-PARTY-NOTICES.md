# Third-Party Notices

ARdeck is licensed under the GNU General Public License, version 3 or (at your option) any later version (`GPL-3.0-or-later`). See `LICENSE`.

## Madeira (willfaust/Madeira)

- URL: https://github.com/willfaust/Madeira
- License: GPL-3.0-or-later with the Madeira Converter Exception (`LICENSE-EXCEPTION.md`, included verbatim in this repository).
- Copyright: Madeira authors (see the upstream `THIRD-PARTY-NOTICES.md` and per-file headers).
- Usage in ARdeck:
  - `App/ARdeck/Services/EnvironmentProbe.swift` adapts the `SecTaskCreateFromSelf` / `SecTaskCopyValueForEntitlement` lookup and `P_TRACED` debugger check approach from Madeira's `EntitlementChecker.swift`.
  - Runtime, Steam sign-in, library, download and cloud-save integration described in `docs/INTEGRATION.md` is designed to combine with Madeira source code; when such code is merged, keep its copyright/SPDX headers and this file alongside `THIRD-PARTY-NOTICES.md` from upstream Madeira.

## Upstream inspirations and referenced data (not vendored in this repo)

- Playport (playportdev/playport) — GPL-3.0-or-later with exceptions. Compatibility label semantics and the `site/compatibility/games.json` data format are referenced by `CompatibilityCatalog`; no Playport source code is copied here.
- iDeck (kuscholar/iDeck) — GPL-3.0-or-later. Optional future Big Picture experiment concept reference.
- FEX-Emu — MIT. Wine — LGPL-2.1 (Madeira fork under GPL-3.0). DXMT — MIT. DXVK — zlib. vkd3d-proton — LGPL-2.1. Mesa/KosmicKrisp/Zink — MIT / Mesa licenses.

## Trademarks

"Steam" and "Steam Deck" are trademarks of Valve Corporation. ARdeck is an independent open-source project and is not endorsed by or affiliated with Valve. No Valve logos, icons, boot videos, or UI art assets are included in this repository.
