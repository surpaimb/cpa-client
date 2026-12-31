// Normalize only this application's release version. Every dependency and notice
// byte must still match the reviewed inventory, even in a tag build.
const fs = require("node:fs");
const crypto = require("node:crypto");
const pins = {
  "third_party/nlohmann/LICENSE.MIT": "c0d068392ea65358b798b8c165103560f06e9e3b38c4ab4e2d8810a7b931af86",
  "macos/vendor/tomlplusplus-LICENSE": "529bc3900a9571e49db285b0df432397e70b881cc3bf48de6667ae74ff4b06d8",
  "third_party/libyaml/License": "c40112449f254b9753045925248313e9270efa36d226b22d82d4cc6c43c57f29",
  "Cargo.lock": "fb6a472b412ce14f49cbbd03dbfaeef6da3924b9358054bdbd1c26a129601fd2",
  "pnpm-lock.yaml": "b842eff0d882db2f5ac228185461009c2155187c35b3fc454b12dd7a80644e91",
  "package.json": "af97605da2f318557c5f1fa22bc306e44ef70f15bc93da426173e36d84e22195",
  "third_party/cc-switch/LICENSE": "d7205ca3df388956995a2f1bb31c03c10a408e619e4f9588bdbd6b243bec3b1f",
  "scripts/windows/THIRD-PARTY.txt": "ced4e503c11b506edf685afe917133da019af3f62b4ef1abde0f6576a62da314",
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
