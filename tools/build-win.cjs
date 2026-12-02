// Export Windows: build/PFP-<versiune>/ + arhiva .zip. Versiunea vine doar din game/project.godot (application/config/version).
// Godot: variabila GODOT (implicit consola din Downloads). Ieșire nenulă dacă lipsesc șabloanele sau exportul eșuează.
const { spawnSync } = require("child_process");
const fs = require("fs");
const path = require("path");
const root = path.join(__dirname, "..");
const godot = process.env.GODOT || "godot";
const fail = m => { console.error("EȘEC: " + m); process.exit(1); };

const proj = fs.readFileSync(path.join(root, "game/project.godot"), "utf8");
const version = (proj.match(/^config\/version="([^"]+)"/m) || [])[1];
if (!version) fail("lipsește config/version în game/project.godot");
const ver4 = version.split(".").concat(["0", "0", "0"]).slice(0, 4).join(".");

const ver = spawnSync(godot, ["--version"], { encoding: "utf8" });
if (ver.error) fail("nu pot porni Godot (" + godot + "): " + ver.error.message);
const engine = (ver.stdout || "").trim().split(/\r?\n/)[0].replace(/\.[0-9a-f]{9,}$/, "");   // ex. 4.7.2.stable.official
const tplDir = path.join(process.env.APPDATA || "", "Godot", "export_templates", engine.split(".").slice(0, 4).join(".").replace(/\.official$/, ""));
const tplName = "windows_release_x86_64.exe";
if (!fs.existsSync(path.join(tplDir, tplName))) {
  fail(`lipsesc șabloanele de export Godot (${tplName}) în\n  ${tplDir}\n` +
    "Instalează-le din editor: Editor > Manage Export Templates > Download and Install (≈1 GB), apoi rulează din nou `npm run build:win`.");
}

// Presetul urmează versiunea din project.godot.
const presetPath = path.join(root, "game/export_presets.cfg");
let preset = fs.readFileSync(presetPath, "utf8");
const out = path.join(root, "build", "PFP-" + version);
preset = preset.replace(/^export_path=.*$/m, `export_path="../build/PFP-${version}/PFP.exe"`)
  .replace(/^application\/file_version=.*$/m, `application/file_version="${ver4}"`)
  .replace(/^application\/product_version=.*$/m, `application/product_version="${ver4}"`);
fs.writeFileSync(presetPath, preset);

fs.rmSync(out, { recursive: true, force: true });
fs.mkdirSync(out, { recursive: true });
const ex = spawnSync(godot, ["--headless", "--path", path.join(root, "game"), "--export-release", "Windows Desktop", path.join(out, "PFP.exe")], { encoding: "utf8", timeout: 600000 });
const log = (ex.stdout || "") + (ex.stderr || "");
if (ex.status !== 0 || /ERROR/.test(log) || !fs.existsSync(path.join(out, "PFP.exe"))) {
  console.error(log.split("\n").filter(l => /ERROR|error/.test(l)).join("\n"));
  fail("exportul Godot a eșuat (cod " + ex.status + ")");
}
fs.copyFileSync(path.join(root, "game/LIMITE.md"), path.join(out, "LIMITE.md"));
fs.copyFileSync(path.join(root, "game/data/online.json"), path.join(out, "online.json"));   // adresa implicită a serverului, editabilă fără rebuild
const zip = path.join(root, "build", `PFP-${version}.zip`);
fs.rmSync(zip, { force: true });
const z = spawnSync("tar.exe", ["-a", "-cf", zip, "-C", path.dirname(out), path.basename(out)], { encoding: "utf8" });
if (z.error || z.status !== 0 || !fs.existsSync(zip)) {
  fail("arhivarea cu tar.exe a eșuat: " + (z.error?.message || z.stderr || z.stdout || z.status));
}
console.log(`OK: ${path.join(out, "PFP.exe")}\n    ${zip}`);
