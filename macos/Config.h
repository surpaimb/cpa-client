#pragma once
#ifdef __cplusplus
extern "C" {
#endif
// All returned strings are owned by the caller. No errors contain TOML values.
char *cpa_edit(const char *current, const char *expectedBlock, const char *nextBlock,
               const char *original, const char *model, const char *catalog, int *status);
char *cpa_current_model(const char *current);
#ifdef __cplusplus
}
#endif
#include "../native/hermes.h"
