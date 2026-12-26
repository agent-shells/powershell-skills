param(
    [Parameter(Mandatory = $true)][string]$Category,
    [Parameter(Mandatory = $true)][string]$Symptom,
    [Parameter(Mandatory = $true)][string]$SafePattern,
    [AllowNull()][string]$PatternRef = $null
)

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "AgentExperience.Common.ps1")
Initialize-AgentExperienceConsole

if (-not (Test-AgentExperienceEnabled)) {
    Write-AgentExperienceResult ([ordered]@{ status = "skipped"; reason = "experience store is disabled" }) 0
}

$categoryValue = ([string]$Category).Trim().ToLowerInvariant()
$allowedCategories = @(Get-AgentExperienceCategoryList)
if ($allowedCategories -notcontains $categoryValue) {
    Write-AgentExperienceResult ([ordered]@{
        status = "error"
        reason = ("Unsupported category '{0}'. Allowed: {1}" -f $categoryValue, ($allowedCategories -join ", "))
    }) 1
}

$symptomText = ConvertTo-AgentExperienceSanitizedText -Text $Symptom
$patternText = ConvertTo-AgentExperienceSanitizedText -Text $SafePattern
if ([string]::IsNullOrWhiteSpace($symptomText)) {
    Write-AgentExperienceResult ([ordered]@{ status = "error"; reason = "Symptom is empty after sanitization" }) 1
}
if ([string]::IsNullOrWhiteSpace($patternText)) {
    Write-AgentExperienceResult ([ordered]@{ status = "error"; reason = "SafePattern is empty after sanitization" }) 1
}

$refText = ""
if (-not [string]::IsNullOrWhiteSpace($PatternRef)) {
    $refText = ConvertTo-AgentExperienceSanitizedText -Text $PatternRef -MaxLength 120
}

$fingerprint = Get-AgentExperienceFingerprint -Category $categoryValue -SafePattern $patternText
$id = "exp-" + $fingerprint
$now = (Get-Date).ToUniversalTime().ToString("o")
$paths = Ensure-AgentExperienceDirectory
$script:AgentExperienceAddResult = $null

Invoke-WithAgentExperienceLock {
    $lessons = @(Read-AgentExperienceJsonLines -Path $paths.lessons)
    $existing = $null
    foreach ($item in $lessons) {
        if ($null -ne $item -and [string]$item.id -eq $id) { $existing = $item; break }
    }

    if ($null -ne $existing) {
        $updated = [ordered]@{
            id = [string]$existing.id
            schema = $script:AgentExperienceSchemaVersion
            category = [string]$existing.category
            symptom = [string]$existing.symptom
            safe_pattern = [string]$existing.safe_pattern
            pattern_ref = [string]$existing.pattern_ref
            source = [string]$existing.source
            hits = ([int]$existing.hits + 1)
            first_seen = [string]$existing.first_seen
            last_seen = $now
        }
        if ([string]::IsNullOrWhiteSpace([string]$updated.symptom)) { $updated.symptom = $symptomText }
        if ([string]::IsNullOrWhiteSpace([string]$updated.pattern_ref) -and -not [string]::IsNullOrWhiteSpace($refText)) { $updated.pattern_ref = $refText }
        $newLessons = New-Object System.Collections.ArrayList
        foreach ($item in $lessons) {
            if ($null -eq $item) { continue }
            if ([string]$item.id -eq $id) { [void]$newLessons.Add($updated) } else { [void]$newLessons.Add($item) }
        }
        Write-AgentExperienceJsonLines -Path $paths.lessons -Records $newLessons
        $saved = $updated
    }
    else {
        $new = [ordered]@{
            id = $id
            schema = $script:AgentExperienceSchemaVersion
            category = $categoryValue
            symptom = $symptomText
            safe_pattern = $patternText
            pattern_ref = $refText
            source = "model"
            hits = 1
            first_seen = $now
            last_seen = $now
        }
        Add-AgentExperienceJsonLine -Path $paths.lessons -Value $new
        $saved = $new
    }

    $observedHits = 0
    foreach ($view in @(Get-AgentExperienceLessonViews)) {
        if ([string]$view.id -eq $id) { $observedHits = [int]$view.observed_hits }
    }
    $state = "proposed"
    if ($observedHits -ge 2) { $state = "confirmed" }

    $script:AgentExperienceAddResult = [ordered]@{
        status = "success"
        id = $id
        category = $categoryValue
        state = $state
        hits = [int]$saved.hits
        observed_hits = $observedHits
        store = $paths.experience
    }
}

Write-AgentExperienceResult $script:AgentExperienceAddResult 0