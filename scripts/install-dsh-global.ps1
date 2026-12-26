param(
    [AllowNull()]
    [AllowEmptyString()]
    [string]$DshHome = $null,

    [switch]$Force
)

$ErrorActionPreference = "Stop"
& (Join-Path $PSScriptRoot "install-skill-global.ps1") -Target "dsh" -TargetHome $DshHome -Force:$Force