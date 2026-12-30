<p align="center">
  <img src="branding/vcos_wordmark.jpg" alt="vcOS Logo" width="100%" />
</p>

# vcOS v1.1.0 — Watch Dogs Ped &amp; Vehicle Hacking for GTA VI

Inspired by the phone hacking and citizen profiling systems of **Watch Dogs**, **vcOS** turns **GTA VI**'s native **WAiNK** mode into a live street-level profiler and hacking toolkit. **Requires VISE v1.2.0+ (ABI 1.11).**

Hold **DPAD Up** to bring up your scanner — nearby peds and vehicles light up with Watch Dogs-style diamonds, animated signal lines, live profile cards, custom SFX, and instant one-button hacks.

---

## What's New in v1.1.0

- **Screen-Center Cursor Targeting &amp; Vehicle Magnetism:** Profiles whichever ped or vehicle sits closest to your WAiNK reticle — so you can cleanly lock onto drivers, bus passengers, or nearby cars.
- **Zero-Lag Native RC Drive &amp; Improved Vehicle Surf:** Instant steering and acceleration when hijacking driven or parked cars (temporarily freezes NPC driver input during RC and cleanly restores NPC driving on disconnect), plus fixed surf detach (no falling through vehicles) and free D-Pad Down minimap access.
- **Purple Scaled Vehicle Link Diamonds &amp; Pelvis Signal Tether:** Vehicle locks render in distinct purple with UI-scale support, paired with the crisp jagged telemetry line anchored to character center-of-mass.
- **Real Shock Phone &amp; Panic Physics:** **`Shock Phone`** fires authentic stun-gun reactions; **`Panic / Flee`** fires a 0-damage near-miss shot beside unarmed NPCs (or sparks armed peds).
- **Native `Pause → VISE PLUGINS → vcOS Profiler`:** Direct native Pause settings page for WAiNK HUD, Filter, Scan Radius, UI Scale, City Blackout Protocol, and Vehicle Durability Hacks.

---

## Showcase

### Live Pedestrian Profiler &amp; Signal Tether
<p align="center">
  <img src="docs/media/vcos-ped-profiler-v11.gif" width="100%" alt="vcOS Center-Reticle Pedestrian Profiler &amp; Jagged Signal Tether" />
</p>

![Pedestrian profile example](docs/media/ped-profile-briella.jpg)

![Pedestrian profile example](docs/media/ped-profile-emersyn.jpg)

![Pedestrian profile example](docs/media/ped-profile-rhiannon.jpg)

![Pedestrian profile example](docs/media/ped-profile-bianca.jpg)

### Hacking in Action

#### Shock Phone (Stun-Gun Reaction)
<p align="center">
  <img src="docs/media/vcos-shock-ped-v11.gif" width="100%" alt="vcOS Shock Phone Stun" />
</p>

#### Remote Control Driving &amp; Vehicle Surfing
<p align="center">
  <img src="docs/media/vcos-rc-surfing-v11.gif" width="100%" alt="vcOS Zero-Lag RC Driving &amp; Car Surfing" />
</p>

#### Purple Vehicle Link &amp; Spin Out
<p align="center">
  <img src="docs/media/vcos-vehicle-spinout-v11.gif" width="100%" alt="vcOS Purple Vehicle Link &amp; Spin Out" />
</p>

#### Skim Cash &amp; Crypto Drain
<p align="center">
  <img src="docs/media/skim-money.gif" width="100%" alt="Skim Cash / Crypto Drain" />
</p>

#### Panic / Flee
<p align="center">
  <img src="docs/media/panic-flee.gif" width="100%" alt="Panic / Flee" />
</p>

#### Force-Eject All
<p align="center">
  <img src="docs/media/vehicle-eject.gif" width="100%" alt="Eject All" />
</p>

#### Compact Vehicle Link Card
![Vehicle Link](docs/media/vehicle-link.jpg)

---

## Features

### Pedestrian Profiling &amp; Hacks
- **Randomised Citizen Profiles:** Thousands of names, occupations, ages, outrageous/GTA-flavoured updates, and crisp cartoon emotion icons (peds only — never on vehicles).
- **`A` / `Enter` — Shock Phone:** 6s non-lethal stun, scream audio, and clamber-up recovery (8s cooldown).
- **`X` / `E` — Skim Cash / Crypto Drain:** Instant wallet cash skim (`<=10m`) or 6s proximity **Crypto Drain** (`<=6.5m`, `$600–$2,499`) with a circular AOE ring that **pauses** when you step outside (`>12.5m` cancels). Per-ped 60s cooldown; never triggers out of range.
- **`Y` / `Q` — Panic / Flee &amp; Armed Rampage:** Fires a **0-damage near-miss bullet** beside unarmed targets so they hear the shot, scream, and sprint away — or triggers armed NPCs (`WEAPON::IS_PED_ARMED`) into opening fire on the nearest pedestrian (10s cooldown).
- **Native Pause → Settings (`vcOS Profiler`):** Live toggle for **WAiNK HUD**, **Target Line**, **Filter** (`All / Peds / Vehicles`), **Scan Radius**, **UI Scale**, **City Blackout Protocol** (zero-overhead native TimeCycle modifier), and **Vehicle Durability Hacks**.

### Vehicle Link &amp; Hacks
- **`A` / `Enter` — RC Drive:** Drive any targeted vehicle with native GTA VI physics, real top speeds, speed-damped high-speed steering, coasting/reverse turning, and zero coast-braking. Stand on top while RC'ing to **vehicle surf** (preserves facing angle; real crashes ragdoll/eject you).
- **`X` / `E` — Eject All:** Force-flings occupants out and ragdolls them (also works during RC Drive).
- **`Y` / `Q` — Spin Out:** Randomized left/right fishtail spin-out.

### ZeroDay Contracts &amp; Companion Mod Integration
- **[FruitBowl](https://github.com/lethaltoast/FruitBowl) Integration:** Manage scan filters (**All / Peds / Vehicles**), scan radius, live **UI Scale (80%–145%)**, `Recent Activity` log, and launch **ZeroDay Contracts** (**Hack Credentials**, **Eliminate a Target**, **Sabotage a Vehicle**).
- **Mission HUD:** Red **`CONTRACT TARGET`** banner above target cards, **Blue/Red** 16m AOE ring &amp; signal tether (stays visible even when looking away), isolated hack progress bars, top-right contract notices, and custom pass/fail MP3s.
- **[Minimap Blips](https://github.com/lethaltoast/MinimapBlips):** Pairs seamlessly with tactical minimap threat blips (**Armed Peds**, **Hostiles**, **Police**, **Story**).

### Controls

| Context | Gamepad | Keyboard | Action |
| :--- | :--- | :--- | :--- |
| Global | Hold `DPAD Up` | — | Activate vcOS in WAiNK mode |
| Global | `B` | `Backspace` | Disconnect RC / exit vcOS |
| Ped | `A` | `Enter` | Shock Phone (8s CD) |
| Ped | `X` | `E` | Skim Cash / Crypto Drain (or Hack Credentials on target) |
| Ped | `Y` | `Q` | Panic / Flee (10s CD) |
| Vehicle | `A` | `Enter` | RC Drive (`RT`/`W` gas, `LT`/`S` brake/rev, `LX`/`A`/`D` steer) |
| Vehicle | `X` | `E` | Force-Eject All |
| Vehicle | `Y` | `Q` | Random Spin Out |
| Debug | — | `F8` / `F9` | Debug bar / manual test mode *(off by default)* |

---

## First-Time Setup (Per Runner)

> **Requirement for all runners:** Install **VISE v1.2.0+ (ABI 1.11)** first (`vise-luau.asi`, `scripts/lib/game_ui.luau`, `scripts/lib/vise_helpers.luau`).

Download **`vcOS-v1.1.0.zip`** from [Releases](https://github.com/lethaltoast/vcOS/releases) and extract into your runner's `mods\vcOS\` folder:

- **Vodka (Americas Launcher):** `%LOCALAPPDATA%\AmericasLauncher\sources\vodka\target\release\mods\vcOS\`
- **larp-more-better (LMB):** `%LOCALAPPDATA%\larp-more-better\bin\mods\vcOS\`
- **VIctory-Bogdy:** `%LOCALAPPDATA%\VIctoryBogdy\mods\vcOS\`
- **PengVIn:** `<PengVInDir>\mods\vcOS\`

Run the multi-select installer (auto-detects all installed runners; supports `-TargetDirs <dir1>,<dir2>` for scripted/PortWatch installs):
```powershell
powershell -ExecutionPolicy Bypass -File .\mods\vcOS\install-vcos.ps1
```
To uninstall cleanly (preserves VISE &amp; other mods):
```powershell
powershell -ExecutionPolicy Bypass -File .\mods\vcOS\uninstall-vcos.ps1
```

---

## Known Issues &amp; Restrictions

- **Overlay Windowing:** `vcos-overlay.asi` is a click-through layered HUD window — it hides automatically when you pause, open the map, minimize, or alt-tab, and only activates inside WAiNK mode.
- **RC Drive on Unmanned Vehicles:** Uses GTA VI's native `TASK_VEHICLE_TEMP_ACTION` paired with light throttle/reverse assist; extreme high-speed hits can still occasionally jostle physics.
- **Vehicle Surfing:** Attaches cleanly when standing on top of a vehicle during RC Drive; GTA VI `1.0.2.1` has no exposed crouch-state getter native, so surf attach is based on contact/on-top position.
- **Hotkeys:** `F8`/`F9` are **off by default** so they never hijack Vodka's FPS counter hotkey.

---

## Credits &amp; Companion Mods

- **vcOS** by **lethaltoast** — inspired by Ubisoft's *Watch Dogs* profiler &amp; ctOS.
- **Companion Mods:**
  - [**FruitBowl**](https://github.com/lethaltoast/FruitBowl) — In-game iFruit hub, ZeroDay Contracts &amp; vcOS settings
  - [**Minimap Blips**](https://github.com/lethaltoast/MinimapBlips) — Tactical minimap threat blips
- **Powered by:** **VISE** (`vise-luau.asi`, `ViseHelpers`).
