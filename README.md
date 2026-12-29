# powershell-skills

English | [中文](README.zh.md)

**PowerShell skills and guardrails for reliable Windows command execution by AI agents.**

[![npm version](https://img.shields.io/npm/v/@agent-shells/powershell-skills.svg)](https://www.npmjs.com/package/@agent-shells/powershell-skills)
[![GitHub release](https://img.shields.io/github/v/release/agent-shells/powershell-skills)](https://github.com/agent-shells/powershell-skills/releases)
[![CI](https://github.com/agent-shells/powershell-skills/actions/workflows/ci.yml/badge.svg)](https://github.com/agent-shells/powershell-skills/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

![powershell-skills demo: a spaced Windows path fails, the powershell-command-runner skill guidance appears, then Get-Content -LiteralPath succeeds](https://raw.githubusercontent.com/agent-shells/powershell-skills/main/docs/assets/powershell-skills-demo.gif)

*Demo (4 frames): a spaced path fails in Windows PowerShell 5.1 → `powershell-command-runner` guidance → `-LiteralPath` fix → install command.*

General-purpose coding agents often run Windows and PowerShell less smoothly than Linux or macOS shells. This project gives agents a small, tested runtime aid: agent-facing skills, safe command shapes, compatibility checks, a local self-maintained experience pack, and helper scripts that reduce common Windows command failures.

**Jump to:** [Installation](#installation) · [Features](#features) · [Windows failures](#windows-failures-and-safe-shapes) · [Local experience](#local-experience-agent-maintained) · [Docs](#docs)

## Installation

### DeepSeek Harness (DSH plugin)

```powershell
dsh plugin --profile web add @agent-shells/powershell-skills@0.10.1
```

Pinned because DSH's pnpm profile skips releases published in the last 24 hours. Verify with `dsh --profile web --dump-config | Select-String powershell-command-runner` or `powershell-skills doctor`. Details: [adapter docs](docs/adapters.md#deepseek-harness-plugin-bundle).

### Pi package (Pi, Oh My Pi, Pi Desktop)

```powershell
pi install npm:@agent-shells/powershell-skills
```

Loads `powershell-command-runner` straight from the npm package via `pi.skills`. For runtimes that only scan `~/.agents/skills`, use `powershell-skills install agents`. PI-Desktop users can also install the dedicated plugin package from the [PI-Desktop plugin marketplace](https://plugins.aiuo.net) (`io.github.agent-shells.powershell-command-runner`).

### npm CLI (Codex, Claude Code, DSH, shared agents)

```powershell
npm install -g @agent-shells/powershell-skills
powershell-skills install all   # or: install codex | claude-code | dsh | agents
powershell-skills doctor        # add --env for a Windows encoding/runtime snapshot
powershell-skills update        # explicit updates only
```

Install from a tag: `npm install -g github:agent-shells/powershell-skills#v0.10.1`. Per-adapter paths and install notes: [adapter docs](docs/adapters.md).

## Features

- **Adapters**: Codex (`~/.codex/skills`), Claude Code (`~/.claude/skills`), DeepSeek Harness (`~/.dsh/skills`), and shared Agent Skills (`~/.agents/skills`, for Pi, Oh My Pi, Pi Desktop, and DSH); includes the DSH plugin bundle and Pi package gallery manifest.
- **`powershell-skills` CLI**: install, update, and doctor workflows.
- **Helper scripts** in `core/scripts/`: `Test-AgentCommand.ps1`, `Resolve-AgentPath.ps1`, `Classify-AgentFailure.ps1`, `Invoke-AgentCommand.ps1` (bounded external applications), `Invoke-AgentPowerShell.ps1` (allowlisted read-only cmdlets), and `Test-AgentScript.ps1` (static preflight for generated scripts).
- **Local experience pack (agent-maintained)**: helper failures append sanitized events; the agent records lessons, reports, compacts, and drafts shareable cases — all local, nothing uploaded.
- **Shared assets**: execution contract, pattern catalog, and sanitized failure corpus.
- **Verified** on Windows PowerShell 5.1 and PowerShell 7 through GitHub Actions CI.

## Triggering

The adapters are written for agents, not for humans to prefix every command. Each runtime discovers `powershell-command-runner` from its skills root (see [Features](#features)); restart the agent or start a new session if the skill index is stale. Details: [docs/adapters.md](docs/adapters.md).

## Compatibility

Tested on Windows PowerShell 5.1 (`powershell.exe`), PowerShell 7 (`pwsh`), and Node.js 18+ for the npm CLI. PowerShell scripts remain the compatibility source of truth; see [docs/compatibility.md](docs/compatibility.md).

## Windows Failures and Safe Shapes

Error excerpts come from smoke-test fixtures and the [failure corpus](core/failure-corpus/cases/); guidance lives in the [pattern catalog](core/pattern-catalog/).

| Failing shape | What you see | Safer shape |
| --- | --- | --- |
| `Get-Content C:\Projects\example path\file.txt` | `Cannot find path` | Quote the path and use `-LiteralPath`. |
| `$home = Join-Path $env:TEMP 'isolated-home'; Remove-Item $home -Recurse -Force` | `Cannot overwrite variable HOME because it is read-only or constant` | Never assign automatic variables; set `$ErrorActionPreference = 'Stop'` and preflight generated scripts with `Test-AgentScript.ps1`. |
| `git status && npm test` in Windows PowerShell 5.1 | `The token '&&' is not a valid statement separator in this version.` | Use `;` or `if ($LASTEXITCODE -eq 0) { ... }`; avoid Bash-only idioms. |
| A command that hangs or leaves child processes | command never returns | Run via `Invoke-AgentCommand.ps1` with a positive `timeout_seconds`; exit code `124` means timed out. |

Full table (9 failure shapes plus read-only helper routing): [docs/windows-failures.md](docs/windows-failures.md).

## Local Experience (Agent-Maintained)

The installed agent keeps a private local experience pack; users do not run a CLI for it.

- **Where**: `~/.powershell-skills/experience/` (`events.jsonl`, `lessons.jsonl`), UTF-8 without BOM. Override the root with `POWERSHELL_SKILLS_HOME`; disable recording with `POWERSHELL_SKILLS_EXPERIENCE=off`.
- **Agent-maintained**: `Add-AgentLesson.ps1` records sanitized lessons (`proposed`); helper-observed failures (`observed_hits` ≥ 2) promote them to `confirmed`. `Get-AgentExperience.ps1`, `Get-AgentExperienceReport.ps1`, `Optimize-AgentExperience.ps1`, and `Export-AgentExperience.ps1` cover review, weekly reports, compaction, and draft exports for manual human submission.
- **Local-only**: no network code (statically enforced), no command text, arguments, output, or transcripts; lessons and exports are sanitized before writing. Details: [helper scripts](docs/helpers.md) and [security model](docs/security-model.md).

## Verification

```powershell
npm test
npm run validate:manifests
npm run check:adapters
npm run test:package
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\verify-v0.1.ps1
pwsh -NoProfile -ExecutionPolicy Bypass -File .\scripts\verify-v0.1.ps1 -PowerShellExe pwsh
```

Expected: `[OK] release verification passed`. CI runs both PowerShell editions and packaged tarball validation.

## Docs

| Topic | Document |
| --- | --- |
| Agent adapters and auto-trigger behavior | [docs/adapters.md](docs/adapters.md) |
| Helper scripts and local experience store | [docs/helpers.md](docs/helpers.md) |
| Windows failure table | [docs/windows-failures.md](docs/windows-failures.md) |
| PowerShell 5.1 / 7 compatibility | [docs/compatibility.md](docs/compatibility.md) |
| Architecture and repository layout | [docs/architecture.md](docs/architecture.md) |
| Security model and contribution boundaries | [docs/security-model.md](docs/security-model.md) |
| Release process and cadence | [docs/releasing.md](docs/releasing.md) |
| Field-test notes | [docs/field-tests/README.md](docs/field-tests/README.md) |
| Changelog and release notes | [CHANGELOG.md](CHANGELOG.md) · [docs/releases/README.md](docs/releases/README.md) |

## Release Notes

Full history: [docs/releases/README.md](docs/releases/README.md). Latest: [v0.10.1](docs/releases/v0.10.1.md) · Previous: [v0.10.0](docs/releases/v0.10.0.md).

## Contributing and Security

- [Contributing guide](CONTRIBUTING.md) · [Security policy](SECURITY.md) · [Changelog](CHANGELOG.md)
- This project does not include automatic telemetry, automatic failure upload, periodic collection, or upload of user command context.

## Current Limits

- Supported adapters: Codex, Claude Code, DeepSeek Harness, and shared Agent Skills runtimes (Pi, Oh My Pi, Pi Desktop, others).
- Updates are explicit; there is no background auto-update.
- `Invoke-AgentCommand.ps1` runs external applications only; `Invoke-AgentPowerShell.ps1` is read-only and allowlist-based.
- Destructive commands require validation outside the runner; the failure corpus accepts only maintainer-reviewed, sanitized, minimized cases.
- The local experience pack is local-only; cross-project sharing happens only through manual, human-reviewed submissions.
- DSH host/desktop defects (PTY startup, sandbox ACL, CUA, updater, BOM parsing) are out of scope; the skill covers agent-side command shapes, encoding guidance, and static preflight checks.

---

If this project saves you a failed PowerShell loop on Windows, a GitHub star helps other agent users find it.
