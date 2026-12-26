param(
    [switch]$Apply,
    [int]$MaxEvents = 1000,
    [int]$MaxLessons = 200
)

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "AgentExperience.Common.ps1")
Initialize-AgentExperienceConsole

$paths = Ensure-AgentExperienceDirectory
$events = @(Read-AgentExperienceJsonLines -Path $paths.events)
$lessons = @(Read-AgentExperienceJsonLines -Path $paths.lessons)

$trimmedEvents = $events
$droppedEvents = 0
if ($MaxEvents -gt 0 -and $events.Count -gt $MaxEvents) {
    $dropCount = $events.Count - $MaxEvents
    $trimmedEvents = @($events | Select-Object -Skip $dropCount)
    $droppedEvents = $dropCount
}

$byId = [ordered]@{}
$duplicateCount = 0
foreach ($lesson in $lessons) {
    if ($null -eq $lesson) { continue }
    $lessonId = [string]$lesson.id
    if ([string]::IsNullOrWhiteSpace($lessonId)) { continue }
    if ($byId.Contains($lessonId)) {
        $existing = $byId[$lessonId]
        $existing.hits = ([int]$existing.hits + [int]$lesson.hits)
        if ([string]$lesson.first_seen -lt [string]$existing.first_seen) { $existing.first_seen = [string]$lesson.first_seen }
        if ([string]$lesson.last_seen -gt [string]$existing.last_seen) { $existing.last_seen = [string]$lesson.last_seen }
        $duplicateCount++
    }
    else {
        $byId[$lessonId] = [ordered]@{
            id = $lessonId
            schema = $script:AgentExperienceSchemaVersion
            category = [string]$lesson.category
            symptom = [string]$lesson.symptom
            safe_pattern = [string]$lesson.safe_pattern
            pattern_ref = [string]$lesson.pattern_ref
            source = [string]$lesson.source
            hits = [int]$lesson.hits
            first_seen = [string]$lesson.first_seen
            last_seen = [string]$lesson.last_seen
        }
    }
}

$ranked = New-Object System.Collections.ArrayList
foreach ($entry in @($byId.Values)) {
    $observed = 0
    foreach ($event in $events) {
        if ($null -eq $event) { continue }
        if ([string]$event.category -ne [string]$entry.category) { continue }
        if ([string]$event.ts -ge [string]$entry.first_seen) { $observed++ }
    }
    [void]$ranked.Add([pscustomobject]@{ lesson = $entry; observed = $observed })
}

$ordered = @($ranked | Sort-Object `
    @{ Expression = { $_.observed }; Descending = $true }, `
    @{ Expression = { $_.lesson.hits }; Descending = $true }, `
    @{ Expression = { $_.lesson.last_seen }; Descending = $true })

$keptLessons = New-Object System.Collections.ArrayList
$index = 0
foreach ($item in $ordered) {
    if ($MaxLessons -gt 0 -and $index -ge $MaxLessons) { break }
    [void]$keptLessons.Add($item.lesson)
    $index++
}
$droppedLessons = $ordered.Count - $keptLessons.Count

if ($Apply) {
    Invoke-WithAgentExperienceLock {
        Write-AgentExperienceJsonLines -Path $paths.events -Records $trimmedEvents
        Write-AgentExperienceJsonLines -Path $paths.lessons -Records $keptLessons
    }
}

$result = [ordered]@{
    status = "success"
    applied = [bool]$Apply
    events = [ordered]@{
        before = $events.Count
        after = @($trimmedEvents).Count
        dropped = $droppedEvents
        max = $MaxEvents
    }
    lessons = [ordered]@{
        before = $lessons.Count
        after = $keptLessons.Count
        dropped = $droppedLessons
        duplicates_merged = $duplicateCount
        max = $MaxLessons
    }
    store = $paths.experience
    note = "Preview only. Re-run with -Apply to write the compacted store."
}
if ($Apply) { $result.note = "Compaction applied." }
Write-AgentExperienceResult $result 0