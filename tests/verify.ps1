# Check the two published entry points, then run VISE's offline test host.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$RunnerDir,
    [Parameter(Mandatory)][string]$TestExe,
    [switch]$Validate
)
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$entry = Join-Path $repo 'payload\scripts'
$runner = (Resolve-Path -LiteralPath $RunnerDir).ProviderPath
$hostExe = (Resolve-Path -LiteralPath $TestExe).ProviderPath

# Resolve bundled requires in a staging tree, leaving the runner untouched.
# Check just this mod's sources, with the SDK's own helper files alongside.
if ($Validate) {
    $validator = Join-Path $runner 'tools\validate-luau-scripts.py'
    if (-not (Test-Path -LiteralPath $validator -PathType Leaf)) {
        throw 'Use the VISE 0.9.10 Runner Bundle for -Validate.'
    }
    $stage = Join-Path ([IO.Path]::GetTempPath()) ('check-vcos-' + [guid]::NewGuid().ToString('N'))
    $sources = Join-Path $stage 'scripts'
    $lib = Join-Path $sources 'lib'
    [IO.Directory]::CreateDirectory($lib) | Out-Null
    foreach ($module in @('world_nav')) {
        Copy-Item -LiteralPath (Join-Path $runner "scripts\lib\$module.luau") -Destination $lib
    }
    $paths = @(Join-Path $sources 'vcos.luau')
    Copy-Item -LiteralPath (Join-Path $entry 'vcos.luau') -Destination $sources
    foreach ($file in Get-ChildItem -LiteralPath (Join-Path $entry 'lib') -File -Filter 'vcos_*.luau') {
        $paths += Join-Path $lib $file.Name
        Copy-Item -LiteralPath $file.FullName -Destination $lib
    }
    & python $validator --strict --check @paths
    if ($LASTEXITCODE -ne 0) { throw "VISE validation failed. Check the staged scripts under $stage." }
}

$source = (Get-FileHash -LiteralPath (Join-Path $repo 'vcos.luau')).Hash
$runtime = (Get-FileHash -LiteralPath (Join-Path $entry 'vcos.luau')).Hash
if ($source -ne $runtime) { throw 'The root and payload copies of vcos.luau differ.' }
& $hostExe $entry --lib (Join-Path $runner 'scripts\lib') --tests $PSScriptRoot --plugin (Join-Path $runner 'plugins\vise-luau.asi') --natives (Join-Path $runner 'profiles\natives.1.0.2.1.json') --verbose
if ($LASTEXITCODE -ne 0) { throw 'VISE gameplay tests failed.' }
