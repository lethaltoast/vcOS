<#
.SYNOPSIS
  1-Click Multi-Runner Installer for vcOS v1.1.0 (Vodka, PengVIn, VIctory-Bogdy, larp-more-better).
.DESCRIPTION
  Auto-detects installed VISE v1.2.0+ (ABI 1.11) runners and lets you select one, multiple (e.g. 1,2,3),
  All detected (A), or add a custom runner folder (C):
  - Runtime plugin:  <RunnerDir>\plugins\vcos-overlay.asi
  - Runtime script:  <RunnerDir>\scripts\vcos.luau
  - Managed assets:  <RunnerDir>\mods\vcOS\data\ & <RunnerDir>\mods\vcOS\sfx\
#>
param(
    [string]$VodkaDir = "",
    [string[]]$TargetDirs = @()
)

$ErrorActionPreference = "Stop"

function Discover-Runners {
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    $list = @()

    $add = {
        param([string]$Label, [string]$Path)
        if ([string]::IsNullOrWhiteSpace($Path) -or -not (Test-Path $Path)) { return }
        $full = [System.IO.Path]::GetFullPath($Path).TrimEnd('\')
        if (Test-Path (Join-Path $full "target\release")) { $full = Join-Path $full "target\release" }
        if (Test-Path (Join-Path $full "bin\vise_core.dll")) { $full = Join-Path $full "bin" }
        if (-not $seen.Add($full)) { return }
        $hasVise = (Test-Path (Join-Path $full "plugins\vise-luau.asi")) -or (Test-Path (Join-Path $full "vise_core.dll"))
        $script:vcosRunners += [PSCustomObject]@{ Label = $Label; Path = $full; HasVise = $hasVise }
    }
    $script:vcosRunners = @()

    $alCfgPath = Join-Path $env:LOCALAPPDATA "AmericasLauncher\config.json"
    if (Test-Path $alCfgPath) {
        try {
            $c = Get-Content $alCfgPath -Raw | ConvertFrom-Json
            if ($c.VodkaInstallDir)    { & $add "Vodka" $c.VodkaInstallDir }
            if ($c.ReVIctoryFolder)    { & $add "VIctory - Bogdy" $c.ReVIctoryFolder }
            if ($c.CnfCommunityFolder) { & $add "larp-more-better (CNF Community)" $c.CnfCommunityFolder }
            if ($c.CnfFolder)          { & $add "larp-more-better (CNF)" $c.CnfFolder }
            if ($c.PlayerRunnerFolders) {
                foreach ($pf in $c.PlayerRunnerFolders) { & $add "Custom Runner" $pf }
            }
        } catch {}
    }

    & $add "Vodka" "$env:LOCALAPPDATA\AmericasLauncher\sources\vodka\target\release"
    & $add "Vodka" "$env:LOCALAPPDATA\vodka\target\release"
    & $add "VIctory - Bogdy" "$env:LOCALAPPDATA\VIctoryBogdy"
    & $add "VIctory - Bogdy" "$env:LOCALAPPDATA\AmericasLauncher\sources\victory-bogdy\target\release"
    & $add "larp-more-better (LMB)" "$env:LOCALAPPDATA\larp-more-better"
    & $add "larp-more-better (LMB)" "$env:LOCALAPPDATA\AmericasLauncher\sources\larp-more-better\target\release"

    foreach ($root in @($env:LOCALAPPDATA, $env:USERPROFILE, $env:APPDATA)) {
        if (-not [string]::IsNullOrWhiteSpace($root) -and (Test-Path $root)) {
            Get-ChildItem -Path $root -Directory -Filter "PengVIn*" -ErrorAction SilentlyContinue | ForEach-Object {
                & $add "PengVIn ($($_.Name))" $_.FullName
            }
            Get-ChildItem -Path $root -Directory -Filter "*more-better*" -ErrorAction SilentlyContinue | ForEach-Object {
                & $add "larp-more-better ($($_.Name))" $_.FullName
            }
        }
    }

    return $script:vcosRunners
}

$targets = @()
if ($TargetDirs -and $TargetDirs.Count -gt 0) {
    foreach ($d in $TargetDirs) {
        if (Test-Path $d) {
            $p = (Resolve-Path $d).Path
            if (Test-Path (Join-Path $p "target\release")) { $p = Join-Path $p "target\release" }
            if (Test-Path (Join-Path $p "bin\vise_core.dll")) { $p = Join-Path $p "bin" }
            $targets += [PSCustomObject]@{ Label = (Split-Path -Leaf $p); Path = $p; HasVise = (Test-Path (Join-Path $p "plugins\vise-luau.asi")) }
        }
    }
} elseif (-not [string]::IsNullOrWhiteSpace($VodkaDir) -and (Test-Path $VodkaDir)) {
    $p = (Resolve-Path $VodkaDir).Path
    if (Test-Path (Join-Path $p "target\release")) { $p = Join-Path $p "target\release" }
    if (Test-Path (Join-Path $p "bin\vise_core.dll")) { $p = Join-Path $p "bin" }
    $targets += [PSCustomObject]@{ Label = (Split-Path -Leaf $p); Path = $p; HasVise = (Test-Path (Join-Path $p "plugins\vise-luau.asi")) }
} else {
    $parentMods = Split-Path -Parent $PSScriptRoot
    $maybeRelease = Split-Path -Parent $parentMods
    Write-Host ""
    Write-Host "==================================================================" -ForegroundColor Cyan
    Write-Host "  vcOS v1.1.0 - Multi-Runner Installer" -ForegroundColor Cyan
    Write-Host "  (Vodka / PengVIn / VIctory-Bogdy / larp-more-better)" -ForegroundColor DarkCyan
    Write-Host "==================================================================" -ForegroundColor Cyan
    Write-Host ""

    $detected = @(Discover-Runners)
    if ($detected.Count -eq 0 -and (Split-Path -Leaf $PSScriptRoot) -eq "vcOS" -and (Test-Path (Join-Path $maybeRelease "plugins"))) {
        $detected += [PSCustomObject]@{ Label = "Current Runner"; Path = $maybeRelease; HasVise = (Test-Path (Join-Path $maybeRelease "plugins\vise-luau.asi")) }
    }

    if ($detected.Count -eq 0) {
        Write-Host "  No runners auto-detected." -ForegroundColor Yellow
    } else {
        for ($i = 0; $i -lt $detected.Count; $i++) {
            $r = $detected[$i]
            $vTag = if ($r.HasVise) { "[VISE OK]" } else { "[VISE MISSING]" }
            $vCol = if ($r.HasVise) { "Green" } else { "Yellow" }
            Write-Host ("  [{0}] {1,-34} {2}  {3}" -f ($i + 1), $r.Label, $vTag, $r.Path) -ForegroundColor $vCol
        }
    }
    Write-Host "  [A] All detected runners" -ForegroundColor White
    Write-Host "  [C] Add custom runner folder" -ForegroundColor DarkGray
    Write-Host ""
    $pick = Read-Host "Select runner(s) e.g. 1,2 or A or C (Enter = 1)"
    $pick = $pick.Trim()

    if ([string]::IsNullOrWhiteSpace($pick) -and $detected.Count -gt 0) {
        $targets += $detected[0]
    } elseif ($pick.ToUpper() -eq "A") {
        $targets = $detected
    } elseif ($pick.ToUpper() -eq "C") {
        $cp = Read-Host "Enter full path to runner folder (contains plugins\ and scripts\)"
        if (-not [string]::IsNullOrWhiteSpace($cp) -and (Test-Path $cp)) {
            $p = (Resolve-Path $cp).Path
            $targets += [PSCustomObject]@{ Label = "Custom"; Path = $p; HasVise = (Test-Path (Join-Path $p "plugins\vise-luau.asi")) }
        }
    } else {
        foreach ($tok in ($pick -split ",")) {
            $idx = 0
            if ([int]::TryParse($tok.Trim(), [ref]$idx) -and $idx -ge 1 -and $idx -le $detected.Count) {
                $targets += $detected[$idx - 1]
            }
        }
    }
}

if ($targets.Count -eq 0) {
    throw "No valid runner directory selected. Pass -VodkaDir <path> or -TargetDirs <path1>,<path2>."
}

$payload = Join-Path $PSScriptRoot "payload"
$reqAsi = Join-Path $payload "plugins\vcos-overlay.asi"
$reqLua = Join-Path $payload "scripts\vcos.luau"
if (-not (Test-Path $reqAsi) -or -not (Test-Path $reqLua)) {
    throw "vcOS payload files missing under $payload. Re-extract the release zip and try again."
}

foreach ($t in $targets) {
    $dir = $t.Path
    $pluginsDir = Join-Path $dir "plugins"
    $scriptsDir = Join-Path $dir "scripts"
    $modDir = Join-Path $dir "mods\vcOS"

    Write-Host ""
    Write-Host "--- Installing vcOS into: $($t.Label) ($dir) ---" -ForegroundColor Cyan
    $hasGameUi = Test-Path (Join-Path $scriptsDir "lib\game_ui.luau")
    if (-not (Test-Path (Join-Path $pluginsDir "vise-luau.asi")) -or -not $hasGameUi) {
        Write-Host "  [!] VISE v1.2.0+ (ABI 1.11 + scripts\lib\game_ui.luau) not detected — install from https://github.com/letilav0/VISE/releases" -ForegroundColor Yellow
    } else {
        Write-Host "  VISE v1.2.0+ Runtime: [DETECTED]" -ForegroundColor Green
    }

    New-Item -ItemType Directory -Force -Path $pluginsDir, $scriptsDir, (Join-Path $modDir "data"), (Join-Path $modDir "sfx") | Out-Null
    $dstAsi = Join-Path $pluginsDir "vcos-overlay.asi"
    try {
        Copy-Item -Force $reqAsi $dstAsi
    } catch {
        throw "Could not update '$dstAsi' (file in use). Close GTA VI / the runner and re-run install-vcos.ps1."
    }
    Copy-Item -Force $reqLua (Join-Path $scriptsDir "vcos.luau")
    Copy-Item -Force (Join-Path $payload "scripts\vcos_data\*") (Join-Path $modDir "data\")
    Copy-Item -Force (Join-Path $payload "scripts\vcos_sfx\*") (Join-Path $modDir "sfx\")
    Remove-Item -Recurse -Force -ErrorAction SilentlyContinue (Join-Path $scriptsDir "vcos_data")
    Remove-Item -Recurse -Force -ErrorAction SilentlyContinue (Join-Path $scriptsDir "vcos_sfx")
    Write-Host "  [vcOS] Installed cleanly into $($t.Label)!" -ForegroundColor Green
}

Write-Host ""
Write-Host "[vcOS] Done! Installed into $($targets.Count) runner(s). Existing VISE files were preserved." -ForegroundColor Green
Write-Host ""
