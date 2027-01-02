---
name: powershell-command-runner
description: Use whenever Codex is operating on Windows, PowerShell, or Windows shell tasks and is about to run shell commands, inspect files, invoke external CLIs, write or run .ps1 scripts, handle Windows paths, process non-ASCII output, perform filesystem operations, or debug command failures. Trigger even when the user did not explicitly mention PowerShell.
---

# PowerShell Command Runner

Use this skill to make Windows shell execution boring and reliable.

## Start Here

Read `../../../core/execution-contract.md` before high-risk Windows shell work.

This adapter depends on the repo layout: keep `core/` at `../../../core`; standalone copies of this adapter folder are unsupported unless core is preserved at that relative path.

Classify command risk:

- `normal`: simple read-only commands, git status, directory listings, version checks.
- `high`: external CLIs, paths with spaces or non-ASCII characters, archives, generated scripts, encoding-sensitive output.
- `destructive`: recursive delete, recursive move, broad overwrite, commands outside the current workspace.
- `diagnostic`: a command failed once and needs a changed shape.

## Default Behavior

- Keep normal commands lightweight.
- Use PowerShell syntax in PowerShell sessions.
- Prefer native PowerShell file commands for file operations.
- Prefer `-LiteralPath` when exact path handling matters.
- Check external tools with `../../../core/scripts/Test-AgentCommand.ps1` before relying on them in high-risk commands, or whenever availability or source is uncertain.
- Check exact paths with `../../../core/scripts/Resolve-AgentPath.ps1` when spaces, non-ASCII characters, or destructive operations are involved.
- Run `../../../core/scripts/Test-AgentScript.ps1` on generated `.ps1` scripts before executing anything that assigns variables or deletes files; it is a static check and never runs the script.
- Classify repeated failures with `../../../core/scripts/Classify-AgentFailure.ps1`.
- Use `../../../core/scripts/Invoke-AgentCommand.ps1` when structured stdout, stderr, exit code, timeout, cwd, or environment handling matters.
- `Invoke-AgentCommand.ps1` V0.1 only runs Application commands; do not use it for PowerShell cmdlets, functions, or aliases; use an explicit command path when env PATH is overridden.
- Use `../../../core/scripts/Invoke-AgentPowerShell.ps1` when structured output from an allowlisted read-only PowerShell cmdlet matters.
- `Invoke-AgentPowerShell.ps1` only accepts structured JSON specs and read-only allowlisted cmdlets; do not use it for aliases, functions, free-form scripts, unknown parameters, or destructive risk.

## Pattern Routing

- Shell mismatch: `../../../core/pattern-catalog/shell-selection.md`
- Paths: `../../../core/pattern-catalog/path-handling.md`
- Quoting: `../../../core/pattern-catalog/quoting.md`
- Encoding: `../../../core/pattern-catalog/encoding.md`
- Tool discovery: `../../../core/pattern-catalog/tool-discovery.md`
- Parser traps: `../../../core/pattern-catalog/powershell-parser.md`
- File operation safety: `../../../core/pattern-catalog/file-ops-safety.md`
- Timeout and process handling: `../../../core/pattern-catalog/timeout-and-process.md`
- Repeated failure: `../../../core/pattern-catalog/failure-retry.md`
- PowerShell variables and error actions: `../../../core/pattern-catalog/powershell-variables.md`

## Local Experience (Agent-Maintained)

Keep a private local experience store; nothing leaves this machine. It lives at `~/.powershell-skills/experience/` (`POWERSHELL_SKILLS_HOME` overrides the root; `POWERSHELL_SKILLS_EXPERIENCE=off` disables recording). Maintain it yourself:

- Before retrying a failure: run `../../../core/scripts/Get-AgentExperience.ps1 -Category <classification>` for compact summaries (never dump the whole store).
- After fixing a failure: run `../../../core/scripts/Add-AgentLesson.ps1 -Category <classification> -Symptom "<short symptom>" -SafePattern "<safe command shape>"` to record the lesson.
- Helper failures from `Invoke-AgentCommand.ps1` and `Invoke-AgentPowerShell.ps1` are appended automatically as anonymous events; a model-recorded lesson becomes confirmed after two matching observed failures.
- Periodically, or when the store has grown: run `../../../core/scripts/Get-AgentExperienceReport.ps1` for a local review, then `../../../core/scripts/Optimize-AgentExperience.ps1` to preview compaction and `-Apply` to write it.
- Writes are local and explicit: `Add-AgentLesson.ps1` and the automatic event recorder append to `~/.powershell-skills/experience/lessons.jsonl` and `events.jsonl`, while `Optimize-AgentExperience.ps1 -Apply` rewrites both files in place; set `POWERSHELL_SKILLS_EXPERIENCE=off` to disable all recording.
- Sharing is the only human step: offer `../../../core/scripts/Export-AgentExperience.ps1 -Id <id>` to draft a sanitized failure-corpus entry; the human reviews and submits it.

## Stop Rules

- Do not repeat the same failed command shape.
- Stop when a tool result adds no new information (for example only an incremented counter repeats); report the blocker instead of looping.
- After the second failed command shape, stop and report the blocker unless new evidence changes the diagnosis.
- Do not run destructive filesystem commands without resolved target validation.
- Do not use a helper script to bypass host permission or sandbox rules.
- Do not commit raw private failure logs to the corpus.
