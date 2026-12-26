#!/usr/bin/env node
"use strict";

const fs = require("fs");
const os = require("os");
const path = require("path");
const { spawnSync } = require("child_process");

const packageRoot = path.resolve(__dirname, "..");
const pkg = require(path.join(packageRoot, "package.json"));
const packageName = pkg.name;

const TARGET_ORDER = ["codex", "claude-code", "dsh", "agents"];
const TARGETS = {
  codex: {
    cliFlag: "--codex-home",
    optionKey: "codexHome",
    envVar: "CODEX_HOME",
    defaultDir: ".codex",
    checkId: "codex-skill",
    installedMessage: "Codex global skill is installed.",
    missingMessage: "Codex global skill is not installed."
  },
  "claude-code": {
    cliFlag: "--claude-home",
    optionKey: "claudeHome",
    envVar: "CLAUDE_HOME",
    defaultDir: ".claude",
    checkId: "claude-code-skill",
    installedMessage: "Claude Code global skill is installed.",
    missingMessage: "Claude Code global skill is not installed."
  },
  dsh: {
    cliFlag: "--dsh-home",
    optionKey: "dshHome",
    envVar: "DSH_HOME",
    defaultDir: ".dsh",
    checkId: "dsh-skill",
    installedMessage: "DeepSeek Harness global skill is installed.",
    missingMessage: "DeepSeek Harness global skill is not installed."
  },
  agents: {
    cliFlag: "--agents-home",
    optionKey: "agentsHome",
    envVar: "AGENTS_HOME",
    defaultDir: ".agents",
    checkId: "agents-skill",
    installedMessage: "Shared agents skill is installed (Pi, Oh My Pi, DeepSeek Harness).",
    missingMessage: "Shared agents skill is not installed."
  }
};
const TARGET_ALIASES = {
  claude: "claude-code",
  "deepseek-harness": "dsh",
  pi: "agents",
  omp: "agents",
  "oh-my-pi": "agents",
  "pi-desktop": "agents"
};
const INSTALLER_SCRIPT = path.join(packageRoot, "scripts", "install-skill-global.ps1");
const PACKAGE_MANIFEST = path.join(packageRoot, "scripts", "package-manifest.json");

function usage() {
  return [
    "Usage:",
    "  powershell-skills install [codex|claude-code|dsh|agents|all] [options]",
    "  powershell-skills doctor [options]",
    "  powershell-skills update [codex|claude-code|dsh|agents|all] [options]",
    "  powershell-skills --version",
    "",
    "Options:",
    "  --json                 Print machine-readable JSON.",
    "  --env                  Include PowerShell environment details in doctor output.",
    "  --codex-home <path>    Override Codex home for install/doctor.",
    "  --claude-home <path>   Override Claude Code home for install/doctor.",
    "  --dsh-home <path>      Override DeepSeek Harness home for install/doctor.",
    "  --agents-home <path>   Override shared agents home for install/doctor.",
    "  --powershell <path>    PowerShell executable to use for installer dispatch.",
    "  --force                Replace an existing unmanaged skill target.",
    "  --dry-run              Show update actions without running npm.",
    "  --skip-install         Update npm package without re-running skill installers.",
    "  --help                 Show help."
  ].join("\n");
}

function normalizeTarget(target) {
  if (!target) return "all";
  const value = String(target).trim().toLowerCase();
  return TARGET_ALIASES[value] || value;
}

function targetList(target) {
  const normalized = normalizeTarget(target);
  if (normalized === "all") return [...TARGET_ORDER];
  if (Object.prototype.hasOwnProperty.call(TARGETS, normalized)) return [normalized];
  throw new Error(`Unsupported target: ${target}`);
}

function parseArgs(argv) {
  const options = {
    json: false,
    env: false,
    dryRun: false,
    force: false,
    skipInstall: false,
    powershell: null
  };
  for (const target of Object.values(TARGETS)) {
    options[target.optionKey] = null;
  }
  const positionals = [];

  for (let i = 0; i < argv.length; i++) {
    const token = argv[i];
    const homeTarget = Object.values(TARGETS).find((target) => target.cliFlag === token);
    if (homeTarget) {
      i++;
      if (i >= argv.length) throw new Error(`${token} requires a value`);
      options[homeTarget.optionKey] = argv[i];
    } else if (token === "--json") {
      options.json = true;
    } else if (token === "--env") {
      options.env = true;
    } else if (token === "--dry-run") {
      options.dryRun = true;
    } else if (token === "--force") {
      options.force = true;
    } else if (token === "--skip-install") {
      options.skipInstall = true;
    } else if (token === "--powershell") {
      i++;
      if (i >= argv.length) throw new Error("--powershell requires a value");
      options.powershell = argv[i];
    } else if (token === "--help" || token === "-h") {
      options.help = true;
    } else if (token.startsWith("--")) {
      throw new Error(`Unknown option: ${token}`);
    } else {
      positionals.push(token);
    }
  }

  return { options, positionals };
}

function writeJson(value) {
  process.stdout.write(`${JSON.stringify(value, null, 2)}\n`);
}

function fail(message, options, exitCode = 1) {
  if (options && options.json) {
    writeJson({ status: "error", reason: message });
  } else {
    process.stderr.write(`${message}\n`);
  }
  process.exit(exitCode);
}

function resolveHome(targetName, options) {
  const target = TARGETS[targetName];
  const override = options[target.optionKey];
  if (override) return path.resolve(override);
  if (process.env[target.envVar]) return path.resolve(process.env[target.envVar]);
  return path.join(os.homedir(), target.defaultDir);
}

function readJsonIfExists(filePath) {
  try {
    return JSON.parse(fs.readFileSync(filePath, "utf8"));
  } catch {
    return null;
  }
}

function loadRequiredFiles() {
  const manifest = readJsonIfExists(PACKAGE_MANIFEST);
  if (!manifest || !Array.isArray(manifest.requiredFiles)) return null;
  return manifest.requiredFiles;
}

function findDshPluginProfiles(dshHome) {
  const profilesDir = path.join(dshHome, "profiles");
  let entries = [];
  try {
    entries = fs.readdirSync(profilesDir, { withFileTypes: true });
  } catch {
    return [];
  }
  const found = [];
  for (const entry of entries) {
    if (!entry.isDirectory()) continue;
    const profileDir = path.join(profilesDir, entry.name);
    const manifest = readJsonIfExists(path.join(profileDir, "package.json"));
    if (!manifest) continue;
    const declared = manifest.dependencies ? manifest.dependencies[packageName] : undefined;
    const bundles = manifest.dsh && manifest.dsh.profile && Array.isArray(manifest.dsh.profile.bundles) ? manifest.dsh.profile.bundles : [];
    const bundled = bundles.includes(packageName);
    if (!declared && !bundled) continue;
    const installedManifest = readJsonIfExists(path.join(profileDir, "node_modules", ...packageName.split("/"), "package.json"));
    found.push({
      profile: entry.name,
      declared: declared || null,
      installed: installedManifest && installedManifest.version ? installedManifest.version : null,
      bundled
    });
  }
  return found.sort((left, right) => left.profile.localeCompare(right.profile));
}

function defaultPowerShell() {
  if (process.platform === "win32") return "powershell.exe";
  return "pwsh";
}

function npmExecutable() {
  return process.platform === "win32" ? "npm.cmd" : "npm";
}

function quoteCmdArgument(value) {
  const text = String(value);
  if (text.length === 0) return "\"\"";
  if (!/[ \t&()^|<>"]/ .test(text)) return text;
  return `"${text.replace(/"/g, "\"\"")}"`;
}

function shouldUseCmdWrapper(file) {
  const text = String(file);
  return process.platform === "win32" && (text === "powershell-skills" || /\.(cmd|bat)$/i.test(text));
}

function spawnPortable(file, args, cwd, options = {}) {
  let command = file;
  let commandArgs = args;

  if (shouldUseCmdWrapper(file)) {
    command = process.env.ComSpec || "cmd.exe";
    commandArgs = ["/d", "/s", "/c", [file, ...args].map(quoteCmdArgument).join(" ")];
  }

  return spawnSync(command, commandArgs, {
    cwd,
    encoding: "utf8",
    stdio: options.stdio || "pipe",
    windowsHide: true
  });
}

function runCapture(file, args, cwd) {
  return spawnPortable(file, args, cwd);
}

function extractJson(text) {
  const raw = String(text || "").trim();
  if (!raw) throw new Error("Command produced no JSON output");

  try {
    return JSON.parse(raw);
  } catch (_) {
    const first = raw.indexOf("{");
    const last = raw.lastIndexOf("}");
    if (first >= 0 && last > first) {
      return JSON.parse(raw.slice(first, last + 1));
    }
    throw new Error(`Command produced invalid JSON: ${raw}`);
  }
}

function installOne(target, options) {
  if (!fs.existsSync(INSTALLER_SCRIPT)) {
    throw new Error(`Missing installer script: ${INSTALLER_SCRIPT}`);
  }

  const ps = options.powershell || defaultPowerShell();
  const psArgs = ["-NoProfile", "-ExecutionPolicy", "Bypass", "-File", INSTALLER_SCRIPT, "-Target", target];
  const homeOverride = options[TARGETS[target].optionKey];
  if (homeOverride) {
    psArgs.push("-TargetHome", homeOverride);
  }
  if (options.force) {
    psArgs.push("-Force");
  }

  const result = runCapture(ps, psArgs, packageRoot);
  if (result.error) {
    throw new Error(`Failed to start PowerShell installer: ${result.error.message}`);
  }

  let data;
  try {
    data = extractJson(result.stdout);
  } catch (error) {
    throw new Error(`${target} installer JSON parse failed: ${error.message}; stderr=${result.stderr || ""}`);
  }

  if (result.status !== 0 || data.status !== "success") {
    const reason = data.reason || result.stderr || `installer exit code ${result.status}`;
    throw new Error(`${target} install failed: ${reason}`);
  }

  data.target_agent = target;
  return data;
}

function commandInstall(positionals, options) {
  const requestedTarget = positionals[0] || "all";
  let targets;
  try {
    targets = targetList(requestedTarget);
  } catch (error) {
    fail(error.message, options);
  }

  const results = [];
  try {
    for (const target of targets) {
      results.push(installOne(target, options));
    }
  } catch (error) {
    fail(error.message, options);
  }

  if (options.json) {
    if (results.length === 1) {
      writeJson(results[0]);
    } else {
      writeJson({
        status: "success",
        mode: "multi-install",
        results
      });
    }
    return;
  }

  for (const result of results) {
    process.stdout.write(`[OK] installed ${result.target_agent}: ${result.target}\n`);
  }
}

function addCheck(checks, id, status, message, details = {}) {
  checks.push({ id, status, message, ...details });
}

function probePowerShellEnvironment(executable, cwd) {
  const script = [
    "$o = @{};",
    "$o.ps_version = $PSVersionTable.PSVersion.ToString();",
    "$o.edition = [string]$PSVersionTable.PSEdition;",
    "try { $o.console_code_page = [Console]::OutputEncoding.CodePage } catch { $o.console_code_page = $null };",
    "$o.ansi_code_page = [System.Globalization.CultureInfo]::CurrentCulture.TextInfo.ANSICodePage;",
    "$o.culture = [System.Globalization.CultureInfo]::CurrentCulture.Name;",
    "try { $o.execution_policy = (Get-ExecutionPolicy).ToString() } catch { $o.execution_policy = $null };",
    "$m = Get-Module -ListAvailable PSReadLine | Sort-Object Version -Descending | Select-Object -First 1;",
    "if ($m) { $o.psreadline = $m.Version.ToString() } else { $o.psreadline = $null };",
    "$o | ConvertTo-Json -Compress"
  ].join(" ");
  const result = runCapture(executable, ["-NoProfile", "-Command", script], cwd);
  if (result.error || result.status !== 0) {
    return { command: executable, available: false, reason: result.error ? result.error.message : (result.stderr || "exit " + result.status).trim() };
  }
  try {
    const data = JSON.parse(result.stdout.trim());
    return { command: executable, available: true, ...data };
  } catch (error) {
    return { command: executable, available: false, reason: "could not parse probe output: " + error.message };
  }
}

function commandDoctor(options) {
  const checks = [];
  const requiredFiles = loadRequiredFiles();
  if (!requiredFiles) {
    addCheck(checks, "package-files", "error", "Required package file manifest is missing or invalid.", { missing: ["scripts/package-manifest.json"] });
  } else {
    const missingFiles = requiredFiles.filter((relativePath) => !fs.existsSync(path.join(packageRoot, relativePath)));
    if (missingFiles.length === 0) {
      addCheck(checks, "package-files", "ok", "Required package files are present.");
    } else {
      addCheck(checks, "package-files", "error", "Required package files are missing.", { missing: missingFiles });
    }
  }

  addCheck(checks, "node", "ok", `Node ${process.version} is running.`);

  const npmResult = runCapture(npmExecutable(), ["--version"], packageRoot);
  if (npmResult.error || npmResult.status !== 0) {
    addCheck(checks, "npm", "warn", "npm is not available on PATH.", { reason: npmResult.error ? npmResult.error.message : npmResult.stderr });
  } else {
    addCheck(checks, "npm", "ok", `npm ${npmResult.stdout.trim()} is available.`);
  }

  const ps = options.powershell || defaultPowerShell();
  const psResult = runCapture(ps, ["-NoProfile", "-Command", "($PSVersionTable.PSVersion).ToString()"], packageRoot);
  if (psResult.error || psResult.status !== 0) {
    addCheck(checks, "powershell", "error", `${ps} is not available.`, { reason: psResult.error ? psResult.error.message : psResult.stderr });
  } else {
    addCheck(checks, "powershell", "ok", `${ps} ${psResult.stdout.trim()} is available.`);
  }

  const pwshResult = runCapture("pwsh", ["-NoProfile", "-Command", "($PSVersionTable.PSVersion).ToString()"], packageRoot);
  if (pwshResult.error || pwshResult.status !== 0) {
    addCheck(checks, "pwsh", "warn", "PowerShell 7 (pwsh) is not available on PATH.", { reason: pwshResult.error ? pwshResult.error.message : pwshResult.stderr });
  } else {
    addCheck(checks, "pwsh", "ok", `pwsh ${pwshResult.stdout.trim()} is available.`);
  }

  for (const targetName of TARGET_ORDER) {
    const target = TARGETS[targetName];
    const home = resolveHome(targetName, options);
    const skillPath = path.join(home, "skills", "powershell-command-runner", "SKILL.md");

    if (targetName === "dsh") {
      const dshPluginProfiles = findDshPluginProfiles(home);
      const activeDshProfiles = dshPluginProfiles.filter((profile) => profile.bundled);
      const inactiveDshProfiles = dshPluginProfiles.filter((profile) => !profile.bundled);
      const describeProfiles = (profiles) => profiles.map((profile) => `${profile.profile}${profile.installed ? ` (${profile.installed})` : ""}`).join(", ");
      if (fs.existsSync(skillPath)) {
        addCheck(checks, target.checkId, "ok", target.installedMessage, { path: skillPath });
      } else if (dshPluginProfiles.length === 0) {
        addCheck(checks, target.checkId, "warn", target.missingMessage, { path: skillPath });
      }
      if (activeDshProfiles.length > 0) {
        const suffix = inactiveDshProfiles.length > 0 ? ` Inactive plugin dependency in: ${describeProfiles(inactiveDshProfiles)}.` : "";
        addCheck(checks, "dsh-plugin", "ok", `DeepSeek Harness plugin is active in profile(s): ${describeProfiles(activeDshProfiles)}.${suffix}`, { profiles: dshPluginProfiles });
      } else if (inactiveDshProfiles.length > 0) {
        addCheck(checks, "dsh-plugin", "warn", `DeepSeek Harness plugin dependency is present but not registered as a profile bundle in: ${describeProfiles(inactiveDshProfiles)}. Reinstall with a versioned package name, e.g. dsh plugin --profile <name> add ${packageName}@${pkg.version}.`, { profiles: dshPluginProfiles });
      }
      continue;
    }

    const installed = fs.existsSync(skillPath);
    addCheck(checks, target.checkId, installed ? "ok" : "warn", installed ? target.installedMessage : target.missingMessage, { path: skillPath });
  }

  const hasError = checks.some((check) => check.status === "error");
  const hasWarn = checks.some((check) => check.status === "warn");
  const status = hasError ? "error" : hasWarn ? "warn" : "ok";
  const payload = {
    status,
    package: {
      name: packageName,
      version: pkg.version,
      root: packageRoot
    },
    checks
  };
  if (options.env) {
    payload.environment = {
      powershell: probePowerShellEnvironment(ps, packageRoot),
      pwsh: probePowerShellEnvironment("pwsh", packageRoot)
    };
  }

  if (options.json) {
    writeJson(payload);
  } else {
    process.stdout.write(`powershell-skills ${pkg.version}: ${status}\n`);
    for (const check of checks) {
      process.stdout.write(`[${check.status.toUpperCase()}] ${check.id}: ${check.message}\n`);
    }
    if (payload.environment) {
      for (const [label, info] of Object.entries(payload.environment)) {
        const detail = info && info.available
          ? `PS ${info.ps_version} (${info.edition || "Desktop"}) | Console CP ${info.console_code_page} | ANSI CP ${info.ansi_code_page} | Culture ${info.culture} | PSReadLine ${info.psreadline || "n/a"} | ExecutionPolicy ${info.execution_policy || "n/a"}`
          : `not available (${info && info.reason ? info.reason : "unknown"})`;
        process.stdout.write(`[ENV] ${label}: ${detail}\n`);
      }
    }
  }

  if (hasError) process.exit(1);
}

function commandUpdate(positionals, options) {
  const requestedTarget = positionals[0] || "all";
  try {
    targetList(requestedTarget);
  } catch (error) {
    fail(error.message, options);
  }

  const normalizedTarget = normalizeTarget(requestedTarget);
  const npmCommandDisplay = ["npm", "install", "-g", `${packageName}@latest`];
  const installCommandDisplay = ["powershell-skills", "install", normalizedTarget];

  for (const targetName of TARGET_ORDER) {
    const target = TARGETS[targetName];
    if (options[target.optionKey]) installCommandDisplay.push(target.cliFlag, options[target.optionKey]);
  }
  if (options.force) installCommandDisplay.push("--force");

  if (options.dryRun) {
    const payload = {
      status: "dry-run",
      npm_command: npmCommandDisplay,
      install_command: options.skipInstall ? null : installCommandDisplay
    };
    if (options.json) {
      writeJson(payload);
    } else {
      process.stdout.write(`${payload.npm_command.join(" ")}\n`);
      if (payload.install_command) process.stdout.write(`${payload.install_command.join(" ")}\n`);
    }
    return;
  }

  const npmResult = spawnPortable(npmExecutable(), ["install", "-g", `${packageName}@latest`], packageRoot, {
    stdio: options.json ? "pipe" : "inherit"
  });
  if (npmResult.error || npmResult.status !== 0) {
    fail(`npm update failed: ${npmResult.error ? npmResult.error.message : npmResult.stderr || npmResult.status}`, options);
  }

  if (options.skipInstall) {
    if (options.json) writeJson({ status: "success", npm_command: npmCommandDisplay, install_command: null });
    return;
  }

  const installArgs = ["install", normalizedTarget];
  for (const targetName of TARGET_ORDER) {
    const target = TARGETS[targetName];
    if (options[target.optionKey]) installArgs.push(target.cliFlag, options[target.optionKey]);
  }
  if (options.force) installArgs.push("--force");
  if (options.json) installArgs.push("--json");

  const installResult = spawnPortable("powershell-skills", installArgs, packageRoot, {
    stdio: options.json ? "pipe" : "inherit"
  });
  if (installResult.error || installResult.status !== 0) {
    fail(`post-update install failed: ${installResult.error ? installResult.error.message : installResult.stderr || installResult.status}`, options);
  }

  if (options.json) {
    writeJson({
      status: "success",
      npm_command: npmCommandDisplay,
      install_command: installCommandDisplay,
      install_result: installResult.stdout ? extractJson(installResult.stdout) : null
    });
  }
}

function main() {
  const argv = process.argv.slice(2);
  if (argv.length === 0) {
    process.stdout.write(`${usage()}\n`);
    return;
  }

  if (argv.length === 1 && (argv[0] === "--version" || argv[0] === "-v" || argv[0] === "version")) {
    process.stdout.write(`${pkg.version}\n`);
    return;
  }
  if (argv.length === 1 && (argv[0] === "--help" || argv[0] === "-h" || argv[0] === "help")) {
    process.stdout.write(`${usage()}\n`);
    return;
  }

  const command = argv[0];
  let parsed;
  try {
    parsed = parseArgs(argv.slice(1));
  } catch (error) {
    fail(error.message, null);
  }

  if (parsed.options.help) {
    process.stdout.write(`${usage()}\n`);
    return;
  }

  if (command === "install") {
    commandInstall(parsed.positionals, parsed.options);
  } else if (command === "doctor") {
    commandDoctor(parsed.options);
  } else if (command === "update") {
    commandUpdate(parsed.positionals, parsed.options);
  } else {
    fail(`Unknown command: ${command}`, parsed.options);
  }
}

main();
