#!/usr/bin/env node
"use strict";

const fs = require("fs");
const path = require("path");

const root = path.resolve(__dirname, "..");
const templateDir = path.join(root, "templates", "adapter");
const templatePath = path.join(templateDir, "SKILL.template.md");
const configPath = path.join(templateDir, "adapters.json");
const checkOnly = process.argv.includes("--check");

const placeholders = {
  DESCRIPTION: "description",
  INTRO: "intro",
  LAYOUT_NOTE: "layout_note",
  APPROVAL_RULE: "approval_rule",
  COMMAND_RULE: "command_rule",
  INVOCATION_BLOCK: "invocation",
  STOP_EXTRA: "stop_extra"
};

function fail(message) {
  console.error(`[FAIL] ${message}`);
  process.exit(1);
}

if (!fs.existsSync(templatePath)) fail(`Missing template: ${path.relative(root, templatePath)}`);
if (!fs.existsSync(configPath)) fail(`Missing adapter config: ${path.relative(root, configPath)}`);

const template = fs.readFileSync(templatePath, "utf8").replace(/\r\n/g, "\n");
let config;
try {
  config = JSON.parse(fs.readFileSync(configPath, "utf8"));
} catch (error) {
  fail(`Invalid adapter config JSON: ${error.message}`);
}

const adapters = config && config.adapters ? config.adapters : {};
const adapterNames = Object.keys(adapters).sort();
if (adapterNames.length === 0) fail("Adapter config has no adapters");

function render(adapterName, data) {
  let output = template;
  const values = {};
  for (const [placeholder, field] of Object.entries(placeholders)) {
    const raw = data[field];
    values[placeholder] = typeof raw === "string" ? raw.replace(/\r\n/g, "\n") : "";
  }
  for (const [placeholder, value] of Object.entries(values)) {
    if (value === "") {
      output = output.replace(new RegExp(`^[ \\t]*\\{\\{${placeholder}\\}\\}[ \\t]*\\n`, "gm"), "");
    }
  }
  for (const [placeholder, value] of Object.entries(values)) {
    output = output.split(`{{${placeholder}}}`).join(value);
  }
  const leftover = /\{\{[A-Z0-9_]+\}\}/.exec(output);
  if (leftover) throw new Error(`Unknown placeholder ${leftover[0]} for adapter ${adapterName}`);
  return `${output.replace(/\n{3,}/g, "\n\n").replace(/[ \t]+\n/g, "\n").trim()}\n`;
}

const stale = [];
for (const adapterName of adapterNames) {
  const targetPath = path.join(root, "adapters", adapterName, "powershell-command-runner", "SKILL.md");
  const adapterDir = path.dirname(path.dirname(targetPath));
  if (!fs.existsSync(adapterDir)) fail(`Adapter directory does not exist for ${adapterName}: ${path.relative(root, adapterDir)}`);

  let rendered;
  try {
    rendered = render(adapterName, adapters[adapterName] || {});
  } catch (error) {
    fail(error.message);
  }

  const expected = Buffer.from(rendered, "utf8");
  const current = fs.existsSync(targetPath) ? fs.readFileSync(targetPath) : null;
  // Git checkouts on Windows may use CRLF; compare normalized text while still rejecting BOMs or other drift.
  if (current && current.toString("utf8").replace(/\r\n/g, "\n") === rendered) continue;

  if (checkOnly) {
    stale.push(path.relative(root, targetPath).split(path.sep).join("/"));
  } else {
    fs.writeFileSync(targetPath, expected);
    console.log(`[OK] wrote ${path.relative(root, targetPath).split(path.sep).join("/")}`);
  }
}

if (checkOnly) {
  if (stale.length > 0) {
    fail(`Adapter SKILL.md files are out of sync with templates/adapter/SKILL.template.md: ${stale.join(", ")}. Run: node scripts/build-adapters.cjs`);
  }
  console.log(`[OK] adapter templates in sync (${adapterNames.length} adapters)`);
} else {
  console.log(`[OK] adapter templates built (${adapterNames.length} adapters)`);
}