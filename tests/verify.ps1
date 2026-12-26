# Check the two published entry points, then run VISE's offline test host.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$RunnerDir,
    [Parameter(Mandatory)][string]$TestExe
)
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$entry = Join-Path $repo 'payload\scripts'
$runner = (Resolve-Path -LiteralPath $RunnerDir).ProviderPath
$hostExe = (Resolve-Path -LiteralPath $TestExe).ProviderPath
$source = (Get-FileHash -LiteralPath (Join-Path $repo 'vcos.luau')).Hash
$runtime = (Get-FileHash -LiteralPath (Join-Path $entry 'vcos.luau')).Hash
if ($source -ne $runtime) { throw 'The root and payload copies of vcos.luau differ.' }
& $hostExe $entry --lib (Join-Path $runner 'scripts\lib') --tests $PSScriptRoot --plugin (Join-Path $runner 'plugins\vise-luau.asi') --natives (Join-Path $runner 'profiles\natives.1.0.2.1.json') --verbose
if ($LASTEXITCODE -ne 0) { throw 'VISE gameplay tests failed.' }
