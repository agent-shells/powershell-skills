# Shared helpers for the local Agent Experience store.
#
# Dot-source this file. It defines functions and constants only.
# The store is local-only: no network calls, no transcripts, no command arguments.
# Root: $POWERSHELL_SKILLS_HOME (if set) or ~/.powershell-skills (shared by every runtime).
# Disable with POWERSHELL_SKILLS_EXPERIENCE=off.

$script:AgentExperienceSchemaVersion = 1
$script:AgentExperienceDefaultMaxEvents = 1000
$script:AgentExperienceDefaultMaxLessons = 200
$script:AgentExperienceMaxTextLength = 400
$script:AgentExperienceScriptDir = $PSScriptRoot

$script:AgentExperienceCategories = @(
    "shell-selection",
    "quoting",
    "powershell-parser",
    "path-handling",
    "tool-discovery",
    "encoding",
    "permission",
    "timeout-and-process",
    "destructive-op-risk",
    "read-only-policy",
    "script-preflight",
    "unknown"
)

function Initialize-AgentExperienceConsole {
    try {
        $utf8NoBom = New-Object System.Text.UTF8Encoding -ArgumentList $false
        [Console]::OutputEncoding = $utf8NoBom
        $script:OutputEncoding = $utf8NoBom
    }
    catch {}
}

function Write-AgentExperienceResult {
    param($Value, [int]$ExitCode = 0)

    $Value | ConvertTo-Json -Depth 8 -Compress
    exit $ExitCode
}

function Test-AgentExperienceEnabled {
    $value = $env:POWERSHELL_SKILLS_EXPERIENCE
    if ([string]::IsNullOrWhiteSpace($value)) { return $true }
    $normalized = $value.Trim().ToLowerInvariant()
    return -not ($normalized -eq "off" -or $normalized -eq "0" -or $normalized -eq "false" -or $normalized -eq "disabled")
}

function Get-AgentExperienceRoot {
    $override = $env:POWERSHELL_SKILLS_HOME
    if (-not [string]::IsNullOrWhiteSpace($override)) {
        return [IO.Path]::GetFullPath($override)
    }

    $userProfile = [Environment]::GetFolderPath("UserProfile")
    if ([string]::IsNullOrWhiteSpace($userProfile)) { $userProfile = $env:USERPROFILE }
    if ([string]::IsNullOrWhiteSpace($userProfile)) {
        throw "Unable to determine user profile for the experience store"
    }
    return [IO.Path]::GetFullPath((Join-Path $userProfile ".powershell-skills"))
}

function Get-AgentExperiencePaths {
    $root = Get-AgentExperienceRoot
    $experience = Join-Path $root "experience"
    return @{
        root = $root
        experience = $experience
        events = (Join-Path $experience "events.jsonl")
        lessons = (Join-Path $experience "lessons.jsonl")
    }
}

function Ensure-AgentExperienceDirectory {
    $paths = Get-AgentExperiencePaths
    if (-not (Test-Path -LiteralPath $paths.experience -PathType Container)) {
        New-Item -ItemType Directory -Path $paths.experience -Force | Out-Null
    }
    return $paths
}

function Invoke-WithAgentExperienceLock {
    param([Parameter(Mandatory = $true)][scriptblock]$Action)

    $mutex = $null
    $acquired = $false
    try {
        $mutex = New-Object System.Threading.Mutex -ArgumentList @($false, "powershell-skills-experience")
        try {
            $acquired = $mutex.WaitOne(5000)
        }
        catch [System.Threading.AbandonedMutexException] {
            $acquired = $true
        }
        if (-not $acquired) { throw "Timed out waiting for the experience store lock" }
        & $Action | Out-Null
    }
    finally {
        if ($null -ne $mutex) {
            if ($acquired) {
                try { $mutex.ReleaseMutex() } catch {}
            }
            try { $mutex.Dispose() } catch {}
        }
    }
}

function Get-AgentExperienceShellName {
    if ($PSVersionTable.PSEdition -eq "Core") { return "pwsh" }
    return "powershell"
}

function Get-AgentExperienceSkillVersion {
    try {
        if (-not [string]::IsNullOrWhiteSpace($script:AgentExperienceScriptDir)) {
            $candidate = Join-Path $script:AgentExperienceScriptDir "..\..\package.json"
            if (Test-Path -LiteralPath $candidate -PathType Leaf) {
                $packageText = [IO.File]::ReadAllText($candidate, [System.Text.Encoding]::UTF8)
                $packageInfo = $packageText | ConvertFrom-Json
                if ($packageInfo -and $packageInfo.name -eq "@agent-shells/powershell-skills" -and -not [string]::IsNullOrWhiteSpace([string]$packageInfo.version)) {
                    return [string]$packageInfo.version
                }
            }
        }
    }
    catch {}
    return "unknown"
}

function Get-AgentExperienceFingerprint {
    param(
        [Parameter(Mandatory = $true)][string]$Category,
        [Parameter(Mandatory = $true)][string]$SafePattern
    )

    $normalizedCategory = ([string]$Category).Trim().ToLowerInvariant()
    $normalizedPattern = (([string]$SafePattern) -replace '\s+', ' ').Trim().ToLowerInvariant()
    $material = $normalizedCategory + "|" + $normalizedPattern
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($material)
        $hash = $sha.ComputeHash($bytes)
        $hex = ([System.BitConverter]::ToString($hash) -replace '-', '').ToLowerInvariant()
        return $hex.Substring(0, 16)
    }
    finally {
        $sha.Dispose()
    }
}

function ConvertTo-AgentExperienceSanitizedText {
    param(
        [AllowNull()][string]$Text,
        [int]$MaxLength = $script:AgentExperienceMaxTextLength
    )

    if ($null -eq $Text) { return "" }
    $value = [string]$Text
    $value = $value -replace "[\r\n\t]+", " "
    $value = $value -replace '\s+', ' '

    if (-not [string]::IsNullOrWhiteSpace($env:USERPROFILE)) {
        $value = $value.Replace($env:USERPROFILE, '%USERPROFILE%')
    }
    foreach ($tempVar in @($env:TEMP, $env:TMP)) {
        if (-not [string]::IsNullOrWhiteSpace($tempVar)) {
            $value = $value.Replace($tempVar, '%TEMP%')
        }
    }
    $value = $value -replace '(?i)\b[A-Za-z]:\\Users\\[^\\\s]+', '%USERPROFILE%'
    if (-not [string]::IsNullOrWhiteSpace($env:COMPUTERNAME) -and $env:COMPUTERNAME.Length -ge 3) {
        $value = $value -replace ('(?i)\b' + [regex]::Escape($env:COMPUTERNAME) + '\b'), '%COMPUTERNAME%'
    }

    $value = $value -replace '\b(ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{10,}', '<redacted-token>'
    $value = $value -replace '\bgithub_pat_[A-Za-z0-9_]{10,}', '<redacted-token>'
    $value = $value -replace '\bnpm_[A-Za-z0-9]{10,}', '<redacted-token>'
    $value = $value -replace '\bsk-[A-Za-z0-9_-]{10,}', '<redacted-token>'
    $value = $value -replace '\bxox[baprs]-[A-Za-z0-9-]{10,}', '<redacted-token>'
    $value = $value -replace '(?i)\b(token|password|passwd|secret|api[_-]?key|authorization)\s*([=:])\s*("[^"]*"|''[^'']*''|\S+)', '$1$2<redacted>'

    $value = $value.Trim()
    if ($MaxLength -gt 0 -and $value.Length -gt $MaxLength) {
        $value = $value.Substring(0, $MaxLength)
    }
    return $value
}

function Read-AgentExperienceJsonLines {
    param([Parameter(Mandatory = $true)][string]$Path)

    $records = New-Object System.Collections.ArrayList
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $records }
    try {
        $lines = [IO.File]::ReadAllLines($Path, [System.Text.Encoding]::UTF8)
    }
    catch {
        return $records
    }
    foreach ($line in $lines) {
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        try {
            $parsed = $line | ConvertFrom-Json
            if ($null -ne $parsed) { [void]$records.Add($parsed) }
        }
        catch {}
    }
    return $records
}

function Write-AgentExperienceJsonLines {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        $Records
    )

    $utf8NoBom = New-Object System.Text.UTF8Encoding -ArgumentList $false
    $lines = New-Object System.Collections.Generic.List[string]
    foreach ($record in @($Records)) {
        if ($null -eq $record) { continue }
        $lines.Add(($record | ConvertTo-Json -Depth 8 -Compress))
    }
    $content = ""
    if ($lines.Count -gt 0) { $content = ($lines -join "`n") + "`n" }
    [IO.File]::WriteAllText($Path, $content, $utf8NoBom)
}

function Add-AgentExperienceJsonLine {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)]$Value
    )

    $utf8NoBom = New-Object System.Text.UTF8Encoding -ArgumentList $false
    $line = $Value | ConvertTo-Json -Depth 8 -Compress
    [IO.File]::AppendAllText($Path, $line + "`n", $utf8NoBom)
}

function Add-AgentExperienceEvent {
    param(
        [Parameter(Mandatory = $true)][string]$Helper,
        [AllowNull()][string]$Classification,
        [int]$ExitCode = 0,
        [bool]$TimedOut = $false,
        [AllowNull()][string]$Risk = $null
    )

    try {
        if (-not (Test-AgentExperienceEnabled)) { return }
        $paths = Ensure-AgentExperienceDirectory
        $category = "unknown"
        if (-not [string]::IsNullOrWhiteSpace($Classification)) {
            $candidate = ([string]$Classification).Trim().ToLowerInvariant()
            if ($script:AgentExperienceCategories -contains $candidate) { $category = $candidate }
        }
        $event = [ordered]@{
            ts = (Get-Date).ToUniversalTime().ToString("o")
            helper = $Helper
            category = $category
            exit_code = $ExitCode
            timed_out = [bool]$TimedOut
            risk = $Risk
            shell = (Get-AgentExperienceShellName)
            ps_version = $PSVersionTable.PSVersion.ToString()
            skill_version = (Get-AgentExperienceSkillVersion)
        }
        Invoke-WithAgentExperienceLock {
            Add-AgentExperienceJsonLine -Path $paths.events -Value $event
        }
    }
    catch {}
}

function ConvertTo-AgentExperienceTime {
    param([AllowNull()][string]$Value)
    if ([string]::IsNullOrWhiteSpace($Value)) { return $null }
    try {
        return [DateTime]::Parse($Value, [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind).ToUniversalTime()
    }
    catch {
        return $null
    }
}

function Get-AgentExperienceLessonViews {
    $paths = Get-AgentExperiencePaths
    $lessons = @(Read-AgentExperienceJsonLines -Path $paths.lessons)
    $events = @(Read-AgentExperienceJsonLines -Path $paths.events)
    $views = New-Object System.Collections.ArrayList

    foreach ($lesson in $lessons) {
        if ($null -eq $lesson) { continue }
        $observed = 0
        $firstSeen = [string]$lesson.first_seen
        foreach ($event in $events) {
            if ($null -eq $event) { continue }
            if ([string]$event.category -ne [string]$lesson.category) { continue }
            if ([string]$event.ts -ge $firstSeen) { $observed++ }
        }
        $state = "proposed"
        if ($observed -ge 2) { $state = "confirmed" }
        [void]$views.Add([pscustomobject]@{
            id = [string]$lesson.id
            category = [string]$lesson.category
            symptom = [string]$lesson.symptom
            safe_pattern = [string]$lesson.safe_pattern
            pattern_ref = [string]$lesson.pattern_ref
            hits = [int]$lesson.hits
            observed_hits = $observed
            state = $state
            first_seen = [string]$lesson.first_seen
            last_seen = [string]$lesson.last_seen
        })
    }
    return $views
}

function Get-AgentExperienceCategoryList {
    return $script:AgentExperienceCategories
}