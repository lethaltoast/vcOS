<#
.SYNOPSIS
  1-Click Installer for vcOS v1.0.0 (Watch Dogs Profiler & Hacking OS for GTA VI / Vodka / VISE).
.DESCRIPTION
  Checks for Vodka + VISE v0.9.5+ before deploying:
  - Runtime plugin:  <VodkaDir>\plugins\vcos-overlay.asi
  - Runtime script:  <VodkaDir>\scripts\vcos.luau
  - Managed assets:  <VodkaDir>\mods\vcOS\data\ & <VodkaDir>\mods\vcOS\sfx\
#>
param(
    [string]$VodkaDir = ""
)

$ErrorActionPreference = "Stop"

if ([string]::IsNullOrWhiteSpace($VodkaDir)) {
    $parentMods = Split-Path -Parent $PSScriptRoot
    $maybeRelease = Split-Path -Parent $parentMods
    if ((Split-Path -Leaf $PSScriptRoot) -eq "vcOS" -and (Split-Path -Leaf $parentMods) -eq "mods" -and (Test-Path (Join-Path $maybeRelease "plugins"))) {
        $VodkaDir = $maybeRelease
    } else {
        $candidates = @(
            "$env:LOCALAPPDATA\AmericasLauncher\sources\vodka\target\release",
            "$env:LOCALAPPDATA\vodka\target\release"
        )
        foreach ($c in $candidates) {
            if (Test-Path (Join-Path $c "plugins")) {
                $VodkaDir = $c
                break
            }
        }
    }
}

if ([string]::IsNullOrWhiteSpace($VodkaDir) -or -not (Test-Path $VodkaDir)) {
    throw "Could not locate Vodka target\release directory. Pass -VodkaDir <path>."
}

$pluginsDir = Join-Path $VodkaDir "plugins"
$scriptsDir = Join-Path $VodkaDir "scripts"
$modDir = Join-Path $VodkaDir "mods\vcOS"
$payload = Join-Path $PSScriptRoot "payload"

Write-Host ""
Write-Host "==================================================================" -ForegroundColor Cyan
Write-Host "  vcOS v1.0.0 - Watch Dogs Profiler & Hacking OS Installer" -ForegroundColor Cyan
Write-Host "==================================================================" -ForegroundColor Cyan
Write-Host "  Vodka Release Dir : $VodkaDir"
Write-Host "  Mod Home          : $modDir"

# Check required VISE dependency
$viseLuau = Join-Path $pluginsDir "vise-luau.asi"
$viseHelpers = Join-Path $scriptsDir "lib\vise_helpers.luau"
if (Test-Path $viseLuau) {
    Write-Host "  VISE Runtime      : [DETECTED] (vise-luau.asi)" -ForegroundColor Green
} else {
    Write-Host "  VISE Runtime      : [MISSING] Please install VISE v0.9.5+ first!" -ForegroundColor Yellow
    Write-Host "                      https://github.com/letilav0/VISE/releases" -ForegroundColor Yellow
}
if (Test-Path $viseHelpers) {
    Write-Host "  VISE Helpers Lib  : [DETECTED]" -ForegroundColor Green
}

# Verify payload files exist before copying
$reqAsi = Join-Path $payload "plugins\vcos-overlay.asi"
$reqLua = Join-Path $payload "scripts\vcos.luau"
if (-not (Test-Path $reqAsi) -or -not (Test-Path $reqLua)) {
    throw "vcOS payload files missing under $payload. Re-extract the release zip and try again."
}

New-Item -ItemType Directory -Force -Path $pluginsDir, $scriptsDir, (Join-Path $modDir "data"), (Join-Path $modDir "sfx") | Out-Null

# Runtime hooks (required by VISE)
Copy-Item -Force $reqAsi (Join-Path $pluginsDir "vcos-overlay.asi")
Copy-Item -Force $reqLua (Join-Path $scriptsDir "vcos.luau")

# Self-contained data & SFX inside mods\vcOS
Copy-Item -Force (Join-Path $payload "scripts\vcos_data\*") (Join-Path $modDir "data\")
Copy-Item -Force (Join-Path $payload "scripts\vcos_sfx\*") (Join-Path $modDir "sfx\")

# Clean up any legacy loose folders in scripts\
Remove-Item -Recurse -Force -ErrorAction SilentlyContinue (Join-Path $scriptsDir "vcos_data")
Remove-Item -Recurse -Force -ErrorAction SilentlyContinue (Join-Path $scriptsDir "vcos_sfx")

Write-Host ""
Write-Host "[vcOS] Installed cleanly! Existing VISE files were preserved." -ForegroundColor Green
Write-Host "[vcOS] Launch GTA VI via Americas Launcher / Vodka and hold DPAD Up to scan in WAiNK mode." -ForegroundColor Cyan
Write-Host ""
