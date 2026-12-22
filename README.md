<p align="center">
  <img src="branding/vcos_wordmark.jpg" alt="vcOS Wordmark" width="460" />
</p>

<h3 align="center">Watch Dogs Profiler &amp; Hacking OS for GTA VI (Vodka / VISE v0.9.5+)</h3>

<p align="center">
  <img src="branding/vcos_icon_v2.jpg" alt="vcOS Icon" width="96" />
</p>

**vcOS v1.0.0** brings a Watch Dogs-style Profiler &amp; Hacking OS directly into **GTA VI (1.0.2.1)**'s native **WAiNK** scanner mode — built with a **frame-generation-safe external Win32 overlay** (`vcos-overlay.asi`) so **DLSS-G / XeSS-FG / Streamline** stay 100% enabled with zero DX12 swapchain hooks.

---

## Showcase

| Live NPC Profiler Card | Pedestrian Profiles |
| :---: | :---: |
| ![Briella Pineiro Profiler](docs/media/ped-profile-briella.jpg) | ![Emersyn Seward Profiler](docs/media/ped-profile-emersyn.jpg) |
| ![Rhiannon Moyer Profiler](docs/media/ped-profile-rhiannon.jpg) | ![Bianca Zarate Profiler](docs/media/ped-profile-bianca.jpg) |

### Vehicle Link &amp; Live Hacks

| Compact Vehicle Link Card | Remote Control Driving |
| :---: | :---: |
| ![Vehicle Link](docs/media/vehicle-link.jpg) | ![RC Drive](docs/media/demo-rc-drive.jpg) |

| Force-Eject All | Random Spin Out |
| :---: | :---: |
| ![Eject All](docs/media/demo-eject-all.jpg) | ![Spin Out](docs/media/demo-spin-out.jpg) |

| Panic / Flee | Shock Phone |
| :---: | :---: |
| ![Panic / Flee](docs/media/demo-panic-flee.jpg) | ![Shock Phone](docs/media/demo-shock-phone.jpg) |

---

## Features

- **Native WAiNK Activation:** Hold **DPAD Up** (`0.35s`) to activate vcOS inside WAiNK scanner mode (`B` / `Backspace` or entering a vehicle exits cleanly). Automatically hides whenever paused, map/settings are open, minimized, or unfocused.
- **Live NPC Profiler Cards:** Scans all nearby human NPCs (excluding animals and mannequins) with curated name/occupation/update lists, a crisp **4× supersampled emotion icon** inside the update row (`Bahnschrift` typography), and a textured Watch Dogs signal line with animated dropout holes.
- **Pedestrian Hacks:**
  - `A` / `Enter` — **Shock Phone:** 6s non-lethal knockout + shocked scream + smooth clamber-up recovery.
  - `X` / `E` — **Skim Cash / Skim Crypto:** Instant wallet cash skim, or a `6s` proximity **Crypto Drain** (`$600–$2,499`) with a jittery `6.5m` Watch Dogs AOE perimeter ring.
  - `Y` / `Q` — **Panic / Flee:** Triggers frightened scream and instant panic sprint away from nearby NPCs.
- **Vehicle Link Hacks:**
  - `A` / `Enter` — **RC Drive:** Full remote driving (`RT`/`W` gas, `LT`/`S` brake/reverse, `LX`/`A`/`D` steer) using native steering &amp; speed-coupled wheel physics. Top-center **Remote control active** banner with `[B] Disconnect` centered underneath (keeps WAiNK active!).
  - `X` / `E` — **Eject All:** Opens all 4 doors, force-flings occupants clear of the vehicle, and ragdolls them.
  - `Y` / `Q` — **Spin Out:** Random left/right acceleration into a handbrake drift fishtail.
- **Custom SFX:** Watch Dogs-style audio cues on WAiNK open, target lock, Shock Phone, Panic/Flee, Eject, and Skim.
- **Active-Only Mode Indicator:** Crisp 4× supersampled phone-hacker emblem on the right edge shown only while vcOS is active.
- **Optional FruitBowl Integration:** Control scan filters (**All Targets**, **Peds Only**, **Vehicles Only**) and scan radius live via [FruitBowl v1.2.2+](https://github.com/lethaltoast/FruitBowl).

---

## Requirements

- **Vodka** (GTA VI `1.0.2.1`)
- **VISE v0.9.5+** (`vise-luau.asi` + `scripts/lib/vise_helpers.luau`) — [Download VISE](https://github.com/letilav0/VISE/releases)

## Installation (PortWatch &amp; Manual)

1. Download **`vcOS-v1.0.0.zip`** from [Releases](https://github.com/lethaltoast/vcOS/releases).
2. Extract into `<VodkaDir>\mods\vcOS\` and run:

```powershell
.\install-vcos.ps1
```

The installer checks for **VISE v0.9.5+**, preserves all existing VISE files, places runtime hooks (`vcos-overlay.asi`, `vcos.luau`) where VISE expects them, and keeps `data\` and `sfx\` cleanly inside `mods\vcOS\`.

To uninstall cleanly:

```powershell
.\uninstall-vcos.ps1
```

## Controls

| Context | Gamepad | Keyboard | Action |
| :--- | :--- | :--- | :--- |
| Global | Hold `DPAD Up` | — | Activate vcOS in WAiNK mode |
| Global | `B` | `Backspace` | Exit vcOS / WAiNK mode |
| Ped | `A` | `Enter` | Shock Phone (6s stun + scream) |
| Ped | `X` | `E` | Skim Cash / Crypto Drain |
| Ped | `Y` | `Q` | Panic / Flee |
| Vehicle | `A` | `Enter` | RC Drive (`RT`/`LT` throttle, `LX` steer, `B` disconnect) |
| Vehicle | `X` | `E` | Force-Eject All |
| Vehicle | `Y` | `Q` | Random Spin Out |
| Debug | — | `F8` / `F9` | Toggle debug bar / manual test mode |
