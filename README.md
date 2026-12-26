# vcOS — Watch Dogs Ped & Vehicle Hacking for GTA VI

Real-time **WAiNK-mode** profiling, hacking, and **Vehicle Link** inspired by *Watch Dogs*, built for **GTA VI (VISE v1.0.1)**.

## Features
- **Live Ped & Vehicle Profiler:** Clean rectangular Watch Dogs-style cards, snappy 60fps tracking, cartoon emotion icons (peds only), and randomized profiles & updates.
- **Ped Actions:**
  - `[A]` **Shock Phone** — ragdolls & shocks target with scream audio (8s cooldown).
  - `[X]` **Skim Cash / Crypto** — instant cash skim or 6s Crypto Drain with circular AOE ring that pauses if you step out (per-ped 60s cooldown; never triggers out of range).
  - `[Y]` **Panic / Flee** — sends target sprinting in panic.
- **Vehicle Link:**
  - `[A]` **RC Drive** — remote-control any vehicle using natural GTA VI physics, real top speeds, speed-damped high-speed steering, coasting/reverse turning, and automatic on-top vehicle surfing with crash ragdoll ejection.
  - `[X]` **Eject All** — forcefully ejects occupants.
  - `[Y]` **Spin Out** — randomized left/right spin-out.
- **ZeroDay Contracts Integration:** Red **`CONTRACT TARGET`** banner above mission targets, **Blue/Red** AOE ring & signal tether during Credential Breach, clean `Recent Activity` log, and custom SFX. Pairs with [**FruitBowl**](https://github.com/lethaltoast/FruitBowl) (in-phone ZeroDay Contracts & vcOS settings app) and [**Minimap Blips**](https://github.com/lethaltoast/MinimapBlips) (tactical minimap blips for Hostiles, Police, Armed Peds & Story Characters).

## Quick Install
Requires **VISE v1.0.1**.

1. Download the release ZIP and extract it.
2. Run the installer:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\install-vcos.ps1
   ```
   Supported runners: **Vodka**, **larp-more-better (LMB)**, **VIctory-Bogdy**, **PengVIn**.
3. Open **WAiNK mode** in-game to activate vcOS. Optionally manage scan filter, radius, UI scale, and ZeroDay Contracts from [**FruitBowl**](https://github.com/lethaltoast/FruitBowl) → **vcOS**.
4. For tactical minimap threat blips alongside ZeroDay targets, install [**Minimap Blips**](https://github.com/lethaltoast/MinimapBlips).
5. To uninstall cleanly:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\uninstall-vcos.ps1
   ```

## Compatibility
- Tested with **VISE v1.0.1** on GTA VI `1.0.2.1`.
