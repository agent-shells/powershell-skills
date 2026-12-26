param(
    [int]$Days = 7
)

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "AgentExperience.Common.ps1")
Initialize-AgentExperienceConsole

if ($Days -lt 1) { $Days = 1 }

$paths = Get-AgentExperiencePaths
$views = @(Get-AgentExperienceLessonViews)
$events = @(Read-AgentExperienceJsonLines -Path $paths.events)

$now = [DateTime]::UtcNow
$recentStart = $now.AddDays(-$Days)
$previousStart = $now.AddDays(-2 * $Days)

$recentBy = @{}
$previousBy = @{}
$recentCount = 0
$previousCount = 0
foreach ($event in $events) {
    if ($null -eq $event) { continue }
    $ts = ConvertTo-AgentExperienceTime -Value ([string]$event.ts)
    if ($null -eq $ts) { continue }
    $cat = [string]$event.category
    if ([string]::IsNullOrWhiteSpace($cat)) { $cat = "unknown" }
    if ($ts -ge $recentStart) {
        $recentCount++
        $recentBy[$cat] = 1 + [int]$recentBy[$cat]
    }
    elseif ($ts -ge $previousStart) {
        $previousCount++
        $previousBy[$cat] = 1 + [int]$previousBy[$cat]
    }
}

$allCategories = @(@($recentBy.Keys) + @($previousBy.Keys) | Sort-Object -Unique)
$deltas = [ordered]@{}
foreach ($cat in $allCategories) {
    if ([string]::IsNullOrWhiteSpace([string]$cat)) { continue }
    $recent = [int]$recentBy[$cat]
    $previous = [int]$previousBy[$cat]
    $deltas[[string]$cat] = [ordered]@{
        recent = $recent
        previous = $previous
        delta = ($recent - $previous)
    }
}

$confirmed = @($views | Where-Object { $_.state -eq "confirmed" })
$proposed = @($views | Where-Object { $_.state -ne "confirmed" })

$candidates = New-Object System.Collections.ArrayList
foreach ($view in ($confirmed | Sort-Object observed_hits -Descending | Select-Object -First 5)) {
    $patternShort = [string]$view.safe_pattern
    if ($patternShort.Length -gt 160) { $patternShort = $patternShort.Substring(0, 160) }
    [void]$candidates.Add([ordered]@{
        id = $view.id
        category = $view.category
        safe_pattern = $patternShort
        observed_hits = $view.observed_hits
        pattern_ref = $view.pattern_ref
    })
}

$unverified = New-Object System.Collections.ArrayList
foreach ($view in (@($proposed | Where-Object { $_.observed_hits -eq 0 }) | Select-Object -First 5)) {
    $symptomShort = [string]$view.symptom
    if ($symptomShort.Length -gt 120) { $symptomShort = $symptomShort.Substring(0, 120) }
    [void]$unverified.Add([ordered]@{
        id = $view.id
        category = $view.category
        symptom = $symptomShort
        hits = $view.hits
    })
}

$lines = New-Object System.Collections.Generic.List[string]
$lines.Add(("# Agent Experience Report ({0} UTC)" -f $now.ToString("yyyy-MM-dd HH:mm")))
$lines.Add("")
$lines.Add(("- Lessons: {0} (confirmed {1}, proposed {2})" -f $views.Count, $confirmed.Count, $proposed.Count))
$lines.Add(("- Events: {0} total | recent {1}d: {2} | previous {1}d: {3}" -f $events.Count, $Days, $recentCount, $previousCount))
$lines.Add("")
$lines.Add(("## Categories (previous {0}d -> recent {0}d)" -f $Days))
if ($deltas.Count -eq 0) {
    $lines.Add("- none")
}
else {
    foreach ($cat in $deltas.Keys) {
        $item = $deltas[$cat]
        $sign = ""
        if ($item.delta -gt 0) { $sign = "+" }
        $lines.Add(("- {0}: {1} -> {2} ({3}{4})" -f $cat, $item.previous, $item.recent, $sign, $item.delta))
    }
}
$lines.Add("")
$lines.Add("## Promotion candidates (confirmed by observation)")
if ($candidates.Count -eq 0) {
    $lines.Add("- none")
}
else {
    foreach ($candidate in $candidates) {
        $lines.Add(("- {0} [{1}] observed={2} :: {3}" -f $candidate.id, $candidate.category, $candidate.observed_hits, $candidate.safe_pattern))
    }
}
$lines.Add("")
$lines.Add("## Unverified (model-reported, no observed failures yet)")
if ($unverified.Count -eq 0) {
    $lines.Add("- none")
}
else {
    foreach ($item in $unverified) {
        $lines.Add(("- {0} [{1}] {2}" -f $item.id, $item.category, $item.symptom))
    }
}

$result = [ordered]@{
    status = "success"
    generated_at = $now.ToString("o")
    window_days = $Days
    totals = [ordered]@{
        lessons = $views.Count
        confirmed = $confirmed.Count
        proposed = $proposed.Count
        events = $events.Count
    }
    recent = [ordered]@{ days = $Days; events = $recentCount; by_category = $recentBy }
    previous = [ordered]@{ days = $Days; events = $previousCount; by_category = $previousBy }
    deltas = $deltas
    candidates = @($candidates)
    unverified = @($unverified)
    markdown = ($lines -join "`n")
}
Write-AgentExperienceResult $result 0