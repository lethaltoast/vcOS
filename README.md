<p align="center">
  <img src="branding/vcos_wordmark.jpg" alt="vcOS Logo" width="100%" />
</p>

# vcOS • Street network for GTA VI

The **1.1.0 third preview** brings device targeting to the WAiNK scanner on **GTA VI 1.0.2.1** with **VISE 0.9.10**. Hold **D-pad Up** on foot, or hold **Ctrl + Up** for keyboard access. Scan the street, pick a target and follow the prompts.

- **ATMs** offer a quick three-input trace or a timed Switchboard puzzle for double the cash. A successful link requests sparks and three physical drops. Walk to each marker for in-game wallet credit. FruitBowl Play can show a receipt for the latest payout.
- **CCTV** gives you a temporary live camera with pan, zoom and read-only pedestrian profiles. Unlock Relay to switch feeds while keeping your zoom and the original time limit. Tag a pedestrian to begin **Shadow**, then tail them on foot and escape for an in-game payout.
- **Focus** reads live pedestrian activity while you hold LT or Tab. **Decoy** sets off a nearby car alarm for six seconds.
- **Skills** opens with **RB** or **K**. Spend earned points across ATM, camera and Shadow branches. A separate opt-in setting enables a live head crop in the Windows overlay.

See the [gameplay and rollback guide](GAMEPLAY.md) for timing, controls and limitations. [Verification instructions](TESTING.md) cover offline tests and the remaining live game checks. The existing showcase below illustrates the earlier pedestrian and vehicle features.

---

## Showcase

### Live Pedestrian Profiler

Scan any nearby NPC on the streets of Leonida to uncover their generated name, occupation, age, emotion icon, and an outrageous recent update.

![Pedestrian profile example](docs/media/ped-profile-briella.jpg)

![Pedestrian profile example](docs/media/ped-profile-emersyn.jpg)

![Pedestrian profile example](docs/media/ped-profile-rhiannon.jpg)

![Pedestrian profile example](docs/media/ped-profile-bianca.jpg)

### Hacking in Action

#### Skim Cash &amp; Crypto Drain

![Skim Cash / Crypto Drain](docs/media/skim-money.gif)

#### Panic / Flee

![Panic / Flee](docs/media/panic-flee.gif)

#### Remote Control Driving

![RC Drive](docs/media/vehicle-remote.gif)

#### Force-Eject All

![Eject All](docs/media/vehicle-eject.gif)

#### Random Spin Out

![Spin Out](docs/media/vehicle-spin-out.gif)

#### Compact Vehicle Link Card

![Vehicle Link](docs/media/vehicle-link.jpg)

---

## What It Can Do

### Pedestrian Profiling &amp; Hacks
- **Randomised Citizen Profiles:** Pulls from thousands of first/last names, occupations, and outrageous/GTA-flavoured recent updates, complete with a crisp cartoon emotion icon inside the update bar.
- **`A` / `Enter` — Shock Phone:** Triggers a 6-second non-lethal stun, shocked reaction/scream, and smooth clamber-up recovery.
- **`X` / `E` — Skim Cash / Crypto Drain:** Instant wallet cash skim, or a 6-second proximity **Crypto Drain** (`$600–$2,499`) with a jittery Watch Dogs AOE perimeter ring around the target.
- **`Y` / `Q` — Panic / Flee:** Sends the targeted ped into an instant screaming sprint away from nearby NPCs.

### Vehicle Link &amp; Hacks
- **`A` / `Enter` — RC Drive:** Remotely drive targeted vehicles (`RT`/`W` gas, `LT`/`S` brake/reverse, `LX`/`A`/`D` steer) with realistic wheel steering and speed-coupled handling while a compact **Remote control active** banner sits cleanly at the top center. Press `X`/`E` during RC Drive to force-eject occupants, or `B`/`Backspace` to disconnect cleanly back into WAiNK mode without stowing the phone.
- **`X` / `E` — Eject All:** Pops all 4 doors open, force-flings occupants clear of the vehicle, and ragdolls them.
- **`Y` / `Q` — Spin Out:** Launches the vehicle into a randomized left or right acceleration and handbrake drift fishtail.

### Polish &amp; Quality of Life
- **Seamless WAiNK Integration:** Only activates inside WAiNK mode (`DPAD Up` hold) and hides automatically when you pause, open the map/settings, minimize, or alt-tab.
- **Custom SFX:** Watch Dogs-style audio cues for scanner open, target lock, shock, panic/flee, eject, and cash skim.
- [FruitBowl Play](https://github.com/lethaltoast/FruitBowl) is optional. Its in-game phone screen changes the filter between All, Peds, Cars and Devices. The existing control channel also accepts a 6–30 m radius and 70–145% UI scale.

---

## Requirements

- A Windows x64 runner for GTA VI 1.0.2.1 with [VISE 0.9.10](https://github.com/letilav0/VISE/releases/tag/v0.9.10), Luau, HUD and events.
- The installer recognizes Vodka, PengVIn, VIctory-Bogdy and larp-more-better. Runner detection does not establish graphics compatibility. Test on a backed-up save.

## What's New in v1.0.2
- **Multi-Runner Support & Multi-Select Installer:** `install-vcos.ps1` now auto-detects **Vodka**, **PengVIn** (Windows/Proton), **VIctory - Bogdy**, and **larp-more-better (LMB / CNF)** — pick one, multiple (`1,2,3`), **All (`A`)**, or add a custom runner folder (`C`).
- **Resolution-Aware & Live UI Scale:** Automatically scales the HUD proportionally to your game window resolution (1080p / 1440p / 4K) combined with your live **Small / Default / Large / X-Large** preset from FruitBowl.
- **Radial Cooldown Indicators:** Actions on cooldown now show a clockwise radial greyout sweep on the button glyph, greyed-out text, and a live countdown timer (e.g. `Skim Crypto (8s)`).
- **RC Drive Polish:** Added **`X` / `E` Force-Eject All** while remote-controlling a vehicle (shown right beside `[B] Disconnect` on the RC banner), plus rock-solid Player + Frontend `B`-suppression so disconnecting RC Drive never accidentally stows the phone.
- **CLI Flag Support:** Supports `-TargetDirs <dir1>,<dir2>` for scripted/PortWatch installs.

## What's New in v1.0.1
- **10s Cooldowns:** Added 10-second cooldowns on **Skim Cash / Crypto Drain** and **Panic / Flee**.
- **Skimming Percentage Label:** Displays `Skimming cash <N>%` right beneath the Crypto Drain progress bar.
- **No Hotkey Hijacking:** `F8`/`F9` debug/manual hotkeys are now **off by default** so they never conflict with Vodka's FPS counter hotkey.
- **Live FruitBowl Sync:** Filter (`All Targets`, `Peds Only`, `Vehicles Only`) and scan radius changes now sync immediately from FruitBowl via `vise.events`.

## Install the preview

Close the game. From this checkout or an extracted preview package, use PowerShell and substitute your runner folder.

~~~powershell
.\install-vcos.ps1 -TargetDirs 'D:\Games\Runner'
~~~

Use `-WhatIf` to preview writes. With no parameters, the installer offers a runner picker. Keep this package to restore your previous files with `uninstall-vcos.ps1`. See [GAMEPLAY.md](GAMEPLAY.md) for rollback details. Published releases have their own version-specific instructions.

## Controls

| Context | Gamepad | Keyboard | Action |
| :--- | :--- | :--- | :--- |
| Global | Hold `DPAD Up` | Hold `Ctrl + Up` | Open the scanner on foot |
| Scanner | `RB` | `K` | Skills and portrait setting |
| ATM | `A` | `Enter` | Start the trace, then match the three displayed signals |
| ATM | `X` | `E` | Start Switchboard for double the base reward |
| Ped on foot or in a feed | Hold `LT` | Hold `Tab` | Focus on activity, phone use, health and estimated take |
| Live pedestrian profile in CCTV | `RB` | `K` | Start a Shadow tail |
| Shadow, scanner open | `LS` | `T` | Cancel the job |
| Vehicle | D-pad Right | `R` | Trigger Decoy |
| CCTV | `A` | `Enter` | Connect to a nearby camera |
| Live camera | Right stick, `X`, `Y` | Arrows, `E`, `Q` | Pan, zoom or change feeds with Relay |
| Trace, camera or skills | `B` | `Backspace` | Cancel or disconnect |
| Global | `B` | `Backspace` | Exit vcOS / WAiNK mode |
| Ped | `A` | `Enter` | Shock Phone (6s stun + scream) |
| Ped | `X` | `E` | Skim Cash / Crypto Drain |
| Ped | `Y` | `Q` | Panic / Flee |
| Vehicle | `A` | `Enter` | RC Drive (`RT`/`LT` throttle, `LX` steer, `X`/`E` eject, `B` disconnect) |
| Vehicle | `X` | `E` | Force-Eject All |
| Vehicle | `Y` | `Q` | Random Spin Out |
| Debug | — | `F8` / `F9` | Debug and manual mode are disabled by default |
