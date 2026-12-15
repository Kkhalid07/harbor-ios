#pragma once
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif
typedef struct {
    int32_t connections, downKiB, upKiB, dht, pex, lsd;
} HPConfig;

typedef struct {
    int32_t peers, seeds, down, up, dht, files, pieceBytes, waiting;
    int64_t received, sent, ready, memory, pieceMs;
} HPStats;

// One opaque handle, serialized by the owning Swift actor. No C++ exceptions cross the ABI.
void *hp_open(const char *source, const char *directory, const char *interfaceName, HPConfig options);
int32_t hp_status(void *context, HPStats *stats);
int64_t hp_file(void *context, int32_t index, char *name, int32_t capacity);
int32_t hp_select(void *context, int32_t index);
int64_t hp_window(void *context, int64_t position, int64_t length, int32_t prime);
int32_t hp_read(void *context, int64_t position, uint8_t *output, int32_t capacity);
void hp_limit(void *context, int32_t connections);
void hp_close(void *context);
#ifdef __cplusplus
}
#endif
