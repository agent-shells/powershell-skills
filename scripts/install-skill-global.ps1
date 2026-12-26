param(
    [Parameter(Mandatory = $true)]
    [ValidateSet("codex", "claude-code", "dsh", "agents")]
    [string]$Target,

    [AllowNull()]
    [AllowEmptyString()]
    [string]$TargetHome = $null,

    [switch]$Force
)

$ErrorActionPreference = "Stop"

$SkillName = "powershell-command-runner"
$InstallMarkerName = ".powershell-skills-install.json"
$RepoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot "..")).ProviderPath
$SourceCore = Join-Path $RepoRoot "core"

$TargetConfig = @{
    "codex" = @{
        EnvironmentVariable = "CODEX_HOME"
        DefaultDirectoryName = ".codex"
        AdapterDirectory = "codex"
        Mode = "codex-global-copy"
        HomeKey = "codex_home"
        ReferencePrefix = "core"
        SuccessNote = "Restart Codex or start a new session so the global skill index refreshes."
    }
    "claude-code" = @{
        EnvironmentVariable = "CLAUDE_HOME"
        DefaultDirectoryName = ".claude"
        AdapterDirectory = "claude-code"
        Mode = "claude-global-copy"
        HomeKey = "claude_home"
        ReferencePrefix = '${CLAUDE_SKILL_DIR}/core'
        SuccessNote = "Restart Claude Code or start a new session so the personal skill index refreshes."
    }
    "dsh" = @{
        EnvironmentVariable = "DSH_HOME"
        DefaultDirectoryName = ".dsh"
        AdapterDirectory = "dsh"
        Mode = "dsh-global-copy"
        HomeKey = "dsh_home"
        ReferencePrefix = "core"
        SuccessNote = "Start a new DSH session so the skill catalog refreshes."
    }
    "agents" = @{
        EnvironmentVariable = "AGENTS_HOME"
        DefaultDirectoryName = ".agents"
        AdapterDirectory = "agents"
        Mode = "agents-global-copy"
        HomeKey = "agents_home"
        ReferencePrefix = "core"
        SuccessNote = "Start a new agent session so the skill catalog refreshes."
    }
}

$config = $TargetConfig[$Target]
$SourceAdapter = Join-Path $RepoRoot "adapters\$($config.AdapterDirectory)\$SkillName"

function Write-JsonResult {
    param($Value, [int]$ExitCode)

    $Value | ConvertTo-Json -Depth 8 -Compress
    exit $ExitCode
}

function Get-DefaultHome {
    param([hashtable]$Config)

    $envValue = [Environment]::GetEnvironmentVariable($Config.EnvironmentVariable)
    if (-not [string]::IsNullOrWhiteSpace($envValue)) {
        return [IO.Path]::GetFullPath($envValue)
    }

    $userProfile = [Environment]::GetFolderPath("UserProfile")
    if ([string]::IsNullOrWhiteSpace($userProfile)) {
        $userProfile = $env:USERPROFILE
    }
    if ([string]::IsNullOrWhiteSpace($userProfile)) {
        throw "Unable to determine user profile for default $($Config.EnvironmentVariable) home"
    }

    return [IO.Path]::GetFullPath((Join-Path $userProfile $Config.DefaultDirectoryName))
}

function Test-PathUnder {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Root
    )

    $normalizedPath = [IO.Path]::GetFullPath($Path).TrimEnd('\')
    $normalizedRoot = [IO.Path]::GetFullPath($Root).TrimEnd('\')
    return ($normalizedPath.Equals($normalizedRoot, [StringComparison]::OrdinalIgnoreCase) -or $normalizedPath.StartsWith($normalizedRoot + "\", [StringComparison]::OrdinalIgnoreCase))
}

function Assert-RealDirectory {
    param([Parameter(Mandatory = $true)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path)) {
        return
    }

    $item = Get-Item -LiteralPath $Path -Force
    if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
        throw "Refusing to use reparse point directory: $Path"
    }
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
        throw "Path exists and is not a directory: $Path"
    }
}

function Assert-ManagedTargetOrEmpty {
    param(
        [Parameter(Mandatory = $true)][string]$TargetPath,
        [Parameter(Mandatory = $true)][string]$SkillsRoot
    )

    if (-not (Test-Path -LiteralPath $TargetPath)) {
        return
    }
    if (-not (Test-PathUnder -Path $TargetPath -Root $SkillsRoot)) {
        throw "Refusing to update target outside skills root: $TargetPath"
    }

    $item = Get-Item -LiteralPath $TargetPath -Force
    $isReparsePoint = (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0)
    $markerPath = Join-Path $TargetPath $InstallMarkerName
    $hasMarker = Test-Path -LiteralPath $markerPath -PathType Leaf

    if ($hasMarker) {
        return
    }
    if ($Force) {
        return
    }

    if ($isReparsePoint) {
        throw "Target exists as an unmanaged reparse point. Re-run with -Force only if you intend to replace it: $TargetPath"
    }

    throw "Target exists and is not managed by powershell-skills. Re-run with -Force only if you intend to replace it: $TargetPath"
}

function Remove-ExistingTarget {
    param(
        [Parameter(Mandatory = $true)][string]$TargetPath,
        [Parameter(Mandatory = $true)][string]$SkillsRoot
    )

    if (-not (Test-Path -LiteralPath $TargetPath)) {
        return
    }
    if (-not (Test-PathUnder -Path $TargetPath -Root $SkillsRoot)) {
        throw "Refusing to remove target outside skills root: $TargetPath"
    }

    Remove-Item -LiteralPath $TargetPath -Recurse -Force
}

if (-not (Test-Path -LiteralPath $SourceAdapter -PathType Container)) {
    Write-JsonResult @{
        status = "error"
        reason = "Source adapter not found"
        source = $SourceAdapter
    } 1
}

if (-not (Test-Path -LiteralPath $SourceCore -PathType Container)) {
    Write-JsonResult @{
        status = "error"
        reason = "Source core not found"
        source = $SourceCore
    } 1
}

$Staging = $null
try {
    if ([string]::IsNullOrWhiteSpace($TargetHome)) {
        $TargetHome = Get-DefaultHome -Config $config
    }
    else {
        $TargetHome = [IO.Path]::GetFullPath($TargetHome)
    }

    $SkillsRoot = Join-Path $TargetHome "skills"
    $TargetPath = Join-Path $SkillsRoot $SkillName
    $Staging = Join-Path $SkillsRoot (".staging-$SkillName-" + [guid]::NewGuid().ToString("N"))

    Assert-RealDirectory -Path $TargetHome
    New-Item -ItemType Directory -Path $TargetHome -Force | Out-Null
    Assert-RealDirectory -Path $TargetHome

    Assert-RealDirectory -Path $SkillsRoot
    New-Item -ItemType Directory -Path $SkillsRoot -Force | Out-Null
    Assert-RealDirectory -Path $SkillsRoot

    $resolvedSkillsRoot = (Resolve-Path -LiteralPath $SkillsRoot).ProviderPath
    if (-not (Test-PathUnder -Path $TargetPath -Root $resolvedSkillsRoot)) {
        throw "Resolved target escaped skills root: $TargetPath"
    }

    Assert-ManagedTargetOrEmpty -TargetPath $TargetPath -SkillsRoot $resolvedSkillsRoot

    New-Item -ItemType Directory -Path $Staging -Force | Out-Null
    foreach ($sourceItem in @(Get-ChildItem -LiteralPath $SourceAdapter -Force)) {
        Copy-Item -LiteralPath $sourceItem.FullName -Destination $Staging -Recurse -Force
    }
    Copy-Item -LiteralPath $SourceCore -Destination (Join-Path $Staging "core") -Recurse -Force

    # Runtimes resolve skill-relative resources against the installed skill
    # directory, so rewrite repo-layout references to skill-relative core paths.
    $skillPath = Join-Path $Staging "SKILL.md"
    $skillText = Get-Content -LiteralPath $skillPath -Raw
    $skillText = $skillText.Replace('../../../core', $config.ReferencePrefix)
    # Write without a BOM: strict SKILL.md parsers require the file to start
    # with '---', and a UTF-8 BOM makes them ignore the whole skill.
    [IO.File]::WriteAllText($skillPath, $skillText, (New-Object System.Text.UTF8Encoding($false)))

    $marker = @{
        product = "powershell-skills"
        skill = $SkillName
        mode = $config.Mode
        source_repo = $RepoRoot
        installed_at = (Get-Date).ToUniversalTime().ToString("o")
        note = "Generated by scripts/install-skill-global.ps1 (target: $Target). Re-run installer after git pull to update."
    }
    $marker | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $Staging $InstallMarkerName) -Encoding UTF8

    Remove-ExistingTarget -TargetPath $TargetPath -SkillsRoot $resolvedSkillsRoot
    Move-Item -LiteralPath $Staging -Destination $TargetPath

    $result = [ordered]@{
        status = "success"
        mode = $config.Mode
    }
    $result[$config.HomeKey] = $TargetHome
    $result["target"] = $TargetPath
    $result["source"] = $SourceAdapter
    $result["note"] = $config.SuccessNote
    Write-JsonResult $result 0
}
catch {
    if ($Staging -and (Test-Path -LiteralPath $Staging)) {
        Remove-Item -LiteralPath $Staging -Recurse -Force
    }
    Write-JsonResult @{
        status = "error"
        reason = $_.Exception.Message
    } 1
}