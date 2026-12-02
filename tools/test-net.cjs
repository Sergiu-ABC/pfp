// Echivalență și robustețe online (pasul O4): pornește serverul și clienții headless, rejoacă jurnalele și compară.
// Calea către Godot: variabila GODOT. Durează câteva minute (partide complete cu cronometre scurte).
const { spawnSync } = require("child_process");
const os = require("os");
const path = require("path");
const godot = process.env.GODOT || "godot";
const work = path.join(os.tmpdir(), "pfp-net-test");
const port = process.env.NET_TEST_PORT || "24790";
const run = spawnSync(godot, ["--headless", "--path", path.join(__dirname, "..", "game"), "--script", "res://tests/net_equivalence.gd",
  "--", "--port=" + port, "--work=" + work], { encoding: "utf8", timeout: 900000, maxBuffer: 64 * 1024 * 1024 });
if (run.error) console.log(String(run.error));
const out = (run.stdout || "") + (run.stderr || "");
console.log(out.split("\n").filter(l => /^(ok  |FAIL|verificări:|OK|EȘEC|SCRIPT ERROR|ERROR|\s+at:)/.test(l)).join("\n"));
process.exit(run.status === 0 && /^OK:/m.test(out) && !/SCRIPT ERROR/.test(out) ? 0 : 1);
