# Build the Windows overlay without leaving local directories or a wall-clock
# linker timestamp in it. This script never changes the packaged plugin.
[CmdletBinding()]
param(
    [switch]$Offline,
    [switch]$Verify,
    [string]$TargetDir = $env:CARGO_TARGET_DIR
)
$ErrorActionPreference = 'Stop'
if (-not $TargetDir) { $TargetDir = Join-Path $PSScriptRoot 'target' }
$target = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($TargetDir)
$previous = $env:CARGO_ENCODED_RUSTFLAGS
Push-Location -LiteralPath $PSScriptRoot
try {
    $version = & rustc -vV
    if ($LASTEXITCODE -ne 0 -or $version -notcontains 'host: x86_64-pc-windows-msvc') {
        throw 'Build with the Windows x64 MSVC Rust toolchain.'
    }
    $cargoHome = if ($env:CARGO_HOME) { $env:CARGO_HOME } else { Join-Path $env:USERPROFILE '.cargo' }
    $rustupHome = if ($env:RUSTUP_HOME) { $env:RUSTUP_HOME } else { Join-Path $env:USERPROFILE '.rustup' }
    # The last matching prefix wins. Keep paths containing spaces in one argument.
    $env:CARGO_ENCODED_RUSTFLAGS = @(
        "--remap-path-prefix=$env:USERPROFILE=user"
        "--remap-path-prefix=$rustupHome=rustup"
        "--remap-path-prefix=$cargoHome=cargo"
        "--remap-path-prefix=$PSScriptRoot=vcOS"
        '-Clink-arg=/Brepro'
    ) -join [char]31
    $options = @('build', '--release', '--locked', '--target-dir', $target, '--message-format=json-render-diagnostics')
    if ($Offline) { $options += '--offline' }
    # Cargo can use a target-specific directory. Never compare a leftover
    # binary from a different target or a previous invocation.
    $built = @(& cargo @options | ForEach-Object {
        $message = $_ | ConvertFrom-Json
        if ($message.reason -eq 'compiler-artifact' -and $message.target.name -eq 'vcos_overlay') {
            $message.filenames | Where-Object { [IO.Path]::GetFileName($_) -eq 'vcos_overlay.dll' }
        }
    })
    if ($LASTEXITCODE -ne 0) { throw 'Overlay build failed.' }
    if ($built.Count -ne 1) { throw 'Expected one overlay DLL from Cargo.' }
    $dll = $built[0]
    $hash = (Get-FileHash -LiteralPath $dll -Algorithm SHA256).Hash
    Write-Host "$hash  $dll"
    if ($Verify) {
        $payload = Join-Path $PSScriptRoot '..\payload\plugins\vcos-overlay.asi'
        if ($hash -ne (Get-FileHash -LiteralPath $payload -Algorithm SHA256).Hash) {
            throw 'Overlay differs from the payload. Check the source, Rust toolchain, linker and SDK.'
        }
        Write-Host 'The overlay matches the packaged plugin.'
    }
} finally {
    $env:CARGO_ENCODED_RUSTFLAGS = $previous
    Pop-Location
}
