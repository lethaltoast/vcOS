<#
.SYNOPSIS
  1-Click Multi-Runner Installer for vcOS v1.1.0 (Vodka, PengVIn, VIctory-Bogdy, larp-more-better).
.DESCRIPTION
  Auto-detects installed VISE v0.9.10+ runners and lets you select one, multiple (e.g. 1,2,3),
  All detected (A), or add a custom runner folder (C):
  - Runtime plugin:  <RunnerDir>\plugins\vcos-overlay.asi
  - Runtime scripts: <RunnerDir>\scripts\vcos.luau and scripts\lib\vcos_network.luau
  - Rollback:        -Undo restores files saved on the first installation.
  - Managed assets:  <RunnerDir>\mods\vcOS\data\ & <RunnerDir>\mods\vcOS\sfx\
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$VodkaDir = "",
    [string[]]$TargetDirs = @(),
    [switch]$Undo
)

$ErrorActionPreference = "Stop"

function Discover-Runners {
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)

    $add = {
        param([string]$Label, [string]$Path)
        if ([string]::IsNullOrWhiteSpace($Path) -or -not (Test-Path -LiteralPath $Path -PathType Container)) { return }
        $full = [System.IO.Path]::GetFullPath($Path).TrimEnd('\')
        if (Test-Path -LiteralPath (Join-Path $full "target\release\plugins\vise-luau.asi")) { $full = Join-Path $full "target\release" }
        if (-not $seen.Add($full)) { return }
        $hasVise = (Test-Path -LiteralPath (Join-Path $full "plugins\vise-luau.asi")) -or (Test-Path -LiteralPath (Join-Path $full "vise_core.dll"))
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
if ($TargetDirs.Count -gt 0 -or -not [string]::IsNullOrWhiteSpace($VodkaDir)) {
    if ($TargetDirs.Count -eq 0) { $TargetDirs = @($VodkaDir) }
    foreach ($d in $TargetDirs) {
        if (-not (Test-Path -LiteralPath $d -PathType Container)) { throw "Invalid runner $d" }
        $targets += [PSCustomObject]@{ Path = (Resolve-Path -LiteralPath $d).ProviderPath }
    }
} else {
    $parentMods = Split-Path -Parent $PSScriptRoot
    $maybeRelease = Split-Path -Parent $parentMods
    Write-Host ""
    Write-Host "==================================================================" -ForegroundColor Cyan
    Write-Host ("  vcOS v1.1.0 - " + $(if ($Undo) { "Restore runtime" } else { "Install runtime" })) -ForegroundColor Cyan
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
        if (-not [string]::IsNullOrWhiteSpace($cp) -and (Test-Path -LiteralPath $cp -PathType Container)) {
            $p = (Resolve-Path -LiteralPath $cp).ProviderPath
            $targets += [PSCustomObject]@{ Label = "Custom"; Path = $p; HasVise = (Test-Path -LiteralPath (Join-Path $p "plugins\vise-luau.asi")) }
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

$payload = Join-Path $PSScriptRoot 'payload'
$files = [ordered]@{
    'plugins\vcos-overlay.asi' = 'plugins\vcos-overlay.asi'
    'scripts\lib\vcos_operations.luau' = 'scripts\lib\vcos_operations.luau'
    'scripts\lib\vcos_switchboard.luau' = 'scripts\lib\vcos_switchboard.luau'
    'scripts\lib\vcos_network.luau' = 'scripts\lib\vcos_network.luau'
    'scripts\vcos.luau' = 'scripts\vcos.luau'
}
# The allowlist, never a saved path or the contents of a user directory,
# defines every file that this installer can change.
$assets = @{
    data = @('last_names.txt','names_female.txt','names_male.txt','occupations.txt','ped_models.txt','recent_updates.txt')
    sfx = @('atm.mp3','eject.mp3','generic.mp3','new-target.mp3','rage.mp3','shock.mp3','waink_open.mp3')
}
foreach ($group in 'data','sfx') {
    foreach ($name in $assets[$group]) {
        $files["mods\vcOS\$group\$name"] = "scripts\vcos_$group\$name"
    }
}
$backupDir = 'mods\vcOS-runtime-backup'
$recordFile = "$backupDir\original.json"
function Assert-VcosFile([string]$Root, [string]$RelativePath) {
    $node = $Root
    foreach ($part in ($RelativePath -split '\\')) {
        $node = Join-Path $node $part
        $entry = Get-Item -LiteralPath $node -Force -ErrorAction SilentlyContinue
        if ($entry -and ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw "Link at $node. Select a runner with regular mod and script directories."
        }
        if ($entry -and -not $entry.PSIsContainer -and $node -ne (Join-Path $Root $RelativePath)) {
            throw "Expected a directory at $node."
        }
    }
    if (Test-Path -LiteralPath $node -PathType Container) { throw "Expected a file at $node." }
}

function Get-VcosFileHash([string]$File) {
    if (Test-Path -LiteralPath $File -PathType Leaf) { return (Get-FileHash -LiteralPath $File).Hash }
    return 'absent'
}

# Stage and hash each file beside its destination before replacing it.
# A failed copy must never truncate a working script, plugin, or backup.
function Copy-VcosFile([string]$Source, [string]$Target, [string]$Expected) {
    $parent = [IO.Path]::GetDirectoryName($Target)
    [IO.Directory]::CreateDirectory($parent) | Out-Null
    $stage = Join-Path $parent ('.Vcos-' + [guid]::NewGuid().ToString('N') + '.tmp')
    try {
        [IO.File]::Copy($Source, $stage, $false)
        if ((Get-FileHash -LiteralPath $stage).Hash -ne $Expected) { throw "Copy verification failed at $Target." }
        if ([IO.File]::Exists($Target)) {
            [IO.File]::Replace($stage, $Target, [NullString]::Value)
        } else {
            [IO.File]::Move($stage, $Target)
        }
    } finally {
        if ([IO.File]::Exists($stage)) { Remove-Item -LiteralPath $stage -Force }
    }
}

$hashes = @{}
foreach ($key in $files.Keys) {
    $file = Join-Path $payload $files[$key]
    $hashes[$key] = Get-VcosFileHash $file
    if ($hashes[$key] -eq 'absent') { throw "Missing payload file $file." }
}

$plans = @()
$unique = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
# Validate every selected runner, saved file and destination before writing anything.
foreach ($target in $targets) {
    $dir = $target.Path
    if (Test-Path -LiteralPath (Join-Path $dir 'target\release\plugins\vise-luau.asi') -PathType Leaf) {
        $dir = Join-Path $dir 'target\release'
    }
    if (-not $unique.Add($dir)) { continue }
    $manifest = Join-Path $dir 'vise-bundle.json'
    if (-not $Undo) {
        if (-not (Test-Path -LiteralPath (Join-Path $dir 'plugins\vise-luau.asi') -PathType Leaf)) {
            throw "Install VISE 0.9.10 with Luau in $dir first."
        }
        if (-not (Test-Path -LiteralPath (Join-Path $dir 'scripts\lib\world_nav.luau') -PathType Leaf)) {
            throw "Missing world_nav.luau in $dir. Install the standard VISE 0.9.10 script libraries."
        }
        if (Test-Path -LiteralPath $manifest -PathType Leaf) {
            $version = (Get-Content -LiteralPath $manifest -Raw | ConvertFrom-Json).version
            if ([version]$version -lt [version]'0.9.10') { throw "VISE $version in $dir is too old. Install 0.9.10 first." }
        } else { Write-Warning "No VISE manifest in $dir. This build targets 0.9.10." }
    }
    Assert-VcosFile $dir $recordFile
    $record = Join-Path $dir $recordFile
    $existing = Test-Path -LiteralPath $record -PathType Leaf
    $saved = [ordered]@{}
    if ($existing) {
        $saved = Get-Content -LiteralPath $record -Raw | ConvertFrom-Json
        if ($null -eq $saved -or @($saved.PSObject.Properties.Name).Count -ne $files.Count -or
            (Compare-Object -ReferenceObject @($files.Keys) -DifferenceObject @($saved.PSObject.Properties.Name))) {
            throw "This backup belongs to a different vcOS package or is incomplete. Use the original package to uninstall it first."
        }
    }
    if ($Undo -and -not $existing) { throw "No saved vcOS install at $dir. Use the uninstaller for the installed version." }
    foreach ($key in $files.Keys) {
        Assert-VcosFile $dir $key
        Assert-VcosFile $dir "$backupDir\$key"
        $current = Get-VcosFileHash (Join-Path $dir $key)
        if (-not $existing) {
            $saved[$key] = $current
            continue
        }
        $before = $saved.$key
        if (-not $before -or ($before -ne 'absent' -and $before -ne (Get-VcosFileHash (Join-Path $dir "$backupDir\$key")))) {
            throw "Backup checksum failed for $key in $dir."
        }
        if ($current -ne 'absent' -and $current -ne $before -and $current -ne $hashes[$key]) {
            throw "Save local changes to $key before proceeding. Use the original package for rollback."
        }
    }
    $plans += [PSCustomObject]@{ Root = $dir; Original = $saved; Record = $record; Existing = $existing }
}

foreach ($plan in $plans) {
    $dir = $plan.Root
    $action = if ($Undo) { 'Restore previous vcOS runtime' } else { 'Install vcOS runtime' }
    if (-not $PSCmdlet.ShouldProcess($dir, $action)) { continue }
    $saved = $plan.Original
    if (-not $plan.Existing) {
        [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($plan.Record)) | Out-Null
        foreach ($key in $files.Keys) {
            if ($saved.$key -ne 'absent') {
                Copy-VcosFile (Join-Path $dir $key) (Join-Path $dir "$backupDir\$key") $saved.$key
            }
        }
        # Write the recovery record before deploying the first runtime file.
        $stage = $plan.Record + '.' + [guid]::NewGuid().ToString('N') + '.tmp'
        try {
            $saved | ConvertTo-Json | Set-Content -LiteralPath $stage -Encoding UTF8
            [IO.File]::Move($stage, $plan.Record)
        } finally {
            if ([IO.File]::Exists($stage)) { Remove-Item -LiteralPath $stage -Force }
        }
    }
    foreach ($key in $files.Keys) {
        $dest = Join-Path $dir $key
        if ($Undo) {
            if ($saved.$key -ne 'absent') {
                Copy-VcosFile (Join-Path $dir "$backupDir\$key") $dest $saved.$key
            } elseif (Test-Path -LiteralPath $dest -PathType Leaf) {
                Remove-Item -LiteralPath $dest -Force
            }
        } elseif ((Get-VcosFileHash $dest) -ne $hashes[$key]) {
            Copy-VcosFile (Join-Path $payload $files[$key]) $dest $hashes[$key]
        }
    }
    if ($Undo) { Remove-Item -LiteralPath $plan.Record -Force }
    Write-Host "[vcOS] $action complete at $dir" -ForegroundColor Green
}
