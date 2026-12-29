#!/usr/bin/env node
"use strict";

const fs = require("fs");
const path = require("path");
const crypto = require("crypto");

const root = path.resolve(__dirname, "..");
const sourceDir = path.join(root, "pi-desktop");
const skillPath = path.join(root, "adapters", "pi-desktop", "powershell-command-runner", "SKILL.md");
const coreDir = path.join(root, "core");
const outDir = path.join(root, "dist", "pi-desktop");

const MAX_SKILL_BYTES = 128 * 1024;
const MAX_DESCRIPTION_CHARS = 240;
const MAX_FILES = 2000;
const MAX_TOTAL_BYTES = 50 * 1024 * 1024;
const PLUGIN_ID_PATTERN = /^[a-z0-9]+(\.[a-z0-9_-]+)+$/;
const SEMVER_PATTERN = /^\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?$/;

function fail(message) {
  console.error(`[FAIL] ${message}`);
  process.exit(1);
}

// --- CRC-32 (IEEE) ---
const crcTable = (() => {
  const table = new Int32Array(256);
  for (let i = 0; i < 256; i++) {
    let value = i;
    for (let k = 0; k < 8; k++) {
      value = value & 1 ? 0xedb88320 ^ (value >>> 1) : value >>> 1;
    }
    table[i] = value;
  }
  return table;
})();

function crc32(buffer) {
  let crc = -1;
  for (let i = 0; i < buffer.length; i++) {
    crc = (crc >>> 8) ^ crcTable[(crc ^ buffer[i]) & 0xff];
  }
  return (crc ^ -1) >>> 0;
}

function listFilesRecursive(dir, prefix, entries) {
  for (const entry of fs.readdirSync(dir, { withFileTypes: true }).sort((a, b) => (a.name < b.name ? -1 : a.name > b.name ? 1 : 0))) {
    const full = path.join(dir, entry.name);
    const relative = `${prefix}${entry.name}`;
    if (entry.isDirectory()) {
      listFilesRecursive(full, `${relative}/`, entries);
    } else if (entry.isFile()) {
      entries.push({ name: relative, full });
    }
  }
}

function readEntries() {
  const manifestPath = path.join(sourceDir, "manifest.json");
  const mainPath = path.join(sourceDir, "main.js");
  const readmePath = path.join(sourceDir, "README.md");
  for (const required of [manifestPath, mainPath, readmePath, skillPath]) {
    if (!fs.existsSync(required)) fail(`missing required source file: ${path.relative(root, required)}`);
  }

  const manifest = JSON.parse(fs.readFileSync(manifestPath, "utf8"));
  if (manifest.schemaVersion !== 1) fail("manifest.schemaVersion must be 1");
  if (!PLUGIN_ID_PATTERN.test(String(manifest.id))) fail(`manifest.id does not match the plugin id pattern: ${manifest.id}`);
  if (!SEMVER_PATTERN.test(String(manifest.version))) fail(`manifest.version is not semver: ${manifest.version}`);
  if (!Array.isArray(manifest.permissions) || !manifest.permissions.includes("agent.prompt.inject")) {
    fail("manifest must request agent.prompt.inject for contributed skills");
  }
  const skills = (manifest.contributes && manifest.contributes.skills) || [];
  if (skills.length !== 1) fail("expected exactly one contributed skill");
  const contrib = typeof skills[0] === "string" ? { path: skills[0] } : skills[0];
  if (!contrib || typeof contrib.path !== "string" || !contrib.path) fail("skill contribution needs a path");
  if (String(contrib.description || "").length > MAX_DESCRIPTION_CHARS) {
    fail(`skill description exceeds ${MAX_DESCRIPTION_CHARS} characters`);
  }

  const entries = [];
  const seen = new Set();
  function add(name, buffer) {
    if (seen.has(name)) fail(`duplicate entry: ${name}`);
    if (name.startsWith("/") || name.includes("..") || name.includes("\\")) fail(`unsafe entry name: ${name}`);
    seen.add(name);
    entries.push({ name, data: buffer });
  }

  add("manifest.json", fs.readFileSync(manifestPath));
  add("main.js", fs.readFileSync(mainPath));
  add("README.md", fs.readFileSync(readmePath));

  const skillBytes = fs.readFileSync(skillPath);
  if (skillBytes.length >= 3 && skillBytes[0] === 0xef && skillBytes[1] === 0xbb && skillBytes[2] === 0xbf) {
    fail("SKILL.md must not start with a UTF-8 BOM");
  }
  const skillText = skillBytes.toString("utf8");
  const frontmatter = /^---\r?\n([\s\S]*?)\r?\n---(?:\r?\n|$)/.exec(skillText);
  if (!frontmatter) fail("SKILL.md must begin with --- delimited frontmatter");
  if (!/^name:\s*powershell-command-runner\s*$/m.test(frontmatter[1])) fail("SKILL.md frontmatter name must be powershell-command-runner");
  if (!/^description:\s*\S/m.test(frontmatter[1])) fail("SKILL.md frontmatter needs a description");
  if (skillBytes.length > MAX_SKILL_BYTES) fail(`SKILL.md exceeds ${MAX_SKILL_BYTES} bytes`);
  add(contrib.path, skillBytes);

  const coreFiles = [];
  listFilesRecursive(coreDir, "core/", coreFiles);
  for (const file of coreFiles) {
    add(file.name, fs.readFileSync(file.full));
  }

  if (entries.length > MAX_FILES) fail(`package exceeds ${MAX_FILES} files`);
  const totalBytes = entries.reduce((sum, entry) => sum + entry.data.length, 0);
  if (totalBytes > MAX_TOTAL_BYTES) fail(`package exceeds ${MAX_TOTAL_BYTES} bytes`);
  if (!seen.has("main.js") || manifest.main !== "main.js") fail("manifest.main must be main.js");

  return { manifest, entries };
}

// Deterministic store-only ZIP: fixed 1980-01-01 timestamps, entries sorted by name (code-unit order).
function writeStoreOnlyZip(entries) {
  const sorted = [...entries].sort((a, b) => (a.name < b.name ? -1 : a.name > b.name ? 1 : 0));
  const chunks = [];
  const central = [];
  let offset = 0;

  for (const entry of sorted) {
    const nameBytes = Buffer.from(entry.name, "utf8");
    const crc = crc32(entry.data);
    const size = entry.data.length;

    const local = Buffer.alloc(30);
    local.writeUInt32LE(0x04034b50, 0);
    local.writeUInt16LE(20, 4);
    local.writeUInt16LE(0x0800, 6);
    local.writeUInt16LE(0, 8);
    local.writeUInt16LE(0, 10);
    local.writeUInt16LE(0x21, 12);
    local.writeUInt32LE(crc, 14);
    local.writeUInt32LE(size, 18);
    local.writeUInt32LE(size, 22);
    local.writeUInt16LE(nameBytes.length, 26);
    local.writeUInt16LE(0, 28);
    chunks.push(local, nameBytes, entry.data);

    const centralEntry = Buffer.alloc(46);
    centralEntry.writeUInt32LE(0x02014b50, 0);
    centralEntry.writeUInt16LE(20, 4);
    centralEntry.writeUInt16LE(20, 6);
    centralEntry.writeUInt16LE(0x0800, 8);
    centralEntry.writeUInt16LE(0, 10);
    centralEntry.writeUInt16LE(0, 12);
    centralEntry.writeUInt16LE(0x21, 14);
    centralEntry.writeUInt32LE(crc, 16);
    centralEntry.writeUInt32LE(size, 20);
    centralEntry.writeUInt32LE(size, 24);
    centralEntry.writeUInt16LE(nameBytes.length, 28);
    centralEntry.writeUInt16LE(0, 30);
    centralEntry.writeUInt16LE(0, 32);
    centralEntry.writeUInt16LE(0, 34);
    centralEntry.writeUInt16LE(0, 36);
    centralEntry.writeUInt32LE(0, 38);
    centralEntry.writeUInt32LE(offset, 42);
    central.push(centralEntry, nameBytes);

    offset += local.length + nameBytes.length + size;
  }

  const centralBuffer = Buffer.concat(central);
  const eocd = Buffer.alloc(22);
  eocd.writeUInt32LE(0x06054b50, 0);
  eocd.writeUInt16LE(0, 4);
  eocd.writeUInt16LE(0, 6);
  eocd.writeUInt16LE(sorted.length, 8);
  eocd.writeUInt16LE(sorted.length, 10);
  eocd.writeUInt32LE(centralBuffer.length, 12);
  eocd.writeUInt32LE(offset, 16);
  eocd.writeUInt16LE(0, 20);

  return Buffer.concat([...chunks, centralBuffer, eocd]);
}

function verifyStoreOnlyZip(file, entries) {
  const buffer = fs.readFileSync(file);
  let eocdOffset = -1;
  for (let i = buffer.length - 22; i >= 0; i--) {
    if (buffer.readUInt32LE(i) === 0x06054b50) { eocdOffset = i; break; }
  }
  if (eocdOffset < 0) fail("verification: EOCD not found");
  const count = buffer.readUInt16LE(eocdOffset + 10);
  const centralOffset = buffer.readUInt32LE(eocdOffset + 16);
  if (count !== entries.length) fail(`verification: expected ${entries.length} entries, found ${count}`);

  let cursor = centralOffset;
  const byName = new Map(entries.map((entry) => [entry.name, entry]));
  for (let index = 0; index < count; index++) {
    if (buffer.readUInt32LE(cursor) !== 0x02014b50) fail(`verification: bad central header at entry ${index}`);
    const method = buffer.readUInt16LE(cursor + 10);
    if (method !== 0) fail(`verification: entry ${index} uses compression method ${method}, expected store (0)`);
    const crc = buffer.readUInt32LE(cursor + 16);
    const size = buffer.readUInt32LE(cursor + 24);
    const nameLength = buffer.readUInt16LE(cursor + 28);
    const extraLength = buffer.readUInt16LE(cursor + 30);
    const commentLength = buffer.readUInt16LE(cursor + 32);
    const localOffset = buffer.readUInt32LE(cursor + 42);
    const name = buffer.toString("utf8", cursor + 46, cursor + 46 + nameLength);
    cursor += 46 + nameLength + extraLength + commentLength;

    const expected = byName.get(name);
    if (!expected) fail(`verification: unexpected entry ${name}`);
    if (buffer.readUInt32LE(localOffset) !== 0x04034b50) fail(`verification: bad local header for ${name}`);
    const localNameLength = buffer.readUInt16LE(localOffset + 26);
    const localExtraLength = buffer.readUInt16LE(localOffset + 28);
    const dataStart = localOffset + 30 + localNameLength + localExtraLength;
    const data = buffer.subarray(dataStart, dataStart + expected.data.length);
    if (!data.equals(expected.data)) fail(`verification: data mismatch for ${name}`);
    if (crc32(data) !== crc || size !== expected.data.length) fail(`verification: CRC/size mismatch for ${name}`);
  }
}

const { manifest, entries } = readEntries();
fs.mkdirSync(outDir, { recursive: true });
const outFile = path.join(outDir, `${manifest.id}-${manifest.version}.piplug`);
fs.writeFileSync(outFile, writeStoreOnlyZip(entries));
verifyStoreOnlyZip(outFile, entries);

const digest = crypto.createHash("sha256").update(fs.readFileSync(outFile)).digest("hex");
const stats = fs.statSync(outFile);
console.log(`[OK] pi-desktop plugin package built`);
console.log(`  file: ${path.relative(root, outFile)}`);
console.log(`  id: ${manifest.id} version: ${manifest.version}`);
console.log(`  entries: ${entries.length} bytes: ${stats.size}`);
console.log(`  sha256: ${digest}`);