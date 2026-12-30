param(
    [string]$VodkaDir = "",
    [string[]]$TargetDirs = @()
)

$ErrorActionPreference = "Stop"

$rawCandidates = @()
if ($TargetDirs -and $TargetDirs.Count -gt 0) {
    $rawCandidates += $TargetDirs
} elseif (-not [string]::IsNullOrWhiteSpace($VodkaDir)) {
    $rawCandidates += $VodkaDir
} else {
    $rawCandidates += @(
        "$env:LOCALAPPDATA\larp-more-better\bin",
        "$env:LOCALAPPDATA\larp-more-better",
        "$env:LOCALAPPDATA\AmericasLauncher\sources\vodka\target\release",
        "$env:LOCALAPPDATA\vodka\target\release",
        "$env:LOCALAPPDATA\VIctoryBogdy",
        "$env:LOCALAPPDATA\AmericasLauncher\sources\victory-bogdy\target\release",
        "$env:LOCALAPPDATA\PengVIn"
    )
    Get-ChildItem -Path $env:LOCALAPPDATA -Directory -Filter "PengVIn*" -ErrorAction SilentlyContinue | ForEach-Object {
        $rawCandidates += $_.FullName
    }
}

$seen = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
$candidates = @()
foreach ($c in $rawCandidates) {
    if ([string]::IsNullOrWhiteSpace($c) -or -not (Test-Path $c)) { continue }
    $p = [System.IO.Path]::GetFullPath($c).TrimEnd('\')
    if (Test-Path (Join-Path $p "target\release")) { $p = Join-Path $p "target\release" }
    if (Test-Path (Join-Path $p "bin\vise_core.dll")) { $p = Join-Path $p "bin" }
    if ($seen.Add($p)) { $candidates += $p }
}

foreach ($dir in $candidates) {
    $removed = $false
    foreach ($p in @(
        (Join-Path $dir "plugins\vcos-overlay.asi"),
        (Join-Path $dir "scripts\vcos.luau"),
        (Join-Path $dir "scripts\vcos_data"),
        (Join-Path $dir "scripts\vcos_sfx"),
        (Join-Path $dir "mods\vcOS")
    )) {
        if (Test-Path $p) {
            Remove-Item -Recurse -Force $p
            $removed = $true
        }
    }
    if ($removed) {
        Write-Host "vcOS uninstalled from $dir" -ForegroundColor Yellow
    }
}
