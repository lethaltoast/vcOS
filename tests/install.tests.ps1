# Isolated file tests. No runner, desktop or administrator access required.
[CmdletBinding()]
param([string]$Package = '')
$ErrorActionPreference = 'Stop'
if (-not $Package) { $Package = Split-Path -Parent $PSScriptRoot }
$install = Join-Path $Package 'install-vcos.ps1'
$remove = Join-Path $Package 'uninstall-vcos.ps1'
$fixture = Join-Path ([IO.Path]::GetTempPath()) ("vcos-test-" + [guid]::NewGuid().ToString('N'))
function Write-FixtureFile([string]$Name, [string]$Value) {
    [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($Name)) | Out-Null
    [IO.File]::WriteAllText($Name, $Value)
}
function Assert-Refusal([scriptblock]$Command, [string]$Expected) {
    try { & $Command } catch {
        if ($_.Exception.Message -like "*$Expected*") { return }
        throw
    }
    throw "Expected rejection for $Expected."
}
$a = Join-Path $fixture 'Runner [A]'
$b = Join-Path $fixture 'Runner B\target\release'
$scriptFile = Join-Path $a 'scripts\vcos.luau'
$other = Join-Path $a 'mods\vcOS\data\personal.txt'
$manifestB = Join-Path $b 'vise-bundle.json'
$pluginB = Join-Path $b 'plugins\vcos-overlay.asi'
$backup = Join-Path $a 'mods\vcOS-runtime-backup\scripts\vcos.luau'
$roots = @($a, (Join-Path $fixture 'Runner B'))
foreach ($runner in @($a, $b)) {
    Write-FixtureFile (Join-Path $runner 'plugins\vise-luau.asi') 'fixture'

    Write-FixtureFile (Join-Path $runner 'vise-bundle.json') '{"version":"0.9.10"}'
}
Write-FixtureFile $scriptFile 'original'
Write-FixtureFile (Join-Path $a 'scripts\lib\world_nav.luau') 'fixture'
Assert-Refusal { & $install -TargetDirs $roots } 'world_nav'
Write-FixtureFile (Join-Path $b 'scripts\lib\world_nav.luau') 'fixture'
Write-FixtureFile $other 'personal'
Write-FixtureFile $manifestB '{"version":"0.9.9"}'
Assert-Refusal { & $install -TargetDirs $roots } 'too old'
Write-FixtureFile $manifestB '{"version":"0.9.10"}'
& $install -TargetDirs $roots -WhatIf
if ([IO.File]::ReadAllText($scriptFile) -ne 'original' -or (Test-Path -LiteralPath $backup)) {
    throw 'Preflight modified the first runner.'
}
# Simulate an in-use game entry. Earlier files may already have moved.
# The entry must survive and the saved manifest must still undo the batch.
$lock = [IO.File]::Open($scriptFile, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
try {
    Assert-Refusal { & $install -TargetDirs @($a) } 'Replace'
    if ([IO.File]::ReadAllText($scriptFile) -ne 'original') { throw 'Locked script changed.' }
} finally { $lock.Dispose() }
& $remove -TargetDirs @($a)
if ([IO.File]::ReadAllText($scriptFile) -ne 'original') { throw 'Interrupted rollback failed.' }
& $install -TargetDirs $roots
& $install -TargetDirs $roots
if (-not (Test-Path -LiteralPath $pluginB)) { throw 'Source checkout was not resolved.' }
$record = Join-Path $a 'mods\vcOS-runtime-backup\original.json'
$good = [IO.File]::ReadAllBytes($record)
Write-FixtureFile $record '{"scripts\\vcos.luau":"absent"}'
Assert-Refusal { & $install -TargetDirs $roots } 'original package'
Assert-Refusal { & $remove -TargetDirs $roots } 'original package'
[IO.File]::WriteAllBytes($record,$good)
foreach ($lib in 'vcos_operations','vcos_switchboard','vcos_network') {
    $source = Join-Path $Package "payload\scripts\lib\$lib.luau"
    $dest = Join-Path $b "scripts\lib\$lib.luau"
    if ((Get-FileHash -LiteralPath $source).Hash -ne (Get-FileHash -LiteralPath $dest).Hash) { throw "$lib mismatch." }
}
Write-FixtureFile $dest 'user edits'
Assert-Refusal { & $remove -TargetDirs $roots } 'local changes'
Assert-Refusal { & $install -TargetDirs $roots } 'local changes'
Copy-Item -LiteralPath $source -Destination $dest -Force
$expected = Join-Path $Package 'payload\scripts\vcos.luau'
if ((Get-FileHash -LiteralPath $expected).Hash -ne (Get-FileHash -LiteralPath $scriptFile).Hash) { throw 'Script mismatch.' }
Write-FixtureFile $scriptFile 'new changes'
Assert-Refusal { & $remove -TargetDirs $roots } 'local changes'
Assert-Refusal { & $install -TargetDirs $roots } 'local changes'
Copy-Item -LiteralPath $expected -Destination $scriptFile -Force
Write-FixtureFile $backup 'damaged'
Assert-Refusal { & $remove -TargetDirs $roots } 'checksum'
Write-FixtureFile $backup 'original'
& $remove -TargetDirs $roots -WhatIf
if (-not (Test-Path -LiteralPath $pluginB)) { throw 'Preview removed a file.' }
& $remove -TargetDirs $roots
if ((Test-Path -LiteralPath $pluginB) -or [IO.File]::ReadAllText($scriptFile) -ne 'original') { throw 'Restore failed.' }
if ([IO.File]::ReadAllText($other) -ne 'personal') { throw 'Foreign data changed.' }
foreach ($lib in 'vcos_operations','vcos_switchboard','vcos_network') {
    if (Test-Path -LiteralPath (Join-Path $b "scripts\lib\$lib.luau")) { throw "$lib survived rollback." }
}
if (Get-ChildItem -LiteralPath $fixture -Filter '*.tmp' -Recurse -File -Force) { throw 'Staging files leaked.' }
Write-Host "PASS vcOS install and rollback in $fixture"
