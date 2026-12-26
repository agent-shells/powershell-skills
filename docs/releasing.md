# Releasing

This document describes how maintainers cut releases. The goal is a steady, predictable cadence: users should see a few meaningful releases instead of a stream of same-day patches.

## Cadence

- **PRs merge continuously; releases are batched.** Accumulate user-visible PRs in a milestone (roughly 3–5 PRs or a 1–2 week window) before cutting a release. Do not publish a release for every merged PR.
- **One `latest` release per window.** At most one `latest` publish per 24 hours; DSH skips versions published in the last 24 hours, so back-to-back publishes are invisible to DSH users and only add noise to tags, release notes, and download statistics.
- **Patches are for regressions only.** Use a patch release (`0.x.y`) when a published version is actually broken. New features wait for the next batched milestone release (`0.x+1.0`), or `1.0.0` once the public skill/helper contract is stable.
- **Soak before promoting.** For larger changes, merge the batch, let `main` sit (and optionally publish a `next` dist-tag/pre-release for early testers) for 24 hours before publishing `latest`.
- **Never chain releases.** If something is wrong minutes after a publish, prefer fixing forward in the same batch (or deprecating the broken version) rather than emitting `0.x.0 → 0.x.1 → 0.x+1.0` within an hour.

## Versioning

- Public version in `package.json`, `CHANGELOG.md`, `docs/releases/v<version>.md`, and pinned install commands must match.
- `scripts/sync-version-pins.ps1` rewrites pinned `@agent-shells/powershell-skills@<version>` and `github:agent-shells/powershell-skills#v<version>` references in `README.md`, `README.zh.md`, and `docs/adapters.md`. Run it after bumping `package.json`; `-Check` verifies the pins.
- Release notes: add a `docs/releases/v<version>.md` file (first heading becomes the GitHub Release title) and a matching `CHANGELOG.md` entry, then add the version to `docs/releases/README.md`.

## Release Checklist

1. Merge every PR for the milestone into `main`; CI must be green.
2. Bump `version` in `package.json` (patch for regressions, minor for a feature batch).
3. Add `CHANGELOG.md` entry and `docs/releases/v<version>.md`; update `docs/releases/README.md`.
4. Run `pwsh scripts/sync-version-pins.ps1` (or `powershell`) and confirm the pinned versions moved.
5. Run the local gates:
   - `npm test`
   - `npm run validate:manifests`
   - `npm run check:adapters`
   - `npm run test:package`
   - `powershell scripts/sync-version-pins.ps1 -Check` (or `pwsh`)
   - `scripts/verify-v0.1.ps1` on Windows PowerShell 5.1 and PowerShell 7
6. Merge the release PR into `main`.
7. Trigger the `Release` workflow (`workflow_dispatch`) on `main`; it runs `npm test`, publishes with provenance, and creates the tag and GitHub Release.
8. Verify the published version (`npm view @agent-shells/powershell-skills version --prefer-online`), provenance attestations, and the GitHub Release. Registry propagation can lag 1–3 minutes.

## Hotfixes

A hotfix is allowed outside the batch window only when a published version is broken for users (install failure, security issue, data loss risk). Keep it minimal, note the regression in `CHANGELOG.md`, and do not fold unrelated changes into the hotfix.

## Boundaries

- No telemetry, automatic upload, periodic collection, or upload of user command context may be added in any release.
- Do not weaken destructive-operation validation or helper allowlists to make a release pass.