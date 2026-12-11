<p align="center"><img src="logo.png" width="180" alt="A gold slot machine with glowing code symbols"></p>

# Slotbound Mod API

[![Test and release](https://github.com/arcanite24/Slotbound-Mod-API/actions/workflows/release.yml/badge.svg)](https://github.com/arcanite24/Slotbound-Mod-API/actions/workflows/release.yml) · [Download for macOS](https://github.com/arcanite24/Slotbound-Mod-API/releases/latest) · [Write an add-on](API.md)

An unofficial Lua mod loader and in-game control panel for **Slotbound 1.0.4, Steam build 27012123, Apple Silicon macOS**. Builds a separate signed app from your installed copy. A different game build will fail the compatibility check.

## Play

1. Install Slotbound through Steam. Quit the game and keep Steam open.
2. Extract `Slotbound-Mod-API-macOS.zip` somewhere permanent. In Terminal, change into the extracted directory. Use native Python 3.10+ with `cryptography`. For a self-contained environment, run the commands below.
3. Open `Launch.command`. The first launch verifies the original files and builds the app in `~/Library/Application Support/Slotbound Mod API`.
4. Press **F7** or **Fn+F7**. Click a tab or use Tab and Shift+Tab. Use ↑/↓ to select, ←/→ to change a value, and Enter to apply. Escape cancels a confirmation or closes the menu. On a gamepad, hold Back and press Start, then use the shoulders, D-pad, A and B.

```sh
python3 -m venv .venv
.venv/bin/python3 -m pip install cryptography
chmod +x Launch.command
./Launch.command --build-only
```

For **Steam Play**, run `./Launch.command --steam-options` and paste its output into **Library → Slotbound → Properties → General → Launch Options**. Clear that field to play the original profile. If you move the launcher, regenerate the line. Use `--steam-app "/path/to/Slotbound.app"` for a direct launch from another library. `--mute` opts into silent development launches.

## F7 controls

| Page | Controls |
| --- | --- |
| Speed | Use native battle timing or ×1–20 during active waves. Automatic reel animations support ×1–10. Manual stops retain real-time input. Brisk, Fast, Rush and Turbo change both values together. |
| Comfort | Pause simulation in the panel, reduce camera and reel shake, and place a compact or detailed display in any corner. Choose its size and optional FPS counter. |
| Cheats | Confirm twice during play to add 100 coins, 10 essence, 5 spin credits, 3 rerolls or 3 hearts. Heal living allies once or after each battle update. Refill supplies one free spin at zero credits. |
| Add-ons | Toggle individual Lua files for the next launch. Each add-on with controls gets a page. Use the page arrows to see more tabs. Errors appear on a separate page. |

The detailed display tracks observed spins, credits, rerolls, affordable spins at the current price, living units and wave time. Timers count game update seconds in this session, excluding time frozen by the panel. Auto-heal cannot revive units lost between updates. Continuous cheats reset on leaving the run. **Grants and their consequences can autosave.**

## Profiles and recovery

All paths below are relative to `~/Library/Application Support/`. The app uses `slotbound_mods` for local progress and disables leaderboard submissions and Steam achievements. The regular profile lives in `slotbound_full`. To bring progress over, quit both games, back up `slotbound_mods`, then copy `save_fallback.dat` and its `.bak` companion from the regular profile into the modded one. Copy `campaign_reports` and `endless_reports` for report history.

Before launch the loader archives changed `save*.dat` files in `Slotbound Mod API/save-backups/automatic`. It retains the latest ten snapshots. To roll back, quit the game, make a copy of your current profile and extract the desired ZIP into `slotbound_mods` replacing the matching files. Settings and reports are stored separately.

Add trusted `.lua` files to `slotbound_mods/mods`. They run with the game's process permissions. Hold Shift during startup to skip add-ons, or create `slotbound_mods/mod-settings/safe-mode` and remove it when ready. For troubleshooting, see `Slotbound Mod API/runtime.log` and `Slotbound Mod API/steam-launch.log`.

## Development

Run `luajit tests/runtime.lua` and `python3 -m unittest discover -s tests` from the project root. These headless checks use simulated game state. The full game requires a graphics context. GitHub Actions runs the checks on pushes and pull requests and packages the loader on version tags. The ZIP contains the modding tools, example, documentation and logo. Game assets are supplied by the player's local installation.

The package adapter derives from [eternallyhhh’s macOS trainer](https://github.com/eternallyhhh/slotbound-macos-trainer-wiki) under its [MIT license](PACKER-LICENSE.txt). Slotbound belongs to its respective creators.
