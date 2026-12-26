param(
    [AllowNull()]
    [AllowEmptyString()]
    [string]$AgentsHome = $null,

    [switch]$Force
)

$ErrorActionPreference = "Stop"
& (Join-Path $PSScriptRoot "install-skill-global.ps1") -Target "agents" -TargetHome $AgentsHome -Force:$Force