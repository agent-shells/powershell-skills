#!/usr/bin/env node
"use strict";

const fs = require("fs");
const path = require("path");

const root = path.resolve(__dirname, "..");
const errors = [];
let checks = 0;

function check(name, condition, message) {
  checks += 1;
  if (!condition) errors.push(`${name}: ${message}`);
}

function relative(p) {
  return path.relative(root, p).split(path.sep).join("/");
}

const pkgPath = path.join(root, "package.json");
check("package", fs.existsSync(pkgPath), "package.json is missing");
if (errors.length === 0) {
  const pkg = JSON.parse(fs.readFileSync(pkgPath, "utf8"));
  check("package", pkg.name === "@agent-shells/powershell-skills", `unexpected package name ${pkg.name}`);
  check("package", /^\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?$/.test(String(pkg.version)), `invalid version ${pkg.version}`);
  const binPath = pkg.bin && pkg.bin["powershell-skills"];
  check("package", Boolean(binPath) && fs.existsSync(path.join(root, binPath)), "bin.powershell-skills is missing");
  check("package", typeof pkg.main === "string" && fs.existsSync(path.join(root, pkg.main)), "main entry is missing");

  const keywords = Array.isArray(pkg.keywords) ? pkg.keywords : [];
  check("dsh", keywords.includes("dsh-plugin"), "keywords must include dsh-plugin");
  check("pi", keywords.includes("pi-package"), "keywords must include pi-package");

  const dshPatch = pkg.dsh && pkg.dsh.bundle && pkg.dsh.bundle.patch;
  check("dsh", typeof dshPatch === "string" && fs.existsSync(path.resolve(root, dshPatch)), "dsh.bundle.patch does not exist");

  const piSkills = pkg.pi && pkg.pi.skills;
  check("pi", Array.isArray(piSkills) && piSkills.length > 0, "pi.skills must list at least one directory");
  if (Array.isArray(piSkills)) {
    for (const skillPath of piSkills) {
      const resolved = path.resolve(root, skillPath);
      const ok = fs.existsSync(resolved) && fs.statSync(resolved).isDirectory();
      check("pi", ok, `pi.skills entry does not exist: ${skillPath}`);
      if (ok) {
        const hasSkill = fs.readdirSync(resolved, { withFileTypes: true })
          .some((entry) => entry.isDirectory() && fs.existsSync(path.join(resolved, entry.name, "SKILL.md")));
        check("pi", hasSkill, `pi.skills entry has no <name>/SKILL.md: ${skillPath}`);
      }
    }
  }

  const manifestPath = path.join(root, "scripts", "package-manifest.json");
  let manifest = null;
  if (!fs.existsSync(manifestPath)) {
    check("manifest", false, "scripts/package-manifest.json is missing");
  } else {
    try {
      manifest = JSON.parse(fs.readFileSync(manifestPath, "utf8"));
      check("manifest", Array.isArray(manifest.requiredFiles) && manifest.requiredFiles.length > 0, "package-manifest.json must list requiredFiles");
    } catch (error) {
      check("manifest", false, `package-manifest.json is invalid: ${error.message}`);
    }
  }
  if (manifest && Array.isArray(manifest.requiredFiles)) {
    for (const requiredFile of manifest.requiredFiles) {
      const exists = typeof requiredFile === "string" && fs.existsSync(path.resolve(root, requiredFile));
      check("manifest", exists, `required package file is missing: ${requiredFile}`);
    }
  }

  const adaptersDir = path.join(root, "adapters");
  const adapterNames = fs.readdirSync(adaptersDir, { withFileTypes: true })
    .filter((entry) => entry.isDirectory())
    .map((entry) => entry.name)
    .sort();
  check("adapters", adapterNames.length >= 4, `expected at least 4 adapters, found ${adapterNames.length}`);

  const allowedFrontmatterKeys = new Set([
    "name",
    "description",
    "license",
    "compatibility",
    "metadata",
    "allowed-tools",
    "disable-model-invocation",
    "user-invocable",
  ]);

  for (const adapterName of adapterNames) {
    const skillFile = path.join(adaptersDir, adapterName, "powershell-command-runner", "SKILL.md");
    const label = relative(skillFile);
    check(label, fs.existsSync(skillFile), "SKILL.md is missing");
    if (!fs.existsSync(skillFile)) continue;
    const bytes = fs.readFileSync(skillFile);
    const hasBom = bytes.length >= 3 && bytes[0] === 0xef && bytes[1] === 0xbb && bytes[2] === 0xbf;
    check(label, !hasBom, "SKILL.md must not start with a UTF-8 BOM");
    const text = bytes.toString("utf8").replace(/^\uFEFF/, "");
    const match = /^---\r?\n([\s\S]*?)\r?\n---(?:\r?\n|$)/.exec(text);
    check(label, Boolean(match), "SKILL.md must begin with --- delimited frontmatter");
    if (!match) continue;
    const fields = {};
    for (const line of match[1].split(/\r?\n/)) {
      const kv = /^([A-Za-z0-9-]+):\s*(.*)$/.exec(line);
      if (!kv) {
        if (line.trim()) check(label, false, `unexpected frontmatter line: ${line}`);
        continue;
      }
      if (!allowedFrontmatterKeys.has(kv[1])) check(label, false, `unexpected frontmatter key: ${kv[1]}`);
      fields[kv[1]] = kv[2].trim();
    }
    check(label, fields.name === "powershell-command-runner", "frontmatter name must be powershell-command-runner");
    check(label, /^[a-z0-9]+(?:-[a-z0-9]+)*$/.test(String(fields.name || "")), "frontmatter name must be kebab-case");
    check(label, typeof fields.description === "string" && fields.description.length >= 20, "frontmatter description is too short");
    check(label, typeof fields.description === "string" && fields.description.length <= 1024, "frontmatter description is too long");
  }
}

if (errors.length > 0) {
  for (const error of errors) console.error(`[FAIL] ${error}`);
  process.exit(1);
}

console.log(`[OK] manifest validation passed (${checks} checks)`);