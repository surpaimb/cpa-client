#pragma once
#ifdef __cplusplus
extern "C" {
#endif
// UTF-8, NUL-terminated inputs. No credentials passed as parameters to this editor.
// json_model is a quoted model id. json_provider is the new provider object.
char *cpa_hermes_edit(const char *original, const char *json_model, const char *json_provider);
void cpa_hermes_free(char *text);
#ifdef __cplusplus
}
#endif
