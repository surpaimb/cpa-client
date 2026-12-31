#include "yaml_patch.hpp"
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
