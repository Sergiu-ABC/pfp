// Rulează testele de reguli din Godot (headless). Calea către Godot: variabila GODOT.
const { spawnSync } = require("child_process");
const path = require("path");
const godot = process.env.GODOT || "godot";
const run = spawnSync(godot, ["--headless", "--path", path.join(__dirname, "..", "game"), "--script", "res://tests/run_tests.gd"],
  { encoding: "utf8", timeout: 300000 });
if (run.error) console.log(String(run.error));
const out = (run.stdout || "") + (run.stderr || "");
console.log(out.split("\n").filter(l => /^(ok  |FAIL|teste:|OK|EȘEC|  \[|SCRIPT ERROR|ERROR|\s+at:)/.test(l)).join("\n"));
process.exit(run.status === 0 && /^OK:/m.test(out) && !/SCRIPT ERROR/.test(out) ? 0 : 1);
