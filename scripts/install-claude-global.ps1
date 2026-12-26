param(
    [AllowNull()]
    [AllowEmptyString()]
    [string]$ClaudeHome = $null,

    [switch]$Force
)

$ErrorActionPreference = "Stop"
& (Join-Path $PSScriptRoot "install-skill-global.ps1") -Target "claude-code" -TargetHome $ClaudeHome -Force:$Force