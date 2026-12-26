# vcOS 1.1.0 • Street network

This Windows test build targets GTA VI 1.0.2.1 with [VISE 0.9.10](https://github.com/letilav0/VISE/releases/tag/v0.9.10), including Luau, the standard scripts library, in-game HUD and event bus. The overlay is an x64 Windows plugin. The street features use existing VISE hooks and require no runner patches. FruitBowl Play is optional.

## Install

Close the game. Back up an existing vcOS install and your save before testing. Extract the folder and run the installer from PowerShell. Substitute the folder containing the runner's plugins and scripts.

```powershell
.\install-vcos.ps1 -TargetDirs 'D:\Games\Runner'
```

Use `-WhatIf` to preview the operation. The installer copies the Luau entry, network module, Windows overlay, profile data and bundled effects. It records originals in `mods\vcOS-runtime-backup`. Restart the runner. Keep this package for rollback. With the game closed, run `.\uninstall-vcos.ps1 -VodkaDir 'D:\Games\Runner'`. The uninstaller restores replaced files and removes newly installed files. If you changed a managed file, save your edits elsewhere first. Settings and progression stay in VISE storage. The backup copies remain available in the backup folder.

## Field guide

On foot, hold D-pad Up for WAiNK or hold Ctrl + Up to open the scanner directly by keyboard. Use the All filter or select Devices in FruitBowl Play. Centre a nearby terminal or camera in view. Use F10 inside the scanner for standby. Backspace or B closes an active screen before stowing the scanner.

| Target | Controller | Keyboard | Result |
| --- | --- | --- | --- |
| ATM | A | Enter | Start a six-second trace. Match the three symbols in order with A / X / Y or Enter / E / Q. |
| CCTV | A | Enter | Link to the selected physical camera. Right stick or arrow keys pan. |
| Live feed | X | E | Cycle zoom. Y or Q switches feeds with Relay. |
| WAiNK | RB | K | Open Skills. Use Up / Down and A or Enter to spend a point or toggle live portraits. |
| Modal screen | B | Backspace | Disconnect, cancel or return to scanning. Press again to stow. |

**ATM cash.** A mistake or timeout locks that terminal for 20 seconds. A successful challenge requests three physical cash props plus an electric spark burst. Base payout is $750–$1,800. Approach the three marked drops within 35 seconds to collect. The marks also work if a prop cannot stream. VISE queues props without a returned handle. A very late or unconfirmed prop can remain after collection or reload. The script leaves uncertain objects alone. The wallet receives only confirmed credits, up to the shared $1,000,000 safety limit. Another payout at this location takes two minutes. Don't start a second ATM until you collect or leave the first drops to expire.

**CCTV.** The feed uses a temporary scripted camera at a scanned CCTV prop, facing the player initially. It only profiles local pedestrians. It does not give access to an existing surveillance recording or expand the game's streaming range. The feed yields to another active camera. It closes on range loss, stow, player switch, invalid camera or after 60 seconds. Avoid combining camera mods.

**Progression.** Get 65 XP for first collection, 35 for a live camera or a successful crypto drain, and 15 for a wallet skim. Repeat targets have a two-minute XP cooldown during the session. Each 100 XP unlocks one point up to four. Buffer adds three seconds, then Overflow adds 25% to bundles. Optics unlocks 4x zoom, then Relay enables camera hopping. Earned XP, purchases and the portrait preference persist in vcOS script storage across sessions.

**Live profiles.** Look for movement speed and wallet type. Portraits start off. Enable them under Skills to show a small live crop centred on the projected head. Only the foreground game client is read. Scenery or other game UI can obscure a face. The overlay does not store images. Exclusive fullscreen, protected surfaces and some GPU presentation paths may give a blank crop. Use windowed or borderless mode and leave the option off if necessary.

## Verification

Automated tests run against the VISE 0.9.10 offline host with simulated native replies and against the Rust overlay on Windows. In-game acceptance still requires a live 1.0.2.1 session. Check controller input, prop placement and removal, cash in the wallet, camera restoration, in-game HUD visibility and the optional crop on the target runner. No save files are bundled or modified by setup.
