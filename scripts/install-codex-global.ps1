param(
    [AllowNull()]
    [AllowEmptyString()]
    [string]$CodexHome = $null,

    [switch]$Force
)

$ErrorActionPreference = "Stop"
& (Join-Path $PSScriptRoot "install-skill-global.ps1") -Target "codex" -TargetHome $CodexHome -Force:$Force