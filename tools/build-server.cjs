// Export server dedicat Linux: build/PFP-server-<versiune>/ (binar + .pck) + arhiva .tar.gz. Versiunea vine din game/project.godot.
// Nu modifică game/export_presets.cfg (calea de ieșire se dă pe linia de comandă). Godot: variabila GODOT.
const { spawnSync } = require("child_process");
const crypto = require("crypto");
const fs = require("fs");
const path = require("path");
const root = path.join(__dirname, "..");
const godot = process.env.GODOT || "godot";
const fail = m => { console.error("EȘEC: " + m); process.exit(1); };

const proj = fs.readFileSync(path.join(root, "game/project.godot"), "utf8");
const version = (proj.match(/^config\/version="([^"]+)"/m) || [])[1];
if (!version) fail("lipsește config/version în game/project.godot");

const ver = spawnSync(godot, ["--version"], { encoding: "utf8" });
if (ver.error) fail("nu pot porni Godot (" + godot + "): " + ver.error.message);
const engine = (ver.stdout || "").trim().split(/\r?\n/)[0].replace(/\.[0-9a-f]{9,}$/, "");
const tplDir = path.join(process.env.APPDATA || "", "Godot", "export_templates", engine.split(".").slice(0, 4).join(".").replace(/\.official$/, ""));
if (!fs.existsSync(path.join(tplDir, "linux_release.x86_64"))) {
  fail(`lipsește șablonul de export Linux (linux_release.x86_64) în\n  ${tplDir}\n` +
    "Instalează șabloanele din editor (Editor > Manage Export Templates), apoi rulează din nou `npm run build:server`.");
}

const name = "PFP-server-" + version;
const out = path.join(root, "build", name);
fs.rmSync(out, { recursive: true, force: true });
fs.mkdirSync(out, { recursive: true });
const bin = path.join(out, "PFP-server.x86_64");
const ex = spawnSync(godot, ["--headless", "--path", path.join(root, "game"), "--export-release", "Linux Server", bin], { encoding: "utf8", timeout: 600000 });
const log = (ex.stdout || "") + (ex.stderr || "");
if (ex.status !== 0 || /ERROR/.test(log) || !fs.existsSync(bin) || !fs.existsSync(path.join(out, "PFP-server.pck"))) {
  console.error(log.split("\n").filter(l => /ERROR|error/.test(l)).join("\n"));
  fail("exportul Godot a eșuat (cod " + ex.status + ")");
}
fs.copyFileSync(path.join(root, "server/README.md"), path.join(out, "README.md"));
fs.copyFileSync(path.join(root, "server/pfp-server.service"), path.join(out, "pfp-server.service"));

const tgz = path.join(root, "build", name + ".tar.gz");
fs.rmSync(tgz, { force: true });
// Arhivă cu directorul `name/` la rădăcină. Pe Windows, tar nu păstrează bitul de execuție; README-ul cere `chmod +x`.
const t = spawnSync("tar", ["-czf", name + ".tar.gz", name], { cwd: path.join(root, "build"), encoding: "utf8" })   // căi relative: tar GNU ia „D:” drept gazdă;
if (t.error || t.status !== 0 || !fs.existsSync(tgz)) fail("arhivarea cu tar.exe a eșuat: " + (t.error?.message || t.stderr || t.status));
const sha = crypto.createHash("sha256").update(fs.readFileSync(tgz)).digest("hex");
fs.writeFileSync(tgz + ".sha256", `${sha}  ${name}.tar.gz\n`);
for (const f of [bin, path.join(out, "PFP-server.pck"), tgz]) console.log(`${(fs.statSync(f).size / 1048576).toFixed(2)} MB  ${f}`);
console.log(`sha256 ${sha}`);
