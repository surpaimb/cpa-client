// File projections shared by both desktops. No filesystem, process or network access here.
// The platform stores own locks, optimistic checks, private writes and encrypted snapshots.
#include "yaml_patch.hpp"
#include "../third_party/nlohmann/json.hpp"
#include "../macos/vendor/toml-3.4.0.hpp"
#include <set>

namespace {
using J = nlohmann::ordered_json;
using IDs = std::vector<string>;
const string id = "aishui-cpa", label = "CPA";
const string uuid = "7beb9ff6-2b65-4cf1-93ed-b72a6289b133";
struct Collision {};
struct NoModel {};
void vacant(bool ok) { if (!ok) throw Collision{}; }

J parse(const string &s) {
    // Reject duplicate keys rather than silently losing a user's values.
    std::vector<std::set<string>> keys;
    return J::parse(s, [&](int depth, J::parse_event_t e, J &v) {
        require(depth < 64);
        if (e == J::parse_event_t::object_start) keys.emplace_back();
        if (e == J::parse_event_t::key) require(keys.back().insert(v.get<string>()).second);
        if (e == J::parse_event_t::object_end) keys.pop_back();
        return true;
    });
}
J &field(J &doc, const string &name, bool array=false) {
    require(doc.is_object());
    if (!doc.contains(name)) doc[name] = array ? J::array() : J::object();
    auto &f=doc.at(name);
    require(array ? f.is_array() : f.is_object());
    return f;
}
string pretty(const J &v) { return v.dump(2)+"\n"; }
string lower(string s) {
    for (auto &c:s) if (c>='A' && c<='Z') c+=32;
    return s;
}
bool starts(const string &s, const string &prefix) { return s.compare(0,prefix.size(),prefix)==0; }
bool safe(const string &s) {
    return !s.empty() && s.size()<=200 && s.find_first_not_of(
        "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._:/@+()")==string::npos
        && s!="__proto__" && s!="prototype" && s!="constructor";
}
IDs eligible(const J &r, const string &t) {
    IDs out;
    const auto &ids=r.at("ids");
    require(ids.is_array() && ids.size()<=4096);
    for (const auto &value:ids) {
        string m=value.get<string>(), l=lower(m);
        if (!safe(m)) continue;
        if (t=="gemini" && !starts(l,"gemini-")) continue;
        if (t=="desktop" && !starts(l,"claude-")) continue;
        if (t=="copilot" && m.find('/')!=string::npos) continue;
        if (t=="codebuddy" || t=="workbuddy") {
            if (starts(l,"custom-local:") || m.size()>128) continue;
        }
        if (r.contains("endpoints") && r["endpoints"].contains(m)) {
            const auto &ep=r["endpoints"][m];
            if (!ep.is_array()) continue;
            bool ok=false;
            for (const auto &item:ep) {
                if (!item.is_string()) continue;
                string p=lower(item.get<string>());
                if (t=="gemini") ok |= p=="gemini" || p=="generatecontent" || p=="google";
                else if (t=="desktop") ok |= p=="anthropic" || p=="messages" || p=="claude";
                else if (t=="grok") ok |= p=="responses" || p=="openai-responses" || p=="openai_response" || p=="openai-response";
                else ok |= p=="openai" || p=="chat" || p=="chat/completions" || p=="chat.completions" || p=="openai-completions";
            }
            if (!ok) continue;
        }
        if (std::find(out.begin(),out.end(),m)==out.end()) out.push_back(m);
    }
    if (out.empty()) throw NoModel{};
    const string preferred=r.value("preferred","");
    auto it=std::find(out.begin(),out.end(),preferred);
    if (it!=out.end()) std::rotate(out.begin(),it,it+1);
    if (t=="desktop" && out.size()>200) out.resize(200);
    if (t=="gemini") out.resize(1);
    return out;
}

// Insert one entry in a mapping without re-emitting unrelated YAML.
string insertYaml(string text, const string &parent, const string &name, const J &value, bool dsh=false) {
    const auto root=Parser().read(text);
    const string entry="{"+parent+": {"+name+": "+value.dump()+"}}";
    Patch patch{text,text.find("\r\n")==string::npos ? "\n":"\r\n",{}};
    const Node *target=&root;
    if (dsh) {
        require(!root.type || root.type==YAML_SEQUENCE_START_EVENT);
        target=nullptr;
        for (const auto &n:root.items) {
            if (!n.fields.count("id") || n.fields.at("id").text!="llm-pi-ai") continue;
            require(!target);
            target=&n.fields.at("config");
        }
        if (!target) {
            string item="{id: llm-pi-ai, config: "+entry+"}";
            if (!root.type) text+="\n- "+item+"\n";
            else if (text.at(root.begin)=='[') text.insert(root.begin+1,item+(root.items.empty()?"":", "));
            else text.insert(root.begin,"- "+item+patch.eol+string(root.column,' '));
            Parser().read(text);
            return text;
        }
    }
    if (!root.type) return text+"\n"+entry+"\n";
    require(target->map());
    if (auto p=target->fields.find(parent); p!=target->fields.end()) {
        vacant(!p->second.fields.count(name));
        patch.insert(p->second,{{name,value.dump()}});
    } else patch.insert(*target,{{parent,"{"+name+": "+value.dump()+"}"}});
    patch.flush();
    Parser().read(patch.source);
    return patch.source;
}

string tomlModels(string source, bool grok, const IDs &ids, const string &base, const string &key) {
    auto doc=toml::parse(source);
    // Append only our tables. Keep an existing default and all of the user's comments.
    auto q=[](const string &s){return J(s).dump();};
    string append="\n";
    if (grok) {
        if (!doc["models"]) append+="[models]\ndefault = "+q(id+"/"+ids.front())+"\n";
        else require(doc["models"]["default"].is_string());
    } else {
        vacant(!doc["providers"][id]);
        if (!doc["default_model"]) source="default_model = "+q(id+"/"+ids.front())+"\n"+source;
        append+="[providers."+id+"]\ntype = \"openai\"\nbase_url = "+q(base)+"\napi_key = "+q(key)+"\n";
    }
    for (const auto &m:ids) {
        string section=grok?"model":"models", name=id+"/"+m;
        vacant(!doc[section][name]);
        append+="\n["+section+"."+q(name)+"]\nmodel = "+q(m)+"\n";
        if (grok) append+="name = "+q("CPA "+m)+"\nbase_url = "+q(base)+"\napi_key = "+q(key)+
            "\napi_backend = \"responses\"\ncontext_window = 32768\n";
        else append+="provider = "+q(id)+"\nmax_context_size = 32768\n";
    }
    auto result=source+append;
    (void)toml::parse(result);
    return result;
}
string envForGemini(string env, const string &origin, const string &key, const string &model) {
    for (const auto &v:{origin,key,model}) require(v.find_first_of(" \r\n\t$#\"'\\\x60")==string::npos);
    string out;
    for (size_t at=0;at<env.size();) {
        auto end=env.find('\n',at);
        auto line=env.substr(at,end==string::npos?string::npos:end+1-at);
        at+=line.size();
        auto pos=line.find_first_not_of(" \t");
        if (pos==string::npos || line[pos]=='#' || line[pos]=='\r' || line[pos]=='\n') {out+=line; continue;}
        if (line.compare(pos,7,"export ")==0) pos=line.find_first_not_of(" \t",pos+7);
        auto eq=line.find('=',pos);
        require(pos!=string::npos && eq!=string::npos && line.find_first_of("\"'\x60",eq)==string::npos);
        auto name=line.substr(pos,line.find_first_of(" \t=",pos)-pos);
        if (name=="GEMINI_API_KEY" || name=="GOOGLE_GEMINI_BASE_URL" || name=="GEMINI_MODEL") continue;
        vacant(name!="GOOGLE_API_KEY" && name!="GOOGLE_GENAI_USE_VERTEXAI");
        out+=line;
    }
    if (!out.empty() && out.back()!='\n') out+='\n';
    return out+"GOOGLE_GEMINI_BASE_URL="+origin+"\nGEMINI_API_KEY="+key+"\nGEMINI_MODEL="+model+"\n";
}

J project(const J &r) {
    const string t=r.at("tool");
    auto ids=eligible(r,t);
    J result={{"ids",ids}};
    if (!r.contains("key")) return result;
    const string base=r.at("api"),key=r.at("key"),src=r.value("config",""),extra=r.value("companion","");
    require(!key.empty() && key.find_first_of("\r\n")==string::npos && key.find('\0')==string::npos &&
            base.find_first_of("\r\n")==string::npos && src.find('\0')==string::npos && extra.find('\0')==string::npos);
    const string origin=base.size()>=3 && base.substr(base.size()-3)=="/v1" ? base.substr(0,base.size()-3):base;
    const string &first=ids.front();
    J models=J::array(),named=J::object();
    for (const auto &m:ids) {
        models.push_back({{"id",m},{"name",m}});
        named[m]={{"name",m}};
    }
    J pi={{"baseUrl",base},{"api","openai-completions"},{"apiKey",key},{"models",models}};
    if (t=="grok" || t=="kimi") result["config"]=tomlModels(src,t=="grok",ids,base,key);
    else if (t=="omp") {
        require(key.front()!='!');
        result["config"]=insertYaml(src,"providers",id,pi);
    } else if (t=="mcode") {
        J mini={{"name",label},{"kind","custom"},{"enabled",true},{"api","openai-completions"},
                {"options",{{"baseURL",base},{"apiKey",key}}},{"models",named}};
        result["config"]=insertYaml(src,"custom_provider",id,mini);
    } else if (t=="dsh") {
        const string ref="CPA_DSH_API_KEY";
        J d={{"displayName",label},{"baseURL",base},{"api","openai-completions"},{"apiKeyEnv",ref},{"models",models}};
        result["config"]=insertYaml(src,"providers",id,d,true);
        string credentials=extra;
        if (!Parser().read(credentials).type) credentials+="\nversion: 1\nrecords: {}\n";
        auto document=Parser().read(credentials);
        require(document.fields.at("version").text=="1");
        result["companion"]=insertYaml(credentials,"refs",ref,key);
    } else {
        J doc=src.empty()?J::object():parse(src);
        if (t=="workbuddy" || t=="codebuddy") {
            J &a=doc.is_array()?doc:field(doc,"models",true);
            std::set<string> used;
            for (const auto &obj:a) {require(obj.is_object());used.insert(obj.at("id").get<string>());}
            for (const auto &m:ids) {
                vacant(!used.count(m) && !used.count("custom-local:"+m));
                a.push_back({{"id",m},{"name","CPA · "+m},{"vendor",label},{"url",base+"/chat/completions"},
                             {"apiKey",key},{"supportsToolCall",true}});
            }
            if (doc.contains("availableModels")) {
                auto &allow=field(doc,"availableModels",true);
                if (!allow.empty()) for (const auto &m:ids)
                    if (std::find(allow.begin(),allow.end(),m)==allow.end()) allow.push_back(m);
            }
        } else if (t=="gemini") {
            field(field(doc,"security"),"auth")["selectedType"]="gemini-api-key";
            field(doc,"model")["name"]=first;
            result["companion"]=envForGemini(extra,origin,key,first);
        } else if (t=="desktop") {
            vacant(src.empty());
            doc={{"inferenceProvider","gateway"},{"inferenceGatewayAuthScheme","bearer"},
                 {"inferenceGatewayBaseUrl",origin},{"inferenceGatewayApiKey",key},{"inferenceModels",J::array()}};
            for (const auto &m:ids) doc["inferenceModels"].push_back({{"name",m}});
            J meta=extra.empty()?J::object():parse(extra);
            auto &entries=field(meta,"entries",true);
            for (const auto &e:entries) vacant(e.at("id")!=uuid);
            entries.push_back({{"id",uuid},{"name","CPA Client"}});
            meta["appliedId"]=uuid;
            result["companion"]=pretty(meta);
        } else if (t=="agy") {
            require(doc.is_object());
            auto &gateway=field(doc,"gateway");
            vacant(!gateway.contains("customHeaders"));
            gateway["enabled"]=true; gateway["wireProtocol"]="openai"; gateway["apiKey"]=key; gateway["url"]=origin;
            auto &catalog=field(doc,"models");
            catalog["defaultModelId"]=first;
            catalog["list"]=J::array();
            for (const auto &m:ids) catalog["list"].push_back({{"modelId",m},{"displayName","CPA · "+m}});
        } else if (t=="copilot") {
            auto &ps=field(doc,"providers",true);
            for (const auto &p:ps) vacant(lower(p.at("name"))!=id);
            ps.push_back({{"name",id},{"type","openai"},{"wireApi","completions"},{"baseUrl",base},{"apiKey",key}});
            auto &ms=field(doc,"models",true);
            for (const auto &o:ms) vacant(o.at("provider")!=id);
            for (const auto &m:ids) ms.push_back({{"id",m},{"provider",id}});
        } else if (t=="qoder" || t=="stepcode") {
            auto &ps=field(doc,"providers");
            vacant(!ps.contains(id));
            if (t=="qoder") {
                J p={{"displayName",label},{"baseUrl",base},{"protocol","openai"},{"authType","bearer"},
                     {"apiKey",key},{"model",first},{"models",J::array()}};
                for (const auto &m:ids) p["models"].push_back({{"model",m}});
                ps[id]=p;
                auto &model=field(doc,"model");
                if (!model.contains("name")) model["name"]=id+"/"+first;
            } else {pi["name"]=label;ps[id]=pi;}
        } else if (t=="zcode") {
            auto &rules=field(field(doc,"providerConfigRules"),"providerRules",true);
            for (const auto &rule:rules) vacant(rule.at("providerId")!=id);
            J conf={{"group","standard-personal"},{"access",{{"type","api-key"},{"apiKey",key}}},
                    {"api",{{"type","openai-chat-completions"},{"baseUrl",base}}},{"personalModelIds",ids},{"modelOrder",ids}};
            rules.push_back({{"providerId",id},{"providerName",label},{"enabled",true},{"config",conf}});
            for (const auto &k:{"providerModelRules","manualProviderModelRules"}) field(field(doc,"modelConfigRules"),k,true);
        } else throw Invalid{};
        result["config"]=pretty(doc);
    }
    return result;
}
}
extern "C" char *cpa_project(const char *request, int *status) {
    if (!status) return nullptr;
    *status=1;
    try {
        require(request);
        auto value=project(parse(request)).dump();
        require(value.size()<=8*1024*1024);
        auto *out=new char[value.size()+1];
        std::memcpy(out,value.c_str(),value.size()+1);
        *status=0;
        return out;
    } catch (Collision &) { *status=2; } catch (NoModel &) { *status=3; } catch (...) {}
    return nullptr;
}
extern "C" void cpa_project_free(char *p) {
    if (!p) return;
    volatile char *s=p;
    for (size_t n=std::strlen(p);n;--n) *s++=0;
    delete[] p;
}
