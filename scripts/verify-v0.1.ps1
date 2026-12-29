param(
    [string]$PowerShellExe = "powershell.exe"
)

$ErrorActionPreference = "Stop"

$RepoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot "..")).ProviderPath
$PowerShellCommandInfo = Get-Command -Name $PowerShellExe -ErrorAction Stop
$ResolvedPowerShellExe = if ($PowerShellCommandInfo.Source) { [string]$PowerShellCommandInfo.Source } else { [string]$PowerShellCommandInfo.Definition }
if ([string]::IsNullOrWhiteSpace($ResolvedPowerShellExe)) {
    $ResolvedPowerShellExe = $PowerShellExe
}

function Join-RepoPath {
    param([Parameter(Mandatory = $true)][string]$RelativePath)
    Join-Path $RepoRoot $RelativePath
}

function Assert-True {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) {
        throw $Message
    }
}

function Assert-RequiredPath {
    param(
        [Parameter(Mandatory = $true)][string]$RelativePath,
        [Parameter(Mandatory = $true)][string]$PathType
    )

    $path = Join-RepoPath $RelativePath
    Assert-True (Test-Path -LiteralPath $path -PathType $PathType) "Missing required $PathType path: $RelativePath"
}

function ConvertTo-WindowsArgument {
    param([AllowNull()][string]$Value)

    if ($null -eq $Value) { $Value = "" }
    if ($Value.Length -eq 0) { return '""' }
    if ($Value -notmatch '[\s"]') { return $Value }

    $builder = New-Object System.Text.StringBuilder
    [void]$builder.Append('"')
    $backslashCount = 0

    foreach ($ch in $Value.ToCharArray()) {
        if ($ch -eq '\') {
            $backslashCount++
            continue
        }

        if ($ch -eq '"') {
            if ($backslashCount -gt 0) {
                [void]$builder.Append("\" * ($backslashCount * 2))
                $backslashCount = 0
            }
            [void]$builder.Append('\"')
            continue
        }

        if ($backslashCount -gt 0) {
            [void]$builder.Append("\" * $backslashCount)
            $backslashCount = 0
        }
        [void]$builder.Append($ch)
    }

    if ($backslashCount -gt 0) {
        [void]$builder.Append("\" * ($backslashCount * 2))
    }
    [void]$builder.Append('"')
    return $builder.ToString()
}

function Join-ProcessArguments {
    param([string[]]$Arguments)

    $quoted = @()
    foreach ($argument in $Arguments) {
        $quoted += ConvertTo-WindowsArgument -Value $argument
    }
    return ($quoted -join " ")
}

function Invoke-ProcessCapture {
    param(
        [Parameter(Mandatory = $true)][string]$FileName,
        [string[]]$Arguments = @(),
        [AllowNull()][string]$WorkingDirectory = $null
    )

    $startInfo = New-Object System.Diagnostics.ProcessStartInfo
    $startInfo.FileName = $FileName
    $startInfo.Arguments = Join-ProcessArguments -Arguments $Arguments
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    $startInfo.StandardOutputEncoding = [System.Text.Encoding]::UTF8
    $startInfo.StandardErrorEncoding = [System.Text.Encoding]::UTF8
    $startInfo.UseShellExecute = $false
    $startInfo.CreateNoWindow = $true
    if (-not [string]::IsNullOrWhiteSpace($WorkingDirectory)) {
        $startInfo.WorkingDirectory = $WorkingDirectory
    }

    $process = [System.Diagnostics.Process]::Start($startInfo)
    $stdoutTask = $process.StandardOutput.ReadToEndAsync()
    $stderrTask = $process.StandardError.ReadToEndAsync()
    $process.WaitForExit()
    $stdout = $stdoutTask.Result
    $stderr = $stderrTask.Result
    $exitCode = $process.ExitCode
    $process.Dispose()

    return [pscustomobject]@{
        ExitCode = $exitCode
        Stdout = $stdout
        Stderr = $stderr
    }
}

function Normalize-PathForCompare {
    param([Parameter(Mandatory = $true)][string]$Path)

    $normalized = $Path.Trim()
    if ($normalized.StartsWith("\??\")) {
        $normalized = $normalized.Substring(4)
    }
    if ($normalized.StartsWith("\\?\")) {
        $normalized = $normalized.Substring(4)
    }
    return [IO.Path]::GetFullPath($normalized).TrimEnd('\')
}

function Get-ReparsePointTarget {
    param([Parameter(Mandatory = $true)][string]$Path)

    $item = Get-Item -LiteralPath $Path -Force
    $targetProperty = $item.PSObject.Properties["Target"]
    if ($targetProperty -and $targetProperty.Value) {
        $targetValues = @($targetProperty.Value)
        if ($targetValues.Count -gt 0 -and -not [string]::IsNullOrWhiteSpace([string]$targetValues[0])) {
            return [string]$targetValues[0]
        }
    }

    $fsutilResult = Invoke-ProcessCapture -FileName "fsutil.exe" -Arguments @("reparsepoint", "query", $Path)
    if ($fsutilResult.ExitCode -ne 0) {
        throw "Unable to query reparse point target for $Path. stdout=[$($fsutilResult.Stdout)] stderr=[$($fsutilResult.Stderr)]"
    }

    $fsutilText = ($fsutilResult.Stdout + "`n" + $fsutilResult.Stderr)
    $printNameMatch = [regex]::Match($fsutilText, "(?m)^\s*Print Name:\s*(.+?)\s*$")
    if ($printNameMatch.Success) {
        return $printNameMatch.Groups[1].Value
    }

    $substituteNameMatch = [regex]::Match($fsutilText, "(?m)^\s*Substitute Name:\s*(.+?)\s*$")
    if ($substituteNameMatch.Success) {
        return $substituteNameMatch.Groups[1].Value
    }

    throw "Unable to parse reparse point target for $Path. Output: $fsutilText"
}

function Invoke-InstallJson {
    param(
        [Parameter(Mandatory = $true)][string]$InstallScript,
        [Parameter(Mandatory = $true)][string]$WorkingDirectory
    )

    $result = Invoke-ProcessCapture -FileName $ResolvedPowerShellExe -Arguments @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $InstallScript) -WorkingDirectory $WorkingDirectory
    if ($result.ExitCode -ne 0) {
        throw "Install script failed with exit code $($result.ExitCode).`nSTDOUT:`n$($result.Stdout)`nSTDERR:`n$($result.Stderr)"
    }

    $jsonText = $result.Stdout.Trim()
    if ([string]::IsNullOrWhiteSpace($jsonText)) {
        throw "Install script produced no JSON output"
    }

    try {
        $data = $jsonText | ConvertFrom-Json
    }
    catch {
        throw "Install script produced invalid JSON: $jsonText"
    }

    Assert-True ($data.status -eq "success") "Install script JSON status was not success: $jsonText"
    return $data
}

function Test-IsolatedInstall {
    $tempRoot = Join-Path ([IO.Path]::GetTempPath()) ("powershell-skills-verify-" + [guid]::NewGuid().ToString("N"))
    $tempTarget = Join-Path $tempRoot ".agents\skills\powershell-command-runner"

    try {
        New-Item -ItemType Directory -Path (Join-Path $tempRoot "scripts") -Force | Out-Null
        New-Item -ItemType Directory -Path (Join-Path $tempRoot "adapters\codex") -Force | Out-Null

        Copy-Item -LiteralPath (Join-RepoPath "scripts\install-codex-local.ps1") -Destination (Join-Path $tempRoot "scripts\install-codex-local.ps1")
        Copy-Item -LiteralPath (Join-RepoPath "adapters\codex\powershell-command-runner") -Destination (Join-Path $tempRoot "adapters\codex\powershell-command-runner") -Recurse
        Copy-Item -LiteralPath (Join-RepoPath "core") -Destination (Join-Path $tempRoot "core") -Recurse

        $installScript = Join-Path $tempRoot "scripts\install-codex-local.ps1"
        [void](Invoke-InstallJson -InstallScript $installScript -WorkingDirectory $tempRoot)
        [void](Invoke-InstallJson -InstallScript $installScript -WorkingDirectory $tempRoot)

        Assert-True (Test-Path -LiteralPath $tempTarget -PathType Container) "Temp repo install target was not created: $tempTarget"
        $targetItem = Get-Item -LiteralPath $tempTarget -Force
        Assert-True (($targetItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) "Temp repo install target is not a reparse point: $tempTarget"
        Assert-True (Test-Path -LiteralPath (Join-Path $tempTarget "SKILL.md") -PathType Leaf) "Temp repo install target SKILL.md does not resolve: $tempTarget"

        $actualTarget = Normalize-PathForCompare -Path (Get-ReparsePointTarget -Path $tempTarget)
        $expectedTarget = Normalize-PathForCompare -Path (Resolve-Path -LiteralPath (Join-Path $tempRoot "adapters\codex\powershell-command-runner")).ProviderPath
        Assert-True ($actualTarget.Equals($expectedTarget, [StringComparison]::OrdinalIgnoreCase)) "Temp repo install target mismatch. Expected=[$expectedTarget] Actual=[$actualTarget]"
    }
    finally {
        if (Test-Path -LiteralPath $tempTarget) {
            $tempTargetItem = Get-Item -LiteralPath $tempTarget -Force
            if (($tempTargetItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
                [IO.Directory]::Delete($tempTarget)
            }
        }
        if (Test-Path -LiteralPath $tempRoot) {
            Remove-Item -LiteralPath $tempRoot -Recurse -Force
        }
    }
}

function Test-IsolatedGlobalInstall {
    $tempRepo = Join-Path ([IO.Path]::GetTempPath()) ("powershell-skills-global-repo-" + [guid]::NewGuid().ToString("N"))
    $tempCodexHome = Join-Path ([IO.Path]::GetTempPath()) ("powershell-skills-codex-home-" + [guid]::NewGuid().ToString("N"))
    $tempTarget = Join-Path $tempCodexHome "skills\powershell-command-runner"

    try {
        New-Item -ItemType Directory -Path (Join-Path $tempRepo "scripts") -Force | Out-Null
        New-Item -ItemType Directory -Path (Join-Path $tempRepo "adapters\codex") -Force | Out-Null

        Copy-Item -LiteralPath (Join-RepoPath "scripts\install-codex-global.ps1") -Destination (Join-Path $tempRepo "scripts\install-codex-global.ps1")
        Copy-Item -LiteralPath (Join-RepoPath "scripts\install-skill-global.ps1") -Destination (Join-Path $tempRepo "scripts\install-skill-global.ps1")
        Copy-Item -LiteralPath (Join-RepoPath "adapters\codex\powershell-command-runner") -Destination (Join-Path $tempRepo "adapters\codex\powershell-command-runner") -Recurse
        Copy-Item -LiteralPath (Join-RepoPath "core") -Destination (Join-Path $tempRepo "core") -Recurse

        $installScript = Join-Path $tempRepo "scripts\install-codex-global.ps1"
        $firstResult = Invoke-ProcessCapture -FileName $ResolvedPowerShellExe -Arguments @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $installScript, "-CodexHome", $tempCodexHome) -WorkingDirectory $tempRepo
        if ($firstResult.ExitCode -ne 0) {
            throw "Global install script failed with exit code $($firstResult.ExitCode).`nSTDOUT:`n$($firstResult.Stdout)`nSTDERR:`n$($firstResult.Stderr)"
        }

        Assert-True (Test-Path -LiteralPath $tempTarget -PathType Container) "Global install target was not created: $tempTarget"
        Assert-True (Test-Path -LiteralPath (Join-Path $tempTarget "SKILL.md") -PathType Leaf) "Global install SKILL.md is missing"
        Assert-True (Test-Path -LiteralPath (Join-Path $tempTarget "agents\openai.yaml") -PathType Leaf) "Global install openai.yaml is missing"
        Assert-True (Test-Path -LiteralPath (Join-Path $tempTarget "core\execution-contract.md") -PathType Leaf) "Global install core contract is missing"
        Assert-True (Test-Path -LiteralPath (Join-Path $tempTarget ".powershell-skills-install.json") -PathType Leaf) "Global install marker is missing"

        $globalSkillText = Get-Content -LiteralPath (Join-Path $tempTarget "SKILL.md") -Raw
        Assert-True ($globalSkillText.Contains("core/execution-contract.md")) "Global install SKILL.md should reference bundled core"
        Assert-True (-not $globalSkillText.Contains("../../../core")) "Global install SKILL.md must not keep repo-local core references"

        $secondResult = Invoke-ProcessCapture -FileName $ResolvedPowerShellExe -Arguments @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $installScript, "-CodexHome", $tempCodexHome) -WorkingDirectory $tempRepo
        if ($secondResult.ExitCode -ne 0) {
            throw "Global install script must be idempotent for managed targets.`nSTDOUT:`n$($secondResult.Stdout)`nSTDERR:`n$($secondResult.Stderr)"
        }
    }
    finally {
        if (Test-Path -LiteralPath $tempCodexHome) {
            Remove-Item -LiteralPath $tempCodexHome -Recurse -Force
        }
        if (Test-Path -LiteralPath $tempRepo) {
            Remove-Item -LiteralPath $tempRepo -Recurse -Force
        }
    }
}

function Test-IsolatedClaudeGlobalInstall {
    $tempRepo = Join-Path ([IO.Path]::GetTempPath()) ("powershell-skills-claude-repo-" + [guid]::NewGuid().ToString("N"))
    $tempClaudeHome = Join-Path ([IO.Path]::GetTempPath()) ("powershell-skills-claude-home-" + [guid]::NewGuid().ToString("N"))
    $tempTarget = Join-Path $tempClaudeHome "skills\powershell-command-runner"

    try {
        New-Item -ItemType Directory -Path (Join-Path $tempRepo "scripts") -Force | Out-Null
        New-Item -ItemType Directory -Path (Join-Path $tempRepo "adapters\claude-code") -Force | Out-Null

        Copy-Item -LiteralPath (Join-RepoPath "scripts\install-claude-global.ps1") -Destination (Join-Path $tempRepo "scripts\install-claude-global.ps1")
        Copy-Item -LiteralPath (Join-RepoPath "scripts\install-skill-global.ps1") -Destination (Join-Path $tempRepo "scripts\install-skill-global.ps1")
        Copy-Item -LiteralPath (Join-RepoPath "adapters\claude-code\powershell-command-runner") -Destination (Join-Path $tempRepo "adapters\claude-code\powershell-command-runner") -Recurse
        Copy-Item -LiteralPath (Join-RepoPath "core") -Destination (Join-Path $tempRepo "core") -Recurse

        $installScript = Join-Path $tempRepo "scripts\install-claude-global.ps1"
        $firstResult = Invoke-ProcessCapture -FileName $ResolvedPowerShellExe -Arguments @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $installScript, "-ClaudeHome", $tempClaudeHome) -WorkingDirectory $tempRepo
        if ($firstResult.ExitCode -ne 0) {
            throw "Claude global install script failed with exit code $($firstResult.ExitCode).`nSTDOUT:`n$($firstResult.Stdout)`nSTDERR:`n$($firstResult.Stderr)"
        }

        Assert-True (Test-Path -LiteralPath $tempTarget -PathType Container) "Claude global install target was not created: $tempTarget"
        Assert-True (Test-Path -LiteralPath (Join-Path $tempTarget "SKILL.md") -PathType Leaf) "Claude global install SKILL.md is missing"
        Assert-True (Test-Path -LiteralPath (Join-Path $tempTarget "core\execution-contract.md") -PathType Leaf) "Claude global install core contract is missing"
        Assert-True (Test-Path -LiteralPath (Join-Path $tempTarget ".powershell-skills-install.json") -PathType Leaf) "Claude global install marker is missing"

        $globalSkillText = Get-Content -LiteralPath (Join-Path $tempTarget "SKILL.md") -Raw
        Assert-True ($globalSkillText.Contains('$' + '{CLAUDE_SKILL_DIR}/core/execution-contract.md')) "Claude global install SKILL.md should reference bundled core through CLAUDE_SKILL_DIR"
        Assert-True (-not $globalSkillText.Contains("../../../core")) "Claude global install SKILL.md must not keep repo-local core references"

        $secondResult = Invoke-ProcessCapture -FileName $ResolvedPowerShellExe -Arguments @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $installScript, "-ClaudeHome", $tempClaudeHome) -WorkingDirectory $tempRepo
        if ($secondResult.ExitCode -ne 0) {
            throw "Claude global install script must be idempotent for managed targets.`nSTDOUT:`n$($secondResult.Stdout)`nSTDERR:`n$($secondResult.Stderr)"
        }
    }
    finally {
        if (Test-Path -LiteralPath $tempClaudeHome) {
            Remove-Item -LiteralPath $tempClaudeHome -Recurse -Force
        }
        if (Test-Path -LiteralPath $tempRepo) {
            Remove-Item -LiteralPath $tempRepo -Recurse -Force
        }
    }
}

function Test-IsolatedDshGlobalInstall {
    $tempRepo = Join-Path ([IO.Path]::GetTempPath()) ("powershell-skills-dsh-repo-" + [guid]::NewGuid().ToString("N"))
    $tempDshHome = Join-Path ([IO.Path]::GetTempPath()) ("powershell-skills-dsh-home-" + [guid]::NewGuid().ToString("N"))
    $tempTarget = Join-Path $tempDshHome "skills\powershell-command-runner"

    try {
        New-Item -ItemType Directory -Path (Join-Path $tempRepo "scripts") -Force | Out-Null
        New-Item -ItemType Directory -Path (Join-Path $tempRepo "adapters\dsh") -Force | Out-Null

        Copy-Item -LiteralPath (Join-RepoPath "scripts\install-dsh-global.ps1") -Destination (Join-Path $tempRepo "scripts\install-dsh-global.ps1")
        Copy-Item -LiteralPath (Join-RepoPath "scripts\install-skill-global.ps1") -Destination (Join-Path $tempRepo "scripts\install-skill-global.ps1")
        Copy-Item -LiteralPath (Join-RepoPath "adapters\dsh\powershell-command-runner") -Destination (Join-Path $tempRepo "adapters\dsh\powershell-command-runner") -Recurse
        Copy-Item -LiteralPath (Join-RepoPath "core") -Destination (Join-Path $tempRepo "core") -Recurse

        $installScript = Join-Path $tempRepo "scripts\install-dsh-global.ps1"
        $firstResult = Invoke-ProcessCapture -FileName $ResolvedPowerShellExe -Arguments @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $installScript, "-DshHome", $tempDshHome) -WorkingDirectory $tempRepo
        if ($firstResult.ExitCode -ne 0) {
            throw "DSH global install script failed with exit code $($firstResult.ExitCode).`nSTDOUT:`n$($firstResult.Stdout)`nSTDERR:`n$($firstResult.Stderr)"
        }

        Assert-True (Test-Path -LiteralPath $tempTarget -PathType Container) "DSH global install target was not created: $tempTarget"
        Assert-True (Test-Path -LiteralPath (Join-Path $tempTarget "SKILL.md") -PathType Leaf) "DSH global install SKILL.md is missing"
        Assert-True (Test-Path -LiteralPath (Join-Path $tempTarget "core\execution-contract.md") -PathType Leaf) "DSH global install core contract is missing"
        Assert-True (Test-Path -LiteralPath (Join-Path $tempTarget ".powershell-skills-install.json") -PathType Leaf) "DSH global install marker is missing"

        $dshSkillBytes = [IO.File]::ReadAllBytes((Join-Path $tempTarget "SKILL.md"))
        $hasBom = ($dshSkillBytes.Length -ge 3 -and $dshSkillBytes[0] -eq 0xEF -and $dshSkillBytes[1] -eq 0xBB -and $dshSkillBytes[2] -eq 0xBF)
        Assert-True (-not $hasBom) "DSH global install SKILL.md must not start with a UTF-8 BOM; DSH ignores frontmatter behind a BOM"

        $globalSkillText = Get-Content -LiteralPath (Join-Path $tempTarget "SKILL.md") -Raw
        Assert-True ($globalSkillText.Contains('core/execution-contract.md')) "DSH global install SKILL.md should reference bundled core through skill-relative paths"
        Assert-True (-not $globalSkillText.Contains("../../../core")) "DSH global install SKILL.md must not keep repo-local core references"

        $secondResult = Invoke-ProcessCapture -FileName $ResolvedPowerShellExe -Arguments @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $installScript, "-DshHome", $tempDshHome) -WorkingDirectory $tempRepo
        if ($secondResult.ExitCode -ne 0) {
            throw "DSH global install script must be idempotent for managed targets.`nSTDOUT:`n$($secondResult.Stdout)`nSTDERR:`n$($secondResult.Stderr)"
        }
    }
    finally {
        if (Test-Path -LiteralPath $tempDshHome) {
            Remove-Item -LiteralPath $tempDshHome -Recurse -Force
        }
        if (Test-Path -LiteralPath $tempRepo) {
            Remove-Item -LiteralPath $tempRepo -Recurse -Force
        }
    }
}

function Test-IsolatedAgentsGlobalInstall {
    $tempRepo = Join-Path ([IO.Path]::GetTempPath()) ("powershell-skills-agents-repo-" + [guid]::NewGuid().ToString("N"))
    $tempAgentsHome = Join-Path ([IO.Path]::GetTempPath()) ("powershell-skills-agents-home-" + [guid]::NewGuid().ToString("N"))
    $tempTarget = Join-Path $tempAgentsHome "skills\powershell-command-runner"

    try {
        New-Item -ItemType Directory -Path (Join-Path $tempRepo "scripts") -Force | Out-Null
        New-Item -ItemType Directory -Path (Join-Path $tempRepo "adapters\agents") -Force | Out-Null

        Copy-Item -LiteralPath (Join-RepoPath "scripts\install-agents-global.ps1") -Destination (Join-Path $tempRepo "scripts\install-agents-global.ps1")
        Copy-Item -LiteralPath (Join-RepoPath "scripts\install-skill-global.ps1") -Destination (Join-Path $tempRepo "scripts\install-skill-global.ps1")
        Copy-Item -LiteralPath (Join-RepoPath "adapters\agents\powershell-command-runner") -Destination (Join-Path $tempRepo "adapters\agents\powershell-command-runner") -Recurse
        Copy-Item -LiteralPath (Join-RepoPath "core") -Destination (Join-Path $tempRepo "core") -Recurse

        $installScript = Join-Path $tempRepo "scripts\install-agents-global.ps1"
        $firstResult = Invoke-ProcessCapture -FileName $ResolvedPowerShellExe -Arguments @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $installScript, "-AgentsHome", $tempAgentsHome) -WorkingDirectory $tempRepo
        if ($firstResult.ExitCode -ne 0) {
            throw "Agents global install script failed with exit code $($firstResult.ExitCode).`nSTDOUT:`n$($firstResult.Stdout)`nSTDERR:`n$($firstResult.Stderr)"
        }

        Assert-True (Test-Path -LiteralPath $tempTarget -PathType Container) "Agents global install target was not created: $tempTarget"
        Assert-True (Test-Path -LiteralPath (Join-Path $tempTarget "SKILL.md") -PathType Leaf) "Agents global install SKILL.md is missing"
        Assert-True (Test-Path -LiteralPath (Join-Path $tempTarget "core\execution-contract.md") -PathType Leaf) "Agents global install core contract is missing"
        Assert-True (Test-Path -LiteralPath (Join-Path $tempTarget ".powershell-skills-install.json") -PathType Leaf) "Agents global install marker is missing"

        $agentsSkillBytes = [IO.File]::ReadAllBytes((Join-Path $tempTarget "SKILL.md"))
        $hasBom = ($agentsSkillBytes.Length -ge 3 -and $agentsSkillBytes[0] -eq 0xEF -and $agentsSkillBytes[1] -eq 0xBB -and $agentsSkillBytes[2] -eq 0xBF)
        Assert-True (-not $hasBom) "Agents global install SKILL.md must not start with a UTF-8 BOM"

        $globalSkillText = Get-Content -LiteralPath (Join-Path $tempTarget "SKILL.md") -Raw
        Assert-True ($globalSkillText.Contains('core/execution-contract.md')) "Agents global install SKILL.md should reference bundled core through skill-relative paths"
        Assert-True (-not $globalSkillText.Contains("../../../core")) "Agents global install SKILL.md must not keep repo-local core references"

        $secondResult = Invoke-ProcessCapture -FileName $ResolvedPowerShellExe -Arguments @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $installScript, "-AgentsHome", $tempAgentsHome) -WorkingDirectory $tempRepo
        if ($secondResult.ExitCode -ne 0) {
            throw "Agents global install script must be idempotent for managed targets.`nSTDOUT:`n$($secondResult.Stdout)`nSTDERR:`n$($secondResult.Stderr)"
        }
    }
    finally {
        if (Test-Path -LiteralPath $tempAgentsHome) {
            Remove-Item -LiteralPath $tempAgentsHome -Recurse -Force
        }
        if (Test-Path -LiteralPath $tempRepo) {
            Remove-Item -LiteralPath $tempRepo -Recurse -Force
        }
    }
}

$repositoryRequiredFiles = @(
    ".github\workflows\ci.yml",
    "CONTRIBUTING.md",
    "SECURITY.md",
    "package.json",
    "pi-desktop\manifest.json",
    "pi-desktop\main.js",
    "pi-desktop\README.md",
    "scripts\build-pi-desktop-plugin.cjs",
    "scripts\validate-manifests.cjs",
    "scripts\sync-version-pins.ps1",
    "tests\npm-cli-smoke.cjs",
    "tests\package-smoke.cjs",
    "templates\adapter\SKILL.template.md",
    "templates\adapter\adapters.json"
)

foreach ($relativePath in $repositoryRequiredFiles) {
    Assert-RequiredPath -RelativePath $relativePath -PathType Leaf
}

Assert-RequiredPath -RelativePath "scripts\package-manifest.json" -PathType Leaf
$packageManifest = Get-Content -LiteralPath (Join-RepoPath "scripts\package-manifest.json") -Raw | ConvertFrom-Json
Assert-True ($packageManifest.requiredFiles.Count -ge 20) "scripts/package-manifest.json must list required package files"
foreach ($relativePath in $packageManifest.requiredFiles) {
    Assert-RequiredPath -RelativePath ([string]$relativePath).Replace("/", "\") -PathType Leaf
}

$readmeText = Get-Content -LiteralPath (Join-RepoPath "README.md") -Raw
$requiredReadmeMarkers = @(
    "# powershell-skills",
    "## Features",
    "## Installation",
    "## Triggering",
    "## Compatibility",
    "## Verification",
    "## Contributing and Security",
    "## Current Limits"
)

foreach ($marker in $requiredReadmeMarkers) {
    Assert-True ($readmeText.Contains($marker)) "README.md is missing required section marker: $marker"
}

Assert-True ($readmeText.Contains("PowerShell 5.1")) "README.md must describe PowerShell 5.1 compatibility"
Assert-True ($readmeText.Contains("PowerShell 7")) "README.md must describe PowerShell 7 compatibility"
Assert-True ($readmeText.Contains("Claude Code")) "README.md must describe Claude Code compatibility"
Assert-True ($readmeText.Contains("Add-AgentLesson.ps1")) "README.md must document the local experience pack"
Assert-True ($readmeText.Contains("docs/releases/README.md")) "README.md must link the release notes index"
Assert-True ($readmeText.Contains("docs/releases/v0.10.1.md")) "README.md must link the latest release notes"
Assert-True ($readmeText.Contains("docs/windows-failures.md")) "README.md must link the Windows failure table"
Assert-True ($readmeText.Contains("docs/releasing.md")) "README.md must link the release policy"
Assert-True ((Get-Content -LiteralPath (Join-RepoPath "README.md")).Count -le 170) "README.md should stay concise; move detail into docs/"
$readmeZhText = Get-Content -LiteralPath (Join-RepoPath "README.zh.md") -Raw
Assert-True ($readmeZhText.Contains("docs/releases/README.md")) "README.zh.md must link the release notes index"
Assert-True ($readmeZhText.Contains("docs/releases/v0.10.1.md")) "README.zh.md must link the latest release notes"
Assert-True ($readmeZhText.Contains("docs/windows-failures.md")) "README.zh.md must link the Windows failure table"
Assert-True ($readmeZhText.Contains("docs/releasing.md")) "README.zh.md must link the release policy"
Assert-True ($readmeZhText.Contains("Add-AgentLesson.ps1")) "README.zh.md must document the local experience pack"
Assert-True ((Get-Content -LiteralPath (Join-RepoPath "README.zh.md")).Count -le 170) "README.zh.md should stay concise; move detail into docs/"
Assert-True ($readmeText.Contains("docs/compatibility.md")) "README.md must link compatibility docs"
Assert-True ($readmeText.Contains("docs/adapters.md")) "README.md must link adapter docs"
Assert-True ($readmeText.Contains("docs/field-tests/README.md")) "README.md must link field tests"
Assert-True ($readmeText.Contains("powershell-skills doctor")) "README.md must describe doctor UX"
Assert-True ($readmeText.Contains("powershell-skills update")) "README.md must describe update UX"
Assert-True ($readmeText.Contains("Invoke-AgentPowerShell.ps1")) "README.md must describe the read-only PowerShell helper"

$releasesIndexText = Get-Content -LiteralPath (Join-RepoPath "docs\releases\README.md") -Raw
$releaseNoteFiles = @(Get-ChildItem -LiteralPath (Join-RepoPath "docs\releases") -Filter "v*.md" -File | Sort-Object Name)
Assert-True ($releaseNoteFiles.Count -ge 15) "Expected release note files under docs/releases/"
foreach ($releaseNoteFile in $releaseNoteFiles) {
    Assert-True ($releasesIndexText.Contains($releaseNoteFile.Name)) "docs/releases/README.md must link $($releaseNoteFile.Name)"
}
Assert-RequiredPath -RelativePath "docs\releases\v0.10.1.md" -PathType Leaf

$licenseText = Get-Content -LiteralPath (Join-RepoPath "LICENSE") -Raw
Assert-True ($licenseText.Contains("MIT License")) "LICENSE must use the expected MIT license text"

$contributingText = Get-Content -LiteralPath (Join-RepoPath "CONTRIBUTING.md") -Raw
Assert-True ($contributingText.Contains("Do not submit")) "CONTRIBUTING.md must include sanitized contribution rules"
Assert-True ($contributingText.Contains("Do not add telemetry")) "CONTRIBUTING.md must forbid telemetry or upload additions"

$securityText = Get-Content -LiteralPath (Join-RepoPath "SECURITY.md") -Raw
Assert-True ($securityText.Contains("Reporting a Vulnerability")) "SECURITY.md must include reporting guidance"
Assert-True ($securityText.Contains("automatic failure upload")) "SECURITY.md must preserve no-upload boundary"

$packageText = Get-Content -LiteralPath (Join-RepoPath "package.json") -Raw
$packageJson = $packageText | ConvertFrom-Json
Assert-True ($packageJson.name -eq "@agent-shells/powershell-skills") "package.json must use the expected npm package name"
Assert-True (-not [string]::IsNullOrWhiteSpace([string]$packageJson.bin."powershell-skills")) "package.json must expose powershell-skills bin"
Assert-True (-not [string]::IsNullOrWhiteSpace([string]$packageJson.scripts.test)) "package.json must define npm test"
Assert-True ($packageJson.keywords -contains "dsh-plugin") "package.json must keep the dsh-plugin keyword"
Assert-True ($packageJson.keywords -contains "pi-package") "package.json must keep the pi-package keyword"
$dshPatchPath = [string]$packageJson.dsh.bundle.patch
Assert-True (-not [string]::IsNullOrWhiteSpace($dshPatchPath) -and (Test-Path -LiteralPath (Join-RepoPath $dshPatchPath) -PathType Leaf)) "package.json dsh.bundle.patch must exist"

$pinnedFiles = @("README.md", "README.zh.md", "docs\adapters.md")
foreach ($pinnedFile in $pinnedFiles) {
    $pinnedText = Get-Content -LiteralPath (Join-RepoPath $pinnedFile) -Raw
    foreach ($match in [regex]::Matches($pinnedText, '@agent-shells/powershell-skills@(\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?)')) {
        Assert-True ($match.Groups[1].Value -eq [string]$packageJson.version) "Version pin $($match.Value) in $pinnedFile must match package.json version $($packageJson.version)"
    }
    foreach ($match in [regex]::Matches($pinnedText, 'github:agent-shells/powershell-skills#v(\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?)')) {
        Assert-True ($match.Groups[1].Value -eq [string]$packageJson.version) "GitHub tag pin $($match.Value) in $pinnedFile must match package.json version $($packageJson.version)"
    }
}

$cliText = Get-Content -LiteralPath (Join-RepoPath "bin\powershell-skills.cjs") -Raw
Assert-True ($cliText.Contains("powershell-skills doctor")) "CLI must include doctor usage"
Assert-True ($cliText.Contains("powershell-skills update")) "CLI must include update usage"

$experienceScripts = @(
    "core\scripts\AgentExperience.Common.ps1",
    "core\scripts\Add-AgentLesson.ps1",
    "core\scripts\Get-AgentExperience.ps1",
    "core\scripts\Get-AgentExperienceReport.ps1",
    "core\scripts\Optimize-AgentExperience.ps1",
    "core\scripts\Export-AgentExperience.ps1"
)
$networkMarkers = @("Invoke-WebRequest", "Invoke-RestMethod", "System.Net", "Net.WebClient", "HttpClient", "Start-BitsTransfer", "curl.exe", "bitsadmin")
foreach ($experienceScript in $experienceScripts) {
    $experienceText = Get-Content -LiteralPath (Join-RepoPath $experienceScript) -Raw
    foreach ($networkMarker in $networkMarkers) {
        Assert-True (-not $experienceText.Contains($networkMarker)) "Experience script $experienceScript must not reference network APIs: $networkMarker"
    }
}

foreach ($adapterFile in @(
    "adapters\codex\powershell-command-runner\SKILL.md",
    "adapters\claude-code\powershell-command-runner\SKILL.md",
    "adapters\dsh\powershell-command-runner\SKILL.md",
    "adapters\agents\powershell-command-runner\SKILL.md",
    "adapters\pi-desktop\powershell-command-runner\SKILL.md"
)) {
    $adapterText = Get-Content -LiteralPath (Join-RepoPath $adapterFile) -Raw
    Assert-True ($adapterText.Contains("## Local Experience (Agent-Maintained)")) "$adapterFile must document the agent-maintained local experience loop"
    Assert-True ($adapterText.Contains("Add-AgentLesson.ps1")) "$adapterFile must route to Add-AgentLesson.ps1"
    Assert-True ($adapterText.Contains("Get-AgentExperience.ps1")) "$adapterFile must route to Get-AgentExperience.ps1"
}

$experienceCommonText = Get-Content -LiteralPath (Join-RepoPath "core\scripts\AgentExperience.Common.ps1") -Raw
$categoryBlockMatch = [regex]::Match($experienceCommonText, '\$script:AgentExperienceCategories\s*=\s*@\((?<body>[\s\S]*?)\)')
Assert-True $categoryBlockMatch.Success "AgentExperience.Common.ps1 must declare AgentExperienceCategories"
$knownExperienceCategories = @([regex]::Matches($categoryBlockMatch.Groups["body"].Value, '"([a-z-]+)"') | ForEach-Object { $_.Groups[1].Value })
Assert-True ($knownExperienceCategories.Count -ge 10) "AgentExperienceCategories must list the known failure categories"
$classifierText = Get-Content -LiteralPath (Join-RepoPath "core\scripts\Classify-AgentFailure.ps1") -Raw
foreach ($classifierMatch in [regex]::Matches($classifierText, 'return\s+"([a-z-]+)"')) {
    $category = $classifierMatch.Groups[1].Value
    Assert-True ($knownExperienceCategories -contains $category) "Classify-AgentFailure.ps1 returns a category missing from AgentExperienceCategories: $category"
}

$changelogText = Get-Content -LiteralPath (Join-RepoPath "CHANGELOG.md") -Raw
foreach ($version in @("v0.1", "v0.2", "v0.3", "v0.4", "v0.5", "v0.6", "v0.7", "v0.8", "v0.9", "v0.9.1", "v0.10.0", "v0.10.1")) {
    Assert-True ($changelogText.Contains($version)) "CHANGELOG.md must document $version"
}

$fieldIssuesText = Get-Content -LiteralPath (Join-RepoPath "docs\field-tests\first-pass-issues.md") -Raw
Assert-True ($fieldIssuesText.Contains("First-Pass Command Success Issues")) "Field-test issue log must describe first-pass command success issues"

$ciText = Get-Content -LiteralPath (Join-RepoPath ".github\workflows\ci.yml") -Raw
Assert-True ($ciText.Contains("windows-latest")) "CI workflow must run on windows-latest"
Assert-True ($ciText.Contains("powershell.exe")) "CI workflow must include Windows PowerShell 5.1"
Assert-True ($ciText.Contains("pwsh")) "CI workflow must include PowerShell 7"

$requiredDirectories = @(
    "core\pattern-catalog",
    "core\failure-corpus\cases"
)

foreach ($relativePath in $requiredDirectories) {
    Assert-RequiredPath -RelativePath $relativePath -PathType Container
}

$failureCasesPath = Join-RepoPath "core\failure-corpus\cases"
$failureCaseCount = @(Get-ChildItem -LiteralPath $failureCasesPath -File).Count
Assert-True ($failureCaseCount -ge 5) "Expected at least 5 failure cases; found $failureCaseCount"

$smokePath = Join-RepoPath "core\tests\run-smoke.ps1"
$smokeResult = Invoke-ProcessCapture -FileName $ResolvedPowerShellExe -Arguments @("-NoLogo", "-NonInteractive", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $smokePath, "-PowerShellExe", $ResolvedPowerShellExe) -WorkingDirectory $RepoRoot
if ($smokeResult.ExitCode -ne 0) {
    throw "Smoke tests failed with exit code $($smokeResult.ExitCode).`nSTDOUT:`n$($smokeResult.Stdout)`nSTDERR:`n$($smokeResult.Stderr)"
}
Assert-True ($smokeResult.Stdout -match "\[OK\] smoke tests passed") "Smoke tests exited 0 but did not report success. stdout=[$($smokeResult.Stdout)] stderr=[$($smokeResult.Stderr)]"

$npmCommandName = if ($env:OS -eq "Windows_NT") { "npm.cmd" } else { "npm" }
$npmCommandInfo = Get-Command -Name $npmCommandName -ErrorAction Stop
$resolvedNpm = if ($npmCommandInfo.Source) { [string]$npmCommandInfo.Source } else { [string]$npmCommandInfo.Definition }
$npmTestResult = Invoke-ProcessCapture -FileName $resolvedNpm -Arguments @("test") -WorkingDirectory $RepoRoot
if ($npmTestResult.ExitCode -ne 0) {
    throw "npm test failed with exit code $($npmTestResult.ExitCode).`nSTDOUT:`n$($npmTestResult.Stdout)`nSTDERR:`n$($npmTestResult.Stderr)"
}
Assert-True ($npmTestResult.Stdout -match "\[OK\] npm CLI smoke tests passed") "npm test exited 0 but did not report success. stdout=[$($npmTestResult.Stdout)] stderr=[$($npmTestResult.Stderr)]"

$nodeCommandInfo = Get-Command -Name "node" -ErrorAction Stop
$resolvedNode = if ($nodeCommandInfo.Source) { [string]$nodeCommandInfo.Source } else { [string]$nodeCommandInfo.Definition }
$adapterSyncResult = Invoke-ProcessCapture -FileName $resolvedNode -Arguments @("scripts/build-adapters.cjs", "--check") -WorkingDirectory $RepoRoot
if ($adapterSyncResult.ExitCode -ne 0) {
    throw "Adapter template check failed with exit code $($adapterSyncResult.ExitCode).`nSTDOUT:`n$($adapterSyncResult.Stdout)`nSTDERR:`n$($adapterSyncResult.Stderr)"
}
Assert-True ($adapterSyncResult.Stdout -match "\[OK\] adapter templates in sync") "Adapter template check exited 0 but did not report success. stdout=[$($adapterSyncResult.Stdout)] stderr=[$($adapterSyncResult.Stderr)]"

$adapterDir = Join-RepoPath "adapters\codex\powershell-command-runner"
$skillPath = Join-Path $adapterDir "SKILL.md"
$skillText = Get-Content -LiteralPath $skillPath -Raw
$frontMatterMatch = [regex]::Match($skillText, "\A---\r?\n(?<frontmatter>[\s\S]*?)\r?\n---(?:\r?\n|\z)")
Assert-True $frontMatterMatch.Success "Adapter SKILL.md must begin with front matter delimited by ---"
$frontMatter = $frontMatterMatch.Groups["frontmatter"].Value
Assert-True ($frontMatter -match "(?m)^name:\s*powershell-command-runner\s*$") "Adapter SKILL.md front matter is missing expected skill name"
Assert-True ($frontMatter -match "(?m)^description:\s*\S") "Adapter SKILL.md front matter is missing description metadata"
Assert-True ($skillText.Contains("../../../core")) "Adapter SKILL.md is missing core relative references"

$openAiPath = Join-Path $adapterDir "agents\openai.yaml"
$openAiText = Get-Content -LiteralPath $openAiPath -Raw
Assert-True ($openAiText -match '(?m)^\s*default_prompt\s*:') "openai.yaml is missing default_prompt"
Assert-True ($openAiText.Contains('$powershell-command-runner')) 'openai.yaml default_prompt must contain $powershell-command-runner'

$expectedCorePath = (Resolve-Path -LiteralPath (Join-RepoPath "core")).ProviderPath
$adapterCorePath = (Resolve-Path -LiteralPath (Join-Path $adapterDir "..\..\..\core")).ProviderPath
Assert-True ($adapterCorePath -eq $expectedCorePath) "Adapter ../../../core does not resolve to repo core"

$relativeReferenceMatches = [regex]::Matches($skillText, "\.\./\.\./\.\./core/[A-Za-z0-9._/\-]+")
Assert-True ($relativeReferenceMatches.Count -gt 0) "No adapter core relative references found"
foreach ($match in $relativeReferenceMatches) {
    $relativeReference = $match.Value.Replace("/", "\")
    $resolvedReference = Join-Path $adapterDir $relativeReference
    Assert-True (Test-Path -LiteralPath $resolvedReference) "Adapter relative reference does not resolve: $($match.Value)"
}

$claudeAdapterDir = Join-RepoPath "adapters\claude-code\powershell-command-runner"
$claudeSkillPath = Join-Path $claudeAdapterDir "SKILL.md"
$claudeSkillText = Get-Content -LiteralPath $claudeSkillPath -Raw
$claudeFrontMatterMatch = [regex]::Match($claudeSkillText, "\A---\r?\n(?<frontmatter>[\s\S]*?)\r?\n---(?:\r?\n|\z)")
Assert-True $claudeFrontMatterMatch.Success "Claude adapter SKILL.md must begin with front matter delimited by ---"
$claudeFrontMatter = $claudeFrontMatterMatch.Groups["frontmatter"].Value
Assert-True ($claudeFrontMatter -match "(?m)^name:\s*powershell-command-runner\s*$") "Claude adapter SKILL.md front matter is missing expected skill name"
Assert-True ($claudeFrontMatter -match "(?m)^description:\s*\S") "Claude adapter SKILL.md front matter is missing description metadata"
Assert-True ($claudeSkillText.Contains("../../../core")) "Claude adapter SKILL.md is missing core relative references"
Assert-True ($claudeSkillText.Contains("Claude Code")) "Claude adapter SKILL.md must describe Claude Code invocation"

$claudeAdapterCorePath = (Resolve-Path -LiteralPath (Join-Path $claudeAdapterDir "..\..\..\core")).ProviderPath
Assert-True ($claudeAdapterCorePath -eq $expectedCorePath) "Claude adapter ../../../core does not resolve to repo core"

$claudeRelativeReferenceMatches = [regex]::Matches($claudeSkillText, "\.\./\.\./\.\./core/[A-Za-z0-9._/\-]+")
Assert-True ($claudeRelativeReferenceMatches.Count -gt 0) "No Claude adapter core relative references found"
foreach ($match in $claudeRelativeReferenceMatches) {
    $relativeReference = $match.Value.Replace("/", "\")
    $resolvedReference = Join-Path $claudeAdapterDir $relativeReference
    Assert-True (Test-Path -LiteralPath $resolvedReference) "Claude adapter relative reference does not resolve: $($match.Value)"
}

$dshAdapterDir = Join-RepoPath "adapters\dsh\powershell-command-runner"
$dshSkillPath = Join-Path $dshAdapterDir "SKILL.md"
$dshSkillText = Get-Content -LiteralPath $dshSkillPath -Raw
$dshFrontMatterMatch = [regex]::Match($dshSkillText, "\A---\r?\n(?<frontmatter>[\s\S]*?)\r?\n---(?:\r?\n|\z)")
Assert-True $dshFrontMatterMatch.Success "DSH adapter SKILL.md must begin with front matter delimited by ---"
$dshFrontMatter = $dshFrontMatterMatch.Groups["frontmatter"].Value
Assert-True ($dshFrontMatter -match "(?m)^name:\s*powershell-command-runner\s*$") "DSH adapter SKILL.md front matter is missing expected skill name"
Assert-True ($dshFrontMatter -match "(?m)^description:\s*\S") "DSH adapter SKILL.md front matter is missing description metadata"
Assert-True ($dshSkillText.Contains("../../../core")) "DSH adapter SKILL.md is missing core relative references"
Assert-True ($dshSkillText.Contains("DeepSeek Harness")) "DSH adapter SKILL.md must describe DSH invocation"

$dshAdapterCorePath = (Resolve-Path -LiteralPath (Join-Path $dshAdapterDir "..\..\..\core")).ProviderPath
Assert-True ($dshAdapterCorePath -eq $expectedCorePath) "DSH adapter ../../../core does not resolve to repo core"

$dshRelativeReferenceMatches = [regex]::Matches($dshSkillText, "\.\./\.\./\.\./core/[A-Za-z0-9._/\-]+")
Assert-True ($dshRelativeReferenceMatches.Count -gt 0) "No DSH adapter core relative references found"
foreach ($match in $dshRelativeReferenceMatches) {
    $relativeReference = $match.Value.Replace("/", "\")
    $resolvedReference = Join-Path $dshAdapterDir $relativeReference
    Assert-True (Test-Path -LiteralPath $resolvedReference) "DSH adapter relative reference does not resolve: $($match.Value)"
}

$agentsAdapterDir = Join-RepoPath "adapters\agents\powershell-command-runner"
$agentsSkillPath = Join-Path $agentsAdapterDir "SKILL.md"
$agentsSkillText = Get-Content -LiteralPath $agentsSkillPath -Raw
$agentsFrontMatterMatch = [regex]::Match($agentsSkillText, "\A---\r?\n(?<frontmatter>[\s\S]*?)\r?\n---(?:\r?\n|\z)")
Assert-True $agentsFrontMatterMatch.Success "Agents adapter SKILL.md must begin with front matter delimited by ---"
$agentsFrontMatter = $agentsFrontMatterMatch.Groups["frontmatter"].Value
Assert-True ($agentsFrontMatter -match "(?m)^name:\s*powershell-command-runner\s*$") "Agents adapter SKILL.md front matter is missing expected skill name"
Assert-True ($agentsFrontMatter -match "(?m)^description:\s*\S") "Agents adapter SKILL.md front matter is missing description metadata"
Assert-True ($agentsSkillText.Contains("../../../core")) "Agents adapter SKILL.md is missing core relative references"
Assert-True ($agentsSkillText.Contains("Agent Skills")) "Agents adapter SKILL.md must describe Agent Skills invocation"

$agentsAdapterCorePath = (Resolve-Path -LiteralPath (Join-Path $agentsAdapterDir "..\..\..\core")).ProviderPath
Assert-True ($agentsAdapterCorePath -eq $expectedCorePath) "Agents adapter ../../../core does not resolve to repo core"

$agentsRelativeReferenceMatches = [regex]::Matches($agentsSkillText, "\.\./\.\./\.\./core/[A-Za-z0-9._/\-]+")
Assert-True ($agentsRelativeReferenceMatches.Count -gt 0) "No agents adapter core relative references found"
foreach ($match in $agentsRelativeReferenceMatches) {
    $relativeReference = $match.Value.Replace("/", "\")
    $resolvedReference = Join-Path $agentsAdapterDir $relativeReference
    Assert-True (Test-Path -LiteralPath $resolvedReference) "Agents adapter relative reference does not resolve: $($match.Value)"
}

Test-IsolatedInstall
Test-IsolatedGlobalInstall
Test-IsolatedClaudeGlobalInstall
Test-IsolatedDshGlobalInstall
Test-IsolatedAgentsGlobalInstall

$localSkillPath = Join-RepoPath ".agents\skills\powershell-command-runner"
if (Test-Path -LiteralPath $localSkillPath) {
    $localSkillItem = Get-Item -LiteralPath $localSkillPath -Force
    Assert-True (($localSkillItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) "Repo-local install exists but is not a reparse point: $localSkillPath"
    Assert-True (Test-Path -LiteralPath (Join-Path $localSkillPath "SKILL.md") -PathType Leaf) "Repo-local install SKILL.md does not resolve: $localSkillPath"
    $localTarget = Normalize-PathForCompare -Path (Get-ReparsePointTarget -Path $localSkillPath)
    $expectedLocalTarget = Normalize-PathForCompare -Path $adapterDir
    Assert-True ($localTarget.Equals($expectedLocalTarget, [StringComparison]::OrdinalIgnoreCase)) "Repo-local install target mismatch. Expected=[$expectedLocalTarget] Actual=[$localTarget]"
}

Write-Output "[OK] release verification passed"
