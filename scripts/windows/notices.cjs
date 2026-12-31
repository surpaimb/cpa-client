// Reuse the machine's earlier CPA legal texts, never its manifest as build metadata.
// Fail the build if a resolved external package lacks corresponding notices.
const fs=require("node:fs"), path=require("node:path");
const root=process.argv[2], out=process.argv[3];
const manifest=JSON.parse(fs.readFileSync(path.join(root,"manifest.json"),"utf8").replace(/^\uFEFF/,""));
const found=new Map(manifest.packages.map(p=>[p.ecosystem+":"+p.name+"@"+p.version,p]));
const artifacts=[];
const texts=new Map();
function store(group,src){
 const text=fs.readFileSync(src,"utf8");
 if(!texts.has(text))texts.set(text,new Set());
 texts.get(text).add(group);
}
store("libyaml 0.2.5","third_party/libyaml/License");
store("nlohmann/json 3.12.0","third_party/nlohmann/LICENSE.MIT");
store("toml++ 3.4.0","macos/vendor/tomlplusplus-LICENSE");
store("CC Switch","third_party/cc-switch/LICENSE");
const rust=fs.readFileSync("Cargo.lock","utf8").split("[[package]]").filter(x=>x.includes('source = "registry+')).map(x=>"cargo:"+x.match(/name = "([^"]+)"/)[1]+"@"+x.match(/version = "([^"]+)"/)[1]);
for(const dep of rust)if(!found.has(dep)){throw new Error("No published notices for "+dep)}
for(const [name,pkg] of found){
 if(pkg.ecosystem==="cargo"&&!rust.includes(name))continue;
 artifacts.push(name+" ("+pkg.license+")");
 for(const f of pkg.files)store(name,path.join(root,f));
}
const names=["react","react-dom","@tauri-apps/api"];
for(const name of names){
 const dir=path.join("node_modules",name);
 const p=JSON.parse(fs.readFileSync(path.join(dir,"package.json"),"utf8"));
 if(!manifest.packages.some(x=>x.name===p.name&&x.version===p.version))throw new Error("Missing web notices "+name);
}
fs.writeFileSync(out,["CPA 0.2.2 - Windows / Third party notices",artifacts.sort().join("\n"),...[...texts].map(([t,groups])=>[...groups].sort().join(", ")+"\n\n"+t)].join("\n\n=======================\n\n"));
console.log("Included notice inventory",artifacts.length,"packages",texts.size,"distinct texts");
