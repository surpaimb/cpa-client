#include "Config.h"
#include "vendor/toml-3.4.0.hpp"
#include <algorithm>
#include <cstring>
#include <sstream>
#include <vector>
using namespace std;
namespace {
constexpr auto provider = "cpa_aishui";
constexpr auto fields = {"model_provider", "model_catalog_json", "model"};
const toml::table *owned(const toml::table& root) {
    return root["model_providers"][provider].as_table();
}
size_t offset(string_view text, toml::source_position pos) {
    size_t b = 0;
    for (unsigned i=1; i < pos.line; ++i) {
        b = text.find('\n', b);
        if (b == string::npos) throw 1;
        ++b;
    }
    for (unsigned i=1; i < pos.column; ++i) {
        if (b >= text.size()) throw 1;
        ++b;
        while (b < text.size() && (text[b] & 0xc0)==0x80) ++b;
    }
    return b;
}
string quote(const string& value) {
    ostringstream s;
    s << toml::value{value};
    return s.str();
}
struct Edit {size_t start, end; string replacement;};
}
extern "C" char *cpa_current_model(const char *current) {
    try {
        auto root=toml::parse(current);
        return strdup(root["model"].value_or(string{}).c_str());
    } catch(...) {return nullptr;}
}
extern "C" char *cpa_edit(const char *current, const char *expectedBlock, const char *nextBlock,
                          const char *original, const char *model, const char *catalog, int *status) {
    *status=1;
    try {
        string text=current;
        const auto doc=toml::parse(text);
        auto orig=toml::parse(original);
        const bool restore=!*nextBlock;
        vector<Edit> edits;
        *status=2;
        if (*expectedBlock) {
            auto old=toml::parse(expectedBlock);
            if (!owned(doc) || !owned(old) || *owned(doc)!=*owned(old) ||
                doc["model_provider"] != provider || doc["model_catalog_json"] != catalog) return nullptr;
            const string block=expectedBlock;
            auto at=text.rfind(block);
            if (at==string::npos) return nullptr;
            edits.push_back({at,at+block.size(),nextBlock});
        } else if (restore || doc["model_provider"]==provider || doc["model_providers"][provider]) return nullptr;
        string prefix;
        toml::table desired;
        if (!restore) {
            desired.insert("model_provider",provider);
            desired.insert("model",model);
            desired.insert("model_catalog_json",catalog);
        }
        auto &target=restore?orig:desired;
        // Only edit root string spans and our own section. Keep comments, MCP,
        // project trust, and foreign provider sections in their original form.
        for (auto key:fields) {
            auto it=doc.find(key);
            auto val=target[key].value<string>();
            if ((target.get(key)&&!val)||(it!=doc.end()&&!it->second.is_string())) return nullptr;
            if (it==doc.end()) {
                if (val) prefix+=string(key)+" = "+quote(*val)+"\n";
            } else if (!val || doc[key]!=*val) {
                auto begin=val?it->second.source().begin:it->first.source().begin;
                auto end=it->second.source().end;
                edits.push_back({offset(text,begin),offset(text,end),val?quote(*val):""});
            }
        }
        sort(edits.begin(),edits.end(),[](const Edit &a, const Edit &b){return a.start>b.start;});
        for (const auto &e:edits) text.replace(e.start,e.end-e.start,e.replacement);
        text=prefix+text;
        if (!*expectedBlock) text+=nextBlock;
        const auto final=toml::parse(text);
        if (restore) {
            if (owned(final)) return nullptr;
        } else {
            auto next=toml::parse(nextBlock);
            if (!owned(final)||!owned(next)||*owned(final)!=*owned(next)) return nullptr;
        }
        for(auto key:fields) if(final[key].value<string>()!=target[key].value<string>()) return nullptr;
        *status=0;
        return strdup(text.c_str());
    } catch (...) {return nullptr;}
}
