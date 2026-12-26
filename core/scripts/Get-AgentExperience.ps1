param(
    [AllowNull()][string]$Category = $null,
    [int]$Limit = 5
)

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "AgentExperience.Common.ps1")
Initialize-AgentExperienceConsole

$paths = Get-AgentExperiencePaths
$views = @(Get-AgentExperienceLessonViews)
$events = @(Read-AgentExperienceJsonLines -Path $paths.events)

$filterCategory = $null
if (-not [string]::IsNullOrWhiteSpace($Category) -and $Category.Trim().ToLowerInvariant() -ne "all") {
    $filterCategory = $Category.Trim().ToLowerInvariant()
}

$filtered = New-Object System.Collections.ArrayList
foreach ($view in $views) {
    if ($null -eq $view) { continue }
    if ($null -ne $filterCategory -and [string]$view.category -ne $filterCategory) { continue }
    [void]$filtered.Add($view)
}

$sorted = @($filtered | Sort-Object `
    @{ Expression = { if ($_.state -eq "confirmed") { 0 } else { 1 } } }, `
    @{ Expression = { $_.observed_hits }; Descending = $true }, `
    @{ Expression = { $_.last_seen }; Descending = $true })

if ($Limit -lt 0) { $Limit = 0 }
$items = New-Object System.Collections.ArrayList
foreach ($view in ($sorted | Select-Object -First $Limit)) {
    $symptomShort = [string]$view.symptom
    if ($symptomShort.Length -gt 140) { $symptomShort = $symptomShort.Substring(0, 140) }
    $patternShort = [string]$view.safe_pattern
    if ($patternShort.Length -gt 200) { $patternShort = $patternShort.Substring(0, 200) }
    [void]$items.Add([ordered]@{
        id = $view.id
        category = $view.category
        state = $view.state
        symptom = $symptomShort
        safe_pattern = $patternShort
        pattern_ref = $view.pattern_ref
        hits = $view.hits
        observed_hits = $view.observed_hits
    })
}

$result = [ordered]@{
    status = "success"
    enabled = (Test-AgentExperienceEnabled)
    root = $paths.experience
    counts = [ordered]@{
        lessons = $views.Count
        events = $events.Count
    }
    items = @($items)
}
Write-AgentExperienceResult $result 0