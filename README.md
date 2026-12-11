<p align="center"><img src="logo.png" width="180" alt="A gold slot machine with glowing code symbols"></p>

# Slotbound Mod API

[![Test and release](https://github.com/arcanite24/Slotbound-Mod-API/actions/workflows/release.yml/badge.svg)](https://github.com/arcanite24/Slotbound-Mod-API/actions/workflows/release.yml) · [Downloads](https://github.com/arcanite24/Slotbound-Mod-API/releases/latest) · [Write an add-on](API.md)

An unofficial Lua mod loader and in-game panel for **Slotbound 1.0.4 · Steam build 27012123**. The launcher verifies your installation and builds a separate local copy. Both downloads bundle Python and dependencies.

## Quick start

1. Open Steam, install Slotbound and close the game.
2. Download [Windows x64](https://github.com/arcanite24/Slotbound-Mod-API/releases/latest/download/Slotbound-Mod-API-Windows.zip) or [macOS Apple Silicon](https://github.com/arcanite24/Slotbound-Mod-API/releases/latest/download/Slotbound-Mod-API-macOS.zip). Extract the whole ZIP to a permanent location.
3. Double-click **SlotboundMods.exe** on Windows or **SlotboundMods** on Mac. The launchers are unsigned by a developer certificate. Windows SmartScreen or macOS Gatekeeper may ask for approval.
4. Press **F7** or **Fn+F7**. Hover to select, scroll to move through rows, click a value to cycle it or use + and −. Click a cheat twice to confirm. Click Close to resume.

Keyboard controls include Tab and Shift+Tab for pages, arrows for selection and adjustment, Enter to apply and Escape to cancel or close. On a gamepad, hold Back and press Start, then use the shoulders, D-pad, A and B.

For **Steam Play**, open a terminal in the extracted folder and run `.\\SlotboundMods.exe --steam-options` in PowerShell or `./SlotboundMods --steam-options` on Mac. Paste the printed line into **Library → Slotbound → Properties → General → Launch Options**. Clear the field for the regular profile. Regenerate it if you move the launcher. Use `--steam-app` with a Windows game folder or a Mac app path for a custom library. `--mute` enables silent development launches.

## F7 controls

| Page | Controls |
| --- | --- |
| Speed | Use native battle timing or ×1–20 during active waves. Automatic reel animations support ×1–10. Manual stops retain real-time input. Brisk, Fast, Rush and Turbo change both values together. |
| Comfort | Pause simulation in the panel, reduce camera and reel shake, and place a compact or detailed display in any corner. Choose its size and optional FPS counter. |
| Cheats | Confirm twice during play to add 100 coins, 10 essence, 5 spin credits, 3 rerolls or 3 hearts. Heal living allies once or after each battle update. Refill supplies one free spin at zero credits. |
| Add-ons | Toggle individual Lua files for the next launch. Each add-on with controls gets a page. Use the page arrows to see more tabs. Errors appear on a separate page. |

The detailed display tracks observed spins, credits, rerolls, affordable spins at the current price, living units and wave time. Timers count game update seconds in this session, excluding time frozen by the panel. Auto-heal cannot revive units lost between updates. Continuous cheats reset on leaving the run. **Grants and their consequences can autosave.**

## Profiles and recovery

Mac paths below are relative to `~/Library/Application Support/`. Windows stores profiles under `%APPDATA%` and the launcher cache, backups and logs under `%LOCALAPPDATA%\\Slotbound Mod API`. The app uses `slotbound_mods` for local progress and disables leaderboard submissions and Steam achievements. The regular profile lives in `slotbound_full`. To bring progress over, quit both games, back up `slotbound_mods`, then copy `save_fallback.dat` and its `.bak` companion from the regular profile into the modded one. Copy `campaign_reports` and `endless_reports` for report history.

Before launch the loader archives changed `save*.dat` files in `Slotbound Mod API/save-backups/automatic`. It retains the latest ten snapshots. To roll back, quit the game, make a copy of your current profile and extract the desired ZIP into `slotbound_mods` replacing the matching files. Settings and reports are stored separately.

Add trusted `.lua` files to `slotbound_mods/mods`. They run with the game's process permissions. Hold Shift during startup to skip add-ons, or create `slotbound_mods/mod-settings/safe-mode` and remove it when ready. For troubleshooting, see `Slotbound Mod API/runtime.log`.

## Development

From source, install Python 3.10+ and cryptography, then run `python build.py --build-only`. Run `luajit tests/runtime.lua` and `python3 -m unittest discover -s tests` from the project root. These headless checks use simulated game state. The full game requires a graphics context. GitHub Actions runs the checks on pushes and pull requests and packages the loader on version tags. The ZIP contains the modding tools, example, documentation and logo. Game assets are supplied by the player's local installation.

Windows package support derives from [TokioKaze’s OddsMod](https://github.com/TokioKaze/-Slotbound-OddsMod-). The Mac adapter derives from [eternallyhhh’s macOS trainer](https://github.com/eternallyhhh/slotbound-macos-trainer-wiki) under its [MIT license](PACKER-LICENSE.txt). Slotbound belongs to its respective creators.
