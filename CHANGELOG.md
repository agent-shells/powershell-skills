# Changelog

All notable changes to this project are documented here.

## v0.10.1 - Polish: Slim README, Template Adapters, Shared Runner Library

Release date: 2026-12-27

- Slimmed `README.md` and `README.zh.md` from 222 to about 134 lines each: installation details moved to `docs/adapters.md`, the full nine-row failure table moved to the new `docs/windows-failures.md`, the per-version release note list moved to the new `docs/releases/README.md` index, and Verification/Commands were condensed. `verify-v0.1.ps1` guards the concise structure and checks every release note is linked from the index.
- Adapter `SKILL.md` files are now generated from one template (`templates/adapter/SKILL.template.md`) plus per-adapter overrides (`templates/adapter/adapters.json`) by `scripts/build-adapters.cjs`; `npm run check:adapters` runs in CI and release verification so the four committed copies cannot drift. Generated output matches the previous hand-written files (trailing newline normalized).
- Extracted nine shared runner helpers (`Set-AgentUtf8Output`, `Test-KnownParameterName`, `Write-JsonResult`, `New-BaseResult`, `Write-ErrorResult`, `Get-CurrentPowerShellHostPath`, `Classify-Text`, `Get-SpecProperty`, `Test-SpecProperty`) into `core/scripts/AgentRunner.Common.ps1`, dot-sourced by `Invoke-AgentCommand.ps1` (782 to 651 lines) and `Invoke-AgentPowerShell.ps1` (442 to 308 lines). The experience-event hook in `Write-JsonResult` now lives in one place.
- `bin/powershell-skills.cjs` now drives per-target behavior from a single `TARGETS` configuration table and calls `scripts/install-skill-global.ps1 -Target <target> [-TargetHome <home>]` directly; the per-target `install-*-global.ps1` scripts remain as thin wrappers for direct invocation.
- Added `scripts/package-manifest.json` as the single source of required package files, consumed by `powershell-skills doctor`, `scripts/validate-manifests.cjs`, `tests/package-smoke.cjs`, and release verification.
- Added `docs/releasing.md` with the release cadence and checklist: PRs merge continuously, releases are batched per milestone, at most one `latest` publish per 24 hours, patch releases only for regressions; `CONTRIBUTING.md` links to it.
- Release verification now also checks adapter template sync and that every category returned by `Classify-AgentFailure.ps1` exists in `AgentExperienceCategories`.
- `package.json` ships `docs/releasing.md` and `docs/windows-failures.md`; new npm scripts `build:adapters` and `check:adapters`.
- This is the final polish release of the 0.10 line; the next feature batch should be released as a batched minor version after the cadence soak.

## v0.10.0 - Local Agent-Maintained Experience Pack

Release date: 2026-12-27

- Added a local, agent-maintained experience pack stored under `~/.powershell-skills/experience/` (`events.jsonl`, `lessons.jsonl`; UTF-8 without BOM; override the root with `POWERSHELL_SKILLS_HOME`; disable with `POWERSHELL_SKILLS_EXPERIENCE=off`). It is local-only: no network code (enforced by static checks), and no command text, arguments, output, or transcripts are recorded.
- Added `core/scripts/AgentExperience.Common.ps1` (storage, named-mutex locking, sanitization, fingerprinting, event recording) plus `Add-AgentLesson.ps1`, `Get-AgentExperience.ps1`, `Get-AgentExperienceReport.ps1`, `Optimize-AgentExperience.ps1`, and `Export-AgentExperience.ps1`. `Invoke-AgentCommand.ps1` and `Invoke-AgentPowerShell.ps1` record an event whenever a helper returns `status: "error"`.
- Lessons recorded by the agent start as `proposed` and are promoted to `confirmed` only after at least two matching helper-observed failures occur after the lesson's `first_seen` (`observed_hits`). Exports produce sanitized failure-corpus drafts exclusively for manual, human-reviewed submission.
- All four adapter `SKILL.md` files now carry a `## Local Experience (Agent-Maintained)` section instructing the agent to review, add, report, and boundedly optimize lessons itself. The shared agents adapter also gains v0.8 parity (`Test-AgentScript.ps1`, `powershell-variables.md` routing, no-progress stop rule).
- Added `scripts/install-skill-global.ps1` as a unified global installer for Codex, Claude Code, DSH, and shared agents; the four per-target `install-*-global.ps1` scripts are now thin wrappers.
- Added `scripts/validate-manifests.cjs` (package metadata, DSH bundle patch, Pi skills root, adapter `SKILL.md` frontmatter and no-BOM checks), `scripts/sync-version-pins.ps1` (sync/check pinned `@x.y.z` and `#vX.Y.Z` versions), and `tests/package-smoke.cjs` (`npm pack` -> install tarball -> installed CLI `--version` and `doctor`).
- CI validates manifests and version pins in both PowerShell jobs and adds a `package-validation` job on `ubuntu-latest` for the tarball smoke test. Release verification asserts manifest keywords, bundle patch, and version pins; smoke tests cover absolute `.cmd` exit-code propagation.
- `core/pattern-catalog/shell-selection.md` prefers a runtime-native PowerShell tool when available. README, README.zh.md, `docs/helpers.md`, `docs/security-model.md`, `docs/architecture.md`, and `CONTRIBUTING.md` updated.

## v0.9.1 - Pi Package Gallery Manifest

Release date: 2026-12-27

- Added a `pi` manifest (`"pi": { "skills": ["./adapters/agents"] }`) and the `pi-package` keyword to `package.json`, making the package eligible for the Pi package gallery (pi.dev/packages) and installable with `pi install npm:@agent-shells/powershell-skills`. The skill loads straight from the installed package (`origin: package`), with `../../../core` references resolving inside the npm tarball.
- Verified with the Pi CLI 1.12.0: `pi install <local path>` followed by `DefaultResourceLoader.getSkills()` discovers `powershell-command-runner` from the package with zero diagnostics.
- README and README.zh.md document the Pi install command and link v0.9.1 release notes; the pinned DSH plugin version is updated to 0.9.1.

## v0.9.0 - Shared Agents Adapter (Pi, Oh My Pi)

Release date: 2026-12-27

- Added a shared Agent Skills adapter at `adapters/agents/powershell-command-runner/` for runtimes that implement the Agent Skills specification and scan the shared `~/.agents/skills` root, including Pi, Oh My Pi, Pi Desktop, and DeepSeek Harness.
- Added `scripts/install-agents-global.ps1` installing to `~/.agents/skills/powershell-command-runner` (`AGENTS_HOME` environment variable and `-AgentsHome` parameter override), with the same BOM-free, core-bundling, marker-based install model as the other installers.
- Added `install agents` and `update agents` targets plus `--agents-home` to the npm CLI; `pi`, `omp`, `oh-my-pi`, and `pi-desktop` are accepted aliases for `agents`. `install all` now covers four adapters.
- Extended `doctor` with an `agents-skill` check.
- Extended npm CLI smoke tests and release verification with isolated agents install coverage.
- README, README.zh.md, `docs/adapters.md`, and `docs/architecture.md` document the shared agents adapter and pin the current DSH plugin version.

## v0.8.0 - Windows Guardrails and Preflight

Release date: 2026-12-21

- Added `core/pattern-catalog/powershell-variables.md`: PowerShell automatic variables are case-insensitive and read-only (`$home` is `$HOME`, the real user profile on Windows), errors are non-terminating by default, and recursive deletes require a resolved, validated literal target.
- Added `core/scripts/Test-AgentScript.ps1`: static preflight for generated PowerShell scripts (no execution). Flags automatic-variable assignments, recursive deletes on variable/wildcard targets without earlier `Resolve-Path`/`GetFullPath`/`Test-Path`, `&&`/`||` for a PowerShell 5.1 target, and BOM-risky writes (`-Encoding UTF8` on 5.1, `utf8BOM`, implicit encodings); returns JSON and exits 1 on high-severity findings.
- Added `powershell-skills doctor --env`: reports PowerShell 5.1 and `pwsh` versions, Console code page, ANSI code page, culture, PSReadLine version, and execution policy.
- Expanded `encoding.md` (console code page vs ANSI ACP vs .NET OutputEncoding, `chcp 65001` limits, JVM/Python UTF-8 settings, BOM-less UTF-8 writes), `failure-retry.md` (stop on no-progress repetitions), `tool-discovery.md` (missing-CLI localized/GBK errors are not business data), `shell-selection.md` (PowerShell 5.1 vs 7 confirmation).
- `Classify-AgentFailure.ps1`: U+FFFD/mojibake/GBK/CP936 text classifies as `encoding`; `PERSISTENT_PWSH_TIMEOUT` and `PTY shell exited` classify as `timeout-and-process`.
- All three adapter `SKILL.md` files route to the new pattern and preflight script and add the no-progress stop rule; `execution-contract.md` updated accordingly.
- Added the sanitized failure-corpus case `powershell-home-assignment-delete.md` (from deepseek-harness discussions #16129 / #15649).
- README, README.zh.md: new failure row, updated features and Current Limits (DSH host/desktop defects are out of scope), pinned DSH install version 0.8.0.

## v0.7.2 - DSH Plugin Doctor

Release date: 2026-12-21

- `powershell-skills doctor` now inspects `$DSH_HOME/profiles/*/package.json` and reports a `dsh-plugin` check: active profile bundles as OK (profile names + installed versions), and a dependency that is present but not registered as a profile bundle as WARN with a versioned reinstall hint.
- When a DSH plugin profile exists, doctor no longer warns that the `~/.dsh/skills` disk install is missing.
- npm CLI smoke tests cover the active and stale-plugin doctor cases.
- README, README.zh.md and `docs/adapters.md` pin `@0.7.2` and mention `powershell-skills doctor` as a verification aid; GitHub install example updated to `#v0.7.2`.

## v0.7.1 - DSH Install Friction

Release date: 2026-12-21

- Moved `@deepseek-ai/dsh-skill-filesystem` from `dependencies` to `peerDependencies` (`>=0.3.0-0 <0.4.0`), matching the DeepSeek Harness plugin listing rule that official `@deepseek-ai/*` packages are provided by the host runtime. `dsh plugin add` now reports one host-provided peer instead of five dependency peer issues, and the plugin still mounts in DSH 0.3.0-rc.4.
- Documented DSH's 24-hour release-age gate: `dsh plugin --profile web add @agent-shells/powershell-skills` (and `@latest`) only resolves versions published at least 24 hours ago, so on release day it could resolve an older release without a DSH bundle. `README.md` and `docs/adapters.md` now pin the current version and show how to verify the plugin in the composed profile.
- No runtime behavior change.

## v0.7.0 - DSH Plugin Bundle

Release date: 2026-12-20

- Added a `dsh.bundle` manifest so `@agent-shells/powershell-skills` installs as a DeepSeek Harness plugin: `dsh plugin --profile <name> add @agent-shells/powershell-skills`.
- Added `index.js`, a cordis plugin entry that mounts a dedicated `dsh-skill-filesystem` provider over the bundled `adapters/dsh/` skill directory; `cordis.patch.yml` inserts the plugin row into a profile.
- The package is now ESM (`"type": "module"`); the npm CLI moved to `bin/powershell-skills.cjs` with no behavior change.
- Declared `@deepseek-ai/dsh-skill-filesystem` as a direct dependency (`>=0.3.0-0 <0.4.0`) and added `dsh-plugin` ecosystem keywords.
- CLI, installers, and skill behavior are unchanged; the disk-installer path (`powershell-skills install dsh`) remains supported.

## v0.6.1 - Trusted Publishing

Release date: 2026-12-20

- Added `.github/workflows/release.yml`: npm trusted publishing (OIDC) with provenance, triggered by a GitHub release or manual dispatch, running npm CLI tests before publish.
- Configured the npm trusted publisher for `agent-shells/powershell-skills` bound to the `release.yml` workflow; releases no longer need a stored npm token.
- Runtime behavior unchanged from v0.6.

## v0.6 - DeepSeek Harness Adapter

Release date: 2026-12-20

- Added DeepSeek Harness (DSH) adapter at `adapters/dsh/powershell-command-runner/`.
- Added `scripts/install-dsh-global.ps1` for self-contained installs under `~/.dsh/skills/powershell-command-runner` (`DSH_HOME` supported).
- Bundled `core/` into the DSH install and rewrote core references to skill-relative `core/...` paths, matching DSH skill resource resolution.
- Added `install dsh` and `update dsh` targets plus `--dsh-home` to the npm CLI; `install all` now covers three adapters.
- Extended `doctor` with a DSH skill check.
- Extended npm CLI smoke tests and release verification with isolated DSH install coverage.

## v0.5.1 - README and Documentation Polish

Release date: 2026-07-03

- Shortened the root README into a clearer GitHub and npm landing page.
- Moved detailed adapter behavior, helper script notes, compatibility guidance, architecture, and security boundaries into focused docs under `docs/`.
- Kept runtime behavior unchanged from v0.5.

## v0.5 - Read-Only PowerShell Helper

Release date: 2026-07-02

- Added `core/scripts/Invoke-AgentPowerShell.ps1`.
- Added structured JSON execution for allowlisted read-only cmdlets.
- Added allowlist coverage for `Test-Path`, `Resolve-Path`, `Get-Item`, `Get-ChildItem`, `Get-Content`, `Get-Command`, `Get-Location`, `Get-Process`, `Get-Service`, and `Select-String`.
- Rejected aliases, functions, unknown cmdlets, unknown parameters, unsupported parameter shapes, and destructive risk.
- Kept `Invoke-AgentCommand.ps1` Application-only.
- Added smoke tests for read-only cmdlet success and policy rejection cases on Windows PowerShell 5.1 and PowerShell 7.
- Updated Codex and Claude Code adapters to route structured read-only cmdlet work to the new helper.
- Fixed Windows npm CLI dispatch so `doctor` and `update` handle npm's `.cmd` shim correctly.
- Published the package to the npm registry as `@agent-shells/powershell-skills`.

## v0.4 - npm Distribution and Install UX

Release date: 2026-07-02

- Added npm package metadata for `@agent-shells/powershell-skills`.
- Added `powershell-skills` CLI with:
  - `install codex`
  - `install claude-code`
  - `install all`
  - `doctor`
  - `update`
- Added JSON output support for install and doctor workflows.
- Added explicit update dry-run support so update actions can be inspected before execution.
- Added npm CLI smoke tests.
- Updated release verification to include package metadata, CLI files, and npm tests.

## v0.3 - Claude Code Adapter

Release date: 2026-07-02

- Added Claude Code personal skill adapter at `adapters/claude-code/powershell-command-runner/`.
- Added `scripts/install-claude-global.ps1` for self-contained installs under `~/.claude/skills/powershell-command-runner`.
- Bundled `core/` into the Claude Code install and rewrote references to `${CLAUDE_SKILL_DIR}/core`.
- Verified Claude Code in a real local session:
  - explicit `/powershell-command-runner` invocation works in normal mode
  - automatic skill loading works for a Windows path task
  - Claude Code used `Test-Path -LiteralPath` for a path containing a space and Chinese characters
- Fixed redirected UTF-8 verification so release checks pass in GitHub Actions when smoke tests are run through a parent PowerShell process.

## v0.2 - PowerShell Compatibility Matrix

Release date: 2026-07-02

- Added GitHub Actions CI on `windows-latest`.
- Added matrix coverage for Windows PowerShell 5.1 through `powershell.exe` and PowerShell 7 through `pwsh`.
- Parameterized smoke and release verification scripts with `-PowerShellExe`.
- Fixed helper compatibility differences across 5.1 and 7, including JSON shape handling and current-host helper invocation.
- Updated README compatibility and verification sections.

## v0.1 - Codex Skill Foundation

Release date: 2026-07-02

- Added Codex skill adapter at `adapters/codex/powershell-command-runner/`.
- Added shared execution contract, pattern catalog, helper scripts, and seed failure corpus.
- Added local Codex development install through `.agents/skills`.
- Added global Codex install through `~/.codex/skills/powershell-command-runner`.
- Added release verification script and smoke test suite.
- Established project safety boundary: no automatic telemetry, no failure upload, and no raw user context collection.
