# Restore the runtime recorded by install-vcos.ps1. Only allowlisted files are touched.
[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$VodkaDir = "",
    [string[]]$TargetDirs = @()
)
$ErrorActionPreference = 'Stop'
& (Join-Path $PSScriptRoot 'install-vcos.ps1') -Undo @PSBoundParameters
