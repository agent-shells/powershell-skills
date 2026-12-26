# powershell-skills

English | [中文](README.zh.md)

**PowerShell skills and guardrails for reliable Windows command execution by AI agents.**

[![npm version](https://img.shields.io/npm/v/@agent-shells/powershell-skills.svg)](https://www.npmjs.com/package/@agent-shells/powershell-skills)
[![GitHub release](https://img.shields.io/github/v/release/agent-shells/powershell-skills)](https://github.com/agent-shells/powershell-skills/releases)
[![CI](https://github.com/agent-shells/powershell-skills/actions/workflows/ci.yml/badge.svg)](https://github.com/agent-shells/powershell-skills/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

![powershell-skills demo: a spaced Windows path fails, the powershell-command-runner skill guidance appears, then Get-Content -LiteralPath succeeds](https://raw.githubusercontent.com/agent-shells/powershell-skills/main/docs/assets/powershell-skills-demo.gif)

*Demo (4 frames): a spaced path fails in Windows PowerShell 5.1 → `powershell-command-runner` guidance → `-LiteralPath` fix → install command.*

General-purpose coding agents often run Windows and PowerShell less smoothly than Linux or macOS shells. This project gives agents a small, tested runtime aid: agent-facing skills, safe command shapes, compatibility checks, and helper scripts that reduce common Windows command failures.

**Jump to:** [Installation](#installation) · [Features](#features) · [Windows failures](#windows-failures-and-safe-shapes) · [Commands](#commands) · [Docs](#docs)

## Installation

### DeepSeek Harness (DSH plugin)

```powershell
dsh plugin --profile web add @agent-shells/powershell-skills@0.10.0
```

The version is pinned because DSH's pnpm profile skips versions published in the last 24 hours: within a day of a release the unversioned command and `@latest` both resolve an older release (right after v0.7.0 they resolved 0.5.1, which has no DSH bundle and only prints `installed as a plain dependency, not a profile layer`). After 24 hours the unversioned command resolves the newest release. Verify the plugin is in the profile with `dsh --profile web --dump-config | Select-String powershell-command-runner`, or run `powershell-skills doctor` (the `dsh-plugin` check reports active profiles and catches a dependency that never became a bundle layer).

### Pi package (Pi, Oh My Pi, Pi Desktop)

```powershell
pi install npm:@agent-shells/powershell-skills
```

The package declares a `pi` manifest (`pi.skills` → `./adapters/agents`) and the `pi-package` keyword, so it is eligible for the Pi package gallery and loads `powershell-command-runner` straight from the installed npm package. `powershell-skills install agents` remains available for runtimes that only scan `~/.agents/skills`.

### npm CLI: Codex, Claude Code, DSH, and shared agents

```powershell
npm install -g @agent-shells/powershell-skills
powershell-skills install all
powershell-skills doctor
```

Install only one adapter:

```powershell
powershell-skills install codex
powershell-skills install claude-code
powershell-skills install dsh
powershell-skills install agents
```

`install agents` targets the shared `~/.agents/skills` root used by Pi, Oh My Pi, Pi Desktop, and other Agent Skills runtimes; `pi`, `omp`, `oh-my-pi`, and `pi-desktop` are accepted aliases.

Update explicitly:

```powershell
powershell-skills update
```

Install from a specific tag or branch:

```powershell
npm install -g github:agent-shells/powershell-skills#v0.10.0
```

## Features

- **Adapters**: Codex (`~/.codex/skills`), Claude Code (`~/.claude/skills`), DeepSeek Harness (`~/.dsh/skills`), and shared Agent Skills (`~/.agents/skills`, for Pi, Oh My Pi, Pi Desktop, and DSH).
- **DSH plugin bundle**: `dsh plugin add @agent-shells/powershell-skills` registers the skill from the installed package.
- **`powershell-skills` CLI**: install, update, and doctor workflows; `doctor --env` reports PowerShell versions, console/ANSI code pages, culture, PSReadLine, and execution policy.
- **Helper scripts** in `core/scripts/`: `Test-AgentCommand.ps1` (tool discovery), `Resolve-AgentPath.ps1` (spaces, non-ASCII, `-LiteralPath`), `Classify-AgentFailure.ps1` (failure classes), `Invoke-AgentCommand.ps1` (bounded external applications), `Invoke-AgentPowerShell.ps1` (allowlisted read-only cmdlets), and `Test-AgentScript.ps1` (static preflight for generated scripts).
- **Local experience pack (agent-maintained)**: failed helper calls append sanitized events to `~/.powershell-skills/experience/`; the agent records lessons (`Add-AgentLesson.ps1`), reviews them (`Get-AgentExperienceReport.ps1`), and can draft a sanitized shareable case (`Export-AgentExperience.ps1`) — all local, nothing is uploaded.
- **Shared assets**: execution contract, pattern catalog, and a sanitized failure corpus.
- **Verified** on Windows PowerShell 5.1 and PowerShell 7 through GitHub Actions CI.

## Triggering

The adapters are written for agents, not for humans to prefix every command manually.

- Codex discovers `powershell-command-runner` from `~/.codex/skills`.
- Claude Code discovers `powershell-command-runner` from `~/.claude/skills`.
- DeepSeek Harness discovers `powershell-command-runner` from `~/.dsh/skills`.
- Pi, Oh My Pi, Pi Desktop, and other Agent Skills runtimes discover `powershell-command-runner` from `~/.agents/skills`.
- All adapters describe Windows, PowerShell, path handling, encoding, filesystem, timeout, and command-failure tasks as trigger cases.

If a current agent session has not refreshed its skill index, restart the agent or start a new session. Details are in [adapter behavior](docs/adapters.md).

## Compatibility

The project is tested on:

- Windows PowerShell 5.1 through `powershell.exe`.
- PowerShell 7 through `pwsh`.
- Node.js 18+ for the npm CLI wrapper.

The npm layer is distribution and install UX. PowerShell scripts remain the compatibility source of truth. See [compatibility and verification](docs/compatibility.md).

## Windows Failures and Safe Shapes

These are recurring failure shapes the skill targets. Error excerpts come from smoke-test fixtures and the [failure corpus](core/failure-corpus/cases/); the matching guidance lives in the [pattern catalog](core/pattern-catalog/).

| Failing shape | What you see | Safer shape |
| --- | --- | --- |
| `$home = Join-Path $env:TEMP 'isolated-home'; Remove-Item $home -Recurse -Force` | `Cannot overwrite variable HOME because it is read-only or constant` (non-terminating; the delete still runs) | Never assign automatic variables (`$home` is `$HOME`, the read-only profile path). Set `$ErrorActionPreference = 'Stop'`, use `$env:TEMP`, and run `Test-AgentScript.ps1` before executing generated scripts. |
| `git status && npm test` in Windows PowerShell 5.1 | `The token '&&' is not a valid statement separator in this version.` | Use `;` or `if ($LASTEXITCODE -eq 0) { ... }`; avoid Bash-only `rm -rf`. |
| `rg MARKER C:\Projects\example` when `rg` is not installed | `The term 'rg' is not recognized` | Run `Get-Command rg` first, or fall back to `Select-String`. |
| `Get-Content C:\Projects\example path\file.txt` | `Cannot find path` | Quote the path and use `-LiteralPath 'C:\Projects\example path\file.txt'`. |
| `$rows = foreach ($x in $items) { [pscustomobject]@{ name=$x } } \| Format-Table` | `An empty pipe element is not allowed.` | Assign the `foreach` output first, then pipe `$rows`. |
| `python -c "print('中文输出')"` | `UnicodeEncodeError` or mojibake | Set `PYTHONIOENCODING=utf-8` and `PYTHONUTF8=1`. |
| `Remove-Item $target -Recurse -Force` on a computed or wildcarded target | destructive command without resolved target verification | Resolve and verify the target inside the workspace first, then use `-LiteralPath`. |
| A command that hangs or leaves child processes running | command never returns | Run it through `Invoke-AgentCommand.ps1` with a positive `timeout_seconds`; exit code `124` means timed out. |
| Retrying the same command after a failure | same command text is retried unchanged | Classify first with `Classify-AgentFailure.ps1`; change the shape, and stop after the second failed shape. |

Routine read-only cmdlets (`Test-Path`, `Resolve-Path`, `Get-Item`, `Get-ChildItem`, `Get-Content`, `Get-Command`, `Get-Location`, `Get-Process`, `Get-Service`, `Select-String`) run through the allowlisted `Invoke-AgentPowerShell.ps1`; external applications run through `Invoke-AgentCommand.ps1`. See [helper scripts](docs/helpers.md) and [the security model](docs/security-model.md).

## Local Experience (Agent-Maintained)

The skill keeps a small local experience pack so an installed agent learns from its own Windows failures without sending anything anywhere. All scripts live in the installed package under `core/scripts/`; the agent calls them on its own, and users do not run a CLI for this.

| Script | Purpose |
| --- | --- |
| `Get-AgentExperience.ps1` | Review stored lessons (confirmed first) before retrying a familiar failure. |
| `Add-AgentLesson.ps1` | Record a sanitized symptom and safe pattern; lessons start as `proposed`. |
| `Get-AgentExperienceReport.ps1` | Weekly view of failure categories, deltas, confirmed candidates, and unverified lessons. |
| `Optimize-AgentExperience.ps1` | Preview (default) or `-Apply` dedupe and bounded retention for events and lessons. |
| `Export-AgentExperience.ps1 -Id <id>` | Produce a sanitized failure-corpus draft for manual, human-reviewed submission. |

- **Where**: `~/.powershell-skills/experience/` (`events.jsonl`, `lessons.jsonl`), UTF-8 without BOM. Override the root with `POWERSHELL_SKILLS_HOME`.
- **What is recorded**: helper name, failure category, exit code, timeout flag, risk, shell, PowerShell version, and skill version. Events never contain command text, arguments, output, or transcripts; lessons and exports are sanitized (user profile, temp paths, computer name, token shapes, secret values) before writing.
- **Evidence**: a lesson is `proposed` when the agent records it and becomes `confirmed` only after the helpers observe at least two matching failures after the lesson was first seen (`observed_hits`). `Invoke-AgentCommand.ps1` and `Invoke-AgentPowerShell.ps1` record these events automatically when they return `status: "error"`.
- **Opt out**: set `POWERSHELL_SKILLS_EXPERIENCE=off` to disable all recording and storage.
- **Privacy**: the experience pack is local-only, has no network code (enforced by static checks in `scripts/verify-v0.1.ps1`), and export only returns draft markdown to the agent — nothing is uploaded or synced automatically.

See [helper scripts](docs/helpers.md) and [the security model](docs/security-model.md) for details.

## Commands

```powershell
powershell-skills install codex
powershell-skills install claude-code
powershell-skills install dsh
powershell-skills install all
powershell-skills doctor
powershell-skills update
```

Use `powershell-skills doctor` after install or update to check package files, PowerShell hosts, npm, and installed skill locations. Add `--env` for a Windows encoding/runtime snapshot.

## Verification

Run local checks:

```powershell
npm test
npm run validate:manifests
npm run test:package
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\verify-v0.1.ps1
pwsh -NoProfile -ExecutionPolicy Bypass -File .\scripts\verify-v0.1.ps1 -PowerShellExe pwsh
```

Expected result:

```text
[OK] npm CLI smoke tests passed
[OK] package smoke tests passed
[OK] release verification passed
```

## Docs

| Topic | Document |
| --- | --- |
| Agent adapters and auto-trigger behavior | [docs/adapters.md](docs/adapters.md) |
| Helper scripts and runners | [docs/helpers.md](docs/helpers.md) |
| PowerShell 5.1 / 7 compatibility | [docs/compatibility.md](docs/compatibility.md) |
| Architecture and repository layout | [docs/architecture.md](docs/architecture.md) |
| Security model and contribution boundaries | [docs/security-model.md](docs/security-model.md) |
| Field-test notes | [docs/field-tests/README.md](docs/field-tests/README.md) |

## Release Notes

- [v0.1](docs/releases/v0.1.md): Codex skill foundation.
- [v0.2](docs/releases/v0.2.md): PowerShell 5.1 / 7 compatibility matrix and CI.
- [v0.3](docs/releases/v0.3.md): Claude Code adapter.
- [v0.4](docs/releases/v0.4.md): npm distribution, update, doctor, and install UX.
- [v0.5](docs/releases/v0.5.md): read-only PowerShell cmdlet helper.
- [v0.5.1](docs/releases/v0.5.1.md): README and documentation polish.
- [v0.6](docs/releases/v0.6.md): DeepSeek Harness (DSH) adapter.
- [v0.6.1](docs/releases/v0.6.1.md): trusted publishing via GitHub Actions.
- [v0.7.0](docs/releases/v0.7.0.md): DSH plugin bundle.
- [v0.7.1](docs/releases/v0.7.1.md): DSH install friction fixes.
- [v0.7.2](docs/releases/v0.7.2.md): DSH plugin doctor check.
- [v0.8.0](docs/releases/v0.8.0.md): Windows guardrails and preflight (`Test-AgentScript.ps1`, `doctor --env`).
- [v0.9.0](docs/releases/v0.9.0.md): shared agents adapter (Pi, Oh My Pi).
- [v0.9.1](docs/releases/v0.9.1.md): Pi package gallery manifest (`pi install`).
- [v0.10.0](docs/releases/v0.10.0.md): local agent-maintained experience pack and foundation hardening.

## Contributing and Security

- [Contributing guide](CONTRIBUTING.md)
- [Security policy](SECURITY.md)
- [Changelog](CHANGELOG.md)

This project accepts normal reviewed issues and pull requests. It does not include automatic telemetry, automatic failure upload, periodic collection, or upload of user command context.

## Current Limits

- Supported adapters are Codex, Claude Code, DeepSeek Harness (DSH), and shared Agent Skills (Pi, Oh My Pi, Pi Desktop, and other Agent Skills runtimes).
- Updates are explicit; there is no background auto-update service.
- `Invoke-AgentCommand.ps1` runs external applications only.
- `Invoke-AgentPowerShell.ps1` is read-only and allowlist-based; it is not a general PowerShell script runner.
- Destructive command execution is not automated and requires validation outside the runner.
- The failure corpus accepts only maintainer-reviewed, sanitized, minimized cases.
- The local experience pack is local-only; sharing across projects happens only through manual, human-reviewed failure-corpus submissions.
- DSH host/desktop defects (PTY startup, Windows sandbox ACL, CUA, updater, BOM parsing) are outside this project; the skill covers agent-side command shapes, encoding guidance, and static preflight checks only.

---

If this project saves you a failed PowerShell loop on Windows, a GitHub star helps other agent users find it.
