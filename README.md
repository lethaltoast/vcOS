<p align="center">
  <img src="branding/vcos_vertical.jpg" alt="vcOS Logo" width="320" />
</p>

# vcOS — Watch Dogs Profiler & Hacking OS for GTA VI

**vcOS v1.0.0** brings a Watch Dogs-style Profiler & Hacking OS into **GTA VI (1.0.2.1)** via **VISE v0.9.5+**, paired with a frame-generation-safe external Win32 overlay (`vcos-overlay.asi`) so **DLSS-G / XeSS-FG / Streamline** stay 100% enabled.

---

## Features

- **WAiNK Mode Activation:** Hold **DPAD Up** (`0.35s`) to enter vcOS Profiler mode (`B` / `Backspace` or entering a vehicle exits). Overlay automatically hides when paused, map/settings open, minimized, or unfocused.
- **Live NPC Profiler Cards:** Scans all nearby human NPCs (excluding animals and mannequins) with curated names, occupations, outrageous recent updates, and a crisp **4× supersampled emotion icon** in the update row (`Bahnschrift` font, Watch Dogs signal line with animated transparency holes).
- **Covert Ped Hacks:**
  - `A` / `Enter` — **Shock Phone:** 6s non-lethal knockout + shocked scream + smooth clamber-up recovery.
  - `X` / `E` — **Skim Cash / Skim Crypto:** Instant cash skim, or a `6s` proximity **Crypto Drain** (`$600–$2,499`) with a jittery `6.5m` Watch Dogs AOE perimeter ring.
  - `Y` / `Q` — **Panic / Flee:** Triggers instant frightened scream and panic sprint away from nearby NPCs (armed NPCs may react wildly).
- **Vehicle Hacks & RC Driving:**
  - `A` / `Enter` — **RC Drive:** Full remote driving (`RT`/`W` gas, `LT`/`S` brake/reverse, `LX`/`A`/`D` steer) with native wheel steering, speed-coupled physics, gravity preserved on player, and a compact top-center **Remote control active** banner (`B` disconnects RC while staying in WAiNK).
  - `X` / `E` — **Eject All:** Opens all 4 doors, force-flings occupants out, ragdolls, and launches them clear.
  - `Y` / `Q` — **Spin Out:** Random left/right acceleration into a handbrake drift fishtail.
- **Custom SFX:** Plays Watch Dogs-style audio cues on WAiNK open, target lock, Shock Phone, Panic/Flee, Eject, and Skim.
- **Active-Only Mode Indicator:** Displays a crisp 4× supersampled phone-hacker emblem on the right edge only while vcOS is active.

---

## Requirements

- **Vodka** (GTA VI 1.0.2.1)
- **VISE v0.9.5+** (`vise-luau.asi`)

## Installation

Extract the release zip into your Vodka `mods\vcOS\` folder and run:

```powershell
.\install-vcos.ps1
```

Or run `.\uninstall-vcos.ps1` to remove cleanly.
