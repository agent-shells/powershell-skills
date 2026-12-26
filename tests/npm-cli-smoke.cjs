"use strict";

const assert = require("assert");
const fs = require("fs");
const os = require("os");
const path = require("path");
const { spawnSync } = require("child_process");

const repoRoot = path.resolve(__dirname, "..");
const cliPath = path.join(repoRoot, "bin", "powershell-skills.cjs");
const pkg = require(path.join(repoRoot, "package.json"));

function runCli(args, options = {}) {
  const result = spawnSync(process.execPath, [cliPath, ...args], {
    cwd: repoRoot,
    encoding: "utf8",
    ...options
  });
  return result;
}

function assertExit(result, expected, label) {
  assert.strictEqual(
    result.status,
    expected,
    `${label} exit code. stdout=${result.stdout} stderr=${result.stderr}`
  );
}

function parseJson(result, label) {
  try {
    return JSON.parse(result.stdout.trim());
  } catch (error) {
    throw new Error(`${label} did not produce JSON. stdout=${result.stdout} stderr=${result.stderr}`);
  }
}

function tempDir(name) {
  return fs.mkdtempSync(path.join(os.tmpdir(), `powershell-skills-${name}-`));
}

function removeDir(dir) {
  if (dir && fs.existsSync(dir)) {
    fs.rmSync(dir, { recursive: true, force: true });
  }
}

const tempRoots = [];

try {
  const version = runCli(["--version"]);
  assertExit(version, 0, "--version");
  assert.strictEqual(version.stdout.trim(), pkg.version, "CLI version should match package.json");

  const help = runCli(["--help"]);
  assertExit(help, 0, "--help");
  assert.match(help.stdout, /Usage:/, "help should include usage");

  const doctorCodexHome = tempDir("doctor-codex");
  const doctorClaudeHome = tempDir("doctor-claude");
  const doctorDshHome = tempDir("doctor-dsh");
  const doctorAgentsHome = tempDir("doctor-agents");
  tempRoots.push(doctorCodexHome, doctorClaudeHome, doctorDshHome, doctorAgentsHome);
  const doctor = runCli([
    "doctor",
    "--json",
    "--codex-home",
    doctorCodexHome,
    "--claude-home",
    doctorClaudeHome,
    "--dsh-home",
    doctorDshHome,
    "--agents-home",
    doctorAgentsHome
  ]);
  assertExit(doctor, 0, "doctor --json");
  const doctorData = parseJson(doctor, "doctor --json");
  assert.match(doctorData.status, /^(ok|warn)$/);
  assert.strictEqual(doctorData.package.name, pkg.name);
  assert.strictEqual(doctorData.package.version, pkg.version);
  assert.ok(Array.isArray(doctorData.checks), "doctor checks should be an array");
  assert.ok(doctorData.checks.some((check) => check.id === "package-files" && check.status === "ok"), "doctor should verify package files");
  assert.ok(doctorData.checks.some((check) => check.id === "npm" && check.status === "ok"), "doctor should detect npm");
  assert.ok(!doctorData.checks.some((check) => check.id === "dsh-plugin"), "doctor should not report a DSH plugin without profiles");
  assert.strictEqual(doctorData.environment, undefined, "doctor without --env should not include environment details");

  const doctorEnv = runCli([
    "doctor",
    "--json",
    "--env",
    "--codex-home",
    doctorCodexHome,
    "--claude-home",
    doctorClaudeHome,
    "--dsh-home",
    doctorDshHome,
    "--agents-home",
    doctorAgentsHome
  ]);
  assertExit(doctorEnv, 0, "doctor --json --env");
  const doctorEnvData = parseJson(doctorEnv, "doctor --json --env");
  assert.ok(doctorEnvData.environment && doctorEnvData.environment.powershell, "doctor --env should include a powershell environment probe");
  assert.ok(doctorEnvData.environment.pwsh, "doctor --env should include a pwsh environment probe");
  assert.strictEqual(typeof doctorEnvData.environment.powershell.available, "boolean", "powershell probe should report availability");
  if (doctorEnvData.environment.powershell.available) {
    assert.ok(doctorEnvData.environment.powershell.ps_version, "powershell probe should report ps_version");
    assert.ok(Number.isInteger(doctorEnvData.environment.powershell.ansi_code_page), "powershell probe should report ansi_code_page");
    assert.ok(doctorEnvData.environment.powershell.culture, "powershell probe should report culture");
  }
  const doctorEnvText = runCli(["doctor", "--env", "--codex-home", doctorCodexHome, "--claude-home", doctorClaudeHome, "--dsh-home", doctorDshHome, "--agents-home", doctorAgentsHome]);
  assertExit(doctorEnvText, 0, "doctor --env (text)");
  assert.match(doctorEnvText.stdout, /\[ENV\] powershell:/, "doctor --env text output should include the powershell environment line");

  const pluginDshHome = tempDir("doctor-dsh-plugin");
  tempRoots.push(pluginDshHome);
  const pluginProfileDir = path.join(pluginDshHome, "profiles", "web");
  fs.mkdirSync(path.join(pluginProfileDir, "node_modules", "@agent-shells", "powershell-skills"), { recursive: true });
  fs.writeFileSync(
    path.join(pluginProfileDir, "package.json"),
    JSON.stringify({
      name: "dsh-profile-web",
      private: true,
      dependencies: { [pkg.name]: "0.7.1" },
      dsh: { profile: { bundles: ["@deepseek-ai/dsh-base", pkg.name] } }
    })
  );
  fs.writeFileSync(
    path.join(pluginProfileDir, "node_modules", "@agent-shells", "powershell-skills", "package.json"),
    JSON.stringify({ name: pkg.name, version: "0.7.1" })
  );
  const doctorPlugin = runCli([
    "doctor",
    "--json",
    "--codex-home",
    doctorCodexHome,
    "--claude-home",
    doctorClaudeHome,
    "--dsh-home",
    pluginDshHome
  ]);
  assertExit(doctorPlugin, 0, "doctor --json (DSH plugin)");
  const doctorPluginData = parseJson(doctorPlugin, "doctor --json (DSH plugin)");
  const pluginCheck = doctorPluginData.checks.find((check) => check.id === "dsh-plugin");
  assert.ok(pluginCheck && pluginCheck.status === "ok", "doctor should detect an active DSH plugin profile");
  assert.strictEqual(pluginCheck.profiles[0].profile, "web");
  assert.strictEqual(pluginCheck.profiles[0].installed, "0.7.1");
  assert.ok(!doctorPluginData.checks.some((check) => check.id === "dsh-skill"), "doctor should not warn about the disk skill when the plugin is active");

  const staleDshHome = tempDir("doctor-dsh-stale");
  tempRoots.push(staleDshHome);
  const staleProfileDir = path.join(staleDshHome, "profiles", "web");
  fs.mkdirSync(path.join(staleProfileDir, "node_modules", "@agent-shells", "powershell-skills"), { recursive: true });
  fs.writeFileSync(
    path.join(staleProfileDir, "package.json"),
    JSON.stringify({
      name: "dsh-profile-web",
      private: true,
      dependencies: { [pkg.name]: "^0.5.1" },
      dsh: { profile: { bundles: ["@deepseek-ai/dsh-base"] } }
    })
  );
  fs.writeFileSync(
    path.join(staleProfileDir, "node_modules", "@agent-shells", "powershell-skills", "package.json"),
    JSON.stringify({ name: pkg.name, version: "0.5.1" })
  );
  const doctorStale = runCli([
    "doctor",
    "--json",
    "--codex-home",
    doctorCodexHome,
    "--claude-home",
    doctorClaudeHome,
    "--dsh-home",
    staleDshHome
  ]);
  assertExit(doctorStale, 0, "doctor --json (stale DSH plugin)");
  const doctorStaleData = parseJson(doctorStale, "doctor --json (stale DSH plugin)");
  const staleCheck = doctorStaleData.checks.find((check) => check.id === "dsh-plugin");
  assert.ok(staleCheck && staleCheck.status === "warn", "doctor should warn when the DSH plugin dependency is not an active bundle");
  assert.match(staleCheck.message, /not registered as a profile bundle/);
  assert.ok(!doctorStaleData.checks.some((check) => check.id === "dsh-skill"), "doctor should not add the disk-skill warning when a plugin profile exists");

  const codexHome = tempDir("codex-home");
  tempRoots.push(codexHome);
  const codexInstall = runCli(["install", "codex", "--codex-home", codexHome, "--json"]);
  assertExit(codexInstall, 0, "install codex");
  const codexInstallData = parseJson(codexInstall, "install codex");
  assert.strictEqual(codexInstallData.status, "success");
  assert.ok(fs.existsSync(path.join(codexHome, "skills", "powershell-command-runner", "SKILL.md")), "Codex SKILL.md should be installed");

  const claudeHome = tempDir("claude-home");
  tempRoots.push(claudeHome);
  const claudeInstall = runCli(["install", "claude-code", "--claude-home", claudeHome, "--json"]);
  assertExit(claudeInstall, 0, "install claude-code");
  const claudeInstallData = parseJson(claudeInstall, "install claude-code");
  assert.strictEqual(claudeInstallData.status, "success");
  assert.ok(fs.existsSync(path.join(claudeHome, "skills", "powershell-command-runner", "SKILL.md")), "Claude Code SKILL.md should be installed");

  const dshHome = tempDir("dsh-home");
  tempRoots.push(dshHome);
  const dshInstall = runCli(["install", "dsh", "--dsh-home", dshHome, "--json"]);
  assertExit(dshInstall, 0, "install dsh");
  const dshInstallData = parseJson(dshInstall, "install dsh");
  assert.strictEqual(dshInstallData.status, "success");
  const dshSkillPath = path.join(dshHome, "skills", "powershell-command-runner", "SKILL.md");
  assert.ok(fs.existsSync(dshSkillPath), "DSH SKILL.md should be installed");
  assert.ok(
    fs.existsSync(path.join(dshHome, "skills", "powershell-command-runner", "core", "execution-contract.md")),
    "DSH install should bundle core/"
  );
  const dshSkillText = fs.readFileSync(dshSkillPath, "utf8");
  assert.ok(!dshSkillText.includes("../../../core"), "DSH SKILL.md should not keep repo-relative core references");
  assert.ok(dshSkillText.includes("core/execution-contract.md"), "DSH SKILL.md should reference skill-relative core paths");
  const dshSkillBytes = fs.readFileSync(dshSkillPath);
  assert.ok(
    !(dshSkillBytes[0] === 0xef && dshSkillBytes[1] === 0xbb && dshSkillBytes[2] === 0xbf),
    "DSH SKILL.md must not start with a UTF-8 BOM; DSH ignores frontmatter behind a BOM"
  );

  const agentsHome = tempDir("agents-home");
  tempRoots.push(agentsHome);
  const agentsInstall = runCli(["install", "agents", "--agents-home", agentsHome, "--json"]);
  assertExit(agentsInstall, 0, "install agents");
  const agentsInstallData = parseJson(agentsInstall, "install agents");
  assert.strictEqual(agentsInstallData.status, "success");
  const agentsSkillPath = path.join(agentsHome, "skills", "powershell-command-runner", "SKILL.md");
  assert.ok(fs.existsSync(agentsSkillPath), "agents SKILL.md should be installed");
  assert.ok(
    fs.existsSync(path.join(agentsHome, "skills", "powershell-command-runner", "core", "execution-contract.md")),
    "agents install should bundle core/"
  );
  const agentsSkillText = fs.readFileSync(agentsSkillPath, "utf8");
  assert.ok(!agentsSkillText.includes("../../../core"), "agents SKILL.md should not keep repo-relative core references");
  assert.ok(agentsSkillText.includes("core/execution-contract.md"), "agents SKILL.md should reference skill-relative core paths");
  const agentsSkillBytes = fs.readFileSync(agentsSkillPath);
  assert.ok(
    !(agentsSkillBytes[0] === 0xef && agentsSkillBytes[1] === 0xbb && agentsSkillBytes[2] === 0xbf),
    "agents SKILL.md must not start with a UTF-8 BOM"
  );

  const piAliasInstall = runCli(["install", "pi", "--agents-home", agentsHome, "--json"]);
  assertExit(piAliasInstall, 0, "install pi (agents alias)");
  const piAliasData = parseJson(piAliasInstall, "install pi");
  assert.strictEqual(piAliasData.status, "success");
  assert.strictEqual(piAliasData.target_agent, "agents");

  const allCodexHome = tempDir("all-codex-home");
  const allClaudeHome = tempDir("all-claude-home");
  const allDshHome = tempDir("all-dsh-home");
  const allAgentsHome = tempDir("all-agents-home");
  tempRoots.push(allCodexHome, allClaudeHome, allDshHome, allAgentsHome);
  const allInstall = runCli([
    "install",
    "all",
    "--codex-home",
    allCodexHome,
    "--claude-home",
    allClaudeHome,
    "--dsh-home",
    allDshHome,
    "--agents-home",
    allAgentsHome,
    "--json"
  ]);
  assertExit(allInstall, 0, "install all");
  const allInstallData = parseJson(allInstall, "install all");
  assert.strictEqual(allInstallData.status, "success");
  assert.strictEqual(allInstallData.results.length, 4);

  const updateDryRun = runCli(["update", "--dry-run", "--json"]);
  assertExit(updateDryRun, 0, "update --dry-run --json");
  const updateDryRunData = parseJson(updateDryRun, "update --dry-run --json");
  assert.strictEqual(updateDryRunData.status, "dry-run");
  assert.deepStrictEqual(updateDryRunData.npm_command, ["npm", "install", "-g", `${pkg.name}@latest`]);
  assert.deepStrictEqual(updateDryRunData.install_command, ["powershell-skills", "install", "all"]);
} finally {
  for (const dir of tempRoots.reverse()) {
    removeDir(dir);
  }
}

console.log("[OK] npm CLI smoke tests passed");
