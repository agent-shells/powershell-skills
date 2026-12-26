"use strict";

const assert = require("assert");
const fs = require("fs");
const os = require("os");
const path = require("path");
const { spawnSync } = require("child_process");

const repoRoot = path.resolve(__dirname, "..");
const pkg = require(path.join(repoRoot, "package.json"));
const npmCmd = process.platform === "win32" ? "npm.cmd" : "npm";

function quoteArg(arg) {
  const text = String(arg);
  return /[\s"&|<>^()%!]/.test(text) ? `"${text.replace(/"/g, '""')}"` : text;
}

const npmCliCandidates = [
  path.join(path.dirname(process.execPath), "node_modules", "npm", "bin", "npm-cli.js"),
  path.join(path.dirname(process.execPath), "..", "lib", "node_modules", "npm", "bin", "npm-cli.js")
];

function runNpm(args, cwd) {
  const options = { cwd, encoding: "utf8" };
  for (const candidate of npmCliCandidates) {
    if (fs.existsSync(candidate)) {
      return spawnSync(process.execPath, [candidate, ...args], options);
    }
  }
  if (process.platform === "win32") {
    const line = [npmCmd, ...args].map(quoteArg).join(" ");
    return spawnSync(process.env.ComSpec || "cmd.exe", ["/d", "/c", line], options);
  }
  return spawnSync(npmCmd, args, options);
}

function runFailure(result, label) {
  return `${label} failed (status=${result.status}): stdout=${result.stdout || ""} stderr=${result.stderr || ""}`;
}

const tempRoot = fs.mkdtempSync(path.join(os.tmpdir(), "powershell-skills-pack-"));

try {
  const pack = runNpm(["pack", "--json", "--pack-destination", tempRoot], repoRoot);
  assert.strictEqual(pack.status, 0, runFailure(pack, "npm pack"));
  let packInfo;
  try {
    packInfo = JSON.parse(pack.stdout)[0];
  } catch (error) {
    throw new Error(`npm pack --json did not produce JSON: ${error.message}; stdout=${pack.stdout}`);
  }

  const packedFiles = new Set(packInfo.files.map((file) => file.path.replace(/\\/g, "/")));
  const requiredFiles = [
    "package.json",
    "index.js",
    "cordis.patch.yml",
    "bin/powershell-skills.cjs",
    "adapters/codex/powershell-command-runner/SKILL.md",
    "adapters/claude-code/powershell-command-runner/SKILL.md",
    "adapters/dsh/powershell-command-runner/SKILL.md",
    "adapters/agents/powershell-command-runner/SKILL.md",
    "core/scripts/Invoke-AgentCommand.ps1",
    "core/scripts/Invoke-AgentPowerShell.ps1",
    "core/scripts/AgentExperience.Common.ps1",
    "core/scripts/Add-AgentLesson.ps1",
    "core/scripts/Get-AgentExperience.ps1",
    "core/scripts/Get-AgentExperienceReport.ps1",
    "core/scripts/Optimize-AgentExperience.ps1",
    "core/scripts/Export-AgentExperience.ps1",
    "scripts/install-skill-global.ps1"
  ];
  for (const file of requiredFiles) {
    assert.ok(packedFiles.has(file), `tarball is missing required file: ${file}`);
  }
  assert.ok(!packedFiles.has("tests/npm-cli-smoke.cjs"), "tarball should not ship the test suite");

  const installDir = path.join(tempRoot, "app");
  fs.mkdirSync(installDir, { recursive: true });
  fs.writeFileSync(path.join(installDir, "package.json"), JSON.stringify({ name: "pack-smoke", private: true }));

  const install = runNpm(
    ["install", "--no-audit", "--no-fund", "--ignore-scripts", "--legacy-peer-deps", path.join(tempRoot, packInfo.filename)],
    installDir
  );
  assert.strictEqual(install.status, 0, runFailure(install, "npm install tarball"));

  const installedRoot = path.join(installDir, "node_modules", "@agent-shells", "powershell-skills");
  const cli = path.join(installedRoot, "bin", "powershell-skills.cjs");
  assert.ok(fs.existsSync(cli), "installed package is missing the CLI entry");

  const version = spawnSync(process.execPath, [cli, "--version"], { encoding: "utf8" });
  assert.strictEqual(version.status, 0, runFailure(version, "installed CLI --version"));
  assert.strictEqual(version.stdout.trim(), pkg.version, "installed CLI version should match package.json");

  const homes = {};
  for (const target of ["codex", "claude", "dsh", "agents"]) {
    homes[target] = path.join(tempRoot, `home-${target}`);
    fs.mkdirSync(homes[target], { recursive: true });
  }
  const doctor = spawnSync(
    process.execPath,
    [
      cli,
      "doctor",
      "--json",
      "--codex-home", homes.codex,
      "--claude-home", homes.claude,
      "--dsh-home", homes.dsh,
      "--agents-home", homes.agents
    ],
    { encoding: "utf8" }
  );
  assert.strictEqual(doctor.status, 0, runFailure(doctor, "installed CLI doctor"));
  const doctorData = JSON.parse(doctor.stdout.trim());
  assert.match(doctorData.status, /^(ok|warn)$/, "doctor status should be ok or warn");
  const packageFilesCheck = doctorData.checks.find((check) => check.id === "package-files");
  assert.ok(packageFilesCheck && packageFilesCheck.status === "ok", "installed package should have all required files");

  console.log("[OK] package smoke tests passed");
} finally {
  fs.rmSync(tempRoot, { recursive: true, force: true });
}