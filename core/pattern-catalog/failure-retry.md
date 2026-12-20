# Failure Retry

status: active

## Trigger

Use after one command failure or before retrying a similar command.

## Safe Shape

- Classify the failure before retrying.
- Change the command shape after a parser, quoting, path, or encoding failure.
- Stop after the second failed shape and report the blocker.
- Stop on no-progress repetitions too: when a tool call succeeds but the result adds no new information (for example it only repeats an incremented counter or `Write-Host finalN`), do not keep calling it. Stop and report the blocker or deliver the result.

## Failure Signals

- same command text is retried unchanged
- shell mismatch persists after the first error
- missing tool is called repeatedly
- a tool succeeds but the same output repeats with only a counter changing / no new information between calls
