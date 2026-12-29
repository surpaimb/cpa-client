// Patch only selected YAML values. Do not reserialize user-defined types,
// comments or provider options. Both clients keep the original bytes for undo.
#include "hermes.h"
#include "yaml.h"
#include <algorithm>
#include <cstring>
#include <map>
#include <string>
#include <vector>
using std::string;
namespace {
struct Invalid {};
void require(bool valid) { if (!valid) throw Invalid{}; }
struct Node {
    yaml_event_type_t type{};
    size_t begin{}, end{}, column{};
    bool flow{}, simple{};
    string text;
    std::map<string, Node> fields;
    bool map() const { return type == YAML_MAPPING_START_EVENT; }
    bool scalar() const { return type == YAML_SCALAR_EVENT; }
};
class Parser {
    yaml_parser_t parser{};
    yaml_event_t event{};
    std::vector<size_t> bytes;
    int count = 0;
    void next() {
        yaml_event_delete(&event);
        event = {};
        require(++count < 100000 && yaml_parser_parse(&parser, &event));
    }
    Node node(int depth) {
        require(depth < 64);
        Node n;
        n.type = event.type;
        n.begin = bytes.at(event.start_mark.index);
        n.column = event.start_mark.column;
        if (n.scalar()) {
            const auto &s = event.data.scalar;
            require(!s.tag && !s.anchor);
            n.text.assign(reinterpret_cast<char *>(s.value), s.length);
            n.simple = s.style != YAML_LITERAL_SCALAR_STYLE && s.style != YAML_FOLDED_SCALAR_STYLE;
        } else if (n.map()) {
            const auto &m = event.data.mapping_start;
            require(!m.tag && !m.anchor);
            n.flow = m.style == YAML_FLOW_MAPPING_STYLE;
            next();
            while (event.type != YAML_MAPPING_END_EVENT) {
                Node k = node(depth+1);
                require(k.scalar() && k.simple && k.text != "<<" && k.text.find('\0') == string::npos);
                require(n.fields.emplace(k.text, node(depth+1)).second);
            }
        } else {
            require(n.type == YAML_SEQUENCE_START_EVENT && !event.data.sequence_start.anchor &&
                    !event.data.sequence_start.tag);
            next();
            while (event.type != YAML_SEQUENCE_END_EVENT) node(depth+1);
        }
        n.end = bytes.at(event.end_mark.index);
        next();
        return n;
    }
public:
    Parser() { require(yaml_parser_initialize(&parser)); }
    ~Parser() { yaml_event_delete(&event); yaml_parser_delete(&parser); }
    Node read(const string &s) {
        require(s.size() <= 4*1024*1024);
        // Libyaml marks count Unicode code points, excluding an initial BOM.
        for (size_t i = s.compare(0,3,"\xef\xbb\xbf")==0 ? 3 : 0; i<s.size(); ++i)
            if ((s[i] & 0xc0) != 0x80) bytes.push_back(i);
        bytes.push_back(s.size());
        yaml_parser_set_input_string(&parser, reinterpret_cast<const unsigned char *>(s.data()), s.size());
        next(); require(event.type == YAML_STREAM_START_EVENT);
        next();
        if (event.type == YAML_STREAM_END_EVENT) return {};
        require(event.type == YAML_DOCUMENT_START_EVENT);
        next(); Node root = node(0);
        require(event.type == YAML_DOCUMENT_END_EVENT);
        next(); require(event.type == YAML_STREAM_END_EVENT);
        return root;
    }
};
struct Edit { size_t first, len; string value; };
struct Patch {
    string source, eol;
    std::vector<Edit> edits;
    // Flow collections are YAML-compatible JSON. In block maps retain the original indentation.
    void insert(const Node &parent, const std::vector<std::pair<string,string>> &pairs) {
        if (pairs.empty()) return;
        require(parent.map());
        string out;
        for (const auto &kv : pairs) {
            if (parent.flow && !out.empty()) out += ", ";
            out += kv.first + ": " + kv.second;
            if (!parent.flow) out += eol + string(parent.column,' ');
        }
        if (parent.flow && !parent.fields.empty()) out += ", ";
        edits.push_back({parent.begin+(parent.flow ? 1 : 0),0,out});
    }
    void replace(const Node &v,const string &value) {
        require(v.scalar() && v.simple);
        edits.push_back({v.begin,v.end-v.begin," "+value});
    }
    string apply(const string &model, const string &provider) {
        eol = source.find("\r\n") == string::npos ? "\n" : "\r\n";
        const string id="aishui-cpa";
        const auto root = Parser().read(source);
        const string fullModel = "{provider: \"custom:aishui-cpa\", default: "+model+
            ", api_mode: \"chat_completions\", base_url: \"\"}";
        const string fullProviders = "{"+id+": "+provider+"}";
        if (!root.type) {
            if (!source.empty() && source.back()!='\n') source+=eol;
            source+="model: "+fullModel+eol+"providers: "+fullProviders+eol;
        } else {
            require(root.map());
            std::vector<std::pair<string,string>> add;
            if (auto it=root.fields.find("model"); it!=root.fields.end()) {
                const auto &m=it->second;
                if (m.scalar()) replace(m,fullModel);
                else {
                    require(m.map() && !m.fields.count("api_key") && !m.fields.count("key_env"));
                    std::vector<std::pair<string,string>> missing;
                    for (const auto &kv: std::map<string,string>{{"default",model},
                        {"provider","\"custom:aishui-cpa\""},{"api_mode","\"chat_completions\""},{"base_url","\"\""}}) {
                        auto old=m.fields.find(kv.first);
                        if (old==m.fields.end()) missing.push_back(kv);
                        else replace(old->second,kv.second);
                    }
                    insert(m,missing);
                }
            } else add.emplace_back("model",fullModel);
            if (auto it=root.fields.find("providers"); it!=root.fields.end()) {
                const auto &p=it->second;
                if (p.scalar() && (p.text.empty() || p.text=="null" || p.text=="~")) replace(p,fullProviders);
                else {
                    require(p.map() && !p.fields.count(id));
                    insert(p,{{id,provider}});
                }
            } else add.emplace_back("providers",fullProviders);
            insert(root,add);
            std::sort(edits.begin(),edits.end(),[](const Edit &a,const Edit &b){return a.first>b.first;});
            for (const auto &e: edits) source.replace(e.first,e.len,e.value);
        }
        auto result=Parser().read(source);
        require(result.fields.at("model").fields.at("provider").text == "custom:aishui-cpa" &&
                result.fields.at("providers").fields.at(id).map());
        return source;
    }
};
}
extern "C" char *cpa_hermes_edit(const char *original, const char *model, const char *provider) {
    try {
        if (!original || !model || !provider) return nullptr;
        string out=Patch{original,{}, {}}.apply(model,provider);
        auto *result=new char[out.size()+1];
        std::memcpy(result,out.c_str(),out.size()+1);
        return result;
    } catch (...) { return nullptr; }
}
extern "C" void cpa_hermes_free(char *text) { delete[] text; }
