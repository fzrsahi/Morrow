# Morrow mascot & brand mark

The idle mascot renders at **20 pt** in the collapsed pill, so it is drawn as vector `Canvas` paths and stays crisp at every scale. Preview renders were reviewed in GitHub Issue `#485` and are intentionally not stored in this repository.

## Chosen: Tomo (`#485`)

**Tomo** (Concept #6, *Pocket Notch Buddy*) is Morrow's unified brand mark and dual-mode mascot, selected by the team on `#485`. It adapts automatically to the `islandUITheme` AppStorage key across both the collapsed notch and the macOS menu bar (`StatusItemController.menuBarIcon(theme:)`):

| Theme | Drawing | Finish |
|---|---|---|
| Modern | `MorrowIdleMascotView.drawModern` | Porcelain silver-blue → indigo pocket shell, side nubs, warm dawn top LED, glossy Dynamic Island screen, glowing cyan `^ ‿ ^` face. |
| Pixel | `MorrowIdleMascotView.drawPixel` | Stepped 16-bit handheld bevels, indigo side blocks, gold LED pixel, pitch-black CRT screen, crisp pixel `^ ‿ ^` face. |

Both finishes keep the slow blink and bob on `MascotTimeline` without drawing any dark preview backdrop, and `IdleMascotSource.resolved` still decides when the mascot appears.

## Historical & rejected options

- **Lumen** (`#44`, PR `#416`) — previous dawn signal companion, superseded by **Tomo** in `#485`.
- **Pip**, dawn songbird — rejected during `#44`.
- **Nori**, notch cat — rejected during `#44`.
- **Sprout**, morning leaf — not chosen during `#44`.
- **Ollo**, little owl — not chosen during `#44`.
- **Lumen Pro, Moro, Kibo, Fenne, Axo, Tako, Kuma** — evaluated alongside Tomo in `#485`.

This file is the text record of that decision, not a set of image assets.
