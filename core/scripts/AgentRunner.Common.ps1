$ErrorActionPreference = "Stop"

try {
    $experienceCommon = Join-Path $PSScriptRoot "AgentExperience.Common.ps1"
    if (Test-Path -LiteralPath $experienceCommon -PathType Leaf) { . $experienceCommon }
}
catch {}

function Set-AgentUtf8Output {
    try {
        $utf8NoBom = New-Object System.Text.UTF8Encoding -ArgumentList $false
        [Console]::OutputEncoding = $utf8NoBom
        $script:OutputEncoding = $utf8NoBom
    }
    catch {}
}

function Test-KnownParameterName {
    param([AllowNull()][string]$Value)

    if ($null -eq $Value) { return $false }
    return ($Value -eq "-SpecPath")
}

function Write-JsonResult {
    param($Value, [int]$ExitCode)

    try {
        if ($null -ne $Value -and $Value.status -eq "error") {
            $helperName = if ($script:AgentHelperName) { [string]$script:AgentHelperName } else { "Invoke-AgentCommand" }
            Add-AgentExperienceEvent -Helper $helperName -Classification ([string]$Value.classification) -ExitCode ([int]$Value.exit_code) -TimedOut ([bool]$Value.timed_out) -Risk ([string]$Value.risk)
        }
    }
    catch {}
    $Value | ConvertTo-Json -Depth 12 -Compress
    exit $ExitCode
}

function New-BaseResult {
    param(
        [string]$Status,
        [int]$ChildExitCode,
        [string]$Stdout,
        [string]$Stderr,
        [int]$DurationMs,
        [AllowNull()][string]$Classification,
        [bool]$TimedOut,
        [int]$TimeoutSeconds,
        [AllowNull()][string]$Cwd,
        [string]$Risk,
        [AllowNull()][string]$Command = $null,
        [AllowNull()][string]$Cmdlet = $null,
        [AllowNull()][string]$Reason = $null,
        [AllowNull()][object[]]$Output = $null
    )

    $actionProperty = if ($script:AgentResultActionProperty) { [string]$script:AgentResultActionProperty } else { "command" }
    $actionName = if ($actionProperty -eq "cmdlet") { $Cmdlet } else { $Command }

    $result = [ordered]@{
        status = $Status
        exit_code = $ChildExitCode
        stdout = $Stdout
        stderr = $Stderr
        duration_ms = $DurationMs
        classification = $Classification
        timed_out = $TimedOut
        timeout_seconds = $TimeoutSeconds
        cwd = $Cwd
        risk = $Risk
    }
    $result[$actionProperty] = $actionName
    $result["reason"] = $Reason
    if ($actionProperty -eq "cmdlet") {
        $outputItems = @()
        if ($null -ne $Output) { $outputItems = @($Output) }
        $result["output"] = $outputItems
    }
    return $result
}

function Write-ErrorResult {
    param(
        [string]$Message,
        [string]$Classification,
        [int]$ChildExitCode = 1,
        [int]$ProcessExitCode = 1,
        [int]$DurationMs = 0,
        [bool]$TimedOut = $false,
        [int]$TimeoutSeconds = 0,
        [AllowNull()][string]$Cwd = $null,
        [string]$Risk = "normal",
        [AllowNull()][string]$Command = $null,
        [AllowNull()][string]$Cmdlet = $null,
        [AllowNull()][string]$Reason = $null,
        [AllowNull()][object[]]$Output = $null
    )

    if ([string]::IsNullOrEmpty($Reason)) { $Reason = $Message }
    $result = New-BaseResult -Status "error" -ChildExitCode $ChildExitCode -Stdout "" -Stderr $Message -DurationMs $DurationMs -Classification $Classification -TimedOut $TimedOut -TimeoutSeconds $TimeoutSeconds -Cwd $Cwd -Risk $Risk -Command $Command -Cmdlet $Cmdlet -Reason $Reason -Output $Output
    Write-JsonResult $result $ProcessExitCode
}

function Get-CurrentPowerShellHostPath {
    try {
        $currentProcess = Get-Process -Id $PID -ErrorAction Stop
        if ($currentProcess.Path -and (Test-Path -LiteralPath $currentProcess.Path -PathType Leaf)) {
            return [string]$currentProcess.Path
        }
    }
    catch {}

    return "powershell.exe"
}

function Classify-Text {
    param([AllowNull()][string]$Text, [int]$Code)

    if ($null -eq $Text) { $Text = "" }
    $classifier = Join-Path $PSScriptRoot "Classify-AgentFailure.ps1"
    try {
        $raw = & (Get-CurrentPowerShellHostPath) -NoProfile -ExecutionPolicy Bypass -File $classifier -ErrorText $Text -ExitCode $Code 2>&1
        $json = ($raw | Out-String).Trim()
        if (-not $json) { return "unknown" }
        return ($json | ConvertFrom-Json).classification
    }
    catch {
        return "unknown"
    }
}

function Get-SpecProperty {
    param($Spec, [string]$Name)

    if ($Spec -is [System.Collections.IDictionary]) {
        if (-not $Spec.ContainsKey($Name)) { return $null }
        return $Spec[$Name]
    }

    $property = $Spec.PSObject.Properties[$Name]
    if ($null -eq $property) { return $null }
    return $property.Value
}

function Test-SpecProperty {
    param($Spec, [string]$Name)

    if ($Spec -is [System.Collections.IDictionary]) {
        return $Spec.ContainsKey($Name)
    }

    return ($null -ne $Spec.PSObject.Properties[$Name])
}