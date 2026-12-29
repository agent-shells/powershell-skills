# Architecture

The repository is split into adapters, shared core behavior, scripts, tests, and release docs.

```text
adapters/codex/powershell-command-runner/       Codex skill adapter (generated SKILL.md)
adapters/claude-code/powershell-command-runner/ Claude Code skill adapter (generated SKILL.md)
adapters/dsh/powershell-command-runner/         DeepSeek Harness skill adapter (generated SKILL.md)
adapters/agents/powershell-command-runner/      Shared Agent Skills adapter (generated SKILL.md)
adapters/pi-desktop/powershell-command-runner/  PI-Desktop plugin skill adapter (generated SKILL.md)
pi-desktop/                                     PI-Desktop plugin source (manifest, entry, README)
bin/powershell-skills.cjs                      npm CLI (single TARGETS config table)
index.js                                       DSH cordis plugin entry
cordis.patch.yml                               DSH bundle patch manifest
core/execution-contract.md                      shared command execution rules
core/pattern-catalog/                           reusable Windows and PowerShell patterns
core/scripts/AgentRunner.Common.ps1             shared runner helpers (UTF-8 output, JSON result, classification, spec access)
core/scripts/AgentExperience.Common.ps1         local experience store helpers
core/scripts/                                   other helper scripts
core/failure-corpus/                            sanitized failure evidence
core/tests/run-smoke.ps1                        helper behavior smoke tests
docs/                                           public project docs
templates/adapter/SKILL.template.md             single template for all adapter SKILL.md files
templates/adapter/adapters.json                 per-adapter description, invocation and rule overrides
scripts/build-adapters.cjs                      generates/checks adapter SKILL.md copies (supports --check)
scripts/build-pi-desktop-plugin.cjs             builds the PI-Desktop .piplug package (store-only ZIP)
scripts/install-skill-global.ps1                 Unified global installer (codex, claude-code, dsh, agents)
scripts/install-codex-global.ps1                Codex global installer wrapper
scripts/install-codex-local.ps1                 Codex repo-local installer
scripts/install-claude-global.ps1               Claude Code global installer wrapper
scripts/install-dsh-global.ps1                  DeepSeek Harness global installer wrapper
scripts/install-agents-global.ps1               Shared agents global installer wrapper
scripts/package-manifest.json                   single list of required package files (doctor, validation, package smoke)
scripts/validate-manifests.cjs                  package and SKILL.md manifest validation
scripts/sync-version-pins.ps1                   sync and check pinned versions in docs
scripts/verify-v0.1.ps1                         release verification
tests/npm-cli-smoke.cjs                         npm CLI smoke tests
tests/package-smoke.cjs                         packaged tarball smoke test
```

## Boundaries

- `core/` contains reusable behavior and must not depend on one agent surface.
- `adapters/` contain agent-specific skill instructions and metadata. The `SKILL.md` files are generated from `templates/adapter/`; do not hand-edit them.
- `scripts/` contain install and release workflows.
- `bin/` contains the npm command-line wrapper. Its per-target behavior is driven by the `TARGETS` table, which calls `scripts/install-skill-global.ps1` directly; the per-target `install-*-global.ps1` files are thin wrappers kept for direct invocation.
- `docs/releases/` contains release notes; `docs/releases/README.md` is the index linked from the README.
- `docs/releasing.md` defines release cadence and the release checklist.

PowerShell scripts remain the source of truth. npm is a distribution and UX layer, not a replacement runtime.

## Adding a New Adapter

When adding a new agent surface:

1. Add an entry to `templates/adapter/adapters.json` and run `npm run build:adapters` to generate `adapters/<agent>/powershell-command-runner/SKILL.md`.
2. Reference shared material from `core/`.
3. Add the target to `scripts/install-skill-global.ps1` and the `TARGETS` table in `bin/powershell-skills.cjs` if the agent has a stable user-level skill path.
4. Extend `powershell-skills doctor` and `scripts/package-manifest.json` only after the install path is clear.
5. Add verification before documenting the adapter as supported.

Avoid copying the full pattern catalog into each adapter. Reusable rules should stay in `core/`.
