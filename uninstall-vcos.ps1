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

Remove-Item -Force -ErrorAction SilentlyContinue (Join-Path $VodkaDir "plugins\vcos-overlay.asi")
Remove-Item -Force -ErrorAction SilentlyContinue (Join-Path $VodkaDir "scripts\vcos.luau")
Remove-Item -Recurse -Force -ErrorAction SilentlyContinue (Join-Path $VodkaDir "scripts\vcos_data")
Remove-Item -Recurse -Force -ErrorAction SilentlyContinue (Join-Path $VodkaDir "scripts\vcos_sfx")
Remove-Item -Recurse -Force -ErrorAction SilentlyContinue (Join-Path $VodkaDir "mods\vcOS\data")
Remove-Item -Recurse -Force -ErrorAction SilentlyContinue (Join-Path $VodkaDir "mods\vcOS\sfx")

Write-Host "vcOS uninstalled from $VodkaDir" -ForegroundColor Yellow
