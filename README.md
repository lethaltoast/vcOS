<p align="center">
  <img src="branding/vcos_vertical.jpg" alt="vcOS Logo" width="320" />
</p>

# vcOS — Watch Dogs Profiler & Hacking OS for GTA VI

**vcOS** brings a Watch Dogs-style Profiler & Hacking OS into **GTA VI (1.0.2.1)** via **VISE v0.9.5+**, paired with a frame-generation-safe external Win32 overlay (`vcos-overlay.asi`) so **DLSS-G / XeSS-FG / Streamline** stay 100% enabled.

---

## Features

- **WAiNK Mode Activation:** Hold **DPAD Up** (`0.80s`) to enter vcOS Profiler mode (`B` / `Backspace` or entering a vehicle exits).
- **Live NPC Profiler Cards:** Scans all nearby human NPCs (excluding animals and mannequins) with randomized names, occupations, recent updates, and a **1-slot live head/neck portrait crop**.
- **Covert Ped Hacks:**
  - `A` / `Enter` — **Shock Phone:** Silent non-lethal stun + reaction.
  - `X` / `E` — **Skim Cash / Skim Crypto:** Instant cash skim, or a `6s` proximity **Crypto Drain** (`$600–$2,499`) with a projected `9.5m` Watch Dogs AOE ground ring.
  - `Y` / `Q` — **Enrage:** Makes the targeted NPC pick a fight with the nearest ped.
- **Vehicle Hacks & RC Driving:**
  - `A` / `Enter` — **RC Drive:** Full remote driving (`RT`/`W` gas, `LT`/`S` brake/reverse, `LX`/`A`/`D` steer) while your camera stays on your character (`B` disconnects RC without exiting WAiNK).
  - `X` / `E` — **Eject All:** Opens all 4 doors and ejects driver & passengers.
  - `Y` / `Q` — **Spin Out:** Smooth acceleration into an out-of-control fishtail.
- **ATM Jackpots:**
  - `A` / `Enter` — **Jackpot ATM:** Sparks burst + physical cash bundles + `$500–$1,999` payout.
- **Custom SFX:** Plays Watch Dogs-style audio cues on WAiNK open, target lock, Shock Phone, Enrage, Eject, ATM Jackpot, and Skim.

---

## Requirements

- **Vodka** (GTA VI 1.0.2.1)
- **VISE v0.9.5+** (`vise-luau.asi`)

## Installation

Run `install-vcos.ps1` from PowerShell:

```powershell
.\install-vcos.ps1
```

Or copy the contents of `payload/` directly into your Vodka `target\release\` folder.
