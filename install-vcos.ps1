param(
    [string]$VodkaDir = ""
)

$ErrorActionPreference = "Stop"

if ([string]::IsNullOrWhiteSpace($VodkaDir)) {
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

if ([string]::IsNullOrWhiteSpace($VodkaDir) -or -not (Test-Path $VodkaDir)) {
    throw "Could not locate Vodka target\release directory. Pass -VodkaDir <path>."
}

$root = $PSScriptRoot
$payload = Join-Path $root "payload"
$modDir = Join-Path $VodkaDir "mods\vcOS"

New-Item -ItemType Directory -Force -Path (Join-Path $VodkaDir "plugins"), (Join-Path $VodkaDir "scripts"), (Join-Path $modDir "data"), (Join-Path $modDir "sfx") | Out-Null

# Runtime hooks (required by VISE)
Copy-Item -Force (Join-Path $payload "plugins\vcos-overlay.asi") (Join-Path $VodkaDir "plugins\vcos-overlay.asi")
Copy-Item -Force (Join-Path $payload "scripts\vcos.luau") (Join-Path $VodkaDir "scripts\vcos.luau")

# Self-contained data & SFX inside mods\vcOS
Copy-Item -Force (Join-Path $payload "scripts\vcos_data\*") (Join-Path $modDir "data\")
Copy-Item -Force (Join-Path $payload "scripts\vcos_sfx\*") (Join-Path $modDir "sfx\")

# Clean up any legacy loose folders in scripts\
Remove-Item -Recurse -Force -ErrorAction SilentlyContinue (Join-Path $VodkaDir "scripts\vcos_data")
Remove-Item -Recurse -Force -ErrorAction SilentlyContinue (Join-Path $VodkaDir "scripts\vcos_sfx")

Write-Host "vcOS installed cleanly (mod home: $modDir)" -ForegroundColor Green
