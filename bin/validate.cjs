// Validates the frontmatter of one or more SKILL.md files with the same `yaml` package pi uses.
// Output: one line per file, fields separated by \x1f:  STATUS  name  description_length  path  detail
// STATUS: OK | WARN (pi loads it but warns) | ERROR (pi would not load it properly)
// Set PI_YAML_MODULE=/path/to/node_modules/yaml if pi's yaml package is not found automatically.
const fs = require("fs");
const path = require("path");
const os = require("os");
const { execSync } = require("child_process");

function findYaml() {
  const cands = [];
  if (process.env.PI_YAML_MODULE) cands.push(process.env.PI_YAML_MODULE);
  // pi installed with the official install script
  const base = path.join(os.homedir(), ".pi/agent/install/releases");
  let vers = [];
  try { vers = fs.readdirSync(base); } catch { /* not installed this way */ }
  vers.sort((a, b) => b.localeCompare(a, undefined, { numeric: true }));
  for (const v of vers) cands.push(path.join(base, v, "node_modules/yaml"));
  // pi installed with npm -g
  try {
    const root = execSync("npm root -g", { stdio: ["ignore", "pipe", "ignore"] }).toString().trim();
    cands.push(path.join(root, "@earendil-works/pi-coding-agent/node_modules/yaml"));
    cands.push(path.join(root, "yaml"));
  } catch { /* no npm */ }
  for (const c of cands) if (c && fs.existsSync(path.join(c, "package.json"))) return c;
  return null;
}

const yp = findYaml();
if (!yp) {
  console.error("pi's yaml package not found. Set PI_YAML_MODULE=/path/to/node_modules/yaml");
  process.exit(2);
}
const YAML = require(yp);

for (const f of process.argv.slice(2)) {
  let status = "OK", name = "", dl = 0, detail = "";
  try {
    const t = fs.readFileSync(f, "utf8");
    const m = t.match(/^---\r?\n([\s\S]*?)\r?\n---/);
    if (!m) throw new Error("no frontmatter block (---)");
    const d = YAML.parse(m[1]) || {};
    name = d.name ? String(d.name) : "";
    const desc = d.description ? String(d.description) : "";
    dl = desc.length;
    if (!name) throw new Error("missing name");
    if (!desc) throw new Error("missing description");
    const w = [];
    if (name.length > 64) w.push("name longer than 64 characters");
    if (!/^[a-z0-9][a-z0-9-]*$/.test(name)) w.push("name has characters outside a-z0-9-");
    if (dl > 1024) w.push("description longer than 1024 characters");
    if (w.length) { status = "WARN"; detail = w.join("; "); }
  } catch (e) {
    status = "ERROR";
    detail = String(e.message).split("\n")[0];
  }
  console.log([status, name, dl, f, detail].join("\x1f"));
}
