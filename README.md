<p align="center">
  <img src="branding/vcos_wordmark.jpg" alt="vcOS Logo" width="100%" />
</p>

# vcOS - Watch Dogs Ped &amp; Vehicle Hacking for GTA VI

Inspired by the iconic phone hacking and citizen profiling systems of the **Watch Dogs** games, **vcOS** turns **GTA VI**'s native **WAiNK** mode into a live street-level profiler and hacking toolkit.

Hold **DPAD Up** to bring up your scanner and every nearby pedestrian and vehicle lights up with Watch Dogs-style diamonds, animated signal lines, live profile cards, and instant one-button hacks — all paired with custom sound effects and clean in-world UI.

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
- **Optional FruitBowl Integration:** Adjust target filters (**All Targets**, **Peds Only**, **Vehicles Only**), scan radius, and HUD **UI Scale** (**Small 80% / Default 100% / Large 120% / X-Large 145%**) live from [FruitBowl v1.2.5+](https://github.com/lethaltoast/FruitBowl).

---

## Requirements

- **Vodka**, **PengVIn** (Windows/Proton), **VIctory - Bogdy**, or **larp-more-better (LMB / CNF)** (GTA VI `1.0.2.1`)
- **VISE v0.9.8+** (`vise-luau.asi` + `scripts/lib/vise_helpers.luau`) — [Download VISE](https://github.com/letilav0/VISE/releases)

## What's New in v1.0.3 (VISE v1.0.1)
- **Natural RC Drive:** Uses GTA VI's native vehicle steering/throttle with real top speeds, speed-damped high-speed steering, coasting/reverse turning, and zero coast-braking.
- **Vehicle Surfing & Crash Ejection:** Automatic on-top vehicle surfing that preserves your facing angle and ragdolls/launches you forward on real crashes (`6.5 m/s` impact drop).
- **ZeroDay Contracts Integration:** Red **`CONTRACT TARGET`** banner above mission targets, **Blue/Red** AOE ground ring & signal tether that stays visible when looking away, isolated hack progress bars, and custom mission pass/fail SFX.
- **Cross-Mod Support:** Pairs with [**FruitBowl**](https://github.com/lethaltoast/FruitBowl) (ZeroDay Contracts & vcOS settings) and [**Minimap Blips**](https://github.com/lethaltoast/MinimapBlips) (tactical minimap blips).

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

## Installation (PortWatch &amp; Manual)

1. Download **`vcOS-v1.0.2.zip`** from [Releases](https://github.com/lethaltoast/vcOS/releases).
2. Extract into `<VodkaDir>\mods\vcOS\` and run:

```powershell
.\install-vcos.ps1
```

The installer checks for **VISE v0.9.5+**, preserves existing VISE files, and keeps all data and SFX neatly organized inside `mods\vcOS\`. Run `.\uninstall-vcos.ps1` anytime to remove it cleanly.

## Controls

| Context | Gamepad | Keyboard | Action |
| :--- | :--- | :--- | :--- |
| Global | Hold `DPAD Up` | — | Activate vcOS in WAiNK mode |
| Global | `B` | `Backspace` | Exit vcOS / WAiNK mode |
| Ped | `A` | `Enter` | Shock Phone (6s stun + scream) |
| Ped | `X` | `E` | Skim Cash / Crypto Drain |
| Ped | `Y` | `Q` | Panic / Flee |
| Vehicle | `A` | `Enter` | RC Drive (`RT`/`LT` throttle, `LX` steer, `X`/`E` eject, `B` disconnect) |
| Vehicle | `X` | `E` | Force-Eject All |
| Vehicle | `Y` | `Q` | Random Spin Out |
| Debug | — | `F8` / `F9` | Toggle debug bar / manual test mode |
