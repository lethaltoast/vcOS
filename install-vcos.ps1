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

New-Item -ItemType Directory -Force -Path (Join-Path $VodkaDir "plugins"), (Join-Path $VodkaDir "scripts\vcos_data"), (Join-Path $VodkaDir "scripts\vcos_sfx") | Out-Null

Copy-Item -Force (Join-Path $payload "plugins\vcos-overlay.asi") (Join-Path $VodkaDir "plugins\vcos-overlay.asi")
Copy-Item -Force (Join-Path $payload "scripts\vcos.luau") (Join-Path $VodkaDir "scripts\vcos.luau")
Copy-Item -Force (Join-Path $payload "scripts\vcos_data\*") (Join-Path $VodkaDir "scripts\vcos_data\")
Copy-Item -Force (Join-Path $payload "scripts\vcos_sfx\*") (Join-Path $VodkaDir "scripts\vcos_sfx\")

Write-Host "vcOS installed cleanly to $VodkaDir" -ForegroundColor Green
