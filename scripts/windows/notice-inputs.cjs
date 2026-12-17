// Normalize only this application's release version. Every dependency and notice
// byte must still match the reviewed inventory, even in a tag build.
const fs = require("node:fs");
const crypto = require("node:crypto");
const pins = {
  "Cargo.lock": "949de06da587febb9890063b450a710cfe73145ac4bae1a671726e915f56cd7d",
  "pnpm-lock.yaml": "b842eff0d882db2f5ac228185461009c2155187c35b3fc454b12dd7a80644e91",
  "package.json": "af97605da2f318557c5f1fa22bc306e44ef70f15bc93da426173e36d84e22195",
  "third_party/cc-switch/LICENSE": "d7205ca3df388956995a2f1bb31c03c10a408e619e4f9588bdbd6b243bec3b1f",
  "scripts/windows/THIRD-PARTY.txt": "688a727351bcb584ec0738176b49523ceb0502f06dd3d75039600629e77d2541",
};
for (const [file, hash] of Object.entries(pins)) {
  let contents = fs.readFileSync(file);
  if (file === "package.json") {
    contents = contents.toString().replace(/^  "version": "[\d.]+",/m, '  "version": "0.2.2",');
  }
  if (file === "Cargo.lock") {
    contents = contents.toString().replace(/^(name = "cpa-cloud-employee-config"\r?\nversion = ")[\d.]+"/m, '$10.2.2"');
  }
  if (crypto.createHash("sha256").update(contents).digest("hex") !== hash) {
    throw new Error("Changed " + file + ". Specify -LegalSource with updated, reviewed notices.");
  }
}
