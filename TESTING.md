# Checking vcOS 1.1.0

## Offline gameplay

Use the Windows x64 Runner Bundle and Developer SDK from [VISE 0.9.10](https://github.com/letilav0/VISE/releases/tag/v0.9.10). Point `RunnerDir` at the extracted folder that contains `scripts`, `profiles` and `plugins`. The SDK contains the offline Luau host. From this checkout in PowerShell, substitute your paths and run both commands.

```powershell
.\tests\verify.ps1 -RunnerDir 'D:\VISE-Runner-Bundle-0.9.10-windows-x64' -TestExe 'D:\VISE-Offline-Luau-0.1.0-windows-x64\bin\vise-mod-test.exe'
.\tests\install.tests.ps1
```

With Python 3 available as `python`, add `-Validate` to `verify.ps1` to run the Runner Bundle's strict Luau validator. The temporary copy pairs only the mod's sources with their required VISE libraries. A warning or error fails the check.

The first script checks the two entry files are identical. It runs the deployed Luau entry and gameplay modules with the runner's real plugin, libraries and 1.0.2.1 profile. The offline host simulates native responses and input. These tests check selection, cooldowns, money, cleanup, persistence, camera ownership, portrait requests, hot reload and keyboard controls. Keyboard tests solve both ATM modes from scanner activation through all three collections after stowing. They check the 64-bit bundle IDs, physics flags and the 2× payment. The board suite exercises 1,000 generated puzzles. Additional cases cover live Focus polling, alarms, LOS interruptions, escape rewards, a changed vehicle model and marker removal on reload. Keep both `vcos.luau` files in sync when editing.

The cash tests cover a full wallet, unavailable inventory, conflicting balances, prop delays, object ID reuse, receipt timing and uncertain writes. Relay tests cover stale locations, competing camera ownership, missing camera movement support and a shared session limit. A rejection permits another collection. An unconfirmed write consumes its bundle without reporting success. The Panic test checks the affected pedestrian and the cooldown.

The second script uses isolated runners under the temporary directory. It covers preflight across multiple targets, source checkout resolution, previews, repeat installation, edited modules, incomplete backups, a locked entry during replacement, partial-install rollback and restoration. It prints the fixture directory for inspection. Pass `-Package` with an extracted vcOS folder to test a distribution instead.

## Windows overlay

Use stable Rust for x86_64-pc-windows-msvc and the Visual Studio C++ build tools with the Windows SDK. The preview used Rust and Cargo 1.101.0 and the Windows 10.0.26100.0 SDK. From the checkout, run each command after the preceding one succeeds.

```powershell
Set-Location .\vcos-overlay
cargo test --locked
cargo clippy --locked --all-targets -- -D warnings
.\build-release.ps1 -Verify
```

The build script uses the lockfile, remaps local paths, sets the MSVC reproducible build flag and prints the DLL path and SHA-256. Use `-Offline` with cached dependencies. The script leaves the payload alone. `-Verify` compares the exact build output with the packaged plugin. Other compiler or linker versions may change the result. When preparing an updated plugin, build without `-Verify`, copy the reported DLL to `..\payload\plugins\vcos-overlay.asi` and run the verification again.

The overlay tests cover event decoding, bounds, profile data, display state and portrait geometry. They do not verify a running game's graphics surface.

## Live acceptance before release

Use a backed-up single-player save with [the gameplay guide](GAMEPLAY.md). Record the runner and build, window mode, display scaling, input device and any VISE errors.

- [ ] Open and stow the scanner with both input methods. Check pedestrian and vehicle actions, standby, RC exit, phone focus and the fallback HUD with the overlay disabled.
- [ ] Scan a physical ATM. Lose one trace, verify the lockout and win another. Watch for sparks and three drops. Compare the wallet before and after each pickup. Leave one behind until expiry and check for leftovers and duplicate payouts. Compare the Play ATM receipt with the actual wallet change and visible props.
- [ ] Enter CCTV, pan and zoom. Use Relay to switch without a flash back to the player. Check that zoom stays put and the original session still expires at 60 seconds. Confirm remote profiling is read-only. Test disconnect, target loss, switching characters, timeout and script reload. The normal camera and controls should return.
- [ ] Use Switchboard with both input methods. Confirm the cursor wraps, both rotations work, a timed-out board locks the site for 45 seconds and currency changes only on pickup.
- [ ] Hold Focus on two separate pedestrians. Change zoom or feeds and confirm the readout resets. Start a tail. Break contact, regain the subject, escape and check the payout. Repeat with an uninterrupted tail and a cancellation. Look for stale blips.
- [ ] Trigger Decoy and check duration, cooldown, vehicle streaming and pause. Check RC and spin-out separately.
- [ ] Unlock all three skill branches. Test Buffer, Overflow, Optics, Relay, Cover and Inside Man and confirm purchased skills survive restart. Verify a failed action awards no XP.
- [ ] With portraits off and then on, check a visible head, a partly obstructed head, focus loss and reopening. Test borderless and fullscreen separately. A blank game client crop is possible on some renderers.
- [ ] If FruitBowl Play is present, change the filter, range and scale, stow the phone and confirm the scanner updates. Close the runner and test rollback against the original files.
