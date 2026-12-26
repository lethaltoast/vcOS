# vcOS 1.1.0 • Street network, preview 3

This Windows test build targets GTA VI 1.0.2.1 with [VISE 0.9.10](https://github.com/letilav0/VISE/releases/tag/v0.9.10), including Luau, the standard scripts library with `world_nav.luau`, in-game HUD and event bus. The overlay is an x64 Windows plugin. The street features use existing VISE hooks and require no runner patches. FruitBowl Play is optional.

## Install

If the previous preview is installed, close the game and use the original package’s `uninstall-vcos.ps1` first. The new installer checks the backup’s file list and stops if the package differs.

Close the game. Back up an existing vcOS install and your save before testing. Extract the folder and run the installer from PowerShell. Substitute the folder containing the runner's plugins and scripts.

```powershell
.\install-vcos.ps1 -TargetDirs 'D:\Games\Runner'
```

Use `-WhatIf` to preview the operation. The installer copies the Luau entry, network, operations and Switchboard modules, Windows overlay, profile data and bundled effects. It records originals in `mods\vcOS-runtime-backup`. Restart the runner. Keep this package for rollback. With the game closed, run `.\uninstall-vcos.ps1 -VodkaDir 'D:\Games\Runner'`. The uninstaller restores replaced files and removes newly installed files. If you changed a managed file, save your edits elsewhere first. Settings and progression stay in VISE storage. The backup copies remain available in the backup folder.

## Field guide

On foot, hold D-pad Up for WAiNK or hold Ctrl + Up to open the scanner directly. With FruitBowl Play, choose All or Devices in the vcOS menu to find nearby cameras and terminals. F10 switches the scanner to standby and ends active actions. B or Backspace closes an active screen. Press it again to stow the scanner.

| Target | Controller | Keyboard | Result |
| --- | --- | --- | --- |
| ATM | A | Enter | Start the six-second trace. Match three signals from left to right with A / X / Y or Enter / E / Q. |
| ATM | X | E | Start a 32-second Switchboard puzzle for twice the base payout. |
| Switchboard | D-pad, A, X | Arrows, Enter, E | Move the cursor, rotate clockwise or rotate anticlockwise. Connect the cyan input on the left to the amber exit. |
| CCTV | A | Enter | Link to the selected camera. Right stick or arrows pan. |
| Live feed | X or Y | E or Q | Cycle zoom or switch feeds with Relay. |
| Pedestrian | Hold LT | Hold Tab | Acquire a Focus readout in the street or a live feed. |
| Pedestrian in a live feed | RB | K | Tag them, exit the camera and start Shadow. |
| Shadow, scanner open | Click left stick | T | Cancel the job. |
| Vehicle | D-pad Right | R | Set off the selected vehicle's alarm with Decoy. |
| Scanner | RB | K | Open Skills. Use Up / Down and A or Enter to buy an upgrade or toggle portraits. |

### Collect the cash

A mistake or timeout locks a quick trace for 20 seconds. A Switchboard timeout locks both modes at that ATM for 45 seconds. Cancelling or losing the target ends the attempt without paying. The Switchboard lights up only the connected path. Unused tiles may face any direction.

A win requests sparks and three physical bundles. A matched prop can move for 0.75 seconds before pickup. The scanner stops claiming new props after two seconds. The base total is $750–$1,800 for a quick trace or $1,500–$3,600 for Switchboard. Walk within 1.85 m of each marked drop within 35 seconds. You can stow the scanner. Another payout at the same spot takes two minutes. An outstanding set of drops blocks another ATM until you collect them or let them expire.

The [VISE cash notes](https://github.com/letilav0/VISE/blob/v0.9.10/docs/re-deep/blips-and-cash-1.0.2.1.md) identify the three cash-pile models. A spawn request returns acceptance without an object handle. If streaming fails, you can still collect at the markers. A very late or unconfirmed prop can remain in the world. If a prop disappears or its identity changes, the pickup returns to its original marker. vcOS leaves uncertain objects alone. The script checks the wallet before and after credit and caps rewards at a $1,000,000 wallet balance. An unavailable inventory allows a retry. An unexpected balance after a write retires that bundle without claiming XP or repeating the write.

### Check the last payout

After a win, open **FruitBowl Play → vcOS → Street status → ATM receipt** with both preview 3 builds. Refresh to compare wallet-confirmed credit with the offered amount, the number of matching physical props found at the three spawn points, uncertain writes and the remaining collection time. A wallet cap can reduce the credit. An unconfirmed write may have succeeded. The mod retires that pickup and never repeats it. Props matched is a count of observed models at the spawn points. Check their actual appearance in the game.

The receipt stays in memory until the next win, a player change or a scanner reset. It contains no absolute balance. Play only requests the information. The status event cannot award money, XP or items.

### Profile and follow

**CCTV** places a temporary scripted camera at a scanned prop, initially facing the player. It profiles locally streamed pedestrians. It cannot access surveillance recordings. It yields to another active camera and closes on range loss, stow, player switch, invalid camera or after 60 seconds. Standard pedestrian hacks stay disabled inside a feed. Relay reuses the active camera. It skips stale locations and leaves the current feed open if no other camera is available.

**Focus** reveals live health, speed, activity, mobile use and the estimated cash or crypto amount after a 0.8-second hold. It refreshes up to four times a second. Health and activity come from the game. Biographical details and reward estimates come from the mod. Wallet limits or an interrupted drain can reduce the actual payment. Changing the target or feed starts a fresh readout.

**Shadow** gives you 60 seconds. On foot, keep a tagged pedestrian 4–16 m away with clear line of sight for eight seconds, then move at least 25 m away. Follow the yellow map blip and distance marker. Breaking contact for more than 0.35 seconds resets accumulated progress and loses the clean bonus. After a three-second head start, staying inside 3 m for two seconds before the escape phase gets you spotted. Vehicles, large jumps, losing the target, death or moving beyond 65 m end the job. An ordinary success pays $525 and an uninterrupted one pays $650. After success, wait 25 seconds for another job and two minutes before repeating the same target.

**Decoy** triggers an idle car alarm for six seconds. It has an 18-second cooldown. The script checks the original handle and model before stopping the alarm. Nearby NPC reactions depend on the game.

### Skills and portraits

The first successful bundle collection gives 65 XP for the quick trace or 100 for Switchboard. A live camera or successful crypto drain gives 35 XP, a wallet skim gives 15, and a paid Shadow job gives 85. Repeating an XP source on the same target has a two-minute cooldown in the session. Earn one point per 100 XP up to six. Each upgrade costs one. Buy the first upgrade in a branch to unlock the second.

| Branch | First upgrade | Second upgrade |
| --- | --- | --- |
| ATM | Buffer adds three seconds to either challenge. | Overflow increases the total by 25%. |
| Camera | Optics adds 4× zoom. | Relay hops between nearby feeds, keeping zoom and the original 60-second limit. |
| Shadow | Cover tolerates a 1.5-second gap in tracking. | Inside Man shortens tracking to six seconds and pays 25% more. |

XP, skills, Shadow wins and the portrait preference persist in VISE script storage. The original four purchases carry over. The free portrait toggle starts off. It enables a small live crop centred on the projected head, taken only from the foreground game client. No image is saved or sent. Scenery or UI can obscure a face. Exclusive fullscreen and some presentation paths can produce a blank crop.

## Verification

Tests use VISE 0.9.10's offline host with simulated native replies and the Rust overlay on Windows. Live acceptance still needs a 1.0.2.1 session. Check controller focus, cash placement, spark visibility, collection, marker cleanup, actual wallet persistence, camera restoration, AI behaviour and the optional crop. Setup leaves saves alone.
